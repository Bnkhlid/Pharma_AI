/// Shared constants for Firestore collections, roles, feature flags, and Cloud Functions.
abstract final class AppConstants {
  static const String appName = 'Pharma AI';

  /// Feature flag for Firebase Storage (deferred until Blaze plan upgrade).
  static const bool enableCloudStorage = false;

  // Firestore Collections
  static const String colUsers = 'users';
  static const String colMedicines = 'medicines';
  static const String colPatients = 'patients';
  static const String colTreatmentPlans = 'treatmentPlans';
  static const String colMedications = 'medications';
  static const String colReminders = 'reminders';
  static const String colDoseLogs = 'doseLogs';
  static const String colPrescriptions = 'prescriptions';
  static const String colNotifications = 'notifications';
  static const String colInviteCodes = 'inviteCodes';
  static const String colCareThreads = 'careThreads';
  static const String colCareMessages = 'messages';

  // Storage Paths
  static const String storagePrescriptions = 'prescriptions';
  static const String storageAvatars = 'avatars';

  /// Cloudflare Worker base URL for AI, Interactions, and Prescription OCR.
  static const String defaultAiApiBaseUrl =
      'https://pharma-ai-api.saknk-app-2026.workers.dev';

  // Cloud Function Names (legacy constants kept for reference)
  static const String fnAiAssistant = 'aiAssistant';
  static const String fnPrescriptionOcr = 'analyzePrescriptionOcr';
  static const String fnDrugInteractions = 'checkDrugInteractions';

  // Medicine Catalog Categories (canonical English + Arabic display labels)
  static const List<String> medicineCategoriesEn = [
    'Antibiotics',
    'Pain Relief',
    'Cardio',
    'Diabetes',
    'Respiratory',
    'Gastrointestinal',
    'Allergy',
    'Vitamins',
    'Dermatology',
    'Eye & Ear',
    'Neurology & Pain',
    'Hormones & Thyroid',
    'Urology',
    'First Aid & Antiseptics',
    'Psychiatry',
  ];

  static const Map<String, String> medicineCategoriesAr = {
    'All': 'الكل',
    'Antibiotics': 'مضادات حيوية',
    'Pain Relief': 'مسكنات',
    'Cardio': 'القلب',
    'Diabetes': 'السكري',
    'Respiratory': 'الجهاز التنفسي',
    'Gastrointestinal': 'الجهاز الهضمي',
    'Allergy': 'الحساسية',
    'Vitamins': 'الفيتامينات',
    'Dermatology': 'الجلدية',
    'Eye & Ear': 'العيون والأذن',
    'Neurology & Pain': 'الأعصاب',
    'Hormones & Thyroid': 'الهرمونات والغدة',
    'Urology': 'المسالك',
    'First Aid & Antiseptics': 'الإسعافات والمطهرات',
    'Psychiatry': 'الطب النفسي',
  };

  static String localizeCategory(String category, {required bool isArabic}) {
    if (!isArabic) return category;
    return medicineCategoriesAr[category] ?? category;
  }
}
