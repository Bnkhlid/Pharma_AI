import 'dart:ui';

import 'package:material_ui/material_ui.dart';
import '../core/core.dart';

class PharmaNavItem {
  const PharmaNavItem({
    required this.icon,
    required this.activeIcon,
    required this.label,
    this.badgeCount = 0,
  });

  final IconData icon;
  final IconData activeIcon;
  final String label;
  final int badgeCount;
}

/// Floating frosted-glass bottom navigation bar with:
/// - 5 equal-width slots (every item ALWAYS shows icon + label)
/// - Correct RTL in Arabic and LTR in English
/// - Only the selected item highlighted in petrol/teal
/// - Raised prominent central AI button staying inside its equal slot
/// - Minimum 48dp touch targets and zero overflow on small screens / large fonts
class PharmaFloatingNavBar extends StatelessWidget {
  const PharmaFloatingNavBar({
    super.key,
    required this.items,
    required this.currentIndex,
    required this.onTap,
  });

  final List<PharmaNavItem> items;
  final int currentIndex;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final glassFill = isDark ? AppColors.darkNavGlass : AppColors.lightNavGlass;
    final borderColor = isDark ? AppColors.darkBorder : AppColors.lightBorder;
    final activeColor = isDark ? AppColors.darkAccent : AppColors.primary;
    final activeBg = isDark
        ? AppColors.darkAccent.withValues(alpha: 0.18)
        : AppColors.primary.withValues(alpha: 0.11);
    final mutedColor = isDark
        ? AppColors.darkMintText.withValues(alpha: 0.72)
        : AppColors.lightSecondaryText;

