import '../core/constants/app_constants.dart';
import 'model_helpers.dart';

/// Firestore document model for `medicines/{medicineId}`.
class Medicine {
  const Medicine({
    required this.id,
    required this.name,
    required this.genericName,
    required this.dosageForm,
    required this.strength,
    required this.category,
    this.activeIngredient = '',
    this.brandName = '',
    this.nameAr = '',
    this.categoryAr = '',
    this.usesAr = '',
    this.warningsAr = const [],
    this.contraindicationsAr = const [],
    this.sideEffectsAr = const [],
    this.storageAr = '',
    this.dataSourceAr = 'مرجع سريري للأدوية المتداولة في مصر (ملخص عام WHO / FDA / SmPC - للمعلومات فقط)',
    this.manufacturer = '',
    this.uses = '',
    this.description = '',
    this.sideEffects = const [],
    this.contraindications = const [],
    this.warnings = const [],
    this.dosageForms = const [],
    this.commonStrengths = const [],
    this.storageInstructions = '',
    this.dataSource = '',
    this.lastReviewed = '',
    this.imageUrl,
    this.stockCount = 0,
    this.requiresPrescription = false,
    this.createdBy,
    this.updatedAt,
  });

  final String id;
  final String name;
  final String genericName;
  final String activeIngredient;
  final String brandName;
  final String nameAr;
  final String categoryAr;
  final String usesAr;
  final List<String> warningsAr, contraindicationsAr, sideEffectsAr;
  final String storageAr, dataSourceAr;
  final String dosageForm;
  final String strength;
  final String category;
  final String manufacturer;
  final String uses;
  final String description;
  final List<String> sideEffects;
  final List<String> contraindications;
  final List<String> warnings;
  final List<String> dosageForms;
  final List<String> commonStrengths;
  final String storageInstructions;
  final String dataSource;
  final String lastReviewed;
  final String? imageUrl;
  final int stockCount;
  final bool requiresPrescription;
  final String? createdBy;
  final DateTime? updatedAt;

  bool get prescriptionRequired => requiresPrescription;

  List<String> get displayDosageForms => dosageForms.isNotEmpty
      ? dosageForms
      : (dosageForm.isNotEmpty ? [dosageForm] : const []);

  List<String> get displayCommonStrengths => commonStrengths.isNotEmpty
      ? commonStrengths
      : (strength.isNotEmpty ? [strength] : const []);

  String get displayUses => uses.isNotEmpty ? uses : description;

  String localizedName(bool isArabic) =>
      (isArabic && nameAr.isNotEmpty) ? nameAr : name;

  String localizedCategory(bool isArabic) {
    if (!isArabic) return category;
    if (categoryAr.isNotEmpty) return categoryAr;
    return AppConstants.localizeCategory(category, isArabic: true);
  }

  String localizedUses(bool isArabic) =>
      (isArabic && usesAr.isNotEmpty) ? usesAr : displayUses;

  factory Medicine.fromMap(Map<String, dynamic> map, String id) {
    final form = (map['dosageForm'] as String?) ?? '';
    final str = (map['strength'] as String?) ?? '';
    final forms = parseStringList(map['dosageForms']);
    final strengths = parseStringList(map['commonStrengths']);
    return Medicine(
      id: id,
      name: (map['name'] as String?) ?? '',
      genericName: (map['genericName'] as String?) ?? '',
      activeIngredient: (map['activeIngredient'] as String?) ?? '',
      brandName: (map['brandName'] as String?) ?? '',
      nameAr: (map['nameAr'] as String?) ?? '',
      categoryAr: (map['categoryAr'] as String?) ?? '',
      usesAr: (map['usesAr'] as String?) ?? '',
      warningsAr: parseStringList(map['warningsAr']),
      contraindicationsAr: parseStringList(map['contraindicationsAr']),
      sideEffectsAr: parseStringList(map['sideEffectsAr']),
      storageAr: (map['storageAr'] as String?) ?? '',
      dataSourceAr: (map['dataSourceAr'] as String?) ?? 'مرجع سريري للأدوية المتداولة في مصر (ملخص عام WHO / FDA / SmPC - للمعلومات فقط)',
      dosageForm: form,
      strength: str,
      category: (map['category'] as String?) ?? '',
      manufacturer: (map['manufacturer'] as String?) ?? '',
      uses: (map['uses'] as String?) ?? (map['description'] as String?) ?? '',
      description: (map['description'] as String?) ?? '',
      sideEffects: parseStringList(map['sideEffects']),
      contraindications: parseStringList(map['contraindications']),
      warnings: parseStringList(map['warnings']),
      dosageForms: forms,
      commonStrengths: strengths,
      storageInstructions: (map['storageInstructions'] as String?) ?? '',
      dataSource: (map['dataSource'] as String?) ?? '',
      lastReviewed: (map['lastReviewed'] as String?) ?? '',
      imageUrl: map['imageUrl'] as String?,
      stockCount: (map['stockCount'] as num?)?.toInt() ?? 0,
      requiresPrescription: (map['prescriptionRequired'] as bool?) ??
          (map['requiresPrescription'] as bool?) ??
          false,
      createdBy: map['createdBy'] as String?,
      updatedAt: parseDateTime(map['updatedAt']),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'name': name,
      'genericName': genericName,
      'activeIngredient': activeIngredient,
      'brandName': brandName.isNotEmpty ? brandName : name,
      if (nameAr.isNotEmpty) 'nameAr': nameAr,
      if (categoryAr.isNotEmpty) 'categoryAr': categoryAr,
      if (usesAr.isNotEmpty) 'usesAr': usesAr,
      'warningsAr': warningsAr,
      'contraindicationsAr': contraindicationsAr,
      'sideEffectsAr': sideEffectsAr,
      'storageAr': storageAr,
      'dataSourceAr': dataSourceAr,
      'dosageForm': dosageForm,
      'strength': strength,
      'dosageForms': displayDosageForms,
      'commonStrengths': displayCommonStrengths,
      'category': category,
      'manufacturer': manufacturer,
      'uses': uses,
      'description': description.isNotEmpty ? description : uses,
      'sideEffects': sideEffects,
      'contraindications': contraindications,
      'warnings': warnings,
      'storageInstructions': storageInstructions,
      if (dataSource.isNotEmpty) 'dataSource': dataSource,
      if (lastReviewed.isNotEmpty) 'lastReviewed': lastReviewed,
      if (imageUrl != null && imageUrl!.isNotEmpty) 'imageUrl': imageUrl,
      'stockCount': stockCount,
      'requiresPrescription': requiresPrescription,
      'prescriptionRequired': requiresPrescription,
      if (createdBy != null) 'createdBy': createdBy,
      if (updatedAt != null) 'updatedAt': toTimestamp(updatedAt),
    };
  }
}
