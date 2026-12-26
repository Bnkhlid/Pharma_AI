import 'dose_log_model.dart';
import 'model_helpers.dart';

enum SchedulePeriod {
  morning,
  afternoon,
  evening,
  bedtime;

  static SchedulePeriod fromTimeString(String hhmm) {
    final parts = hhmm.split(':');
    final hour = parts.isNotEmpty ? (int.tryParse(parts[0]) ?? 8) : 8;
    if (hour >= 5 && hour < 12) return SchedulePeriod.morning;
    if (hour >= 12 && hour < 17) return SchedulePeriod.afternoon;
    if (hour >= 17 && hour < 21) return SchedulePeriod.evening;
    return SchedulePeriod.bedtime;
  }
}

/// Shared today's scheduled dose slot used identically by both Patient Dashboard
/// and Schedule Daily Timeline so counts, progress, and next dose never diverge.
class DailyDoseSlot {
  const DailyDoseSlot({
    required this.reminder,
    required this.time,
    required this.period,
    this.todayLog,
  });

  final MedicationReminder reminder;
  final String time;
  final SchedulePeriod period;
  final DoseLog? todayLog;

  DoseStatus get effectiveStatus => todayLog?.status ?? DoseStatus.pending;
  bool get isCompleted =>
      effectiveStatus == DoseStatus.taken ||
      effectiveStatus == DoseStatus.skipped;
}

class DailyDoseSummary {
  const DailyDoseSummary({
    required this.slots,
    required this.takenCount,
    required this.totalCount,
    required this.nextPendingSlot,
  });

  final List<DailyDoseSlot> slots;
  final int takenCount;
  final int totalCount;
  final DailyDoseSlot? nextPendingSlot;

  double get progress =>
      totalCount > 0 ? (takenCount / totalCount).clamp(0.0, 1.0) : 0.0;
}

abstract final class DailyDosePlanner {
  static bool isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  /// Current wall-clock time in Africa/Cairo (UTC+2) for deterministic
  /// due-dose comparisons and day boundaries across devices and tests.
  static DateTime cairoNow([DateTime? ref]) {
    final base = (ref ?? DateTime.now()).toUtc();
    return base.add(const Duration(hours: 2));
  }

  static String dateKey(DateTime day) =>
      '${day.year}${day.month.toString().padLeft(2, '0')}${day.day.toString().padLeft(2, '0')}';

  /// Normalizes "H:mm" or "HH:mm" into "HH:mm".
  static String normalizeTime(String raw) {
    final parts = raw.trim().split(':');
    if (parts.length < 2) return raw.trim();
    final h = (int.tryParse(parts[0]) ?? 0).clamp(0, 23);
    final m = (int.tryParse(parts[1]) ?? 0).clamp(0, 59);
    return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';
  }

  /// Deterministic `doseLogs` document ID for a reminder slot on [day].
  static String slotLogId(String reminderId, DateTime day, String time) {
    final dk = dateKey(day);
    final cleanTime = normalizeTime(time).replaceAll(':', '');
    return 'slot_${reminderId}_${dk}_$cleanTime';
  }

  static int statusPriority(DoseStatus s) => switch (s) {
        DoseStatus.taken => 4,
        DoseStatus.skipped => 3,
        DoseStatus.missed => 2,
        DoseStatus.pending => 1,
      };

  static String resolveLogTime(DoseLog l) {
    final notesNorm = normalizeTime(l.notes);
    if (RegExp(r'^\d{2}:\d{2}$').hasMatch(notesNorm)) return notesNorm;
    if (l.scheduledAt != null) {
      return normalizeTime('${l.scheduledAt!.hour}:${l.scheduledAt!.minute}');
    }
    return notesNorm;
  }

  /// Deduplicates multiple `DoseLog` entries for the same `(reminderId, day, time)`,
  /// preferring completed statuses (`taken > skipped > missed > pending`) and latest timestamp.
  static Map<String, DoseLog> deduplicateLogs(Iterable<DoseLog> logs) {
    final bySlotKey = <String, DoseLog>{};
    for (final l in logs) {
      final dt = l.scheduledAt ?? l.takenAt;
      final remId = l.reminderId ?? '';
      if (dt == null || remId.isEmpty) continue;
      final time = resolveLogTime(l);
      final key = '${remId}_${dateKey(dt)}_$time';
      final prev = bySlotKey[key];
      if (prev == null) {
        bySlotKey[key] = l;
        continue;
      }
      final pNew = statusPriority(l.status);
      final pPrev = statusPriority(prev.status);
      if (pNew > pPrev) {
        bySlotKey[key] = l;
      } else if (pNew == pPrev) {
        final tNew = l.takenAt ?? l.scheduledAt ?? DateTime(2000);
        final tPrev = prev.takenAt ?? prev.scheduledAt ?? DateTime(2000);
        if (tNew.isAfter(tPrev)) bySlotKey[key] = l;
      }
    }
    return bySlotKey;
  }