    final systemBottom = AppSpacing.systemBottomInset(context);

    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.sm + 2,
        0,
        AppSpacing.sm + 2,
        systemBottom + AppSpacing.floatingNavBottomMargin,
      ),
      child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppSpacing.radiusCard),
            boxShadow: [
              BoxShadow(
                color: (isDark ? Colors.black : AppColors.primary)
                    .withValues(alpha: isDark ? 0.42 : 0.14),
                blurRadius: 24,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(AppSpacing.radiusCard),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
              child: Container(
                height: AppSpacing.floatingNavHeight,
                padding: const EdgeInsets.symmetric(
                  horizontal: 6,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: glassFill,
                  borderRadius: BorderRadius.circular(AppSpacing.radiusCard),
                  border: Border.all(color: borderColor, width: 1.1),
                ),
                child: Row(
                  children: List.generate(items.length, (index) {
                    final item = items[index];
                    final isSelected = index == currentIndex;
                    final isCenter =
                        items.length >= 3 && index == items.length ~/ 2;

                    if (isCenter) {
                      return Expanded(
                        flex: 1,
                        child: Semantics(
                          label: item.label,
                          selected: isSelected,
                          button: true,
                          child: InkWell(
                            onTap: () => onTap(index),
                            borderRadius: BorderRadius.circular(20),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(
                                minHeight: AppSpacing.minTouchTarget,
                              ),
                              child: Center(
                                child: Transform.translate(
                                  offset: const Offset(0, -4),
                                  child: AnimatedContainer(
                                    duration: const Duration(milliseconds: 200),
                                    curve: Curves.easeOutCubic,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 7,
                                    ),
                                    decoration: BoxDecoration(
                                      gradient: LinearGradient(
                                        begin: Alignment.topLeft,
                                        end: Alignment.bottomRight,
                                        colors: isDark
                                            ? [
                                                AppColors.darkAccent,
                                                AppColors.secondaryTeal,
                                              ]
                                            : [
                                                AppColors.primary,
                                                AppColors.secondaryTeal,
                                              ],
                                      ),
                                      borderRadius: BorderRadius.circular(18),
                                      border: Border.all(
                                        color: isDark
                                            ? AppColors.darkBackground
                                            : Colors.white,
                                        width: isSelected ? 2.2 : 1.5,
                                      ),
                                      boxShadow: [
                                        BoxShadow(
                                          color: activeColor.withValues(
                                            alpha: isSelected ? 0.45 : 0.25,
                                          ),
                                          blurRadius: isSelected ? 14 : 9,
                                          offset: const Offset(0, 4),
                                        ),
                                      ],
                                    ),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        SizedBox(
                                          width: 21,
                                          height: 21,
                                          child: CustomPaint(
                                            painter: _MinimalSparklePainter(
                                              color: isDark
                                                  ? AppColors.darkBackground
                                                  : Colors.white,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          item.label,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          textAlign: TextAlign.center,
                                          style: Theme.of(context)
                                              .textTheme
                                              .labelSmall
                                              ?.copyWith(
                                                fontSize: 10.5,
                                                height: 1.1,
                                                color: isDark
                                                    ? AppColors.darkBackground
                                                    : Colors.white,
                                                fontWeight: FontWeight.w700,
                                              ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    }

                    return Expanded(
                      flex: 1,
                      child: Semantics(
                        label: item.label,
                        selected: isSelected,
                        button: true,
                        child: InkWell(
                          onTap: () => onTap(index),
                          borderRadius: BorderRadius.circular(18),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            curve: Curves.easeOutCubic,
                            constraints: const BoxConstraints(
                              minHeight: AppSpacing.minTouchTarget,
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 2,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: isSelected ? activeBg : Colors.transparent,
                              borderRadius: BorderRadius.circular(18),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                _NavIconWithBadge(
                                  icon: isSelected
                                      ? item.activeIcon
                                      : item.icon,
                                  color: isSelected ? activeColor : mutedColor,
                                  badgeCount: item.badgeCount,
                                ),
                                const SizedBox(height: 3),
                                FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    item.label,
                                    maxLines: 1,
                                    softWrap: false,
                                    textAlign: TextAlign.center,
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelSmall
                                        ?.copyWith(
                                          fontSize: 10.5,
                                          height: 1.1,
                                          color: isSelected
                                              ? activeColor
                                              : mutedColor,
                                          fontWeight: isSelected
                                              ? FontWeight.w700
                                              : FontWeight.w500,
                                        ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  }),
                ),
              ),
            ),
          ),
        ),
      );
  }
}

class _MinimalSparklePainter extends CustomPainter {
  const _MinimalSparklePainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    final cx = size.width * 0.45;
    final cy = size.height * 0.52;
    final r = size.width * 0.40;
    final mainStar = Path()
      ..moveTo(cx, cy - r)
      ..quadraticBezierTo(cx, cy, cx + r, cy)
      ..quadraticBezierTo(cx, cy, cx, cy + r)
      ..quadraticBezierTo(cx, cy, cx - r, cy)
      ..quadraticBezierTo(cx, cy, cx, cy - r)
      ..close();
    canvas.drawPath(mainStar, paint);

    final sx = size.width * 0.80;
    final sy = size.height * 0.22;
    final sr = size.width * 0.14;
    final accentStar = Path()
      ..moveTo(sx, sy - sr)
      ..quadraticBezierTo(sx, sy, sx + sr, sy)
      ..quadraticBezierTo(sx, sy, sx, sy + sr)
      ..quadraticBezierTo(sx, sy, sx - sr, sy)
      ..quadraticBezierTo(sx, sy, sx, sy - sr)
      ..close();
    canvas.drawPath(accentStar, paint);
  }

  @override
  bool shouldRepaint(covariant _MinimalSparklePainter oldDelegate) =>
      oldDelegate.color != color;
}

class _NavIconWithBadge extends StatelessWidget {
  const _NavIconWithBadge({
    required this.icon,
    required this.color,
    required this.badgeCount,
  });

  final IconData icon;
  final Color color;
  final int badgeCount;

  @override
  Widget build(BuildContext context) {
    final baseIcon = Icon(icon, size: 22, color: color);
    if (badgeCount <= 0) return baseIcon;

    return Stack(
      clipBehavior: Clip.none,
      children: [
        baseIcon,
        PositionedDirectional(
          top: -6,
          end: -8,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
            constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
            decoration: const BoxDecoration(
              color: AppColors.accentBadge,
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: Text(
              badgeCount > 9 ? '9+' : '$badgeCount',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 9.5,
                fontWeight: FontWeight.w700,
                height: 1.1,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
