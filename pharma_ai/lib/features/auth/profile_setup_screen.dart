import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/core.dart';
import '../../models/user_model.dart';
import '../../widgets/widgets.dart';
import 'auth_provider.dart';

/// Glassmorphic role-tailored Profile Setup with allergy & chronic-condition
/// chips, custom allergy entry, Skip, and Save & Continue.
class ProfileSetupScreen extends StatefulWidget {
  const ProfileSetupScreen({super.key});

  @override
  State<ProfileSetupScreen> createState() => _ProfileSetupScreenState();
}

class _ProfileSetupScreenState extends State<ProfileSetupScreen> {
  final _formKey = GlobalKey<FormState>();
  final _phoneController = TextEditingController();
  final _pharmacyController = TextEditingController();
  final _licenseController = TextEditingController();
  final _customAllergyController = TextEditingController();

  final Set<String> _selectedAllergies = <String>{};
  final Set<String> _selectedConditions = <String>{};
  bool _initialized = false;

  static const List<({String en, String ar})> _commonAllergies = [
    (en: 'Penicillin', ar: 'البنسلين'),
    (en: 'Sulfa', ar: 'السلفا'),
    (en: 'Aspirin / NSAIDs', ar: 'الأسبرين ومضادات الالتهاب'),
    (en: 'Latex', ar: 'اللاتكس'),
    (en: 'Peanuts', ar: 'الفول السوداني'),
    (en: 'Seafood', ar: 'المأكولات البحرية'),
  ];

