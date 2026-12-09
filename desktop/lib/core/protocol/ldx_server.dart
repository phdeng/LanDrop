import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../constants.dart';
import '../models/models.dart';
import 'ldx_frame.dart';
import 'ldx_part_store.dart';
import 'path_safety.dart';

class _LdxPeerInfo {
  const _LdxPeerInfo({
    required this.id,
    required this.name,
    required this.platform,
  });

  final String id;
  final String name;
  final String platform;
}

class _LdxCachedDecision {
  _LdxCachedDecision({
    required this.accept,
    required this.fingerprint,
    required this.expiresAt,
  });

  final bool accept;
  final String fingerprint;
  final DateTime expiresAt;
}

class _LdxTransferState {
  _LdxTransferState({
    required this.transferId,
    required this.kind,
    required this.files,
    required this.targets,
    required this.totalSize,
    required this.saveDir,
    required this.store,
    required this.fingerprint,
    required this.senderName,
  });

  final String transferId;
  final String kind;
  final List<TransferFileMeta> files;
  final List<String> targets;
  final int totalSize;
  final String saveDir;
  final LdxPartStore store;
  final String fingerprint;
  final String senderName;

  bool? accept;
  Future<bool>? decisionFuture;
  bool paused = false;

  final Map<int, ({_LdxSession session, LdxPartHandle handle})> owners =
      <int, ({_LdxSession session, LdxPartHandle handle})>{};
  final Map<int, String> completed = <int, String>{};
  final Map<int, int> progress = <int, int>{};
  int received = 0;
  DateTime lastProgressAt = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? cleanupTimer;
}

class _LdxSession {
  _LdxSession(this.socket);

  final Socket socket;
  final LdxFrameParser parser = LdxFrameParser();
  final List<LdxFrame> queue = <LdxFrame>[];

  _LdxPeerInfo? peer;
  _LdxTransferState? transfer;
  int? currentIndex;
  int ackedAt = 0;
  DateTime ackedTime = DateTime.now();

  bool draining = false;
  bool stopped = false;
  bool released = false;
  StreamSubscription<Uint8List>? sub;
  Timer? idleTimer;
}

/// LDX/1 TCP 二进制帧数据面接收服务（默认端口 45673）。
///
/// 完整兼容 desktop/src/main/ldxServer.js 与 ldxClient.js：
/// - 偏移以接收端 PartHandle 真实位置为准；
/// - 按 (transferId, index) 维护写者归属，支持桌面端多通道文件夹并发写入；
/// - 支持带内 PAUSE / RESUME / CANCEL 与 64 KiB SHA-256 续传衔接校验。
class LdxServer {
  LdxServer({
    required this.getIdentity,
    required this.getSaveDir,
    required this.onOffer,
    required this.onPeerDiscovered,
    required this.onProgress,
    required this.onFileDone,
    required this.onTransferDone,
    required this.onTransferPaused,
    required this.onTransferCanceled,
    required this.onTransferError,
  });

  final LocalIdentity Function() getIdentity;
  final Future<String> Function() getSaveDir;
  final Future<bool> Function(IncomingOffer offer) onOffer;
  final void Function(PeerDevice peer) onPeerDiscovered;
  final void Function(
    String transferId,
    int index,
    String fileName,
    int fileReceived,
    int fileSize,
    int totalReceived,
    int totalSize,
  ) onProgress;
  final void Function(
    String transferId,
    int index,
    String fileName,
    String savedPath,
    int size,
  ) onFileDone;
  final void Function(String transferId, String saveDir) onTransferDone;
  final void Function(String transferId) onTransferPaused;
  final void Function(String transferId, String reason) onTransferCanceled;
  final void Function(String transferId, String code, String message)
      onTransferError;

  ServerSocket? _server;
  int _port = 0;
  int get port => _port;

  final Set<_LdxSession> _sessions = <_LdxSession>{};
  final Map<String, _LdxTransferState> _transfers =
      <String, _LdxTransferState>{};
  final Map<String, _LdxCachedDecision> _decisions =
      <String, _LdxCachedDecision>{};

  Future<int> start() async {
    if (_server != null) return _port;
    try {
      _server = await ServerSocket.bind(
        InternetAddress.anyIPv4,
        LanDropConstants.ldxPort,
        shared: true,
      );
    } catch (_) {
      _server = await ServerSocket.bind(InternetAddress.anyIPv4, 0);
    }
    _port = _server!.port;
    _server!.listen(_onConnection);
    return _port;
  }

