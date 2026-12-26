import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/core.dart';
import '../../models/care_chat_model.dart';
import '../../models/dose_log_model.dart';
import '../../models/notification_model.dart';
import '../../models/patient_model.dart';
import '../../models/reminder_model.dart';
import '../../services/firestore_service.dart';
import '../../widgets/widgets.dart';
import '../auth/auth_provider.dart';
import '../interactions/interaction_checker_screen.dart';
import '../notifications/notifications_screen.dart';
import '../ocr/prescription_ocr_screen.dart';
import 'patient_report_screen.dart';
import 'patients_screen.dart';

/// Distinct Pharmacist Dashboard backed by real Firestore data:
/// linked patients count, unread chats & pending alerts, catalog stats (202 / 15),
/// recent patient activity (missed doses today), and invite code CTA.
class PharmacistHomeScreen extends StatefulWidget {
  const PharmacistHomeScreen({super.key, required this.onNavigateTab});

  final ValueChanged<int> onNavigateTab;

  @override
  State<PharmacistHomeScreen> createState() => _PharmacistHomeScreenState();
}

class _PharmacistHomeScreenState extends State<PharmacistHomeScreen> {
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
            onPressed: () => widget.onNavigateTab(3),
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
          140 + MediaQuery.paddingOf(context).bottom,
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
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            l10n.get('pharmacyWorkspaceEyebrow'),
                            style:
                                Theme.of(context).textTheme.bodySmall?.copyWith(
                                      letterSpacing: l10n.isArabic ? 0 : 1.1,
                                      fontWeight: FontWeight.w700,
                                      color: heroAccent,
                                    ),
                          ),
                          const SizedBox(height: AppSpacing.xs),
                          Text(
                            user?.name.isNotEmpty == true
                                ? user!.name
                                : l10n.get('heroCareHeadline'),
                            style: Theme.of(context).textTheme.headlineMedium,
                          ),
                          if (user?.pharmacyName?.isNotEmpty == true) ...[
                            const SizedBox(height: 2),
                            Text(
                              user!.pharmacyName!,
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    PharmaCapsuleLogo(size: 46, onSurfaceDark: isDark),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                StreamBuilder<List<PatientProfile>>(
                  stream: firestore.watchAssignedPatients(uid),
                  builder: (context, patSnap) {
                    final patients = patSnap.data ?? const <PatientProfile>[];
                    return Wrap(
                      spacing: AppSpacing.xs,
                      runSpacing: AppSpacing.xs,
                      children: [
                        _DashStatPill(
                          icon: Icons.people_outline_rounded,
                          label:
                              '${l10n.get('linkedPatients')}: ${patients.length}',
                        ),
                        _UnreadChatsStatPill(
                          pharmacistId: uid,
                          patients: patients,
                          labelPrefix: l10n.get('unreadChats'),
                        ),
                        _DashStatPill(
                          icon: Icons.medication_outlined,
                          label: l10n.isArabic
                              ? '202 دواء • ${AppConstants.medicineCategoriesEn.length} فئة'
                              : '202 medicines • ${AppConstants.medicineCategoriesEn.length} categories',
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: AppSpacing.md),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (user != null)
                      Material(
                        color: ctaColor,
                        borderRadius:
                            BorderRadius.circular(AppSpacing.radiusPill),
                        child: InkWell(
                          onTap: () =>
                              showInviteCodeSheet(context, pharmacist: user),
                          borderRadius:
                              BorderRadius.circular(AppSpacing.radiusPill),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.lg,
                              vertical: AppSpacing.sm + 2,
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.vpn_key_outlined,
                                    size: 18, color: ctaFg),
                                const SizedBox(width: AppSpacing.xs),
                                Text(
                                  l10n.get('generateInviteCode'),
                                  style: Theme.of(context)
                                      .textTheme
                                      .labelLarge
                                      ?.copyWith(color: ctaFg),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    const SizedBox(height: AppSpacing.xs),
                    OutlinedButton.icon(
                      onPressed: () => widget.onNavigateTab(3),
                      icon: const Icon(Icons.medication_outlined, size: 18),
                      label: Text(l10n.get('browseCatalog')),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          PharmaSearchPill(
            controller: _searchController,
            hintText: l10n.searchHint,
            scanLabel: l10n.scan,
            onSubmitted: (_) => widget.onNavigateTab(3),
            onScanPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const PrescriptionOcrScreen(),
                ),
              );
            },
          ),
          const SizedBox(height: AppSpacing.md),
          // Subtle AI notice placed comfortably above the fold/nav clearance
          PharmaSubtleAiNotice(message: l10n.aiDisclaimer),
          const SizedBox(height: AppSpacing.md),
          // Recent Patient Activity (missed doses today across linked patients)
          Text(
            l10n.get('recentActivity'),
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  color: heroAccent,
                ),
          ),
          const SizedBox(height: AppSpacing.xs),
          StreamBuilder<List<PatientProfile>>(
            stream: firestore.watchAssignedPatients(uid),
            builder: (context, patSnap) {
              if (patSnap.hasError) {
                return PharmaErrorView(
                  message: localizedFirestoreError(patSnap.error, l10n),
                  onRetry: () {
                    firestore.invalidateStream('patients:$uid');
                    setState(() {});
                  },
                );
              }
              final patients = patSnap.data ?? const <PatientProfile>[];
              if (patients.isEmpty) {
                return PharmaGlassSurface(
                  borderRadius: AppSpacing.radiusCardMin,
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Text(
                    l10n.get('noPatientsYet'),
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                );
              }
              return Column(
                children: patients.take(5).map((p) {
                  return StreamBuilder<List<DoseLog>>(
                    stream: firestore.watchDoseLogs(p.patientUid),
                    builder: (context, logSnap) {
                      final now = DateTime.now();
                      final missedToday = (logSnap.data ?? const <DoseLog>[])
                          .where((l) {
                            final dt = l.scheduledAt ?? l.takenAt;
                            return l.status == DoseStatus.missed &&
                                dt != null &&
                                DailyDosePlanner.isSameDay(dt, now);
                          })
                          .length;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                        child: PharmaGlassSurface(
                          borderRadius: AppSpacing.radiusCardMin,
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.md,
                            vertical: AppSpacing.sm,
                          ),
                          onTap: () {
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => PatientReportScreen(patient: p),
                              ),
                            );
                          },
                          child: Row(
                            children: [
                              CircleAvatar(
                                radius: 18,
                                backgroundColor: missedToday > 0
                                    ? AppColors.dangerSoft
                                    : AppColors.primary.withValues(alpha: 0.12),
                                child: Icon(
                                  missedToday > 0
                                      ? Icons.warning_amber_rounded
                                      : Icons.check_circle_outline_rounded,
                                  size: 18,
                                  color: missedToday > 0
                                      ? AppColors.danger
                                      : AppColors.success,
                                ),
                              ),
                              const SizedBox(width: AppSpacing.sm),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      p.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium,
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      missedToday > 0
                                          ? '$missedToday ${l10n.get('missedToday')}'
                                          : l10n
                                              .get('noMissedToday')
                                              .split('.')
                                              .first,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall
                                          ?.copyWith(
                                            color: missedToday > 0
                                                ? AppColors.danger
                                                : AppColors.success,
                                            fontWeight: FontWeight.w600,
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: AppSpacing.xs),
                              Icon(
                                Icons.chevron_right_rounded,
                                color: isDark
                                    ? AppColors.darkMintText
                                    : AppColors.lightSecondaryText,
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  );
                }).toList(),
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
                style: TextButton.styleFrom(
                  foregroundColor:
                      isDark ? AppColors.darkMintText : AppColors.primary,
                ),
                onPressed: () => widget.onNavigateTab(3),
                icon: Text(l10n.get('viewAll')),
                label: const Icon(Icons.arrow_forward_rounded, size: 16),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              Expanded(
                child: _QuickActionGlassTile(
                  icon: Icons.compare_arrows_rounded,
                  label: l10n.get('checkInteractions'),
                  subtitle: l10n.severitySevere,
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
                child: _QuickActionGlassTile(
                  icon: Icons.document_scanner_outlined,
                  label: l10n.get('scanPrescription'),
                  subtitle: l10n.scan,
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
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: _QuickActionGlassTile(
                  icon: Icons.auto_awesome_rounded,
                  label: l10n.tabAiAssistant,
                  subtitle: l10n.appName,
                  onTap: () => widget.onNavigateTab(2),
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: _QuickActionGlassTile(
                  icon: Icons.people_outline_rounded,
                  label: l10n.tabPatients,
                  subtitle: l10n.pharmacist,
                  onTap: () => widget.onNavigateTab(1),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DashStatPill extends StatelessWidget {
  const _DashStatPill({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm + 2,
        vertical: AppSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: isDark
            ? Colors.white.withValues(alpha: 0.10)
            : Colors.white.withValues(alpha: 0.80),
        borderRadius: BorderRadius.circular(AppSpacing.radiusPill),
        border: Border.all(
          color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 16,
            color: isDark ? AppColors.darkAccent : AppColors.primary,
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurface,
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

class _QuickActionGlassTile extends StatelessWidget {
  const _QuickActionGlassTile({
    required this.icon,
    required this.label,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final iconColor = isDark ? AppColors.darkAccent : AppColors.primary;

    return PharmaGlassSurface(
      borderRadius: AppSpacing.radiusCardMin,
      padding: const EdgeInsets.all(AppSpacing.md),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 21,
                backgroundColor: iconColor.withValues(alpha: 0.13),
                child: Icon(icon, color: iconColor, size: 22),
              ),
              const Spacer(),
              Icon(
                Icons.north_east_rounded,
                size: 16,
                color: isDark
                    ? AppColors.darkMintText
                    : AppColors.lightSecondaryText,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            label,
            style: Theme.of(context).textTheme.titleMedium,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            style: Theme.of(context).textTheme.bodySmall,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

class _UnreadChatsStatPill extends StatefulWidget {
  const _UnreadChatsStatPill({
    required this.pharmacistId,
    required this.patients,
    required this.labelPrefix,
  });

  final String pharmacistId;
  final List<PatientProfile> patients;
  final String labelPrefix;

  @override
  State<_UnreadChatsStatPill> createState() => _UnreadChatsStatPillState();
}

class _UnreadChatsStatPillState extends State<_UnreadChatsStatPill> {
  final Map<String, StreamSubscription<CareThread?>> _subs = {};
  final Map<String, int> _unreadByPatient = {};
  final Set<String> _deliveredStamps = <String>{};

  @override
  void initState() {
    super.initState();
    _syncSubs();
  }

  @override
  void didUpdateWidget(covariant _UnreadChatsStatPill oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncSubs();
  }

  void _syncSubs() {
    final activeIds = widget.patients.map((p) => p.patientUid).toSet();
    final firestore = context.read<FirestoreService>();

    final removed = _subs.keys.where((id) => !activeIds.contains(id)).toList();
    for (final id in removed) {
      _subs.remove(id)?.cancel();
      _unreadByPatient.remove(id);
    }

    for (final id in activeIds) {
      if (_subs.containsKey(id) || widget.pharmacistId.isEmpty) continue;
      final threadId = CareThread.threadIdFor(widget.pharmacistId, id);
      _subs[id] = firestore.watchCareThread(threadId).listen(
        (thread) {
          final count = thread?.unreadByPharmacist ?? 0;
          if (thread != null &&
              count > 0 &&
              thread.lastSenderId != widget.pharmacistId &&
              thread.lastMessageAt != null) {
            final stamp =
                '$threadId:${thread.lastMessageAt!.millisecondsSinceEpoch}';
            final needsDelivered =
                thread.lastDeliveredToPharmacistAt == null ||
                    thread.lastMessageAt!
                        .isAfter(thread.lastDeliveredToPharmacistAt!);
            if (needsDelivered && _deliveredStamps.add(stamp)) {
              unawaited(
                firestore
                    .markCareThreadDelivered(
                      threadId: threadId,
                      isPharmacist: true,
                      latestPeerMessageAt: thread.lastMessageAt,
                    )
                    .catchError((_) {}),
              );
            }
          }
          if (_unreadByPatient[id] != count && mounted) {
            setState(() => _unreadByPatient[id] = count);
          }
        },
        onError: (_) {
          if (_unreadByPatient[id] != 0 && mounted) {
            setState(() => _unreadByPatient[id] = 0);
          }
        },
      );
    }
  }

  @override
  void dispose() {
    for (final sub in _subs.values) {
      sub.cancel();
    }
    _subs.clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final total = _unreadByPatient.values.fold<int>(0, (a, b) => a + b);
    return _DashStatPill(
      icon: Icons.chat_bubble_outline_rounded,
      label: '${widget.labelPrefix}: $total',
    );
  }
}
