import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/core.dart';
import '../../models/ai_conversation_model.dart';
import '../../models/medication_model.dart';
import '../../services/firestore_service.dart';
import '../../services/local_notification_service.dart';
import '../../services/offline_outbox_service.dart';
import '../../widgets/widgets.dart';
import '../ai_assistant/ai_assistant_screen.dart';
import '../auth/auth_provider.dart';
import '../medicines/medicines_screen.dart';
import '../reminders/reminder_form_sheet.dart';
import 'medication_form_sheet.dart';

/// Patient's personal medications list with catalog/manual add, edit/delete,
/// remaining quantity, refill indicators, and direct reminder creation.
class MyMedicationsScreen extends StatefulWidget {
  const MyMedicationsScreen({super.key});

  @override
  State<MyMedicationsScreen> createState() => _MyMedicationsScreenState();
}

class _MyMedicationsScreenState extends State<MyMedicationsScreen> {
  Future<void> _confirmAndDeleteMedication(
    PatientMedication med,
    String uid,
  ) async {
    final l10n = AppLocalizations.of(context);
    final firestore = context.read<FirestoreService>();
    final localNotifs = context.read<LocalNotificationService>();

    final confirmed = await AppDialog.confirm(
      context,
      isDestructive: true,
      icon: Icons.delete_outline_rounded,
      title: l10n.get('deleteMedicationConfirmTitle'),
      message: l10n.get('deleteMedicationConfirmBody'),
      confirmLabel: l10n.get('delete'),
      cancelLabel: l10n.cancel,
    );
    if (!confirmed || !mounted) return;

    // Retire all linked reminders & cancel local OS alarms BEFORE deleting the
    // medication so no orphan alarm can ever fire for a deleted medicine.
    try {
      final reminders = await firestore
          .watchReminders(uid)
          .first
          .timeout(const Duration(seconds: 2), onTimeout: () => const []);
      for (final r in reminders.where((r) => r.medicationId == med.id)) {
        try {
          await localNotifs.cancelReminder(r.id);
        } catch (_) {}
        await firestore.deleteReminder(r.id, patientId: uid);
      }
    } catch (_) {}

    await firestore.deletePatientMedication(med.id, patientId: uid);
    if (!mounted) return;
    AppSnackBar.show(
      context,
      type: AppAlertType.info,
      message: l10n.get('medicineDeleted'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final uid = context.watch<AppAuthProvider>().appUser?.uid ?? '';
    final firestore = context.read<FirestoreService>();

    return Scaffold(
      appBar: PharmaGlassAppBar(
        centerTitle: false,
        title: Text(l10n.tabMyMedications),
        actions: [
          IconButton(
            tooltip: l10n.get('catalogTitle'),
            icon: const Icon(Icons.search_rounded),
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const MedicinesScreen(),
                ),
              );
            },
          ),
          IconButton(
            tooltip: l10n.get('addMedication'),
            icon: const Icon(Icons.add_circle_outline_rounded),
            onPressed: () => showMedicationFormSheet(context, patientId: uid),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: StreamBuilder<List<PatientMedication>>(
          stream: firestore.watchPatientMedications(uid),
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting &&
                !snapshot.hasData &&
                !snapshot.hasError) {
              return PharmaLoadingTimeout(
                onRetry: () {
                  firestore.invalidateStream('medications:$uid');
                  setState(() {});
                },
              );
            }
            if (snapshot.hasError) {
              return PharmaErrorView(
                message: localizedFirestoreError(snapshot.error, l10n),
                onRetry: () {
                  firestore.invalidateStream('medications:$uid');
                  setState(() {});
                },
              );
            }
            final outbox = context.watch<OfflineOutboxService>();
            final meds = snapshot.data ?? const <PatientMedication>[];
          if (meds.isEmpty) {
            return PharmaEmptyView(
              icon: Icons.medication_outlined,
              title: l10n.get('noMedicinesYet'),
              actionLabel: l10n.get('addMedication'),
              onAction: () => showMedicationFormSheet(context, patientId: uid),
            );
          }

          return ListView.separated(
            padding: EdgeInsets.fromLTRB(
              AppSpacing.md,
              AppSpacing.md,
              AppSpacing.md,
              AppSpacing.bottomNavClearance(context),
            ),
            itemCount: meds.length,
            separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.md),
            itemBuilder: (context, index) {
              final med = meds[index];
              final highlighted = index == 0;
              final isDark = Theme.of(context).brightness == Brightness.dark;
              final accent = isDark ? AppColors.darkAccent : AppColors.primary;
              return PharmaGlassSurface(
                creamTint: highlighted,
                borderRadius: AppSpacing.radiusCardMin,
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        CircleAvatar(
                          radius: 26,
                          backgroundColor: accent.withValues(alpha: 0.14),
                          child: Icon(
                            Icons.medication_rounded,
                            color: accent,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                med.medicineName,
                                style: Theme.of(context).textTheme.titleLarge,
                              ),
                              Text(
                                '\u2066${med.dosage}\u2069 • ${med.frequency}',
                                style: Theme.of(context).textTheme.bodyMedium,
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: l10n.get('edit'),
                          icon: const Icon(Icons.edit_outlined),
                          onPressed: () => showMedicationFormSheet(
                            context,
                            patientId: uid,
                            existing: med,
                          ),
                        ),
                        IconButton(
                          tooltip: l10n.get('delete'),
                          icon: const Icon(
                            Icons.delete_outline_rounded,
                            color: AppColors.danger,
                          ),
                          onPressed: () =>
                              _confirmAndDeleteMedication(med, uid),
                        ),
                      ],
                    ),
                    if (outbox.pendingDocIds.contains(med.id) ||
                        outbox.failedByDocId.containsKey(med.id)) ...[
                      const SizedBox(height: AppSpacing.xs),
                      PendingSyncBadge(
                        isPending: outbox.pendingDocIds.contains(med.id),
                        isFailed: outbox.failedByDocId.containsKey(med.id),
                      ),
                    ],
                    if (med.instructions.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        med.instructions,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ],
                    const SizedBox(height: AppSpacing.md),
                    Wrap(
                      spacing: AppSpacing.xs,
                      runSpacing: AppSpacing.xs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      alignment: WrapAlignment.spaceBetween,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.sm,
                            vertical: AppSpacing.xxs + 2,
                          ),
                          decoration: BoxDecoration(
                            color: med.needsRefill
                                ? (isDark
                                    ? AppColors.darkDangerSoft
                                    : AppColors.dangerSoft)
                                : accent.withValues(alpha: 0.12),
                            borderRadius:
                                BorderRadius.circular(AppSpacing.radiusPill),
                          ),
                          child: Text(
                            '${l10n.get('remainingQuantity')}: ${med.remainingQuantity}',
                            style:
                                Theme.of(context).textTheme.bodySmall?.copyWith(
                                      color: med.needsRefill
                                          ? AppColors.danger
                                          : accent,
                                      fontWeight: FontWeight.w700,
                                    ),
                          ),
                        ),
                        TextButton.icon(
                          onPressed: () => showReminderFormSheet(
                            context,
                            patientId: uid,
                            medications: meds,
                            initialMedication: med,
                          ),
                          icon: const Icon(Icons.alarm_add_rounded, size: 18),
                          label: Text(l10n.get('addReminder')),
                        ),
                        TextButton.icon(
                          onPressed: () {
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => AiAssistantScreen(
                                  initialMedicineContext:
                                      MedicineAiContext.fromPatientMedication(
                                          med),
                                ),
                              ),
                            );
                          },
                          icon: const Icon(
                            Icons.auto_awesome_outlined,
                            size: 18,
                          ),
                          label: Text(l10n.get('askAiAboutMedicine')),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            },
          );
        },
      )),
    );
  }
}