  Future<void> stop() async {
    for (final session in _sessions.toList()) {
      _releaseSession(session);
      try {
        session.socket.destroy();
      } catch (_) {}
    }
    for (final transfer in _transfers.values) {
      transfer.cleanupTimer?.cancel();
    }
    _transfers.clear();
    await _server?.close();
    _server = null;
    _port = 0;
  }

  /// 接收方主动取消指定传输。
  bool cancelTransfer(String transferId) {
    final transfer = _transfers[transferId];
    if (transfer == null) return false;
    for (final session in _sessions) {
      if (session.transfer != transfer) continue;
      _sendError(session, 'ECANCELED', '接收方已取消该传输', retryable: false);
      session.transfer = null;
      session.currentIndex = null;
    }
    _teardownTransfer(transfer, 'local');
    return true;
  }

  void _onConnection(Socket socket) {
    try {
      socket.setOption(SocketOption.tcpNoDelay, true);
    } catch (_) {}

    final session = _LdxSession(socket);
    _sessions.add(session);
    _resetIdleTimer(session);

    session.sub = socket.listen(
      (Uint8List chunk) {
        if (session.stopped) return;
        _resetIdleTimer(session);
        List<LdxFrame> frames;
        try {
          frames = session.parser.push(chunk);
        } catch (_) {
          // 非法魔数/版本/超长帧，直接静默断连。
          session.stopped = true;
          socket.destroy();
          return;
        }
        if (frames.isEmpty) return;
        session.queue.addAll(frames);
        _drain(session);
      },
      onError: (_) {},
      onDone: () => _releaseSession(session),
      cancelOnError: false,
    );
  }

  void _resetIdleTimer(_LdxSession session) {
    session.idleTimer?.cancel();
    session.idleTimer = Timer(LanDropConstants.ldxSocketIdleTimeout, () {
      try {
        session.socket.destroy();
      } catch (_) {}
    });
  }

  void _drain(_LdxSession session) {
    if (session.draining) return;
    session.draining = true;
    session.sub?.pause();
    Future<void>(() async {
      while (session.queue.isNotEmpty && !session.stopped) {
        final frame = session.queue.removeAt(0);
        try {
          await _dispatch(session, frame);
        } catch (e) {
          _fail(session, 'EINTERNAL', e.toString());
          break;
        }
      }
      session.draining = false;
      if (!session.stopped) {
        session.sub?.resume();
      } else {
        session.queue.clear();
      }
    });
  }

  Future<void> _dispatch(_LdxSession session, LdxFrame frame) async {
    switch (frame.type) {
      case LdxFrameType.hello:
        _handleHello(session, frame.jsonPayload ?? const <String, dynamic>{});
        return;
      case LdxFrameType.offer:
        await _handleOffer(
          session,
          frame.jsonPayload ?? const <String, dynamic>{},
        );
        return;
      case LdxFrameType.fileBegin:
        _handleFileBegin(
          session,
          frame.jsonPayload ?? const <String, dynamic>{},
        );
        return;
      case LdxFrameType.data:
        _handleData(session, frame.binaryPayload ?? Uint8List(0));
        return;
      case LdxFrameType.fileEnd:
        _handleFileEnd(
          session,
          frame.jsonPayload ?? const <String, dynamic>{},
        );
        return;
      case LdxFrameType.pause:
        _handlePause(session);
        return;
      case LdxFrameType.resume:
        _handleResume(session);
        return;
      case LdxFrameType.cancel:
        _handleCancel(
          session,
          frame.jsonPayload ?? const <String, dynamic>{},
        );
        return;
      case LdxFrameType.ping:
        _send(session, LdxFrameType.pong, <String, dynamic>{
          't': frame.jsonPayload?['t'] ?? DateTime.now().millisecondsSinceEpoch,
        });
        return;
      case LdxFrameType.pong:
      case LdxFrameType.error:
        return;
      default:
        _fail(session, 'EPROTO', '未知帧类型 ${frame.type}');
    }
  }

