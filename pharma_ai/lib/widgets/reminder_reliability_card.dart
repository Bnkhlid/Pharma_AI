import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/core.dart';
import '../services/local_notification_service.dart';
import '../services/reminder_reliability_service.dart';
import 'alerts/alerts.dart';
import 'pharma_buttons.dart';
import 'pharma_glass.dart';

/// Shows a dismissible, non-blocking prompt right after saving a reminder
/// if any required Android alarm setting is still missing.
Future<void> showReminderReliabilityPromptSheet(BuildContext context) {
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
    builder: (ctx) => SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ReminderReliabilityCard(
              compactHeader: true,
              onDismiss: () => Navigator.of(ctx).pop(),
            ),
            const SizedBox(height: AppSpacing.xs),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(
                AppLocalizations.of(ctx).isArabic ? 'لاحقًا' : 'Later',
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Prominent one-tap card that shows live Android alarm reliability status
/// (green/amber) and guides the user through only missing steps in sequence.
class ReminderReliabilityCard extends StatefulWidget {
  const ReminderReliabilityCard({
    super.key,
    this.initialStatus,
    this.compactHeader = false,
    this.onDismiss,
  });

  /// Optional status injected by tests or callers that already queried the OS.
  final ReminderReliabilityStatus? initialStatus;
  final bool compactHeader;
  final VoidCallback? onDismiss;

  @override
  State<ReminderReliabilityCard> createState() =>
      _ReminderReliabilityCardState();
}

class _ReminderReliabilityCardState extends State<ReminderReliabilityCard>
    with WidgetsBindingObserver {
  ReminderReliabilityStatus? _status;
  bool _loading = true;
  bool _walkingSequence = false;
  bool _autoStartOpened = false;
  String? _oemFallbackNote;
  String? _stepHint;
  ReliabilityStep? _lastAttemptedStep;
  final Set<ReliabilityStep> _attemptedThisRun = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.initialStatus != null) {
      _status = widget.initialStatus;
      _loading = false;
    } else {
      _refreshStatus(ensureChannel: true);
    }
  }

  @override
  void didUpdateWidget(covariant ReminderReliabilityCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialStatus != null &&
        widget.initialStatus != oldWidget.initialStatus) {
      _status = widget.initialStatus;
      _loading = false;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && widget.initialStatus == null) {
      _onResumed();
    }
  }

  Future<void> _onResumed() async {
    await _refreshStatus(ensureChannel: false);
    if (!mounted) return;
    if (_walkingSequence) {
      // Automatically continue to the next still-missing step without repeating
      // the step the user just declined/visited during this sequence run.
      await _advanceGuidedSetup();
    }
  }

  Future<void> _refreshStatus({bool ensureChannel = false}) async {
    if (ensureChannel) {
      try {
        final localNotifs = context.read<LocalNotificationService>();
        await localNotifs.ensureAlarmChannel();
      } catch (_) {
        // Ignore if provider not mounted (e.g. isolated widget tests).
      }
    }
    final status = await ReminderReliabilityService.getStatus();
    if (!mounted) return;
    setState(() {
      _status = status;
      _loading = false;
    });
  }

  Future<void> _startGuidedSetup() async {
    _attemptedThisRun.clear();
    _oemFallbackNote = null;
    _stepHint = null;
    setState(() => _walkingSequence = true);
    await _advanceGuidedSetup();
  }

  Future<void> _advanceGuidedSetup() async {
    final s = _status;
    if (s == null || !s.supported) {
      setState(() => _walkingSequence = false);
      return;
    }

    final pending = s.missingCoreSteps
        .where((step) => !_attemptedThisRun.contains(step))
        .toList();

    if (pending.isEmpty) {
      setState(() {
        _walkingSequence = false;
        _lastAttemptedStep = null;
      });
      if (!s.isAllCoreGreen && mounted) {
        final isAr = AppLocalizations.of(context).isArabic;
        setState(() {
          _stepHint = isAr
              ? 'ما زالت بعض الإعدادات بحاجة للتفعيل. اضغط على أي بند أصفر لإعادة المحاولة.'
              : 'Some settings are still turned off. Tap any amber item to retry.';
        });
      }
      return;
    }

    final nextStep = pending.first;
    _attemptedThisRun.add(nextStep);
    _lastAttemptedStep = nextStep;
    await _openStep(nextStep, fromSequence: true);
  }

  Future<void> _openStep(
    ReliabilityStep step, {
    bool fromSequence = false,
  }) async {
    final isAr = AppLocalizations.of(context).isArabic;
    setState(() {
      _stepHint = null;
      _oemFallbackNote = null;
    });

    switch (step) {
      case ReliabilityStep.notifications:
        final localNotifs = _maybeLocalNotifs();
        final granted =
            localNotifs != null ? await localNotifs.requestNotificationPermission() : false;
        await _refreshStatus();
        if (!granted && mounted && (_status?.notificationsEnabled == false)) {
          // Permanently denied or dismissed -> open app notification settings.
          await ReminderReliabilityService.openNotificationSettings();
          return;
        }
        if (fromSequence && mounted) {
          await _advanceGuidedSetup();
        }
      case ReliabilityStep.exactAlarms:
        await ReminderReliabilityService.openExactAlarmSettings();
      case ReliabilityStep.battery:
        final proceed = await _confirmBatteryExplanation(isAr);
        if (!proceed) {
          if (mounted && fromSequence) {
            await _advanceGuidedSetup();
          }
          return;
        }
        await ReminderReliabilityService.requestBatteryExemption();
      case ReliabilityStep.alarmChannel:
        final localNotifs = _maybeLocalNotifs();
        if (localNotifs != null) {
          await localNotifs.ensureAlarmChannel();
        }
        await ReminderReliabilityService.openAlarmChannelSettings();
      case ReliabilityStep.autoStart:
        final result = await ReminderReliabilityService.openAutoStartSettings();
        if (!mounted) return;
        setState(() {
          _autoStartOpened = true;
          if (!result.openedOem) {
            _oemFallbackNote = _status?.oemManualSteps(isArabic: isAr);
          } else if (_status?.isTranssion == true) {
            _oemFallbackNote = _status?.oemManualSteps(isArabic: isAr);
          }
        });
    }
  }

  LocalNotificationService? _maybeLocalNotifs() {
    try {
      return context.read<LocalNotificationService>();
    } catch (_) {
      return null;
    }
  }

  Future<bool> _confirmBatteryExplanation(bool isAr) async {
    return AppDialog.confirm(
      context,
      type: AppAlertType.info,
      icon: Icons.battery_charging_full_rounded,
      title: isAr
          ? 'السماح بتشغيل منبّه الدواء في الخلفية'
          : 'Keep medication alarms on time',
      message: isAr
          ? 'Pharma AI تطبيق لتذكير الدواء. السماح بتجاوز تحسين البطارية يضمن رنين منبّه الجرعات في موعده حتى عند قفل الشاشة.'
          : 'Pharma AI is a medication reminder app. Allowing unrestricted battery use ensures your dose alarms ring on time even when the screen is off.',
      confirmLabel: isAr ? 'متابعة' : 'Continue',
      cancelLabel: isAr ? 'ليس الآن' : 'Not now',
    );
  }

  @override
  Widget build(BuildContext context) {
    final isAr = AppLocalizations.of(context).isArabic;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final status = _status;

    if (!_loading && (status == null || !status.supported)) {
      return const SizedBox.shrink();
    }

    final accent = isDark ? AppColors.darkAccent : AppColors.primary;
    final allCoreGreen = status?.isAllCoreGreen ?? false;
    final greenColor = AppColors.success;
    final amberColor = AppColors.warning;

    return PharmaGlassSurface(
      useBlur: false,
      borderRadius: AppSpacing.radiusCard,
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: (allCoreGreen ? greenColor : accent)
                      .withValues(alpha: 0.14),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  allCoreGreen
                      ? Icons.verified_rounded
                      : Icons.notifications_active_rounded,
                  color: allCoreGreen ? greenColor : accent,
                  size: 22,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isAr ? 'جاهزية منبّه الدواء' : 'Reminder reliability',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    Text(
                      allCoreGreen
                          ? (isAr
                              ? 'كل الإعدادات الأساسية جاهزة لرنّ المنبّه في موعده.'
                              : 'All core settings are ready so alarms ring on time.')
                          : (isAr
                              ? 'اضغط مرة واحدة لتفعيل الإعدادات الناقصة فقط.'
                              : 'Tap once to finish only the missing settings.'),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              if (!widget.compactHeader && widget.initialStatus == null)
                IconButton(
                  tooltip: isAr ? 'تحديث الحالة' : 'Refresh status',
                  onPressed: () => _refreshStatus(ensureChannel: true),
                  icon: const Icon(Icons.refresh_rounded, size: 20),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          if (_loading || status == null)
            const Center(
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: AppSpacing.md),
                child: CircularProgressIndicator(),
              ),
            )
          else ...[
            _StatusRow(
              label: isAr ? 'الإشعارات' : 'Notifications',
              description: isAr
                  ? 'لإظهار اسم الدواء وموعده على الشاشة.'
                  : 'Shows the medicine name and dose time on your screen.',
              ok: status.notificationsEnabled,
              okLabel: isAr ? 'مفعّل' : 'On',
              missingLabel: isAr ? 'مطلوب' : 'Needs setup',
              onTap: () => _openStep(ReliabilityStep.notifications),
            ),
            _StatusRow(
              label: isAr ? 'المنبّهات الدقيقة' : 'Exact alarms',
              description: isAr
                  ? 'لتفعيل رنّ الجرعة في الدقيقة المحددة بالضبط.'
                  : 'Lets your dose alarm ring at the exact minute you chose.',
              ok: status.exactAlarmsAllowed,
              okLabel: isAr ? 'مفعّل' : 'On',
              missingLabel: isAr ? 'مطلوب' : 'Needs setup',
              onTap: () => _openStep(ReliabilityStep.exactAlarms),
            ),
            _StatusRow(
              label: isAr ? 'البطارية غير مقيّدة' : 'Unrestricted battery',
              description: isAr
                  ? 'حتى لا يوقف الهاتف منبّه الدواء أثناء قفل الشاشة.'
                  : 'Prevents the phone from stopping medicine alarms while asleep.',
              ok: status.batteryUnrestricted,
              okLabel: isAr ? 'غير مقيّدة' : 'Unrestricted',
              missingLabel: isAr ? 'مقيّدة' : 'Restricted',
              onTap: () => _openStep(ReliabilityStep.battery),
            ),
            _StatusRow(
              label: isAr ? 'صوت قناة المنبّه' : 'Alarm sound & pop-up',
              description: status.isChannelDowngraded
                  ? (isAr
                      ? 'تم خفض أهمية صوت المنبّه. افتحها وأعدها لأعلى أولوية مع صوت.'
                      : 'Alarm importance was lowered. Open and restore sound & pop-on-screen.')
                  : (isAr
                      ? 'للتأكد من وجود صوت واضح وظهور الإشعار أعلى الشاشة.'
                      : 'Confirm loud alarm sound and pop-on-screen alert are enabled.'),
              ok: status.alarmChannelHealthy,
              okLabel: isAr ? 'مضبوطة' : 'Ready',
              missingLabel: status.isChannelDowngraded
                  ? (isAr ? 'مخفضة' : 'Lowered')
                  : (isAr ? 'فحص' : 'Check'),
              onTap: () => _openStep(ReliabilityStep.alarmChannel),
            ),
            _StatusRow(
              label: isAr ? 'إشعارات التطبيق المنبثقة' : 'Alerts & pop-up',
              description: status.pushChannelHealthy
                  ? (isAr
                      ? 'إشعارات Pharma AI مفعّلة مع الصوت والظهور أعلى الشاشة.'
                      : 'Pharma AI alerts are enabled to pop up on screen with sound.')
                  : (isAr
                      ? 'اضغط لتفعيل ظهور رسائل وتنبيهات Pharma AI أعلى الشاشة مع صوت.'
                      : 'Tap to enable Pharma AI alerts popping up on screen with sound.'),
              ok: status.pushChannelHealthy,
              okLabel: isAr ? 'مضبوطة' : 'Ready',
              missingLabel: isAr ? 'فعّلها' : 'Enable',
              onTap: () async {
                final localNotifs = _maybeLocalNotifs();
                if (localNotifs != null) {
                  await localNotifs.ensurePushChannel();
                }
                await ReminderReliabilityService.openPushChannelSettings();
              },
            ),
            if (status.hasOemAutoStartRestrictions || _oemFallbackNote != null)
              _StatusRow(
                label: isAr ? 'التشغيل التلقائي (الهاتف)' : 'Auto-start (phone)',
                description: _oemFallbackNote ??
                    (isAr
                        ? 'بعض الهواتف تغلق التطبيق في الخلفية؛ افتحها وتأكد من تفعيل Pharma AI.'
                        : 'Some phones close background apps; open to allow Pharma AI.'),
                ok: _autoStartOpened,
                okLabel: isAr ? 'تم الفتح' : 'Opened',
                missingLabel: isAr ? 'تحقق يدوي' : 'Manual step',
                useNeutralAmber: !_autoStartOpened,
                onTap: () => _openStep(ReliabilityStep.autoStart),
              ),
            if (_stepHint != null) ...[
              const SizedBox(height: AppSpacing.xs),
              Container(
                padding: const EdgeInsets.all(AppSpacing.sm),
                decoration: BoxDecoration(
                  color: amberColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                  border: Border.all(
                    color: amberColor.withValues(alpha: 0.45),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(Icons.info_outline_rounded,
                        size: 18, color: amberColor),
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(
                      child: Text(
                        _stepHint!,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            if (!allCoreGreen)
              PharmaPrimaryButton(
                label: isAr
                    ? 'فعّل التنبيهات بالكامل'
                    : 'Enable reliable reminders',
                icon: Icons.bolt_rounded,
                isLoading: _walkingSequence && _lastAttemptedStep != null,
                onPressed: _startGuidedSetup,
              )
            else
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.sm,
                  vertical: AppSpacing.sm,
                ),
                decoration: BoxDecoration(
                  color: greenColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                  border: Border.all(
                    color: greenColor.withValues(alpha: 0.4),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(Icons.check_circle_rounded, size: 20, color: greenColor),
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(
                      child: Text(
                        isAr
                            ? 'كل الإعدادات مفعّلة — منبّهات الأدوية جاهزة.'
                            : 'All set — your medication alarms are ready.',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _StatusRow extends StatelessWidget {
  const _StatusRow({
    required this.label,
    required this.description,
    required this.ok,
    required this.okLabel,
    required this.missingLabel,
    required this.onTap,
    this.useNeutralAmber = false,
  });

  final String label;
  final String description;
  final bool ok;
  final String okLabel;
  final String missingLabel;
  final VoidCallback onTap;
  final bool useNeutralAmber;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final badgeColor = ok ? AppColors.success : AppColors.warning;
    final badgeTextColor = ok
        ? AppColors.success
        : (isDark ? AppColors.warning : const Color(0xFF8A5A00));
    final icon = ok
        ? Icons.check_circle_rounded
        : (useNeutralAmber ? Icons.tune_rounded : Icons.warning_amber_rounded);

    return InkWell(
      borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            vertical: AppSpacing.xs,
            horizontal: AppSpacing.xxs,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(icon, size: 20, color: badgeColor),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: AppSpacing.xs,
                      runSpacing: 2,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          label,
                          style:
                              Theme.of(context).textTheme.bodyMedium?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: badgeColor.withValues(alpha: 0.16),
                            borderRadius:
                                BorderRadius.circular(AppSpacing.radiusPill),
                          ),
                          child: Text(
                            ok ? okLabel : missingLabel,
                            style: Theme.of(context)
                                .textTheme
                                .labelSmall
                                ?.copyWith(
                                  color: badgeTextColor,
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      description,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, size: 18),
            ],
          ),
        ),
      ),
    );
  }
}
