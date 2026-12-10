import 'dart:async';
import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import 'core/constants.dart';
import 'core/desktop/desktop_integration.dart';
import 'core/models/models.dart';
import 'core/protocol/path_expander.dart';
import 'core/protocol/path_safety.dart';
import 'l10n/app_strings.dart';
import 'state/desktop_controller.dart';
import 'ui/app_theme.dart';
import 'ui/history_workspace.dart';
import 'ui/inbox_workspace.dart';
import 'ui/queue_workspace.dart';
import 'ui/send_workspace.dart';
import 'ui/settings_dialog.dart';
import 'ui/sidebar_panel.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 提高图片内存缓存上限，保证历史图片二次切回直接命中缓存零解码延迟。
  PaintingBinding.instance.imageCache.maximumSize = 240;
  PaintingBinding.instance.imageCache.maximumSizeBytes = 128 * 1024 * 1024;
  await DesktopIntegration.initWindow();
  await DesktopIntegration.initTray();
  runApp(const LanDropDesktopApp());
}

class LanDropDesktopApp extends StatefulWidget {
  const LanDropDesktopApp({super.key});

  @override
  State<LanDropDesktopApp> createState() => _LanDropDesktopAppState();
}

class _LanDropDesktopAppState extends State<LanDropDesktopApp> {
  final DesktopController _controller = DesktopController();
  late final Listenable _appThemeLocaleListenable;
  late final Widget _shell;

  @override
  void initState() {
    super.initState();
    _appThemeLocaleListenable = Listenable.merge(<Listenable>[
      _controller.themeModeNotifier,
      _controller.localeNotifier,
    ]);
    _shell = _DesktopShell(controller: _controller);
    unawaited(_controller.init());
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 仅监听主题与语言变更，避免设备扫描/传输进度/切页触发整棵 MaterialApp 重建。
    return AnimatedBuilder(
      animation: _appThemeLocaleListenable,
      builder: (_, child) => MaterialApp(
        title: 'LanDrop',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        themeMode: _controller.themeModeNotifier.value,
        locale: _controller.localeNotifier.value,
        supportedLocales: AppStrings.supportedLocales,
        localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        themeAnimationDuration: const Duration(milliseconds: 160),
        themeAnimationCurve: Curves.easeOutCubic,
        home: child,
      ),
      child: _shell,
    );
  }
}

class _DesktopShell extends StatefulWidget {
  const _DesktopShell({required this.controller});

  final DesktopController controller;

  @override
  State<_DesktopShell> createState() => _DesktopShellState();
}

