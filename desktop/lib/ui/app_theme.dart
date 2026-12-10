import 'dart:io';

import 'package:flutter/material.dart';

/// LanDrop 桌面端 Apple macOS Sequoia 原生视觉系统：
/// 零背景渐变、零多余线框、通顶双栏 Split View 材质反差与无框交互控件。
class AppTheme {
  AppTheme._();

  // ---- Apple System Colors ----
  static const Color primaryBlue = Color(0xFF007AFF);
  static const Color primaryBlueDark = Color(0xFF0A84FF);
  static const Color emerald = Color(0xFF34C759);
  static const Color emeraldDark = Color(0xFF30D158);
  static const Color amber = Color(0xFFFF9500);
  static const Color destructiveLight = Color(0xFFFF3B30);
  static const Color destructiveDark = Color(0xFFFF453A);

  // ---- Surfaces ----
  static const Color lightCanvas = Color(0xFFFFFFFF);
  static const Color darkCanvas = Color(0xFF1E1E1E);

  static const Color lightSidebar = Color(0xFFF3F3F5);
  static const Color darkSidebar = Color(0xFF242426);

  static const Color lightRecessed = Color(0xFFF7F7F9);
  static const Color darkRecessed = Color(0xFF252527);

  static bool isDark(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark;

  static Color accent(BuildContext context) =>
      isDark(context) ? primaryBlueDark : primaryBlue;

  static Color canvasBg(BuildContext context) =>
      isDark(context) ? darkCanvas : lightCanvas;

  static Color sidebarBg(BuildContext context) =>
      isDark(context) ? darkSidebar : lightSidebar;

  static Color recessedBg(BuildContext context) =>
      isDark(context) ? darkRecessed : lightRecessed;

  static Color hairlineColor(BuildContext context) => isDark(context)
      ? Colors.white.withValues(alpha: 0.085)
      : Colors.black.withValues(alpha: 0.08);

  static Color subtleHairline(BuildContext context) => isDark(context)
      ? Colors.white.withValues(alpha: 0.06)
      : Colors.black.withValues(alpha: 0.055);

  static Color primaryText(BuildContext context) =>
      isDark(context) ? const Color(0xFFF5F5F7) : const Color(0xFF1D1D1F);

  static Color mutedText(BuildContext context) =>
      isDark(context) ? const Color(0xFF98989D) : const Color(0xFF6E6E73);

  static Color tertiaryText(BuildContext context) =>
      isDark(context) ? const Color(0xFF636366) : const Color(0xFF8E8E93);

  static Color borderColor(BuildContext context) => isDark(context)
      ? Colors.white.withValues(alpha: 0.10)
      : Colors.black.withValues(alpha: 0.10);

  static Color hoverFill(BuildContext context) => isDark(context)
      ? Colors.white.withValues(alpha: 0.07)
      : Colors.black.withValues(alpha: 0.05);

  static Color cardColor(BuildContext context) => recessedBg(context);

  /// 平台原生清晰字体：Windows 默认使用 Microsoft YaHei UI + Segoe UI，避免中文回退宋体发虚。
  static String? get _platformFontFamily =>
      Platform.isWindows ? 'Microsoft YaHei UI' : null;

  static List<String> get _platformFontFallback => Platform.isWindows
      ? const <String>['Segoe UI', 'Microsoft YaHei']
      : const <String>['PingFang SC', 'Hiragino Sans GB', 'Noto Sans CJK SC'];

  static ThemeData light() {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: primaryBlue,
      brightness: Brightness.light,
      primary: primaryBlue,
      error: destructiveLight,
      surface: lightCanvas,
    );
    return ThemeData(
      useMaterial3: true,
      fontFamily: _platformFontFamily,
      fontFamilyFallback: _platformFontFallback,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: lightCanvas,
      dividerColor: Colors.black.withValues(alpha: 0.08),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xFF1D1D1F),
        contentTextStyle: const TextStyle(color: Colors.white, fontSize: 13),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: lightCanvas,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: Colors.black.withValues(alpha: 0.08)),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: primaryBlue,
          foregroundColor: Colors.white,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          minimumSize: const Size(0, 30),
          textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: const Color(0xFF1D1D1F),
          backgroundColor: Colors.white,
          side: BorderSide(color: Colors.black.withValues(alpha: 0.12)),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          minimumSize: const Size(0, 30),
          textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: primaryBlue,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          minimumSize: const Size(0, 28),
          textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
        ),
      ),
    );
  }

  static ThemeData dark() {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: primaryBlueDark,
      brightness: Brightness.dark,
      primary: primaryBlueDark,
      error: destructiveDark,
      surface: darkCanvas,
    );
    return ThemeData(
      useMaterial3: true,
      fontFamily: _platformFontFamily,
      fontFamilyFallback: _platformFontFallback,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: darkCanvas,
      dividerColor: Colors.white.withValues(alpha: 0.085),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xFF2C2C2E),
        contentTextStyle: const TextStyle(color: Color(0xFFF5F5F7), fontSize: 13),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: const Color(0xFF262628),
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: primaryBlueDark,
          foregroundColor: Colors.white,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          minimumSize: const Size(0, 30),
          textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: const Color(0xFFF5F5F7),
          backgroundColor: const Color(0xFF2C2C2E),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          minimumSize: const Size(0, 30),
          textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: primaryBlueDark,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          minimumSize: const Size(0, 28),
          textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
        ),
      ),
    );
  }

  /// 克制单色平台图标样式（不再五颜六色分散焦点）。
  static ({IconData icon, Color bg, Color fg}) platformStyle(String platform) {
    final icon = switch (platform.toLowerCase()) {
      'darwin' || 'macos' => Icons.laptop_mac_rounded,
      'win32' || 'windows' => Icons.desktop_windows_rounded,
      'ios' => Icons.phone_iphone_rounded,
      'android' => Icons.phone_android_rounded,
      'linux' => Icons.terminal_rounded,
      _ => Icons.devices_rounded,
    };
    return (
      icon: icon,
      bg: Colors.transparent,
      fg: const Color(0xFF6E6E73),
    );
  }
}

