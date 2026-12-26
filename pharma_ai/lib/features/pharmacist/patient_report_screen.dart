import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/core.dart';
import '../../models/dose_log_model.dart';
import '../../models/medication_model.dart';
import '../../models/patient_model.dart';
import '../../models/patient_report_helper.dart';
import '../../models/reminder_model.dart';
import '../../services/firestore_service.dart';
import '../../widgets/widgets.dart';
import '../auth/auth_provider.dart';
import '../chat/care_chat_screen.dart';
import 'patients_screen.dart';

/// Read-only clinical adherence report for a linked pharmacist viewing a patient.
/// Uses the exact same [DailyDosePlanner] calculation as Patient Dashboard.
class PatientReportScreen extends StatefulWidget {
  const PatientReportScreen({super.key, required this.patient});

  final PatientProfile patient;

  @override
  State<PatientReportScreen> createState() => _PatientReportScreenState();
}

class _PatientReportScreenState extends State<PatientReportScreen> {
  FirestoreService? _firestore;
  Stream<List<PatientMedication>>? _medsStream;
  Stream<List<MedicationReminder>>? _remindersStream;
  Stream<List<DoseLog>>? _logsStream;

  String get _patientId => widget.patient.patientUid.isNotEmpty
      ? widget.patient.patientUid
      : widget.patient.id;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final fs = context.read<FirestoreService>();
    if (_firestore != fs || _medsStream == null) {
      _firestore = fs;
      _initStreams(fs);
    }
  }

  void _initStreams(FirestoreService fs) {
    _medsStream = fs.watchPatientMedications(_patientId);
    _remindersStream = fs.watchReminders(_patientId);
    _logsStream = fs.watchDoseLogs(_patientId);
  }

  void _retryAll() {
    final fs = _firestore ?? context.read<FirestoreService>();
    fs.invalidateStream('medications:$_patientId');
    fs.invalidateStream('reminders:$_patientId');
    fs.invalidateStream('doseLogs:$_patientId');
    setState(() => _initStreams(fs));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final patient = widget.patient;
    final pharmacist = context.watch<AppAuthProvider>().appUser;
    final fmt = DateFormat.yMMMd(l10n.locale.languageCode).add_jm();
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: PharmaGlassAppBar(
        centerTitle: false,
        title: Text(l10n.get('patientReport')),
        actions: [
          if (pharmacist != null)
            IconButton(
              tooltip: l10n.get('careChat'),
              icon: const Icon(Icons.chat_bubble_outline_rounded),
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => CareChatScreen(
                      pharmacistId: pharmacist.uid,
                      patientId: _patientId,
                      pharmacistName: pharmacist.name,
                      patientName: patient.name,
                      pharmacyName: pharmacist.pharmacyName ?? '',
                    ),
                  ),
                );
              },
            ),
          if (pharmacist != null)
            IconButton(
              tooltip: l10n.get('sendAlert'),
              icon: const Icon(Icons.notification_add_outlined),
              onPressed: () => showSendAlertSheet(
                context,
                pharmacist: pharmacist,
                patient: patient,
              ),
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: StreamBuilder<List<PatientMedication>>(
          stream: _medsStream,
          builder: (context, medSnap) {
            if (medSnap.connectionState == ConnectionState.waiting &&
                !medSnap.hasData &&
                !medSnap.hasError) {
              return PharmaLoadingTimeout(onRetry: _retryAll);
            }
            if (medSnap.hasError) {
              return PharmaErrorView(
                message: localizedFirestoreError(medSnap.error, l10n),
                onRetry: _retryAll,
              );
            }
            return StreamBuilder<List<MedicationReminder>>(
              stream: _remindersStream,
              builder: (context, remSnap) {
                if (remSnap.hasError) {
                  return PharmaErrorView(
                    message: localizedFirestoreError(remSnap.error, l10n),
                    onRetry: _retryAll,
                  );
                }
                return StreamBuilder<List<DoseLog>>(
                  stream: _logsStream,
                  builder: (context, logSnap) {
                    if (logSnap.hasError) {
                      return PharmaErrorView(
                        message: localizedFirestoreError(logSnap.error, l10n),
                        onRetry: _retryAll,
                      );
                    }
                    final meds = medSnap.data ?? const <PatientMedication>[];
                    final reminders =
                        remSnap.data ?? const <MedicationReminder>[];
                    final logs = logSnap.data ?? const <DoseLog>[];
                    final metrics = AdherenceMetrics.compute(
                      reminders: reminders,
                      logs: logs,
                    );

                    String fmtPct(double? p) =>
                        p == null ? '—' : '${p.toStringAsFixed(0)}%';

                    return ListView(
                      padding: EdgeInsets.fromLTRB(
                        AppSpacing.md,
                        AppSpacing.md,
                        AppSpacing.md,
                        AppSpacing.bottomNavClearance(context, extra: AppSpacing.lg),
                      ),
                      children: [
                        PharmaGlassSurface(
                          useBlur: true,
                          creamTint: true,
                          borderRadius: AppSpacing.radiusCard,
                          padding: const EdgeInsets.all(AppSpacing.lg),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                patient.name,
                                style:
                                    Theme.of(context).textTheme.headlineSmall,
                              ),
                              if (patient.email.isNotEmpty ||
                                  patient.phone.isNotEmpty) ...[
                                const SizedBox(height: 2),
                                Text(
                                  [patient.email, patient.phone]
                                      .where((e) => e.isNotEmpty)
                                      .join(' • '),
                                  style: Theme.of(context).textTheme.bodyMedium,
                                ),
                              ],
                              const SizedBox(height: AppSpacing.md),
                              Row(
                                children: [
                                  Expanded(
                                    child: _MetricTile(
                                      label: l10n.get('adherence7d'),
                                      value: fmtPct(metrics.adherence7d),
                                      accent: AppColors.primary,
                                    ),
                                  ),
                                  const SizedBox(width: AppSpacing.sm),
                                  Expanded(
                                    child: _MetricTile(
                                      label: l10n.get('adherence30d'),
                                      value: fmtPct(metrics.adherence30d),
                                      accent: AppColors.secondaryTeal,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: AppSpacing.sm),
                              Row(
                                children: [
                                  Expanded(
                                    child: _MetricTile(
                                      label: l10n.get('todaysProgress'),
                                      value:
                                          '${metrics.todaySummary.takenCount} / ${metrics.todaySummary.totalCount}',
                                      accent: AppColors.success,
                                    ),
                                  ),
                                  const SizedBox(width: AppSpacing.sm),
                                  Expanded(
                                    child: _MetricTile(
                                      label: l10n.get('missedDoses'),
                                      value: '${metrics.missed7d}',
                                      accent: metrics.missed7d > 0
                                          ? AppColors.danger
                                          : AppColors.lightSecondaryText,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: AppSpacing.xs),
                              Text(
                                l10n.get('adherenceFormula'),
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(fontSize: 11),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        // Allergies & Chronic Conditions
                        PharmaGlassSurface(
                          borderRadius: AppSpacing.radiusCardMin,
                          padding: const EdgeInsets.all(AppSpacing.md),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                l10n.get('allergiesTitle'),
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              const SizedBox(height: AppSpacing.xs),
                              if (patient.allergies.isEmpty)
                                Text(
                                  '—',
                                  style: Theme.of(context).textTheme.bodyMedium,
                                )
                              else
                                Wrap(
                                  spacing: AppSpacing.xs,
                                  runSpacing: AppSpacing.xs,
                                  children: patient.allergies
                                      .map(
                                        (a) => Chip(
                                          backgroundColor: isDark
                                              ? AppColors.darkDangerSoft
                                              : AppColors.dangerSoft,
                                          label: Text(a),
                                        ),
                                      )
                                      .toList(),
                                ),
                              const SizedBox(height: AppSpacing.md),
                              Text(
                                l10n.get('chronicConditionsTitle'),
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              const SizedBox(height: AppSpacing.xs),
                              if (patient.conditions.isEmpty)
                                Text(
                                  '—',
                                  style: Theme.of(context).textTheme.bodyMedium,
                                )
                              else
                                Wrap(
                                  spacing: AppSpacing.xs,
                                  runSpacing: AppSpacing.xs,
                                  children: patient.conditions
                                      .map((c) => Chip(label: Text(c)))
                                      .toList(),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        Text(
                          l10n.tabMyMedications,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        if (meds.isEmpty)
                          PharmaGlassSurface(
                            borderRadius: AppSpacing.radiusCardMin,
                            padding: const EdgeInsets.all(AppSpacing.md),
                            child: Text(l10n.get('noMedicinesYet')),
                          )
                        else
                          ...meds.map(
                            (m) => Padding(
                              padding:
                                  const EdgeInsets.only(bottom: AppSpacing.xs),
                              child: PharmaGlassSurface(
                                borderRadius: AppSpacing.radiusCardMin,
                                padding: const EdgeInsets.all(AppSpacing.md),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            m.medicineName,
                                            style: Theme.of(context)
                                                .textTheme
                                                .titleMedium,
                                          ),
                                          Text(
                                            '\u2066${m.dosage}\u2069 • \u2066${m.frequency}\u2069',
                                            style: Theme.of(context)
                                                .textTheme
                                                .bodySmall,
                                          ),
                                        ],
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: AppSpacing.sm,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color: m.needsRefill
                                            ? (isDark
                                                ? AppColors.darkDangerSoft
                                                : AppColors.dangerSoft)
                                            : AppColors.primary
                                                .withValues(alpha: 0.12),
                                        borderRadius: BorderRadius.circular(
                                          AppSpacing.radiusPill,
                                        ),
                                      ),
                                      child: Text(
                                        l10n.isArabic
                                            ? 'متبقي ${m.remainingQuantity}'
                                            : '${m.remainingQuantity} left',
                                        style: Theme.of(context)
                                            .textTheme
                                            .labelMedium
                                            ?.copyWith(
                                              color: m.needsRefill
                                                  ? AppColors.danger
                                                  : AppColors.primary,
                                              fontWeight: FontWeight.w700,
                                            ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        const SizedBox(height: AppSpacing.md),
                        Text(
                          l10n.get('recentDoseHistory'),
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        if (logs.isEmpty)
                          PharmaGlassSurface(
                            borderRadius: AppSpacing.radiusCardMin,
                            padding: const EdgeInsets.all(AppSpacing.md),
                            child: Text(l10n.get('noHistoryYet')),
                          )
                        else
                          ...logs.take(15).map((log) {
                            final dt = log.takenAt ?? log.scheduledAt;
                            final color = switch (log.status) {
                              DoseStatus.taken => AppColors.success,
                              DoseStatus.missed => AppColors.danger,
                              DoseStatus.skipped => AppColors.warning,
                              DoseStatus.pending => AppColors.lightSecondaryText,
                            };
                            return Padding(
                              padding:
                                  const EdgeInsets.only(bottom: AppSpacing.xs),
                              child: PharmaGlassSurface(
                                borderRadius: AppSpacing.radiusCardMin,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.md,
                                  vertical: AppSpacing.sm,
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            log.medicineName,
                                            style: Theme.of(context)
                                                .textTheme
                                                .bodyLarge,
                                          ),
                                          if (dt != null)
                                            Text(
                                              fmt.format(dt),
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .bodySmall,
                                            ),
                                        ],
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: AppSpacing.sm,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: color.withValues(alpha: 0.16),
                                        borderRadius: BorderRadius.circular(
                                          AppSpacing.radiusPill,
                                        ),
                                      ),
                                      child: Text(
                                        log.status.name.toUpperCase(),
                                        style: Theme.of(context)
                                            .textTheme
                                            .labelSmall
                                            ?.copyWith(
                                              color: color,
                                              fontWeight: FontWeight.w700,
                                            ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          }),
                      ],
                    );
                  },
                );
              },
            );
          },
        ),
      ),
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({
    required this.label,
    required this.value,
    required this.accent,
  });

  final String label;
  final String value;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: isDark
            ? Colors.white.withValues(alpha: 0.08)
            : Colors.white.withValues(alpha: 0.78),
        borderRadius: BorderRadius.circular(AppSpacing.radiusCardMin - 6),
        border: Border.all(
          color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  color: isDark ? AppColors.darkMintText : accent,
                  fontWeight: FontWeight.w700,
                ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: Theme.of(context).textTheme.bodySmall,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}
