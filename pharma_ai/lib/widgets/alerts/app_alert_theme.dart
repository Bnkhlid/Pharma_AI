import 'package:material_ui/material_ui.dart';

/// Semantic alert types shared across `AppBanner`, `AppDialog`, and `AppSnackBar`.
enum AppAlertType {
  info,
  success,
  warning,
  error,
}

/// Resolved design tokens for an [AppAlertType] in the current brightness.
class AppAlertPalette {
  const AppAlertPalette({
    required this.accent,
    required this.surface,
    required this.bannerBackground,
    required this.bannerBorder,
    required this.dialogBackground,
    required this.dialogBorder,
    required this.textPrimary,
    required this.textSecondary,
    required this.icon,
    required this.onAccent,
  });

  final Color accent;
  final Color surface;
  final Color bannerBackground;
  final Color bannerBorder;
  final Color dialogBackground;
  final Color dialogBorder;
  final Color textPrimary;
  final Color textSecondary;
  final IconData icon;
  final Color onAccent;

  static IconData iconFor(AppAlertType type) {
    switch (type) {
      case AppAlertType.info:
        return Icons.info_outline_rounded;
      case AppAlertType.success:
        return Icons.check_circle_outline_rounded;
      case AppAlertType.warning:
        return Icons.warning_amber_rounded;
      case AppAlertType.error:
        return Icons.error_outline_rounded;
    }
  }

  static AppAlertPalette resolve(BuildContext context, AppAlertType type) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // Exact calm medical tokens for Dark & Light modes.
    final Color accent;
    final Color onAccent;
    if (isDark) {
      switch (type) {
        case AppAlertType.info:
          accent = const Color(0xFF6CC6E0);
          onAccent = const Color(0xFF071B24);
        case AppAlertType.success:
          accent = const Color(0xFF2BB673);
          onAccent = const Color(0xFF062115);
        case AppAlertType.warning:
          accent = const Color(0xFFF28E6B);
          onAccent = const Color(0xFF281008);
        case AppAlertType.error:
          accent = const Color(0xFFF06A66);
          onAccent = const Color(0xFF290B0A);
      }
      const baseSurface = Color(0xFF1F2F39);
      return AppAlertPalette(
        accent: accent,
        surface: baseSurface,
        bannerBackground: Color.alphaBlend(
          accent.withValues(alpha: 0.10),
          baseSurface,
        ),
        bannerBorder: accent.withValues(alpha: 0.30),
        dialogBackground: baseSurface.withValues(alpha: 0.90),
        dialogBorder: Colors.white.withValues(alpha: 0.15),
        textPrimary: const Color(0xFFEAF2F4),
        textSecondary: const Color(0xFFA9C0C8),
        icon: iconFor(type),
        onAccent: onAccent,
      );
    } else {
      switch (type) {
        case AppAlertType.info:
          accent = const Color(0xFF0B5065);
          onAccent = Colors.white;
        case AppAlertType.success:
          accent = const Color(0xFF1F7A4D);
          onAccent = Colors.white;
        case AppAlertType.warning:
          accent = const Color(0xFFB85A3A);
          onAccent = Colors.white;
        case AppAlertType.error:
          accent = const Color(0xFFB3362D);
          onAccent = Colors.white;
      }
      const baseSurface = Color(0xFFFFFFFF);
      return AppAlertPalette(
        accent: accent,
        surface: baseSurface,
        bannerBackground: Color.alphaBlend(
          accent.withValues(alpha: 0.10),
          baseSurface,
        ),
        bannerBorder: accent.withValues(alpha: 0.30),
        dialogBackground: baseSurface.withValues(alpha: 0.96),
        dialogBorder: accent.withValues(alpha: 0.16),
        textPrimary: const Color(0xFF14262D),
        textSecondary: const Color(0xFF52666D),
        icon: iconFor(type),
        onAccent: onAccent,
      );
    }
  }
}
