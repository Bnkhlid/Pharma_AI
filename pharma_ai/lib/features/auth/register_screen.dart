import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/core.dart';
import '../../models/user_model.dart';
import '../../widgets/widgets.dart';
import 'auth_provider.dart';

/// Registration screen saving name, email, phone, and account type to `users/{uid}`.
class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _phoneController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _obscurePassword = true;

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _phoneController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final locale = context.read<AppSettingsProvider>().locale.languageCode;
    await context.read<AppAuthProvider>().registerWithEmail(
          name: _nameController.text,
          email: _emailController.text,
          phone: _phoneController.text,
          password: _passwordController.text,
          locale: locale,
        );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final auth = context.watch<AppAuthProvider>();
    final roleLabel = auth.selectedRole == UserRole.pharmacist
        ? l10n.pharmacist
        : l10n.patient;

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => auth.setPreAuthStep(PreAuthStep.accountType),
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
                  l10n.register,
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  l10n.get('createAccountSubtitle'),
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: AppSpacing.md),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Chip(
                    avatar: Icon(
                      auth.selectedRole == UserRole.pharmacist
                          ? Icons.medical_services_rounded
                          : Icons.person_rounded,
                      size: 18,
                      color: Colors.white,
                    ),
                    backgroundColor: AppColors.deepTealSurface,
                    label: Text(
                      '${l10n.get('roleLockedNote')}: $roleLabel',
                      style: Theme.of(context)
                          .textTheme
                          .labelMedium
                          ?.copyWith(color: Colors.white),
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                if (auth.errorMessage != null) ...[
                  MedicalSafetyBanner(
                    message: l10n.get(auth.localizedError(auth.errorMessage!)),
                    icon: Icons.error_outline_rounded,
                    type: AppAlertType.error,
                  ),
                  const SizedBox(height: AppSpacing.md),
                ],
                PharmaTextField(
                  controller: _nameController,
                  label: l10n.fullName,
                  prefixIcon: Icons.badge_outlined,
                  textInputAction: TextInputAction.next,
                  validator: (v) =>
                      (v == null || v.trim().length < 2) ? l10n.fullName : null,
                ),
                const SizedBox(height: AppSpacing.md),
                PharmaTextField(
                  controller: _emailController,
                  label: l10n.email,
                  prefixIcon: Icons.email_outlined,
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.next,
                  validator: (v) =>
                      (v == null || !v.contains('@')) ? l10n.email : null,
                ),
                const SizedBox(height: AppSpacing.md),
                PharmaTextField(
                  controller: _phoneController,
                  label: l10n.phone,
                  prefixIcon: Icons.phone_outlined,
                  keyboardType: TextInputType.phone,
                  textInputAction: TextInputAction.next,
                  validator: (v) =>
                      (v == null || v.trim().length < 7) ? l10n.phone : null,
                ),
                const SizedBox(height: AppSpacing.md),
                PharmaTextField(
                  controller: _passwordController,
                  label: l10n.password,
                  prefixIcon: Icons.lock_outline_rounded,
                  obscureText: _obscurePassword,
                  textInputAction: TextInputAction.done,
                  suffixIcon: IconButton(
                    icon: Icon(
                      _obscurePassword
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                    ),
                    onPressed: () =>
                        setState(() => _obscurePassword = !_obscurePassword),
                  ),
                  validator: (v) =>
                      (v == null || v.length < 6) ? l10n.password : null,
                ),
                const SizedBox(height: AppSpacing.lg),
                PharmaPrimaryButton(
                  label: l10n.register,
                  isLoading: auth.isBusy,
                  onPressed: _submit,
                ),
                const SizedBox(height: AppSpacing.md),
                Center(
                  child: TextButton(
                    onPressed: () => auth.setPreAuthStep(PreAuthStep.login),
                    child: Text(l10n.get('alreadyHaveAccount')),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
