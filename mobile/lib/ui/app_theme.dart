import 'dart:ui';

import 'package:flutter/material.dart';

/// LanDrop 统一设计系统（高性能 Liquid Glass + 丝滑微动效 + 浅色/深色双主题）。
///
/// 性能原则：
/// 1. 背景流体光晕隔离在独立 RepaintBoundary 中，仅做极低开销静态光晕层，避免每帧触发全屏重绘；
/// 2. 普通卡片默认采用纯半透明镜面渐变 + 双层立体描边（0 saveLayer），仅在少数关键悬浮层按需启用轻量 blur；
/// 3. 交互动画统一收敛至 180-220ms + easeOutCubic，保证 120Hz 高刷屏跟手零延迟。
class AppTheme {
  AppTheme._();

  static const Color primaryBlue = Color(0xFF2563EB);
  static const Color primaryIndigo = Color(0xFF4F46E5);
  static const Color emerald = Color(0xFF10B981);
  static const Color lightCanvas = Color(0xFFE7EDF6);
  static const Color lightCard = Color(0xFFFFFFFF);
  static const Color lightBorder = Color(0xFFCBD5E1);
  static const Color darkCanvas = Color(0xFF070B12);
  static const Color darkCard = Color(0xFF172033);
  static const Color darkBorder = Color(0xFF334155);

  static const LinearGradient heroGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: <Color>[primaryBlue, primaryIndigo],
  );

  static ThemeData light() {
    final scheme = ColorScheme.fromSeed(
      seedColor: primaryBlue,
      brightness: Brightness.light,
      primary: primaryBlue,
      surface: lightCard,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: Colors.transparent,
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontSize: 26,
          fontWeight: FontWeight.w700,
          color: Color(0xFF0F172A),
          letterSpacing: -0.5,
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: lightCard.withValues(alpha: 0.96),
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: lightCard.withValues(alpha: 0.96),
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
      ),
    );
  }

  static ThemeData dark() {
    final scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF3B82F6),
      brightness: Brightness.dark,
      primary: const Color(0xFF3B82F6),
      surface: darkCard,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: Colors.transparent,
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontSize: 26,
          fontWeight: FontWeight.w700,
          color: Color(0xFFF1F5F9),
          letterSpacing: -0.5,
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: darkCard.withValues(alpha: 0.96),
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: darkCard.withValues(alpha: 0.96),
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
      ),
    );
  }

  static bool isDark(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark;

  static Color cardColor(BuildContext context) =>
      isDark(context) ? darkCard : lightCard;

  static Color borderColor(BuildContext context) =>
      isDark(context) ? darkBorder : lightBorder;

  static Color mutedText(BuildContext context) =>
      isDark(context) ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

  static ({IconData icon, Color bg, Color fg}) platformStyle(String platform) {
    switch (platform.toLowerCase()) {
      case 'darwin':
      case 'macos':
        return (
          icon: Icons.laptop_mac_rounded,
          bg: const Color(0xFF64748B),
          fg: Colors.white,
        );
      case 'win32':
      case 'windows':
        return (
          icon: Icons.desktop_windows_rounded,
          bg: const Color(0xFF0EA5E9),
          fg: Colors.white,
        );
      case 'linux':
        return (
          icon: Icons.computer_rounded,
          bg: const Color(0xFFF59E0B),
          fg: Colors.white,
        );
      case 'ios':
        return (
          icon: Icons.phone_iphone_rounded,
          bg: const Color(0xFF3B82F6),
          fg: Colors.white,
        );
      case 'android':
        return (
          icon: Icons.android_rounded,
          bg: const Color(0xFF10B981),
          fg: Colors.white,
        );
      default:
        return (
          icon: Icons.devices_rounded,
          bg: const Color(0xFF6366F1),
          fg: Colors.white,
        );
    }
  }
}

/// 高性能环境流体光晕背景：绘制在独立 RepaintBoundary 缓存层，零每帧重绘开销，
/// 主题切换时平滑过渡，保证前景所有切换与滚动稳定满帧。
class LiquidBackground extends StatelessWidget {
  const LiquidBackground({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final baseColor = isDark ? AppTheme.darkCanvas : AppTheme.lightCanvas;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      color: baseColor,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          RepaintBoundary(
            child: CustomPaint(
              isComplex: true,
              willChange: false,
              painter: _StaticAuraPainter(isDark: isDark),
            ),
          ),
          child,
        ],
      ),
    );
  }
}

