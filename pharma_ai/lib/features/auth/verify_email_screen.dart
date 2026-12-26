import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/core.dart';
import '../../widgets/widgets.dart';
import 'auth_provider.dart';

/// Email verification gate blocking newly registered unverified email/password
/// accounts with one clear Resend button (60s cooldown), automatic polling +
/// app-resume verification check, and Sign Out.
class VerifyEmailScreen extends StatefulWidget {
  const VerifyEmailScreen({super.key});

  @override
  State<VerifyEmailScreen> createState() => _VerifyEmailScreenState();
}

class _VerifyEmailScreenState extends State<VerifyEmailScreen>
    with WidgetsBindingObserver {
  String? _notice;
  bool _isWarningNotice = false;
  int _cooldownSeconds = 0;
  Timer? _cooldownTimer;
  Timer? _autoCheckTimer;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _autoCheckTimer = Timer.periodic(
      const Duration(seconds: 4),
      (_) => _checkVerified(silent: true),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cooldownTimer?.cancel();
    _autoCheckTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkVerified(silent: true);
    }
  }

  void _startCooldown() {
    _cooldownTimer?.cancel();
    setState(() => _cooldownSeconds = 60);
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_cooldownSeconds <= 1) {
        timer.cancel();
        setState(() => _cooldownSeconds = 0);
      } else {
        setState(() => _cooldownSeconds -= 1);
      }
    });
  }

  Future<void> _resend() async {
    if (_cooldownSeconds > 0) return;
    final l10n = AppLocalizations.of(context);
    final auth = context.read<AppAuthProvider>();
    final ok = await auth.resendVerificationEmail();
    if (!mounted) return;
    if (ok) {
      _startCooldown();
      setState(() {
        _notice = l10n.get('verificationSent');
        _isWarningNotice = false;
      });
    } else {
      final errKey = auth.errorMessage ?? 'authFriendlyError';
      setState(() {
        _notice = l10n.get(auth.localizedError(errKey));
        _isWarningNotice = true;
      });
    }
  }

  Future<void> _checkVerified({bool silent = false}) async {
    if (_checking || !mounted) return;
    _checking = true;
    try {
      final l10n = AppLocalizations.of(context);
      final auth = context.read<AppAuthProvider>();
      final navigator = Navigator.of(context);
      final verified = await auth.refreshEmailVerification();
      if (!mounted) return;
      if (verified) {
        navigator.popUntil((route) => route.isFirst);
      } else if (!silent) {
        setState(() {
          _notice = l10n.get('verificationNotYet');
          _isWarningNotice = true;
        });
      }
    } finally {
      _checking = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final auth = context.watch<AppAuthProvider>();
    final email = auth.firebaseUser?.email ?? '';
    final resendLabel = _cooldownSeconds > 0
        ? '${l10n.get('resendVerification')} (${_cooldownSeconds}s)'
        : l10n.get('resendVerification');

    return Scaffold(
      appBar: PharmaGlassAppBar(title: Text(l10n.get('verifyEmailTitle'))),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: PharmaGlassSurface(
              useBlur: true,
              borderRadius: AppSpacing.radiusCard,
              padding: const EdgeInsets.all(AppSpacing.xl),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.mark_email_read_outlined,
                    size: 64,
                    color: AppColors.primary,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  if (email.isNotEmpty) ...[
                    Text(
                      email,
                      style: Theme.of(context).textTheme.titleMedium,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: AppSpacing.xs),
                  ],
                  Text(
                    l10n.get('verifyEmailBody'),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  if (_notice != null) ...[
                    MedicalSafetyBanner(
                      message: _notice!,
                      icon: _isWarningNotice
                          ? Icons.info_outline_rounded
                          : Icons.check_circle_outline_rounded,
                      type: _isWarningNotice
                          ? AppAlertType.info
                          : AppAlertType.success,
                    ),
                    const SizedBox(height: AppSpacing.md),
                  ],
                  PharmaPrimaryButton(
                    label: resendLabel,
                    isLoading: auth.isBusy,
                    onPressed:
                        (_cooldownSeconds > 0 || auth.isBusy) ? null : _resend,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  TextButton(
                    onPressed: auth.isBusy
                        ? null
                        : () => _checkVerified(silent: false),
                    child: Text(l10n.get('checkVerification')),
                  ),
                  TextButton(
                    onPressed: auth.signOut,
                    child: Text(l10n.logout),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
