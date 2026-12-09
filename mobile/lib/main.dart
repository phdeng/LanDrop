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
import 'ui/settings_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const LanDropApp());
}

class LanDropApp extends StatefulWidget {
  const LanDropApp({super.key});

  @override
  State<LanDropApp> createState() => _LanDropAppState();
}

class _LanDropAppState extends State<LanDropApp> {
  final LanDropController _controller = LanDropController();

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
        home: _MainShell(controller: _controller),
      ),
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
  int _tabIndex = 0;
  String? _showingOfferId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.controller.addListener(_onControllerChanged);
    widget.controller.onNewTextToast = _showIncomingTextSnackBar;
    widget.controller.onInfoToast = _showInfoSnackBar;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.controller.removeListener(_onControllerChanged);
    widget.controller.onNewTextToast = null;
    widget.controller.onInfoToast = null;
    super.dispose();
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
    final pages = <Widget>[
      HomeScreen(controller: widget.controller),
      HistoryScreen(controller: widget.controller),
      SettingsScreen(controller: widget.controller),
    ];

    return LiquidBackground(
      child: Scaffold(
        extendBody: true,
        backgroundColor: Colors.transparent,
        body: AnimatedSwitcher(
          duration: const Duration(milliseconds: 180),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (child, animation) =>
              FadeTransition(opacity: animation, child: child),
          child: KeyedSubtree(
            key: ValueKey<int>(_tabIndex),
            child: pages[_tabIndex],
          ),
        ),
        bottomNavigationBar: _FloatingNavBar(
          selectedIndex: _tabIndex,
          onSelected: (i) => setState(() => _tabIndex = i),
        ),
      ),
    );
  }
}

/// 液态玻璃悬浮胶囊底部导航栏（带弹性滑动高亮胶囊指示器）。
class _FloatingNavBar extends StatelessWidget {
  const _FloatingNavBar({
    required this.selectedIndex,
    required this.onSelected,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final alignX = -1.0 + selectedIndex.toDouble();
    final activePillBg = isDark
        ? AppTheme.primaryBlue.withValues(alpha: 0.28)
        : const Color(0xFFEFF6FF);

    return SafeArea(
      minimum: const EdgeInsets.fromLTRB(26, 0, 26, 12),
      child: LiquidGlass(
        borderRadius: 36,
        blurSigma: 12,
        useBlur: true,
        opacity: isDark ? 0.80 : 0.84,
        padding: const EdgeInsets.all(6),
        child: LayoutBuilder(
          builder: (ctx, constraints) {
            final itemWidth = constraints.maxWidth / 3;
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
                        icon: Icons.history_outlined,
                        activeIcon: Icons.history_rounded,
                        label: context.s.t('历史', '歷史', 'History'),
                        selected: selectedIndex == 1,
                        onTap: () => onSelected(1),
                      ),
                      _NavItem(
                        icon: Icons.settings_outlined,
                        activeIcon: Icons.settings_rounded,
                        label: context.s.settings,
                        selected: selectedIndex == 2,
                        onTap: () => onSelected(2),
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
  });

  final IconData icon;
  final IconData activeIcon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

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
            AnimatedScale(
              scale: selected ? 1.08 : 1.0,
              duration: const Duration(milliseconds: 240),
              curve: Curves.easeOutBack,
              child: Icon(
                selected ? activeIcon : icon,
                size: 22,
                color: selected ? activeFg : inactiveFg,
              ),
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
