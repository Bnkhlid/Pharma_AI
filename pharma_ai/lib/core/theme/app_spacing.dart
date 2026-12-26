import 'package:flutter/widgets.dart';

/// 8pt spacing grid, large rounded card radii (28-48px), touch target minimums,
/// and the single shared source of truth for bottom safe-area insets.
abstract final class AppSpacing {
  // 8pt Spacing Scale
  static const double xxs = 4.0;
  static const double xs = 8.0;
  static const double sm = 12.0;
  static const double md = 16.0;
  static const double lg = 24.0;
  static const double xl = 32.0;
  static const double xxl = 48.0;

  // Border Radii (Figma spec: very large rounded cards 28-48px)
  static const double radiusSm = 12.0;
  static const double radiusMd = 20.0;
  static const double radiusCardMin = 28.0;
  static const double radiusCard = 32.0;
  static const double radiusCardLg = 40.0;
  static const double radiusCardXl = 48.0;
  static const double radiusPill = 999.0;

  // Accessibility minimum touch target
  static const double minTouchTarget = 48.0;

  // Floating bottom navigation bar geometry (single source of truth).
  static const double floatingNavHeight = 76.0;
  static const double floatingNavBottomMargin = sm;

  /// Raw OS bottom navigation inset (`viewPadding.bottom`), covering both
  /// 3-button navigation and gesture navigation bars.
  static double systemBottomInset(BuildContext context) {
    return MediaQuery.viewPaddingOf(context).bottom;
  }

  /// Total bottom padding required by scrollable content inside a shell with
  /// [PharmaFloatingNavBar] so the last card/button clears the nav bar AND
  /// the OS system navigation bar with consistent spacing.
  static double bottomNavClearance(
    BuildContext context, {
    double extra = md,
  }) {
    final paddingBottom = MediaQuery.paddingOf(context).bottom;
    final viewPaddingBottom = systemBottomInset(context);
    final computed = floatingNavHeight +
        floatingNavBottomMargin +
        viewPaddingBottom +
        extra;
    // Inside Scaffold(extendBody: true), padding.bottom holds the actual
    // rendered nav bar + OS inset height even if viewPadding.bottom is zeroed.
    final fromScaffold = paddingBottom + extra;
    return fromScaffold > computed ? fromScaffold : computed;
  }

  /// Bottom padding for bottom sheets, sticky action rows, and chat composers.
  /// Uses the keyboard inset when open, otherwise the OS system bottom inset.
  /// Never double-counts `SafeArea` + `viewInsets` + `viewPadding`.
  static double sheetBottomPadding(
    BuildContext context, {
    double extra = md,
  }) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final system = systemBottomInset(context);
    final activeBottom = keyboard > 0 ? keyboard : system;
    return activeBottom + extra;
  }

  /// Bottom padding for chat composers sitting above [PharmaFloatingNavBar]
  /// when the keyboard is closed, or directly above the keyboard when open.
  static double chatComposerBottomPadding(
    BuildContext context, {
    double extra = xs,
  }) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    if (keyboard > 0) return keyboard + extra;
    final paddingBottom = MediaQuery.paddingOf(context).bottom;
    final viewPaddingBottom = systemBottomInset(context);
    final computed = floatingNavHeight +
        floatingNavBottomMargin +
        viewPaddingBottom +
        extra;
    // +4 clears the raised central AI button overhang cleanly.
    final fromScaffold = paddingBottom + extra + xxs;
    return fromScaffold > computed ? fromScaffold : computed;
  }
}