  void _handleHello(_LdxSession session, Map<String, dynamic> payload) {
    if (session.peer != null) return;
    if (payload['proto'] != LanDropConstants.protocol) {
      _fail(session, 'EPROTO', '协议标识不匹配');
      return;
    }
    final identity = getIdentity();
    final rawName = (payload['deviceName'] ?? 'Unknown Device').toString();
    final clippedName =
        rawName.length > 40 ? rawName.substring(0, 40) : rawName;
    session.peer = _LdxPeerInfo(
      id: (payload['deviceId'] ?? '').toString(),
      name: clippedName.isEmpty ? 'Unknown Device' : clippedName,
      platform: (payload['platform'] ?? 'unknown').toString(),
    );
    _send(session, LdxFrameType.helloAck, <String, dynamic>{
      'ok': true,
      'deviceId': identity.id,
      'deviceName': identity.name,
    });

    final host =
        session.socket.remoteAddress.address.replaceFirst('::ffff:', '');
    final peerPort =
        (payload['port'] is num) ? (payload['port'] as num).toInt() : 0;
    if (session.peer!.id.isNotEmpty &&
        session.peer!.id != identity.id &&
        host.isNotEmpty &&
        peerPort > 0 &&
        peerPort <= 65535) {
      onPeerDiscovered(PeerDevice(
        id: session.peer!.id,
        name: session.peer!.name,
        host: host,
        port: peerPort,
        platform: session.peer!.platform,
        expiresAt: DateTime.now().add(LanDropConstants.activePeerTtl),
      ));
    }
  }

  Future<void> _handleOffer(
    _LdxSession session,
    Map<String, dynamic> payload,
  ) async {
    if (session.peer == null) {
      _fail(session, 'EPROTO', 'OFFER 必须在 HELLO 之后');
      return;
    }
    final transferId = (payload['transferId'] ?? '').toString();
    if (transferId.isEmpty) {
      _fail(session, 'EPROTO', 'OFFER 缺少 transferId');
      return;
    }
    final rawFiles = payload['files'];
    if (rawFiles is! List || rawFiles.isEmpty) {
      _fail(session, 'EPROTO', 'OFFER 缺少文件列表');
      return;
    }
    if (session.transfer != null && session.transfer!.transferId != transferId) {
      _fail(session, 'EPROTO', '同一连接不能承载多个传输');
      return;
    }

    final files = <TransferFileMeta>[];
    for (final entry in rawFiles) {
      if (entry is! Map<String, dynamic>) {
        _fail(session, 'EPROTO', '文件项格式非法');
        return;
      }
      final size = (entry['size'] is num) ? (entry['size'] as num).toInt() : -1;
      if (size < 0) {
        _fail(session, 'EPROTO', '文件大小非法');
        return;
      }
      files.add(TransferFileMeta(
        name: (entry['name'] ?? '').toString(),
        size: size,
      ));
    }

    final kind = payload['kind'] == 'folder' ? 'folder' : 'file';
    final totalSize = (payload['totalSize'] is num)
        ? (payload['totalSize'] as num).toInt()
        : files.fold<int>(0, (sum, f) => sum + f.size);
    final fingerprint = jsonEncode(<String, dynamic>{
      'senderId': session.peer!.id,
      'kind': kind,
      'totalSize': totalSize,
      'files': files.map((f) => <dynamic>[f.name, f.size]).toList(),
    });

    var transfer = _transfers[transferId];
    if (transfer != null && transfer.fingerprint != fingerprint) {
      _send(session, LdxFrameType.offerResult, <String, dynamic>{
        'accept': false,
        'offsets': const <int>[],
      });
      _fail(session, 'ECONFLICT', 'transferId 已被另一批文件占用');
      return;
    }

    if (transfer == null) {
      final saveDir = await getSaveDir();
      final targets = <String>[];
      for (final file in files) {
        final target = resolveLdxTarget(saveDir, file.name);
        if (target == null) {
          _send(session, LdxFrameType.offerResult, <String, dynamic>{
            'accept': false,
            'offsets': const <int>[],
          });
          onTransferError(transferId, 'EBADNAME', '文件名越界：${file.name}');
          _fail(session, 'EBADNAME', '文件名越界');
          return;
        }
        targets.add(target);
      }
      transfer = _LdxTransferState(
        transferId: transferId,
        kind: kind,
        files: files,
        targets: targets,
        totalSize: totalSize,
        saveDir: saveDir,
        store: LdxPartStore(saveDir),
        fingerprint: fingerprint,
        senderName: session.peer!.name,
      );
      _transfers[transferId] = transfer;
    }
    session.transfer = transfer;

    if (transfer.accept == null) {
      if (transfer.decisionFuture == null) {
        final cached = _decisions[transferId];
        if (cached != null &&
            cached.expiresAt.isAfter(DateTime.now()) &&
            cached.fingerprint == fingerprint) {
          transfer.decisionFuture = Future<bool>.value(cached.accept);
        } else {
          transfer.decisionFuture = onOffer(IncomingOffer(
            transferId: transferId,
            senderName: transfer.senderName,
            kind: kind,
            totalSize: totalSize,
            files: files,
            viaLdx: true,
          ));
        }
      }
      bool accepted;
      try {
        accepted = await transfer.decisionFuture!;
      } catch (_) {
        accepted = false;
      }
      if (transfer.accept == null) {
        transfer.accept = accepted;
        _decisions[transferId] = _LdxCachedDecision(
          accept: accepted,
          fingerprint: fingerprint,
          expiresAt: DateTime.now().add(LanDropConstants.decisionCacheTtl),
        );
        if (!accepted) _transfers.remove(transferId);
      }
    }
    if (session.stopped) return;

    if (transfer.accept != true) {
      _send(session, LdxFrameType.offerResult, <String, dynamic>{
        'accept': false,
        'offsets': const <int>[],
      });
      return;
    }

    Directory(transfer.saveDir).createSync(recursive: true);
    for (final owner in transfer.owners.values) {
      try {
        owner.handle.sync();
      } catch (_) {}
    }

    final offsets = <int>[];
    for (var i = 0; i < transfer.files.length; i++) {
      final file = transfer.files[i];
      if (transfer.completed.containsKey(i)) {
        offsets.add(file.size);
      } else {
        final rawOffset = transfer.store.resumeOffset(transferId, i);
        final offset = rawOffset > file.size ? file.size : rawOffset;
        _trackProgress(transfer, i, offset);
        offsets.add(offset);
      }
    }
    _send(session, LdxFrameType.offerResult, <String, dynamic>{
      'accept': true,
      'offsets': offsets,
    });
  }