/// 纯色无渐变画布包装（兼容既有调用点，彻底消除渐变背景）。
class LiquidBackground extends StatelessWidget {
  const LiquidBackground({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: AppTheme.canvasBg(context),
      child: child,
    );
  }
}

/// 克制微交互按压容器（100ms 轻柔缩放）。
class LiquidTap extends StatefulWidget {
  const LiquidTap({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.pressedScale = 0.97,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double pressedScale;

  @override
  State<LiquidTap> createState() => _LiquidTapState();
}

class _LiquidTapState extends State<LiquidTap> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      onTapDown: (_) {
        if (widget.onTap != null || widget.onLongPress != null) {
          setState(() => _pressed = true);
        }
      },
      onTapUp: (_) {
        if (_pressed) setState(() => _pressed = false);
      },
      onTapCancel: () {
        if (_pressed) setState(() => _pressed = false);
      },
      child: AnimatedScale(
        scale: _pressed ? widget.pressedScale : 1.0,
        duration: const Duration(milliseconds: 90),
        curve: Curves.easeOutCubic,
        child: widget.child,
      ),
    );
  }
}

/// 轻盈柔和材质容器（替代厚重毛玻璃框，无阴影或极轻分隔）。
class LiquidGlass extends StatelessWidget {
  const LiquidGlass({
    super.key,
    required this.child,
    this.borderRadius = 12,
    this.blurSigma = 0,
    this.useBlur = false,
    this.padding,
    this.borderColor,
    this.borderWidth = 0.5,
    this.opacity,
  });

  final Widget child;
  final double borderRadius;
  final double blurSigma;
  final bool useBlur;
  final EdgeInsetsGeometry? padding;
  final Color? borderColor;
  final double borderWidth;
  final double? opacity;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: AppTheme.recessedBg(context),
        borderRadius: BorderRadius.circular(borderRadius),
        border: borderColor != null
            ? Border.all(color: borderColor!, width: borderWidth)
            : null,
      ),
      child: child,
    );
  }
}

/// 跨平台（macOS / Windows / Linux / Ubuntu）原生分段控制器。
/// 默认保持浅色白滑块/深色深灰滑块；当 `accentActive: true`（设置页）时，浅色与深色主题统一使用正常蓝色选中态。
class LiquidSegmentedControl extends StatelessWidget {
  const LiquidSegmentedControl({
    super.key,
    required this.labels,
    required this.selectedIndex,
    required this.onChanged,
    this.height = 26,
    this.fontSize = 12.5,
    this.padding = 2,
    this.accentActive = false,
  });

  final List<String> labels;
  final int selectedIndex;
  final ValueChanged<int> onChanged;
  final double height;
  final double fontSize;
  final double padding;
  final bool accentActive;

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final count = labels.length;
    final safeIdx = selectedIndex.clamp(0, count - 1);
    final alignX = count <= 1 ? 0.0 : -1.0 + (2.0 * safeIdx / (count - 1));
    final activeColor = accentActive
        ? AppTheme.accent(context)
        : (isDark ? const Color(0xFF3A3A3C) : Colors.white);

