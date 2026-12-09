import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../core/constants.dart';
import '../core/models/models.dart';
import '../core/protocol/discovery_service.dart';
import '../core/protocol/ldx_client.dart';
import '../core/protocol/ldx_server.dart';
import '../core/protocol/transfer_client.dart';
import '../core/protocol/transfer_server.dart';
import '../core/storage/app_storage.dart';
import '../l10n/app_strings.dart';

/// 待用户确认的入站 Offer 请求包装。
class PendingOfferRequest {
  PendingOfferRequest(this.offer, this._completer);

  final IncomingOffer offer;
  final Completer<bool> _completer;

  void respond(bool accept) {
    if (!_completer.isCompleted) {
      _completer.complete(accept);
    }
  }
}

/// LanDrop 移动端核心控制器：串联发现、HTTP、LDX/1 协议与 UI 状态。
class LanDropController extends ChangeNotifier {
  static const _uuid = Uuid();

  final AppStorage _storage = AppStorage();
  late final DiscoveryService _discovery;
  late final TransferHttpServer _httpServer;
  late final TransferHttpClient _httpClient;
  late final LdxServer _ldxServer;

  bool _initialized = false;
  bool _scanning = false;
  bool _autoAccept = false;
  ThemeMode _themeMode = ThemeMode.system;
  AppLanguage _language = AppLanguage.system;
  Map<String, bool> _historyGridModes = <String, bool>{
    'files': false,
    'images': true,
    'texts': false,
  };
  String _saveDir = '';
  List<String> _localIps = const <String>[];
  List<PeerDevice> _peers = const <PeerDevice>[];
  List<TextMessageRecord> _messages = <TextMessageRecord>[];
  List<FileHistoryRecord> _fileHistory = <FileHistoryRecord>[];

  final Map<String, ActiveTransfer> _transfers = <String, ActiveTransfer>{};
  final Map<String, LdxTransferClient> _ldxSenders =
      <String, LdxTransferClient>{};
  final Map<String, bool> _httpCancelFlags = <String, bool>{};
  final List<PendingOfferRequest> _pendingOffers = <PendingOfferRequest>[];
  final Map<String, String> _incomingPeerNames = <String, String>{};

  Timer? _scanTimer;

  bool get initialized => _initialized;
  bool get isScanning => _scanning;
  bool get autoAccept => _autoAccept;
  ThemeMode get themeMode => _themeMode;
  AppLanguage get language => _language;
  Locale? get locale => _language.locale;
  AppStrings get strings => AppStrings.fromLanguage(_language);
  bool isHistoryGridMode(String tabKey) => _historyGridModes[tabKey] ?? false;
  LocalIdentity get identity => _storage.getIdentity();
  String get saveDir => _saveDir;
  List<String> get localIps => _localIps;
  int get httpPort => _httpServer.port;
  int get ldxPort => _ldxServer.port;
  List<PeerDevice> get peers => _peers;
  List<TextMessageRecord> get messages => _messages;
  List<FileHistoryRecord> get fileHistory => _fileHistory;
  List<ActiveTransfer> get activeTransfers => _transfers.values.toList();
  PendingOfferRequest? get currentPendingOffer =>
      _pendingOffers.isNotEmpty ? _pendingOffers.first : null;

  /// 收到新文本消息时用于触发界面轻提示。
  void Function(TextMessageRecord record)? onNewTextToast;

  /// 通用状态轻提示（如自动接收文件时提醒用户）。
  void Function(String message)? onInfoToast;

