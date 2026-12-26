import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/core.dart';
import '../../models/medicine_model.dart';
import '../../services/firestore_service.dart';
import '../../services/performance_service.dart';
import '../../widgets/widgets.dart';
import '../auth/auth_provider.dart';
import '../ocr/prescription_ocr_screen.dart';
import 'medicine_details_screen.dart';
import 'medicine_form_sheet.dart';

/// Medicine catalog screen with search by brand, generic, and active ingredient,
/// pill category chips, large rounded cards, and pharmacist CRUD.
class MedicinesScreen extends StatefulWidget {
  const MedicinesScreen({super.key, this.initialQuery});

  final String? initialQuery;

  @override
  State<MedicinesScreen> createState() => _MedicinesScreenState();
}

class _MedicinesScreenState extends State<MedicinesScreen> {
  final _searchController = TextEditingController();
  Timer? _searchDebounce;
  String _debouncedQuery = '';
  int _selectedChip = 0;
  Stream<List<Medicine>>? _medicinesStream;

  @override
  void initState() {
    super.initState();
    final q = widget.initialQuery?.trim() ?? '';
    if (q.isNotEmpty) {
      _searchController.text = q;
      _debouncedQuery = q.toLowerCase();
    }
  }

  // Cached filtered + sorted catalog so keystrokes never re-sort unnecessarily.
  List<Medicine>? _lastSource;
  String _lastQuery = '';
  int _lastChip = -1;
  bool _lastIsArabic = false;
  List<Medicine> _cachedFiltered = const <Medicine>[];

