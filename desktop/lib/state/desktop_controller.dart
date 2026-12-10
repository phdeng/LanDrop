import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../core/constants.dart';
import '../core/desktop/desktop_integration.dart';
import '../core/models/models.dart';
import '../core/protocol/discovery_service.dart';
import '../core/protocol/ldx_client.dart';
import '../core/protocol/ldx_server.dart';
import '../core/protocol/path_expander.dart';
import '../core/protocol/path_safety.dart';
import '../core/protocol/transfer_client.dart';
import '../core/protocol/transfer_server.dart';
import '../core/storage/desktop_storage.dart';
import '../l10n/app_strings.dart';

class PendingOfferRequest {
  PendingOfferRequest(this.offer, this._completer);

  final IncomingOffer offer;
  final Completer<bool> _completer;

  void respond(bool accept) {
    if (!_completer.isCompleted) _completer.complete(accept);
  }
}

class _SpeedTracker {
  DateTime lastTime = DateTime.now();
  int lastBytes = 0;
  double smoothedBps = 0;

  ({double bps, int? eta}) sample(int currentBytes, int totalSize) {
    final now = DateTime.now();
    final elapsedMs = now.difference(lastTime).inMilliseconds;
    if (elapsedMs >= 150) {
      final delta = currentBytes - lastBytes;
      if (delta >= 0) {
        final instant = delta * 1000.0 / elapsedMs;
        smoothedBps = smoothedBps == 0 ? instant : (smoothedBps * 0.65 + instant * 0.35);
      }
      lastTime = now;
      lastBytes = currentBytes;
    }
    final remaining = totalSize - currentBytes;
    final eta = (smoothedBps > 1 && remaining > 0)
        ? (remaining / smoothedBps).ceil()
        : null;
    return (bps: smoothedBps, eta: eta);
  }
}

/// LanDrop 桌面端核心控制器：1:1 复刻 Electron 主进程全部能力。
class DesktopController extends ChangeNotifier {
  static const _uuid = Uuid();

  final DesktopStorage _storage = DesktopStorage();
  late final DiscoveryService _discovery;
  late final TransferHttpServer _httpServer;
  late final TransferHttpClient _httpClient;
  late final LdxServer _ldxServer;

  bool _initialized = false;
  bool _scanning = false;
  bool _autoAccept = false;
  bool _openAtLogin = false;
  bool _screenshotShortcutEnabled = true;
  bool _autoSwitchOnIncoming = true;
  bool _bringWindowToFrontOnIncoming = false;
  int _inboxLastReadAtMs = 0;
  int _maxConcurrent = LanDropConstants.defaultConcurrentTransfers;
  ThemeMode _themeMode = ThemeMode.system;
  AppLanguage _language = AppLanguage.system;
  final ValueNotifier<ThemeMode> themeModeNotifier =
      ValueNotifier<ThemeMode>(ThemeMode.system);
  final ValueNotifier<Locale?> localeNotifier = ValueNotifier<Locale?>(null);

  List<FileHistoryRecord>? _cachedHistoryRef;
  List<FileHistoryRecord> _cachedDocHistory = const <FileHistoryRecord>[];
  List<FileHistoryRecord> _cachedImageHistory = const <FileHistoryRecord>[];
  List<TextMessageRecord>? _cachedInboxMsgRef;
  List<FileHistoryRecord>? _cachedInboxFileRef;
  List<IncomingFeedItem> _cachedIncomingFeed = const <IncomingFeedItem>[];
  Timer? _incomingNotifyDebounce;
  IncomingFeedItem? _pendingIncomingItem;
  Map<String, bool> _historyGridModes = <String, bool>{
    'files': false,
    'images': true,
    'texts': false,
  };

  List<String> _localIps = const <String>[];
  List<PeerDevice> _remotePeers = const <PeerDevice>[];
  String _selectedPeerId = LanDropConstants.localPeerId;
  List<TextMessageRecord> _messages = <TextMessageRecord>[];
  List<FileHistoryRecord> _fileHistory = <FileHistoryRecord>[];

