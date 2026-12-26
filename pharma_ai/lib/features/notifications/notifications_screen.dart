import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/core.dart';
import '../../models/notification_model.dart';
import '../../services/firestore_service.dart';
import '../../widgets/widgets.dart';
import '../auth/auth_provider.dart';

/// Notifications center displaying medication, refill, and pharmacist alerts
/// with sender name, timestamp, unread state, and mark-as-read action.
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  Future<void> _deleteOne(AppNotification notif, String uid) async {
    final l10n = AppLocalizations.of(context);
    await context.read<FirestoreService>().deleteNotification(
          notif.id,
          userId: uid,
        );
    if (!mounted) return;
    AppSnackBar.show(
      context,
      type: AppAlertType.info,
      message: l10n.get('notificationDeleted'),
    );
  }

  Future<void> _clearAll(List<AppNotification> items, String uid) async {
    if (items.isEmpty) return;
    final l10n = AppLocalizations.of(context);
    final ok = await AppDialog.confirm(
      context,
      isDestructive: true,
      icon: Icons.delete_sweep_outlined,
      title: l10n.get('clearAllNotifications'),
      message: l10n.get('clearAllNotificationsConfirm'),
      confirmLabel: l10n.get('clearAllNotifications'),
      cancelLabel: l10n.cancel,
    );
    if (!ok || !mounted) return;
    await context.read<FirestoreService>().clearAllNotifications(
          uid,
          items.map((n) => n.id).toList(),
        );
    if (!mounted) return;
    AppSnackBar.show(
      context,
      type: AppAlertType.info,
      message: l10n.get('notificationsCleared'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final uid = context.watch<AppAuthProvider>().appUser?.uid ?? '';
    final firestore = context.read<FirestoreService>();
    final fmt = DateFormat.yMMMd(l10n.locale.languageCode).add_jm();

    return StreamBuilder<List<AppNotification>>(
      stream: firestore.watchNotifications(uid),
      builder: (context, snapshot) {
        final items = List<AppNotification>.from(
          snapshot.data ?? const <AppNotification>[],
        )..sort(
            (a, b) => (b.createdAt ?? DateTime(2000))
                .compareTo(a.createdAt ?? DateTime(2000)),
          );
        return Scaffold(
          appBar: PharmaGlassAppBar(
            centerTitle: false,
            title: Text(l10n.get('notifications')),
            actions: [
              if (items.isNotEmpty)
                IconButton(
                  tooltip: l10n.get('clearAllNotifications'),
                  icon: const Icon(Icons.delete_sweep_outlined),
                  onPressed: () => _clearAll(items, uid),
                ),
            ],
          ),
          body: SafeArea(
            top: false,
            child: Builder(
              builder: (context) {
                if (snapshot.connectionState == ConnectionState.waiting &&
                    !snapshot.hasData &&
                    !snapshot.hasError) {
                  return PharmaLoadingTimeout(
                    onRetry: () {
                      firestore.invalidateStream('notifications:$uid');
                      setState(() {});
                    },
                  );
                }
                if (snapshot.hasError) {
                  return PharmaErrorView(
                    message: localizedFirestoreError(snapshot.error, l10n),
                    onRetry: () {
                      firestore.invalidateStream('notifications:$uid');
                      setState(() {});
                    },
                  );
                }
                if (items.isEmpty) {
                  return PharmaEmptyView(
                    icon: Icons.notifications_none_rounded,
                    title: l10n.emptyStateTitle,
                  );
                }

                return ListView.separated(
                  padding: EdgeInsets.fromLTRB(
                    AppSpacing.md,
                    AppSpacing.md,
                    AppSpacing.md,
                    AppSpacing.xl + MediaQuery.paddingOf(context).bottom,
                  ),
                  itemCount: items.length,
                  separatorBuilder: (_, _) =>
                      const SizedBox(height: AppSpacing.sm),
                  itemBuilder: (context, index) {
                    final notif = items[index];
                    final isAlert =
                        notif.type == NotificationType.pharmacistAlert;
                    return Dismissible(
                      key: ValueKey('notif_${notif.id}'),
                      direction: DismissDirection.endToStart,
                      background: Container(
                        alignment: AlignmentDirectional.centerEnd,
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.lg,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.danger,
                          borderRadius: BorderRadius.circular(
                            AppSpacing.radiusCardMin,
                          ),
                        ),
                        child: const Icon(
                          Icons.delete_outline_rounded,
                          color: Colors.white,
                        ),
                      ),
                      onDismissed: (_) => _deleteOne(notif, uid),
                      child: PharmaGlassSurface(
                        borderRadius: AppSpacing.radiusCardMin,
                        padding: const EdgeInsets.all(AppSpacing.xs),
                        child: ListTile(
                          leading: CircleAvatar(
                            backgroundColor: notif.isRead
                                ? Theme.of(context)
                                    .colorScheme
                                    .surfaceContainerHighest
                                : (isAlert
                                    ? AppColors.primary
                                    : AppColors.secondaryTeal),
                            foregroundColor: notif.isRead
                                ? Theme.of(context).colorScheme.onSurfaceVariant
                                : Colors.white,
                            child: Icon(
                              isAlert
                                  ? Icons.medical_information_rounded
                                  : Icons.notifications_rounded,
                            ),
                          ),
                          title: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  notif.title,
                                  style: TextStyle(
                                    fontWeight: notif.isRead
                                        ? FontWeight.w500
                                        : FontWeight.w700,
                                  ),
                                ),
                              ),
                              if (!notif.isRead)
                                Container(
                                  width: 8,
                                  height: 8,
                                  decoration: const BoxDecoration(
                                    color: AppColors.accentBadge,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                            ],
                          ),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const SizedBox(height: 2),
                              Text(notif.body),
                              if (notif.senderName?.isNotEmpty == true ||
                                  notif.createdAt != null) ...[
                                const SizedBox(height: 4),
                                Text(
                                  [
                                    if (notif.senderName?.isNotEmpty == true)
                                      '${l10n.get('fromSender')}: ${notif.senderName}',
                                    if (notif.createdAt != null)
                                      fmt.format(notif.createdAt!),
                                  ].join(' • '),
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ],
                            ],
                          ),
                          trailing: IconButton(
                            tooltip: l10n.get('deleteNotification'),
                            icon: const Icon(
                              Icons.delete_outline_rounded,
                              size: 20,
                              color: AppColors.danger,
                            ),
                            onPressed: () => _deleteOne(notif, uid),
                          ),
                          onLongPress: () => _deleteOne(notif, uid),
                          onTap: notif.isRead
                              ? null
                              : () => firestore.markNotificationRead(notif.id),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        );
      },
    );
  }
}
