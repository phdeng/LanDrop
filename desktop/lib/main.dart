import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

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

class _PasteImageIntent extends Intent {
  const _PasteImageIntent();
}

class _DesktopShell extends StatefulWidget {
  const _DesktopShell({required this.controller});

  final DesktopController controller;

  @override
  State<_DesktopShell> createState() => _DesktopShellState();
}

class _DesktopShellState extends State<_DesktopShell>
    with WindowListener, TrayListener {
  int _navIndex = 0; // 0: 发送, 1: 传输, 2: 历史, 3: 设置（独立页面）
  int _lastContentTab = 0;
  String? _showingOfferId;
  final GlobalKey<SendWorkspaceState> _sendKey = GlobalKey<SendWorkspaceState>();

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
    trayManager.addListener(this);
    widget.controller.addListener(_onControllerChanged);
    widget.controller.onToast = _showToast;
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    trayManager.removeListener(this);
    widget.controller.removeListener(_onControllerChanged);
    widget.controller.onToast = null;
    super.dispose();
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

    final navLabels = <String>[
      s.t('发送', '傳送', 'Send'),
      c.activeTransferCount > 0
          ? '${s.t('传输', '傳輸', 'Queue')} (${c.activeTransferCount})'
          : s.t('传输', '傳輸', 'Queue'),
      c.unreadTotal > 0
          ? '${s.t('历史', '歷史', 'History')} (${c.unreadTotal})'
          : s.t('历史', '歷史', 'History'),
    ];

    final contextTitle = switch (_navIndex) {
      0 => peer.isLocal
          ? s.t('保存到本机', '儲存到本機', 'Save to This Device')
          : s.t('发送到 ${peer.name}', '傳送到 ${peer.name}', 'Send to ${peer.name}'),
      1 => s.t('传输队列', '傳輸佇列', 'Transfers'),
      2 => s.t('历史记录', '歷史記錄', 'History'),
      _ => s.settings,
    };

    return Shortcuts(
      shortcuts: <ShortcutActivator, Intent>{
        SingleActivator(
          LogicalKeyboardKey.keyV,
          meta: Platform.isMacOS,
          control: !Platform.isMacOS,
        ): const _PasteImageIntent(),
      },
      child: Actions(
        actions: <Type, Action<Intent>>{
          _PasteImageIntent: CallbackAction<_PasteImageIntent>(
            onInvoke: (_) {
              if (_navIndex == 0) {
                unawaited(_sendKey.currentState?.handleClipboardPasteShortcut());
              }
              return null;
            },
          ),
        },
        child: Focus(
          autofocus: true,
          child: Scaffold(
            backgroundColor: AppTheme.canvasBg(context),
            body: Row(
              children: <Widget>[
                // 左侧通顶通底 Apple 原生侧边栏（240px）
                SidebarPanel(
                  controller: c,
                  onPeerSelected: () {
                    if (_navIndex == 3) {
                      setState(() => _navIndex = 0);
                    }
                  },
                ),

                // 全窗口唯一的 0.5pt 垂直发丝分割线
                Container(
                  width: 1,
                  color: AppTheme.hairlineColor(context),
                ),

                // 右侧通顶通底纯色主画布（无卡片外框、无底线顶栏）
                Expanded(
                  child: Column(
                    children: <Widget>[
                      // 52px 无底线 Unified Toolbar（左右等权 Expanded + 中间固定 216px，绝对居中且永不重叠）
                      DragToMoveArea(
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
                                    child: Text(
                                      contextTitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                        color: AppTheme.primaryText(context),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                SizedBox(
                                  width: 216,
                                  child: LiquidSegmentedControl(
                                    labels: navLabels,
                                    selectedIndex: _navIndex == 3 ? -1 : _navIndex,
                                    onChanged: (i) {
                                      setState(() {
                                        _navIndex = i;
                                        _lastContentTab = i;
                                      });
                                      if (i == 2) c.clearUnread();
                                    },
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.end,
                                    children: <Widget>[
                                      CircleActionButton(
                                        icon: Icons.folder_outlined,
                                        tooltip: s.t('打开接收目录', '開啟接收目錄', 'Open Downloads'),
                                        onPressed: () =>
                                            DesktopIntegration.openPath(
                                          c.downloadDir,
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      CircleActionButton(
                                        icon: isDark
                                            ? Icons.light_mode_outlined
                                            : Icons.dark_mode_outlined,
                                        tooltip: s.t('切换浅色 / 深色模式', '切換淺色 / 深色模式', 'Toggle Light / Dark Mode'),
                                        onPressed: _cycleThemeMode,
                                      ),
                                      const SizedBox(width: 4),
                                      CircleActionButton(
                                        icon: Icons.settings_outlined,
                                        tooltip: s.settings,
                                        selected: _navIndex == 3,
                                        onPressed: () {
                                          setState(() {
                                            if (_navIndex == 3) {
                                              _navIndex = _lastContentTab;
                                            } else {
                                              _lastContentTab = _navIndex;
                                              _navIndex = 3;
                                            }
                                          });
                                        },
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),

                      // 主内容区（发送 / 传输 / 历史 / 独立设置页面）
                      Expanded(
                        child: IndexedStack(
                          index: _navIndex,
                          children: <Widget>[
                            SendWorkspace(key: _sendKey, controller: c),
                            QueueWorkspace(controller: c),
                            HistoryWorkspace(controller: c),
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
          ),
        ),
      ),
    );
  }
}