class _StaticAuraPainter extends CustomPainter {
  const _StaticAuraPainter({required this.isDark});

  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    void drawBlob(Offset center, double radius, Color color) {
      final paint = Paint()
        ..shader = RadialGradient(
          colors: <Color>[color, color.withValues(alpha: 0)],
        ).createShader(Rect.fromCircle(center: center, radius: radius));
      canvas.drawCircle(center, radius, paint);
    }

    final w = size.width;
    final h = size.height;

    if (isDark) {
      drawBlob(
        Offset(w * 0.16, h * 0.14),
        w * 0.56,
        const Color(0xFF2563EB).withValues(alpha: 0.26),
      );
      drawBlob(
        Offset(w * 0.86, h * 0.34),
        w * 0.52,
        const Color(0xFF6366F1).withValues(alpha: 0.20),
      );
      drawBlob(
        Offset(w * 0.30, h * 0.86),
        w * 0.50,
        const Color(0xFF0EA5E9).withValues(alpha: 0.16),
      );
    } else {
      drawBlob(
        Offset(w * 0.16, h * 0.14),
        w * 0.56,
        const Color(0xFF3B82F6).withValues(alpha: 0.20),
      );
      drawBlob(
        Offset(w * 0.86, h * 0.34),
        w * 0.52,
        const Color(0xFF8B5CF6).withValues(alpha: 0.15),
      );
      drawBlob(
        Offset(w * 0.30, h * 0.86),
        w * 0.50,
        const Color(0xFF14B8A6).withValues(alpha: 0.13),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _StaticAuraPainter oldDelegate) =>
      oldDelegate.isDark != isDark;
}

/// 轻快弹性按压微交互（80ms 轻压 / 180ms 弹性回弹，跟手无延迟）。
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

  void _setPressed(bool v) {
    if (_pressed == v) return;
    setState(() => _pressed = v);
  }

  @override
  Widget build(BuildContext context) {
    final interactive = widget.onTap != null || widget.onLongPress != null;
    if (!interactive) return widget.child;

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTapDown: (_) => _setPressed(true),
      onTapUp: (_) => _setPressed(false),
      onTapCancel: () => _setPressed(false),
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      child: AnimatedScale(
        scale: _pressed ? widget.pressedScale : 1.0,
        duration: Duration(milliseconds: _pressed ? 80 : 180),
        curve: Curves.easeOutCubic,
        child: widget.child,
      ),
    );
  }
}

/// 高性能液态玻璃容器：
/// - 默认 `useBlur = false`：采用镜面高光渐变 + 双层立体描边 + 轻阴影，0 saveLayer，满帧丝滑；
/// - 关键悬浮层可显式开启 `useBlur = true`（如悬浮导航栏）叠加轻量高斯模糊。
class LiquidGlass extends StatelessWidget {
  const LiquidGlass({
    super.key,
    required this.child,
    this.borderRadius = 22,
    this.blurSigma = 10,
    this.useBlur = false,
    this.padding,
    this.borderColor,
    this.borderWidth = 1,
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
    final isDark = AppTheme.isDark(context);
    final fillOpacity = opacity ?? (isDark ? 0.86 : 0.90);
    final topColor = (isDark ? const Color(0xFF1E293B) : Colors.white)
        .withValues(alpha: fillOpacity);
    final bottomColor =
        (isDark ? const Color(0xFF131C2E) : const Color(0xFFF8FAFC))
            .withValues(alpha: (fillOpacity - 0.08).clamp(0.2, 1.0));
    final outerStroke = borderColor ??
        (isDark
            ? const Color(0xFF64748B).withValues(alpha: 0.38)
            : const Color(0xFF94A3B8).withValues(alpha: 0.34));
    final innerHighlight = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.white.withValues(alpha: 0.88);

    final innerContent = Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(borderRadius),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[topColor, bottomColor],
        ),
        border: Border.all(color: outerStroke, width: borderWidth),
      ),
      child: Container(
        padding: padding,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(
            (borderRadius - borderWidth).clamp(0.0, borderRadius),
          ),
          border: Border.all(color: innerHighlight, width: 0.8),
        ),
        child: child,
      ),
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(borderRadius),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: (isDark ? Colors.black : const Color(0xFF0F172A))
                .withValues(alpha: isDark ? 0.36 : 0.07),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
          BoxShadow(
            color: (isDark ? Colors.black : const Color(0xFF1E293B))
                .withValues(alpha: isDark ? 0.24 : 0.04),
            blurRadius: 4,
            offset: const Offset(0, 1.5),
          ),
        ],
      ),
      child: useBlur
          ? ClipRRect(
              borderRadius: BorderRadius.circular(borderRadius),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
                child: innerContent,
              ),
            )
          : ClipRRect(
              borderRadius: BorderRadius.circular(borderRadius),
              child: innerContent,
            ),
    );
  }
}