  int _unreadMessages = 0;
  int _unreadFiles = 0;

  final Map<String, ActiveTransfer> _transfers = <String, ActiveTransfer>{};
  final Map<String, _SpeedTracker> _speedTrackers = <String, _SpeedTracker>{};
  final Map<String, LdxTransferClient> _ldxSenders =
      <String, LdxTransferClient>{};
  final Map<String, bool> _httpCancelFlags = <String, bool>{};
  final List<PendingOfferRequest> _pendingOffers = <PendingOfferRequest>[];
  final Map<String, String> _incomingPeerNames = <String, String>{};

  int _runningSlots = 0;
  final List<Completer<void>> _slotWaiters = <Completer<void>>[];
  Timer? _scanTimer;

  // ---- 对外只读状态 ----
  bool get initialized => _initialized;
  bool get isScanning => _scanning;
  bool get autoAccept => _autoAccept;
  bool get openAtLogin => _openAtLogin;
  bool get screenshotShortcutEnabled => _screenshotShortcutEnabled;
  bool get autoSwitchOnIncoming => _autoSwitchOnIncoming;
  bool get bringWindowToFrontOnIncoming => _bringWindowToFrontOnIncoming;
  int get inboxLastReadAtMs => _inboxLastReadAtMs;
  int get maxConcurrent => _maxConcurrent;
  ThemeMode get themeMode => _themeMode;
  AppLanguage get language => _language;
  Locale? get locale => _language.locale;
  AppStrings get strings => AppStrings.fromLanguage(_language);
  bool isHistoryGridMode(String tabKey) => _historyGridModes[tabKey] ?? false;

  LocalIdentity get identity => _storage.getIdentity();
  String get downloadDir => _storage.getDownloadDir();
  String get dataDir => _storage.dataDir;
  List<String> get localIps => _localIps;
  int get httpPort => _httpServer.port;
  int get ldxPort => _ldxServer.port;

  PeerDevice get localPeer => PeerDevice(
        id: LanDropConstants.localPeerId,
        name: strings.localDevice,
        host: '127.0.0.1',
        port: 0,
        platform: identity.platform,
        reachability: PeerReachability.reachable,
        manual: true,
        expiresAt: null,
      );

  /// 完整设备列表：「本机」永远排第一，其后按设备名排序。
  List<PeerDevice> get allPeers => <PeerDevice>[localPeer, ..._remotePeers];
  List<PeerDevice> get remotePeers => _remotePeers;

  PeerDevice get selectedPeer {
    for (final p in allPeers) {
      if (p.id == _selectedPeerId) return p;
    }
    return localPeer;
  }

  List<TextMessageRecord> get messages => _messages;
  List<FileHistoryRecord> get fileHistory => _fileHistory;

  void _ensureHistoryPartitioned() {
    if (identical(_cachedHistoryRef, _fileHistory)) return;
    _cachedHistoryRef = _fileHistory;
    final docs = <FileHistoryRecord>[];
    final imgs = <FileHistoryRecord>[];
    for (final item in _fileHistory) {
      if (item.isImage) {
        imgs.add(item);
      } else {
        docs.add(item);
      }
    }
    _cachedDocHistory = List<FileHistoryRecord>.unmodifiable(docs);
    _cachedImageHistory = List<FileHistoryRecord>.unmodifiable(imgs);
  }

  List<FileHistoryRecord> get docHistory {
    _ensureHistoryPartitioned();
    return _cachedDocHistory;
  }

  List<FileHistoryRecord> get imageHistory {
    _ensureHistoryPartitioned();
    return _cachedImageHistory;
  }