  static const List<({String en, String ar})> _commonConditions = [
    (en: 'Diabetes', ar: 'السكري'),
    (en: 'Hypertension', ar: 'ارتفاع ضغط الدم'),
    (en: 'Asthma', ar: 'الربو'),
    (en: 'Heart Disease', ar: 'أمراض القلب'),
    (en: 'Thyroid', ar: 'الغدة الدرقية'),
    (en: 'Kidney Disease', ar: 'أمراض الكلى'),
  ];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      final user = context.read<AppAuthProvider>().appUser;
      if (user != null) {
        _phoneController.text = user.phone;
        _pharmacyController.text = user.pharmacyName ?? '';
        _licenseController.text = user.licenseNumber ?? '';
        _selectedAllergies.addAll(user.allergies);
        _selectedConditions.addAll(user.chronicConditions);
      }
      _initialized = true;
    }
  }

  @override
  void dispose() {
    _phoneController.dispose();
    _pharmacyController.dispose();
    _licenseController.dispose();
    _customAllergyController.dispose();
    super.dispose();
  }

  void _addCustomAllergy() {
    final raw = _customAllergyController.text.trim();
    if (raw.isEmpty) return;
    setState(() {
      for (final part in raw.split(',')) {
        final item = part.trim();
        if (item.isNotEmpty) _selectedAllergies.add(item);
      }
      _customAllergyController.clear();
    });
  }

  Future<void> _submit({bool skipped = false}) async {
    if (!skipped && !(_formKey.currentState?.validate() ?? false)) return;
    _addCustomAllergy();
    final auth = context.read<AppAuthProvider>();
    final locale = context.read<AppSettingsProvider>().locale.languageCode;
    await auth.completeProfileSetup(
      phone: _phoneController.text,
      pharmacyName: _pharmacyController.text,
      licenseNumber: _licenseController.text,
      allergies: skipped ? const [] : _selectedAllergies.toList(),
      chronicConditions: skipped ? const [] : _selectedConditions.toList(),
      locale: locale,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isAr = l10n.isArabic;
    final auth = context.watch<AppAuthProvider>();
    if (auth.isLoadingProfile) {
      return Scaffold(
        appBar: PharmaGlassAppBar(
          centerTitle: false,
          title: Text(l10n.profileSetup),
        ),
        body: const SafeArea(child: PharmaLoadingView()),
      );
    }
    final appUser = auth.appUser;
    final role = appUser?.role ?? auth.selectedRole;
    final isPharmacist = role == UserRole.pharmacist;
    final hasPhoneAlready = (appUser?.phone.trim().isNotEmpty ?? false);

    final customAllergies = _selectedAllergies
        .where(
          (a) => !_commonAllergies.any((c) => c.en == a || c.ar == a),
        )
        .toList();

    return Scaffold(
      appBar: PharmaGlassAppBar(
        centerTitle: false,
        title: Text(
          l10n.profileSetup,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          TextButton(
            onPressed: auth.signOut,
            child: Text(l10n.logout),
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.md,
            AppSpacing.lg,
            MediaQuery.viewInsetsOf(context).bottom + AppSpacing.xl,
          ),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PharmaGlassSurface(
                  useBlur: true,
                  creamTint: true,
                  borderRadius: AppSpacing.radiusCard,
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Row(
                    children: [
                      const PharmaCapsuleLogo(size: 46),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: AppSpacing.xs,
                              runSpacing: AppSpacing.xxs,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  appUser?.name.isNotEmpty == true
                                      ? appUser!.name
                                      : l10n.profileSetup,
                                  style: Theme.of(context).textTheme.titleLarge,
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: AppSpacing.sm,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.primary,
                                    borderRadius: BorderRadius.circular(
                                      AppSpacing.radiusPill,
                                    ),
                                  ),
                                  child: Text(
                                    isPharmacist
                                        ? l10n.pharmacist
                                        : l10n.patient,
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelSmall
                                        ?.copyWith(
                                          color: Colors.white,
                                          fontWeight: FontWeight.w700,
                                        ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              l10n.get('profileSetupSubtitle'),
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                          ],
                        ),
                      ),
                    ],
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
                if (!hasPhoneAlready) ...[
                  PharmaGlassSurface(
                    borderRadius: AppSpacing.radiusCardMin,
                    padding: const EdgeInsets.all(AppSpacing.md),
                    child: PharmaTextField(
                      controller: _phoneController,
                      label: l10n.phone,
                      prefixIcon: Icons.phone_outlined,
                      keyboardType: TextInputType.phone,
                      validator: (v) =>
                          (v == null || v.trim().length < 7) ? l10n.phone : null,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                ],
                if (isPharmacist) ...[
                  PharmaGlassSurface(
                    borderRadius: AppSpacing.radiusCardMin,
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    child: Column(
                      children: [
                        PharmaTextField(
                          controller: _pharmacyController,
                          label: l10n.get('pharmacyName'),
                          prefixIcon: Icons.local_pharmacy_outlined,
                          validator: (v) => (v == null || v.trim().isEmpty)
                              ? l10n.get('pharmacyName')
                              : null,
                        ),
                        const SizedBox(height: AppSpacing.md),
                        PharmaTextField(
                          controller: _licenseController,
                          label: l10n.get('licenseNumber'),
                          prefixIcon: Icons.verified_outlined,
                          validator: (v) => (v == null || v.trim().isEmpty)
                              ? l10n.get('licenseNumber')
                              : null,
                        ),
                      ],
                    ),
                  ),
                ] else ...[
                  PharmaGlassSurface(
                    borderRadius: AppSpacing.radiusCardMin,
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.get('allergiesTitle'),
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Wrap(
                          spacing: AppSpacing.xs,
                          runSpacing: AppSpacing.xs,
                          children: _commonAllergies.map((item) {
                            final value = isAr ? item.ar : item.en;
                            final selected = _selectedAllergies.contains(value) ||
                                _selectedAllergies.contains(item.en);
                            return FilterChip(
                              label: Text(value),
                              selected: selected,
                              onSelected: (on) {
                                setState(() {
                                  if (on) {
                                    _selectedAllergies.add(value);
                                  } else {
                                    _selectedAllergies.remove(item.en);
                                    _selectedAllergies.remove(item.ar);
                                  }
                                });
                              },
                            );
                          }).toList(),
                        ),
                        if (customAllergies.isNotEmpty) ...[
                          const SizedBox(height: AppSpacing.sm),
                          Wrap(
                            spacing: AppSpacing.xs,
                            runSpacing: AppSpacing.xs,
                            children: customAllergies
                                .map(
                                  (a) => InputChip(
                                    label: Text(a),
                                    onDeleted: () => setState(
                                      () => _selectedAllergies.remove(a),
                                    ),
                                  ),
                                )
                                .toList(),
                          ),
                        ],
                        const SizedBox(height: AppSpacing.md),
                        Row(
                          children: [
                            Expanded(
                              child: PharmaTextField(
                                controller: _customAllergyController,
                                label: l10n.get('addCustomAllergy'),
                                prefixIcon: Icons.health_and_safety_outlined,
                              ),
                            ),
                            const SizedBox(width: AppSpacing.xs),
                            IconButton.filledTonal(
                              onPressed: _addCustomAllergy,
                              icon: const Icon(Icons.add_rounded),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  PharmaGlassSurface(
                    borderRadius: AppSpacing.radiusCardMin,
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.get('chronicConditionsTitle'),
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Wrap(
                          spacing: AppSpacing.xs,
                          runSpacing: AppSpacing.xs,
                          children: _commonConditions.map((item) {
                            final value = isAr ? item.ar : item.en;
                            final selected = _selectedConditions.contains(value) ||
                                _selectedConditions.contains(item.en);
                            return FilterChip(
                              label: Text(value),
                              selected: selected,
                              onSelected: (on) {
                                setState(() {
                                  if (on) {
                                    _selectedConditions.add(value);
                                  } else {
                                    _selectedConditions.remove(item.en);
                                    _selectedConditions.remove(item.ar);
                                  }
                                });
                              },
                            );
                          }).toList(),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: AppSpacing.lg),
                Row(
                  children: [
                    if (!isPharmacist) ...[
                      Expanded(
                        child: PharmaSecondaryButton(
                          label: l10n.skip,
                          onPressed: auth.isBusy
                              ? null
                              : () => _submit(skipped: true),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                    ],
                    Expanded(
                      flex: 2,
                      child: PharmaPrimaryButton(
                        label: l10n.get('saveAndContinue'),
                        isLoading: auth.isBusy,
                        onPressed: () => _submit(),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
