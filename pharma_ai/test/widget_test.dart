import 'dart:async';

import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharma_ai/core/core.dart';
import 'package:pharma_ai/features/reminders/reminder_form_sheet.dart';
import 'package:pharma_ai/models/ai_conversation_model.dart';
import 'package:pharma_ai/models/ai_message_model.dart';
import 'package:pharma_ai/models/saved_ai_models.dart';
import 'package:pharma_ai/models/care_chat_model.dart';
import 'package:pharma_ai/models/dose_log_model.dart';
import 'package:pharma_ai/models/interaction_model.dart';
import 'package:pharma_ai/models/invite_code_model.dart';
import 'package:pharma_ai/models/medication_model.dart';
import 'package:pharma_ai/models/medicine_model.dart';
import 'package:pharma_ai/models/notification_model.dart';
import 'package:pharma_ai/models/patient_report_helper.dart';
import 'package:pharma_ai/models/prescription_model.dart';
import 'package:pharma_ai/models/reminder_model.dart';
import 'package:pharma_ai/models/user_model.dart';
import 'package:pharma_ai/services/functions_service.dart';
import 'package:pharma_ai/services/local_notification_service.dart';
import 'package:pharma_ai/services/offline_outbox_service.dart';
import 'package:pharma_ai/services/reminder_reliability_service.dart';
import 'package:pharma_ai/services/remote_config_service.dart';
import 'package:pharma_ai/services/storage_service.dart';
import 'package:pharma_ai/widgets/widgets.dart';

