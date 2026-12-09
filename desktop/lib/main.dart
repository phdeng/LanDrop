import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import 'core/constants.dart';
import 'core/desktop/desktop_integration.dart';
import 'core/protocol/path_expander.dart';
import 'core/protocol/path_safety.dart';
import 'l10n/app_strings.dart';
import 'state/desktop_controller.dart';
import 'ui/app_theme.dart';
import 'ui/history_workspace.dart';
import 'ui/queue_workspace.dart';
import 'ui/send_workspace.dart';
import 'ui/settings_dialog.dart';
import 'ui/sidebar_panel.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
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

  @override
  void initState() {
    super.initState();
    unawaited(_controller.init());
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (_, __) => MaterialApp(
        title: 'LanDrop',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        themeMode: _controller.themeMode,
        locale: _controller.locale,
        supportedLocales: AppStrings.supportedLocales,
        localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        themeAnimationDuration: const Duration(milliseconds: 180),
        themeAnimationCurve: Curves.easeOutCubic,
        home: _DesktopShell(controller: _controller),
      ),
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
  int _queueFilter = 0; // 0: 进行中, 1: 已完成
  int _historyTab = 2; // 0: 消息, 1: 文件, 2: 图片
  bool _historySelectionMode = false;
  String? _showingOfferId;
  final GlobalKey<SendWorkspaceState> _sendKey = GlobalKey<SendWorkspaceState>();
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
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleGlobalKeyEvent);
    windowManager.removeListener(this);
    trayManager.removeListener(this);
    widget.controller.removeListener(_onControllerChanged);
    widget.controller.onToast = null;
    widget.controller.onScreenshotCaptured = null;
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
      DesktopSection.queue => 1,
      DesktopSection.history => 2,
      DesktopSection.settings => 3,
    };

    return Scaffold(
      backgroundColor: AppTheme.canvasBg(context),
      body: Row(
              children: <Widget>[
                // 左侧通顶通底 Apple 原生侧边栏（240px，承载全部一级导航）
                SidebarPanel(
                  controller: c,
                  activeSection: _section,
                  onSelectSection: (next) {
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
                    c.selectPeer(peerId);
                    setState(() {
                      _section = DesktopSection.send;
                      _historySelectionMode = false;
                      _historyKey.currentState?.exitSelectionMode();
                    });
                  },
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

                      // 主内容区（发送 / 传输队列 / 历史记录 / 独立设置页）
                      Expanded(
                        child: IndexedStack(
                          index: sectionIndex,
                          children: <Widget>[
                            SendWorkspace(
                              key: _sendKey,
                              controller: c,
                              modeIndex: _sendMode,
                            ),
                            QueueWorkspace(
                              controller: c,
                              filterIndex: _queueFilter,
                            ),
                            HistoryWorkspace(
                              key: _historyKey,
                              controller: c,
                              tabIndex: _historyTab,
                              onSelectionModeChanged: (v) {
                                if (_historySelectionMode != v) {
                                  setState(() => _historySelectionMode = v);
                                }
                              },
                            ),
                            SettingsWorkspace(controller: c),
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
                  ? c.clearCompletedTransfers
                  : null,
            ),
        ];

      case DesktopSection.history:
        final imagesCount = c.fileHistory.where((f) => f.isImage).length;
        final docsCount = c.fileHistory.where((f) => !f.isImage).length;
        final tabKey = const <String>['texts', 'files', 'images'][_historyTab];
        final isGrid = c.isHistoryGridMode(tabKey);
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
                PopupMenuButton<String>(
                  tooltip: s.t('更多操作', '更多操作', 'More'),
                  padding: EdgeInsets.zero,
                  icon: Icon(
                    Icons.more_horiz_rounded,
                    size: 18,
                    color: isDark
                        ? const Color(0xFFAEAEB2)
                        : const Color(0xFF515154),
                  ),
                  onSelected: (value) {
                    if (value == 'clear') {
                      c.clearCurrentHistory(tabKey);
                    }
                  },
                  itemBuilder: (_) => <PopupMenuEntry<String>>[
                    PopupMenuItem<String>(
                      value: 'clear',
                      child: Text(
                        s.t('清空当前分类', '清空目前分類', 'Clear Current Tab'),
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  ],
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