/// 极速丝滑液态滑块分段切换器（200ms easeOutCubic，无 BackdropFilter 拖累，零延迟响应）。
class LiquidSegmentedControl extends StatelessWidget {
  const LiquidSegmentedControl({
    super.key,
    required this.labels,
    required this.selectedIndex,
    required this.onChanged,
    this.accentActive = false,
  });

  final List<String> labels;
  final int selectedIndex;
  final ValueChanged<int> onChanged;
  final bool accentActive;

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final count = labels.length;
    final alignX = count <= 1 ? 0.0 : -1.0 + (2.0 * selectedIndex / (count - 1));

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: isDark
            ? const Color(0xFF0F172A).withValues(alpha: 0.84)
            : const Color(0xFFD5DFEE).withValues(alpha: 0.82),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: isDark
              ? const Color(0xFF475569).withValues(alpha: 0.42)
              : const Color(0xFF94A3B8).withValues(alpha: 0.36),
        ),
      ),
      child: LayoutBuilder(
        builder: (ctx, constraints) {
          final itemWidth = constraints.maxWidth / count;
          return SizedBox(
            height: 36,
            child: Stack(
              children: <Widget>[
                AnimatedAlign(
                  alignment: Alignment(alignX, 0),
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOutCubic,
                  child: Container(
                    width: itemWidth,
                    height: 36,
                    decoration: BoxDecoration(
                      color: accentActive
                          ? AppTheme.primaryBlue
                          : (isDark
                              ? const Color(0xFF2563EB).withValues(alpha: 0.46)
                              : Colors.white),
                      borderRadius: BorderRadius.circular(14),
                      border: accentActive
                          ? null
                          : Border.all(
                              color: isDark
                                  ? const Color(0xFF60A5FA)
                                      .withValues(alpha: 0.45)
                                  : const Color(0xFFCBD5E1)
                                      .withValues(alpha: 0.65),
                            ),
                      boxShadow: <BoxShadow>[
                        BoxShadow(
                          color: Colors.black
                              .withValues(alpha: isDark ? 0.28 : 0.09),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                  ),
                ),
                Row(
                  children: List<Widget>.generate(count, (i) {
                    final active = selectedIndex == i;
                    return Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => onChanged(i),
                        child: Center(
                          child: Text(
                            labels[i],
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight:
                                  active ? FontWeight.w700 : FontWeight.w500,
                              color: active
                                  ? ((accentActive || isDark)
                                      ? Colors.white
                                      : const Color(0xFF0F172A))
                                  : AppTheme.mutedText(ctx),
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

/// 顶栏统一圆形玻璃按钮。
class CircleActionButton extends StatelessWidget {
  const CircleActionButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.loading = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    return Tooltip(
      message: tooltip,
      child: LiquidTap(
        onTap: loading ? null : onPressed,
        pressedScale: 0.92,
        child: LiquidGlass(
          borderRadius: 999,
          child: SizedBox(
            width: 38,
            height: 38,
            child: Center(
              child: loading
                  ? const SizedBox(
                      width: 17,
                      height: 17,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(
                      icon,
                      size: 19,
                      color: isDark
                          ? const Color(0xFFE2E8F0)
                          : const Color(0xFF1E293B),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 统一高性能液态玻璃卡片容器。
class SurfaceCard extends StatelessWidget {
  const SurfaceCard({
    super.key,
    required this.child,
    this.padding,
    this.margin,
    this.borderRadius = 20,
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
    final card = LiquidGlass(
      borderRadius: borderRadius,
      padding: padding,
      borderColor: borderColor,
      borderWidth: borderWidth,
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

/// 统一的破坏性操作二次确认弹窗（删除/移除防误触）。
Future<bool> showDestructiveConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  required String cancelLabel,
  required String confirmLabel,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(
        title,
        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
      ),
      content: Text(
        message,
        style: TextStyle(
          fontSize: 14,
          height: 1.5,
          color: AppTheme.mutedText(ctx),
        ),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text(cancelLabel),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(ctx).colorScheme.error,
            foregroundColor: Theme.of(ctx).colorScheme.onError,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return confirmed == true;
}