void main() {
  test('AppSettingsProvider toggles theme and locale', () {
    final settings = AppSettingsProvider();
    expect(settings.isDark, isFalse);
    expect(settings.isArabic, isFalse);

    settings.toggleTheme();
    settings.setLanguageCode('ar');

    expect(settings.isDark, isTrue);
    expect(settings.isArabic, isTrue);
    expect(settings.locale, const Locale('ar'));
  });

  test('AppTheme builds light and dark themes with Pharma AI tokens', () {
    final light = AppTheme.light(const Locale('en'));
    final dark = AppTheme.dark(const Locale('ar'));

    expect(light.scaffoldBackgroundColor, Colors.transparent);
    expect(light.colorScheme.primary, AppColors.primary);
    expect(AppColors.lightGradientStart, const Color(0xFFDFF2EA));
    expect(AppColors.lightGradientEnd, const Color(0xFFFFFFFF));
    expect(dark.scaffoldBackgroundColor, Colors.transparent);
    expect(dark.colorScheme.primary, AppColors.darkAccent);
    expect(AppColors.darkGradientStart, const Color(0xFF071826));
    expect(AppColors.darkMintText, const Color(0xFFBFE8D8));
  });

  testWidgets('Shared UI kit renders in Arabic RTL with safety and severity cards',
      (tester) async {
    final searchController = TextEditingController();
    var selectedTab = 0;

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: AppTheme.light(const Locale('ar')),
        home: Builder(
          builder: (context) {
            final l10n = AppLocalizations.of(context);
            return Scaffold(
              body: ListView(
                padding: const EdgeInsets.all(AppSpacing.md),
                children: [
                  PharmaSearchPill(
                    controller: searchController,
                    hintText: l10n.searchHint,
                    scanLabel: l10n.scan,
                    onScanPressed: () {},
                  ),
                  const SizedBox(height: AppSpacing.md),
                  MedicalSafetyBanner(message: l10n.aiDisclaimer),
                  const SizedBox(height: AppSpacing.md),
                  const InteractionSeverityCard(
                    result: DrugInteractionResult(
                      id: '1',
                      medicines: ['Warfarin', 'Aspirin'],
                      severity: InteractionSeverity.severe,
                      summary: 'Increased bleeding risk.',
                    ),
                  ),
                ],
              ),
              bottomNavigationBar: PharmaFloatingNavBar(
                items: [
                  PharmaNavItem(
                    icon: Icons.home_outlined,
                    activeIcon: Icons.home_rounded,
                    label: l10n.tabHome,
                    badgeCount: 2,
                  ),
                  PharmaNavItem(
                    icon: Icons.person_outline_rounded,
                    activeIcon: Icons.person_rounded,
                    label: l10n.tabProfile,
                  ),
                ],
                currentIndex: selectedTab,
                onTap: (i) => selectedTab = i,
              ),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(Directionality.of(tester.element(find.byType(PharmaSearchPill))),
        TextDirection.rtl);
    expect(find.text('مسح'), findsOneWidget);
    expect(find.text('شديد'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
  });

  test('StorageService is disabled behind feature flag and Prescription stores metadata only', () {
    final storage = StorageService();
    expect(storage.isEnabled, isFalse);

    final rx = Prescription(
      id: 'rx1',
      patientId: 'p1',
      localImageName: 'rx_photo.jpg',
      ocrRawText: 'Amoxicillin 500mg',
      parsedMedicines: const ['Amoxicillin 500mg'],
    );
    final map = rx.toMap();
    expect(map.containsKey('imageUrl'), isFalse);
    expect(map['localImageName'], 'rx_photo.jpg');
    expect(map['verifiedByPharmacist'], isFalse);
  });

  test('Medicine model, SchedulePeriod, and refill threshold logic', () {
    const med = Medicine(
      id: 'm1',
      name: 'Augmentin',
      nameAr: 'أوجمنتين',
      genericName: 'Amoxicillin / Clavulanate',
      activeIngredient: 'Amoxicillin trihydrate + Clavulanic acid',
      dosageForm: 'Tablet',
      strength: '1000 mg',
      dosageForms: ['Film-coated Tablet', 'Oral Suspension'],
      commonStrengths: ['625 mg', '1000 mg'],
      category: 'Antibiotics',
      categoryAr: 'مضادات حيوية',
      uses: 'Bacterial respiratory, ear, and urinary tract infections.',
      usesAr: 'علاج الالتهابات البكتيرية في الجهاز التنفسي والأذن والمسالك البولية.',
      warnings: ['Take with food'],
      contraindications: ['Penicillin allergy'],
      storageInstructions: 'Below 25C',
      requiresPrescription: true,
      dataSource: 'FDA / WHO Essential Medicines Reference (Informational)',
      lastReviewed: '2026-12-17',
    );
    final roundTrip = Medicine.fromMap(med.toMap(), 'm1');
    expect(roundTrip.activeIngredient, 'Amoxicillin trihydrate + Clavulanic acid');
    expect(roundTrip.contraindications, contains('Penicillin allergy'));
    expect(roundTrip.storageInstructions, 'Below 25C');
    expect(roundTrip.prescriptionRequired, isTrue);
    expect(roundTrip.displayDosageForms, contains('Oral Suspension'));
    expect(roundTrip.displayCommonStrengths, contains('625 mg'));
    expect(roundTrip.localizedName(true), 'أوجمنتين');
    expect(roundTrip.localizedCategory(true), 'مضادات حيوية');
    expect(roundTrip.localizedUses(true), contains('البكتيرية'));
    expect(roundTrip.dataSource, contains('FDA'));
    expect(roundTrip.lastReviewed, '2026-12-17');
    expect(AppConstants.medicineCategoriesEn, hasLength(15));

    expect(SchedulePeriod.fromTimeString('08:00'), SchedulePeriod.morning);
    expect(SchedulePeriod.fromTimeString('13:30'), SchedulePeriod.afternoon);
    expect(SchedulePeriod.fromTimeString('19:00'), SchedulePeriod.evening);
    expect(SchedulePeriod.fromTimeString('22:15'), SchedulePeriod.bedtime);

    const lowMed = PatientMedication(
      id: 'pm1',
      patientId: 'p1',
      medicineName: 'Augmentin',
      dosage: '1000 mg',
      frequency: 'Twice daily',
      remainingQuantity: 4,
      refillThreshold: 5,
    );
    expect(lowMed.needsRefill, isTrue);

    final rc = RemoteConfigService();
    expect(rc.enableCloudStorage, isFalse);
    expect(rc.aiAssistantEnabled, isTrue);
    expect(rc.maintenanceMode, isFalse);
    expect(rc.aiApiBaseUrl, AppConstants.defaultAiApiBaseUrl);

    final interaction = DrugInteractionResult.fromMap({
      'medicines': ['Warfarin', 'Aspirin'],
      'severity': 'severe',
      'description': 'Increased risk of bleeding.',
      'recommendation': 'Consult physician.',
    });
    expect(interaction.severity, InteractionSeverity.severe);
    expect(interaction.summary, 'Increased risk of bleeding.');
    expect(interaction.clinicalGuidance, 'Consult physician.');
  });

  testWidgets('MarkdownBody renders Gemini headings, bold, and bullets in EN & AR RTL',
      (tester) async {
    const sampleAr =
        '### الاستخدامات\n\nدواء **أموكسيسيلين** مضاد حيوي:\n* التهابات الجهاز التنفسي\n* التهابات الأذن';

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: AppTheme.dark(const Locale('ar')),
        home: const Scaffold(
          body: Directionality(
            textDirection: TextDirection.rtl,
            child: Padding(
              padding: EdgeInsets.all(16),
              child: MarkdownBody(data: sampleAr),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(MarkdownBody), findsOneWidget);
    expect(find.textContaining('###'), findsNothing);
    expect(find.textContaining('**'), findsNothing);
    expect(find.textContaining('الاستخدامات', findRichText: true), findsOneWidget);
    expect(find.textContaining('أموكسيسيلين', findRichText: true), findsOneWidget);
  });

  testWidgets('PharmaLoadingTimeout switches to retryable error after timeout',
      (tester) async {
    var retried = false;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: AppTheme.light(const Locale('en')),
        home: Scaffold(
          body: PharmaLoadingTimeout(
            timeout: const Duration(milliseconds: 200),
            onRetry: () => retried = true,
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(PharmaLoadingView), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byType(PharmaErrorView), findsOneWidget);
    await tester.tap(find.text('Retry'));
    expect(retried, isTrue);
  });

  testWidgets('PharmaFloatingNavBar renders 5 tabs with central raised AI button without overflow',
      (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: AppTheme.light(const Locale('en')),
        home: Scaffold(
          bottomNavigationBar: PharmaFloatingNavBar(
            currentIndex: 2,
            onTap: (_) {},
            items: const [
              PharmaNavItem(icon: Icons.home_outlined, activeIcon: Icons.home_rounded, label: 'Home'),
              PharmaNavItem(icon: Icons.medication_outlined, activeIcon: Icons.medication_rounded, label: 'Medicines'),
              PharmaNavItem(icon: Icons.auto_awesome_outlined, activeIcon: Icons.auto_awesome_rounded, label: 'AI'),
              PharmaNavItem(icon: Icons.alarm_outlined, activeIcon: Icons.alarm_rounded, label: 'Schedule'),
              PharmaNavItem(icon: Icons.person_outline_rounded, activeIcon: Icons.person_rounded, label: 'Profile'),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('AI'), findsOneWidget);
    // Regression guard: nav bar MUST stay compact & anchored at bottom, never stretch to screen height!
    final navRect = tester.getRect(find.byType(PharmaFloatingNavBar));
    expect(navRect.height, lessThan(130));
    expect(navRect.bottom, closeTo(640, 1.0));
    expect(tester.takeException(), isNull);
  });

  test('Role routing regression: AppUser & UserRole map pharmacist vs patient accurately', () {
    expect(UserRole.fromString('pharmacist'), UserRole.pharmacist);
    expect(UserRole.fromString('patient'), UserRole.patient);

    final pharma = AppUser.fromMap({
      'uid': 'u1',
      'name': 'Dr. Test',
      'email': 'pharma@example.com',
      'phone': '0100000000',
      'role': 'pharmacist',
      'profileCompleted': true,
    });
    final pat = AppUser.fromMap({
      'uid': 'u2',
      'name': 'Patient Test',
      'email': 'pat@example.com',
      'phone': '0110000000',
      'role': 'patient',
      'profileCompleted': true,
    });
    expect(pharma.isPharmacist, isTrue);
    expect(pharma.isPatient, isFalse);
    expect(pat.isPharmacist, isFalse);
    expect(pat.isPatient, isTrue);
  });

  test('AI chat persistence model round-trips via toMap/fromMap cleanly', () {
    final now = DateTime.utc(2026, 12, 18, 12, 30);
    final msg = AiChatMessage(
      id: 'm1',
      isUser: false,
      content: '### Answer\n* Bullet 1',
      timestamp: now,
      disclaimer: 'Info only',
    );
    final map = msg.toMap();
    final decoded = AiChatMessage.fromMap(map, 'm1');
    expect(decoded.id, 'm1');
    expect(decoded.isUser, isFalse);
    expect(decoded.content, msg.content);
    expect(decoded.disclaimer, 'Info only');
    expect(decoded.isError, isFalse);
  });

  test('Reminder scheduling logic: local timezone init, notification IDs, and DailyDosePlanner consistency', () {
    final tzName = LocalNotificationService.configureLocalTimeZone();
    expect(tzName.isNotEmpty, isTrue);

    final notifs = LocalNotificationService();
    expect(notifs.notificationIdFor('rem1', 0), isNot(notifs.notificationIdFor('rem1', 1)));

    final now = DateTime(2026, 12, 18, 10, 0);
    final crestor = MedicationReminder(
      id: 'crestor1',
      patientId: 'p1',
      medicationId: 'm1',
      medicineName: 'Crestor 20 mg',
      dosage: '20 mg Film-coated Tablet',
      scheduledTimes: const ['04:03', '20:00'],
      isEnabled: true,
    );
    final summary = DailyDosePlanner.buildTodaySchedule(
      reminders: [crestor],
      logs: [
        DoseLog(
          id: 'slot_crestor1_20261218_0403',
          patientId: 'p1',
          medicationId: 'm1',
          reminderId: 'crestor1',
          medicineName: 'Crestor 20 mg',
          scheduledAt: DateTime(2026, 12, 18, 4, 3),
          takenAt: DateTime(2026, 12, 18, 4, 5),
          status: DoseStatus.taken,
          notes: '04:03',
        ),
      ],
      now: now,
    );
    expect(summary.totalCount, 2);
    expect(summary.takenCount, 1);
    expect(summary.progress, 0.5);
    expect(summary.nextPendingSlot?.time, '20:00');
  });

  test('AI error localization maps 429/503/timeout cleanly in EN and AR', () {
    final ar = AppLocalizations(const Locale('ar'));
    final en = AppLocalizations(const Locale('en'));

    const upstreamErr = AiApiException(
      503,
      'AI rate limit reached upstream. Please wait a moment.',
      code: 'UPSTREAM_RATE_LIMIT',
    );
    expect(localizedAiError(upstreamErr, ar), ar.get('aiUpstreamBusyError'));
    expect(localizedAiError(upstreamErr, en), en.get('aiUpstreamBusyError'));
    expect(localizedAiError(upstreamErr, ar).contains('upstream'), isFalse);

    const allDownErr = AiApiException(
      503,
      'AI services are temporarily unavailable.',
      code: 'ALL_PROVIDERS_UNAVAILABLE',
    );
    expect(localizedAiError(allDownErr, ar), ar.get('aiUpstreamBusyError'));
    expect(localizedAiError(allDownErr, en), en.get('aiUpstreamBusyError'));

    final msg = AiChatMessage(
      id: 'p1',
      isUser: false,
      content: 'Reply',
      timestamp: DateTime.utc(2026, 12, 19, 10, 0),
      provider: 'cloudflare',
      model: '@cf/meta/llama-3.3-70b-instruct-fp8-fast',
    );
    final rt = AiChatMessage.fromMap(msg.toMap(), 'p1');
    expect(rt.provider, 'cloudflare');
    expect(rt.model, '@cf/meta/llama-3.3-70b-instruct-fp8-fast');
  });

  test('Phase 2: InviteCode generation, entropy, expiry, and usability rules', () {
    final code1 = InviteCode.generateCode();
    final code2 = InviteCode.generateCode();
    expect(code1.length, 8);
    expect(code2.length, 8);
    expect(code1, isNot(code2));
    // Unambiguous uppercase alphabet (no O, 0, I, 1, L).
    expect(RegExp(r'^[ABCDEFGHJKLMNPQRSTUVWXYZ23456789]{8}$').hasMatch(code1), isTrue);

    final active = InviteCode(
      code: code1,
      pharmacistId: 'ph1',
      pharmacistName: 'Dr. Pharma',
      createdAt: DateTime.now().subtract(const Duration(hours: 1)),
      expiresAt: DateTime.now().add(const Duration(hours: 71)),
      used: false,
    );
    expect(active.isUsable, isTrue);
    expect(active.isExpired, isFalse);

    final expired = InviteCode(
      code: 'ABCD2345',
      pharmacistId: 'ph1',
      pharmacistName: 'Dr. Pharma',
      createdAt: DateTime.now().subtract(const Duration(days: 5)),
      expiresAt: DateTime.now().subtract(const Duration(minutes: 5)),
      used: false,
    );
    expect(expired.isExpired, isTrue);
    expect(expired.isUsable, isFalse);

    final used = InviteCode(
      code: 'WXYZ6789',
      pharmacistId: 'ph1',
      pharmacistName: 'Dr. Pharma',
      createdAt: DateTime.now().subtract(const Duration(hours: 2)),
      expiresAt: DateTime.now().add(const Duration(hours: 70)),
      used: true,
      usedByPatientId: 'p1',
    );
    expect(used.isUsable, isFalse);
  });

  test('Phase 2: CareThread ID determinism & pharmacistAlert notification type', () {
    expect(CareThread.threadIdFor('ph1', 'p1'), 'ph1_p1');
    final notif = AppNotification.fromMap({
      'userId': 'p1',
      'title': 'Check-in',
      'body': 'Remember hydration.',
      'type': 'pharmacist_alert',
      'senderId': 'ph1',
      'senderName': 'Dr. Pharma',
      'isRead': false,
    }, 'n1');
    expect(notif.type, NotificationType.pharmacistAlert);
    expect(notif.senderId, 'ph1');
    expect(notif.senderName, 'Dr. Pharma');
    expect(notif.isRead, isFalse);
  });

  test('Phase 2: AdherenceMetrics 7d/30d formula and todaySummary match DailyDosePlanner', () {
    final now = DateTime(2026, 12, 19, 12, 0);
    final rem = MedicationReminder(
      id: 'remA',
      patientId: 'p1',
      medicationId: 'm1',
      medicineName: 'Concor 5 mg',
      dosage: '5 mg',
      scheduledTimes: const ['08:00', '20:00'],
      isEnabled: true,
    );
    final logs = [
      // Today: 1 taken, 1 still pending (so today is 1/2)
      DoseLog(
        id: 'slot_remA_20261219_0800',
        patientId: 'p1',
        medicationId: 'm1',
        reminderId: 'remA',
        medicineName: 'Concor 5 mg',
        scheduledAt: DateTime(2026, 12, 19, 8, 0),
        takenAt: DateTime(2026, 12, 19, 8, 2),
        status: DoseStatus.taken,
        notes: '08:00',
      ),
      // 3 days ago: 1 missed, 1 taken
      DoseLog(
        id: 'l2',
        patientId: 'p1',
        medicationId: 'm1',
        reminderId: 'remA',
        medicineName: 'Concor 5 mg',
        scheduledAt: now.subtract(const Duration(days: 3)),
        status: DoseStatus.missed,
      ),
      DoseLog(
        id: 'l3',
        patientId: 'p1',
        medicationId: 'm1',
        reminderId: 'remA',
        medicineName: 'Concor 5 mg',
        scheduledAt: now.subtract(const Duration(days: 3, hours: 1)),
        status: DoseStatus.taken,
      ),
      // 20 days ago: 1 skipped
      DoseLog(
        id: 'l4',
        patientId: 'p1',
        medicationId: 'm1',
        reminderId: 'remA',
        medicineName: 'Concor 5 mg',
        scheduledAt: now.subtract(const Duration(days: 20)),
        status: DoseStatus.skipped,
      ),
    ];

    final metrics = AdherenceMetrics.compute(
      reminders: [rem],
      logs: logs,
      now: now,
    );
    final directToday = DailyDosePlanner.buildTodaySchedule(
      reminders: [rem],
      logs: logs,
      now: now,
    );

    // 7d: 2 taken, 1 missed => 2/3 = 66.7%
    expect(metrics.adherence7d, closeTo(66.666, 0.1));
    expect(metrics.missed7d, 1);
    // 30d: 2 taken, 1 missed, 1 skipped => 2/4 = 50%
    expect(metrics.adherence30d, closeTo(50.0, 0.1));
    expect(metrics.todaySummary.takenCount, directToday.takenCount);
    expect(metrics.todaySummary.totalCount, directToday.totalCount);
  });

  test('Saved History: AiConversation, SavedInteraction, SavedPrescription (metadata only)', () {
    final now = DateTime.utc(2026, 12, 19, 12, 0);
    final conv = AiConversation(
      id: 'c1',
      title: AiConversation.autoTitleFromText('  What are the side effects of Augmentin in adults?  '),
      createdAt: now,
      updatedAt: now,
      messageCount: 2,
      lastMessagePreview: 'Common side effects include...',
    );
    final convRt = AiConversation.fromMap(conv.toMap(), 'c1');
    expect(convRt.title, startsWith('What are the side effects'));
    expect(convRt.messageCount, 2);

    final inter = SavedInteraction(
      id: 'i1',
      medicines: const ['Warfarin', 'Aspirin'],
      severity: InteractionSeverity.severe,
      description: 'Major bleeding risk.',
      sideEffectsMedA: const ['Bruising'],
      sideEffectsMedB: const ['GI upset'],
      combinedSideEffects: const ['Severe internal bleeding'],
      warnings: const ['Avoid without physician oversight'],
      recommendation: 'Contact your doctor immediately.',
      whenToSeekHelp: 'Black stools or unusual bleeding.',
      provider: 'groq',
      model: 'openai/gpt-oss-120b',
      createdAt: now,
    );
    final interRt = SavedInteraction.fromMap(inter.toMap(), 'i1');
    expect(interRt.title, 'Warfarin + Aspirin');
    expect(interRt.combinedSideEffects, contains('Severe internal bleeding'));
    expect(interRt.provider, 'groq');

    final rx = SavedPrescription(
      id: 'r1',
      localImageName: 'rx_01.jpg',
      rawText: 'Augmentin 1g BID',
      items: const ['Augmentin 1g BID'],
      notes: 'Verified draft',
      isDraft: false,
      verifiedByPharmacist: true,
      verifiedByName: 'Dr. Pharma',
      createdAt: now,
    );
    final rxMap = rx.toMap();
    expect(rxMap.containsKey('imageBase64'), isFalse);
    expect(rxMap.containsKey('imageUrl'), isFalse);
    final rxRt = SavedPrescription.fromMap(rxMap, 'r1');
    expect(rxRt.verifiedByPharmacist, isTrue);
    expect(rxRt.items, contains('Augmentin 1g BID'));
  });

  testWidgets('PharmaResultBox renders at 360px EN & AR without overflow', (tester) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: AppTheme.dark(const Locale('ar')),
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(12),
            child: PharmaResultBox(
              title: 'Warfarin + Aspirin',
              markdownBody: '### ماذا يحدث معًا؟\n\n* **خطر نزيف شديد** عند الجمع بين الدواءين.',
              providerBadge: 'Groq',
              isSaved: true,
              onSave: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Groq'), findsOneWidget);
    expect(find.text('محفوظ'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('ReminderReliabilityStatus parses live Android state and flags missing/downgraded steps', () {
    final missing = ReminderReliabilityStatus.fromMap({
      'notificationsEnabled': false,
      'exactAlarmsAllowed': false,
      'batteryUnrestricted': false,
      'channelExists': true,
      'alarmChannelImportance': 2,
      'alarmChannelHealthy': false,
      'manufacturer': 'infinix',
      'brand': 'infinix',
      'sdkInt': 36,
    });
    expect(missing.isAllCoreGreen, isFalse);
    expect(missing.isChannelDowngraded, isTrue);
    expect(missing.isTranssion, isTrue);
    expect(missing.hasOemAutoStartRestrictions, isTrue);
    expect(missing.missingCoreSteps, [
      ReliabilityStep.notifications,
      ReliabilityStep.exactAlarms,
      ReliabilityStep.battery,
      ReliabilityStep.alarmChannel,
    ]);
    expect(missing.oemManualSteps(isArabic: true), contains('Phone Master'));
    expect(missing.oemManualSteps(isArabic: false), contains('Phone Master'));

    final partial = ReminderReliabilityStatus.fromMap({
      'notificationsEnabled': true,
      'exactAlarmsAllowed': true,
      'batteryUnrestricted': false,
      'channelExists': true,
      'alarmChannelImportance': 4,
      'alarmChannelHealthy': true,
      'manufacturer': 'infinix',
      'brand': 'infinix',
      'sdkInt': 36,
    });
    expect(partial.isAllCoreGreen, isFalse);
    expect(partial.missingCoreSteps, [ReliabilityStep.battery]);

    final allGreen = ReminderReliabilityStatus.fromMap({
      'notificationsEnabled': true,
      'exactAlarmsAllowed': true,
      'batteryUnrestricted': true,
      'channelExists': true,
      'alarmChannelImportance': 4,
      'alarmChannelHealthy': true,
      'manufacturer': 'infinix',
      'brand': 'infinix',
      'sdkInt': 36,
    });
    expect(allGreen.isAllCoreGreen, isTrue);
    expect(allGreen.missingCoreSteps, isEmpty);
  });

  testWidgets('ReminderReliabilityCard renders missing and all-green states at 360px EN & AR without overflow', (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const restrictedStatus = ReminderReliabilityStatus(
      notificationsEnabled: true,
      exactAlarmsAllowed: true,
      batteryUnrestricted: false,
      alarmChannelHealthy: true,
      manufacturer: 'infinix',
      brand: 'infinix',
      sdkInt: 36,
    );

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: AppTheme.light(const Locale('ar')),
        home: const Scaffold(
          body: SingleChildScrollView(
            padding: EdgeInsets.all(12),
            child: ReminderReliabilityCard(initialStatus: restrictedStatus),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('فعّل التنبيهات بالكامل'), findsOneWidget);
    expect(find.text('مقيّدة'), findsOneWidget);
    expect(tester.takeException(), isNull);

    const allGreenStatus = ReminderReliabilityStatus(
      notificationsEnabled: true,
      exactAlarmsAllowed: true,
      batteryUnrestricted: true,
      alarmChannelHealthy: true,
      manufacturer: 'infinix',
      brand: 'infinix',
      sdkInt: 36,
    );

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: AppTheme.dark(const Locale('en')),
        home: const Scaffold(
          body: SingleChildScrollView(
            padding: EdgeInsets.all(12),
            child: ReminderReliabilityCard(initialStatus: allGreenStatus),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('All set — your medication alarms are ready.'), findsOneWidget);
    expect(find.text('Test reminder in 1 minute'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ReminderFormSheet dropdown has zero overflow at 360px AR RTL with long Apidone dosage', (tester) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final meds = [
      const PatientMedication(
        id: 'm1',
        patientId: 'p1',
        medicineName: 'Apidone',
        dosage: '0.5 mg / 2 mg per 5 mL Oral Syrup',
        frequency: 'Twice daily',
      ),
      const PatientMedication(
        id: 'm2',
        patientId: 'p1',
        medicineName: 'Crestor',
        dosage: '20 mg Film-coated Tablet',
        frequency: 'Twice daily',
      ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: AppTheme.light(const Locale('ar')),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => showReminderFormSheet(
                  context,
                  patientId: 'p1',
                  medications: meds,
                  initialMedication: meds.first,
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Apidone'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Bottom safe-area insets: floating nav clears 3-button (48px) and gesture (16px) insets in AR & EN', (tester) async {
    tester.view.physicalSize = const Size(360, 760);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    for (final caseData in [
      (locale: const Locale('ar'), inset: 48.0),
      (locale: const Locale('en'), inset: 48.0),
      (locale: const Locale('ar'), inset: 16.0),
      (locale: const Locale('en'), inset: 16.0),
    ]) {
      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(
            size: const Size(360, 760),
            viewPadding: EdgeInsets.only(bottom: caseData.inset),
            padding: EdgeInsets.only(bottom: caseData.inset),
          ),
          child: MaterialApp(
            locale: caseData.locale,
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            theme: AppTheme.light(caseData.locale),
            home: Builder(
              builder: (ctx) {
                final expectedNavClearance = 76.0 + 12.0 + caseData.inset + 16.0;
                expect(
                  AppSpacing.bottomNavClearance(ctx),
                  closeTo(expectedNavClearance, 0.01),
                );
                expect(
                  AppSpacing.sheetBottomPadding(ctx, extra: 16.0),
                  closeTo(caseData.inset + 16.0, 0.01),
                );
                expect(
                  AppSpacing.chatComposerBottomPadding(ctx, extra: 8.0),
                  closeTo(76.0 + 12.0 + caseData.inset + 8.0, 0.01),
                );
                return Scaffold(
                  extendBody: true,
                  bottomNavigationBar: PharmaFloatingNavBar(
                    currentIndex: 2,
                    onTap: (_) {},
                    items: const [
                      PharmaNavItem(icon: Icons.home_outlined, activeIcon: Icons.home_rounded, label: 'Home'),
                      PharmaNavItem(icon: Icons.medication_outlined, activeIcon: Icons.medication_rounded, label: 'Meds'),
                      PharmaNavItem(icon: Icons.auto_awesome_outlined, activeIcon: Icons.auto_awesome_rounded, label: 'AI'),
                      PharmaNavItem(icon: Icons.alarm_outlined, activeIcon: Icons.alarm_rounded, label: 'Time'),
                      PharmaNavItem(icon: Icons.person_outline_rounded, activeIcon: Icons.person_rounded, label: 'Me'),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // The nav bar card itself (Container inside ClipRRect) must sit ABOVE the OS inset!
      final navCardRect = tester.getRect(find.byType(ClipRRect).first);
      final systemTopY = 760.0 - caseData.inset;
      expect(
        navCardRect.bottom,
        lessThanOrEqualTo(systemTopY - AppSpacing.floatingNavBottomMargin + 0.5),
      );
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('Sheet bottom padding respects keyboard without double-counting OS inset', (tester) async {
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(
          size: Size(360, 760),
          viewPadding: EdgeInsets.only(bottom: 48),
          viewInsets: EdgeInsets.only(bottom: 280),
        ),
        child: MaterialApp(
          home: Builder(
            builder: (ctx) {
              // Keyboard (280) + extra (16) = 296 (NOT 280 + 48 + 16 = 344!)
              expect(
                AppSpacing.sheetBottomPadding(ctx, extra: 16),
                closeTo(296, 0.01),
              );
              // Chat composer: keyboard (280) + extra (8) = 288
              expect(
                AppSpacing.chatComposerBottomPadding(ctx, extra: 8),
                closeTo(288, 0.01),
              );
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  });

  test('QR linking: encode/decode round-trip, strict malformed rejection, and bare code fallback', () {
    final code = InviteCode.generateCode();
    final encoded = InviteCode.encodeQrPayload(code);
    expect(encoded, 'pharmaai://invite/$code');
    expect(encoded.contains('?'), isFalse);
    expect(encoded.contains('token'), isFalse);

    // Round-trip
    expect(InviteCode.parseQrPayload(encoded), code);
    expect(InviteCode.parseQrPayload('  $encoded  '), code);
    // Bare manual code still supported (case-insensitive)
    expect(InviteCode.parseQrPayload(code.toLowerCase()), code);

    // Strictly reject malformed / unsafe payloads
    expect(InviteCode.parseQrPayload(null), isNull);
    expect(InviteCode.parseQrPayload(''), isNull);
    expect(InviteCode.parseQrPayload('https://evil.com/invite/$code'), isNull);
    expect(InviteCode.parseQrPayload('pharmaai://other/$code'), isNull);
    expect(InviteCode.parseQrPayload('pharmaai://invite/$code?email=a@b.com'), isNull);
    expect(InviteCode.parseQrPayload('pharmaai://invite/$code/extra'), isNull);
    expect(InviteCode.parseQrPayload('pharmaai://invite/SHORT'), isNull);
    expect(InviteCode.parseQrPayload('pharmaai://invite/ABCD1230'), isNull); // 0 & 1 forbidden
    expect(InviteCode.parseQrPayload('{"code":"$code"}'), isNull);
  });

  testWidgets('AppBanner renders all 4 alert types in Light and Dark mode without overflow', (tester) async {
    for (final brightness in [Brightness.light, Brightness.dark]) {
      final theme = brightness == Brightness.dark
          ? AppTheme.dark(const Locale('ar'))
          : AppTheme.light(const Locale('en'));
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(
            body: ListView(
              padding: const EdgeInsets.all(16),
              children: const [
                AppBanner(type: AppAlertType.info, title: 'Info', message: 'Informational message.'),
                SizedBox(height: 8),
                AppBanner(type: AppAlertType.success, title: 'Success', message: 'Saved successfully.'),
                SizedBox(height: 8),
                AppBanner(type: AppAlertType.warning, title: 'Warning', message: 'Please review carefully.'),
                SizedBox(height: 8),
                AppBanner(type: AppAlertType.error, title: 'Error', message: 'Something went wrong.'),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(AppBanner), findsNWidgets(4));
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('AppSnackBar renders as top swipeable toast and never blocks taps after swipe dismiss', (tester) async {
    var underlyingTapped = false;
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(
          size: Size(360, 760),
          viewPadding: EdgeInsets.only(top: 24, bottom: 48),
        ),
        child: MaterialApp(
          home: Scaffold(
            body: Center(
              child: Builder(
                builder: (ctx) => Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ElevatedButton(
                      onPressed: () {
                        AppSnackBar.show(
                          ctx,
                          type: AppAlertType.success,
                          message: 'Saved cleanly',
                          duration: const Duration(seconds: 5),
                        );
                      },
                      child: const Text('Trigger'),
                    ),
                    ElevatedButton(
                      onPressed: () => underlyingTapped = true,
                      child: const Text('TapMe'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Trigger'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final toastFinder = find.text('Saved cleanly');
    expect(toastFinder, findsOneWidget);
    // Must appear at the TOP (y < 200), never at the bottom.
    expect(tester.getTopLeft(toastFinder).dy, lessThan(200));

    // Swipe up to dismiss
    await tester.fling(toastFinder, const Offset(0, -300), 1000);
    await tester.pumpAndSettle();
    expect(find.text('Saved cleanly'), findsNothing);

    await tester.tap(find.text('TapMe'));
    expect(underlyingTapped, isTrue);
    expect(tester.takeException(), isNull);
  });

  test('Firestore error localization maps resource-exhausted, permission-denied, and timeout in EN and AR', () {
    final en = AppLocalizations(const Locale('en'));
    final ar = AppLocalizations(const Locale('ar'));

    expect(
      localizedFirestoreError('[cloud_firestore/resource-exhausted] Quota exceeded', en),
      en.get('firestoreQuotaError'),
    );
    expect(
      localizedFirestoreError('[cloud_firestore/resource-exhausted] Quota exceeded', ar),
      ar.get('firestoreQuotaError'),
    );
    expect(
      localizedFirestoreError('[cloud_firestore/permission-denied] Missing permissions', en),
      en.get('firestorePermissionError'),
    );
    expect(
      localizedFirestoreError('TimeoutException after 0:00:12: Future not completed', ar),
      ar.get('networkError'),
    );
  });

  testWidgets('Quota guardrail deduplicates repeated resource-exhausted toasts cleanly', (tester) async {
    AppQuotaGuard.resetForTest();
    final en = AppLocalizations(const Locale('en'));

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(
          size: Size(360, 760),
          viewPadding: EdgeInsets.only(top: 24, bottom: 48),
        ),
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () {
                  // Trigger two quota failures rapidly; guardrail must emit once.
                  showFirestoreErrorToast(
                    ctx,
                    '[cloud_firestore/resource-exhausted] Quota exceeded',
                    en,
                  );
                  showFirestoreErrorToast(
                    ctx,
                    '[cloud_firestore/resource-exhausted] Quota exceeded',
                    en,
                  );
                },
                child: const Text('TriggerQuota'),
              ),
            ),
          ),
        ),
      ),
    );

    expect(AppQuotaGuard.isWriteQuotaActive, isFalse);
    await tester.tap(find.text('TriggerQuota'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(AppQuotaGuard.isWriteQuotaActive, isTrue);
    expect(find.text(en.get('firestoreQuotaError')), findsOneWidget);

    AppSnackBar.dismissCurrent();
    await tester.pumpAndSettle();
    AppQuotaGuard.recordSuccess();
    expect(AppQuotaGuard.isWriteQuotaActive, isFalse);
    expect(tester.takeException(), isNull);
  });

  test('OfflineOutboxService: FIFO ordering, persistence across restart, idempotency, conflict rules, quota backoff, and failed marking', () async {
    final storage = MemoryOutboxStorageAdapter();
    final outbox1 = OfflineOutboxService(storage: storage);
    await outbox1.initForUser('u1');

    // Enqueue med upsert + edit same docId -> coalesces (idempotent, count stays 1).
    await outbox1.enqueue(
      id: 'med_m1',
      type: OutboxOpType.upsertMedication,
      docId: 'm1',
      payload: {'patientId': 'u1', 'medicineName': 'Panadol'},
    );
    await outbox1.enqueue(
      id: 'med_m1',
      type: OutboxOpType.upsertMedication,
      docId: 'm1',
      payload: {'patientId': 'u1', 'medicineName': 'Panadol Extra'},
    );
    expect(outbox1.pendingCount, 1);

    // Conflict rule: delete wins over pending edit.
    await outbox1.enqueue(
      id: 'med_m2',
      type: OutboxOpType.upsertMedication,
      docId: 'm2',
      payload: {'patientId': 'u1', 'medicineName': 'Brufen'},
    );
    await outbox1.enqueue(
      id: 'delmed_m2',
      type: OutboxOpType.deleteMedication,
      docId: 'm2',
      payload: const {},
    );
    expect(outbox1.isMedicationDeleted('m2'), isTrue);
    expect(
      outbox1.items.any((e) => e.type == OutboxOpType.upsertMedication && e.docId == 'm2'),
      isFalse,
    );

    // Simulate app restart with a fresh OfflineOutboxService reading durable storage.
    final outbox2 = OfflineOutboxService(storage: storage);
    await outbox2.initForUser('u1');
    expect(outbox2.pendingCount, 2);
    expect(outbox2.isMedicationDeleted('m2'), isTrue);

    // Simulated quota exhaustion stops upload loop and sets quota pause.
    final attemptedOrder = <String>[];
    outbox2.attachUploader((item) async {
      attemptedOrder.add(item.docId);
      if (attemptedOrder.length == 2) {
        throw Exception('[cloud_firestore/resource-exhausted] Quota exceeded.');
      }
    });
    final quotaRes = await outbox2.processQueue();
    expect(quotaRes.synced, 1);
    expect(quotaRes.hitQuota, isTrue);
    expect(outbox2.hasQuotaPause, isTrue);
    expect(outbox2.pendingCount, 1);
    // Subsequent non-forced call respects backoff without hammering server.
    final skipped = await outbox2.processQueue();
    expect(skipped.hitQuota, isTrue);
    expect(attemptedOrder.length, 2);

    // Rules rejection marks item failed and stops retrying forever.
    outbox2.attachUploader((item) async {
      throw Exception('[cloud_firestore/permission-denied] Missing permissions');
    });
    final rulesRes = await outbox2.processQueue(force: true);
    expect(rulesRes.synced, 0);
    expect(outbox2.failedCount, 1);
    expect(outbox2.pendingCount, 0);
  });

  test('CareMessage tick transitions and delete/tombstone persistence', () async {
    final storage = MemoryOutboxStorageAdapter();
    final outbox = OfflineOutboxService(storage: storage);
    await outbox.initForUser('pt1');

    final t1 = DateTime(2026, 12, 26, 10, 0);
    final t2 = DateTime(2026, 12, 26, 10, 5);
    final t3 = DateTime(2026, 12, 26, 10, 10);
    final msg = CareMessage(
      id: 'cmsg_1',
      threadId: 'ph1_pt1',
      senderId: 'pt1',
      senderRole: 'patient',
      senderName: 'Patient',
      text: 'Hello doctor',
      createdAt: t2,
    );

    expect(
      msg.tickState(
        isPendingInOutbox: true,
        isFailedInOutbox: false,
        isSenderPharmacist: false,
      ),
      CareMessageTickState.pending,
    );
    expect(
      msg.tickState(
        isPendingInOutbox: false,
        isFailedInOutbox: true,
        isSenderPharmacist: false,
      ),
      CareMessageTickState.failed,
    );
    expect(
      msg.tickState(
        isPendingInOutbox: false,
        isFailedInOutbox: false,
        thread: CareThread(
          id: 'ph1_pt1',
          pharmacistId: 'ph1',
          patientId: 'pt1',
          lastDeliveredToPharmacistAt: t1,
        ),
        isSenderPharmacist: false,
      ),
      CareMessageTickState.sent,
    );
    expect(
      msg.tickState(
        isPendingInOutbox: false,
        isFailedInOutbox: false,
        thread: CareThread(
          id: 'ph1_pt1',
          pharmacistId: 'ph1',
          patientId: 'pt1',
          lastDeliveredToPharmacistAt: t3,
        ),
        isSenderPharmacist: false,
      ),
      CareMessageTickState.delivered,
    );
    expect(
      msg.tickState(
        isPendingInOutbox: false,
        isFailedInOutbox: false,
        thread: CareThread(
          id: 'ph1_pt1',
          pharmacistId: 'ph1',
          patientId: 'pt1',
          lastDeliveredToPharmacistAt: t3,
          lastReadByPharmacistAt: t3,
        ),
        isSenderPharmacist: false,
      ),
      CareMessageTickState.read,
    );

    // Delete-for-me & clear-chat tombstones survive restart.
    await outbox.hideCareMessageLocally('cmsg_1');
    await outbox.clearCareThreadLocally('ph1_pt1', t2);
    final restarted = OfflineOutboxService(storage: storage);
    await restarted.initForUser('pt1');
    expect(restarted.isCareMessageHidden('ph1_pt1', 'cmsg_1', t2), isTrue);
    expect(restarted.isCareMessageHidden('ph1_pt1', 'older', t1), isTrue);
    expect(restarted.isCareMessageHidden('ph1_pt1', 'newer', t3), isFalse);
  });

  test('AdherenceMetrics seeded dataset: excludes future doses, deduplicates duplicate logs, counts missed due doses identically', () {
    // Reference Cairo time: 2026-12-26 14:00
    final now = DateTime(2026, 12, 26, 14, 0);
    // 1 reminder created 5 days ago with 2 daily slots (08:00, 20:00):
    // Days Dec 22..25 (4 days * 2 = 8 due slots) + Dec 26 08:00 (1 due) = 9 due slots
    // + 1 extra reminder created Dec 26 10:00 (1 due) -> 10 due doses total.
    // Dec 26 20:00 (and 4 more future slots on another reminder) = 5 future doses excluded!
    final remA = MedicationReminder(
      id: 'rA',
      patientId: 'p1',
      medicationId: 'm1',
      medicineName: 'Jalte',
      dosage: '80 mg',
      scheduledTimes: const ['08:00', '20:00'],
      isEnabled: true,
      createdAt: DateTime(2026, 12, 22, 6, 0),
    );
    final remB = MedicationReminder(
      id: 'rB',
      patientId: 'p1',
      medicationId: 'm2',
      medicineName: 'Abilify',
      dosage: '10 mg',
      scheduledTimes: const ['10:00', '21:00', '22:00', '23:00', '23:30'],
      isEnabled: true,
      createdAt: DateTime(2026, 12, 26, 6, 0),
    );

    final logs = <DoseLog>[
      // 8 taken (Dec 22-25 08:00 & 20:00 = 8 due slots):
      for (final day in [22, 23, 24, 25]) ...[
        DoseLog(
          id: 'l_${day}_08',
          patientId: 'p1',
          medicationId: 'm1',
          reminderId: 'rA',
          medicineName: 'Jalte',
          scheduledAt: DateTime(2026, 12, day, 8, 0),
          takenAt: DateTime(2026, 12, day, 8, 5),
          status: DoseStatus.taken,
          notes: '08:00',
        ),
        DoseLog(
          id: 'l_${day}_20',
          patientId: 'p1',
          medicationId: 'm1',
          reminderId: 'rA',
          medicineName: 'Jalte',
          scheduledAt: DateTime(2026, 12, day, 20, 0),
          takenAt: DateTime(2026, 12, day, 20, 5),
          status: DoseStatus.taken,
          notes: '20:00',
        ),
      ],
      // 2 duplicate logs for Dec 22 08:00 (must count ONCE, not inflate!):
      DoseLog(
        id: 'dup_1',
        patientId: 'p1',
        medicationId: 'm1',
        reminderId: 'rA',
        medicineName: 'Jalte',
        scheduledAt: DateTime(2026, 12, 22, 8, 0),
        takenAt: DateTime(2026, 12, 22, 8, 6),
        status: DoseStatus.taken,
        notes: '08:00',
      ),
      DoseLog(
        id: 'dup_2',
        patientId: 'p1',
        medicationId: 'm1',
        reminderId: 'rA',
        medicineName: 'Jalte',
        scheduledAt: DateTime(2026, 12, 22, 8, 0),
        status: DoseStatus.pending,
        notes: '08:00',
      ),
      // 1 skipped (Dec 26 08:00):
      DoseLog(
        id: 'l_26_08',
        patientId: 'p1',
        medicationId: 'm1',
        reminderId: 'rA',
        medicineName: 'Jalte',
        scheduledAt: DateTime(2026, 12, 26, 8, 0),
        status: DoseStatus.skipped,
        notes: '08:00',
      ),
      // Dec 26 10:00 (rB) is due and NOT logged -> counts as 1 missed!
    ];

    final metrics = AdherenceMetrics.compute(
      reminders: [remA, remB],
      logs: logs,
      now: now,
    );
    expect(metrics.taken7d, 8);
    expect(metrics.missed7d, 1);
    expect(metrics.adherence7d, closeTo(80.0, 0.01));
    expect(metrics.adherence30d, closeTo(80.0, 0.01));
    expect(metrics.todaySummary.takenCount, 0);
    expect(metrics.todaySummary.totalCount, 7);

    // Zero due doses -> null ("—"), never 100% or 0%.
    final emptyMetrics = AdherenceMetrics.compute(
      reminders: [
        MedicationReminder(
          id: 'future',
          patientId: 'p1',
          medicationId: 'm1',
          medicineName: 'FutureMed',
          dosage: '10 mg',
          scheduledTimes: const ['23:55'],
          isEnabled: true,
          createdAt: now,
        ),
      ],
      logs: const [],
      now: now,
    );
    expect(emptyMetrics.adherence7d, isNull);
    expect(emptyMetrics.missed7d, 0);
  });

  testWidgets('PharmacyPrescriptionLabel renders Rx stamp and 3 rows in AR/EN Light/Dark without overflow', (tester) async {
    for (final brightness in [Brightness.light, Brightness.dark]) {
      for (final isPsych in [true, false]) {
        final locale = brightness == Brightness.dark
            ? const Locale('ar')
            : const Locale('en');
        await tester.pumpWidget(
          MaterialApp(
            locale: locale,
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            theme: brightness == Brightness.dark
                ? AppTheme.dark(locale)
                : AppTheme.light(locale),
            home: Scaffold(
              body: Padding(
                padding: const EdgeInsets.all(16),
                child: PharmacyPrescriptionLabel(isPsychiatry: isPsych),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Rx'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    }
  });

  testWidgets('PharmaFloatingNavBar fits My Medications at 360px width without overflow', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: AppTheme.light(const Locale('en')),
        home: Scaffold(
          bottomNavigationBar: PharmaFloatingNavBar(
            currentIndex: 1,
            onTap: (_) {},
            items: const [
              PharmaNavItem(icon: Icons.home_outlined, activeIcon: Icons.home_rounded, label: 'Home'),
              PharmaNavItem(icon: Icons.medication_outlined, activeIcon: Icons.medication_rounded, label: 'My Medications'),
              PharmaNavItem(icon: Icons.auto_awesome_outlined, activeIcon: Icons.auto_awesome_rounded, label: 'AI'),
              PharmaNavItem(icon: Icons.calendar_today_outlined, activeIcon: Icons.calendar_today_rounded, label: 'Schedule'),
              PharmaNavItem(icon: Icons.person_outline, activeIcon: Icons.person_rounded, label: 'Profile'),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('My Medications'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('Patient vs Pharmacist tab localization and MedicineAiContext privacy', () {
    final en = AppLocalizations(const Locale('en'));
    final ar = AppLocalizations(const Locale('ar'));
    expect(en.tabMyMedications, 'My Medications');
    expect(ar.tabMyMedications, 'أدويتي');
    expect(en.tabMedicines, 'Medicines');
    expect(ar.tabMedicines, 'الأدوية');

    const ctx = MedicineAiContext(
      name: 'Abilify',
      genericName: 'Aripiprazole',
      strength: '10 mg',
      dosageForm: 'Tablet',
      category: 'Psychiatry',
      requiresPrescription: true,
      isPsychiatry: true,
    );
    final prompt = ctx.toPromptPrefix();
    expect(prompt, contains('Abilify'));
    expect(prompt, contains('Psychiatry'));
    expect(prompt.contains('@'), isFalse);
  });

  test('Regression Defect 1: Care message disk cache persists across restart and quota backoff is capped at 15m', () async {
    final storage = MemoryOutboxStorageAdapter();
    final outbox1 = OfflineOutboxService(storage: storage);
    await outbox1.initForUser('ph1');

    await outbox1.cacheCareMessages('ph1_pt1', [
      {
        'id': 'c1',
        'senderId': 'pt1',
        'senderRole': 'patient',
        'senderName': 'Mohamed',
        'text': 'Hello pharmacist',
        'createdAtIso': '2026-12-26T10:00:00.000Z',
        'deletedForEveryone': false,
      },
    ]);

    final restarted = OfflineOutboxService(storage: storage);
    await restarted.initForUser('ph1');
    expect(restarted.hasCachedCareMessagesFor('ph1_pt1'), isTrue);
    expect(restarted.cachedCareMessagesFor('ph1_pt1').first['text'], 'Hello pharmacist');

    final now = DateTime(2026, 12, 26, 16, 0);
    final nextRetry = OfflineOutboxService.nextQuotaResetOrBackoff(now);
    expect(nextRetry.difference(now) <= const Duration(minutes: 15), isTrue);
    expect(nextRetry.isAfter(now), isTrue);
  });

  test('Regression Defect 2: markSyncedExternally clears queue while keeping local overlay; markFailedExternally stops silent retries', () async {
    final storage = MemoryOutboxStorageAdapter();
    final outbox = OfflineOutboxService(storage: storage);
    await outbox.initForUser('pt1');

    await outbox.enqueue(
      id: 'med_test1',
      type: OutboxOpType.upsertMedication,
      docId: 'test1',
      payload: {'patientId': 'pt1', 'medicineName': 'QA Sync Med'},
    );
    expect(outbox.pendingCount, 1);

    await outbox.markSyncedExternally('med_test1');
    expect(outbox.pendingCount, 0);
    expect(outbox.localMedications['test1']?['medicineName'], 'QA Sync Med');

    await outbox.enqueue(
      id: 'med_test2',
      type: OutboxOpType.upsertMedication,
      docId: 'test2',
      payload: {'patientId': 'pt1', 'medicineName': 'Denied Med'},
    );
    await outbox.markFailedExternally('med_test2', 'permission-denied');
    expect(outbox.pendingCount, 0);
    expect(outbox.failedCount, 1);
  });

  test('Regression Defect 3: transient failure on alert does not block unrelated medication sync in outbox FIFO', () async {
    final storage = MemoryOutboxStorageAdapter();
    final outbox = OfflineOutboxService(storage: storage);
    await outbox.initForUser('ph1');

    await outbox.enqueue(
      id: 'alert_a1',
      type: OutboxOpType.sendPharmacistAlert,
      docId: 'a1',
      payload: {'userId': 'pt1', 'senderId': 'ph1', 'title': 'T', 'body': 'B'},
    );
    await outbox.enqueue(
      id: 'med_m9',
      type: OutboxOpType.upsertMedication,
      docId: 'm9',
      payload: {'patientId': 'ph1', 'medicineName': 'Unblocked Med'},
    );

    final attempted = <String>[];
    outbox.attachUploader((item) async {
      attempted.add(item.id);
      if (item.id == 'alert_a1') {
        throw Exception('network timeout');
      }
    });

    final res = await outbox.processQueue();
    expect(attempted, ['alert_a1', 'med_m9']);
    expect(res.synced, 1);
    expect(res.hitQuota, isFalse);
    expect(outbox.pendingCount, 1);
    expect(outbox.items.single.id, 'alert_a1');
  });

  test('Regression Defect 1: Medication delete tombstone survives restart and wins over upsert', () async {
    final storage = MemoryOutboxStorageAdapter();
    final outbox1 = OfflineOutboxService(storage: storage);
    await outbox1.initForUser('pt1');

    await outbox1.enqueue(
      id: 'med_qa_del',
      type: OutboxOpType.upsertMedication,
      docId: 'qa_del',
      payload: {'patientId': 'pt1', 'medicineName': 'QA-Del-Med'},
    );
    await outbox1.enqueue(
      id: 'delmed_qa_del',
      type: OutboxOpType.deleteMedication,
      docId: 'qa_del',
      payload: const {},
    );
    expect(outbox1.isMedicationDeleted('qa_del'), isTrue);
    expect(outbox1.localMedications.containsKey('qa_del'), isFalse);

    final restarted = OfflineOutboxService(storage: storage);
    await restarted.initForUser('pt1');
    expect(restarted.isMedicationDeleted('qa_del'), isTrue);
    expect(restarted.pendingCount, 1);
    expect(restarted.items.single.type, OutboxOpType.deleteMedication);

    // Stale upsert arriving after delete must never resurrect the deleted medicine.
    await restarted.enqueue(
      id: 'med_qa_del_stale',
      type: OutboxOpType.upsertMedication,
      docId: 'qa_del',
      payload: {'patientId': 'pt1', 'medicineName': 'QA-Del-Med-Stale'},
    );
    expect(restarted.localMedications.containsKey('qa_del'), isFalse);
  });

  test('Regression Defect 2: Catalog and My Medications titles are distinct in EN and AR', () {
    final en = AppLocalizations(const Locale('en'));
    final ar = AppLocalizations(const Locale('ar'));
    expect(en.get('catalogTitle'), 'Medicine Catalog');
    expect(en.tabMyMedications, 'My Medications');
    expect(en.get('catalogTitle'), isNot(en.tabMyMedications));
    expect(ar.get('catalogTitle'), 'دليل الأدوية');
    expect(ar.tabMyMedications, 'أدويتي');
    expect(ar.get('catalogTitle'), isNot(ar.tabMyMedications));
  });

  test('Regression Feature 3: Notification delete and clear-all tombstones persist across restart', () async {
    final storage = MemoryOutboxStorageAdapter();
    final outbox1 = OfflineOutboxService(storage: storage);
    await outbox1.initForUser('pt1');

    await outbox1.enqueue(
      id: 'delnotif_n1',
      type: OutboxOpType.deleteNotification,
      docId: 'n1',
      payload: const {},
    );
    expect(outbox1.isNotificationDeleted('n1'), isTrue);

    await outbox1.enqueue(
      id: 'clearnotifs_pt1',
      type: OutboxOpType.clearNotifications,
      docId: 'pt1',
      payload: const {'ids': ['n1', 'n2', 'n3']},
    );
    expect(outbox1.isNotificationDeleted('n2'), isTrue);
    expect(outbox1.isNotificationDeleted('n3'), isTrue);
    // Single delete coalesced into clear-all.
    expect(
      outbox1.items.where((e) => e.type == OutboxOpType.deleteNotification),
      isEmpty,
    );

    final restarted = OfflineOutboxService(storage: storage);
    await restarted.initForUser('pt1');
    expect(restarted.isNotificationDeleted('n1'), isTrue);
    expect(restarted.isNotificationDeleted('n2'), isTrue);
    expect(restarted.isNotificationDeleted('n3'), isTrue);
  });

  test('Regression Feature 4: Reminder delete tombstone persists across restart and beats pending upsert', () async {
    final storage = MemoryOutboxStorageAdapter();
    final outbox1 = OfflineOutboxService(storage: storage);
    await outbox1.initForUser('pt1');

    await outbox1.enqueue(
      id: 'rem_r1',
      type: OutboxOpType.upsertReminder,
      docId: 'r1',
      payload: {'patientId': 'pt1', 'medicineName': 'TestMed', 'scheduledTimes': ['12:00']},
    );
    await outbox1.enqueue(
      id: 'delrem_r1',
      type: OutboxOpType.deleteReminder,
      docId: 'r1',
      payload: const {},
    );
    expect(outbox1.isReminderDeleted('r1'), isTrue);
    expect(outbox1.localReminders.containsKey('r1'), isFalse);

    final restarted = OfflineOutboxService(storage: storage);
    await restarted.initForUser('pt1');
    expect(restarted.isReminderDeleted('r1'), isTrue);
    expect(restarted.pendingCount, 1);
    expect(restarted.items.single.type, OutboxOpType.deleteReminder);
  });

  test('Regression: Offline create+delete cancels pending create without server delete permission-denied', () async {
    final storage = MemoryOutboxStorageAdapter();
    final outbox = OfflineOutboxService(storage: storage);
    await outbox.initForUser('pt1');

    // Brand-new reminder created offline, then deleted offline before syncing.
    await outbox.enqueue(
      id: 'rem_r_new',
      type: OutboxOpType.upsertReminder,
      docId: 'r_new',
      payload: {'patientId': 'pt1', 'medicineName': 'OfflineMed', 'scheduledTimes': ['18:53']},
      isNew: true,
    );
    await outbox.enqueue(
      id: 'delrem_r_new',
      type: OutboxOpType.deleteReminder,
      docId: 'r_new',
      payload: const {},
    );
    expect(outbox.pendingCount, 0);
    expect(outbox.failedCount, 0);
    expect(outbox.isReminderDeleted('r_new'), isTrue);

    // Same for brand-new medication created & deleted offline.
    await outbox.enqueue(
      id: 'med_m_new',
      type: OutboxOpType.upsertMedication,
      docId: 'm_new',
      payload: {'patientId': 'pt1', 'medicineName': 'OfflineMed'},
      isNew: true,
    );
    await outbox.enqueue(
      id: 'delmed_m_new',
      type: OutboxOpType.deleteMedication,
      docId: 'm_new',
      payload: const {},
    );
    expect(outbox.pendingCount, 0);
    expect(outbox.failedCount, 0);
    expect(outbox.isMedicationDeleted('m_new'), isTrue);

    // Already-synced reminder deleted offline MUST still enqueue server delete.
    await outbox.enqueue(
      id: 'rem_r_old',
      type: OutboxOpType.upsertReminder,
      docId: 'r_old',
      payload: {'patientId': 'pt1', 'medicineName': 'SyncedMed', 'scheduledTimes': ['08:00']},
      isNew: true,
    );
    await outbox.markSyncedExternally('rem_r_old');
    await outbox.enqueue(
      id: 'delrem_r_old',
      type: OutboxOpType.deleteReminder,
      docId: 'r_old',
      payload: const {},
    );
    expect(outbox.pendingCount, 1);
    expect(outbox.items.single.type, OutboxOpType.deleteReminder);
    expect(outbox.items.single.docId, 'r_old');
  });

  test('Regression Resurrection: deleteMedication enqueued while deleteReminder is syncing MUST still upload', () async {
    final storage = MemoryOutboxStorageAdapter();
    final outbox = OfflineOutboxService(storage: storage);
    await outbox.initForUser('pt1');

    final uploaded = <String>[];
    final remGate = Completer<void>();
    outbox.attachUploader((item) async {
      uploaded.add('${item.type.name}:${item.docId}');
      if (item.type == OutboxOpType.deleteReminder) {
        await remGate.future;
      }
    });

    // Simulate my_medications_screen.dart deleting linked reminder then medicine.
    await outbox.enqueue(
      id: 'delrem_r1',
      type: OutboxOpType.deleteReminder,
      docId: 'r1',
      payload: const {},
    );
    final firstDrain = outbox.processQueue();
    await Future<void>.delayed(Duration.zero);

    // While delrem_r1 is actively in flight (_syncing == true), delete medication.
    await outbox.enqueue(
      id: 'delmed_m1',
      type: OutboxOpType.deleteMedication,
      docId: 'm1',
      payload: const {},
    );
    // Previously this silently returned because _syncing == true!
    unawaited(outbox.processQueue());

    remGate.complete();
    await firstDrain;

    expect(uploaded, contains('deleteReminder:r1'));
    expect(uploaded, contains('deleteMedication:m1'));
    expect(outbox.pendingCount, 0);
    expect(outbox.isMedicationDeleted('m1'), isTrue);

    // Verify durable tombstone survives simulated cold restart.
    final restarted = OfflineOutboxService(storage: storage);
    await restarted.initForUser('pt1');
    expect(restarted.isMedicationDeleted('m1'), isTrue);
    expect(restarted.isReminderDeleted('r1'), isTrue);
    expect(restarted.pendingCount, 0);
  });

  test('Regression QA-C4-OFF: offline delete after upsert dispatched to SDK MUST enqueue delete', () async {
    final storage = MemoryOutboxStorageAdapter();
    final outbox = OfflineOutboxService(storage: storage);
    await outbox.initForUser('pt1');

    final sdkGate = Completer<void>();
    final dispatched = <String>[];
    outbox.attachUploader((item) async {
      dispatched.add('${item.type.name}:${item.docId}');
      if (item.type == OutboxOpType.upsertMedication) {
        await sdkGate.future; // Simulates offline Firestore .set() sitting in SQLite queue.
      }
    });

    await outbox.enqueue(
      id: 'med_off1',
      type: OutboxOpType.upsertMedication,
      docId: 'off1',
      payload: {'patientId': 'pt1', 'medicineName': 'QA-C4-OFF'},
      isNew: true,
    );
    final drain = outbox.processQueue();
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);

    // User deletes QA-C4-OFF while offline .set() is already dispatched to SDK.
    await outbox.enqueue(
      id: 'delmed_off1',
      type: OutboxOpType.deleteMedication,
      docId: 'off1',
      payload: const {},
    );
    unawaited(outbox.processQueue());

    sdkGate.complete();
    await drain;

    // Delete MUST follow upsert so Firestore applies set -> delete (no resurrection!).
    expect(dispatched, contains('upsertMedication:off1'));
    expect(dispatched, contains('deleteMedication:off1'));
    expect(outbox.isMedicationDeleted('off1'), isTrue);

    final restarted = OfflineOutboxService(storage: storage);
    await restarted.initForUser('pt1');
    expect(restarted.isMedicationDeleted('off1'), isTrue);
  });
}