  Future<void> init() async {
    if (_initialized) return;
    await _storage.init();
    _autoAccept = _storage.getAutoAccept();
    _themeMode = _parseThemeMode(_storage.getThemeMode());
    _language = AppLanguage.fromStorage(_storage.getLanguage());
    _historyGridModes = _storage.getHistoryGridModes();
    _saveDir = await _storage.getSaveDir();
    _messages = _storage.loadMessages();
    _fileHistory = _storage.loadFileHistory();
    _localIps = await listLocalLanIpv4s();

    _ldxServer = LdxServer(
      getIdentity: _storage.getIdentity,
      getSaveDir: _storage.getSaveDir,
      onOffer: _handleIncomingOffer,
      onPeerDiscovered: _registerDiscoveredPeer,
      onProgress: _handleIncomingProgress,
      onFileDone: _handleIncomingFileDone,
      onTransferDone: _handleIncomingTransferDone,
      onTransferPaused: (transferId) {
        _updateTransfer(transferId, (t) => t.copyWith(status: TransferStatus.paused));
      },
      onTransferCanceled: (transferId, _) {
        _updateTransfer(
          transferId,
          (t) => t.copyWith(status: TransferStatus.canceled),
        );
        _scheduleTransferCleanup(transferId);
      },
      onTransferError: (transferId, _, message) {
        _updateTransfer(
          transferId,
          (t) => t.copyWith(status: TransferStatus.failed, errorMessage: message),
        );
      },
    );

    _httpServer = TransferHttpServer(
      getIdentity: _storage.getIdentity,
      getSaveDir: _storage.getSaveDir,
      getLdxPort: () => _ldxServer.port,
      onOffer: _handleIncomingOffer,
      onPeerSniffed: _registerDiscoveredPeer,
      onMessage: _handleIncomingMessage,
      onProgress: _handleIncomingProgress,
      onFileDone: _handleIncomingFileDone,
      onTransferDone: _handleIncomingTransferDone,
      onTransferError: (transferId, reason) {
        _updateTransfer(
          transferId,
          (t) => t.copyWith(status: TransferStatus.failed, errorMessage: reason),
        );
      },
    );

    _httpClient = TransferHttpClient(
      getIdentity: _storage.getIdentity,
      getLocalTransferPort: () => _httpServer.port,
    );

    _discovery = DiscoveryService(
      getIdentity: _storage.getIdentity,
      getTransferPort: () => _httpServer.port,
      onPeersChanged: (nextPeers) {
        _peers = nextPeers;
        notifyListeners();
      },
    );

    await _ldxServer.start();
    await _httpServer.start();
    await _discovery.start();

    _initialized = true;
    notifyListeners();

    // 首次启动即执行一次子网主动扫描，并每 15 秒刷新一次（兼容 iOS 无广播场景）。
    unawaited(scanSubnet());
    _scanTimer = Timer.periodic(
      const Duration(seconds: 15),
      (_) => unawaited(scanSubnet()),
    );
  }

  @override
  void dispose() {
    _scanTimer?.cancel();
    unawaited(_discovery.stop());
    unawaited(_httpServer.stop());
    unawaited(_ldxServer.stop());
    super.dispose();
  }

  Future<void> updateDeviceName(String name) async {
    await _storage.setDeviceName(name);
    await _discovery.announceNow();
    notifyListeners();
  }

