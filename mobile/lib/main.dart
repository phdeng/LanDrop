import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'core/models/models.dart';
import 'core/protocol/path_safety.dart';
import 'l10n/app_strings.dart';
import 'state/landrop_controller.dart';
import 'ui/app_theme.dart';
import 'ui/history_screen.dart';
import 'ui/home_screen.dart';
import 'ui/inbox_screen.dart';
import 'ui/settings_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  PaintingBinding.instance.imageCache.maximumSize = 200;
  PaintingBinding.instance.imageCache.maximumSizeBytes = 100 * 1024 * 1024;
  runApp(const LanDropApp());
}

class LanDropApp extends StatefulWidget {
  const LanDropApp({super.key});

  @override
  State<LanDropApp> createState() => _LanDropAppState();
}

class _LanDropAppState extends State<LanDropApp> {
  final LanDropController _controller = LanDropController();
  late final Listenable _themeLocaleListenable;
  late final Widget _shell;

  @override
  void initState() {
    super.initState();
    _themeLocaleListenable = Listenable.merge(<Listenable>[
      _controller.themeModeNotifier,
      _controller.localeNotifier,
    ]);
    _shell = _MainShell(controller: _controller);
    unawaited(_controller.init());
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 仅监听主题与语言变更，避免局域网扫描/传输进度触发整棵 MaterialApp 重建。
    return AnimatedBuilder(
      animation: _themeLocaleListenable,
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

class _MainShell extends StatefulWidget {
  const _MainShell({required this.controller});

  final LanDropController controller;

  @override
  State<_MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<_MainShell> with WidgetsBindingObserver {
  int _tabIndex = 0; // 0: 设备, 1: 新消息, 2: 历史, 3: 设置
  String? _showingOfferId;
  final GlobalKey<InboxScreenState> _inboxKey = GlobalKey<InboxScreenState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.controller.addListener(_onControllerChanged);
    widget.controller.onNewTextToast = _showIncomingTextSnackBar;
    widget.controller.onInfoToast = _showInfoSnackBar;
    widget.controller.onIncomingContentArrived = _handleIncomingContentArrived;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.controller.removeListener(_onControllerChanged);
    widget.controller.onNewTextToast = null;
    widget.controller.onInfoToast = null;
    widget.controller.onIncomingContentArrived = null;
    super.dispose();
  }

  bool _isEditableFocused() {
    final focusContext = FocusManager.instance.primaryFocus?.context;
    if (focusContext == null) return false;
    if (focusContext.widget is EditableText) return true;
    return focusContext.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  void _openInboxTab() {
    if (!mounted) return;
    setState(() => _tabIndex = 1);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _inboxKey.currentState?.resetAndScrollToTop();
    });
  }

  /// 收到新消息（文本/图片/文件）后的移动端自动跳转与防打断路由。
  void _handleIncomingContentArrived(IncomingFeedItem latest) {
    if (!mounted) return;
    final c = widget.controller;
    final s = context.s;
    final isModalOpen = ModalRoute.of(context)?.isCurrent != true;
    final isUserBusy = _isEditableFocused() || isModalOpen;

    if (!c.autoSwitchOnIncoming || isUserBusy) {
      final typeLabel = switch (latest.type) {
        IncomingItemType.text => s.t('文本消息', '文字訊息', 'text message'),
        IncomingItemType.image => s.t('图片', '圖片', 'image'),
        IncomingItemType.file => s.t('文件', '檔案', 'file'),
      };
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            s.t(
              '收到来自 ${latest.peerName} 的新$typeLabel',
              '收到來自 ${latest.peerName} 的新$typeLabel',
              'New $typeLabel from ${latest.peerName}',
            ),
          ),
          duration: const Duration(seconds: 4),
          action: SnackBarAction(
            label: s.t('查看', '檢視', 'View'),
            onPressed: _openInboxTab,
          ),
        ),
      );
      return;
    }

