import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../constants.dart';
import '../models/models.dart';
import 'path_safety.dart';

class _CachedOfferDecision {
  _CachedOfferDecision({
    required this.accept,
    required this.fingerprint,
    required this.expiresAt,
  });

  final bool accept;
  final String fingerprint;
  final DateTime expiresAt;
}

class _PendingHttpTransfer {
  _PendingHttpTransfer({
    required this.transferId,
    required this.senderName,
    required this.kind,
    required this.files,
    required this.totalSize,
    required this.saveDir,
  });

  final String transferId;
  final String senderName;
  final String kind;
  final List<TransferFileMeta> files;
  final int totalSize;
  final String saveDir;

  bool accepted = false;
  final Map<int, String> uploadStates = <int, String>{}; // 'uploading' | 'complete'
  final Map<int, int> fileReceived = <int, int>{};
  int totalReceived = 0;
  DateTime lastProgressAt = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? idleTimer;
}

/// HTTP 控制面与兼容传输服务（端口 45672，冲突回退临时端口）。
///
/// 路由完全对齐桌面端 transferServer.js：
/// - GET  /whoami
/// - POST /message
/// - POST /offer
/// - POST /upload/:transferId/:index
class TransferHttpServer {
  TransferHttpServer({
    required this.getIdentity,
    required this.getSaveDir,
    required this.getLdxPort,
    required this.onOffer,
    required this.onPeerSniffed,
    required this.onMessage,
    required this.onProgress,
    required this.onFileDone,
    required this.onTransferDone,
    required this.onTransferError,
  });

  final LocalIdentity Function() getIdentity;
  final Future<String> Function() getSaveDir;
  final int Function() getLdxPort;
  final Future<bool> Function(IncomingOffer offer) onOffer;
  final void Function(PeerDevice peer) onPeerSniffed;
  final void Function(String senderName, String text, int timestampMs) onMessage;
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
  final void Function(String transferId, String reason) onTransferError;

  static const _uuid = Uuid();
  static const Duration _idleTimeout = Duration(minutes: 2);

  HttpServer? _server;
  int _port = 0;
  int get port => _port;

  final Map<String, _PendingHttpTransfer> _pending =
      <String, _PendingHttpTransfer>{};
  final Map<String, _CachedOfferDecision> _decisions =
      <String, _CachedOfferDecision>{};
  final Map<String, Future<bool>> _inFlightOffers = <String, Future<bool>>{};
  final Map<String, DateTime> _recentMessages = <String, DateTime>{};

  Future<int> start() async {
    if (_server != null) return _port;
    try {
      _server = await HttpServer.bind(
        InternetAddress.anyIPv4,
        LanDropConstants.transferPort,
        shared: true,
      );
    } catch (_) {
      _server = await HttpServer.bind(InternetAddress.anyIPv4, 0);
    }
    _port = _server!.port;
    _server!.listen(_handleRequest);
    return _port;
  }

  Future<void> stop() async {
    for (final rec in _pending.values) {
      rec.idleTimer?.cancel();
    }
    _pending.clear();
    await _server?.close(force: true);
    _server = null;
    _port = 0;
  }

  Future<void> _handleRequest(HttpRequest req) async {
    try {
      final path = req.uri.path;
      if (req.method == 'GET' && path == '/whoami') {
        await _handleWhoami(req);
        return;
      }
      if (req.method == 'POST' && path == '/message') {
        await _handleMessage(req);
        return;
      }
      if (req.method == 'POST' && path == '/offer') {
        await _handleOffer(req);
        return;
      }
      final match = RegExp(r'^/upload/([^/]+)/(\d+)$').firstMatch(path);
      if (req.method == 'POST' && match != null) {
        final transferId = Uri.decodeComponent(match.group(1)!);
        final index = int.parse(match.group(2)!);
        await _handleUpload(req, transferId, index);
        return;
      }
      req.response.statusCode = HttpStatus.notFound;
      req.response.write('Not Found');
      await req.response.close();
    } catch (_) {
      try {
        req.response.statusCode = HttpStatus.internalServerError;
        await req.response.close();
      } catch (_) {}
    }
  }

