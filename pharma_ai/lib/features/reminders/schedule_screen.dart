import 'package:intl/intl.dart' hide TextDirection;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/core.dart';
import '../../models/dose_log_model.dart';
import '../../models/medication_model.dart';
import '../../models/reminder_model.dart';
import '../../services/firestore_service.dart';
import '../../services/local_notification_service.dart';
import '../../widgets/widgets.dart';
import '../auth/auth_provider.dart';
import 'reminder_form_sheet.dart';

/// Daily Schedule timeline (Morning, Afternoon, Evening, Bedtime),
/// Reminders CRUD, and Reminder History backed by Firestore `reminders` & `doseLogs`.
class ScheduleScreen extends StatefulWidget {
  const ScheduleScreen({super.key});

  @override
  State<ScheduleScreen> createState() => _ScheduleScreenState();
}

class _ScheduleScreenState extends State<ScheduleScreen> {
  int _viewIndex = 0; // 0: Daily Schedule, 1: Reminders, 2: History
  bool? _exactAlarmsAllowed;
  final Set<String> _inFlightSlots = <String>{};
  static final RegExp _arabicRegex = RegExp(r'[\u0600-\u06FF]');

  @override
  void initState() {
    super.initState();
    _checkExactAlarms();
  }

  Future<void> _checkExactAlarms() async {
    final allowed =
        await context.read<LocalNotificationService>().canScheduleExactAlarms();
    if (mounted) setState(() => _exactAlarmsAllowed = allowed);
  }

  Future<void> _requestExactAlarms() async {
    final allowed = await context
        .read<LocalNotificationService>()
        .requestExactAlarmPermission();
    if (mounted) setState(() => _exactAlarmsAllowed = allowed);
  }

  DateTime _scheduledDateTimeFor(String hhmm) {
    final now = DateTime.now();
    final parts = hhmm.split(':');
    final h = parts.isNotEmpty ? (int.tryParse(parts[0]) ?? 8) : 8;
    final m = parts.length > 1 ? (int.tryParse(parts[1]) ?? 0) : 0;
    return DateTime(now.year, now.month, now.day, h, m);
  }

  Future<void> _recordDose(
    DailyDoseSlot slot,
    DoseStatus status,
  ) async {
    final l10n = AppLocalizations.of(context);
    final now = DateTime.now();
    final logId = slot.todayLog?.id ??
        DailyDosePlanner.slotLogId(slot.reminder.id, now, slot.time);
    if (!_inFlightSlots.add(logId)) return;
    try {
      await context.read<FirestoreService>().logDose(
            DoseLog(
              id: logId,
              patientId: slot.reminder.patientId,
              medicationId: slot.reminder.medicationId,
              reminderId: slot.reminder.id,
              medicineName: slot.reminder.medicineName,
              scheduledAt: _scheduledDateTimeFor(slot.time),
              takenAt: status == DoseStatus.taken ? now : null,
              status: status,
              notes: slot.time,
            ),
          ).timeout(const Duration(seconds: 10));
    } catch (e) {
      if (!mounted) return;
      showFirestoreErrorToast(context, e, l10n);
    } finally {
      _inFlightSlots.remove(logId);
    }
  }