    _openInboxTab();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(widget.controller.onAppResumed());
    }
  }

  void _onControllerChanged() {
    if (!mounted) return;
    setState(() {});
    _maybeShowOfferDialog();
  }

  void _showIncomingTextSnackBar(TextMessageRecord record) {
    if (!mounted) return;
    final s = context.s;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          s.t(
            '收到来自 ${record.peerName} 的文本：${record.text}',
            '收到來自 ${record.peerName} 的文字：${record.text}',
            'Text from ${record.peerName}: ${record.text}',
          ),
        ),
        action: SnackBarAction(
          label: s.copy,
          onPressed: () {
            Clipboard.setData(ClipboardData(text: record.text));
          },
        ),
        duration: const Duration(seconds: 5),
      ),
    );
  }

  void _showInfoSnackBar(String message) {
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
      final accepted = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          title: Row(
            children: <Widget>[
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  gradient: AppTheme.heroGradient,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.download_rounded,
                  color: Colors.white,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      ctx.s.t(
                        '来自 ${offer.senderName}',
                        '來自 ${offer.senderName}',
                        'From ${offer.senderName}',
                      ),
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      ctx.s.t(
                        '${offer.files.length} 个文件 · ${formatBytes(offer.totalSize)}${offer.viaLdx ? ' · LDX' : ''}',
                        '${offer.files.length} 個檔案 · ${formatBytes(offer.totalSize)}${offer.viaLdx ? ' · LDX' : ''}',
                        '${offer.files.length} file(s) · ${formatBytes(offer.totalSize)}${offer.viaLdx ? ' · LDX' : ''}',
                      ),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: AppTheme.mutedText(ctx),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: double.maxFinite,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 220),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: offer.files.length,
                separatorBuilder: (_, __) => const SizedBox(height: 6),
                itemBuilder: (_, idx) {
                  final f = offer.files[idx];
                  return Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: AppTheme.isDark(ctx)
                          ? const Color(0xFF0D1117)
                          : const Color(0xFFF4F6FA),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: <Widget>[
                        const Icon(
                          Icons.insert_drive_file_rounded,
                          size: 18,
                          color: AppTheme.primaryBlue,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            f.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 13),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          formatBytes(f.size),
                          style: TextStyle(
                            fontSize: 12,
                            color: AppTheme.mutedText(ctx),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
          actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(ctx.s.t('拒绝', '拒絕', 'Decline')),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: AppTheme.primaryBlue,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(ctx.s.t('接收', '接收', 'Accept')),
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

  @override
  Widget build(BuildContext context) {
    return LiquidBackground(
      child: Scaffold(
        extendBody: true,
        backgroundColor: Colors.transparent,
        body: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            _LazyFrozenPane(
              active: _tabIndex == 0,
              builder: (_) => HomeScreen(controller: widget.controller),
            ),
            _LazyFrozenPane(
              active: _tabIndex == 1,
              builder: (_) => InboxScreen(
                key: _inboxKey,
                controller: widget.controller,
              ),
            ),
            _LazyFrozenPane(
              active: _tabIndex == 2,
              builder: (_) => HistoryScreen(controller: widget.controller),
            ),
            _LazyFrozenPane(
              active: _tabIndex == 3,
              builder: (_) => SettingsScreen(controller: widget.controller),
            ),
          ],
        ),
        bottomNavigationBar: _FloatingNavBar(
          selectedIndex: _tabIndex,
          inboxUnreadCount: widget.controller.unreadInboxCount,
          historyUnreadCount: widget.controller.unreadHistoryCount,
          onSelected: (i) {
            if (_tabIndex == i) return;
            setState(() => _tabIndex = i);
            if (i == 2) widget.controller.clearUnreadHistory();
          },
        ),
      ),
    );
  }
}

/// 按需懒挂载 + 隐藏态冻结复用容器（保留历史分页与滚动位置，避免后台页随扫描/进度重建）。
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

/// 液态玻璃悬浮胶囊底部导航栏（带弹性滑动高亮胶囊指示器与未读角标）。
class _FloatingNavBar extends StatelessWidget {
  const _FloatingNavBar({
    required this.selectedIndex,
    required this.inboxUnreadCount,
    required this.historyUnreadCount,
    required this.onSelected,
  });

  final int selectedIndex;
  final int inboxUnreadCount;
  final int historyUnreadCount;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    const tabCount = 4;
    final alignX = -1.0 + (2.0 * selectedIndex / (tabCount - 1));
    final activePillBg = isDark
        ? AppTheme.primaryBlue.withValues(alpha: 0.28)
        : const Color(0xFFEFF6FF);

    return SafeArea(
      minimum: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: LiquidGlass(
        borderRadius: 36,
        blurSigma: 12,
        useBlur: true,
        opacity: isDark ? 0.80 : 0.84,
        padding: const EdgeInsets.all(6),
        child: LayoutBuilder(
          builder: (ctx, constraints) {
            final itemWidth = constraints.maxWidth / tabCount;
            return SizedBox(
              height: 54,
              child: Stack(
                children: <Widget>[
                  AnimatedAlign(
                    alignment: Alignment(alignX, 0),
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeOutCubic,
                    child: Container(
                      width: itemWidth,
                      height: 54,
                      decoration: BoxDecoration(
                        color: activePillBg,
                        borderRadius: BorderRadius.circular(30),
                        border: Border.all(
                          color: isDark
                              ? Colors.white.withValues(alpha: 0.14)
                              : Colors.white,
                        ),
                      ),
                    ),
                  ),
                  Row(
                    children: <Widget>[
                      _NavItem(
                        icon: Icons.devices_outlined,
                        activeIcon: Icons.devices_rounded,
                        label: context.s.t('设备', '裝置', 'Devices'),
                        selected: selectedIndex == 0,
                        onTap: () => onSelected(0),
                      ),
                      _NavItem(
                        icon: Icons.inbox_outlined,
                        activeIcon: Icons.inbox_rounded,
                        label: context.s.t('新消息', '新訊息', 'Inbox'),
                        selected: selectedIndex == 1,
                        badgeCount: inboxUnreadCount,
                        onTap: () => onSelected(1),
                      ),
                      _NavItem(
                        icon: Icons.history_outlined,
                        activeIcon: Icons.history_rounded,
                        label: context.s.t('历史', '歷史', 'History'),
                        selected: selectedIndex == 2,
                        badgeCount: historyUnreadCount,
                        onTap: () => onSelected(2),
                      ),
                      _NavItem(
                        icon: Icons.settings_outlined,
                        activeIcon: Icons.settings_rounded,
                        label: context.s.settings,
                        selected: selectedIndex == 3,
                        onTap: () => onSelected(3),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.icon,
    required this.activeIcon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.badgeCount = 0,
  });

  final IconData icon;
  final IconData activeIcon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final int badgeCount;

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final activeFg = isDark ? const Color(0xFF60A5FA) : AppTheme.primaryBlue;
    final inactiveFg = AppTheme.mutedText(context);

    return Expanded(
      child: LiquidTap(
        onTap: onTap,
        pressedScale: 0.92,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Stack(
              clipBehavior: Clip.none,
              children: <Widget>[
                AnimatedScale(
                  scale: selected ? 1.08 : 1.0,
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOutBack,
                  child: Icon(
                    selected ? activeIcon : icon,
                    size: 22,
                    color: selected ? activeFg : inactiveFg,
                  ),
                ),
                if (badgeCount > 0)
                  Positioned(
                    right: -10,
                    top: -4,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 1,
                      ),
                      constraints: const BoxConstraints(minWidth: 16),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEF4444),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        badgeCount > 99 ? '99+' : '$badgeCount',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 9.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? activeFg : inactiveFg,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