  static DailyDoseSummary buildTodaySchedule({
    required List<MedicationReminder> reminders,
    required List<DoseLog> logs,
    DateTime? now,
  }) {
    final today = now ?? DateTime.now();
    final todayKey = dateKey(today);
    final deduped = deduplicateLogs(
      logs.where((l) {
        final dt = l.scheduledAt ?? l.takenAt;
        return dt != null && isSameDay(dt, today);
      }),
    );

    final seenReminderSlots = <String>{};
    final slots = <DailyDoseSlot>[];
    for (final rem in reminders.where((r) => r.isEnabled)) {
      for (final rawTime in rem.scheduledTimes) {
        final time = normalizeTime(rawTime);
        final slotKey = '${rem.id}_$time';
        if (!seenReminderSlots.add(slotKey)) continue;
        final matchLog = deduped['${rem.id}_${todayKey}_$time'];
        slots.add(
          DailyDoseSlot(
            reminder: rem,
            time: time,
            period: SchedulePeriod.fromTimeString(time),
            todayLog: matchLog,
          ),
        );
      }
    }

    slots.sort((a, b) => a.time.compareTo(b.time));
    final takenCount =
        slots.where((s) => s.effectiveStatus == DoseStatus.taken).length;
    final pendingSlots = slots.where((s) => !s.isCompleted).toList();
    final nowHhMm = normalizeTime('${today.hour}:${today.minute}');
    DailyDoseSlot? nextSlot;
    if (pendingSlots.isNotEmpty) {
      nextSlot = pendingSlots.firstWhere(
        (s) => s.time.compareTo(nowHhMm) >= 0,
        orElse: () => pendingSlots.first,
      );
    }

    return DailyDoseSummary(
      slots: slots,
      takenCount: takenCount,
      totalCount: slots.length,
      nextPendingSlot: nextSlot,
    );
  }
}

/// Firestore document model for `reminders/{reminderId}`.
class MedicationReminder {
  const MedicationReminder({
    required this.id,
    required this.patientId,
    required this.medicationId,
    required this.medicineName,
    required this.dosage,
    this.pharmacistId,
    this.scheduledTimes = const [],
    this.daysOfWeek = const [1, 2, 3, 4, 5, 6, 7],
    this.isEnabled = true,
    this.notes = '',
    this.nextTriggerAt,
    this.createdAt,
  });

  final String id;
  final String patientId;
  final String? pharmacistId;
  final String medicationId;
  final String medicineName;
  final String dosage;
  final List<String> scheduledTimes;
  final List<int> daysOfWeek;
  final bool isEnabled;
  final String notes;
  final DateTime? nextTriggerAt;
  final DateTime? createdAt;

  factory MedicationReminder.fromMap(Map<String, dynamic> map, String id) {
    final daysRaw = map['daysOfWeek'];
    final days = daysRaw is Iterable
        ? daysRaw.map((e) => (e as num).toInt()).toList()
        : const [1, 2, 3, 4, 5, 6, 7];

    return MedicationReminder(
      id: id,
      patientId: (map['patientId'] as String?) ?? '',
      pharmacistId: map['pharmacistId'] as String?,
      medicationId: (map['medicationId'] as String?) ?? '',
      medicineName: (map['medicineName'] as String?) ?? '',
      dosage: (map['dosage'] as String?) ?? '',
      scheduledTimes: parseStringList(map['scheduledTimes']),
      daysOfWeek: days,
      isEnabled: (map['isEnabled'] as bool?) ?? true,
      notes: (map['notes'] as String?) ?? '',
      nextTriggerAt: parseDateTime(map['nextTriggerAt']),
      createdAt: parseDateTime(map['createdAt']),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'patientId': patientId,
      if (pharmacistId != null) 'pharmacistId': pharmacistId,
      'medicationId': medicationId,
      'medicineName': medicineName,
      'dosage': dosage,
      'scheduledTimes': scheduledTimes,
      'daysOfWeek': daysOfWeek,
      'isEnabled': isEnabled,
      'notes': notes,
      if (nextTriggerAt != null) 'nextTriggerAt': toTimestamp(nextTriggerAt),
      if (createdAt != null) 'createdAt': toTimestamp(createdAt),
    };
  }
}