  /// 聚合入站新消息流（文本 + 图片 + 文件按时间倒序，缓存最近 120 条）。
  List<IncomingFeedItem> get incomingFeed {
    if (identical(_cachedInboxMsgRef, _messages) &&
        identical(_cachedInboxFileRef, _fileHistory)) {
      return _cachedIncomingFeed;
    }
    _cachedInboxMsgRef = _messages;
    _cachedInboxFileRef = _fileHistory;
    final items = <IncomingFeedItem>[];
    for (final m in _messages) {
      if (m.direction == 'received') {
        items.add(IncomingFeedItem(
          id: m.id,
          type: IncomingItemType.text,
          peerName: m.peerName,
          timestampMs: m.timestampMs,
          text: m.text,
        ));
      }
    }
    for (final f in _fileHistory) {
      if (f.direction == 'received') {
        items.add(IncomingFeedItem(
          id: f.id,
          type: f.isImage ? IncomingItemType.image : IncomingItemType.file,
          peerName: f.peerName,
          timestampMs: f.timestampMs,
          fileName: f.fileName,
          filePath: f.filePath,
          size: f.size,
        ));
      }
    }
    items.sort((a, b) => b.timestampMs.compareTo(a.timestampMs));
    _cachedIncomingFeed = List<IncomingFeedItem>.unmodifiable(
      items.length > 120 ? items.sublist(0, 120) : items,
    );
    return _cachedIncomingFeed;
  }

  int get unreadInboxCount {
    var count = 0;
    for (final item in incomingFeed) {
      if (item.timestampMs > _inboxLastReadAtMs) {
        count++;
      } else {
        break;
      }
    }
    return count;
  }

  bool isIncomingUnread(IncomingFeedItem item) =>
      item.timestampMs > _inboxLastReadAtMs;

  void Function(String message)? onToast;
  void Function(String imagePath)? onScreenshotCaptured;
  void Function(IncomingFeedItem latest)? onIncomingContentArrived;
  List<ActiveTransfer> get transfers => _transfers.values.toList();
  int get activeTransferCount =>
      _transfers.values.where((t) => t.isActive).length;
  int get unreadTotal => _unreadMessages + _unreadFiles;
  int get unreadMessages => _unreadMessages;

  PendingOfferRequest? get currentPendingOffer =>
      _pendingOffers.isNotEmpty ? _pendingOffers.first : null;

