import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/core.dart';
import '../../models/medicine_model.dart';
import '../../services/firestore_service.dart';
import '../../widgets/widgets.dart';
import '../auth/auth_provider.dart';

/// Shared bottom sheet for Pharmacists to add or edit a catalog medicine.
Future<void> showMedicineFormSheet(
  BuildContext context, {
  Medicine? existing,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => _MedicineFormSheet(existing: existing),
  );
}

class _MedicineFormSheet extends StatefulWidget {
  const _MedicineFormSheet({this.existing});

  final Medicine? existing;

  @override
  State<_MedicineFormSheet> createState() => _MedicineFormSheetState();
}

class _MedicineFormSheetState extends State<_MedicineFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _genericCtrl;
  late final TextEditingController _activeCtrl;
  late final TextEditingController _strengthCtrl;
  late final TextEditingController _formCtrl;
  late final TextEditingController _categoryCtrl;
  late final TextEditingController _usesCtrl;
  late final TextEditingController _sideEffectsCtrl;
  late final TextEditingController _contraindicationsCtrl;
  late final TextEditingController _warningsCtrl;
  late final TextEditingController _storageCtrl;
  bool _requiresRx = false;
  bool _saving = false;

  static const List<String> _categories = AppConstants.medicineCategoriesEn;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _nameCtrl = TextEditingController(text: e?.name ?? '');
    _genericCtrl = TextEditingController(text: e?.genericName ?? '');
    _activeCtrl = TextEditingController(text: e?.activeIngredient ?? '');
    _strengthCtrl = TextEditingController(text: e?.strength ?? '');
    _formCtrl = TextEditingController(text: e?.dosageForm ?? 'Tablet');
    _categoryCtrl = TextEditingController(
      text: (e != null && e.category.isNotEmpty) ? e.category : 'Antibiotics',
    );
    _usesCtrl = TextEditingController(text: e?.displayUses ?? '');
    _sideEffectsCtrl =
        TextEditingController(text: e?.sideEffects.join(', ') ?? '');
    _contraindicationsCtrl =
        TextEditingController(text: e?.contraindications.join(', ') ?? '');
    _warningsCtrl = TextEditingController(text: e?.warnings.join(', ') ?? '');
    _storageCtrl = TextEditingController(
      text: e?.storageInstructions ?? 'Store below 25°C in a dry place',
    );
    _requiresRx = e?.requiresPrescription ?? false;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _genericCtrl.dispose();
    _activeCtrl.dispose();
    _strengthCtrl.dispose();
    _formCtrl.dispose();
    _categoryCtrl.dispose();
    _usesCtrl.dispose();
    _sideEffectsCtrl.dispose();
    _contraindicationsCtrl.dispose();
    _warningsCtrl.dispose();
    _storageCtrl.dispose();
    super.dispose();
  }

  List<String> _splitCsv(String input) => input
      .split(',')
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .toList();

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _saving = true);
    try {
      final uid = context.read<AppAuthProvider>().appUser?.uid;
      final medicine = Medicine(
        id: widget.existing?.id ?? '',
        name: _nameCtrl.text.trim(),
        brandName: _nameCtrl.text.trim(),
        genericName: _genericCtrl.text.trim(),
        activeIngredient: _activeCtrl.text.trim(),
        strength: _strengthCtrl.text.trim(),
        dosageForm: _formCtrl.text.trim(),
        category: _categoryCtrl.text.trim(),
        uses: _usesCtrl.text.trim(),
        description: _usesCtrl.text.trim(),
        sideEffects: _splitCsv(_sideEffectsCtrl.text),
        contraindications: _splitCsv(_contraindicationsCtrl.text),
        warnings: _splitCsv(_warningsCtrl.text),
        storageInstructions: _storageCtrl.text.trim(),
        requiresPrescription: _requiresRx,
        createdBy: widget.existing?.createdBy ?? uid,
        updatedAt: DateTime.now(),
      );
      await context.read<FirestoreService>().saveMedicine(medicine);
      if (mounted) Navigator.pop(context);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isEdit = widget.existing != null;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.lg,
        AppSpacing.lg,
        AppSpacing.sheetBottomPadding(context, extra: AppSpacing.lg),
      ),
      child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                isEdit ? l10n.get('editMedicine') : l10n.get('addMedicine'),
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: AppSpacing.md),
              PharmaTextField(
                controller: _nameCtrl,
                label: l10n.get('brandName'),
                validator: (v) => (v == null || v.trim().isEmpty)
                    ? l10n.get('brandName')
                    : null,
              ),
              const SizedBox(height: AppSpacing.sm),
              PharmaTextField(
                controller: _genericCtrl,
                label: l10n.get('genericName'),
                validator: (v) => (v == null || v.trim().isEmpty)
                    ? l10n.get('genericName')
                    : null,
              ),
              const SizedBox(height: AppSpacing.sm),
              PharmaTextField(
                controller: _activeCtrl,
                label: l10n.get('activeIngredient'),
              ),
              const SizedBox(height: AppSpacing.sm),
              Row(
                children: [
                  Expanded(
                    child: PharmaTextField(
                      controller: _strengthCtrl,
                      label: l10n.get('strength'),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: PharmaTextField(
                      controller: _formCtrl,
                      label: l10n.get('dosageForm'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                l10n.get('category'),
                style: Theme.of(context).textTheme.labelMedium,
              ),
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: _categories.map((cat) {
                  final selected = _categoryCtrl.text == cat;
                  return ChoiceChip(
                    label: Text(
                      AppConstants.localizeCategory(
                        cat,
                        isArabic: l10n.isArabic,
                      ),
                    ),
                    selected: selected,
                    onSelected: (_) => setState(() => _categoryCtrl.text = cat),
                  );
                }).toList(),
              ),
              const SizedBox(height: AppSpacing.sm),
              PharmaTextField(
                controller: _usesCtrl,
                label: l10n.get('uses'),
                maxLines: 2,
              ),
              const SizedBox(height: AppSpacing.sm),
              PharmaTextField(
                controller: _sideEffectsCtrl,
                label: l10n.get('sideEffects'),
                maxLines: 2,
              ),
              const SizedBox(height: AppSpacing.sm),
              PharmaTextField(
                controller: _contraindicationsCtrl,
                label: l10n.get('contraindications'),
                maxLines: 2,
              ),
              const SizedBox(height: AppSpacing.sm),
              PharmaTextField(
                controller: _warningsCtrl,
                label: l10n.get('warnings'),
                maxLines: 2,
              ),
              const SizedBox(height: AppSpacing.sm),
              PharmaTextField(
                controller: _storageCtrl,
                label: l10n.get('storageInstructions'),
              ),
              SwitchListTile(
                value: _requiresRx,
                onChanged: (v) => setState(() => _requiresRx = v),
                title: Text(l10n.get('requiresRx')),
              ),
              const SizedBox(height: AppSpacing.md),
              PharmaPrimaryButton(
                label: l10n.save,
                isLoading: _saving,
                onPressed: _save,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
