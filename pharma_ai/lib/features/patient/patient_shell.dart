import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/core.dart';
import '../../models/care_chat_model.dart';
import '../../models/notification_model.dart';
import '../../models/patient_model.dart';
import '../../models/reminder_model.dart';
import '../../services/firestore_service.dart';
import '../../services/local_notification_service.dart';
import '../../services/offline_outbox_service.dart';
import '../../services/web_pwa_bridge.dart';
import '../../widgets/widgets.dart';
import '../auth/auth_provider.dart';
import '../ai_assistant/ai_assistant_screen.dart';
import '../notifications/notifications_screen.dart';
import '../profile/profile_screen.dart';
import '../reminders/schedule_screen.dart';
import 'my_medications_screen.dart';
import 'patient_home_screen.dart';

/// Patient role shell: Home, Medicines, AI (central raised), Schedule, Profile
/// with the floating pill bottom navigation bar.
class PatientShell extends StatefulWidget {
  const PatientShell({super.key});

  @override
  State<PatientShell> createState() => _PatientShellState();
}

class _PatientShellState extends State<PatientShell>
    with WidgetsBindingObserver {
  int _index = 0;
  late final List<Widget> _pages;
  final Set<String> _shownAlertIds = <String>{};
  bool _alertsSeeded = false;
  StreamSubscription<List<AppNotification>>? _alertSub;
  StreamSubscription<PatientProfile?>? _profileSub;
  StreamSubscription<CareThread?>? _threadDeliverySub;
  StreamSubscription<List<MedicationReminder>>? _webReminderSub;
  Timer? _webReminderTimer;
  List<MedicationReminder> _webReminders = const [];
  final Set<String> _firedWebReminderKeys = <String>{};
  String? _lastDeliveredStamp;
  String? _subscribedUid;
  String? _reconciledForUid;
  bool _reconcilingAlarms = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _pages = [
      PatientHomeScreen(
        onNavigateTab: (tab) => setState(() => _index = tab),
      ),
      const MyMedicationsScreen(),
      const AiAssistantScreen(embeddedInShell: true),
      const ScheduleScreen(),
      const ProfileScreen(),
    ];
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final uid = context.read<AppAuthProvider>().appUser?.uid ?? '';
    if (uid == _subscribedUid) return;
    _subscribedUid = uid;
    _alertsSeeded = false;
    _shownAlertIds.clear();
    _lastDeliveredStamp = null;
    _reconciledForUid = null;
    _alertSub?.cancel();
    _profileSub?.cancel();
    _threadDeliverySub?.cancel();
    _webReminderSub?.cancel();
    _webReminderTimer?.cancel();
    _webReminders = const [];
    _firedWebReminderKeys.clear();
    if (uid.isEmpty) return;

    final firestore = context.read<FirestoreService>();
    final localNotifs = context.read<LocalNotificationService>();
    unawaited(_reconcileAlarmsOnce(uid, firestore, localNotifs));
    if (kIsWeb) {
      _webReminderSub = firestore.watchReminders(uid).listen((list) {
        _webReminders = list;
        _checkDueWebReminders();
      }, onError: (_) {});
      _webReminderTimer = Timer.periodic(
        const Duration(seconds: 30),
        (_) => _checkDueWebReminders(),
      );
    }
    _alertSub = firestore.watchNotifications(uid).listen((notifs) {
      final now = DateTime.now();
      if (!_alertsSeeded) {
        _alertsSeeded = true;
        for (final n in notifs) {
          final isRecentUnreadAlert = !n.isRead &&
              n.type == NotificationType.pharmacistAlert &&
              n.createdAt != null &&
              now.difference(n.createdAt!).abs() <= const Duration(minutes: 10);
          if (isRecentUnreadAlert && _shownAlertIds.add(n.id)) {
            _showAlertBanner(n);
          } else {
            _shownAlertIds.add(n.id);
          }
        }
        return;
      }
      for (final n in notifs) {
        if (!n.isRead &&
            n.type == NotificationType.pharmacistAlert &&
            _shownAlertIds.add(n.id)) {
          _showAlertBanner(n);
          final sender = n.senderName ?? '';
          final prefix = sender.isNotEmpty ? '$sender: ' : '';
          if (kIsWeb) {
            WebPwaBridge.showNotification(n.title, '$prefix${n.body}');
          } else {
            unawaited(
              localNotifs.showForegroundNotification(
                title: n.title,
                body: '$prefix${n.body}',
              ),
            );
          }
        }
      }
    }, onError: (_) {});

    // Mark incoming pharmacist chat messages as delivered (1 write per new message).
    _profileSub = firestore.watchMyPatientProfile(uid).listen((profile) {
      _threadDeliverySub?.cancel();
      if (profile == null || !profile.isLinked) return;
      final threadId =
          CareThread.threadIdFor(profile.assignedPharmacistId, uid);
      _threadDeliverySub = firestore.watchCareThread(threadId).listen((thread) {
        if (thread == null || thread.unreadByPatient <= 0) return;
        final msgAt = thread.lastMessageAt;
        if (msgAt == null) return;
        final stamp = '${thread.id}:${msgAt.millisecondsSinceEpoch}';
        if (_lastDeliveredStamp == stamp) return;
        if (thread.lastDeliveredToPatientAt != null &&
            !msgAt.isAfter(thread.lastDeliveredToPatientAt!)) {
          _lastDeliveredStamp = stamp;
          return;
        }
        _lastDeliveredStamp = stamp;
        unawaited(
          firestore
              .markCareThreadDelivered(
                threadId: threadId,
                isPharmacist: false,
                latestPeerMessageAt: msgAt,
              )
              .catchError((_) {}),
        );
      }, onError: (_) {});
    }, onError: (_) {});
  }

  void _showAlertBanner(AppNotification n) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context);
      final sender = n.senderName ?? '';
      final prefix = sender.isNotEmpty ? '$sender: ' : '';
      AppSnackBar.show(
        context,
        type: AppAlertType.info,
        icon: Icons.medical_information_rounded,
        message: '$prefix${n.title} — ${n.body}',
        actionLabel: l10n.get('notifications'),
        duration: const Duration(seconds: 6),
        onAction: () {
          if (!mounted) return;
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => const NotificationsScreen(),
            ),
          );
        },
      );
    });
  }

  Future<void> _reconcileAlarmsOnce(
    String uid,
    FirestoreService firestore,
    LocalNotificationService localNotifs,
  ) async {
    if (kIsWeb || _reconcilingAlarms || _reconciledForUid == uid || uid.isEmpty) {
      return;
    }
    _reconcilingAlarms = true;
    try {
      final data = await firestore.fetchRemindersAndMedicationsForReconcile(uid);
      final validMedIds = data.meds.map((m) => m.id).toSet();
      await localNotifs.reconcileReminders(
        data.reminders,
        validMedicationIds: validMedIds,
      );
      _reconciledForUid = uid;
    } catch (e) {
      debugPrint('[PatientShell] Alarm reconcile deferred: $e');
    } finally {
      _reconcilingAlarms = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      context.read<OfflineOutboxService>().processQueue();
      final uid = _subscribedUid ?? '';
      if (uid.isNotEmpty && _reconciledForUid != uid) {
        unawaited(
          _reconcileAlarmsOnce(
            uid,
            context.read<FirestoreService>(),
            context.read<LocalNotificationService>(),
          ),
        );
      }
    }
  }

  void _checkDueWebReminders() {
    if (!kIsWeb || !mounted || _webReminders.isEmpty) return;
    final now = DateTime.now();
    final dateKey = '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    final hhmm = '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    final l10n = AppLocalizations.of(context);
    final isAr = l10n.isArabic;

    for (final r in _webReminders) {
      if (!r.isEnabled) continue;
      if (!r.daysOfWeek.contains(now.weekday)) continue;
      if (!r.scheduledTimes.contains(hhmm)) continue;
      final key = '${r.id}:$dateKey:$hhmm';
      if (!_firedWebReminderKeys.add(key)) continue;

      final title = isAr
          ? 'ميعاد الدوا: ${r.medicineName}'
          : 'Medication Time: ${r.medicineName}';
      final body = r.dosage.isNotEmpty
          ? (isAr
              ? '\u2066${r.dosage}\u2069 • الساعة \u2066$hhmm\u2069'
              : '\u2066${r.dosage}\u2069 • at \u2066$hhmm\u2069')
          : (isAr ? 'موعد الجرعة: الساعة \u2066$hhmm\u2069' : 'Scheduled dose at \u2066$hhmm\u2069');

      WebPwaBridge.showNotification(title, body);
      AppSnackBar.show(
        context,
        type: AppAlertType.info,
        icon: Icons.alarm_rounded,
        message: '$title — $body',
        actionLabel: l10n.tabSchedule,
        duration: const Duration(seconds: 8),
        onAction: () {
          if (mounted) setState(() => _index = 3);
        },
      );
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _alertSub?.cancel();
    _profileSub?.cancel();
    _threadDeliverySub?.cancel();
    _webReminderSub?.cancel();
    _webReminderTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final uid = context.watch<AppAuthProvider>().appUser?.uid ?? '';
    final firestore = context.read<FirestoreService>();

    return Scaffold(
      extendBody: true,
      resizeToAvoidBottomInset: false,
      body: IndexedStack(
        index: _index,
        children: _pages,
      ),
      bottomNavigationBar: StreamBuilder<List<AppNotification>>(
        stream: firestore.watchNotifications(uid),
        builder: (context, snapshot) {
          final unread = (snapshot.data ?? const <AppNotification>[])
              .where((n) => !n.isRead)
              .length;
          final navItems = [
            PharmaNavItem(
              icon: Icons.home_outlined,
              activeIcon: Icons.home_rounded,
              label: l10n.tabHome,
              badgeCount: unread,
            ),
            PharmaNavItem(
              icon: Icons.medication_outlined,
              activeIcon: Icons.medication_rounded,
              label: l10n.tabMyMedications,
            ),
            PharmaNavItem(
              icon: Icons.auto_awesome_outlined,
              activeIcon: Icons.auto_awesome_rounded,
              label: l10n.isArabic ? 'الذكي' : 'AI',
            ),
            PharmaNavItem(
              icon: Icons.alarm_outlined,
              activeIcon: Icons.alarm_rounded,
              label: l10n.tabSchedule,
            ),
            PharmaNavItem(
              icon: Icons.person_outline_rounded,
              activeIcon: Icons.person_rounded,
              label: l10n.tabProfile,
            ),
          ];
          return PharmaFloatingNavBar(
            items: navItems,
            currentIndex: _index,
            onTap: (value) => setState(() => _index = value),
          );
        },
      ),
    );
  }
}