class _DesktopShellState extends State<_DesktopShell>
    with WindowListener, TrayListener {
  DesktopSection _section = DesktopSection.send;
  int _sendMode = 0; // 0: 图片/截图, 1: 文本, 2: 文件
  int _inboxFilter = 0; // 0: 全部, 1: 文本, 2: 图片, 3: 文件
  int _queueFilter = 0; // 0: 进行中, 1: 已完成
  int _historyTab = 2; // 0: 消息, 1: 文件, 2: 图片
  bool _historySelectionMode = false;
  bool _windowDragging = false;
  String? _showingOfferId;
  final GlobalKey<SendWorkspaceState> _sendKey = GlobalKey<SendWorkspaceState>();
  final GlobalKey<InboxWorkspaceState> _inboxKey =
      GlobalKey<InboxWorkspaceState>();
  final GlobalKey<HistoryWorkspaceState> _historyKey =
      GlobalKey<HistoryWorkspaceState>();

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
    trayManager.addListener(this);
    HardwareKeyboard.instance.addHandler(_handleGlobalKeyEvent);
    widget.controller.addListener(_onControllerChanged);
    widget.controller.onToast = _showToast;
    widget.controller.onScreenshotCaptured = _handleScreenshotCaptured;
    widget.controller.onIncomingContentArrived = _handleIncomingContentArrived;
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleGlobalKeyEvent);
    windowManager.removeListener(this);
    trayManager.removeListener(this);
    widget.controller.removeListener(_onControllerChanged);
    widget.controller.onToast = null;
    widget.controller.onScreenshotCaptured = null;
    widget.controller.onIncomingContentArrived = null;
    super.dispose();
  }

  bool _isEditableFocused() {
    final focusContext = FocusManager.instance.primaryFocus?.context;
    if (focusContext == null) return false;
    if (focusContext.widget is EditableText) return true;
    return focusContext.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  bool _handleGlobalKeyEvent(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    if (event.logicalKey != LogicalKeyboardKey.keyV) return false;
    final hw = HardwareKeyboard.instance;
    final primaryMod = Platform.isMacOS
        ? (hw.isMetaPressed && !hw.isControlPressed)
        : (hw.isControlPressed && !hw.isMetaPressed);
    if (!primaryMod || hw.isAltPressed || hw.isShiftPressed) return false;
    if (_isEditableFocused()) return false;
    if (_section != DesktopSection.send || _sendMode == 1) return false;

    if (_sendMode != 0) {
      setState(() => _sendMode = 0);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(
        _sendKey.currentState?.handleClipboardPasteShortcut(
          showEmptyHint: true,
        ),
      );
    });
    return true;
  }

  void _handleScreenshotCaptured(String imagePath) {
    if (!mounted) return;
    setState(() {
      _section = DesktopSection.send;
      _sendMode = 0;
      _historySelectionMode = false;
    });
    unawaited(DesktopIntegration.showAndFocusWindow());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _sendKey.currentState?.addImagePath(imagePath);
    });
  }

  /// 全窗口拖拽智能路由：纯图片自动定位「发送 → 图片/截图」，含文件或文件夹自动定位「发送 → 文件」。
  void _handleWindowDrop(DropDoneDetails detail) {
    if (_windowDragging) {
      setState(() => _windowDragging = false);
    }
    final paths = detail.files
        .map((e) => e.path)
        .where((p) => p.isNotEmpty)
        .toList();
    if (paths.isEmpty || !mounted) return;

    final allImages = paths.every((path) {
      if (Directory(path).existsSync()) return false;
      return isImageFileName(path);
    });

    final targetMode = allImages ? 0 : 2;
    setState(() {
      _section = DesktopSection.send;
      _sendMode = targetMode;
      if (_historySelectionMode) {
        _historySelectionMode = false;
        _historyKey.currentState?.exitSelectionMode();
      }
    });
    unawaited(DesktopIntegration.showAndFocusWindow());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (allImages) {
        _sendKey.currentState?.addImagePaths(paths);
      } else {
        _sendKey.currentState?.addFilePaths(paths);
      }
    });
  }

  void _openInboxAndScrollTop() {
    if (!mounted) return;
    setState(() {
      _section = DesktopSection.inbox;
      _inboxFilter = 0;
      if (_historySelectionMode) {
        _historySelectionMode = false;
        _historyKey.currentState?.exitSelectionMode();
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _inboxKey.currentState?.scrollToTop();
    });
  }

  /// 收到新消息（文本/图片/文件）后的自动跳转与防打断路由。
  Future<void> _handleIncomingContentArrived(IncomingFeedItem latest) async {
    if (!mounted) return;
    final c = widget.controller;
    final s = context.s;
    final typeLabel = switch (latest.type) {
      IncomingItemType.text => s.t('文本消息', '文字訊息', 'text message'),
      IncomingItemType.image => s.t('图片', '圖片', 'image'),
      IncomingItemType.file => s.t('文件', '檔案', 'file'),
    };
    final hint = s.t(
      '收到来自 ${latest.peerName} 的新$typeLabel',
      '收到來自 ${latest.peerName} 的新$typeLabel',
      'New $typeLabel from ${latest.peerName}',
    );

    final isModalOpen = ModalRoute.of(context)?.isCurrent != true;
    final isUserBusy = _isEditableFocused() || _historySelectionMode || isModalOpen;

    if (!c.autoSwitchOnIncoming || isUserBusy) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(hint),
          duration: const Duration(seconds: 4),
          action: SnackBarAction(
            label: s.t('查看', '檢視', 'View'),
            onPressed: _openInboxAndScrollTop,
          ),
        ),
      );
      return;
    }

    _openInboxAndScrollTop();

    if (c.bringWindowToFrontOnIncoming) {
      final visible = await DesktopIntegration.isWindowVisible();
      if (!visible) {
        await DesktopIntegration.showAndFocusWindow();
      }
    }
  }

  @override
  void onWindowClose() {
    // 与 Electron 一致：点关闭按钮隐藏到系统托盘，保持后台接收文件。
    unawaited(DesktopIntegration.hideWindow());
  }

  @override
  void onTrayIconMouseDown() {
    unawaited(DesktopIntegration.showAndFocusWindow());
  }

  @override
  void onTrayIconRightMouseDown() {
    unawaited(trayManager.popUpContextMenu());
  }

  @override
  void onTrayMenuItemClick(MenuItem menuItem) {
    switch (menuItem.key) {
      case 'show':
        unawaited(DesktopIntegration.showAndFocusWindow());
      case 'screenshot':
        unawaited(widget.controller.captureScreenshotToLocal());
      case 'quit':
        unawaited(DesktopIntegration.quitApp());
    }
  }

  void _onControllerChanged() {
    if (!mounted) return;
    setState(() {});
    _maybeShowOfferDialog();
  }

  void _showToast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 3)),
    );
  }

  void _maybeShowOfferDialog() {
    final pending = widget.controller.currentPendingOffer;
    if (pending == null) return;
    if (_showingOfferId == pending.offer.transferId) return;
    _showingOfferId = pending.offer.transferId;

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final offer = pending.offer;
      final s = context.s;
      final accepted = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          title: Text(
            s.t(
              '来自 ${offer.senderName} 的传输请求',
              '來自 ${offer.senderName} 的傳輸請求',
              'Incoming Transfer from ${offer.senderName}',
            ),
          ),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  s.t(
                    '共 ${offer.files.length} 个文件，总计 ${formatBytes(offer.totalSize)}${offer.viaLdx ? '（LDX 断点续传）' : ''}',
                    '共 ${offer.files.length} 個檔案，總計 ${formatBytes(offer.totalSize)}${offer.viaLdx ? '（LDX 斷點續傳）' : ''}',
                    '${offer.files.length} file(s), ${formatBytes(offer.totalSize)} total${offer.viaLdx ? ' (LDX Resumable)' : ''}',
                  ),
                ),
                const SizedBox(height: 10),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 220),
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: offer.files.length,
                    itemBuilder: (_, idx) {
                      final f = offer.files[idx];
                      return ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.insert_drive_file_outlined, size: 18),
                        title: Text(
                          f.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: Text(formatBytes(f.size)),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(s.t('拒绝', '拒絕', 'Decline')),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: AppTheme.primaryBlue),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(s.t('接收', '接收', 'Accept')),
            ),
          ],
        ),
      );
      pending.respond(accepted == true);
      if (mounted) {
        _showingOfferId = null;
        _maybeShowOfferDialog();
      }
    });
  }

  void _cycleThemeMode() {
    final next = AppTheme.isDark(context) ? ThemeMode.light : ThemeMode.dark;
    widget.controller.setThemeMode(next);
  }

  Brightness? _lastSyncedBrightness;

  void _ensureWindowBrightnessSynced(BuildContext context) {
    final current = Theme.of(context).brightness;
    if (_lastSyncedBrightness != current) {
      _lastSyncedBrightness = current;
      unawaited(DesktopIntegration.syncWindowBrightness(current));
    }
  }

  @override
  Widget build(BuildContext context) {
    _ensureWindowBrightnessSynced(context);
    final c = widget.controller;
    final s = context.s;
    final isDark = AppTheme.isDark(context);
    final activeTasks = c.transfers.where((t) => t.isActive).toList();
    final primaryTask = activeTasks.isNotEmpty ? activeTasks.first : null;
    final peer = c.selectedPeer;

    final sectionIndex = switch (_section) {
      DesktopSection.send => 0,
      DesktopSection.inbox => 1,
      DesktopSection.queue => 2,
      DesktopSection.history => 3,
      DesktopSection.settings => 4,
    };

    return DropTarget(
      onDragEntered: (_) {
        if (!_windowDragging) setState(() => _windowDragging = true);
      },
      onDragExited: (_) {
        if (_windowDragging) setState(() => _windowDragging = false);
      },
      onDragDone: _handleWindowDrop,
      child: Stack(
        children: <Widget>[
          Scaffold(
            backgroundColor: AppTheme.canvasBg(context),
            body: Row(
              children: <Widget>[
                // 左侧通顶通底 Apple 原生侧边栏（240px，承载全部一级导航，独立重绘边界）
                RepaintBoundary(
                  child: SidebarPanel(
                    controller: c,
                    activeSection: _section,
                    onSelectSection: (next) {
                      if (_section == next) return;
                      setState(() {
                        _section = next;
                        if (next != DesktopSection.history) {
                          _historySelectionMode = false;
                          _historyKey.currentState?.exitSelectionMode();
                        }
                      });
                      if (next == DesktopSection.history) c.clearUnread();
                    },
                    onSelectPeer: (peerId) {
                      final needSwitch = _section != DesktopSection.send;
                      final needExitSel = _historySelectionMode;
                      c.selectPeer(peerId);
                      if (needSwitch || needExitSel) {
                        setState(() {
                          _section = DesktopSection.send;
                          _historySelectionMode = false;
                          _historyKey.currentState?.exitSelectionMode();
                        });
                      }
                    },
                  ),
                ),

                // 全窗口唯一的 0.5pt 垂直发丝分割线
                Container(
                  width: 1,
                  color: AppTheme.hairlineColor(context),
                ),

                // 右侧通顶通底纯色主画布（全窗口严格遵守「单一分段铁律」）
                Expanded(
                  child: Column(
                    children: <Widget>[
                      _buildUnifiedToolbar(context, c, s, isDark, peer),

                      // 主内容区（按需懒挂载 + 隐藏页冻结复用 + RepaintBoundary 隔离，实现零掉帧瞬切）
                      Expanded(
                        child: Stack(
                          fit: StackFit.expand,
                          children: <Widget>[
                            _LazyFrozenPane(
                              active: sectionIndex == 0,
                              builder: (_) => SendWorkspace(
                                key: _sendKey,
                                controller: c,
                                modeIndex: _sendMode,
                              ),
                            ),
                            _LazyFrozenPane(
                              active: sectionIndex == 1,
                              builder: (_) => InboxWorkspace(
                                key: _inboxKey,
                                controller: c,
                                filterIndex: _inboxFilter,
                              ),
                            ),
                            _LazyFrozenPane(
                              active: sectionIndex == 2,
                              builder: (_) => QueueWorkspace(
                                controller: c,
                                filterIndex: _queueFilter,
                              ),
                            ),
                            _LazyFrozenPane(
                              active: sectionIndex == 3,
                              builder: (_) => HistoryWorkspace(
                                key: _historyKey,
                                controller: c,
                                tabIndex: _historyTab,
                                onSelectionModeChanged: (v) {
                                  if (_historySelectionMode != v) {
                                    setState(() => _historySelectionMode = v);
                                  }
                                },
                              ),
                            ),
                            _LazyFrozenPane(
                              active: sectionIndex == 4,
                              builder: (_) => SettingsWorkspace(controller: c),
                            ),
                          ],
                        ),
                      ),

                      // 右栏底部 26px 极简状态条
                      Container(
                        height: 26,
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        decoration: BoxDecoration(
                          border: Border(
                            top: BorderSide(
                              color: AppTheme.subtleHairline(context),
                              width: 0.5,
                            ),
                          ),
                        ),
                        child: Row(
                          children: <Widget>[
                            Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(
                                color: isDark
                                    ? AppTheme.emeraldDark
                                    : AppTheme.emerald,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 7),
                            if (primaryTask != null)
                              Expanded(
                                child: Text(
                                  '${primaryTask.currentFileName} · ${(primaryTask.progress * 100).round()}% · ${formatSpeed(primaryTask.bytesPerSecond)}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontFeatures: const <FontFeature>[
                                      FontFeature.tabularFigures(),
                                    ],
                                    color: AppTheme.accent(context),
                                  ),
                                ),
                              )
                            else
                              Text(
                                s.t(
                                  '局域网已就绪 · UDP 45671',
                                  '區域網路已就緒 · UDP 45671',
                                  'LAN Ready · UDP 45671',
                                ),
                                style: TextStyle(
                                  fontSize: 11,
                                  color: AppTheme.tertiaryText(context),
                                ),
                              ),
                            if (primaryTask == null) const Spacer(),
                            const SizedBox(width: 12),
                            MouseRegion(
                              cursor: SystemMouseCursors.click,
                              child: GestureDetector(
                                onTap: () => DesktopIntegration.openPath(
                                  c.downloadDir,
                                ),
                                child: Text(
                                  s.t(
                                    '保存至 ${c.downloadDir}',
                                    '儲存至 ${c.downloadDir}',
                                    'Save to ${c.downloadDir}',
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: AppTheme.tertiaryText(context),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (_windowDragging)
            Positioned.fill(
              child: IgnorePointer(
                child: Container(
                  margin: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppTheme.accent(context).withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: AppTheme.accent(context),
                      width: 2,
                    ),
                  ),
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.canvasBg(context).withValues(alpha: 0.94),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: AppTheme.accent(context).withValues(alpha: 0.35),
                        ),
                        boxShadow: <BoxShadow>[
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.12),
                            blurRadius: 16,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(
                            Icons.drive_folder_upload_rounded,
                            size: 20,
                            color: AppTheme.accent(context),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            s.t(
                              '松开即可自动识别图片 / 文件 / 文件夹并准备发送',
                              '放開即可自動辨識圖片 / 檔案 / 資料夾並準備傳送',
                              'Drop to auto-route images, files, or folders to Send',
                            ),
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.primaryText(context),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// 52px 无底线 Unified Toolbar：全窗口唯一分段控制器，按当前页面动态呈现对应上下文。
  Widget _buildUnifiedToolbar(
    BuildContext context,
    DesktopController c,
    AppStrings s,
    bool isDark,
    dynamic peer,
  ) {
    Widget leftTitle;
    Widget? centerSegment;
    List<Widget> rightActions;

    switch (_section) {
      case DesktopSection.send:
        final title = peer.isLocal
            ? s.t('保存到本机', '儲存到本機', 'Save to This Device')
            : s.t('发送到 ${peer.name}', '傳送到 ${peer.name}', 'Send to ${peer.name}');
        final sub = peer.isLocal
            ? ''
            : (peer.supportsLdx ? ' · LDX' : ' · HTTP');
        leftTitle = Row(
          children: <Widget>[
            Flexible(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.primaryText(context),
                ),
              ),
            ),
            if (sub.isNotEmpty)
              Text(
                sub,
                style: TextStyle(
                  fontSize: 11.5,
                  color: AppTheme.tertiaryText(context),
                ),
              ),
          ],
        );
        centerSegment = SizedBox(
          width: 234,
          child: LiquidSegmentedControl(
            labels: <String>[
              s.t('图片 / 截图', '圖片 / 截圖', 'Images'),
              s.t('文本', '文字', 'Text'),
              s.t('文件', '檔案', 'Files'),
            ],
            selectedIndex: _sendMode,
            onChanged: (i) => setState(() => _sendMode = i),
          ),
        );
        rightActions = <Widget>[
          CircleActionButton(
            icon: Icons.folder_outlined,
            tooltip: s.t('打开接收目录', '開啟接收目錄', 'Open Downloads'),
            onPressed: () => DesktopIntegration.openPath(c.downloadDir),
          ),
          const SizedBox(width: 4),
          CircleActionButton(
            icon: isDark
                ? Icons.light_mode_outlined
                : Icons.dark_mode_outlined,
            tooltip: s.t('切换浅色 / 深色模式', '切換淺色 / 深色模式', 'Toggle Light / Dark Mode'),
            onPressed: _cycleThemeMode,
          ),
        ];

      case DesktopSection.inbox:
        final unreadCount = c.unreadInboxCount;
        final totalInbox = c.incomingFeed.length;
        leftTitle = Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              s.t('新消息', '新訊息', 'Inbox'),
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppTheme.primaryText(context),
              ),
            ),
            Text(
              unreadCount > 0
                  ? s.t('刚刚收到 $unreadCount 条新内容', '剛剛收到 $unreadCount 筆新內容', '$unreadCount new item(s)')
                  : s.t('共 $totalInbox 条收到记录', '共 $totalInbox 筆收到記錄', '$totalInbox received item(s)'),
              style: TextStyle(
                fontSize: 11,
                color: unreadCount > 0
                    ? AppTheme.accent(context)
                    : AppTheme.tertiaryText(context),
              ),
            ),
          ],
        );
        centerSegment = SizedBox(
          width: 248,
          child: LiquidSegmentedControl(
            labels: <String>[
              s.t('全部', '全部', 'All'),
              s.t('文本', '文字', 'Text'),
              s.t('图片', '圖片', 'Images'),
              s.t('文件', '檔案', 'Files'),
            ],
            selectedIndex: _inboxFilter,
            onChanged: (i) => setState(() => _inboxFilter = i),
          ),
        );
        rightActions = <Widget>[
          CircleActionButton(
            icon: Icons.done_all_rounded,
            tooltip: s.t('全部标为已读', '全部標為已讀', 'Mark All Read'),
            onPressed: unreadCount == 0 ? null : () => c.markAllInboxRead(),
          ),
          const SizedBox(width: 4),
          CircleActionButton(
            icon: c.autoSwitchOnIncoming
                ? Icons.bolt_rounded
                : Icons.bolt_outlined,
            tooltip: c.autoSwitchOnIncoming
                ? s.t('已开启收到新消息自动跳转（点击关闭）', '已開啟收到新訊息自動跳轉（點擊關閉）', 'Auto-switch ON (click to disable)')
                : s.t('已关闭收到新消息自动跳转（点击开启）', '已關閉收到新訊息自動跳轉（點擊開啟）', 'Auto-switch OFF (click to enable)'),
            selected: c.autoSwitchOnIncoming,
            onPressed: () => c.setAutoSwitchOnIncoming(!c.autoSwitchOnIncoming),
          ),
        ];

      case DesktopSection.queue:
        final activeCount = c.activeTransferCount;
        leftTitle = Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              s.t('传输队列', '傳輸佇列', 'Transfers'),
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppTheme.primaryText(context),
              ),
            ),
            Text(
              activeCount > 0
                  ? s.t('$activeCount 项进行中', '$activeCount 項進行中', '$activeCount active')
                  : s.t('暂无活跃任务', '暫無活躍任務', 'No active tasks'),
              style: TextStyle(
                fontSize: 11,
                color: AppTheme.tertiaryText(context),
              ),
            ),
          ],
        );
        centerSegment = SizedBox(
          width: 164,
          child: LiquidSegmentedControl(
            labels: <String>[
              s.t('进行中', '進行中', 'Active'),
              s.t('已完成', '已完成', 'Completed'),
            ],
            selectedIndex: _queueFilter,
            onChanged: (i) => setState(() => _queueFilter = i),
          ),
        );
        rightActions = <Widget>[
          if (_queueFilter == 0) ...<Widget>[
            CircleActionButton(
              icon: Icons.pause_circle_outline_rounded,
              tooltip: s.t('全部暂停', '全部暫停', 'Pause All'),
              onPressed: activeCount == 0 ? null : c.pauseAll,
            ),
            const SizedBox(width: 4),
            CircleActionButton(
              icon: Icons.play_circle_outline_rounded,
              tooltip: s.t('全部继续', '全部繼續', 'Resume All'),
              onPressed: activeCount == 0 ? null : c.resumeAll,
            ),
          ] else
            CircleActionButton(
              icon: Icons.delete_sweep_outlined,
              tooltip: s.t('清除已完成', '清除已完成', 'Clear Finished'),
              onPressed: c.transfers.any((t) => !t.isActive)
                  ? () async {
                      final ok = await showDestructiveConfirmDialog(
                        context,
                        title: s.t('确认清除已完成记录？', '確認清除已完成記錄？', 'Clear Finished Transfers?'),
                        message: s.t(
                          '将清除队列中所有已完成、已取消或失败的任务记录（不会删除已保存的本地文件）。',
                          '將清除佇列中所有已完成、已取消或失敗的任務記錄（不會刪除已儲存的本機檔案）。',
                          'This removes completed, canceled, and failed items from the queue without deleting saved files.',
                        ),
                        cancelLabel: s.cancel,
                        confirmLabel: s.t('确认清除', '確認清除', 'Clear'),
                      );
                      if (ok) c.clearCompletedTransfers();
                    }
                  : null,
            ),
        ];

      case DesktopSection.history:
        final imagesCount = c.imageHistory.length;
        final docsCount = c.docHistory.length;
        final tabKey = const <String>['texts', 'files', 'images'][_historyTab];
        final isGrid = c.isHistoryGridMode(tabKey);
        final currentTabCount = switch (_historyTab) {
          0 => c.messages.length,
          1 => docsCount,
          _ => imagesCount,
        };
        final currentTabLabel = switch (_historyTab) {
          0 => s.t('文本消息', '文字訊息', 'text messages'),
          1 => s.t('文件记录', '檔案記錄', 'file records'),
          _ => s.t('图片记录', '圖片記錄', 'image records'),
        };
        final subCount = switch (_historyTab) {
          0 => s.t('${c.messages.length} 条消息', '${c.messages.length} 條訊息', '${c.messages.length} messages'),
          1 => s.t('$docsCount 个文件', '$docsCount 個檔案', '$docsCount files'),
          _ => s.t('$imagesCount 张图片', '$imagesCount 張圖片', '$imagesCount images'),
        };
        leftTitle = Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              s.t('历史记录', '歷史記錄', 'History'),
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppTheme.primaryText(context),
              ),
            ),
            Text(
              subCount,
              style: TextStyle(
                fontSize: 11,
                color: AppTheme.tertiaryText(context),
              ),
            ),
          ],
        );
        centerSegment = SizedBox(
          width: 210,
          child: LiquidSegmentedControl(
            labels: <String>[
              s.t('消息', '訊息', 'Text'),
              s.t('文件', '檔案', 'Files'),
              s.t('图片', '圖片', 'Images'),
            ],
            selectedIndex: _historyTab,
            onChanged: (i) {
              setState(() {
                _historyTab = i;
                _historySelectionMode = false;
              });
              _historyKey.currentState?.exitSelectionMode();
            },
          ),
        );
        rightActions = _historySelectionMode
            ? <Widget>[
                TextButton(
                  onPressed: () =>
                      _historyKey.currentState?.toggleSelectAll(),
                  child: Text(s.t('全选', '全選', 'Select All')),
                ),
                const SizedBox(width: 2),
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: Theme.of(context).colorScheme.error,
                  ),
                  onPressed: () =>
                      _historyKey.currentState?.deleteSelected(context),
                  child: Text(s.delete),
                ),
                const SizedBox(width: 2),
                TextButton(
                  onPressed: () {
                    setState(() => _historySelectionMode = false);
                    _historyKey.currentState?.exitSelectionMode();
                  },
                  child: Text(s.t('完成', '完成', 'Done')),
                ),
              ]
            : <Widget>[
                CircleActionButton(
                  icon: isGrid
                      ? Icons.view_list_rounded
                      : Icons.grid_view_rounded,
                  tooltip: isGrid
                      ? s.t('切换列表视图', '切換清單檢視', 'Switch to List')
                      : s.t('切换网格视图', '切換網格檢視', 'Switch to Grid'),
                  onPressed: () => c.toggleHistoryViewMode(tabKey),
                ),
                const SizedBox(width: 4),
                CircleActionButton(
                  icon: Icons.check_circle_outline_rounded,
                  tooltip: s.t('多选批量删除', '多選批次刪除', 'Batch Delete'),
                  onPressed: () {
                    setState(() => _historySelectionMode = true);
                    _historyKey.currentState?.enterSelectionMode();
                  },
                ),
                const SizedBox(width: 4),
                CircleActionButton(
                  icon: Icons.delete_sweep_outlined,
                  tooltip: s.t('清空当前分类', '清空目前分類', 'Clear Current Tab'),
                  onPressed: currentTabCount == 0
                      ? null
                      : () async {
                          final ok = await showDestructiveConfirmDialog(
                            context,
                            title: s.t(
                              '确认清空全部$currentTabLabel？',
                              '確認清空全部$currentTabLabel？',
                              'Clear all $currentTabLabel?',
                            ),
                            message: s.t(
                              '将清空当前分类下的全部 $currentTabCount 条历史记录，操作不可撤销（不会删除硬盘上的本地原文件）。',
                              '將清空目前分類下的全部 $currentTabCount 筆歷史記錄，操作無法復原（不會刪除硬碟上的本機原檔）。',
                              'This will remove all $currentTabCount history records in this tab. Original local files will not be deleted.',
                            ),
                            cancelLabel: s.cancel,
                            confirmLabel: s.t('确认清空', '確認清空', 'Clear All'),
                          );
                          if (ok) {
                            await c.clearCurrentHistory(tabKey);
                          }
                        },
                ),
              ];

      case DesktopSection.settings:
        leftTitle = Text(
          s.settings,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: AppTheme.primaryText(context),
          ),
        );
        centerSegment = null;
        rightActions = <Widget>[
          CircleActionButton(
            icon: isDark
                ? Icons.light_mode_outlined
                : Icons.dark_mode_outlined,
            tooltip: s.t('切换浅色 / 深色模式', '切換淺色 / 深色模式', 'Toggle Light / Dark Mode'),
            onPressed: _cycleThemeMode,
          ),
          const SizedBox(width: 8),
          Text(
            'v${LanDropConstants.appVersion}',
            style: TextStyle(
              fontSize: 11,
              color: AppTheme.tertiaryText(context),
            ),
          ),
        ];
    }

    return DragToMoveArea(
      child: SizedBox(
        width: double.infinity,
        height: 52,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: leftTitle,
                ),
              ),
              if (centerSegment != null) ...<Widget>[
                const SizedBox(width: 12),
                centerSegment,
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: rightActions,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 按需懒挂载 + 隐藏态冻结复用容器：
/// - 未曾激活过的页面零挂载、零初始化开销；
/// - 激活后保留页面状态（草稿、滚动位置、图片解码树）；
/// - 切走进入隐藏态时冻结 Ticker 并直接复用缓存的子 Widget，彻底避免后台页面随父级刷新空转重建。
class _LazyFrozenPane extends StatefulWidget {
  const _LazyFrozenPane({
    required this.active,
    required this.builder,
  });

  final bool active;
  final WidgetBuilder builder;

  @override
  State<_LazyFrozenPane> createState() => _LazyFrozenPaneState();
}

class _LazyFrozenPaneState extends State<_LazyFrozenPane> {
  bool _hasActivated = false;
  Widget? _cachedChild;

  @override
  void initState() {
    super.initState();
    if (widget.active) _hasActivated = true;
  }

  @override
  void didUpdateWidget(covariant _LazyFrozenPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !_hasActivated) {
      _hasActivated = true;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_hasActivated) return const SizedBox.shrink();
    if (widget.active || _cachedChild == null) {
      _cachedChild = widget.builder(context);
    }
    return Offstage(
      offstage: !widget.active,
      child: TickerMode(
        enabled: widget.active,
        child: RepaintBoundary(child: _cachedChild!),
      ),
    );
  }
}
