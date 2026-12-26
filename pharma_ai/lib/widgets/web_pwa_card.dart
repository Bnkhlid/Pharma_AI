import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../core/core.dart';
import '../services/web_pwa_bridge.dart';
import 'alerts/alerts.dart';
import 'pharma_buttons.dart';
import 'pharma_glass.dart';

/// Web-only glass card for:
/// 1) Installing Pharma AI as a standalone PWA (or iOS Safari Home Screen guide)
/// 2) Enabling browser notifications & alerts with one tap
///
/// Renders `SizedBox.shrink()` on Android/iOS so mobile screens stay unchanged.
class WebPwaCard extends StatefulWidget {
  const WebPwaCard({
    super.key,
    this.compact = false,
  });

  /// Compact mode (used as a dismissible banner at top of Home on Web).
  final bool compact;

  @override
  State<WebPwaCard> createState() => _WebPwaCardState();
}

class _WebPwaCardState extends State<WebPwaCard> {
  bool _dismissed = false;
  bool _canInstall = false;
  bool _isStandalone = false;
  bool _isIos = false;
  String _permission = 'default';
  bool _busy = false;
  Timer? _pollTimer;

  @override
  void initState() {
    super.initState();
    if (!kIsWeb) return;
    _refresh();
    // Re-check briefly after load in case `beforeinstallprompt` fires after first frame.
    _pollTimer = Timer.periodic(const Duration(seconds: 2), (t) {
      if (!mounted || t.tick > 10) {
        t.cancel();
        return;
      }
      _refresh();
    });
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  void _refresh() {
    final canInstall = WebPwaBridge.canInstall();
    final isStandalone = WebPwaBridge.isStandalone();
    final isIos = WebPwaBridge.isIos();
    final perm = WebPwaBridge.notificationPermission();
    if (canInstall != _canInstall ||
        isStandalone != _isStandalone ||
        isIos != _isIos ||
        perm != _permission) {
      setState(() {
        _canInstall = canInstall;
        _isStandalone = isStandalone;
        _isIos = isIos;
        _permission = perm;
      });
    }
  }

  Future<void> _onInstallTap() async {
    final l10n = AppLocalizations.of(context);
    final isAr = l10n.isArabic;
    if (!_canInstall) {
      AppSnackBar.show(
        context,
        type: AppAlertType.info,
        message: _isIos
            ? (isAr
                ? 'اضغط زر المشاركة ⬆ ثم اختر "إضافة إلى الشاشة الرئيسية".'
                : 'Tap Share ⬆ then choose "Add to Home Screen".')
            : (isAr
                ? 'افتح قائمة المتصفح (⋮) واختر "تثبيت التطبيق" أو "إضافة إلى الشاشة الرئيسية".'
                : 'Open the browser menu (⋮) and tap "Install app" or "Add to Home Screen".'),
      );
      return;
    }
    setState(() => _busy = true);
    try {
      final outcome = await WebPwaBridge.promptInstall();
      if (!mounted) return;
      _refresh();
      if (outcome == 'accepted') {
        AppSnackBar.show(
          context,
          type: AppAlertType.success,
          message: isAr
              ? 'تم تثبيت تطبيق Pharma AI على جهازك.'
              : 'Pharma AI has been installed on your device.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _onEnableNotificationsTap() async {
    final l10n = AppLocalizations.of(context);
    final isAr = l10n.isArabic;
    if (_permission == 'unsupported') {
      AppSnackBar.show(
        context,
        type: AppAlertType.warning,
        message: isAr
            ? 'متصفحك الحالي لا يدعم إشعارات الويب. جرّب Chrome أو Edge أو ثبّت التطبيق.'
            : 'Your browser does not support web notifications. Try Chrome, Edge, or install the app.',
      );
      return;
    }
    setState(() => _busy = true);
    try {
      final res = await WebPwaBridge.requestNotificationPermission();
      if (!mounted) return;
      setState(() => _permission = res);
      if (res == 'granted') {
        WebPwaBridge.showNotification(
          isAr ? 'تم تفعيل إشعارات Pharma AI' : 'Pharma AI Notifications Enabled',
          isAr
              ? 'ستصلك تنبيهات الأدوية ورسائل الصيدلي هنا.'
              : 'You will now receive medication alerts and pharmacist messages here.',
        );
        AppSnackBar.show(
          context,
          type: AppAlertType.success,
          message: isAr
              ? 'تم تفعيل الإشعارات والتنبيهات بنجاح.'
              : 'Notifications and alerts enabled.',
        );
      } else if (res == 'denied') {
        AppSnackBar.show(
          context,
          type: AppAlertType.warning,
          message: isAr
              ? 'الإشعارات محظورة من إعدادات المتصفح. افتح أيقونة القفل بجانب الرابط واسمح بها.'
              : 'Notifications are blocked in browser settings. Click the lock icon beside the URL to allow them.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!kIsWeb || _dismissed) return const SizedBox.shrink();

    final needsInstall = !_isStandalone;
    final needsNotif = _permission != 'granted' && _permission != 'unsupported';
    if (widget.compact && !needsInstall && !needsNotif) {
      return const SizedBox.shrink();
    }

    final l10n = AppLocalizations.of(context);
    final isAr = l10n.isArabic;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = isDark ? AppColors.darkAccent : AppColors.primary;

    final Color statusColor;
    final String statusLabel;
    if (_permission == 'granted') {
      statusColor = AppColors.success;
      statusLabel = isAr ? 'مفعّلة' : 'Enabled';
    } else if (_permission == 'denied') {
      statusColor = AppColors.danger;
      statusLabel = isAr ? 'محظورة' : 'Blocked';
    } else if (_permission == 'unsupported') {
      statusColor = AppColors.warning;
      statusLabel = isAr ? 'غير مدعومة' : 'Unsupported';
    } else {
      statusColor = AppColors.warning;
      statusLabel = isAr ? 'غير مفعّلة' : 'Off';
    }

    return Padding(
      padding: EdgeInsets.only(bottom: widget.compact ? AppSpacing.md : 0),
      child: PharmaGlassSurface(
        borderRadius: AppSpacing.radiusCard,
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.14),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.install_mobile_rounded,
                    color: accent,
                    size: 20,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isAr ? 'التطبيق والتنبيهات على الويب' : 'App & Web Alerts',
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        isAr
                            ? 'ثبّت Pharma AI على جهازك وفعّل إشعارات الدواء ورسائل الصيدلي.'
                            : 'Install Pharma AI on your device and enable medication & pharmacist alerts.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                if (widget.compact)
                  IconButton(
                    tooltip: isAr ? 'إغلاق' : 'Dismiss',
                    icon: const Icon(Icons.close_rounded, size: 18),
                    onPressed: () => setState(() => _dismissed = true),
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: statusColor.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: statusColor.withValues(alpha: 0.28)),
              ),
              child: Row(
                children: [
                  Icon(
                    _permission == 'granted'
                        ? Icons.notifications_active_rounded
                        : Icons.notifications_outlined,
                    size: 18,
                    color: statusColor,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      isAr ? 'إشعارات وتنبيهات المتصفح' : 'Browser notifications & alerts',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: statusColor.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(AppSpacing.radiusPill),
                    ),
                    child: Text(
                      statusLabel,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: statusColor,
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                  ),
                ],
              ),
            ),
            if (needsInstall || needsNotif) ...[
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: [
                  if (needsInstall)
                    PharmaPrimaryButton(
                      label: isAr ? 'تثبيت التطبيق' : 'Install App',
                      icon: Icons.download_rounded,
                      onPressed: _busy ? null : _onInstallTap,
                    ),
                  if (needsNotif)
                    PharmaSecondaryButton(
                      label: isAr ? 'تفعيل التنبيهات' : 'Enable Alerts',
                      icon: Icons.notifications_active_outlined,
                      onPressed: _busy ? null : _onEnableNotificationsTap,
                    ),
                ],
              ),
            ],
            if (_isIos && needsInstall) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(
                isAr
                    ? 'على آيفون: اضغط مشاركة ⬆ ثم "إضافة إلى الشاشة الرئيسية".'
                    : 'On iPhone: tap Share ⬆ then "Add to Home Screen".',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
