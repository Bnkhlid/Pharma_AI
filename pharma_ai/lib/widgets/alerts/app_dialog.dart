import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import 'app_alert_theme.dart';

/// Calm, glass-styled modal dialog with 200ms fade + slight scale motion.
///
/// Spec: 28px radius, 24px padding, background blur, 56px tinted icon circle,
/// centered title and message, full-width pill primary button (48px height),
/// and text secondary button underneath. Destructive actions use error accent.
class AppDialog extends StatelessWidget {
  const AppDialog({
    super.key,
    required this.title,
    this.message,
    this.content,
    required this.primaryLabel,
    required this.onPrimary,
    this.secondaryLabel,
    this.onSecondary,
    this.type = AppAlertType.info,
    this.icon,
    this.isDestructive = false,
  });

  final String title;
  final String? message;
  final Widget? content;
  final String primaryLabel;
  final VoidCallback onPrimary;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;
  final AppAlertType type;
  final IconData? icon;
  final bool isDestructive;

  /// Shows an [AppDialog] with a 200ms fade + slight scale transition.
  static Future<T?> show<T>(
    BuildContext context, {
    required WidgetBuilder builder,
    bool barrierDismissible = true,
  }) {
    return showGeneralDialog<T>(
      context: context,
      barrierDismissible: barrierDismissible,
      barrierLabel: 'Dismiss',
      barrierColor: Colors.black.withValues(alpha: 0.45),
      transitionDuration: const Duration(milliseconds: 200),
      pageBuilder: (ctx, _, _) => SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
            child: builder(ctx),
          ),
        ),
      ),
      transitionBuilder: (ctx, animation, _, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.94, end: 1.0).animate(curved),
            child: child,
          ),
        );
      },
    );
  }

  /// Convenience confirmation dialog returning `true` on primary, `false` on cancel.
  static Future<bool> confirm(
    BuildContext context, {
    required String title,
    required String message,
    required String confirmLabel,
    required String cancelLabel,
    AppAlertType type = AppAlertType.warning,
    IconData? icon,
    bool isDestructive = false,
  }) async {
    final result = await show<bool>(
      context,
      builder: (ctx) => AppDialog(
        title: title,
        message: message,
        type: isDestructive ? AppAlertType.error : type,
        icon: icon,
        isDestructive: isDestructive,
        primaryLabel: confirmLabel,
        onPrimary: () => Navigator.of(ctx).pop(true),
        secondaryLabel: cancelLabel,
        onSecondary: () => Navigator.of(ctx).pop(false),
      ),
    );
    return result ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final effectiveType = isDestructive ? AppAlertType.error : type;
    final p = AppAlertPalette.resolve(context, effectiveType);
    final effectiveIcon = icon ?? p.icon;

    return Material(
      color: Colors.transparent,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(28),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
            child: Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: p.dialogBackground,
                borderRadius: BorderRadius.circular(28),
                border: Border.all(color: p.dialogBorder, width: 1),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 56,
                      height: 56,
                      decoration: BoxDecoration(
                        color: p.accent.withValues(alpha: 0.14),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(effectiveIcon, color: p.accent, size: 28),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          color: p.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                  if (message != null && message!.trim().isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      message!,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: p.textSecondary,
                            height: 1.45,
                          ),
                    ),
                  ],
                  if (content != null) ...[
                    const SizedBox(height: 16),
                    content!,
                  ],
                  const SizedBox(height: 24),
                  SizedBox(
                    height: 48,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: p.accent,
                        foregroundColor: p.onAccent,
                        shape: const StadiumBorder(),
                      ),
                      onPressed: onPrimary,
                      child: Text(
                        primaryLabel,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                  if (secondaryLabel != null) ...[
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 44,
                      child: TextButton(
                        style: TextButton.styleFrom(
                          foregroundColor: p.textSecondary,
                          shape: const StadiumBorder(),
                        ),
                        onPressed: onSecondary ?? () => Navigator.of(context).pop(),
                        child: Text(
                          secondaryLabel!,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
