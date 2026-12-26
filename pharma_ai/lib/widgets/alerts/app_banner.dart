import 'package:material_ui/material_ui.dart';

import 'app_alert_theme.dart';

/// Calm, glass-styled inline alert banner supporting info, success, warning, and error.
///
/// Spec: 20px radius, 16px padding, 1px border (accent @ 30%), surface tinted
/// with accent @ 10%, 36px rounded icon container, title 15sp semibold, body 13sp (1.4 lh).
class AppBanner extends StatelessWidget {
  const AppBanner({
    super.key,
    required this.message,
    this.title,
    this.type = AppAlertType.info,
    this.icon,
    this.trailing,
  });

  final String message;
  final String? title;
  final AppAlertType type;
  final IconData? icon;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final p = AppAlertPalette.resolve(context, type);
    final effectiveIcon = icon ?? p.icon;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: p.bannerBackground,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: p.bannerBorder, width: 1),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: p.accent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(effectiveIcon, color: p.accent, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (title != null && title!.trim().isNotEmpty) ...[
                  Text(
                    title!,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: p.textPrimary,
                          height: 1.25,
                        ),
                  ),
                  const SizedBox(height: 2),
                ],
                Text(
                  message,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        fontSize: 13,
                        height: 1.4,
                        color: p.textPrimary,
                        fontWeight: (title == null || title!.isEmpty)
                            ? FontWeight.w500
                            : FontWeight.w400,
                      ),
                ),
              ],
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 8),
            trailing!,
          ],
        ],
      ),
    );
  }
}