  Future<void> _deleteReminder(MedicationReminder r) async {
    final l10n = AppLocalizations.of(context);
    final firestore = context.read<FirestoreService>();
    final localNotifs = context.read<LocalNotificationService>();
    final uid = context.read<AppAuthProvider>().appUser?.uid ?? '';
    final confirmed = await AppDialog.confirm(
      context,
      isDestructive: true,
      icon: Icons.alarm_off_rounded,
      title: l10n.get('deleteReminder'),
      message: l10n.get('deleteReminderConfirmBody'),
      confirmLabel: l10n.get('delete'),
      cancelLabel: l10n.cancel,
    );
    if (!confirmed || !mounted) return;
    try {
      // Cancel local OS alarm FIRST so the alarm never fires even offline.
      await localNotifs.cancelReminder(r.id);
      await firestore
          .deleteReminder(r.id, patientId: uid)
          .timeout(const Duration(seconds: 10));
      if (!mounted) return;
      AppSnackBar.show(
        context,
        type: AppAlertType.info,
        message: l10n.get('reminderDeleted'),
      );
    } catch (e) {
      if (!mounted) return;
      AppSnackBar.show(
        context,
        type: AppAlertType.error,
        message: localizedFirestoreError(e, l10n),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final uid = context.watch<AppAuthProvider>().appUser?.uid ?? '';
    final firestore = context.read<FirestoreService>();

    return Scaffold(
      appBar: PharmaGlassAppBar(
        centerTitle: false,
        title: Text(l10n.tabSchedule),
        actions: [
          StreamBuilder<List<PatientMedication>>(
            stream: firestore.watchPatientMedications(uid),
            builder: (context, medSnap) {
              final meds = medSnap.data ?? const <PatientMedication>[];
              return IconButton(
                tooltip: l10n.get('addReminder'),
                icon: const Icon(Icons.add_alarm_rounded),
                onPressed: meds.isEmpty
                    ? null
                    : () => showReminderFormSheet(
                          context,
                          patientId: uid,
                          medications: meds,
                        ),
              );
            },
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                AppSpacing.sm,
                AppSpacing.md,
                0,
              ),
              child: PharmaFilterChips(
              items: [
                l10n.get('dailySchedule'),
                l10n.get('reminders'),
                l10n.get('reminderHistory'),
              ],
              selectedIndex: _viewIndex,
              onSelected: (i) => setState(() => _viewIndex = i),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          if (_exactAlarmsAllowed == false) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                0,
                AppSpacing.md,
                AppSpacing.sm,
              ),
              child: AppBanner(
                type: AppAlertType.info,
                icon: Icons.alarm_on_rounded,
                message: l10n.get('exactAlarmBanner'),
                trailing: TextButton(
                  onPressed: _requestExactAlarms,
                  child: Text(l10n.get('allowExactAlarms')),
                ),
              ),
            ),
          ],
          Expanded(
            child: StreamBuilder<List<MedicationReminder>>(
              stream: firestore.watchReminders(uid),
              builder: (context, remSnap) {
                if (remSnap.connectionState == ConnectionState.waiting &&
                    !remSnap.hasData &&
                    !remSnap.hasError) {
                  return PharmaLoadingTimeout(
                    onRetry: () {
                      firestore.invalidateStream('reminders:$uid');
                      setState(() {});
                    },
                  );
                }
                if (remSnap.hasError) {
                  return PharmaErrorView(
                    message: localizedFirestoreError(remSnap.error, l10n),
                    onRetry: () {
                      firestore.invalidateStream('reminders:$uid');
                      setState(() {});
                    },
                  );
                }
                final reminders =
                    remSnap.data ?? const <MedicationReminder>[];

                return StreamBuilder<List<DoseLog>>(
                  stream: firestore.watchDoseLogs(uid),
                  builder: (context, logSnap) {
                    if (logSnap.connectionState == ConnectionState.waiting &&
                        !logSnap.hasData &&
                        !logSnap.hasError) {
                      return PharmaLoadingTimeout(
                        onRetry: () {
                          firestore.invalidateStream('doseLogs:$uid');
                          setState(() {});
                        },
                      );
                    }
                    if (logSnap.hasError) {
                      return PharmaErrorView(
                        message: localizedFirestoreError(logSnap.error, l10n),
                        onRetry: () {
                          firestore.invalidateStream('doseLogs:$uid');
                          setState(() {});
                        },
                      );
                    }
                    final logs = logSnap.data ?? const <DoseLog>[];

                    if (_viewIndex == 1) {
                      return _buildRemindersTab(context, uid, reminders);
                    }
                    if (_viewIndex == 2) {
                      return _buildHistoryTab(context, logs);
                    }
                    return _buildTimelineTab(context, reminders, logs);
                  },
                );
              },
            ),
          ),
        ],
      )),
    );
  }

  Widget _buildTimelineTab(
    BuildContext context,
    List<MedicationReminder> reminders,
    List<DoseLog> logs,
  ) {
    final l10n = AppLocalizations.of(context);
    final summary = DailyDosePlanner.buildTodaySchedule(
      reminders: reminders,
      logs: logs,
    );
    final slots = summary.slots;

    if (slots.isEmpty) {
      return PharmaEmptyView(
        icon: Icons.alarm_outlined,
        title: l10n.get('noRemindersYet'),
      );
    }

    final periods = [
      (SchedulePeriod.morning, l10n.get('morning'), Icons.wb_sunny_outlined),
      (
        SchedulePeriod.afternoon,
        l10n.get('afternoon'),
        Icons.light_mode_outlined
      ),
      (SchedulePeriod.evening, l10n.get('evening'), Icons.wb_twilight_rounded),
      (SchedulePeriod.bedtime, l10n.get('bedtime'), Icons.bedtime_outlined),
    ];

    return ListView(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.md,
        0,
        AppSpacing.md,
        AppSpacing.bottomNavClearance(context, extra: AppSpacing.lg),
      ),
      children: [
        for (final (period, title, icon) in periods)
          ..._buildPeriodSection(
            context,
            title: title,
            icon: icon,
            items: slots.where((s) => s.period == period).toList(),
          ),
      ],
    );
  }

  List<Widget> _buildPeriodSection(
    BuildContext context, {
    required String title,
    required IconData icon,
    required List<DailyDoseSlot> items,
  }) {
    if (items.isEmpty) return const [];
    final l10n = AppLocalizations.of(context);
    return [
      Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
        child: Row(
          children: [
            Icon(icon, size: 20, color: Theme.of(context).colorScheme.secondary),
            const SizedBox(width: AppSpacing.xs),
            Text(title, style: Theme.of(context).textTheme.titleLarge),
          ],
        ),
      ),
      ...items.map((slot) {
        final status = slot.todayLog?.status;
        final isDone =
            status == DoseStatus.taken || status == DoseStatus.skipped;
        return Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.md),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.sm,
                          vertical: AppSpacing.xs,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.deepTealSurface,
                          borderRadius:
                              BorderRadius.circular(AppSpacing.radiusPill),
                        ),
                        child: Text(
                          slot.time,
                          style: Theme.of(context)
                              .textTheme
                              .labelMedium
                              ?.copyWith(color: Colors.white),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              slot.reminder.medicineName,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            Directionality(
                              textDirection:
                                  _arabicRegex.hasMatch(slot.reminder.dosage)
                                      ? TextDirection.rtl
                                      : TextDirection.ltr,
                              child: Text(
                                slot.reminder.dosage,
                                style: Theme.of(context).textTheme.bodyMedium,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (isDone)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.sm,
                            vertical: AppSpacing.xxs + 2,
                          ),
                          decoration: BoxDecoration(
                            color: (status == DoseStatus.taken
                                    ? AppColors.success
                                    : Theme.of(context).colorScheme.primary)
                                .withValues(alpha: 0.16),
                            borderRadius:
                                BorderRadius.circular(AppSpacing.radiusPill),
                          ),
                          child: Text(
                            status == DoseStatus.taken
                                ? l10n.get('takenBadge')
                                : l10n.get('skippedBadge'),
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(
                                  color: status == DoseStatus.taken
                                      ? AppColors.success
                                      : Theme.of(context).colorScheme.primary,
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                        ),
                    ],
                  ),
                  if (!isDone) ...[
                    const SizedBox(height: AppSpacing.md),
                    Row(
                      children: [
                        Expanded(
                          child: PharmaPrimaryButton(
                            label: l10n.get('markTaken'),
                            backgroundColor: AppColors.success,
                            foregroundColor: Colors.white,
                            onPressed: () =>
                                _recordDose(slot, DoseStatus.taken),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: PharmaSecondaryButton(
                            label: l10n.get('markSkipped'),
                            onPressed: () =>
                                _recordDose(slot, DoseStatus.skipped),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      }),
    ];
  }

  Widget _buildRemindersTab(
    BuildContext context,
    String uid,
    List<MedicationReminder> reminders,
  ) {
    final l10n = AppLocalizations.of(context);
    final firestore = context.read<FirestoreService>();
    final localNotifs = context.read<LocalNotificationService>();

    if (reminders.isEmpty) {
      return PharmaEmptyView(
        icon: Icons.alarm_add_outlined,
        title: l10n.get('noRemindersYet'),
      );
    }

    return StreamBuilder<List<PatientMedication>>(
      stream: firestore.watchPatientMedications(uid),
      builder: (context, medSnap) {
        final meds = medSnap.data ?? const <PatientMedication>[];
        return ListView.separated(
          padding: EdgeInsets.fromLTRB(
            AppSpacing.md,
            0,
            AppSpacing.md,
            AppSpacing.bottomNavClearance(context),
          ),
          itemCount: reminders.length,
          separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.md),
          itemBuilder: (context, index) {
            final r = reminders[index];
            return Card(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                r.medicineName,
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              if (r.dosage.isNotEmpty) ...[
                                const SizedBox(height: 2),
                                Directionality(
                                  textDirection: _arabicRegex.hasMatch(r.dosage)
                                      ? TextDirection.rtl
                                      : TextDirection.ltr,
                                  child: Text(
                                    r.dosage,
                                    style:
                                        Theme.of(context).textTheme.bodyMedium,
                                  ),
                                ),
                              ],
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                children: r.scheduledTimes
                                    .map(
                                      (t) => Directionality(
                                        textDirection: TextDirection.ltr,
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 3,
                                          ),
                                          decoration: BoxDecoration(
                                            color: AppColors.primary
                                                .withValues(alpha: 0.12),
                                            borderRadius: BorderRadius.circular(
                                              AppSpacing.radiusPill,
                                            ),
                                          ),
                                          child: Text(
                                            DailyDosePlanner.normalizeTime(t),
                                            style: Theme.of(context)
                                                .textTheme
                                                .labelSmall
                                                ?.copyWith(
                                                  color: AppColors.primary,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                          ),
                                        ),
                                      ),
                                    )
                                    .toList(),
                              ),
                            ],
                          ),
                        ),
                        Switch(
                          value: r.isEnabled,
                          onChanged: (val) async {
                            final updated = MedicationReminder(
                              id: r.id,
                              patientId: r.patientId,
                              medicationId: r.medicationId,
                              medicineName: r.medicineName,
                              dosage: r.dosage,
                              scheduledTimes: r.scheduledTimes,
                              daysOfWeek: r.daysOfWeek,
                              isEnabled: val,
                              createdAt: r.createdAt,
                            );
                            await firestore.saveReminder(updated);
                            await firestore.syncTodayDoseLogsForReminder(updated);
                            await localNotifs.syncReminder(updated);
                          },
                        ),
                      ],
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton.icon(
                          icon: const Icon(Icons.edit_outlined, size: 18),
                          label: Text(l10n.get('edit')),
                          onPressed: () => showReminderFormSheet(
                            context,
                            patientId: uid,
                            medications: meds,
                            existing: r,
                          ),
                        ),
                        TextButton.icon(
                          icon: const Icon(
                            Icons.delete_outline_rounded,
                            size: 18,
                            color: AppColors.danger,
                          ),
                          label: Text(
                            l10n.get('delete'),
                            style: const TextStyle(color: AppColors.danger),
                          ),
                          onPressed: () => _deleteReminder(r),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildHistoryTab(BuildContext context, List<DoseLog> logs) {
    final l10n = AppLocalizations.of(context);
    final fmt = DateFormat.yMMMd(l10n.locale.languageCode).add_jm();
    if (logs.isEmpty) {
      return PharmaEmptyView(
        icon: Icons.history_rounded,
        title: l10n.get('noHistoryYet'),
      );
    }

    return ListView.separated(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.md,
        0,
        AppSpacing.md,
        AppSpacing.bottomNavClearance(context),
      ),
      itemCount: logs.length,
      separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
      itemBuilder: (context, index) {
        final log = logs[index];
        final dt = log.takenAt ?? log.scheduledAt;
        final color = log.status == DoseStatus.taken
            ? AppColors.success
            : Theme.of(context).colorScheme.primary;
        return Card(
          child: ListTile(
            leading: CircleAvatar(
              backgroundColor: color.withValues(alpha: 0.14),
              foregroundColor: color,
              child: Icon(
                log.status == DoseStatus.taken
                    ? Icons.check_rounded
                    : Icons.skip_next_rounded,
              ),
            ),
            title: Text(log.medicineName),
            subtitle: dt != null ? Text(fmt.format(dt)) : null,
            trailing: Text(
              log.status.name.toUpperCase(),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: color,
                    fontWeight: FontWeight.w700,
                  ),
            ),
          ),
        );
      },
    );
  }
}
