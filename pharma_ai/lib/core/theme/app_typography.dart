import 'package:material_ui/material_ui.dart';

/// Typography scale using editorial serif for large English headings,
/// Inter for crisp English body text, and IBM Plex Sans Arabic / Cairo for Arabic.
abstract final class AppTypography {
  static String fontFamilyForLocale(Locale locale) {
    return locale.languageCode == 'ar' ? 'IBM Plex Sans Arabic' : 'Inter';
  }

  static List<String> fontFallbackForLocale(Locale locale) {
    return locale.languageCode == 'ar'
        ? const ['Cairo', 'Inter', 'sans-serif']
        : const ['IBM Plex Sans Arabic', 'Cairo', 'sans-serif'];
  }

  static String headingFontForLocale(Locale locale) {
    return locale.languageCode == 'ar' ? 'IBM Plex Sans Arabic' : 'Georgia';
  }

  static List<String> headingFallbackForLocale(Locale locale) {
    return locale.languageCode == 'ar'
        ? const ['Cairo', 'Inter', 'sans-serif']
        : const ['Playfair Display', 'Times New Roman', 'serif'];
  }

  static TextTheme buildTextTheme({
    required Locale locale,
    required Color primaryText,
    required Color secondaryText,
  }) {
    final fontFamily = fontFamilyForLocale(locale);
    final fallbacks = fontFallbackForLocale(locale);
    final headingFont = headingFontForLocale(locale);
    final headingFallbacks = headingFallbackForLocale(locale);

    TextStyle style({
      required double size,
      required FontWeight weight,
      required double height,
      Color? color,
      double? letterSpacing,
      bool isDisplayHeading = false,
    }) {
      return TextStyle(
        fontFamily: isDisplayHeading ? headingFont : fontFamily,
        fontFamilyFallback: isDisplayHeading ? headingFallbacks : fallbacks,
        fontSize: size,
        fontWeight: weight,
        height: height,
        color: color ?? primaryText,
        letterSpacing: letterSpacing,
      );
    }

    return TextTheme(
      displaySmall: style(
        size: 30,
        weight: FontWeight.w700,
        height: 1.18,
        letterSpacing: locale.languageCode == 'ar' ? 0 : -0.5,
        isDisplayHeading: true,
      ),
      headlineMedium: style(
        size: 25,
        weight: FontWeight.w700,
        height: 1.22,
        letterSpacing: locale.languageCode == 'ar' ? 0 : -0.3,
        isDisplayHeading: true,
      ),
      headlineSmall: style(
        size: 21,
        weight: FontWeight.w700,
        height: 1.28,
        letterSpacing: locale.languageCode == 'ar' ? 0 : -0.2,
        isDisplayHeading: true,
      ),
      titleLarge: style(
        size: 18,
        weight: FontWeight.w600,
        height: 1.35,
      ),
      titleMedium: style(
        size: 16,
        weight: FontWeight.w600,
        height: 1.4,
      ),
      bodyLarge: style(
        size: 15.5,
        weight: FontWeight.w400,
        height: 1.5,
      ),
      bodyMedium: style(
        size: 14,
        weight: FontWeight.w400,
        height: 1.5,
        color: secondaryText,
      ),
      bodySmall: style(
        size: 12,
        weight: FontWeight.w500,
        height: 1.4,
        color: secondaryText,
      ),
      labelLarge: style(
        size: 15,
        weight: FontWeight.w600,
        height: 1.2,
      ),
      labelMedium: style(
        size: 13,
        weight: FontWeight.w600,
        height: 1.2,
      ),
    );
  }
}
