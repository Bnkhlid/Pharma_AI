import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/core.dart';
import '../../models/dose_log_model.dart';
import '../../models/medication_model.dart';
import '../../models/notification_model.dart';
import '../../models/patient_report_helper.dart';
import '../../models/reminder_model.dart';
import '../../services/firestore_service.dart';
import '../../widgets/widgets.dart';
import '../ai_assistant/ai_assistant_screen.dart';
import '../auth/auth_provider.dart';
import '../interactions/interaction_checker_screen.dart';
import '../medicines/medicines_screen.dart';
import '../notifications/notifications_screen.dart';
import '../ocr/prescription_ocr_screen.dart';
import 'my_medications_screen.dart';
import 'my_pharmacist_screen.dart';

/// Patient Home dashboard matching the botanical-green glassmorphism reference:
/// frosted top bar, cream-tinted blurred hero card with Today's Progress & Next Dose,
/// solid warning Refill Reminder, pill search + Scan, and 2-column glass essentials.
class PatientHomeScreen extends StatefulWidget {
  const PatientHomeScreen({super.key, required this.onNavigateTab});

  final ValueChanged<int> onNavigateTab;

  @override
  State<PatientHomeScreen> createState() => _PatientHomeScreenState();
}

class _PatientHomeScreenState extends State<PatientHomeScreen> {
  final _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final user = context.watch<AppAuthProvider>().appUser;
    final uid = user?.uid ?? '';
    final firestore = context.read<FirestoreService>();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ctaColor = isDark ? AppColors.darkAccent : AppColors.primary;
    final ctaFg = isDark ? AppColors.darkBackground : Colors.white;
    final heroAccent = isDark ? AppColors.darkAccent : AppColors.primary;
    final mintOrPrimary = isDark ? AppColors.darkMintText : AppColors.primary;

    return Scaffold(
      appBar: PharmaGlassAppBar(
        isBrandWordmark: true,
        leading: const Padding(
          padding: EdgeInsetsDirectional.only(start: AppSpacing.md),
          child: Center(child: PharmaCapsuleLogo(size: 36)),
        ),
        title: Text(l10n.appName),
        actions: [
          IconButton(
            tooltip: l10n.tabMedicines,
            icon: const Icon(Icons.search_rounded),
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const MedicinesScreen(),
                ),
              );
            },
          ),
          StreamBuilder<List<AppNotification>>(
            stream: firestore.watchNotifications(uid),
            builder: (context, notifSnap) {
              final unread = (notifSnap.data ?? const <AppNotification>[])
                  .where((n) => !n.isRead)
                  .length;
              return IconButton(
                tooltip: l10n.get('notifications'),
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const NotificationsScreen(),
                    ),
                  );
                },
                icon: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    const Icon(Icons.notifications_outlined),
                    if (unread > 0)
                      PositionedDirectional(
                        top: -5,
                        end: -6,
                        child: Container(
                          padding: const EdgeInsets.all(4),
                          decoration: const BoxDecoration(
                            color: AppColors.accentBadge,
                            shape: BoxShape.circle,
                          ),
                          child: Text(
                            unread > 9 ? '9+' : '$unread',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              height: 1,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
          const SizedBox(width: AppSpacing.xs),
        ],
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.md,
          AppSpacing.md,
          128 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          const WebPwaCard(compact: true),
          // Frosted Hero Glass Card + Today's Progress + Next Dose
          StreamBuilder<List<MedicationReminder>>(
            stream: firestore.watchReminders(uid),
            builder: (context, remSnap) {
              final reminders = (remSnap.data ?? const <MedicationReminder>[])
                  .where((r) => r.isEnabled)
                  .toList();

              return StreamBuilder<List<DoseLog>>(
                stream: firestore.watchDoseLogs(uid),
                builder: (context, logSnap) {
                  final summary = AdherenceMetrics.compute(
                    reminders: reminders,
                    logs: logSnap.data ?? const <DoseLog>[],
                  ).todaySummary;
                  final takenCount = summary.takenCount;
                  final totalToday = summary.totalCount;
                  final progress = summary.progress;
                  final nextSlot = summary.nextPendingSlot;

                  return PharmaGlassSurface(
                    useBlur: true,
                    creamTint: true,
                    borderRadius: AppSpacing.radiusCard,
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    l10n.get('patientHeroEyebrow'),
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall
                                        ?.copyWith(
                                          letterSpacing:
                                              l10n.isArabic ? 0 : 1.1,
                                          fontWeight: FontWeight.w700,
                                          color: heroAccent,
                                        ),
                                  ),
                                  const SizedBox(height: AppSpacing.xxs),
                                  Text(
                                    user?.name.isNotEmpty == true
                                        ? user!.name
                                        : l10n.get('patientHeroHeadline'),
                                    style: Theme.of(context)
                                        .textTheme
                                        .displaySmall,
                                  ),
                                ],
                              ),
                            ),
                            PharmaCapsuleLogo(
                              size: 46,
                              onSurfaceDark: isDark,
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.md),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              l10n.get('todaysProgress'),
                              style: Theme.of(context).textTheme.labelLarge,
                            ),
                            Text(
                              '$takenCount / $totalToday',
                              textDirection: TextDirection.ltr,
                              style: Theme.of(context)
                                  .textTheme
                                  .titleMedium
                                  ?.copyWith(
                                    color: mintOrPrimary,
                                    fontWeight: FontWeight.w700,
                                  ),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        ClipRRect(
                          borderRadius:
                              BorderRadius.circular(AppSpacing.radiusPill),
                          child: LinearProgressIndicator(
                            value: progress,
                            minHeight: 8,
                            backgroundColor: isDark
                                ? Colors.white.withValues(alpha: 0.14)
                                : AppColors.primary.withValues(alpha: 0.12),
                            color: ctaColor,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        Container(
                          padding: const EdgeInsets.all(AppSpacing.md),
                          decoration: BoxDecoration(
                            color: isDark
                                ? Colors.white.withValues(alpha: 0.08)
                                : Colors.white.withValues(alpha: 0.72),
                            borderRadius: BorderRadius.circular(
                              AppSpacing.radiusCardMin - 6,
                            ),
                            border: Border.all(
                              color: isDark
                                  ? AppColors.darkBorder
                                  : AppColors.lightBorder,
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(Icons.alarm_rounded, color: ctaColor),
                              const SizedBox(width: AppSpacing.sm),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      l10n.get('nextDose'),
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall,
                                    ),
                                    Text(
                                      nextSlot != null
                                          ? '${nextSlot.reminder.medicineName} • ${nextSlot.time}'
                                          : l10n.get('noUpcomingDose'),
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        Material(
                          color: ctaColor,
                          borderRadius:
                              BorderRadius.circular(AppSpacing.radiusPill),
                          child: InkWell(
                            onTap: () => widget.onNavigateTab(3),
                            borderRadius:
                                BorderRadius.circular(AppSpacing.radiusPill),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.lg,
                                vertical: AppSpacing.sm,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    nextSlot != null
                                        ? l10n.get('markTaken')
                                        : l10n.get('openSchedule'),
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelLarge
                                        ?.copyWith(color: ctaFg),
                                  ),
                                  const SizedBox(width: AppSpacing.xs),
                                  Icon(
                                    Icons.arrow_forward_rounded,
                                    size: 18,
                                    color: ctaFg,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              );
            },
          ),
          const SizedBox(height: AppSpacing.md),

          // Solid Refill Reminder Card driven by remainingQuantity <= refillThreshold
          StreamBuilder<List<PatientMedication>>(
            stream: firestore.watchPatientMedications(uid),
            builder: (context, medSnap) {
              final needsRefill = (medSnap.data ?? const <PatientMedication>[])
                  .where((m) => m.needsRefill)
                  .toList();
              if (needsRefill.isEmpty) return const SizedBox.shrink();
              final summary = needsRefill
                  .map((m) => '${m.medicineName} (${m.remainingQuantity})')
                  .join(', ');
              return Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.md),
                child: MedicalSafetyBanner(
                  message: '${l10n.get('refillReminder')}: $summary',
                  icon: Icons.inventory_2_outlined,
                  isWarning: false,
                ),
              );
            },
          ),

          const SizedBox(height: AppSpacing.md),
          PharmaSubtleAiNotice(message: l10n.aiDisclaimer),
          const SizedBox(height: AppSpacing.md),

          PharmaSearchPill(
            controller: _searchController,
            hintText: l10n.get('searchMedHint'),
            scanLabel: l10n.scan,
            onSubmitted: (query) {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => MedicinesScreen(initialQuery: query),
                ),
              );
            },
            onScanPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const PrescriptionOcrScreen(),
                ),
              );
            },
          ),
          const SizedBox(height: AppSpacing.lg),