  Future<void> init() async {
    if (_initialized) return;
    await _storage.init();
    _autoAccept = _storage.getAutoAccept();
    _openAtLogin = _storage.getOpenAtLogin();
    _screenshotShortcutEnabled = _storage.getScreenshotShortcutEnabled();
    _autoSwitchOnIncoming = _storage.getAutoSwitchOnIncoming();
    _bringWindowToFrontOnIncoming = _storage.getBringWindowToFrontOnIncoming();
    _inboxLastReadAtMs = _storage.getInboxLastReadAtMs();
    _maxConcurrent = _storage.getMaxConcurrent();
    _themeMode = _parseThemeMode(_storage.getThemeMode());
    _language = AppLanguage.fromStorage(_storage.getLanguage());
    themeModeNotifier.value = _themeMode;
    localeNotifier.value = _language.locale;
    _historyGridModes = _storage.getHistoryGridModes();
    _messages = _storage.loadMessages();
    _fileHistory = _storage.loadFileHistory();
    // 首次启用新消息页时将历史旧记录标记为已读，仅突出展示之后新到达的内容。
    if (_inboxLastReadAtMs == 0) {
      final latestTs = incomingFeed.isNotEmpty
          ? incomingFeed.first.timestampMs
          : DateTime.now().millisecondsSinceEpoch;
      _inboxLastReadAtMs = latestTs;
      await _storage.setInboxLastReadAtMs(latestTs);
    }
    _localIps = await listLocalLanIpv4s();

    _ldxServer = LdxServer(
      getIdentity: _storage.getIdentity,
      getSaveDir: () async => _storage.getDownloadDir(),
      onOffer: _handleIncomingOffer,
      onPeerDiscovered: _registerDiscoveredPeer,
      onProgress: _handleIncomingProgress,
      onFileDone: _handleIncomingFileDone,
      onTransferDone: _handleIncomingTransferDone,
      onTransferPaused: (id) =>
          _updateTransfer(id, (t) => t.copyWith(status: TransferStatus.paused, bytesPerSecond: 0, clearEta: true)),
      onTransferCanceled: (id, _) => _updateTransfer(
        id,
        (t) => t.copyWith(status: TransferStatus.canceled, bytesPerSecond: 0, clearEta: true),
      ),
      onTransferError: (id, _, msg) => _updateTransfer(
        id,
        (t) => t.copyWith(status: TransferStatus.failed, errorMessage: msg, bytesPerSecond: 0, clearEta: true),
      ),
    );

    _httpServer = TransferHttpServer(
      getIdentity: _storage.getIdentity,
      getSaveDir: () async => _storage.getDownloadDir(),
      getLdxPort: () => _ldxServer.port,
      onOffer: _handleIncomingOffer,
      onPeerSniffed: _registerDiscoveredPeer,
      onMessage: _handleIncomingMessage,
      onProgress: _handleIncomingProgress,
      onFileDone: _handleIncomingFileDone,
      onTransferDone: _handleIncomingTransferDone,
      onTransferError: (id, reason) => _updateTransfer(
        id,
        (t) => t.copyWith(status: TransferStatus.failed, errorMessage: reason),
      ),
    );

    _httpClient = TransferHttpClient(
      getIdentity: _storage.getIdentity,
      getLocalTransferPort: () => _httpServer.port,
    );

    _discovery = DiscoveryService(
      getIdentity: _storage.getIdentity,
      getTransferPort: () => _httpServer.port,
      onPeersChanged: (nextPeers) {
        _remotePeers = nextPeers;
        // 如果之前选在「本机」且首次发现了真实局域网设备，保持用户显式选择，不强跳
        notifyListeners();
      },
    );

    await _ldxServer.start();
    await _httpServer.start();
    await _discovery.start();

    // 初始化桌面快捷键截图
    await DesktopIntegration.configureScreenshotHotKey(
      enabled: _screenshotShortcutEnabled,
      onTriggered: () => unawaited(captureScreenshotToLocal()),
    );
    await _syncTrayMenuLanguage();

    _initialized = true;
    notifyListeners();

    unawaited(scanSubnet());
    _scanTimer = Timer.periodic(
      const Duration(seconds: 12),
      (_) => unawaited(scanSubnet()),
    );
  }

  @override
  void dispose() {
    _scanTimer?.cancel();
    _incomingNotifyDebounce?.cancel();
    themeModeNotifier.dispose();
    localeNotifier.dispose();
    unawaited(_discovery.stop());
    unawaited(_httpServer.stop());
    unawaited(_ldxServer.stop());
    super.dispose();
  }

  // ---- 设置操作 ----

  void selectPeer(String peerId) {
    if (_selectedPeerId == peerId) return;
    _selectedPeerId = peerId;
    notifyListeners();
  }

  void clearUnread() {
    if (_unreadMessages == 0 && _unreadFiles == 0) return;
    _unreadMessages = 0;
    _unreadFiles = 0;
    notifyListeners();
  }

  Future<void> updateDeviceName(String name) async {
    await _storage.setDeviceName(name);
    await _discovery.announceNow();
    notifyListeners();
  }

  Future<void> setDownloadDir(String dirPath) async {
    await _storage.setDownloadDir(dirPath);
    notifyListeners();
  }

  Future<void> setAutoAccept(bool value) async {
    _autoAccept = value;
    await _storage.setAutoAccept(value);
    notifyListeners();
  }

  Future<void> setAutoSwitchOnIncoming(bool value) async {
    if (_autoSwitchOnIncoming == value) return;
    _autoSwitchOnIncoming = value;
    await _storage.setAutoSwitchOnIncoming(value);
    notifyListeners();
  }

  Future<void> setBringWindowToFrontOnIncoming(bool value) async {
    if (_bringWindowToFrontOnIncoming == value) return;
    _bringWindowToFrontOnIncoming = value;
    await _storage.setBringWindowToFrontOnIncoming(value);
    notifyListeners();
  }