  Future<Map<String, dynamic>?> _readJson(
    HttpRequest req, {
    int maxBytes = 1000000,
  }) async {
    final chunks = <int>[];
    await for (final chunk in req) {
      chunks.addAll(chunk);
      if (chunks.length > maxBytes) return null;
    }
    try {
      final decoded = jsonDecode(utf8.decode(chunks));
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _sendJson(
    HttpResponse res,
    int statusCode,
    Map<String, dynamic> body,
  ) async {
    res.statusCode = statusCode;
    res.headers.contentType = ContentType.json;
    res.write(jsonEncode(body));
    await res.close();
  }

  Future<void> _handleWhoami(HttpRequest req) async {
    final id = getIdentity();
    final proto = req.headers.value('x-landrop-proto');
    if (proto == LanDropConstants.protocol) {
      final peerId = req.headers.value('x-landrop-id') ?? '';
      final peerPort = int.tryParse(req.headers.value('x-landrop-port') ?? '') ?? 0;
      if (peerId.isNotEmpty &&
          peerId != id.id &&
          peerPort > 0 &&
          peerPort <= 65535) {
        var peerName = req.headers.value('x-landrop-name') ?? 'Unknown Device';
        try {
          peerName = Uri.decodeComponent(peerName);
        } catch (_) {}
        final rawRemote = req.connectionInfo?.remoteAddress.address ?? '';
        final remoteHost = rawRemote.replaceFirst('::ffff:', '');
        if (remoteHost.isNotEmpty) {
          onPeerSniffed(PeerDevice(
            id: peerId,
            name: peerName.length > 40 ? peerName.substring(0, 40) : peerName,
            host: remoteHost,
            port: peerPort,
            platform: req.headers.value('x-landrop-platform') ?? 'unknown',
            expiresAt: DateTime.now().add(LanDropConstants.activePeerTtl),
          ));
        }
      }
    }

    await _sendJson(req.response, HttpStatus.ok, <String, dynamic>{
      'proto': LanDropConstants.protocol,
      'port': _port,
      'id': id.id,
      'name': id.name,
      'platform': id.platform,
      'appVersion': id.appVersion,
      'protocolVersion': 1,
      'capabilities': LanDropConstants.capabilities,
      'ldxPort': getLdxPort(),
    });
  }

  Future<void> _handleMessage(HttpRequest req) async {
    final data = await _readJson(req);
    if (data == null ||
        data['proto'] != LanDropConstants.protocol ||
        data['text'] is! String) {
      req.response.statusCode = HttpStatus.badRequest;
      await req.response.close();
      return;
    }

    final senderId = (data['senderId'] ?? '').toString();
    final messageId = (data['messageId'] ?? '').toString();
    final dedupeKey = messageId.isNotEmpty ? '$senderId:$messageId' : '';
    final now = DateTime.now();

    _recentMessages.removeWhere(
      (_, seenAt) => now.difference(seenAt) > LanDropConstants.decisionCacheTtl,
    );
    if (dedupeKey.isNotEmpty && _recentMessages.containsKey(dedupeKey)) {
      await _sendJson(req.response, HttpStatus.ok, <String, dynamic>{
        'ok': true,
        'duplicate': true,
      });
      return;
    }
    if (dedupeKey.isNotEmpty) {
      _recentMessages[dedupeKey] = now;
    }

    final senderName = (data['senderName'] ?? 'Unknown Device').toString();
    final text = (data['text'] as String);
    final clipped = text.length > 100000 ? text.substring(0, 100000) : text;
    onMessage(senderName, clipped, now.millisecondsSinceEpoch);

    await _sendJson(req.response, HttpStatus.ok, <String, dynamic>{'ok': true});
  }

  Future<void> _handleOffer(HttpRequest req) async {
    final data = await _readJson(req);
    if (data == null ||
        data['proto'] != LanDropConstants.protocol ||
        data['files'] is! List ||
        (data['transferId'] ?? '').toString().isEmpty) {
      req.response.statusCode = HttpStatus.badRequest;
      await req.response.close();
      return;
    }

    final transferId = data['transferId'].toString();
    final rawFiles = data['files'] as List<dynamic>;
    final files = rawFiles
        .whereType<Map<String, dynamic>>()
        .map(TransferFileMeta.fromJson)
        .toList();
    if (files.isEmpty) {
      req.response.statusCode = HttpStatus.badRequest;
      await req.response.close();
      return;
    }

    final kind = data['kind'] == 'folder' ? 'folder' : 'file';
    final totalSize = (data['totalSize'] is num)
        ? (data['totalSize'] as num).toInt()
        : files.fold<int>(0, (sum, f) => sum + f.size);
    final senderName = (data['senderName'] ?? 'Unknown Device').toString();
    final fingerprint = jsonEncode(<String, dynamic>{
      'senderId': (data['senderId'] ?? '').toString(),
      'files': files.map((f) => f.toOfferJson()).toList(),
      'totalSize': totalSize,
      'kind': kind,
    });

    final now = DateTime.now();
    final cached = _decisions[transferId];
    if (cached != null &&
        cached.expiresAt.isAfter(now) &&
        cached.fingerprint == fingerprint) {
      await _sendJson(req.response, HttpStatus.ok, <String, dynamic>{
        'accept': cached.accept,
        'duplicate': true,
      });
      return;
    }

    final inFlight = _inFlightOffers[transferId];
    bool accepted;
    if (inFlight != null) {
      accepted = await inFlight;
    } else {
      final completer = Completer<bool>();
      _inFlightOffers[transferId] = completer.future;
      try {
        accepted = await onOffer(IncomingOffer(
          transferId: transferId,
          senderName: senderName,
          kind: kind,
          totalSize: totalSize,
          files: files,
          viaLdx: false,
        )).timeout(LanDropConstants.offerTimeout, onTimeout: () => false);
      } catch (_) {
        accepted = false;
      } finally {
        _inFlightOffers.remove(transferId);
      }
      completer.complete(accepted);
      _decisions[transferId] = _CachedOfferDecision(
        accept: accepted,
        fingerprint: fingerprint,
        expiresAt: DateTime.now().add(LanDropConstants.decisionCacheTtl),
      );
      if (accepted) {
        final saveDir = await getSaveDir();
        final rec = _PendingHttpTransfer(
          transferId: transferId,
          senderName: senderName,
          kind: kind,
          files: files,
          totalSize: totalSize,
          saveDir: saveDir,
        )..accepted = true;
        _pending[transferId] = rec;
        _touchTransfer(rec);
      }
    }

    await _sendJson(req.response, HttpStatus.ok, <String, dynamic>{
      'accept': accepted,
    });
  }

  void _touchTransfer(_PendingHttpTransfer rec) {
    rec.idleTimer?.cancel();
    rec.idleTimer = Timer(_idleTimeout, () {
      if (_pending[rec.transferId] == rec) {
        _pending.remove(rec.transferId);
        onTransferError(rec.transferId, '传输超时');
      }
    });
  }

  Future<void> _handleUpload(
    HttpRequest req,
    String transferId,
    int index,
  ) async {
    final rec = _pending[transferId];
    if (rec == null || !rec.accepted) {
      req.response.statusCode = HttpStatus.notFound;
      await req.response.close();
      return;
    }
    if (index < 0 || index >= rec.files.length) {
      req.response.statusCode = HttpStatus.badRequest;
      await req.response.close();
      return;
    }

    final state = rec.uploadStates[index];
    if (state == 'complete') {
      await _sendJson(req.response, HttpStatus.ok, <String, dynamic>{
        'ok': true,
        'duplicate': true,
      });
      return;
    }
    if (state == 'uploading') {
      req.response.statusCode = HttpStatus.conflict;
      req.response.headers.set('X-LanDrop-Error', 'upload_in_progress');
      await req.response.close();
      return;
    }

    final fileMeta = rec.files[index];
    final resolved = safeTarget(rec.saveDir, fileMeta.name);
    if (resolved == null) {
      req.response.statusCode = HttpStatus.badRequest;
      await req.response.close();
      return;
    }

    rec.uploadStates[index] = 'uploading';
    _touchTransfer(rec);

    final targetDir = Directory(p.dirname(resolved));
    await targetDir.create(recursive: true);
    final partPath = p.join(
      targetDir.path,
      '.${p.basename(resolved)}.${_uuid.v4()}.landrop-part',
    );
    final partFile = File(partPath);
    final sink = partFile.openWrite();
    var received = 0;

    try {
      await for (final chunk in req) {
        received += chunk.length;
        if (fileMeta.size >= 0 && received > fileMeta.size) {
          throw StateError('文件超出声明大小');
        }
        sink.add(chunk);
        final prev = rec.fileReceived[index] ?? 0;
        rec.fileReceived[index] = received;
        rec.totalReceived += (received - prev);
        _touchTransfer(rec);

        final now = DateTime.now();
        if (now.difference(rec.lastProgressAt) >=
                LanDropConstants.progressInterval ||
            received >= fileMeta.size) {
          rec.lastProgressAt = now;
          onProgress(
            transferId,
            index,
            fileMeta.name,
            received,
            fileMeta.size,
            rec.totalReceived,
            rec.totalSize,
          );
        }
      }
      await sink.flush();
      await sink.close();

      if (fileMeta.size >= 0 && received != fileMeta.size) {
        throw StateError('文件未完整上传 ($received/${fileMeta.size})');
      }

      final finalPath = uniqueFilePath(resolved);
      await partFile.rename(finalPath);
      rec.uploadStates[index] = 'complete';
      onFileDone(transferId, index, fileMeta.name, finalPath, received);

      final allDone = rec.uploadStates.values
              .where((s) => s == 'complete')
              .length >=
          rec.files.length;
      if (allDone) {
        rec.idleTimer?.cancel();
        _pending.remove(transferId);
        onTransferDone(transferId, rec.saveDir);
      }

      await _sendJson(req.response, HttpStatus.ok, <String, dynamic>{
        'ok': true,
        'name': p.basename(finalPath),
        'size': received,
      });
    } catch (e) {
      await sink.close();
      try {
        if (partFile.existsSync()) partFile.deleteSync();
      } catch (_) {}
      rec.uploadStates.remove(index);
      req.response.statusCode = HttpStatus.badRequest;
      req.response.write(e.toString());
      await req.response.close();
    }
  }
}
