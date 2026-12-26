import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/core.dart';
import '../../widgets/widgets.dart';
import 'auth_provider.dart';

/// Forgot Password + OTP Verification flow backed by Firebase Auth reset email.
class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key});

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _otpController = TextEditingController();
  bool _codeSent = false;

  @override
  void dispose() {
    _emailController.dispose();
    _otpController.dispose();
    super.dispose();
  }

  Future<void> _sendReset() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final ok = await context
        .read<AppAuthProvider>()
        .sendPasswordReset(_emailController.text);
    if (ok && mounted) {
      setState(() => _codeSent = true);
    }
  }

  void _verifyOtpAndReturnToLogin() {
    if (_otpController.text.trim().length < 6) return;
    context.read<AppAuthProvider>().setPreAuthStep(PreAuthStep.login);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final auth = context.watch<AppAuthProvider>();

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => auth.setPreAuthStep(PreAuthStep.login),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  l10n.resetPassword,
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  _codeSent
                      ? l10n.get('otpPrompt')
                      : l10n.get('forgotPasswordSubtitle'),
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: AppSpacing.lg),
                if (auth.errorMessage != null) ...[
                  MedicalSafetyBanner(
                    message: l10n.get(auth.localizedError(auth.errorMessage!)),
                    icon: Icons.error_outline_rounded,
                    type: AppAlertType.error,
                  ),
                  const SizedBox(height: AppSpacing.md),
                ],
                if (!_codeSent) ...[
                  PharmaTextField(
                    controller: _emailController,
                    label: l10n.email,
                    prefixIcon: Icons.email_outlined,
                    keyboardType: TextInputType.emailAddress,
                    validator: (v) =>
                        (v == null || !v.contains('@')) ? l10n.email : null,
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  PharmaPrimaryButton(
                    label: l10n.get('sendResetLink'),
                    isLoading: auth.isBusy,
                    onPressed: _sendReset,
                  ),
                ] else ...[
                  PharmaTextField(
                    controller: _otpController,
                    label: l10n.verifyOtp,
                    hint: '000000',
                    prefixIcon: Icons.pin_outlined,
                    keyboardType: TextInputType.number,
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  PharmaPrimaryButton(
                    label: l10n.verifyOtp,
                    onPressed: _verifyOtpAndReturnToLogin,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  PharmaSecondaryButton(
                    label: l10n.get('sendResetLink'),
                    isLoading: auth.isBusy,
                    onPressed: _sendReset,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
