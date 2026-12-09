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
  int _navIndex = 0; // 0: 发送, 1: 传输, 2: 历史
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
    final activeTasks = c.transfers.where((t) => t.isActive).toList();
    final primaryTask = activeTasks.isNotEmpty ? activeTasks.first : null;

    final navLabels = <String>[
      s.t('发送', '傳送', 'Send'),
      c.activeTransferCount > 0
          ? '${s.t('传输', '傳輸', 'Queue')} (${c.activeTransferCount})'
          : s.t('传输', '傳輸', 'Queue'),
      c.unreadTotal > 0
          ? '${s.t('历史', '歷史', 'History')} (${c.unreadTotal})'
          : s.t('历史', '歷史', 'History'),
    ];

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
          child: LiquidBackground(
            child: Scaffold(
              backgroundColor: Colors.transparent,
              body: Column(
                children: <Widget>[
                  // 顶部一体式可拖动区域：macOS 顶部独立 24px 交通灯安全带，下方紧凑工具条与主内容区左右严格对齐
                  DragToMoveArea(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        if (Platform.isMacOS) const SizedBox(height: 24),
                        Padding(
                          padding: EdgeInsets.fromLTRB(
                            18,
                            Platform.isMacOS ? 4 : 10,
                            18,
                            8,
                          ),
                          child: Row(
                            children: <Widget>[
                              ClipRRect(
                                borderRadius: BorderRadius.circular(7),
                                child: Image.asset(
                                  'assets/app-icon.png',
                                  width: 26,
                                  height: 26,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: <Widget>[
                                      const Text(
                                        'LanDrop',
                                        style: TextStyle(
                                          fontSize: 14.5,
                                          fontWeight: FontWeight.w800,
                                          height: 1.15,
                                        ),
                                      ),
                                      const SizedBox(width: 5),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 1,
                                        ),
                                        decoration: BoxDecoration(
                                          color: AppTheme.primaryBlue
                                              .withValues(alpha: 0.14),
                                          borderRadius:
                                              BorderRadius.circular(999),
                                        ),
                                        child: const Text(
                                          'v${LanDropConstants.appVersion}',
                                          style: TextStyle(
                                            fontSize: 9.5,
                                            fontWeight: FontWeight.w700,
                                            color: AppTheme.primaryBlue,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 1),
                                  Text(
                                    c.localIps.isNotEmpty
                                        ? '${c.localIps.first} · LDX ${c.ldxPort}'
                                        : s.t('正在获取局域网地址...', '正在取得區域網路位址...', 'Detecting LAN address...'),
                                    style: TextStyle(
                                      fontSize: 11,
                                      height: 1.15,
                                      color: AppTheme.mutedText(context),
                                    ),
                                  ),
                                ],
                              ),
                              const Spacer(),
                              SizedBox(
                                width: 232,
                                child: LiquidSegmentedControl(
                                  labels: navLabels,
                                  selectedIndex: _navIndex,
                                  height: 28,
                                  padding: 3,
                                  fontSize: 12.5,
                                  onChanged: (i) {
                                    setState(() => _navIndex = i);
                                    if (i == 2) c.clearUnread();
                                  },
                                ),
                              ),
                              const Spacer(),
                              LiquidTap(
                                onTap: () =>
                                    DesktopIntegration.openPath(c.downloadDir),
                                child: LiquidGlass(
                                  borderRadius: 999,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 11,
                                    vertical: 6,
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: <Widget>[
                                      const Icon(
                                        Icons.folder_outlined,
                                        size: 14.5,
                                      ),
                                      const SizedBox(width: 5),
                                      Text(
                                        s.t('接收目录', '接收目錄', 'Downloads'),
                                        style: const TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              CircleActionButton(
                                icon: AppTheme.isDark(context)
                                    ? Icons.light_mode_rounded
                                    : Icons.dark_mode_rounded,
                                tooltip: s.t('切换浅色 / 深色模式', '切換淺色 / 深色模式', 'Toggle Light / Dark Mode'),
                                size: 30,
                                iconSize: 15,
                                onPressed: _cycleThemeMode,
                              ),
                              const SizedBox(width: 6),
                              CircleActionButton(
                                icon: Icons.settings_rounded,
                                tooltip: s.settings,
                                size: 30,
                                iconSize: 15,
                                onPressed: () => showDialog<void>(
                                  context: context,
                                  builder: (_) => SettingsDialog(controller: c),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Divider(
                          height: 1,
                          thickness: 1,
                          color: AppTheme.borderColor(context)
                              .withValues(alpha: 0.45),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),

                  // 中间主区域：左侧常驻液态侧栏 + 右侧大工作区
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                      child: Row(
                        children: <Widget>[
                          SidebarPanel(controller: c),
                          const SizedBox(width: 16),
                          Expanded(
                            child: IndexedStack(
                              index: _navIndex,
                              children: <Widget>[
                                SendWorkspace(key: _sendKey, controller: c),
                                QueueWorkspace(controller: c),
                                HistoryWorkspace(controller: c),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  // 底部液态状态栏
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
                    child: LiquidGlass(
                      borderRadius: 16,
                      blurSigma: 16,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      child: Row(
                        children: <Widget>[
                          Container(
                            width: 8,
                            height: 8,
                            decoration: const BoxDecoration(
                              color: AppTheme.emerald,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            s.t(
                              '局域网发现已开启（UDP 45671 · HTTP / LDX）',
                              '區域網路探索已開啟（UDP 45671 · HTTP / LDX）',
                              'LAN discovery active (UDP 45671 · HTTP / LDX)',
                            ),
                            style: const TextStyle(fontSize: 12.5),
                          ),
                          const Spacer(),
                          if (primaryTask != null) ...<Widget>[
                            Text(
                              '${primaryTask.currentFileName} · ${(primaryTask.progress * 100).round()}% · ${formatSpeed(primaryTask.bytesPerSecond)}',
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: AppTheme.primaryBlue,
                              ),
                            ),
                          ] else
                            Text(
                              s.t('暂无进行中的传输', '暫無進行中的傳輸', 'No active transfers'),
                              style: TextStyle(
                                fontSize: 12.5,
                                color: AppTheme.mutedText(context),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
