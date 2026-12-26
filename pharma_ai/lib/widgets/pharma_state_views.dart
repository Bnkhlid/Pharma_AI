import 'package:material_ui/material_ui.dart';
import 'dart:async';
import '../core/core.dart';
import '../models/interaction_model.dart';
import 'alerts/alerts.dart';
import 'pharma_buttons.dart';

/// Standard loading indicator state view.
class PharmaLoadingView extends StatelessWidget {
  const PharmaLoadingView({super.key, this.message});

  final String? message;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: AppSpacing.md),
            Text(
              message ?? l10n.loading,
              style: Theme.of(context).textTheme.bodyMedium,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

/// Standard empty state card with generous whitespace and optional action.
class PharmaEmptyView extends StatelessWidget {
  const PharmaEmptyView({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.xl),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 68,
                  height: 68,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Theme.of(context)
                        .colorScheme
                        .secondary
                        .withValues(alpha: 0.14),
                  ),
                  child: Icon(
                    icon,
                    size: 34,
                    color: Theme.of(context).colorScheme.secondary,
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                Text(
                  title,
                  style: Theme.of(context).textTheme.titleLarge,
                  textAlign: TextAlign.center,
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    subtitle!,
                    style: Theme.of(context).textTheme.bodyMedium,
                    textAlign: TextAlign.center,
                  ),
                ],
                if (actionLabel != null && onAction != null) ...[
                  const SizedBox(height: AppSpacing.lg),
                  PharmaPrimaryButton(
                    label: actionLabel!,
                    onPressed: onAction,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Standard error state view with retry button.
class PharmaErrorView extends StatelessWidget {
  const PharmaErrorView({
    super.key,
    this.message,
    this.onRetry,
  });

  final String? message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.xl),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.error_outline_rounded,
                  size: 48,
                  color: AppColors.danger,
                ),
                const SizedBox(height: AppSpacing.md),
                Text(
                  message ?? l10n.errorGeneric,
                  style: Theme.of(context).textTheme.bodyLarge,
                  textAlign: TextAlign.center,
                ),
                if (onRetry != null) ...[
                  const SizedBox(height: AppSpacing.lg),
                  PharmaPrimaryButton(
                    label: l10n.retry,
                    onPressed: onRetry,
                    icon: Icons.refresh_rounded,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

bool isFirestoreQuotaError(Object? error) {
  final raw = (error?.toString() ?? '').toLowerCase();
  return raw.contains('resource-exhausted') || raw.contains('quota');
}

/// Global write-quota guardrail so users see a single calm, localized toast
/// instead of repeated error spam while writes pause or queue locally.
class AppQuotaGuard {
  const AppQuotaGuard._();

  static DateTime? _lastQuotaToastAt;
  static bool isWriteQuotaActive = false;

  static void recordSuccess() {
    isWriteQuotaActive = false;
  }

  static bool shouldShowQuotaToast([DateTime? now]) {
    final ts = now ?? DateTime.now();
    isWriteQuotaActive = true;
    final prev = _lastQuotaToastAt;
    if (prev != null && ts.difference(prev) < const Duration(seconds: 20)) {
      return false;
    }
    _lastQuotaToastAt = ts;
    return true;
  }

  static void resetForTest() {
    _lastQuotaToastAt = null;
    isWriteQuotaActive = false;
  }
}

void showFirestoreErrorToast(
  BuildContext context,
  Object? error,
  AppLocalizations l10n,
) {
  if (!context.mounted) return;
  if (isFirestoreQuotaError(error)) {
    if (!AppQuotaGuard.shouldShowQuotaToast()) return;
    AppSnackBar.show(
      context,
      type: AppAlertType.info,
      message: l10n.get('firestoreQuotaError'),
      duration: const Duration(seconds: 5),
    );
    return;
  }
  AppSnackBar.show(
    context,
    type: AppAlertType.error,
    message: localizedFirestoreError(error, l10n),
  );
}

String localizedFirestoreError(Object? error, AppLocalizations l10n) {
  debugPrint('Firestore stream error: $error');
  final raw = (error?.toString() ?? '').toLowerCase();
  if (raw.contains('permission-denied')) {
    return l10n.get('firestorePermissionError');
  }
  if (isFirestoreQuotaError(error)) {
    return l10n.get('firestoreQuotaError');
  }
  if (raw.contains('unavailable') ||
      raw.contains('network') ||
      raw.contains('timeout') ||
      raw.contains('future not completed')) {
    return l10n.get('networkError');
  }
  return l10n.errorGeneric;
}

/// Loading view that switches to a retryable error view if the stream
/// stays in `ConnectionState.waiting` past [timeout].
/// Unmounts automatically as soon as data or an error arrives.
class PharmaLoadingTimeout extends StatefulWidget {
  const PharmaLoadingTimeout({
    super.key,
    this.onRetry,
    this.timeout = const Duration(seconds: 10),
  });

  final VoidCallback? onRetry;
  final Duration timeout;

  @override
  State<PharmaLoadingTimeout> createState() => _PharmaLoadingTimeoutState();
}

class _PharmaLoadingTimeoutState extends State<PharmaLoadingTimeout> {
  Timer? _timer;
  bool _timedOut = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer(widget.timeout, () {
      if (mounted) setState(() => _timedOut = true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_timedOut) return const PharmaLoadingView();
    return PharmaErrorView(
      message: AppLocalizations.of(context).get('streamTimeout'),
      onRetry: widget.onRetry,
    );
  }
}

/// Medical/status banner backed by the unified [AppBanner] design system.
class MedicalSafetyBanner extends StatelessWidget {
  const MedicalSafetyBanner({
    super.key,
    required this.message,
    this.title,
    this.icon,
    this.isWarning = false,
    this.type,
  });

  final String message;
  final String? title;
  final IconData? icon;
  final bool isWarning;
  final AppAlertType? type;

  @override
  Widget build(BuildContext context) {
    final resolvedType = type ?? (isWarning ? AppAlertType.warning : AppAlertType.info);
    return AppBanner(
      title: title,
      message: message,
      type: resolvedType,
      icon: icon,
    );
  }
}

/// Compact single-line / subtle AI informational caption replacing heavy
/// disclaimer boxes on AI, Interaction, and Dashboard screens.
class PharmaSubtleAiNotice extends StatelessWidget {
  const PharmaSubtleAiNotice({
    super.key,
    required this.message,
  });

  final String message;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark
        ? AppColors.darkMintText.withValues(alpha: 0.78)
        : AppColors.lightSecondaryText;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.xs,
        vertical: AppSpacing.xxs,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(Icons.info_outline_rounded, size: 14, color: muted),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              message,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: muted,
                    fontSize: 11.5,
                    height: 1.35,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Drug interaction warning card rendering Mild, Moderate, or Severe severity.
class InteractionSeverityCard extends StatelessWidget {
  const InteractionSeverityCard({
    super.key,
    required this.result,
  });

  final DrugInteractionResult result;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final (Color color, Color softBg, String label, IconData icon) =
        switch (result.severity) {
      InteractionSeverity.mild => (
          AppColors.success,
          isDark ? AppColors.darkSuccessSoft : AppColors.successSoft,
          l10n.severityMild,
          Icons.info_outline_rounded,
        ),
      InteractionSeverity.moderate => (
          AppColors.warning,
          isDark ? AppColors.darkWarningSoft : AppColors.warningSoft,
          l10n.severityModerate,
          Icons.warning_amber_rounded,
        ),
      InteractionSeverity.severe => (
          AppColors.danger,
          isDark ? AppColors.darkDangerSoft : AppColors.dangerSoft,
          l10n.severitySevere,
          Icons.dangerous_outlined,
        ),
    };

    return Container(
      padding: const EdgeInsets.all(AppSpacing.md + 4),
      decoration: BoxDecoration(
        color: softBg,
        borderRadius: BorderRadius.circular(AppSpacing.radiusCardMin),
        border: Border.all(color: color.withValues(alpha: 0.5), width: 1.3),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: color, size: 22),
              const SizedBox(width: AppSpacing.xs),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.sm,
                  vertical: AppSpacing.xxs + 2,
                ),
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(AppSpacing.radiusPill),
                ),
                child: Text(
                  label,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: result.severity == InteractionSeverity.moderate
                            ? AppColors.lightPrimaryText
                            : Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  result.medicines.join(' + '),
                  style: Theme.of(context).textTheme.titleMedium,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            result.summary,
            style: Theme.of(context).textTheme.bodyLarge,
          ),
          if (result.clinicalGuidance.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              result.clinicalGuidance,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
            ),
          ],
        ],
      ),
    );
  }
}