  Future<void> markAllInboxRead() async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final latestTs = incomingFeed.isNotEmpty
        ? incomingFeed.first.timestampMs
        : now;
    final nextTs = latestTs > now ? latestTs : now;
    if (_inboxLastReadAtMs >= nextTs && unreadInboxCount == 0) return;
    _inboxLastReadAtMs = nextTs;
    _unreadMessages = 0;
    _unreadFiles = 0;
    await _storage.setInboxLastReadAtMs(nextTs);
    notifyListeners();
  }

  void _scheduleIncomingArrival(IncomingFeedItem item) {
    _pendingIncomingItem = item;
    _incomingNotifyDebounce?.cancel();
    _incomingNotifyDebounce = Timer(const Duration(milliseconds: 280), () {
      final latest = _pendingIncomingItem;
      _pendingIncomingItem = null;
      if (latest != null) {
        onIncomingContentArrived?.call(latest);
      }
    });
  }

  Future<void> setOpenAtLogin(bool value) async {
    _openAtLogin = value;
    await _storage.setOpenAtLogin(value);
    await DesktopIntegration.setupLaunchAtStartup(enabled: value);
    notifyListeners();
  }

  Future<void> setScreenshotShortcutEnabled(bool value) async {
    _screenshotShortcutEnabled = value;
    await _storage.setScreenshotShortcutEnabled(value);
    await DesktopIntegration.configureScreenshotHotKey(
      enabled: value,
      onTriggered: () => unawaited(captureScreenshotToLocal()),
    );
    notifyListeners();
  }

  Future<void> setMaxConcurrent(int value) async {
    _maxConcurrent = value.clamp(1, LanDropConstants.maxConcurrentTransfers);
    await _storage.setMaxConcurrent(_maxConcurrent);
    notifyListeners();
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    if (_themeMode == mode) return;
    _themeMode = mode;
    themeModeNotifier.value = mode;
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
    localeNotifier.value = lang.locale;
    await _storage.setLanguage(lang.storageKey);
    await _syncTrayMenuLanguage();
    notifyListeners();
  }

  Future<void> _syncTrayMenuLanguage() async {
    final s = strings;
    await DesktopIntegration.updateTrayMenu(
      showLabel: s.trayShow,
      screenshotLabel: s.trayScreenshot,
      quitLabel: s.trayQuit,
    );
  }

  Future<void> toggleHistoryViewMode(String tabKey) async {
    final next = !(_historyGridModes[tabKey] ?? false);
    _historyGridModes = <String, bool>{..._historyGridModes, tabKey: next};
    await _storage.setHistoryGridModes(_historyGridModes);
    notifyListeners();
  }

  // ---- 局域网发现与手动 IP ----

  Future<void> refreshNetwork() async {
    _localIps = await listLocalLanIpv4s();
    await _discovery.announceNow();
    notifyListeners();
    await scanSubnet();
  }

  Future<void> scanSubnet() async {
    if (_scanning) return;
    _scanning = true;
    notifyListeners();
    try {
      _localIps = await listLocalLanIpv4s();
      final hosts = await listSubnetProbeHosts();
      const concurrency = 64;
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
        '无法连接 $host:$port，请确认对端已打开 LanDrop 且防火墙已放行',
        '無法連線 $host:$port，請確認對端已開啟 LanDrop 且防火牆已放行',
        'Cannot connect to $host:$port. Ensure LanDrop is open and allowed through the firewall.',
      );
    }
    if (info.id == identity.id) {
      return s.t('这是本机地址', '這是本機位址', 'This is your own device address');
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
    selectPeer(info.id);
    return null;
  }

  void removeManualPeer(String peerId) {
    _discovery.removePeer(peerId);
    if (_selectedPeerId == peerId) {
      _selectedPeerId = LanDropConstants.localPeerId;
    }
    notifyListeners();
  }

  // ---- 快捷截图到本机 ----

  Future<void> captureScreenshotToLocal() async {
    final saved = await DesktopIntegration.captureInteractiveScreenshot(
      downloadDir,
    );
    if (saved == null) return;
    final file = File(saved);
    final size = file.existsSync() ? file.lengthSync() : 0;
    _fileHistory = await _storage.addFileHistory(FileHistoryRecord(
      id: _uuid.v4(),
      direction: 'self',
      peerName: identity.name,
      fileName: p.basename(saved),
      filePath: saved,
      size: size,
      timestampMs: DateTime.now().millisecondsSinceEpoch,
    ));
    notifyListeners();
    await DesktopIntegration.copyImageFileToClipboard(saved);
    onScreenshotCaptured?.call(saved);
    onToast?.call(
      strings.t(
        '截图已保存到本机并加入发送区：${p.basename(saved)}',
        '截圖已儲存到本機並加入傳送區：${p.basename(saved)}',
        'Screenshot saved and added to send area: ${p.basename(saved)}',
      ),
    );
  }

  // ---- 发送文本 / 文件 / 文件夹（含「本机」本地保存分支） ----

  Future<String?> sendText(PeerDevice peer, String text) async {
    final s = strings;
    final content = text.trim();
    if (content.isEmpty) {
      return s.t('消息不能为空', '訊息不能為空', 'Message cannot be empty');
    }

    if (peer.isLocal) {
      _messages = await _storage.addMessage(TextMessageRecord(
        id: _uuid.v4(),
        direction: 'self',
        peerName: identity.name,
        text: content,
        timestampMs: DateTime.now().millisecondsSinceEpoch,
      ));
      notifyListeners();
      return null;
    }

    try {
      await _httpClient.sendMessage(peer: peer, text: content);
      _messages = await _storage.addMessage(TextMessageRecord(
        id: _uuid.v4(),
        direction: 'sent',
        peerName: peer.name,
        text: content,
        timestampMs: DateTime.now().millisecondsSinceEpoch,
      ));
      notifyListeners();
      return null;
    } catch (e) {
      return s.t('发送文本失败：$e', '傳送文字失敗：$e', 'Failed to send text: $e');
    }
  }

  Future<String?> sendPaths(PeerDevice peer, List<String> rawPaths) async {
    final s = strings;
    final metas = await expandPathsForTransfer(rawPaths);
    if (metas.isEmpty) {
      return s.t('没有可发送的有效文件', '沒有可傳送的有效檔案', 'No valid files to send');
    }

    // 「本机」虚拟设备：直接落盘到接收目录并写入历史，零网络流量
    if (peer.isLocal) {
      final baseDir = downloadDir;
      Directory(baseDir).createSync(recursive: true);
      for (final m in metas) {
        if (m.localPath == null) continue;
        final resolved = safeTarget(baseDir, m.name);
        if (resolved == null) continue;
        Directory(p.dirname(resolved)).createSync(recursive: true);
        final target = uniqueFilePath(resolved);
        await File(m.localPath!).copy(target);
        _fileHistory = await _storage.addFileHistory(FileHistoryRecord(
          id: _uuid.v4(),
          direction: 'self',
          peerName: identity.name,
          fileName: p.basename(target),
          filePath: target,
          size: m.size,
          timestampMs: DateTime.now().millisecondsSinceEpoch,
        ));
      }
      notifyListeners();
      return null;
    }

    final transferId = _uuid.v4();
    final totalSize = metas.fold<int>(0, (s, f) => s + f.size);
    final labelName = metas.length == 1
        ? metas.first.name
        : s.t(
            '${p.basename(rawPaths.first)} 等 ${metas.length} 项',
            '${p.basename(rawPaths.first)} 等 ${metas.length} 項',
            '${p.basename(rawPaths.first)} & ${metas.length - 1} more',
          );

    _transfers[transferId] = ActiveTransfer(
      transferId: transferId,
      peerName: peer.name,
      direction: TransferDirection.send,
      totalSize: totalSize,
      transferredBytes: 0,
      fileCount: metas.length,
      currentFileName: labelName,
      status: TransferStatus.queued,
      viaLdx: peer.supportsLdx,
    );
    _speedTrackers[transferId] = _SpeedTracker();
    notifyListeners();

    await _acquireSlot();
    try {
      final probed = await _httpClient.probeWhoami(
        peer.host,
        port: peer.port,
        timeout: const Duration(seconds: 4),
      );
      if (probed == null) {
        _updateTransfer(
          transferId,
          (t) => t.copyWith(
            status: TransferStatus.failed,
            errorMessage: s.t('无法连接 ${peer.name}', '無法連線 ${peer.name}', 'Cannot connect to ${peer.name}'),
          ),
        );
        return s.t(
          '无法连接 ${peer.name} (${peer.host}:${peer.port})',
          '無法連線 ${peer.name} (${peer.host}:${peer.port})',
          'Cannot connect to ${peer.name} (${peer.host}:${peer.port})',
        );
      }

      final useLdx = probed.supportsLdx;
      _updateTransfer(
        transferId,
        (t) => t.copyWith(status: TransferStatus.waiting),
      );

      if (useLdx) {
        final client = LdxTransferClient(
          host: peer.host,
          port: probed.ldxPort!,
          transferId: transferId,
          files: metas,
          identity: identity,
          localTransferPort: _httpServer.port,
          onProgress: (index, name, fileSent, fileSize, totalSent, total) {
            final sample = _speedTrackers[transferId]?.sample(totalSent, total);
            _updateTransfer(
              transferId,
              (t) => t.copyWith(
                transferredBytes: totalSent,
                currentFileName: name,
                bytesPerSecond: sample?.bps ?? 0,
                etaSeconds: sample?.eta,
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
            (t) => t.copyWith(
              status: TransferStatus.canceled,
              bytesPerSecond: 0,
              clearEta: true,
            ),
          );
          return null;
        }
        if (!result.accepted) {
          final msg = result.error ??
              s.t('对方拒绝了接收请求', '對方拒絕了接收請求', 'Transfer declined by receiver');
          _updateTransfer(
            transferId,
            (t) => t.copyWith(
              status: TransferStatus.failed,
              errorMessage: msg,
              bytesPerSecond: 0,
              clearEta: true,
            ),
          );
          return msg;
        }
        if (result.error != null) {
          _updateTransfer(
            transferId,
            (t) => t.copyWith(
              status: TransferStatus.failed,
              errorMessage: result.error,
              bytesPerSecond: 0,
              clearEta: true,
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
            final sample = _speedTrackers[transferId]?.sample(totalSent, total);
            _updateTransfer(
              transferId,
              (t) => t.copyWith(
                transferredBytes: totalSent,
                currentFileName: name,
                bytesPerSecond: sample?.bps ?? 0,
                etaSeconds: sample?.eta,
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
          bytesPerSecond: 0,
          clearEta: true,
        ),
      );
      for (final m in metas) {
        _fileHistory = await _storage.addFileHistory(FileHistoryRecord(
          id: _uuid.v4(),
          direction: 'sent',
          peerName: peer.name,
          fileName: p.basename(m.name),
          filePath: m.localPath ?? '',
          size: m.size,
          timestampMs: DateTime.now().millisecondsSinceEpoch,
        ));
      }
      notifyListeners();
      return null;
    } catch (e) {
      _ldxSenders.remove(transferId);
      _httpCancelFlags.remove(transferId);
      _updateTransfer(
        transferId,
        (t) => t.copyWith(
          status: TransferStatus.failed,
          errorMessage: e.toString(),
          bytesPerSecond: 0,
          clearEta: true,
        ),
      );
      return s.t('发送失败：$e', '傳送失敗：$e', 'Send failed: $e');
    } finally {
      _speedTrackers.remove(transferId);
      _releaseSlot();
    }
  }

  // ---- 队列控制（单条 & 全部） ----

  void pauseTransfer(String transferId) => _ldxSenders[transferId]?.pause();
  void resumeTransfer(String transferId) => _ldxSenders[transferId]?.resume();

  void pauseAll() {
    for (final client in _ldxSenders.values) {
      client.pause();
    }
  }

  void resumeAll() {
    for (final client in _ldxSenders.values) {
      client.resume();
    }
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
    if (_ldxServer.cancelTransfer(transferId)) return;
    _transfers.remove(transferId);
    notifyListeners();
  }

  void clearCompletedTransfers() {
    _transfers.removeWhere((_, t) => !t.isActive);
    notifyListeners();
  }

  // ---- 历史管理 ----

  Future<void> deleteMessages(Set<String> ids) async {
    _messages = await _storage.deleteMessagesByIds(ids);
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

  Future<void> clearCurrentHistory(String tabKey) async {
    if (tabKey == 'texts') {
      await _storage.clearMessages();
      _messages = <TextMessageRecord>[];
    } else if (tabKey == 'images') {
      _fileHistory = await _storage.clearFileHistoryByType(imagesOnly: true);
    } else {
      _fileHistory = await _storage.clearFileHistoryByType(imagesOnly: false);
    }
    notifyListeners();
  }

  Future<void> clearAllHistory() async {
    await _storage.clearAllHistory();
    _messages = <TextMessageRecord>[];
    _fileHistory = <FileHistoryRecord>[];
    notifyListeners();
  }

  // ---- 内部并发槽与入站回调 ----

  Future<void> _acquireSlot() async {
    if (_runningSlots < _maxConcurrent) {
      _runningSlots++;
      return;
    }
    final waiter = Completer<void>();
    _slotWaiters.add(waiter);
    await waiter.future;
  }

  void _releaseSlot() {
    if (_slotWaiters.isNotEmpty) {
      _slotWaiters.removeAt(0).complete();
    } else {
      _runningSlots = _runningSlots > 0 ? _runningSlots - 1 : 0;
    }
  }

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
    final s = strings;
    _incomingPeerNames[offer.transferId] = offer.senderName;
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
      onToast?.call(
        s.t(
          '已自动接收来自 ${offer.senderName} 的 $summary',
          '已自動接收來自 ${offer.senderName} 的 $summary',
          'Auto-accepted $summary from ${offer.senderName}',
        ),
      );
    } else {
      unawaited(DesktopIntegration.showAndFocusWindow());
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
      _speedTrackers[offer.transferId] = _SpeedTracker();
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
    _unreadMessages++;
    unawaited(_storage.addMessage(record).then((updated) {
      _messages = updated;
      notifyListeners();
      _scheduleIncomingArrival(IncomingFeedItem(
        id: record.id,
        type: IncomingItemType.text,
        peerName: record.peerName,
        timestampMs: record.timestampMs,
        text: record.text,
      ));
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
    final sample = _speedTrackers[transferId]?.sample(totalReceived, totalSize);
    _updateTransfer(
      transferId,
      (t) => t.copyWith(
        transferredBytes: totalReceived,
        currentFileName: fileName,
        bytesPerSecond: sample?.bps ?? 0,
        etaSeconds: sample?.eta,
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
    _unreadFiles++;
    final record = FileHistoryRecord(
      id: _uuid.v4(),
      direction: 'received',
      peerName: peerName,
      fileName: p.basename(savedPath),
      filePath: savedPath,
      size: size,
      timestampMs: DateTime.now().millisecondsSinceEpoch,
    );
    unawaited(_storage.addFileHistory(record).then((updated) {
      _fileHistory = updated;
      notifyListeners();
      _scheduleIncomingArrival(IncomingFeedItem(
        id: record.id,
        type: record.isImage ? IncomingItemType.image : IncomingItemType.file,
        peerName: record.peerName,
        timestampMs: record.timestampMs,
        fileName: record.fileName,
        filePath: record.filePath,
        size: record.size,
      ));
    }));
  }

  void _handleIncomingTransferDone(String transferId, String saveDir) {
    _speedTrackers.remove(transferId);
    _updateTransfer(
      transferId,
      (t) => t.copyWith(
        transferredBytes: t.totalSize,
        status: TransferStatus.completed,
        bytesPerSecond: 0,
        clearEta: true,
      ),
    );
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
}