  void _handleFileBegin(_LdxSession session, Map<String, dynamic> payload) {
    final transfer = session.transfer;
    if (transfer == null || transfer.accept != true) {
      _fail(session, 'EPROTO', '传输尚未被接受');
      return;
    }
    final index = (payload['index'] is num) ? (payload['index'] as num).toInt() : -1;
    if (index < 0 || index >= transfer.files.length) {
      _fail(session, 'EPROTO', '文件序号越界');
      return;
    }
    final file = transfer.files[index];
    if (transfer.completed.containsKey(index)) {
      _send(session, LdxFrameType.fileDone, <String, dynamic>{
        'index': index,
        'ok': true,
      });
      return;
    }

    final requested =
        (payload['offset'] is num) ? (payload['offset'] as num).toInt() : -1;
    if (requested < 0 || requested > file.size) {
      _fail(session, 'EPROTO', '偏移非法');
      return;
    }

    final rawAuth = transfer.store.resumeOffset(transfer.transferId, index);
    final authoritative = rawAuth > file.size ? file.size : rawAuth;
    if (requested > authoritative) {
      _sendError(
        session,
        'EOVERLAP',
        '偏移超出已落盘长度，请从 0 重传',
        retryable: true,
      );
      return;
    }
    if (requested > 0) {
      final expected = (payload['overlap'] ?? '').toString();
      final actual =
          transfer.store.overlapDigest(transfer.transferId, index, requested);
      if (expected.isEmpty || actual == null || actual != expected) {
        _sendError(
          session,
          'EOVERLAP',
          '衔接校验不通过，请从 0 重传',
          retryable: true,
        );
        return;
      }
    }

    _releaseCurrent(session);
    _evictOwner(transfer, index, session);

    LdxPartHandle handle;
    try {
      handle = transfer.store.open(
        transferId: transfer.transferId,
        index: index,
        name: file.name,
        size: file.size,
        offset: requested,
      );
    } catch (e) {
      onTransferError(transfer.transferId, 'EOPEN', e.toString());
      _fail(session, 'EOPEN', '无法打开接收文件：$e');
      return;
    }

    transfer.owners[index] = (session: session, handle: handle);
    session.currentIndex = index;
    session.ackedAt = handle.written;
    session.ackedTime = DateTime.now();
    _trackProgress(transfer, index, handle.written);
    _send(session, LdxFrameType.ack, <String, dynamic>{
      'index': index,
      'received': handle.written,
    });
  }