  Future<void> setAutoAccept(bool value) async {
    if (_autoAccept == value) return;
    _autoAccept = value;
    await _storage.setAutoAccept(value);
    notifyListeners();
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    if (_themeMode == mode) return;
    _themeMode = mode;
    final raw = switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      ThemeMode.system => 'system',
    };
    await _storage.setThemeMode(raw);
    notifyListeners();
  }

  Future<void> setLanguage(AppLanguage lang) async {
    if (_language == lang) return;
    _language = lang;
    await _storage.setLanguage(lang.storageKey);
    notifyListeners();
  }

  static ThemeMode _parseThemeMode(String raw) {
    switch (raw) {
      case 'light':
        return ThemeMode.light;
      case 'dark':
        return ThemeMode.dark;
      default:
        return ThemeMode.system;
    }
  }

  Future<void> toggleHistoryViewMode(String tabKey) async {
    final next = !(_historyGridModes[tabKey] ?? false);
    _historyGridModes = <String, bool>{
      ..._historyGridModes,
      tabKey: next,
    };
    await _storage.setHistoryGridModes(_historyGridModes);
    notifyListeners();
  }

  Future<void> refreshNetwork() async {
    _localIps = await listLocalLanIpv4s();
    await _discovery.announceNow();
    notifyListeners();
    await scanSubnet();
  }

  /// App 从后台/锁屏恢复到前台时调用（关键：iOS 后台会回收 listening socket）。
  bool _resumingNetwork = false;
  Future<void> onAppResumed() async {
    if (!_initialized || _resumingNetwork) return;
    _resumingNetwork = true;
    try {
      final hasActiveTransfer = _transfers.values.any(
        (t) =>
            t.status == TransferStatus.waiting ||
            t.status == TransferStatus.transferring ||
            t.status == TransferStatus.paused,
      );
      if (!hasActiveTransfer) {
        // 释放可能已被 iOS 回收的僵尸监听句柄，重新绑定 45673 / 45672 / 45671
        await _discovery.stop(sendBye: false);
        await _httpServer.stop();
        await _ldxServer.stop();
        await _ldxServer.start();
        await _httpServer.start();
        await _discovery.start();
      }
      _localIps = await listLocalLanIpv4s();
      await _discovery.announceNow();
      notifyListeners();
      unawaited(scanSubnet());
    } finally {
      _resumingNetwork = false;
    }
  }

  /// 并发探测同网段 /24 主机的 45672 端口 `/whoami`。
  Future<void> scanSubnet() async {
    if (_scanning) return;
    _scanning = true;
    notifyListeners();
    try {
      _localIps = await listLocalLanIpv4s();
      final hosts = await listSubnetProbeHosts();
      const concurrency = 48;
      var cursor = 0;

      Future<void> worker() async {
        while (cursor < hosts.length) {
          final host = hosts[cursor++];
          final info = await _httpClient.probeWhoami(
            host,
            timeout: const Duration(milliseconds: 900),
          );
          if (info != null && info.id != identity.id) {
            _discovery.upsertPeer(
              id: info.id,
              name: info.name,
              host: info.host,
              port: info.port,
              platform: info.platform,
              ldxPort: info.ldxPort,
              capabilities: info.capabilities,
              ttl: LanDropConstants.activePeerTtl,
              reachability: PeerReachability.reachable,
            );
          }
        }
      }

      await Future.wait(
        List<Future<void>>.generate(
          hosts.length < concurrency ? hosts.length : concurrency,
          (_) => worker(),
        ),
      );
    } finally {
      _scanning = false;
      notifyListeners();
    }
  }

  /// 手动输入 IP（支持 `192.168.1.10` 或 `192.168.1.10:45672`）。
  Future<String?> addManualPeer(String rawInput) async {
    final s = strings;
    final trimmed = rawInput.trim();
    if (trimmed.isEmpty) {
      return s.t('请输入设备 IP 地址', '請輸入裝置 IP 位址', 'Please enter a device IP address');
    }
    var host = trimmed;
    var port = LanDropConstants.transferPort;
    if (trimmed.contains(':')) {
      final parts = trimmed.split(':');
      host = parts[0].trim();
      port = int.tryParse(parts[1].trim()) ?? LanDropConstants.transferPort;
    }

    final info = await _httpClient.probeWhoami(
      host,
      port: port,
      timeout: const Duration(seconds: 4),
    );
    if (info == null) {
      return s.t(
        '无法连接 $host:$port，请确认两台设备在同一 Wi-Fi 且对端已打开 LanDrop',
        '無法連線 $host:$port，請確認兩台裝置在同一 Wi-Fi 且對端已開啟 LanDrop',
        'Cannot connect to $host:$port. Ensure both devices are on the same Wi-Fi with LanDrop open.',
      );
    }
    if (info.id == identity.id) {
      return s.t(
        '这是本机地址，请输入其他设备的 IP',
        '這是本機位址，請輸入其他裝置的 IP',
        'This is your own device address. Enter another device\'s IP.',
      );
    }
    _discovery.upsertPeer(
      id: info.id,
      name: info.name,
      host: info.host,
      port: info.port,
      platform: info.platform,
      ldxPort: info.ldxPort,
      capabilities: info.capabilities,
      manual: true,
      reachability: PeerReachability.reachable,
    );
    return null;
  }

  void removeManualPeer(String peerId) {
    _discovery.removePeer(peerId);
  }

  /// 发送文本消息。
  Future<String?> sendText(PeerDevice peer, String text) async {
    final s = strings;
    final content = text.trim();
    if (content.isEmpty) {
      return s.t('消息不能为空', '訊息不能為空', 'Message cannot be empty');
    }
    try {
      await _httpClient.sendMessage(peer: peer, text: content);
      final record = TextMessageRecord(
        id: _uuid.v4(),
        direction: 'sent',
        peerName: peer.name,
        text: content,
        timestampMs: DateTime.now().millisecondsSinceEpoch,
      );
      _messages = await _storage.addMessage(record);
      notifyListeners();
      return null;
    } catch (e) {
      return s.t('发送文本失败：$e', '傳送文字失敗：$e', 'Failed to send text: $e');
    }
  }

  /// 发送文件/图片：先探活获取最新 capabilities，支持 `ldx-stream-v1` 则走 LDX/1，否则自动回退 HTTP。
  Future<String?> sendFiles(PeerDevice peer, List<String> filePaths) async {
    final s = strings;
    final metas = <TransferFileMeta>[];
    for (final path in filePaths) {
      final file = File(path);
      if (!file.existsSync()) continue;
      metas.add(TransferFileMeta(
        name: p.basename(path),
        size: file.lengthSync(),
        localPath: path,
      ));
    }
    if (metas.isEmpty) {
      return s.t('没有可发送的有效文件', '沒有可傳送的有效檔案', 'No valid files to send');
    }

    final probed = await _httpClient.probeWhoami(
      peer.host,
      port: peer.port,
      timeout: const Duration(seconds: 4),
    );
    if (probed == null) {
      return s.t(
        '无法连接 ${peer.name} (${peer.host}:${peer.port})',
        '無法連線 ${peer.name} (${peer.host}:${peer.port})',
        'Cannot connect to ${peer.name} (${peer.host}:${peer.port})',
      );
    }

    final useLdx = probed.supportsLdx;
    final transferId = _uuid.v4();
    final totalSize = metas.fold<int>(0, (s, f) => s + f.size);

    _transfers[transferId] = ActiveTransfer(
      transferId: transferId,
      peerName: peer.name,
      direction: TransferDirection.send,
      totalSize: totalSize,
      transferredBytes: 0,
      fileCount: metas.length,
      currentFileName: metas.first.name,
      status: TransferStatus.waiting,
      viaLdx: useLdx,
    );
    notifyListeners();
    _syncWakelock();

    try {
      if (useLdx) {
        final client = LdxTransferClient(
          host: peer.host,
          port: probed.ldxPort!,
          transferId: transferId,
          files: metas,
          identity: identity,
          localTransferPort: _httpServer.port,
          onProgress: (index, name, fileSent, fileSize, totalSent, total) {
            _updateTransfer(
              transferId,
              (t) => t.copyWith(
                transferredBytes: totalSent,
                currentFileName: name,
                status: t.status == TransferStatus.paused
                    ? TransferStatus.paused
                    : TransferStatus.transferring,
              ),
            );
          },
          onStateChanged: (status) {
            _updateTransfer(transferId, (t) => t.copyWith(status: status));
          },
        );
        _ldxSenders[transferId] = client;
        final result = await client.run();
        _ldxSenders.remove(transferId);

        if (result.canceled) {
          _updateTransfer(
            transferId,
            (t) => t.copyWith(status: TransferStatus.canceled),
          );
          _scheduleTransferCleanup(transferId);
          return null;
        }
        if (!result.accepted) {
          final declinedMsg = result.error ??
              s.t('对方拒绝了接收请求', '對方拒絕了接收請求', 'Transfer declined by receiver');
          _updateTransfer(
            transferId,
            (t) => t.copyWith(
              status: TransferStatus.failed,
              errorMessage: declinedMsg,
            ),
          );
          return declinedMsg;
        }
        if (result.error != null) {
          _updateTransfer(
            transferId,
            (t) => t.copyWith(
              status: TransferStatus.failed,
              errorMessage: result.error,
            ),
          );
          return result.error;
        }
      } else {
        _httpCancelFlags[transferId] = false;
        final accepted = await _httpClient.sendFilesHttp(
          peer: peer,
          transferId: transferId,
          files: metas,
          isCanceled: () => _httpCancelFlags[transferId] == true,
          onProgress: (index, name, fileSent, fileSize, totalSent, total) {
            _updateTransfer(
              transferId,
              (t) => t.copyWith(
                transferredBytes: totalSent,
                currentFileName: name,
                status: TransferStatus.transferring,
              ),
            );
          },
        );
        _httpCancelFlags.remove(transferId);
        if (!accepted) {
          final declinedMsg =
              s.t('对方拒绝了接收请求', '對方拒絕了接收請求', 'Transfer declined by receiver');
          _updateTransfer(
            transferId,
            (t) => t.copyWith(
              status: TransferStatus.failed,
              errorMessage: declinedMsg,
            ),
          );
          return declinedMsg;
        }
      }

      _updateTransfer(
        transferId,
        (t) => t.copyWith(
          transferredBytes: totalSize,
          status: TransferStatus.completed,
        ),
      );
      for (final m in metas) {
        _fileHistory = await _storage.addFileHistory(FileHistoryRecord(
          id: _uuid.v4(),
          direction: 'sent',
          peerName: peer.name,
          fileName: m.name,
          filePath: m.localPath ?? '',
          size: m.size,
          timestampMs: DateTime.now().millisecondsSinceEpoch,
        ));
      }
      notifyListeners();
      _scheduleTransferCleanup(transferId);
      return null;
    } catch (e) {
      _ldxSenders.remove(transferId);
      _httpCancelFlags.remove(transferId);
      _updateTransfer(
        transferId,
        (t) => t.copyWith(
          status: TransferStatus.failed,
          errorMessage: e.toString(),
        ),
      );
      return s.t('发送失败：$e', '傳送失敗：$e', 'Send failed: $e');
    } finally {
      _syncWakelock();
    }
  }

  void pauseTransfer(String transferId) {
    _ldxSenders[transferId]?.pause();
  }

  void resumeTransfer(String transferId) {
    _ldxSenders[transferId]?.resume();
  }

  void cancelTransfer(String transferId) {
    final ldxSender = _ldxSenders[transferId];
    if (ldxSender != null) {
      ldxSender.cancel();
      return;
    }
    if (_httpCancelFlags.containsKey(transferId)) {
      _httpCancelFlags[transferId] = true;
      return;
    }
    if (_ldxServer.cancelTransfer(transferId)) {
      return;
    }
    _transfers.remove(transferId);
    notifyListeners();
    _syncWakelock();
  }

  void dismissTransfer(String transferId) {
    _transfers.remove(transferId);
    notifyListeners();
  }

  Future<void> deleteFileHistory(
    Set<String> ids, {
    bool deleteLocalFiles = false,
  }) async {
    _fileHistory = await _storage.deleteFileHistoryByIds(
      ids,
      deleteLocalFiles: deleteLocalFiles,
    );
    notifyListeners();
  }

  Future<void> deleteMessages(Set<String> ids) async {
    _messages = await _storage.deleteMessagesByIds(ids);
    notifyListeners();
  }

  Future<void> clearHistory() async {
    await _storage.clearHistory();
    _messages = <TextMessageRecord>[];
    _fileHistory = <FileHistoryRecord>[];
    notifyListeners();
  }

  // ---- 入站回调 ----

  void _registerDiscoveredPeer(PeerDevice peer) {
    _discovery.upsertPeer(
      id: peer.id,
      name: peer.name,
      host: peer.host,
      port: peer.port,
      platform: peer.platform,
      ttl: LanDropConstants.activePeerTtl,
    );
  }

  Future<bool> _handleIncomingOffer(IncomingOffer offer) async {
    _incomingPeerNames[offer.transferId] = offer.senderName;

    final s = strings;
    bool accepted;
    if (_autoAccept) {
      accepted = true;
      final summary = offer.files.length == 1
          ? offer.files.first.name
          : s.t(
              '${offer.files.length} 个文件',
              '${offer.files.length} 個檔案',
              '${offer.files.length} file(s)',
            );
      onInfoToast?.call(
        s.t(
          '已自动接收来自 ${offer.senderName} 的 $summary',
          '已自動接收來自 ${offer.senderName} 的 $summary',
          'Auto-accepted $summary from ${offer.senderName}',
        ),
      );
    } else {
      final completer = Completer<bool>();
      final req = PendingOfferRequest(offer, completer);
      _pendingOffers.add(req);
      notifyListeners();

      accepted = await completer.future
          .timeout(LanDropConstants.offerTimeout, onTimeout: () => false);
      _pendingOffers.remove(req);
    }

    if (accepted) {
      _transfers[offer.transferId] = ActiveTransfer(
        transferId: offer.transferId,
        peerName: offer.senderName,
        direction: TransferDirection.receive,
        totalSize: offer.totalSize,
        transferredBytes: 0,
        fileCount: offer.files.length,
        currentFileName: offer.files.isNotEmpty
            ? offer.files.first.name
            : s.t('文件', '檔案', 'File'),
        status: TransferStatus.transferring,
        viaLdx: offer.viaLdx,
      );
      _syncWakelock();
    }
    notifyListeners();
    return accepted;
  }

  void _handleIncomingMessage(String senderName, String text, int timestampMs) {
    final record = TextMessageRecord(
      id: _uuid.v4(),
      direction: 'received',
      peerName: senderName,
      text: text,
      timestampMs: timestampMs,
    );
    unawaited(_storage.addMessage(record).then((updated) {
      _messages = updated;
      notifyListeners();
      onNewTextToast?.call(record);
    }));
  }

  void _handleIncomingProgress(
    String transferId,
    int index,
    String fileName,
    int fileReceived,
    int fileSize,
    int totalReceived,
    int totalSize,
  ) {
    _updateTransfer(
      transferId,
      (t) => t.copyWith(
        transferredBytes: totalReceived,
        currentFileName: fileName,
        status: TransferStatus.transferring,
      ),
    );
  }

  void _handleIncomingFileDone(
    String transferId,
    int index,
    String fileName,
    String savedPath,
    int size,
  ) {
    final peerName = _incomingPeerNames[transferId] ??
        strings.t('局域网设备', '區域網路裝置', 'LAN Device');
    unawaited(_storage
        .addFileHistory(FileHistoryRecord(
          id: _uuid.v4(),
          direction: 'received',
          peerName: peerName,
          fileName: fileName,
          filePath: savedPath,
          size: size,
          timestampMs: DateTime.now().millisecondsSinceEpoch,
        ))
        .then((updated) {
      _fileHistory = updated;
      notifyListeners();
    }));
  }

  void _handleIncomingTransferDone(String transferId, String saveDir) {
    _updateTransfer(
      transferId,
      (t) => t.copyWith(
        transferredBytes: t.totalSize,
        status: TransferStatus.completed,
      ),
    );
    _scheduleTransferCleanup(transferId);
    _syncWakelock();
  }

  void _updateTransfer(
    String transferId,
    ActiveTransfer Function(ActiveTransfer current) transform,
  ) {
    final cur = _transfers[transferId];
    if (cur == null) return;
    _transfers[transferId] = transform(cur);
    notifyListeners();
  }

  void _scheduleTransferCleanup(String transferId) {
    Timer(const Duration(seconds: 4), () {
      final cur = _transfers[transferId];
      if (cur != null &&
          (cur.status == TransferStatus.completed ||
              cur.status == TransferStatus.canceled)) {
        _transfers.remove(transferId);
        notifyListeners();
      }
    });
  }

  void _syncWakelock() {
    final busy = _transfers.values.any(
      (t) =>
          t.status == TransferStatus.transferring ||
          t.status == TransferStatus.waiting,
    );
    unawaited(WakelockPlus.toggle(enable: busy).catchError((_) {}));
  }
}
