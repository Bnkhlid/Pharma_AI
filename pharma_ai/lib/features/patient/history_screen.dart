import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/core.dart';
import '../../models/dose_log_model.dart';
import '../../services/firestore_service.dart';
import '../../widgets/widgets.dart';
import '../auth/auth_provider.dart';

/// Patient medication adherence history log screen.
class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final uid = context.watch<AppAuthProvider>().appUser?.uid ?? '';
    final firestore = context.read<FirestoreService>();
    final formatter = DateFormat.yMMMd(l10n.locale.languageCode).add_jm();

    return Scaffold(
      appBar: PharmaGlassAppBar(
        centerTitle: false,
        title: Text(l10n.tabHistory),
      ),
      body: SafeArea(
        top: false,
        child: StreamBuilder<List<DoseLog>>(
          stream: firestore.watchDoseLogs(uid),
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting &&
                !snapshot.hasData &&
                !snapshot.hasError) {
              return PharmaLoadingTimeout(
                onRetry: () {
                  firestore.invalidateStream('doseLogs:$uid');
                  setState(() {});
                },
              );
            }
            if (snapshot.hasError) {
              return PharmaErrorView(
                message: localizedFirestoreError(snapshot.error, l10n),
                onRetry: () {
                  firestore.invalidateStream('doseLogs:$uid');
                  setState(() {});
                },
              );
            }
          final logs = snapshot.data ?? const <DoseLog>[];
          if (logs.isEmpty) {
            return PharmaEmptyView(
              icon: Icons.history_rounded,
              title: l10n.get('noHistoryYet'),
            );
          }

          return ListView.separated(
            padding: EdgeInsets.fromLTRB(
              AppSpacing.md,
              AppSpacing.md,
              AppSpacing.md,
              AppSpacing.bottomNavClearance(context),
            ),
            itemCount: logs.length,
            separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
            itemBuilder: (context, index) {
              final log = logs[index];
              final statusColor = switch (log.status) {
                DoseStatus.taken => AppColors.success,
                DoseStatus.missed => AppColors.danger,
                DoseStatus.skipped => AppColors.warning,
                DoseStatus.pending => AppColors.primary,
              };
              final timestamp = log.takenAt ?? log.scheduledAt;

              return Card(
                child: ListTile(
                  contentPadding: const EdgeInsets.all(AppSpacing.md),
                  leading: CircleAvatar(
                    backgroundColor: statusColor.withValues(alpha: 0.14),
                    foregroundColor: statusColor,
                    child: Icon(
                      log.status == DoseStatus.taken
                          ? Icons.check_rounded
                          : Icons.schedule_rounded,
                    ),
                  ),
                  title: Text(log.medicineName),
                  subtitle: timestamp != null
                      ? Text(formatter.format(timestamp))
                      : null,
                  trailing: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm,
                      vertical: AppSpacing.xxs + 2,
                    ),
                    decoration: BoxDecoration(
                      color: statusColor.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(AppSpacing.radiusPill),
                    ),
                    child: Text(
                      log.status.name.toUpperCase(),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: statusColor,
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
      ),
    );
  }
}