  void _handleData(_LdxSession session, Uint8List payload) {
    final index = session.currentIndex;
    final transfer = session.transfer;
    if (index == null || transfer == null) {
      _fail(session, 'EPROTO', 'DATA 之前没有 FILE_BEGIN');
      return;
    }
    final owner = transfer.owners[index];
    if (owner == null || owner.session != session) {
      _fail(session, 'EEPOCH', '该文件已被新连接接管');
      return;
    }
    if (payload.isEmpty) return;

    final file = transfer.files[index];
    if (owner.handle.written + payload.length > file.size) {
      _fail(session, 'ESIZE', '写入超过声明大小');
      return;
    }
    owner.handle.write(payload);

    final now = DateTime.now();
    if (owner.handle.written - session.ackedAt >= LanDropConstants.ldxAckBytes ||
        now.difference(session.ackedTime) >= LanDropConstants.ldxAckInterval) {
      session.ackedAt = owner.handle.written;
      session.ackedTime = now;
      _send(session, LdxFrameType.ack, <String, dynamic>{
        'index': index,
        'received': owner.handle.written,
      });
    }

    _trackProgress(transfer, index, owner.handle.written);
    if (now.difference(transfer.lastProgressAt) >=
        LanDropConstants.progressInterval) {
      transfer.lastProgressAt = now;
      onProgress(
        transfer.transferId,
        index,
        file.name,
        owner.handle.written,
        file.size,
        transfer.received,
        transfer.totalSize,
      );
    }
  }

  void _handleFileEnd(_LdxSession session, Map<String, dynamic> payload) {
    final transfer = session.transfer;
    if (transfer == null) {
      _fail(session, 'EPROTO', '传输尚未开始');
      return;
    }
    final index = (payload['index'] is num) ? (payload['index'] as num).toInt() : -1;
    if (index < 0 || index >= transfer.files.length) {
      _fail(session, 'EPROTO', '文件序号越界');
      return;
    }
    if (transfer.completed.containsKey(index)) {
      _send(session, LdxFrameType.fileDone, <String, dynamic>{
        'index': index,
        'ok': true,
      });
      return;
    }
    final owner = transfer.owners[index];
    if (owner == null || owner.session != session) {
      _fail(session, 'EEPOCH', '该文件已被新连接接管');
      return;
    }
    final file = transfer.files[index];
    if (owner.handle.written != file.size) {
      _send(session, LdxFrameType.fileDone, <String, dynamic>{
        'index': index,
        'ok': false,
        'error': '未收齐：${owner.handle.written}/${file.size}',
      });
      return;
    }

    owner.handle.close(syncFirst: false);
    transfer.owners.remove(index);
    session.currentIndex = null;

    String finalPath;
    try {
      finalPath = transfer.store.finalize(
        transferId: transfer.transferId,
        index: index,
        targetPath: transfer.targets[index],
        expectedSize: file.size,
      );
    } catch (e) {
      onTransferError(transfer.transferId, 'EFINALIZE', e.toString());
      _send(session, LdxFrameType.fileDone, <String, dynamic>{
        'index': index,
        'ok': false,
        'error': 'EFINALIZE',
      });
      return;
    }

    transfer.completed[index] = finalPath;
    _trackProgress(transfer, index, file.size);
    onFileDone(transfer.transferId, index, file.name, finalPath, file.size);
    _send(session, LdxFrameType.fileDone, <String, dynamic>{
      'index': index,
      'ok': true,
    });

    if (transfer.completed.length >= transfer.files.length) {
      onTransferDone(transfer.transferId, transfer.saveDir);
      transfer.cleanupTimer = Timer(LanDropConstants.decisionCacheTtl, () {
        if (_transfers[transfer.transferId] == transfer) {
          _transfers.remove(transfer.transferId);
        }
      });
    }
  }

