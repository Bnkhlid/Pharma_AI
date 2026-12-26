import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/core.dart';
import '../services/offline_outbox_service.dart';
import 'alerts/alerts.dart';
import 'pharma_buttons.dart';
import 'pharma_glass.dart';
import 'pharma_state_views.dart';

/// Petrol glass Sync Status card for Profile showing queued local changes,
/// quota pause notice, rules-failed items, and manual "Sync Now" retry.
class SyncStatusCard extends StatelessWidget {
  const SyncStatusCard({super.key});

  @override
  Widget build(BuildContext context) {
    final outbox = context.watch<OfflineOutboxService>();
    final l10n = AppLocalizations.of(context);
    final isAr = l10n.isArabic;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = isDark ? AppColors.darkAccent : AppColors.primary;

    final pending = outbox.pendingCount;
    final failed = outbox.failedCount;
    final quotaPaused = outbox.hasQuotaPause;

    final Color statusColor;
    final IconData statusIcon;
    final String title;
    final String subtitle;

    if (failed > 0) {
      statusColor = AppColors.danger;
      statusIcon = Icons.error_outline_rounded;
      title = isAr
          ? 'تعذر مزامنة $failed عنصر'
          : '$failed item(s) could not sync';
      subtitle = isAr
          ? 'رفض الخادم بعض التعديلات بسبب الصلاحيات. راجعها أو أعد المحاولة.'
          : 'Some queued edits were rejected by security rules. Review or retry.';
    } else if (pending > 0 && quotaPaused) {
      statusColor = accent;
      statusIcon = Icons.schedule_send_rounded;
      title = isAr
          ? 'في انتظار السعة السحابية ($pending)'
          : 'Waiting for cloud quota ($pending)';
      subtitle = l10n.get('savedLocallyWillSync');
    } else if (pending > 0) {
      statusColor = accent;
      statusIcon = outbox.isSyncing
          ? Icons.sync_rounded
          : Icons.cloud_upload_outlined;
      title = isAr
          ? 'في انتظار المزامنة ($pending)'
          : 'Waiting to sync ($pending)';
      subtitle = isAr
          ? 'بياناتك محفوظة على جهازك وستُرفع تلقائيًا عند توفر الاتصال.'
          : 'Saved on your device and will upload automatically when online.';
    } else {
      statusColor = AppColors.success;
      statusIcon = Icons.cloud_done_outlined;
      title = isAr ? 'كل البيانات متزامنة' : 'All changes synced';
      subtitle = isAr
          ? 'لا توجد تعديلات معلّقة على هذا الجهاز.'
          : 'No pending local changes on this device.';
    }

    return PharmaGlassSurface(
      borderRadius: AppSpacing.radiusCard,
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.14),
                  shape: BoxShape.circle,
                ),
                child: Icon(statusIcon, color: statusColor, size: 22),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (pending > 0 || failed > 0) ...[
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: [
                Expanded(
                  child: PharmaSecondaryButton(
                    label: outbox.isSyncing
                        ? (isAr ? 'جارٍ المزامنة...' : 'Syncing...')
                        : (isAr ? 'مزامنة الآن' : 'Sync now'),
                    icon: Icons.sync_rounded,
                    onPressed: outbox.isSyncing
                        ? null
                        : () async {
                            final res = await outbox.processQueue(force: true);
                            if (!context.mounted) return;
                            if (res.hitQuota) {
                              AppSnackBar.show(
                                context,
                                type: AppAlertType.info,
                                message: l10n.get('savedLocallyWillSync'),
                              );
                            } else if (res.synced > 0) {
                              AppSnackBar.show(
                                context,
                                type: AppAlertType.success,
                                message: isAr
                                    ? 'تمت مزامنة ${res.synced} عنصر بنجاح.'
                                    : 'Synced ${res.synced} item(s).',
                              );
                            }
                          },
                  ),
                ),
              ],
            ),
          ],
          if (failed > 0) ...[
            const SizedBox(height: AppSpacing.xs),
            ...outbox.items
                .where((e) => e.status == OutboxItemStatus.failed)
                .take(3)
                .map(
                  (item) => Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.danger.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: AppColors.danger.withValues(alpha: 0.28),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.warning_amber_rounded,
                            size: 16,
                            color: AppColors.danger,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              localizedFirestoreError(item.errorMessage, l10n),
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                          TextButton(
                            onPressed: () => outbox.retryItem(item.id),
                            child: Text(l10n.retry),
                          ),
                          IconButton(
                            tooltip: isAr ? 'تجاهل' : 'Dismiss',
                            icon: const Icon(Icons.close_rounded, size: 18),
                            visualDensity: VisualDensity.compact,
                            onPressed: () =>
                                outbox.discardFailedByDocId(item.docId),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
          ],
        ],
      ),
    );
  }
}

/// Compact pill indicating a local item is waiting to sync or failed rules.
class PendingSyncBadge extends StatelessWidget {
  const PendingSyncBadge({
    super.key,
    required this.isPending,
    this.isFailed = false,
  });

  final bool isPending;
  final bool isFailed;

  @override
  Widget build(BuildContext context) {
    if (!isPending && !isFailed) return const SizedBox.shrink();
    final isAr = AppLocalizations.of(context).isArabic;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final color = isFailed
        ? AppColors.danger
        : (isDark ? AppColors.darkAccent : AppColors.primary);
    final label = isFailed
        ? (isAr ? 'فشل الرفع' : 'Sync failed')
        : (isAr ? 'بانتظار المزامنة' : 'Pending sync');

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppSpacing.radiusPill),
        border: Border.all(color: color.withValues(alpha: 0.28)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            isFailed ? Icons.error_outline_rounded : Icons.schedule_rounded,
            size: 13,
            color: color,
          ),
          const SizedBox(width: 4),
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w700,
                ),
          ),
        ],
      ),
    );
  }
}
