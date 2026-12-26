import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/core.dart';
import '../../models/medication_model.dart';
import '../../models/reminder_model.dart';
import '../../services/firestore_service.dart';
import '../../services/local_notification_service.dart';
import '../../services/reminder_reliability_service.dart';
import '../../widgets/widgets.dart';

/// Bottom sheet to create or edit a medication reminder with multiple daily times
/// and OS-level exact alarm scheduling (`AlarmManager`).
Future<void> showReminderFormSheet(
  BuildContext context, {
  required String patientId,
  required List<PatientMedication> medications,
  PatientMedication? initialMedication,
  MedicationReminder? existing,
}) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: isDark ? const Color(0xFF102A36) : Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(AppSpacing.radiusCard),
      ),
    ),
    builder: (ctx) => _ReminderFormSheet(
      patientId: patientId,
      medications: medications,
      initialMedication: initialMedication,
      existing: existing,
    ),
  );
}

class _ReminderFormSheet extends StatefulWidget {
  const _ReminderFormSheet({
    required this.patientId,
    required this.medications,
    this.initialMedication,
    this.existing,
  });

  final String patientId;
  final List<PatientMedication> medications;
  final PatientMedication? initialMedication;
  final MedicationReminder? existing;

  @override
  State<_ReminderFormSheet> createState() => _ReminderFormSheetState();
}