          Row(
            children: [
              Expanded(
                child: Text(
                  l10n.get('quickActions'),
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                        color: heroAccent,
                      ),
                ),
              ),
              TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: mintOrPrimary),
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const MedicinesScreen(),
                    ),
                  );
                },
                icon: Text(l10n.get('viewAll')),
                label: const Icon(Icons.arrow_forward_rounded, size: 16),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),

          Row(
            children: [
              Expanded(
                child: _PatientGlassTile(
                  icon: Icons.compare_arrows_rounded,
                  label: l10n.get('checkInteractions'),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const InteractionCheckerScreen(),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: _PatientGlassTile(
                  icon: Icons.auto_awesome_rounded,
                  label: l10n.tabAiAssistant,
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const AiAssistantScreen(),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: _PatientGlassTile(
                  icon: Icons.local_pharmacy_outlined,
                  label: l10n.get('catalogTitle'),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const MedicinesScreen(),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: _PatientGlassTile(
                  icon: Icons.medication_outlined,
                  label: l10n.tabMyMedications,
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const MyMedicationsScreen(),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: _PatientGlassTile(
                  icon: Icons.support_agent_rounded,
                  label: l10n.get('myPharmacist'),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const MyPharmacistScreen(),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: _PatientGlassTile(
                  icon: Icons.document_scanner_outlined,
                  label: l10n.get('scanPrescription'),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const PrescriptionOcrScreen(),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PatientGlassTile extends StatelessWidget {
  const _PatientGlassTile({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = isDark ? AppColors.darkAccent : AppColors.primary;

    return PharmaGlassSurface(
      borderRadius: AppSpacing.radiusCardMin,
      padding: const EdgeInsets.all(AppSpacing.md),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: accent.withValues(alpha: 0.14),
                ),
                child: Icon(icon, color: accent, size: 22),
              ),
              Icon(
                Icons.arrow_outward_rounded,
                size: 18,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
          ),
        ],
      ),
    );
  }
}
