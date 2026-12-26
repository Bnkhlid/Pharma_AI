import 'dart:ui';

import 'package:material_ui/material_ui.dart';
import '../core/core.dart';

/// Light Mint -> White (light) or Deep Petrol gradient backdrop (dark) with clean
/// non-grey ambient decorative accents in soft mint and warm brown.
class PharmaGlassBackdrop extends StatelessWidget {
  const PharmaGlassBackdrop({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final topOrbColor = isDark ? AppColors.secondaryTeal : AppColors.secondaryTeal;
    final bottomOrbColor = isDark ? AppColors.darkAccent : AppColors.secondaryTeal;

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: isDark
              ? const [AppColors.darkGradientStart, AppColors.darkGradientEnd]
              : const [
                  AppColors.lightGradientStart,
                  AppColors.lightGradientEnd,
                ],
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          IgnorePointer(
            child: Align(
              alignment: const Alignment(0.95, -0.82),
              child: Container(
                width: 220,
                height: 220,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      topOrbColor.withValues(alpha: isDark ? 0.14 : 0.10),
                      topOrbColor.withValues(alpha: 0.0),
                    ],
                  ),
                ),
              ),
            ),
          ),
          IgnorePointer(
            child: Align(
              alignment: const Alignment(-0.88, 0.58),
              child: Container(
                width: 240,
                height: 240,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      bottomOrbColor.withValues(alpha: isDark ? 0.10 : 0.07),
                      bottomOrbColor.withValues(alpha: 0.0),
                    ],
                  ),
                ),
              ),
            ),
          ),
          child,
        ],
      ),
    );
  }
}

/// Reusable translucent glassmorphism surface.
/// Keep [useBlur] enabled only on hero cards, frosted bars, and dialogs.
class PharmaGlassSurface extends StatelessWidget {
  const PharmaGlassSurface({
    super.key,
    required this.child,
    this.padding,
    this.borderRadius = AppSpacing.radiusCardMin,
    this.creamTint = false,
    this.useBlur = false,
    this.blurSigma = 10,
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final double borderRadius;
  final bool creamTint;
  final bool useBlur;
  final double blurSigma;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final Color fillColor = isDark
        ? (creamTint ? AppColors.darkSurfaceElevated : AppColors.darkSurface)
        : (creamTint
            ? Color.alphaBlend(
                AppColors.creamHeroTint.withValues(alpha: 0.58),
                Colors.white.withValues(alpha: 0.68),
              )
            : AppColors.lightSurfaceGlass);
    final Color borderColor = isDark
        ? (creamTint
            ? AppColors.darkAccent.withValues(alpha: 0.28)
            : AppColors.darkBorder)
        : (creamTint
            ? AppColors.primary.withValues(alpha: 0.22)
            : AppColors.lightBorder);
    final radius = BorderRadius.circular(borderRadius);

    Widget content = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: fillColor,
        borderRadius: radius,
        border: Border.all(color: borderColor, width: 1),
        boxShadow: [
          BoxShadow(
            color: (isDark ? Colors.black : AppColors.primary)
                .withValues(alpha: isDark ? 0.26 : 0.06),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: child,
    );

    if (onTap != null) {
      content = Material(
        color: Colors.transparent,
        borderRadius: radius,
        child: InkWell(
          onTap: onTap,
          borderRadius: radius,
          child: content,
        ),
      );
    }

    if (!useBlur) {
      return ClipRRect(
        borderRadius: radius,
        child: content,
      );
    }

    return ClipRRect(
      borderRadius: radius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
        child: content,
      ),
    );
  }
}

/// Frosted glass AppBar using blurred translucent white (light) or white-washed dark petrol.
class PharmaGlassAppBar extends StatelessWidget implements PreferredSizeWidget {
  const PharmaGlassAppBar({
    super.key,
    required this.title,
    this.leading,
    this.actions,
    this.centerTitle = true,
    this.isBrandWordmark = false,
  });

  final Widget title;
  final Widget? leading;
  final List<Widget>? actions;
  final bool centerTitle;
  final bool isBrandWordmark;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? AppColors.darkAppBarGlass : AppColors.lightAppBarGlass;
    final border = isDark ? AppColors.darkBorder : AppColors.lightBorder;

    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
        child: AppBar(
          backgroundColor: bg,
          centerTitle: centerTitle,
          leading: leading,
          title: isBrandWordmark
              ? DefaultTextStyle.merge(
                  style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                        color: isDark ? AppColors.darkMintText : AppColors.primary,
                        fontWeight: FontWeight.w700,
                      ),
                  child: title,
                )
              : title,
          actions: actions,
          shape: Border(bottom: BorderSide(color: border, width: 1)),
        ),
      ),
    );
  }
}

/// Pharma AI capsule + heartbeat pulse mark matching the app launcher icon.
class PharmaCapsuleLogo extends StatelessWidget {
  const PharmaCapsuleLogo({
    super.key,
    this.size = 40,
    this.onSurfaceDark = false,
  });

  final double size;
  final bool onSurfaceDark;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = (onSurfaceDark || isDark)
        ? AppColors.darkAccent
        : AppColors.primary;
    final fg = (onSurfaceDark || isDark)
        ? AppColors.darkBackground
        : Colors.white;

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(size * 0.28),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.22),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Center(
        child: CustomPaint(
          size: Size(size * 0.72, size * 0.72),
          painter: _CapsulePulsePainter(color: fg, cutoutColor: bg),
        ),
      ),
    );
  }
}

class _CapsulePulsePainter extends CustomPainter {
  const _CapsulePulsePainter({
    required this.color,
    required this.cutoutColor,
  });

  final Color color;
  final Color cutoutColor;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    canvas.save();
    canvas.translate(w / 2, h / 2);
    canvas.rotate(0.55);

    final capsuleRect = Rect.fromCenter(
      center: Offset.zero,
      width: w * 0.42,
      height: h * 0.86,
    );
    final capsuleRRect = RRect.fromRectAndRadius(
      capsuleRect,
      Radius.circular(w * 0.21),
    );
    canvas.drawRRect(capsuleRRect, Paint()..color = color);
    canvas.restore();

    // Clean heartbeat pulse cutout + bright stroke across the capsule
    final pulse = Path()
      ..moveTo(w * 0.04, h * 0.56)
      ..lineTo(w * 0.30, h * 0.56)
      ..lineTo(w * 0.40, h * 0.34)
      ..lineTo(w * 0.54, h * 0.74)
      ..lineTo(w * 0.66, h * 0.48)
      ..lineTo(w * 0.72, h * 0.56)
      ..lineTo(w * 0.96, h * 0.56);

    canvas.drawPath(
      pulse,
      Paint()
        ..color = cutoutColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.14
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawPath(
      pulse,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.075
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(covariant _CapsulePulsePainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.cutoutColor != cutoutColor;
}