class _ReminderFormSheetState extends State<_ReminderFormSheet> {
  late String _medicationId;
  late String _medicineName;
  late String _dosage;
  late List<String> _times;
  late final String _sessionReminderId;
  bool _isEnabled = true;
  bool _saving = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    final m = widget.initialMedication ??
        (widget.medications.isNotEmpty ? widget.medications.first : null);
    _sessionReminderId = (e != null && e.id.isNotEmpty)
        ? e.id
        : 'rem_${widget.patientId}_${DateTime.now().microsecondsSinceEpoch}';
    _medicationId = e?.medicationId ?? m?.id ?? '';
    _medicineName = e?.medicineName ?? m?.medicineName ?? '';
    _dosage = e?.dosage ?? m?.dosage ?? '';
    _times = List<String>.from(
      (e != null && e.scheduledTimes.isNotEmpty)
          ? e.scheduledTimes
          : const ['08:00', '20:00'],
    );
    _isEnabled = e?.isEnabled ?? true;
  }

  String _formatMedLabel(PatientMedication m) {
    final dose = m.dosage.trim();
    if (dose.isEmpty) return m.medicineName;
    // Isolate LTR dosage/units so Arabic RTL never scrambles numbers like "0.5 mg / 2 mg per 5 mL".
    return '${m.medicineName} (\u2066$dose\u2069)';
  }

  Future<void> _addTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: const TimeOfDay(hour: 8, minute: 0),
    );
    if (picked == null || !mounted) return;
    final formatted =
        '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
    if (!_times.contains(formatted)) {
      setState(() {
        _times.add(formatted);
        _times.sort();
      });
    }
  }

  Future<void> _save() async {
    final l10n = AppLocalizations.of(context);
    final isAr = l10n.isArabic;
    if (_medicineName.isEmpty) {
      setState(() {
        _errorMessage =
            isAr ? 'اختر دواءً أولًا.' : 'Please select a medicine first.';
      });
      return;
    }
    if (_times.isEmpty) {
      setState(() {
        _errorMessage = isAr
            ? 'أضف وقتًا واحدًا على الأقل للمنبّه.'
            : 'Please add at least one reminder time.';
      });
      return;
    }

    setState(() {
      _saving = true;
      _errorMessage = null;
    });
    try {
      final firestore = context.read<FirestoreService>();
      final localNotifs = context.read<LocalNotificationService>();

      final reminder = MedicationReminder(
        id: _sessionReminderId,
        patientId: widget.patientId,
        medicationId: _medicationId,
        medicineName: _medicineName,
        dosage: _dosage,
        scheduledTimes: _times,
        isEnabled: _isEnabled,
        createdAt: widget.existing?.createdAt ?? DateTime.now(),
      );
      final savedId = await firestore.saveReminder(
        reminder,
        isNew: widget.existing == null,
      );
      final savedReminder = MedicationReminder(
        id: savedId,
        patientId: reminder.patientId,
        medicationId: reminder.medicationId,
        medicineName: reminder.medicineName,
        dosage: reminder.dosage,
        scheduledTimes: reminder.scheduledTimes,
        isEnabled: reminder.isEnabled,
        createdAt: reminder.createdAt,
      );
      // Schedule local OS exact alarm immediately (never waits on network).
      try {
        await localNotifs.syncReminder(savedReminder, isArabic: isAr);
      } catch (e) {
        debugPrint('[ReminderForm] localNotifs.syncReminder error: $e');
      }
      // Sync dose logs for today in background so offline save closes instantly.
      unawaited(
        firestore
            .syncTodayDoseLogsForReminder(savedReminder)
            .timeout(const Duration(seconds: 8))
            .catchError((Object e) {
          debugPrint('[ReminderForm] syncTodayDoseLogs background: $e');
        }),
      );
      if (!mounted) return;
      final nav = Navigator.of(context);
      final hostContext = nav.context;
      nav.pop();
      if (hostContext.mounted) {
        AppSnackBar.show(
          hostContext,
          type: AppAlertType.info,
          message: l10n.get('savedLocallyWillSync'),
          duration: const Duration(seconds: 4),
          aboveBottomNav: true,
        );
      }
      unawaited(
        ReminderReliabilityService.getStatus().then((reliability) {
          if (reliability.supported &&
              !reliability.isAllCoreGreen &&
              hostContext.mounted) {
            showReminderReliabilityPromptSheet(hostContext);
          }
        }).catchError((_) {}),
      );
    } catch (e) {
      debugPrint('[ReminderForm] Save error: $e');
      if (!mounted) return;
      if (isFirestoreQuotaError(e)) {
        showFirestoreErrorToast(context, e, l10n);
      } else {
        setState(() {
          _errorMessage = localizedFirestoreError(e, l10n);
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isEdit = widget.existing != null;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.lg,
        AppSpacing.lg,
        AppSpacing.sheetBottomPadding(context, extra: AppSpacing.lg),
      ),
      child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                isEdit ? l10n.get('editReminder') : l10n.get('addReminder'),
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: AppSpacing.md),
              if (widget.medications.isNotEmpty)
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue:
                      widget.medications.any((m) => m.id == _medicationId)
                          ? _medicationId
                          : widget.medications.first.id,
                  decoration: InputDecoration(labelText: l10n.tabMyMedications),
                  items: widget.medications
                      .map(
                        (m) => DropdownMenuItem<String>(
                          value: m.id,
                          child: Text(
                            _formatMedLabel(m),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(),
                  selectedItemBuilder: (ctx) => widget.medications
                      .map(
                        (m) => Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: Text(
                            _formatMedLabel(m),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (id) {
                    if (id == null) return;
                    final med =
                        widget.medications.firstWhere((m) => m.id == id);
                    setState(() {
                      _medicationId = med.id;
                      _medicineName = med.medicineName;
                      _dosage = med.dosage;
                    });
                  },
                ),
              const SizedBox(height: AppSpacing.md),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: AppSpacing.xs,
                children: [
                  Text(
                    l10n.get('reminderTime'),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  TextButton.icon(
                    onPressed: _addTime,
                    icon: const Icon(Icons.add_alarm_rounded),
                    label: Text(l10n.get('addReminder')),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: _times
                    .map(
                      (t) => Chip(
                        label: Directionality(
                          textDirection: TextDirection.ltr,
                          child: Text(t),
                        ),
                        onDeleted: _times.length > 1
                            ? () => setState(() => _times.remove(t))
                            : null,
                      ),
                    )
                    .toList(),
              ),
              const SizedBox(height: AppSpacing.sm),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _isEnabled,
                onChanged: (v) => setState(() => _isEnabled = v),
                title: Text(l10n.get('reminders')),
              ),
              if (_errorMessage != null) ...[
                const SizedBox(height: AppSpacing.sm),
                Container(
                  padding: const EdgeInsets.all(AppSpacing.sm),
                  decoration: BoxDecoration(
                    color: AppColors.danger.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                    border: Border.all(
                      color: AppColors.danger.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Text(
                    _errorMessage!,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: AppColors.danger,
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              PharmaPrimaryButton(
                label: l10n.save,
                isLoading: _saving,
                onPressed: _save,
              ),
            ],
          ),
        ),
      );
  }
}