  void _handlePause(_LdxSession session) {
    final transfer = session.transfer;
    if (transfer == null) return;
    for (final entry in transfer.owners.entries) {
      if (entry.value.session != session) continue;
      entry.value.handle.meta['state'] = 'paused';
      entry.value.handle.sync();
      transfer.store.markPaused(transfer.transferId, entry.key);
      _send(session, LdxFrameType.ack, <String, dynamic>{
        'index': entry.key,
        'received': entry.value.handle.written,
        'paused': true,
      });
    }
    transfer.paused = true;
    onTransferPaused(transfer.transferId);
  }

  void _handleResume(_LdxSession session) {
    final transfer = session.transfer;
    if (transfer == null) return;
    transfer.paused = false;
    for (final entry in transfer.owners.entries) {
      if (entry.value.session != session) continue;
      entry.value.handle.meta['state'] = 'active';
      _send(session, LdxFrameType.ack, <String, dynamic>{
        'index': entry.key,
        'received': entry.value.handle.written,
      });
    }
  }

  void _handleCancel(_LdxSession session, Map<String, dynamic> payload) {
    final transferId = (payload['transferId'] ?? '').toString();
    if (session.transfer == null || session.transfer!.transferId != transferId) {
      return;
    }
    _teardownTransfer(session.transfer!, 'peer');
    session.transfer = null;
    session.currentIndex = null;
  }

  void _evictOwner(_LdxTransferState transfer, int index, _LdxSession keep) {
    final prev = transfer.owners[index];
    if (prev == null || prev.session == keep) return;
    prev.handle.close(syncFirst: true);
    transfer.owners.remove(index);
    if (prev.session.currentIndex == index) {
      prev.session.currentIndex = null;
    }
  }

  void _releaseCurrent(_LdxSession session) {
    final idx = session.currentIndex;
    if (idx == null || session.transfer == null) return;
    final owner = session.transfer!.owners[idx];
    if (owner != null && owner.session == session) {
      owner.handle.close(syncFirst: true);
      session.transfer!.owners.remove(idx);
    }
    session.currentIndex = null;
  }

  void _teardownTransfer(_LdxTransferState transfer, String reason) {
    for (final owner in transfer.owners.values) {
      owner.handle.close(syncFirst: true);
    }
    transfer.owners.clear();
    for (var i = 0; i < transfer.files.length; i++) {
      if (!transfer.completed.containsKey(i)) {
        transfer.store.discard(transfer.transferId, i);
      }
    }
    transfer.cleanupTimer?.cancel();
    _transfers.remove(transfer.transferId);
    _decisions.remove(transfer.transferId);
    onTransferCanceled(transfer.transferId, reason);
  }

  void _trackProgress(_LdxTransferState transfer, int index, int value) {
    final prev = transfer.progress[index] ?? 0;
    if (value == prev) return;
    transfer.progress[index] = value;
    transfer.received += (value - prev);
  }

  void _send(_LdxSession session, int type, Map<String, dynamic> payload) {
    if (session.stopped) return;
    try {
      session.socket.add(LdxCodec.encode(type, jsonPayload: payload));
    } catch (_) {}
  }

  void _sendError(
    _LdxSession session,
    String code,
    String message, {
    required bool retryable,
  }) {
    _send(session, LdxFrameType.error, <String, dynamic>{
      'code': code,
      'message': message,
      'retryable': retryable,
    });
  }

  void _fail(_LdxSession session, String code, String message) {
    if (session.stopped) return;
    session.stopped = true;
    try {
      session.socket.add(LdxCodec.encode(
        LdxFrameType.error,
        jsonPayload: <String, dynamic>{
          'code': code,
          'message': message,
          'retryable': false,
        },
      ));
      session.socket.close();
    } catch (_) {
      try {
        session.socket.destroy();
      } catch (_) {}
    }
  }

  void _releaseSession(_LdxSession session) {
    if (session.released) return;
    session.released = true;
    session.stopped = true;
    session.idleTimer?.cancel();
    _sessions.remove(session);
    final transfer = session.transfer;
    if (transfer == null) return;
    final toRemove = <int>[];
    for (final entry in transfer.owners.entries) {
      if (entry.value.session == session) {
        entry.value.handle.close(syncFirst: true);
        toRemove.add(entry.key);
      }
    }
    for (final idx in toRemove) {
      transfer.owners.remove(idx);
    }
  }
}