    return Container(
      padding: EdgeInsets.all(padding),
      decoration: BoxDecoration(
        color: isDark
            ? Colors.white.withValues(alpha: 0.08)
            : Colors.black.withValues(alpha: 0.055),
        borderRadius: BorderRadius.circular(8),
      ),
      child: LayoutBuilder(
        builder: (ctx, constraints) {
          final itemWidth = constraints.maxWidth / count;
          return SizedBox(
            height: height,
            child: Stack(
              children: <Widget>[
                if (selectedIndex >= 0 && selectedIndex < count)
                  AnimatedAlign(
                    alignment: Alignment(alignX, 0),
                    duration: const Duration(milliseconds: 160),
                    curve: Curves.easeOutCubic,
                    child: Container(
                      width: itemWidth,
                      height: height,
                      decoration: BoxDecoration(
                        color: activeColor,
                        borderRadius: BorderRadius.circular(6),
                        boxShadow: (!accentActive && !isDark)
                            ? <BoxShadow>[
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.10),
                                  blurRadius: 2,
                                  offset: const Offset(0, 1),
                                ),
                              ]
                            : null,
                      ),
                    ),
                  ),
                Row(
                  children: List<Widget>.generate(count, (i) {
                    final active = selectedIndex == i;
                    return Expanded(
                      child: MouseRegion(
                        cursor: SystemMouseCursors.click,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => onChanged(i),
                          child: Center(
                            child: Text(
                              labels[i],
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: fontSize,
                                fontWeight:
                                    active ? FontWeight.w600 : FontWeight.w400,
                                color: active
                                    ? (accentActive
                                        ? Colors.white
                                        : AppTheme.primaryText(ctx))
                                    : AppTheme.mutedText(ctx),
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  }),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// macOS 无框工具栏图标按钮（默认完全无底无框，Hover 才浮现柔和圆角底色）。
class CircleActionButton extends StatefulWidget {
  const CircleActionButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.loading = false,
    this.selected = false,
    this.size = 28,
    this.iconSize = 16,
    this.iconColor,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool loading;
  final bool selected;
  final double size;
  final double iconSize;
  final Color? iconColor;

  @override
  State<CircleActionButton> createState() => _CircleActionButtonState();
}

class _CircleActionButtonState extends State<CircleActionButton> {
  bool _hovering = false;

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final enabled = !widget.loading && widget.onPressed != null;
    final activeColor = AppTheme.accent(context);
    final bgColor = widget.selected
        ? activeColor.withValues(alpha: isDark ? 0.20 : 0.12)
        : (_hovering && enabled
            ? AppTheme.hoverFill(context)
            : Colors.transparent);
    final fgColor = !enabled
        ? AppTheme.tertiaryText(context)
        : (widget.iconColor != null
            ? widget.iconColor!
            : (widget.selected
                ? activeColor
                : (_hovering
                    ? AppTheme.primaryText(context)
                    : (isDark
                        ? const Color(0xFFAEAEB2)
                        : const Color(0xFF515154)))));

    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        onEnter: (_) => setState(() => _hovering = true),
        onExit: (_) => setState(() => _hovering = false),
        child: LiquidTap(
          onTap: enabled ? widget.onPressed : null,
          pressedScale: 0.94,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            width: widget.size,
            height: widget.size,
            decoration: BoxDecoration(
              color: bgColor,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Center(
              child: widget.loading
                  ? SizedBox(
                      width: widget.iconSize - 2,
                      height: widget.iconSize - 2,
                      child: const CircularProgressIndicator(strokeWidth: 1.8),
                    )
                  : Icon(widget.icon, size: widget.iconSize, color: fgColor),
            ),
          ),
        ),
      ),
    );
  }
}

/// 轻盈 Apple 分组/列表项表面（无重边框、无重阴影）。
class SurfaceCard extends StatelessWidget {
  const SurfaceCard({
    super.key,
    required this.child,
    this.padding,
    this.margin,
    this.borderRadius = 10,
    this.borderColor,
    this.borderWidth = 1,
    this.onTap,
    this.onLongPress,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final double borderRadius;
  final Color? borderColor;
  final double borderWidth;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final card = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: AppTheme.recessedBg(context),
        borderRadius: BorderRadius.circular(borderRadius),
        border: borderColor != null
            ? Border.all(color: borderColor!, width: borderWidth)
            : Border.all(color: AppTheme.subtleHairline(context), width: 0.5),
      ),
      child: child,
    );

    final wrapped = (onTap != null || onLongPress != null)
        ? LiquidTap(
            onTap: onTap,
            onLongPress: onLongPress,
            child: card,
          )
        : card;

    if (margin != null) {
      return Padding(padding: margin!, child: wrapped);
    }
    return wrapped;
  }
}

/// 统一的破坏性操作二次确认弹窗（用于所有删除、清空与移除按钮，防误触）。
Future<bool> showDestructiveConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  required String cancelLabel,
  required String confirmLabel,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) {
      final errColor = Theme.of(ctx).colorScheme.error;
      return AlertDialog(
        title: Text(
          title,
          style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600),
        ),
        content: Text(
          message,
          style: TextStyle(
            fontSize: 13,
            height: 1.5,
            color: AppTheme.mutedText(ctx),
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(cancelLabel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: errColor,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(confirmLabel),
          ),
        ],
      );
    },
  );
  return confirmed == true;
}