  static const List<String> _categoriesEn = [
    'All',
    ...AppConstants.medicineCategoriesEn,
  ];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _medicinesStream ??= context.read<FirestoreService>().watchMedicines();
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 150), () {
      if (!mounted) return;
      final normalized = value.trim().toLowerCase();
      if (normalized != _debouncedQuery) {
        setState(() => _debouncedQuery = normalized);
      }
    });
  }

  List<Medicine> _filterAndSort(
    List<Medicine> allItems,
    String query,
    int selectedChip,
    bool isArabic,
  ) {
    if (identical(allItems, _lastSource) &&
        query == _lastQuery &&
        selectedChip == _lastChip &&
        isArabic == _lastIsArabic) {
      return _cachedFiltered;
    }
    final selectedCategoryEn = _categoriesEn[selectedChip];
    final lowerCat = selectedCategoryEn.toLowerCase();
    final filtered = allItems.where((m) {
      final matchesCategory =
          selectedChip == 0 || m.category.toLowerCase() == lowerCat;
      if (!matchesCategory) return false;
      if (query.isEmpty) return true;
      return m.name.toLowerCase().contains(query) ||
          m.nameAr.toLowerCase().contains(query) ||
          m.brandName.toLowerCase().contains(query) ||
          m.genericName.toLowerCase().contains(query) ||
          m.activeIngredient.toLowerCase().contains(query) ||
          m.category.toLowerCase().contains(query) ||
          m.categoryAr.toLowerCase().contains(query);
    }).toList()
      ..sort(
        (a, b) => a
            .localizedName(isArabic)
            .toLowerCase()
            .compareTo(b.localizedName(isArabic).toLowerCase()),
      );
    _lastSource = allItems;
    _lastQuery = query;
    _lastChip = selectedChip;
    _lastIsArabic = isArabic;
    _cachedFiltered = filtered;
    return filtered;
  }

  Future<void> _recordSearchTrace(String query) async {
    if (query.trim().isEmpty) return;
    final perf = context.read<PerformanceService>();
    final trace = await perf.startTrace('medicine_search');
    await perf.stopTrace(
      trace,
      attributes: {'query_length': query.trim().length.toString()},
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isPharmacist =
        context.watch<AppAuthProvider>().appUser?.isPharmacist ?? false;
    final chips = _categoriesEn
        .map((c) => AppConstants.localizeCategory(c, isArabic: l10n.isArabic))
        .toList();

    return Scaffold(
      appBar: PharmaGlassAppBar(
        centerTitle: false,
        title: Text(l10n.get('catalogTitle')),
        actions: [
          if (isPharmacist)
            IconButton(
              tooltip: l10n.get('addMedicine'),
              icon: const Icon(Icons.add_circle_outline_rounded),
              onPressed: () => showMedicineFormSheet(context),
            ),
        ],
      ),
      body: Column(
        children: [
          const SizedBox(height: AppSpacing.sm),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
            child: PharmaSearchPill(
              controller: _searchController,
              hintText: l10n.get('searchMedHint'),
              scanLabel: l10n.scan,
              onChanged: _onSearchChanged,
              onSubmitted: _recordSearchTrace,
              onScanPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const PrescriptionOcrScreen(),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
            child: PharmaFilterChips(
              items: chips,
              selectedIndex: _selectedChip,
              onSelected: (index) => setState(() => _selectedChip = index),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Expanded(
            child: StreamBuilder<List<Medicine>>(
              stream: _medicinesStream,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const PharmaLoadingView();
                }
                if (snapshot.hasError) {
                  return PharmaErrorView(
                    message: snapshot.error.toString(),
                    onRetry: () => setState(() {}),
                  );
                }
                final allItems = snapshot.data ?? const <Medicine>[];
                final query = _debouncedQuery;
                final items = _filterAndSort(
                  allItems,
                  query,
                  _selectedChip,
                  l10n.isArabic,
                );

                final countText = (query.isEmpty && _selectedChip == 0)
                    ? (l10n.isArabic
                        ? '${items.length} دواء'
                        : '${items.length} medicines')
                    : (l10n.isArabic
                        ? '${items.length} من ${allItems.length} دواء'
                        : '${items.length} of ${allItems.length} medicines');

                if (items.isEmpty) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.md,
                        ),
                        child: Text(
                          countText,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                      Expanded(
                        child: PharmaEmptyView(
                          icon: Icons.medication_outlined,
                          title: l10n.get('noMedicinesYet'),
                          actionLabel:
                              isPharmacist ? l10n.get('addMedicine') : null,
                          onAction: isPharmacist
                              ? () => showMedicineFormSheet(context)
                              : null,
                        ),
                      ),
                    ],
                  );
                }

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.md,
                        0,
                        AppSpacing.md,
                        AppSpacing.xs,
                      ),
                      child: Text(
                        countText,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                    ),
                    Expanded(
                      child: GridView.builder(
                        padding: EdgeInsets.fromLTRB(
                          AppSpacing.md,
                          0,
                          AppSpacing.md,
                          AppSpacing.bottomNavClearance(context),
                        ),
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 2,
                          mainAxisSpacing: AppSpacing.md,
                          crossAxisSpacing: AppSpacing.md,
                          childAspectRatio: 0.56,
                        ),
                        itemCount: items.length,
                        itemBuilder: (context, index) {
                          final med = items[index];
                          final subtitle = med.genericName.isNotEmpty
                              ? med.genericName
                              : (med.activeIngredient.isNotEmpty
                                  ? med.activeIngredient
                                  : med.dosageForm);
                          return PharmaMedicineCard(
                            name: med.localizedName(l10n.isArabic),
                            subtitle: subtitle,
                            dosageLabel:
                                '${med.strength} ${med.dosageForm}'.trim(),
                            imageUrl: med.imageUrl,
                            categoryBadge: med.category.isNotEmpty
                                ? med.localizedCategory(l10n.isArabic)
                                : null,
                            rxLabel: l10n.get('rxBadgeShort'),
                            requiresPrescription: med.requiresPrescription,
                            highlighted: index == 0,
                            onTap: () {
                              Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) =>
                                      MedicineDetailsScreen(medicine: med),
                                ),
                              );
                            },
                          );
                        },
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
