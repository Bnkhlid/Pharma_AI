import 'dose_log_model.dart';
import 'reminder_model.dart';

/// Pure adherence calculation shared across Pharmacist Patient Report,
/// Patient Dashboard, Schedule, and tests.
///
/// Formula:
///   adherencePercent(windowDays) =
///     taken / (taken + skipped + missed) * 100
///   over DUE doses only (`scheduledAt <= refNow`, Africa/Cairo day boundaries).
///   Duplicate logs for the same `(reminderId, date, time)` count once.
///   Future doses are excluded completely.
///   Returns null ("—") when zero due doses exist in the window.
class AdherenceMetrics {
  const AdherenceMetrics({
    required this.adherence7d,
    required this.adherence30d,
    required this.missed7d,
    required this.missed30d,
    required this.taken7d,
    required this.taken30d,
    required this.todaySummary,
  });

  final double? adherence7d;
  final double? adherence30d;
  final int missed7d;
  final int missed30d;
  final int taken7d;
  final int taken30d;
  final DailyDoseSummary todaySummary;

  static AdherenceMetrics compute({
    required List<MedicationReminder> reminders,
    required List<DoseLog> logs,
    DateTime? now,
  }) {
    final refNow = now ?? DailyDosePlanner.cairoNow();
    final todayDay = DateTime(refNow.year, refNow.month, refNow.day);
    final cutoff7 = todayDay.subtract(const Duration(days: 6));
    final cutoff30 = todayDay.subtract(const Duration(days: 29));

    final dedupedLogs = DailyDosePlanner.deduplicateLogs(logs);

    ({double? pct, int taken, int missed}) window(DateTime startDay) {
      var taken = 0;
      var missed = 0;
      var skipped = 0;
      final countedKeys = <String>{};

      for (final rem in reminders.where((r) => r.isEnabled)) {
        final remCreated = rem.createdAt != null
            ? DateTime(
                rem.createdAt!.year,
                rem.createdAt!.month,
                rem.createdAt!.day,
              )
            : todayDay;
        final effectiveStart =
            remCreated.isAfter(startDay) ? remCreated : startDay;

        for (var day = effectiveStart;
            !day.isAfter(todayDay);
            day = day.add(const Duration(days: 1))) {
          final dk = DailyDosePlanner.dateKey(day);
          for (final rawTime in rem.scheduledTimes) {
            final time = DailyDosePlanner.normalizeTime(rawTime);
            final parts = time.split(':');
            final h = int.tryParse(parts[0]) ?? 8;
            final m = parts.length > 1 ? (int.tryParse(parts[1]) ?? 0) : 0;
            final slotDt = DateTime(day.year, day.month, day.day, h, m);

            // Future doses never enter any denominator or missed count.
            if (slotDt.isAfter(refNow)) continue;

            final key = '${rem.id}_${dk}_$time';
            if (!countedKeys.add(key)) continue;

            final log = dedupedLogs[key];
            final st = log?.status ?? DoseStatus.pending;
            switch (st) {
              case DoseStatus.taken:
                taken++;
              case DoseStatus.skipped:
                skipped++;
              case DoseStatus.missed:
              case DoseStatus.pending:
                missed++;
            }
          }
        }
      }

      // Also include any historical deduplicated logs in the window whose
      // reminder was later deleted/disabled, provided they are already due.
      for (final entry in dedupedLogs.entries) {
        if (countedKeys.contains(entry.key)) continue;
        final log = entry.value;
        final dt = log.scheduledAt ?? log.takenAt;
        if (dt == null) continue;
        final logDay = DateTime(dt.year, dt.month, dt.day);
        if (logDay.isBefore(startDay) || dt.isAfter(refNow)) continue;
        countedKeys.add(entry.key);
        switch (log.status) {
          case DoseStatus.taken:
            taken++;
          case DoseStatus.skipped:
            skipped++;
          case DoseStatus.missed:
            missed++;
          case DoseStatus.pending:
            // Uncompleted pending slot past scheduled time counts as missed.
            missed++;
        }
      }

      final denom = taken + skipped + missed;
      return (
        pct: denom > 0 ? (taken / denom) * 100.0 : null,
        taken: taken,
        missed: missed,
      );
    }

    final w7 = window(cutoff7);
    final w30 = window(cutoff30);
    final todaySummary = DailyDosePlanner.buildTodaySchedule(
      reminders: reminders,
      logs: dedupedLogs.values.toList(),
      now: refNow,
    );

    return AdherenceMetrics(
      adherence7d: w7.pct,
      adherence30d: w30.pct,
      missed7d: w7.missed,
      missed30d: w30.missed,
      taken7d: w7.taken,
      taken30d: w30.taken,
      todaySummary: todaySummary,
    );
  }
}
