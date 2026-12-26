import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import '../core/constants/app_constants.dart';
import '../models/ai_conversation_model.dart';
import '../models/ai_message_model.dart';
import '../models/saved_ai_models.dart';
import '../models/care_chat_model.dart';
import '../models/dose_log_model.dart';
import '../models/invite_code_model.dart';
import '../models/medication_model.dart';
import '../models/medicine_model.dart';
import '../models/notification_model.dart';
import '../models/patient_model.dart';
import '../models/prescription_model.dart';
import '../models/reminder_model.dart';
import '../models/treatment_plan_model.dart';
import '../models/user_model.dart';
import 'offline_outbox_service.dart';

/// Typed Cloud Firestore data access layer for all Pharma AI collections,
/// backed by [OfflineOutboxService] for local-first writes and conflict resolution.
class FirestoreService {
  FirestoreService({
    FirebaseFirestore? firestore,
    OfflineOutboxService? outbox,
  })  : _db = firestore ?? FirebaseFirestore.instance,
        // ignore: prefer_initializing_formals
        _outbox = outbox {
    _outbox?.attachUploader(_uploadOutboxItem);
  }

  final FirebaseFirestore _db;
  final OfflineOutboxService? _outbox;
  final Map<String, _ReplayStreamEntry<dynamic>> _streams = {};
  final Set<String> _deliveredWatermarkKeys = <String>{};
  final Set<String> _inFlightDeliveredThreads = <String>{};
  final Set<String> _inFlightReadThreads = <String>{};

  Stream<T> _cached<T>(String key, Stream<T> Function() create) {
    final existing = _streams[key] as _ReplayStreamEntry<T>?;
    if (existing != null) return existing.stream;
    final entry = _ReplayStreamEntry<T>(create);
    _streams[key] = entry;
    return entry.stream;
  }

  /// Invalidates a cached stream so the next listener re-subscribes cleanly.
  void invalidateStream(String key) {
    _streams.remove(key)?.dispose();
  }

  /// Clears all cached Firestore streams (e.g. on sign-out).
  void clearStreamCache() {
    for (final entry in _streams.values) {
      entry.dispose();
    }
    _streams.clear();
    _deliveredWatermarkKeys.clear();
    _inFlightDeliveredThreads.clear();
    _inFlightReadThreads.clear();
  }

  CollectionReference<Map<String, dynamic>> get _users =>
      _db.collection(AppConstants.colUsers);
  CollectionReference<Map<String, dynamic>> get _medicines =>
      _db.collection(AppConstants.colMedicines);
  CollectionReference<Map<String, dynamic>> get _patients =>
      _db.collection(AppConstants.colPatients);
  CollectionReference<Map<String, dynamic>> get _treatmentPlans =>
      _db.collection(AppConstants.colTreatmentPlans);
  CollectionReference<Map<String, dynamic>> get _medications =>
      _db.collection(AppConstants.colMedications);
  CollectionReference<Map<String, dynamic>> get _reminders =>
      _db.collection(AppConstants.colReminders);
  CollectionReference<Map<String, dynamic>> get _doseLogs =>
      _db.collection(AppConstants.colDoseLogs);
  CollectionReference<Map<String, dynamic>> get _prescriptions =>
      _db.collection(AppConstants.colPrescriptions);
  CollectionReference<Map<String, dynamic>> get _notifications =>
      _db.collection(AppConstants.colNotifications);
  CollectionReference<Map<String, dynamic>> get _inviteCodes =>
      _db.collection(AppConstants.colInviteCodes);
  CollectionReference<Map<String, dynamic>> get _careThreads =>
      _db.collection(AppConstants.colCareThreads);

  // ---------------- Users ----------------

  Future<AppUser?> getUser(String uid) async {
    final doc = await _users.doc(uid).get();
    final data = doc.data();
    if (!doc.exists || data == null) return null;
    return AppUser.fromMap(data, id: doc.id);
  }

  Stream<AppUser?> watchUser(String uid) {
    if (uid.isEmpty) return Stream.value(null);
    return _cached('user:$uid', () => _users.doc(uid).snapshots().map((doc) {
      final data = doc.data();
      if (!doc.exists || data == null) return null;
      return AppUser.fromMap(data, id: doc.id);
    }));
  }

  Future<void> upsertUser(AppUser user) async {
    final now = FieldValue.serverTimestamp();
    final createdAtField =
        user.createdAt != null ? Timestamp.fromDate(user.createdAt!) : now;
    final payload = {
      ...user.toMap(),
      'createdAt': createdAtField,
      'updatedAt': now,
    };
    await _users.doc(user.uid).set(payload, SetOptions(merge: true));
  }

  Future<void> registerFcmToken(String uid, String token) async {
    await _users.doc(uid).set({
      'fcmTokens': FieldValue.arrayUnion([token]),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  // ---------------- Medicines ----------------

  Stream<List<Medicine>> watchMedicines() {
    return _cached('medicines', () => _medicines.orderBy('name').snapshots().map(
          (snap) => snap.docs
              .map((doc) => Medicine.fromMap(doc.data(), doc.id))
              .toList(),
        ));
  }


  Future<String> saveMedicine(Medicine medicine) async {
    final docRef = medicine.id.isEmpty
        ? _medicines.doc()
        : _medicines.doc(medicine.id);
    await docRef.set({
      ...medicine.toMap(),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    return docRef.id;
  }

  Future<void> deleteMedicine(String medicineId) async {
    await _medicines.doc(medicineId).delete();
  }

  // ---------------- Patients ----------------

  Stream<List<PatientProfile>> watchAssignedPatients(String pharmacistId) {
    if (pharmacistId.isEmpty) return Stream.value(const []);
    return _cached('patients:$pharmacistId', () => _patients
        .where('assignedPharmacistId', isEqualTo: pharmacistId)
        .snapshots()
        .map(
          (snap) => snap.docs
              .map((doc) => PatientProfile.fromMap(doc.data(), doc.id))
              .toList(),
        ));
  }

  Future<void> savePatient(PatientProfile patient) async {
    final docRef = patient.id.isEmpty
        ? _patients.doc(patient.patientUid)
        : _patients.doc(patient.id);
    await docRef.set({
      ...patient.toMap(),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  // ---------------- Treatment Plans ----------------

  Stream<List<TreatmentPlan>> watchTreatmentPlans(String patientId) {
    return _treatmentPlans
        .where('patientId', isEqualTo: patientId)
        .snapshots()
        .map(
          (snap) => snap.docs
              .map((doc) => TreatmentPlan.fromMap(doc.data(), doc.id))
              .toList(),
        );
  }

  Future<void> saveTreatmentPlan(TreatmentPlan plan) async {
    final docRef = plan.id.isEmpty
        ? _treatmentPlans.doc()
        : _treatmentPlans.doc(plan.id);
    await docRef.set({
      ...plan.toMap(),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  // ---------------- Patient Medications ----------------

  Stream<List<PatientMedication>> watchPatientMedications(String patientId) {
    if (patientId.isEmpty) return Stream.value(const []);
    final base = _cached('medications:$patientId', () => _medications
        .where('patientId', isEqualTo: patientId)
        .snapshots()
        .map(
          (snap) => snap.docs
              .map((doc) => PatientMedication.fromMap(doc.data(), doc.id))
              .toList(),
        ));
    return _withOutbox(
      base,
      (server) => mergePatientMedications(patientId, server),
      initialSeed: () => mergePatientMedications(patientId, const []),
    );
  }

  List<PatientMedication> mergePatientMedications(
    String patientId,
    List<PatientMedication> server,
  ) {
    final outbox = _outbox;
    if (outbox == null || outbox.currentUid != patientId) return server;
    final byId = <String, PatientMedication>{};
    for (final m in server) {
      if (outbox.isMedicationDeleted(m.id)) continue;
      byId[m.id] = m;
    }
    for (final entry in outbox.localMedications.entries) {
      if (outbox.isMedicationDeleted(entry.key)) continue;
      final local = _medFromLocal(entry.key, entry.value);
      final existing = byId[entry.key];
      if (existing == null ||
          (local.updatedAt != null &&
              (existing.updatedAt == null ||
                  !local.updatedAt!.isBefore(existing.updatedAt!)))) {
        byId[entry.key] = local;
      }
    }
    return byId.values.toList();
  }

  static PatientMedication _medFromLocal(String id, Map<String, dynamic> map) {
    return PatientMedication(
      id: id,
      patientId: (map['patientId'] as String?) ?? '',
      pharmacistId: map['pharmacistId'] as String?,
      treatmentPlanId: map['treatmentPlanId'] as String?,
      medicineId: map['medicineId'] as String?,
      medicineName: (map['medicineName'] as String?) ?? '',
      dosage: (map['dosage'] as String?) ?? '',
      frequency: (map['frequency'] as String?) ?? '',
      route: (map['route'] as String?) ?? 'oral',
      instructions: (map['instructions'] as String?) ?? '',
      startDate: map['startDateIso'] != null
          ? DateTime.tryParse(map['startDateIso'] as String)
          : null,
      endDate: map['endDateIso'] != null
          ? DateTime.tryParse(map['endDateIso'] as String)
          : null,
      isActive: (map['isActive'] as bool?) ?? true,
      remainingQuantity: (map['remainingQuantity'] as num?)?.toInt() ?? 30,
      refillThreshold: (map['refillThreshold'] as num?)?.toInt() ?? 5,
      refillsRemaining: (map['refillsRemaining'] as num?)?.toInt() ?? 0,
      createdAt: map['createdAtIso'] != null
          ? DateTime.tryParse(map['createdAtIso'] as String)
          : null,
      updatedAt: map['updatedAtMs'] != null
          ? DateTime.fromMillisecondsSinceEpoch(
              (map['updatedAtMs'] as num).toInt(),
            )
          : null,
    );
  }

  static Map<String, dynamic> _medToJsonPayload(PatientMedication m) => {
        'patientId': m.patientId,
        if (m.pharmacistId != null) 'pharmacistId': m.pharmacistId,
        if (m.treatmentPlanId != null) 'treatmentPlanId': m.treatmentPlanId,
        if (m.medicineId != null) 'medicineId': m.medicineId,
        'medicineName': m.medicineName,
        'dosage': m.dosage,
        'frequency': m.frequency,
        'route': m.route,
        'instructions': m.instructions,
        if (m.startDate != null)
          'startDateIso': m.startDate!.toIso8601String(),
        if (m.endDate != null) 'endDateIso': m.endDate!.toIso8601String(),
        'isActive': m.isActive,
        'remainingQuantity': m.remainingQuantity,
        'refillThreshold': m.refillThreshold,
        'refillsRemaining': m.refillsRemaining,
        if (m.createdAt != null)
          'createdAtIso': m.createdAt!.toIso8601String(),
      };

  Future<String> savePatientMedication(
    PatientMedication medication, {
    bool isNew = false,
  }) async {
    final res = await savePatientMedicationWithStatus(medication, isNew: isNew);
    return res.id;
  }

  /// Instant local-first save: persists to outbox immediately and triggers
  /// background server sync without blocking modal sheets when offline.
  Future<String> savePatientMedicationLocalFirst(
    PatientMedication medication, {
    bool isNew = false,
  }) async {
    final docId = medication.id.isEmpty ? _medications.doc().id : medication.id;
    final resolved = PatientMedication(
      id: docId,
      patientId: medication.patientId,
      pharmacistId: medication.pharmacistId,
      treatmentPlanId: medication.treatmentPlanId,
      medicineId: medication.medicineId,
      medicineName: medication.medicineName,
      dosage: medication.dosage,
      frequency: medication.frequency,
      route: medication.route,
      instructions: medication.instructions,
      startDate: medication.startDate,
      endDate: medication.endDate,
      isActive: medication.isActive,
      remainingQuantity: medication.remainingQuantity,
      refillThreshold: medication.refillThreshold,
      refillsRemaining: medication.refillsRemaining,
      createdAt: medication.createdAt ?? DateTime.now(),
      updatedAt: DateTime.now(),
    );
    final opId = 'med_$docId';
    final outbox = _outbox;
    if (outbox != null && resolved.patientId.isNotEmpty) {
      await outbox.enqueue(
        id: opId,
        type: OutboxOpType.upsertMedication,
        docId: docId,
        payload: _medToJsonPayload(resolved),
        uidOverride: resolved.patientId,
        isNew: isNew || medication.id.isEmpty,
      );
      unawaited(outbox.processQueue());
      return docId;
    }
    await _medications.doc(docId).set({
      ...resolved.toMap(),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    return docId;
  }

  /// Fetches live reminders & medications once (respecting outbox tombstones)
  /// for orphan OS alarm reconciliation on launch.
  Future<({List<MedicationReminder> reminders, List<PatientMedication> meds})>
      fetchRemindersAndMedicationsForReconcile(String patientId) async {
    final results = await Future.wait([
      _reminders
          .where('patientId', isEqualTo: patientId)
          .get()
          .timeout(const Duration(seconds: 8)),
      _medications
          .where('patientId', isEqualTo: patientId)
          .get()
          .timeout(const Duration(seconds: 8)),
    ]);
    final serverReminders = results[0]
        .docs
        .map((d) => MedicationReminder.fromMap(d.data(), d.id))
        .toList();
    final serverMeds = results[1]
        .docs
        .map((d) => PatientMedication.fromMap(d.data(), d.id))
        .toList();
    return (
      reminders: mergeReminders(patientId, serverReminders),
      meds: mergePatientMedications(patientId, serverMeds),
    );
  }

  /// Saves a medication locally first, then attempts direct Firestore sync.
  /// Reports honest [OutboxOpOutcome] (`synced`, `queuedQuota`, `queuedOffline`)
  /// and throws on permanent rules rejection (`permission-denied`).
  Future<({String id, OutboxOpOutcome outcome})> savePatientMedicationWithStatus(
    PatientMedication medication, {
    bool isNew = false,
  }) async {
    final docId = medication.id.isEmpty ? _medications.doc().id : medication.id;
    final resolved = PatientMedication(
      id: docId,
      patientId: medication.patientId,
      pharmacistId: medication.pharmacistId,
      treatmentPlanId: medication.treatmentPlanId,
      medicineId: medication.medicineId,
      medicineName: medication.medicineName,
      dosage: medication.dosage,
      frequency: medication.frequency,
      route: medication.route,
      instructions: medication.instructions,
      startDate: medication.startDate,
      endDate: medication.endDate,
      isActive: medication.isActive,
      remainingQuantity: medication.remainingQuantity,
      refillThreshold: medication.refillThreshold,
      refillsRemaining: medication.refillsRemaining,
      createdAt: medication.createdAt ?? DateTime.now(),
      updatedAt: DateTime.now(),
    );
    final opId = 'med_$docId';
    final outbox = _outbox;
    if (outbox != null && resolved.patientId.isNotEmpty) {
      await outbox.enqueue(
        id: opId,
        type: OutboxOpType.upsertMedication,
        docId: docId,
        payload: _medToJsonPayload(resolved),
        uidOverride: resolved.patientId,
        isNew: isNew || medication.id.isEmpty,
      );
    }
    try {
      await _medications.doc(docId).set({
        ...resolved.toMap(),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      // Guard against a concurrent delete arriving while this direct write was in flight.
      if (outbox?.isMedicationDeleted(docId) == true) {
        unawaited(outbox?.processQueue());
        return (id: docId, outcome: OutboxOpOutcome.queuedOffline);
      }
      await outbox?.markSyncedExternally(opId);
      return (id: docId, outcome: OutboxOpOutcome.synced);
    } catch (e) {
      if (OfflineOutboxService.isPermanentRulesError(e)) {
        await outbox?.markFailedExternally(opId, e);
        rethrow;
      }
      if (OfflineOutboxService.isQuotaError(e)) {
        unawaited(outbox?.processQueue());
        return (id: docId, outcome: OutboxOpOutcome.queuedQuota);
      }
      unawaited(outbox?.processQueue());
      return (id: docId, outcome: OutboxOpOutcome.queuedOffline);
    }
  }

  Future<void> deletePatientMedication(
    String medicationId, {
    String? patientId,
  }) async {
    final outbox = _outbox;
    final uid = patientId ?? outbox?.currentUid ?? '';
    if (outbox != null && uid.isNotEmpty) {
      await outbox.enqueue(
        id: 'delmed_$medicationId',
        type: OutboxOpType.deleteMedication,
        docId: medicationId,
        payload: const {},
        uidOverride: uid,
      );
      unawaited(outbox.processQueue());
      return;
    }
    await _medications.doc(medicationId).delete();
  }

  Future<void> decrementRemainingQuantity(String medicationId) async {
    if (medicationId.isEmpty) return;
    await _db.runTransaction((tx) async {
      final ref = _medications.doc(medicationId);
      final snap = await tx.get(ref);
      final data = snap.data();
      if (!snap.exists || data == null) return;
      final current = (data['remainingQuantity'] as num?)?.toInt() ?? 0;
      if (current > 0) {
        tx.update(ref, {
          'remainingQuantity': current - 1,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
    });
  }

  // ---------------- Reminders ----------------

  Stream<List<MedicationReminder>> watchReminders(String patientId) {
    if (patientId.isEmpty) return Stream.value(const []);
    final base = _cached('reminders:$patientId', () => _reminders
        .where('patientId', isEqualTo: patientId)
        .snapshots()
        .map(
          (snap) => snap.docs
              .map((doc) => MedicationReminder.fromMap(doc.data(), doc.id))
              .toList(),
        ));
    return _withOutbox(
      base,
      (server) => mergeReminders(patientId, server),
      initialSeed: () => mergeReminders(patientId, const []),
    );
  }

  List<MedicationReminder> mergeReminders(
    String patientId,
    List<MedicationReminder> server,
  ) {
    final outbox = _outbox;
    if (outbox == null || outbox.currentUid != patientId) return server;
    final byId = <String, MedicationReminder>{};
    for (final r in server) {
      if (outbox.isReminderDeleted(r.id)) continue;
      byId[r.id] = r;
    }
    for (final entry in outbox.localReminders.entries) {
      if (outbox.isReminderDeleted(entry.key)) continue;
      final map = entry.value;
      byId[entry.key] = MedicationReminder(
        id: entry.key,
        patientId: (map['patientId'] as String?) ?? '',
        medicationId: (map['medicationId'] as String?) ?? '',
        medicineName: (map['medicineName'] as String?) ?? '',
        dosage: (map['dosage'] as String?) ?? '',
        scheduledTimes: List<String>.from(
          (map['scheduledTimes'] as List?) ?? const <String>[],
        ),
        daysOfWeek: List<int>.from(
          ((map['daysOfWeek'] as List?) ?? const <int>[1, 2, 3, 4, 5, 6, 7])
              .map((e) => (e as num).toInt()),
        ),
        isEnabled: (map['isEnabled'] as bool?) ?? true,
        createdAt: map['createdAtIso'] != null
            ? DateTime.tryParse(map['createdAtIso'] as String)
            : null,
      );
    }
    return byId.values.toList();
  }

  Future<String> saveReminder(
    MedicationReminder reminder, {
    bool isNew = false,
  }) async {
    final docId = reminder.id.isEmpty ? _reminders.doc().id : reminder.id;
    final resolved = MedicationReminder(
      id: docId,
      patientId: reminder.patientId,
      medicationId: reminder.medicationId,
      medicineName: reminder.medicineName,
      dosage: reminder.dosage,
      scheduledTimes: reminder.scheduledTimes,
      daysOfWeek: reminder.daysOfWeek,
      isEnabled: reminder.isEnabled,
      createdAt: reminder.createdAt ?? DateTime.now(),
    );
    final outbox = _outbox;
    if (outbox != null && resolved.patientId.isNotEmpty) {
      await outbox.enqueue(
        id: 'rem_$docId',
        type: OutboxOpType.upsertReminder,
        docId: docId,
        payload: {
          'patientId': resolved.patientId,
          'medicationId': resolved.medicationId,
          'medicineName': resolved.medicineName,
          'dosage': resolved.dosage,
          'scheduledTimes': resolved.scheduledTimes,
          'daysOfWeek': resolved.daysOfWeek,
          'isEnabled': resolved.isEnabled,
          if (resolved.createdAt != null)
            'createdAtIso': resolved.createdAt!.toIso8601String(),
        },
        uidOverride: resolved.patientId,
        isNew: isNew || reminder.id.isEmpty,
      );
      unawaited(outbox.processQueue());
      return docId;
    }
    await _reminders.doc(docId).set(resolved.toMap(), SetOptions(merge: true));
    return docId;
  }

  Future<void> deleteReminder(
    String reminderId, {
    String? patientId,
  }) async {
    final outbox = _outbox;
    final uid = patientId ?? outbox?.currentUid ?? '';
    if (outbox != null && uid.isNotEmpty) {
      await outbox.enqueue(
        id: 'delrem_$reminderId',
        type: OutboxOpType.deleteReminder,
        docId: reminderId,
        payload: const {},
        uidOverride: uid,
      );
      unawaited(outbox.processQueue());
      return;
    }
    await _reminders.doc(reminderId).delete();
    await deletePendingTodayDoseLogs(reminderId);
  }

  /// Ensures today's pending dose log entries match [reminder] when enabled,
  /// and removes uncompleted pending entries for today if disabled.
  Future<void> syncTodayDoseLogsForReminder(MedicationReminder reminder) async {
    if (reminder.id.isEmpty || reminder.patientId.isEmpty) return;
    final now = DateTime.now();
    if (!reminder.isEnabled) {
      await deletePendingTodayDoseLogs(reminder.id, patientId: reminder.patientId);
      return;
    }

    final existingSnap = await _doseLogs
        .where('patientId', isEqualTo: reminder.patientId)
        .where('reminderId', isEqualTo: reminder.id)
        .get();
    final existingById = {
      for (final doc in existingSnap.docs) doc.id: doc,
    };

    final batch = _db.batch();
    var writeCount = 0;

    final expectedIds = <String>{};
    for (final rawTime in reminder.scheduledTimes) {
      final norm = DailyDosePlanner.normalizeTime(rawTime);
      final docId = DailyDosePlanner.slotLogId(reminder.id, now, norm);
      expectedIds.add(docId);
      final parts = norm.split(':');
      final h = int.tryParse(parts[0]) ?? 8;
      final m = int.tryParse(parts[1]) ?? 0;
      final scheduledAt = DateTime(now.year, now.month, now.day, h, m);

      final ref = _doseLogs.doc(docId);
      final existingDoc = existingById[docId];
      if (existingDoc == null) {
        batch.set(
          ref,
          DoseLog(
            id: docId,
            patientId: reminder.patientId,
            medicationId: reminder.medicationId,
            reminderId: reminder.id,
            medicineName: reminder.medicineName,
            scheduledAt: scheduledAt,
            status: DoseStatus.pending,
            notes: norm,
          ).toMap(),
        );
        writeCount++;
      } else {
        final data = existingDoc.data();
        final existingScheduled = (data['scheduledAt'] as Timestamp?)?.toDate();
        final unchanged = data['status'] == DoseStatus.pending.name &&
            data['medicineName'] == reminder.medicineName &&
            data['medicationId'] == reminder.medicationId &&
            data['notes'] == norm &&
            existingScheduled == scheduledAt;
        if (data['status'] == DoseStatus.pending.name && !unchanged) {
          batch.set(ref, {
            'medicineName': reminder.medicineName,
            'medicationId': reminder.medicationId,
            'scheduledAt': Timestamp.fromDate(scheduledAt),
            'notes': norm,
          }, SetOptions(merge: true));
          writeCount++;
        }
      }
    }

    // Remove stale pending slots for this reminder that were removed in edit
    for (final doc in existingSnap.docs) {
      final data = doc.data();
      final scheduled = (data['scheduledAt'] as Timestamp?)?.toDate();
      if (data['status'] == DoseStatus.pending.name &&
          scheduled != null &&
          DailyDosePlanner.isSameDay(scheduled, now) &&
          !expectedIds.contains(doc.id)) {
        batch.delete(doc.reference);
        writeCount++;
      }
    }

    if (writeCount > 0) {
      await batch.commit();
    }
  }

  Future<void> deletePendingTodayDoseLogs(
    String reminderId, {
    String? patientId,
  }) async {
    if (reminderId.isEmpty) return;
    final now = DateTime.now();
    Query<Map<String, dynamic>> query =
        _doseLogs.where('reminderId', isEqualTo: reminderId);
    if (patientId != null && patientId.isNotEmpty) {
      query = _doseLogs
          .where('patientId', isEqualTo: patientId)
          .where('reminderId', isEqualTo: reminderId);
    }
    final snap = await query.get();
    final batch = _db.batch();
    var deletes = 0;
    for (final doc in snap.docs) {
      final data = doc.data();
      final scheduled = (data['scheduledAt'] as Timestamp?)?.toDate();
      if (data['status'] == DoseStatus.pending.name &&
          (scheduled == null || DailyDosePlanner.isSameDay(scheduled, now))) {
        batch.delete(doc.reference);
        deletes++;
      }
    }
    if (deletes > 0) {
      await batch.commit();
    }
  }

  // ---------------- Dose Logs ----------------

  Stream<List<DoseLog>> watchDoseLogs(String patientId) {
    if (patientId.isEmpty) return Stream.value(const []);
    return _cached('doseLogs:$patientId', () => _doseLogs
        .where('patientId', isEqualTo: patientId)
        .snapshots()
        .map((snap) {
      final list = snap.docs
          .map((doc) => DoseLog.fromMap(doc.data(), doc.id))
          .toList();
      list.sort((a, b) {
        final at = a.takenAt ?? a.scheduledAt ?? DateTime(2000);
        final bt = b.takenAt ?? b.scheduledAt ?? DateTime(2000);
        return bt.compareTo(at);
      });
      return list;
    }));
  }

  Future<String> logDose(DoseLog doseLog) async {
    final doseRef = doseLog.id.isEmpty
        ? _doseLogs.doc()
        : _doseLogs.doc(doseLog.id);

    // Check idempotency before writing so double-taps/retries never decrement twice.
    var alreadyTaken = false;
    if (doseLog.id.isNotEmpty) {
      try {
        final existing = await doseRef.get();
        if (existing.exists &&
            existing.data()?['status'] == DoseStatus.taken.name) {
          alreadyTaken = true;
        }
      } catch (_) {
        // Ignore read failure; create/merge below handles both new & existing logs.
      }
    }

    String writtenId = doseRef.id;
    try {
      await doseRef.set(doseLog.toMap(), SetOptions(merge: true));
    } catch (e) {
      // If an orphaned legacy doseLog doc had a mismatched owner, create a fresh
      // patient-owned log doc so recording the dose never fails.
      if (e.toString().toLowerCase().contains('permission-denied') &&
          doseLog.id.isNotEmpty) {
        final freshRef = _doseLogs.doc();
        writtenId = freshRef.id;
        await freshRef.set(doseLog.toMap());
      } else {
        rethrow;
      }
    }

    // Inventory decrement is best-effort and isolated from dose logging: missing,
    // deleted, catalog-referenced, or zero-quantity meds never block Mark Taken.
    if (doseLog.status == DoseStatus.taken &&
        doseLog.medicationId.isNotEmpty &&
        !alreadyTaken) {
      try {
        await decrementRemainingQuantity(doseLog.medicationId);
      } catch (e) {
        debugPrint(
          '[FirestoreService] Skipping inventory decrement for ${doseLog.medicationId}: $e',
        );
      }
    }

    return writtenId;
  }

  // ---------------- Prescriptions ----------------

  Stream<List<Prescription>> watchPrescriptions(String patientId) {
    return _prescriptions
        .where('patientId', isEqualTo: patientId)
        .snapshots()
        .map(
          (snap) => snap.docs
              .map((doc) => Prescription.fromMap(doc.data(), doc.id))
              .toList(),
        );
  }

  Future<void> savePrescription(Prescription prescription) async {
    final docRef = prescription.id.isEmpty
        ? _prescriptions.doc()
        : _prescriptions.doc(prescription.id);
    await docRef.set(prescription.toMap(), SetOptions(merge: true));
  }

  // ---------------- Notifications ----------------

  Stream<List<AppNotification>> watchNotifications(String userId) {
    if (userId.isEmpty) return Stream.value(const []);
    final base = _cached(
      'notifications:$userId',
      () => _notifications
          .where('userId', isEqualTo: userId)
          .snapshots()
          .map(
            (snap) => snap.docs
                .map((doc) => AppNotification.fromMap(doc.data(), doc.id))
                .toList(),
          ),
    );
    return _withOutbox(
      base,
      (server) => mergeNotifications(userId, server),
    );
  }

  List<AppNotification> mergeNotifications(
    String userId,
    List<AppNotification> server,
  ) {
    final outbox = _outbox;
    if (outbox == null || outbox.currentUid != userId) return server;
    return server
        .where((n) => !outbox.isNotificationDeleted(n.id))
        .toList();
  }

  Future<void> markNotificationRead(String notificationId) async {
    await _notifications.doc(notificationId).update({'isRead': true});
  }

  Future<void> deleteNotification(
    String notificationId, {
    required String userId,
  }) async {
    if (notificationId.isEmpty || userId.isEmpty) return;
    final outbox = _outbox;
    if (outbox != null) {
      await outbox.enqueue(
        id: 'delnotif_$notificationId',
        type: OutboxOpType.deleteNotification,
        docId: notificationId,
        payload: const {},
        uidOverride: userId,
      );
      unawaited(outbox.processQueue());
      return;
    }
    await _notifications.doc(notificationId).delete();
  }

  Future<void> clearAllNotifications(
    String userId,
    List<String> notificationIds,
  ) async {
    if (userId.isEmpty || notificationIds.isEmpty) return;
    final cleanIds = notificationIds.where((id) => id.isNotEmpty).toList();
    if (cleanIds.isEmpty) return;
    final outbox = _outbox;
    if (outbox != null) {
      await outbox.enqueue(
        id: 'clearnotifs_${userId}_${DateTime.now().microsecondsSinceEpoch}',
        type: OutboxOpType.clearNotifications,
        docId: userId,
        payload: {'ids': cleanIds},
        uidOverride: userId,
      );
      unawaited(outbox.processQueue());
      return;
    }
    final batch = _db.batch();
    for (final id in cleanIds) {
      batch.delete(_notifications.doc(id));
    }
    await batch.commit();
  }

  // ---------------- AI Chat History ----------------

  Stream<List<AiChatMessage>> watchAiMessages(String uid) {
    if (uid.isEmpty) return Stream.value(const []);
    return _cached(
      'aiMessages:$uid',
      () => _users
          .doc(uid)
          .collection('aiMessages')
          .orderBy('timestamp')
          .snapshots()
          .map(
            (snap) => snap.docs
                .map((doc) => AiChatMessage.fromMap(doc.data(), doc.id))
                .toList(),
          ),
    );
  }

  Future<void> saveAiMessage(String uid, AiChatMessage message) async {
    if (uid.isEmpty) return;
    final col = _users.doc(uid).collection('aiMessages');
    final ref = message.id.isNotEmpty ? col.doc(message.id) : col.doc();
    await ref.set(message.toMap());
  }

  Future<void> clearAiMessages(String uid) async {
    if (uid.isEmpty) return;
    final snap = await _users.doc(uid).collection('aiMessages').get();
    final batch = _db.batch();
    for (final doc in snap.docs) {
      batch.delete(doc.reference);
    }
    await batch.commit();
  }

  // ---------------- Multi-Conversation AI Chats ----------------

  Stream<List<AiConversation>> watchAiConversations(String uid) {
    if (uid.isEmpty) return Stream.value(const []);
    final base = _cached(
      'aiConvs:$uid',
      () => _users
          .doc(uid)
          .collection('aiConversations')
          .orderBy('updatedAt', descending: true)
          .snapshots()
          .map(
            (snap) => snap.docs
                .map((d) => AiConversation.fromMap(d.data(), d.id))
                .toList(),
          ),
    );
    return _withOutbox(
      base,
      (server) {
        final outbox = _outbox;
        if (outbox == null || outbox.currentUid != uid) return server;
        final filtered = server
            .where((c) => !outbox.isAiConversationDeleted(c.id))
            .toList();
        return filtered;
      },
    );
  }

  Stream<List<AiChatMessage>> watchAiConversationMessages(
    String uid,
    String conversationId,
  ) {
    if (uid.isEmpty || conversationId.isEmpty) return Stream.value(const []);
    final base = _cached(
      'aiConvMsgs:$uid:$conversationId',
      () => _users
          .doc(uid)
          .collection('aiConversations')
          .doc(conversationId)
          .collection('messages')
          .orderBy('timestamp')
          .snapshots()
          .map(
            (snap) => snap.docs
                .map((d) => AiChatMessage.fromMap(d.data(), d.id))
                .toList(),
          ),
    );
    return _withOutbox(
      base,
      (server) => mergeAiMessages(uid, conversationId, server),
      initialSeed: () => mergeAiMessages(uid, conversationId, const []),
    );
  }

  List<AiChatMessage> mergeAiMessages(
    String uid,
    String conversationId,
    List<AiChatMessage> server,
  ) {
    final outbox = _outbox;
    if (outbox == null || outbox.currentUid != uid) return server;
    if (outbox.isAiConversationDeleted(conversationId)) return const [];
    final byId = <String, AiChatMessage>{};
    for (final m in server) {
      if (outbox.isAiMessageDeleted(m.id)) continue;
      byId[m.id] = m;
    }
    for (final entry in outbox.localAiMessages.entries) {
      final map = entry.value;
      if (map['conversationId'] != conversationId) continue;
      if (outbox.isAiMessageDeleted(entry.key)) continue;
      byId.putIfAbsent(
        entry.key,
        () => AiChatMessage(
          id: entry.key,
          isUser: (map['isUser'] as bool?) ?? true,
          content: (map['content'] as String?) ?? '',
          disclaimer: map['disclaimer'] as String?,
          timestamp: DateTime.tryParse((map['timestampIso'] as String?) ?? '') ??
              DateTime.now(),
          provider: map['provider'] as String?,
          model: map['model'] as String?,
        ),
      );
    }
    final list = byId.values.toList()
      ..sort((a, b) => a.timestamp.compareTo(b.timestamp));
    return list;
  }

  String newAiConversationId(String uid) {
    return _users.doc(uid).collection('aiConversations').doc().id;
  }

  Future<AiConversation> createAiConversation(
    String uid, {
    String title = 'New Conversation',
  }) async {
    final now = DateTime.now();
    final ref = _users.doc(uid).collection('aiConversations').doc();
    final conv = AiConversation(
      id: ref.id,
      title: title,
      createdAt: now,
      updatedAt: now,
      messageCount: 0,
      lastMessagePreview: '',
    );
    await ref.set(conv.toMap());
    return conv;
  }

  Future<void> renameAiConversation(
    String uid,
    String conversationId,
    String newTitle,
  ) async {
    final clean = newTitle.trim();
    if (uid.isEmpty || conversationId.isEmpty || clean.isEmpty) return;
    await _users
        .doc(uid)
        .collection('aiConversations')
        .doc(conversationId)
        .update({'title': clean, 'updatedAt': FieldValue.serverTimestamp()});
  }

  Future<void> deleteAiConversation(String uid, String conversationId) async {
    if (uid.isEmpty || conversationId.isEmpty) return;
    final outbox = _outbox;
    if (outbox != null) {
      await outbox.enqueue(
        id: 'delconv_$conversationId',
        type: OutboxOpType.deleteAiConversation,
        docId: conversationId,
        payload: {'conversationId': conversationId},
        uidOverride: uid,
      );
      unawaited(outbox.processQueue());
      return;
    }
    await _deleteAiConversationDirect(uid, conversationId);
  }

  Future<void> _deleteAiConversationDirect(
    String uid,
    String conversationId,
  ) async {
    final convRef =
        _users.doc(uid).collection('aiConversations').doc(conversationId);
    final msgsSnap = await convRef.collection('messages').get();
    final batch = _db.batch();
    for (final doc in msgsSnap.docs) {
      batch.delete(doc.reference);
    }
    batch.delete(convRef);
    await batch.commit();
  }

  Future<void> deleteAiMessagePair({
    required String uid,
    required String conversationId,
    required List<String> messageIds,
  }) async {
    if (uid.isEmpty || conversationId.isEmpty || messageIds.isEmpty) return;
    final outbox = _outbox;
    final pairKey = messageIds.join('_');
    if (outbox != null) {
      await outbox.enqueue(
        id: 'delaimsg_$pairKey',
        type: OutboxOpType.deleteAiMessagePair,
        docId: conversationId,
        payload: {
          'conversationId': conversationId,
          'messageIds': messageIds,
        },
        uidOverride: uid,
      );
      unawaited(outbox.processQueue());
      return;
    }
    await _deleteAiMessagePairDirect(uid, conversationId, messageIds);
  }

  Future<void> _deleteAiMessagePairDirect(
    String uid,
    String conversationId,
    List<String> messageIds,
  ) async {
    final convRef =
        _users.doc(uid).collection('aiConversations').doc(conversationId);
    final batch = _db.batch();
    for (final id in messageIds) {
      if (id.isNotEmpty) batch.delete(convRef.collection('messages').doc(id));
    }
    batch.set(
      convRef,
      {
        'messageCount': FieldValue.increment(-messageIds.length),
        'updatedAt': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );
    await batch.commit();
  }

  Future<void> saveAiConversationMessage(
    String uid,
    String conversationId,
    AiChatMessage message, {
    bool isArabic = false,
    bool isNewConversation = false,
    MedicineAiContext? medicineContext,
  }) async {
    if (uid.isEmpty || conversationId.isEmpty) return;
    final convRef =
        _users.doc(uid).collection('aiConversations').doc(conversationId);
    final msgRef = message.id.isNotEmpty
        ? convRef.collection('messages').doc(message.id)
        : convRef.collection('messages').doc();

    final preview = message.content.replaceAll(RegExp(r'\s+'), ' ').trim();
    final shortPreview =
        preview.length <= 90 ? preview : '${preview.substring(0, 90)}…';
    final now = DateTime.now();

    final batch = _db.batch();
    if (isNewConversation) {
      batch.set(convRef, {
        'title': message.isUser
            ? AiConversation.autoTitleFromText(message.content,
                isArabic: isArabic)
            : (isArabic ? 'محادثة جديدة' : 'New Conversation'),
        'createdAt': Timestamp.fromDate(now),
        'updatedAt': Timestamp.fromDate(now),
        'messageCount': 1,
        'lastMessagePreview': shortPreview,
        if (medicineContext != null)
          'medicineContext': medicineContext.toMap(),
      });
    } else {
      batch.set(
        convRef,
        {
          'updatedAt': Timestamp.fromDate(now),
          'messageCount': FieldValue.increment(1),
          'lastMessagePreview': shortPreview,
        },
        SetOptions(merge: true),
      );
    }
    batch.set(msgRef, message.toMap());
    await batch.commit();
  }

  /// Idempotently migrates legacy `users/{uid}/aiMessages` into a single
  /// `aiConversations/legacy_migrated` conversation WITHOUT deleting legacy data.
  Future<String?> migrateLegacyAiMessagesIfNeeded(
    String uid, {
    bool isArabic = false,
  }) async {
    if (uid.isEmpty) return null;
    const legacyConvId = 'legacy_migrated';
    final convRef =
        _users.doc(uid).collection('aiConversations').doc(legacyConvId);
    final existingConv = await convRef.get();
    if (existingConv.exists) return legacyConvId;

    final legacySnap = await _users
        .doc(uid)
        .collection('aiMessages')
        .orderBy('timestamp')
        .get();
    if (legacySnap.docs.isEmpty) return null;

    final msgs = legacySnap.docs
        .map((d) => AiChatMessage.fromMap(d.data(), d.id))
        .toList();
    final firstUser = msgs.firstWhere(
      (m) => m.isUser,
      orElse: () => msgs.first,
    );
    final lastMsg = msgs.last;
    final preview = lastMsg.content.replaceAll(RegExp(r'\s+'), ' ').trim();
    final batch = _db.batch();
    batch.set(convRef, {
      'title': AiConversation.autoTitleFromText(firstUser.content,
          isArabic: isArabic),
      'createdAt': Timestamp.fromDate(msgs.first.timestamp),
      'updatedAt': Timestamp.fromDate(lastMsg.timestamp),
      'messageCount': msgs.length,
      'lastMessagePreview':
          preview.length <= 90 ? preview : '${preview.substring(0, 90)}â€¦',
    });
    for (final m in msgs) {
      batch.set(convRef.collection('messages').doc(m.id), m.toMap());
    }
    await batch.commit();
    return legacyConvId;
  }

  // ---------------- Saved Interactions ----------------

  Stream<List<SavedInteraction>> watchSavedInteractions(String uid) {
    if (uid.isEmpty) return Stream.value(const []);
    return _cached(
      'savedInteractions:$uid',
      () => _users
          .doc(uid)
          .collection('savedInteractions')
          .orderBy('createdAt', descending: true)
          .snapshots()
          .map(
            (snap) => snap.docs
                .map((d) => SavedInteraction.fromMap(d.data(), d.id))
                .toList(),
          ),
    );
  }

  Future<String> saveInteraction(String uid, SavedInteraction item) async {
    final col = _users.doc(uid).collection('savedInteractions');
    final ref = item.id.isNotEmpty ? col.doc(item.id) : col.doc();
    await ref.set(item.toMap());
    return ref.id;
  }

  Future<void> deleteSavedInteraction(String uid, String id) async {
    if (uid.isEmpty || id.isEmpty) return;
    await _users.doc(uid).collection('savedInteractions').doc(id).delete();
  }

  // ---------------- Saved Prescriptions (metadata only) ----------------

  Stream<List<SavedPrescription>> watchSavedPrescriptions(String uid) {
    if (uid.isEmpty) return Stream.value(const []);
    final base = _cached(
      'savedPrescriptions:$uid',
      () => _users
          .doc(uid)
          .collection('savedPrescriptions')
          .orderBy('createdAt', descending: true)
          .snapshots()
          .map(
            (snap) => snap.docs
                .map((d) => SavedPrescription.fromMap(d.data(), d.id))
                .toList(),
          ),
    );
    return _withOutbox(
      base,
      (server) => mergeSavedPrescriptions(uid, server),
      initialSeed: () => mergeSavedPrescriptions(uid, const []),
    );
  }

  List<SavedPrescription> mergeSavedPrescriptions(
    String uid,
    List<SavedPrescription> server,
  ) {
    final outbox = _outbox;
    if (outbox == null || outbox.currentUid != uid) return server;
    final byId = <String, SavedPrescription>{
      for (final p in server) p.id: p,
    };
    for (final entry in outbox.localPrescriptions.entries) {
      final map = entry.value;
      byId.putIfAbsent(
        entry.key,
        () => SavedPrescription(
          id: entry.key,
          localImageName: (map['localImageName'] as String?) ?? '',
          rawText: (map['rawText'] as String?) ?? '',
          items: List<String>.from((map['items'] as List?) ?? const <String>[]),
          notes: (map['notes'] as String?) ?? '',
          isDraft: (map['isDraft'] as bool?) ?? false,
          verifiedByPharmacist: (map['verifiedByPharmacist'] as bool?) ?? false,
          verifiedByName: (map['verifiedByName'] as String?) ?? '',
          createdAt: DateTime.tryParse((map['createdAtIso'] as String?) ?? '') ??
              DateTime.now(),
        ),
      );
    }
    final list = byId.values.toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  Future<String> saveSavedPrescription(String uid, SavedPrescription item) async {
    final col = _users.doc(uid).collection('savedPrescriptions');
    final docId = item.id.isNotEmpty ? item.id : col.doc().id;
    final outbox = _outbox;
    if (outbox != null && uid.isNotEmpty) {
      await outbox.enqueue(
        id: 'rx_$docId',
        type: OutboxOpType.savePrescription,
        docId: docId,
        payload: {
          'localImageName': item.localImageName,
          'rawText': item.rawText,
          'items': item.items,
          'notes': item.notes,
          'isDraft': item.isDraft,
          'verifiedByPharmacist': item.verifiedByPharmacist,
          'verifiedByName': item.verifiedByName,
          'createdAtIso': item.createdAt.toIso8601String(),
        },
        uidOverride: uid,
      );
      unawaited(outbox.processQueue());
      return docId;
    }
    await col.doc(docId).set(item.toMap());
    return docId;
  }

  Future<void> deleteSavedPrescription(String uid, String id) async {
    if (uid.isEmpty || id.isEmpty) return;
    await _users.doc(uid).collection('savedPrescriptions').doc(id).delete();
  }

  // ---------------- Invite Codes & Linking ----------------

  Stream<List<InviteCode>> watchInviteCodes(String pharmacistId) {
    if (pharmacistId.isEmpty) return Stream.value(const []);
    return _cached(
      'inviteCodes:$pharmacistId',
      () => _inviteCodes
          .where('pharmacistId', isEqualTo: pharmacistId)
          .snapshots()
          .map((snap) {
        final list = snap.docs
            .map((doc) => InviteCode.fromMap(doc.data(), doc.id))
            .toList();
        list.sort((a, b) => (b.createdAt ?? DateTime(2000))
            .compareTo(a.createdAt ?? DateTime(2000)));
        return list;
      }),
    );
  }

  Future<InviteCode> generateInviteCode({
    required AppUser pharmacist,
    int validHours = 72,
  }) async {
    final clampedHours = validHours.clamp(1, 167); // strictly under 7 days
    final code = InviteCode.generateCode();
    final now = DateTime.now();
    final expiresAt = now.add(Duration(hours: clampedHours));
    final invite = InviteCode(
      code: code,
      pharmacistId: pharmacist.uid,
      pharmacistName: pharmacist.name,
      pharmacyName: pharmacist.pharmacyName ?? '',
      createdAt: now,
      expiresAt: expiresAt,
      used: false,
    );
    await _inviteCodes.doc(code).set({
      ...invite.toMap(),
      'createdAt': FieldValue.serverTimestamp(),
    });
    return invite;
  }

  Future<void> deleteInviteCode(String code) async {
    if (code.isEmpty) return;
    await _inviteCodes.doc(code).delete();
  }

  Stream<PatientProfile?> watchMyPatientProfile(String patientUid) {
    if (patientUid.isEmpty) return Stream.value(null);
    return _cached(
      'myPatientProfile:$patientUid',
      () => _patients.doc(patientUid).snapshots().map((doc) {
        final data = doc.data();
        if (!doc.exists || data == null) return null;
        return PatientProfile.fromMap(data, doc.id);
      }),
    );
  }

  /// Atomically consumes a valid single-use invite code and links [patient] to
  /// that pharmacist (satisfying Firestore `getAfter` integrity rules).
  Future<InviteCode> linkPatientWithCode({
    required AppUser patient,
    required String rawCode,
  }) async {
    final code = rawCode.trim().toUpperCase();
    if (code.length < 6) {
      throw StateError('INVALID_CODE');
    }

    final inviteRef = _inviteCodes.doc(code);
    final inviteSnap = await inviteRef.get();
    final inviteData = inviteSnap.data();
    if (!inviteSnap.exists || inviteData == null) {
      throw StateError('CODE_NOT_FOUND');
    }

    final invite = InviteCode.fromMap(inviteData, inviteSnap.id);
    if (invite.used) {
      throw StateError('CODE_USED');
    }
    if (invite.isExpired) {
      throw StateError('CODE_EXPIRED');
    }

    final patientRef = _patients.doc(patient.uid);
    final patientSnap = await patientRef.get();
    final batch = _db.batch();

    batch.update(inviteRef, {
      'used': true,
      'usedByPatientId': patient.uid,
      'usedAt': FieldValue.serverTimestamp(),
    });

    if (patientSnap.exists) {
      batch.update(patientRef, {
        'assignedPharmacistId': invite.pharmacistId,
        'assignedPharmacistName': invite.pharmacistName,
        'assignedPharmacyName': invite.pharmacyName,
        'linkedInviteCode': code,
        'linkedAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } else {
      batch.set(patientRef, {
        'patientUid': patient.uid,
        'assignedPharmacistId': invite.pharmacistId,
        'assignedPharmacistName': invite.pharmacistName,
        'assignedPharmacyName': invite.pharmacyName,
        'linkedInviteCode': code,
        'linkedAt': FieldValue.serverTimestamp(),
        'name': patient.name,
        'phone': patient.phone,
        'email': patient.email,
        'allergies': patient.allergies,
        'conditions': patient.chronicConditions,
        'notes': '',
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }

    await batch.commit();
    return invite;
  }

  /// Unlinks patient from their current pharmacist immediately revoking access.
  Future<void> unlinkPatient({required String patientId}) async {
    if (patientId.isEmpty) return;
    await _patients.doc(patientId).update({
      'assignedPharmacistId': '',
      'assignedPharmacistName': '',
      'assignedPharmacyName': '',
      'linkedInviteCode': '',
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  // ---------------- Care Chat (Linked Pairs Only) ----------------

  Stream<List<CareThread>> watchCareThreadsForPharmacist(String pharmacistId) {
    if (pharmacistId.isEmpty) return Stream.value(const []);
    return _cached(
      'careThreads:ph:$pharmacistId',
      () => _careThreads
          .where('pharmacistId', isEqualTo: pharmacistId)
          .snapshots()
          .map(
            (snap) => snap.docs
                .map((d) => CareThread.fromMap(d.data(), d.id))
                .toList(),
          ),
    );
  }

  Stream<CareThread?> watchCareThread(String threadId) {
    if (threadId.isEmpty) return Stream.value(null);
    return _cached(
      'careThread:$threadId',
      () => _careThreads.doc(threadId).snapshots().map((doc) {
        final data = doc.data();
        if (!doc.exists || data == null) return null;
        return CareThread.fromMap(data, doc.id);
      }),
    );
  }

  /// Invalidates both thread metadata and messages streams so Retry recovers cleanly.
  void invalidateCareChat(String threadId) {
    invalidateStream('careThread:$threadId');
    invalidateStream('careMsgs:$threadId');
  }

  /// Returns locally cached/pending care messages synchronously (zero network wait).
  List<CareMessage> peekCachedCareMessages(String threadId) =>
      mergeCareMessages(threadId, const []);

  Stream<List<CareMessage>> watchCareMessages(String threadId) {
    if (threadId.isEmpty) return Stream.value(const []);
    final base = _cached(
      'careMsgs:$threadId',
      () => _careThreads
          .doc(threadId)
          .collection(AppConstants.colCareMessages)
          .orderBy('createdAt')
          .snapshots()
          .map((snap) {
        final msgs = snap.docs
            .map((d) => CareMessage.fromMap(d.data(), d.id, threadId))
            .toList();
        final outbox = _outbox;
        if (outbox != null) {
          unawaited(
            outbox.cacheCareMessages(
              threadId,
              msgs
                  .map(
                    (m) => {
                      'id': m.id,
                      'senderId': m.senderId,
                      'senderRole': m.senderRole,
                      'senderName': m.senderName,
                      'text': m.text,
                      'createdAtIso': m.createdAt.toIso8601String(),
                      'deletedForEveryone': m.deletedForEveryone,
                      if (m.deletedAt != null)
                        'deletedAtIso': m.deletedAt!.toIso8601String(),
                    },
                  )
                  .toList(),
            ),
          );
        }
        return msgs;
      }),
    );
    return _withOutbox(
      base,
      (server) => mergeCareMessages(threadId, server),
      initialSeed: () => mergeCareMessages(threadId, const []),
      emitEmptySeed: _outbox?.hasCachedCareMessagesFor(threadId) ?? false,
    );
  }

  List<CareMessage> mergeCareMessages(
    String threadId,
    List<CareMessage> server,
  ) {
    final outbox = _outbox;
    if (outbox == null) return server;
    final byId = <String, CareMessage>{};
    // Seed from durable disk cache when server hasn't emitted yet.
    if (server.isEmpty) {
      for (final map in outbox.cachedCareMessagesFor(threadId)) {
        final id = (map['id'] as String?) ?? '';
        if (id.isEmpty) continue;
        final createdAt =
            DateTime.tryParse((map['createdAtIso'] as String?) ?? '') ??
                DateTime.now();
        if (outbox.isCareMessageHidden(threadId, id, createdAt)) continue;
        final deletedAll = (map['deletedForEveryone'] as bool?) ??
            outbox.isCareMessageDeletedForEveryone(id);
        byId[id] = CareMessage(
          id: id,
          threadId: threadId,
          senderId: (map['senderId'] as String?) ?? '',
          senderRole: (map['senderRole'] as String?) ?? 'patient',
          senderName: (map['senderName'] as String?) ?? '',
          text: deletedAll ? '' : ((map['text'] as String?) ?? ''),
          createdAt: createdAt,
          deletedForEveryone: deletedAll,
          deletedAt: DateTime.tryParse((map['deletedAtIso'] as String?) ?? ''),
        );
      }
    }
    for (final m in server) {
      if (outbox.isCareMessageHidden(threadId, m.id, m.createdAt)) continue;
      if (outbox.isCareMessageDeletedForEveryone(m.id)) {
        byId[m.id] = CareMessage(
          id: m.id,
          threadId: m.threadId,
          senderId: m.senderId,
          senderRole: m.senderRole,
          senderName: m.senderName,
          text: '',
          createdAt: m.createdAt,
          deletedForEveryone: true,
          deletedAt: m.deletedAt ?? DateTime.now(),
        );
      } else {
        byId[m.id] = m;
      }
    }
    for (final entry in outbox.localCareMessages.entries) {
      final map = entry.value;
      if (map['threadId'] != threadId) continue;
      final createdAt =
          DateTime.tryParse((map['createdAtIso'] as String?) ?? '') ??
              DateTime.now();
      if (outbox.isCareMessageHidden(threadId, entry.key, createdAt)) continue;
      final deletedAll = (map['deletedForEveryone'] as bool?) ??
          outbox.isCareMessageDeletedForEveryone(entry.key);
      byId.putIfAbsent(
        entry.key,
        () => CareMessage(
          id: entry.key,
          threadId: threadId,
          senderId: (map['senderId'] as String?) ?? '',
          senderRole: (map['senderRole'] as String?) ?? 'patient',
          senderName: (map['senderName'] as String?) ?? '',
          text: deletedAll ? '' : ((map['text'] as String?) ?? ''),
          createdAt: createdAt,
          deletedForEveryone: deletedAll,
        ),
      );
    }
    final list = byId.values.toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return list;
  }

  Future<void> sendCareMessage({
    required String pharmacistId,
    required String patientId,
    required String pharmacistName,
    required String patientName,
    required String pharmacyName,
    required AppUser sender,
    required String text,
    String? messageId,
  }) async {
    final clean = text.trim();
    if (clean.isEmpty) return;
    final threadId = CareThread.threadIdFor(pharmacistId, patientId);
    final msgsCol =
        _careThreads.doc(threadId).collection(AppConstants.colCareMessages);
    final msgId = (messageId != null && messageId.isNotEmpty)
        ? messageId
        : msgsCol.doc().id;
    final outbox = _outbox;
    if (outbox != null && sender.uid.isNotEmpty) {
      await outbox.enqueue(
        id: 'cmsg_$msgId',
        type: OutboxOpType.sendCareMessage,
        docId: msgId,
        payload: {
          'threadId': threadId,
          'pharmacistId': pharmacistId,
          'patientId': patientId,
          'pharmacistName': pharmacistName,
          'patientName': patientName,
          'pharmacyName': pharmacyName,
          'senderId': sender.uid,
          'senderRole': sender.role.name,
          'senderName': sender.name,
          'text': clean,
          'createdAtIso': DateTime.now().toIso8601String(),
        },
        uidOverride: sender.uid,
      );
      unawaited(outbox.processQueue());
      return;
    }

    await _sendCareMessageDirect(
      threadId: threadId,
      msgId: msgId,
      pharmacistId: pharmacistId,
      patientId: patientId,
      pharmacistName: pharmacistName,
      patientName: patientName,
      pharmacyName: pharmacyName,
      senderId: sender.uid,
      senderRole: sender.role.name,
      senderName: sender.name,
      text: clean,
    );
  }

  Future<void> _sendCareMessageDirect({
    required String threadId,
    required String msgId,
    required String pharmacistId,
    required String patientId,
    required String pharmacistName,
    required String patientName,
    required String pharmacyName,
    required String senderId,
    required String senderRole,
    required String senderName,
    required String text,
    DateTime? clientCreatedAt,
  }) async {
    final threadRef = _careThreads.doc(threadId);
    final msgRef = threadRef.collection(AppConstants.colCareMessages).doc(msgId);
    final isSenderPharmacist = senderRole == UserRole.pharmacist.name;

    final batch = _db.batch();
    batch.set(
      threadRef,
      {
        'pharmacistId': pharmacistId,
        'patientId': patientId,
        'pharmacistName': pharmacistName,
        'patientName': patientName,
        'pharmacyName': pharmacyName,
        'lastMessage': text,
        'lastSenderId': senderId,
        'lastMessageAt': FieldValue.serverTimestamp(),
        if (isSenderPharmacist)
          'unreadByPatient': FieldValue.increment(1)
        else
          'unreadByPharmacist': FieldValue.increment(1),
      },
      SetOptions(merge: true),
    );
    batch.set(msgRef, {
      'senderId': senderId,
      'senderRole': senderRole,
      'senderName': senderName,
      'text': text,
      'createdAt': clientCreatedAt != null
          ? Timestamp.fromDate(clientCreatedAt)
          : FieldValue.serverTimestamp(),
    });
    await batch.commit();
  }

  Future<void> deleteCareMessageForEveryone({
    required String uid,
    required String threadId,
    required String messageId,
  }) async {
    if (uid.isEmpty || threadId.isEmpty || messageId.isEmpty) return;
    final outbox = _outbox;
    if (outbox != null) {
      await outbox.enqueue(
        id: 'delmsg_all_$messageId',
        type: OutboxOpType.deleteCareMessageForEveryone,
        docId: messageId,
        payload: {'threadId': threadId},
        uidOverride: uid,
      );
      unawaited(outbox.processQueue());
      return;
    }
    await _careThreads
        .doc(threadId)
        .collection(AppConstants.colCareMessages)
        .doc(messageId)
        .update({
      'text': '',
      'deletedForEveryone': true,
      'deletedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> hideCareMessageForMe(String messageId) async {
    await _outbox?.hideCareMessageLocally(messageId);
  }

  Future<void> unhideCareMessageForMe(String messageId) async {
    await _outbox?.unhideCareMessageLocally(messageId);
  }

  Future<void> clearCareThreadForMe(String threadId) async {
    await _outbox?.clearCareThreadLocally(threadId, DateTime.now());
  }

  /// Marks incoming messages in [threadId] as delivered using a single
  /// thread-level watermark (avoids per-message write amplification and
  /// prevents latency-compensated `serverTimestamp()` snapshot loops).
  Future<void> markCareThreadDelivered({
    required String threadId,
    required bool isPharmacist,
    DateTime? latestPeerMessageAt,
  }) async {
    if (threadId.isEmpty) return;
    final roleKey = isPharmacist ? 'ph' : 'pt';
    final stampKey =
        '$threadId:$roleKey:${latestPeerMessageAt?.millisecondsSinceEpoch ?? 0}';
    if (_deliveredWatermarkKeys.contains(stampKey)) return;
    if (!_inFlightDeliveredThreads.add('$threadId:$roleKey')) return;
    try {
      final ref = _careThreads.doc(threadId);
      final snap = await ref.get();
      final data = snap.data();
      if (!snap.exists || data == null) return;
      if (snap.metadata.hasPendingWrites) return;
      final field = isPharmacist
          ? 'lastDeliveredToPharmacistAt'
          : 'lastDeliveredToPatientAt';
      final current = (data[field] as Timestamp?)?.toDate();
      if (current != null &&
          (latestPeerMessageAt == null || !latestPeerMessageAt.isAfter(current))) {
        _deliveredWatermarkKeys.add(stampKey);
        return;
      }
      // Mark key BEFORE updating so the local echo snapshot never re-triggers a write.
      _deliveredWatermarkKeys.add(stampKey);
      await ref.update({field: FieldValue.serverTimestamp()});
    } finally {
      _inFlightDeliveredThreads.remove('$threadId:$roleKey');
    }
  }

  Future<void> markCareThreadRead({
    required String threadId,
    required bool isPharmacist,
    DateTime? latestPeerMessageAt,
  }) async {
    if (threadId.isEmpty) return;
    final roleKey = isPharmacist ? 'ph' : 'pt';
    if (!_inFlightReadThreads.add('$threadId:$roleKey')) return;
    try {
      final ref = _careThreads.doc(threadId);
      final snap = await ref.get();
      final data = snap.data();
      if (!snap.exists || data == null) return;
      if (snap.metadata.hasPendingWrites) return;
      final unreadField = isPharmacist ? 'unreadByPharmacist' : 'unreadByPatient';
      final readField =
          isPharmacist ? 'lastReadByPharmacistAt' : 'lastReadByPatientAt';
      final deliveredField = isPharmacist
          ? 'lastDeliveredToPharmacistAt'
          : 'lastDeliveredToPatientAt';
      final unread = (data[unreadField] as num?)?.toInt() ?? 0;
      final curRead = (data[readField] as Timestamp?)?.toDate();
      final needsReadStamp = curRead == null ||
          (latestPeerMessageAt != null && latestPeerMessageAt.isAfter(curRead));
      if (unread <= 0 && !needsReadStamp) return;
      await ref.update({
        unreadField: 0,
        readField: FieldValue.serverTimestamp(),
        deliveredField: FieldValue.serverTimestamp(),
      });
    } finally {
      _inFlightReadThreads.remove('$threadId:$roleKey');
    }
  }

  // ---------------- Pharmacist Alerts ----------------

  Future<void> sendPharmacistAlert({
    required AppUser pharmacist,
    required String patientId,
    required String title,
    required String body,
    String? alertId,
  }) async {
    await sendPharmacistAlertWithStatus(
      pharmacist: pharmacist,
      patientId: patientId,
      title: title,
      body: body,
      alertId: alertId,
    );
  }

  /// Attempts to write a pharmacist alert immediately using a deterministic docId;
  /// queues in outbox ONLY on quota/offline and throws on permanent rules denial.
  Future<OutboxOpOutcome> sendPharmacistAlertWithStatus({
    required AppUser pharmacist,
    required String patientId,
    required String title,
    required String body,
    String? alertId,
  }) async {
    final docId = (alertId != null && alertId.isNotEmpty)
        ? alertId
        : 'alert_${pharmacist.uid}_${DateTime.now().microsecondsSinceEpoch}';
    final opId = 'alert_$docId';
    final cleanTitle = title.trim();
    final cleanBody = body.trim();
    final outbox = _outbox;
    if (outbox != null && pharmacist.uid.isNotEmpty) {
      await outbox.enqueue(
        id: opId,
        type: OutboxOpType.sendPharmacistAlert,
        docId: docId,
        payload: {
          'userId': patientId,
          'senderId': pharmacist.uid,
          'senderName': pharmacist.name,
          'title': cleanTitle,
          'body': cleanBody,
          'type': 'pharmacist_alert',
          'isRead': false,
        },
        uidOverride: pharmacist.uid,
      );
    }
    try {
      await _notifications.doc(docId).set({
        'userId': patientId,
        'senderId': pharmacist.uid,
        'senderName': pharmacist.name,
        'title': cleanTitle,
        'body': cleanBody,
        'type': 'pharmacist_alert',
        'isRead': false,
        'createdAt': FieldValue.serverTimestamp(),
      });
      await outbox?.markSyncedExternally(opId);
      return OutboxOpOutcome.synced;
    } catch (e) {
      if (OfflineOutboxService.isPermanentRulesError(e)) {
        await outbox?.markFailedExternally(opId, e);
        rethrow;
      }
      if (OfflineOutboxService.isQuotaError(e)) {
        return OutboxOpOutcome.queuedQuota;
      }
      return OutboxOpOutcome.queuedOffline;
    }
  }

  // ---------------- Outbox Upload & Stream Merger ----------------

  Stream<T> _withOutbox<T>(
    Stream<T> source,
    T Function(T serverData) merge, {
    T Function()? initialSeed,
    bool emitEmptySeed = false,
  }) {
    final outbox = _outbox;
    if (outbox == null) return source;
    return Stream<T>.multi((controller) {
      T? latestServer;
      var hasServer = false;

      if (initialSeed != null) {
        final seed = initialSeed();
        if (emitEmptySeed || (seed is List && seed.isNotEmpty)) {
          controller.add(seed);
        }
      }

      void emitMerged() {
        if (controller.isClosed || !hasServer) return;
        controller.add(merge(latestServer as T));
      }

      void onOutboxChanged() {
        if (controller.isClosed) return;
        if (hasServer) {
          controller.add(merge(latestServer as T));
        } else if (initialSeed != null) {
          final seed = initialSeed();
          if (emitEmptySeed || (seed is List && seed.isNotEmpty)) {
            controller.add(seed);
          }
        }
      }

      outbox.addListener(onOutboxChanged);
      final sub = source.listen(
        (data) {
          latestServer = data;
          hasServer = true;
          emitMerged();
        },
        onError: (Object err, StackTrace st) {
          if (initialSeed != null) {
            final seed = initialSeed();
            if (seed is List && seed.isNotEmpty) {
              controller.add(seed);
              return;
            }
          }
          if (!controller.isClosed) controller.addError(err, st);
        },
      );
      controller.onCancel = () {
        outbox.removeListener(onOutboxChanged);
        sub.cancel();
      };
    });
  }

  Future<void> _uploadOutboxItem(OutboxItem item) async {
    final p = item.payload;
    switch (item.type) {
      case OutboxOpType.upsertMedication:
        final med = _medFromLocal(item.docId, p);
        await _medications.doc(item.docId).set({
          ...med.toMap(),
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      case OutboxOpType.deleteMedication:
        await _medications.doc(item.docId).delete();
      case OutboxOpType.savePrescription:
        final rx = SavedPrescription(
          id: item.docId,
          localImageName: (p['localImageName'] as String?) ?? '',
          rawText: (p['rawText'] as String?) ?? '',
          items: List<String>.from((p['items'] as List?) ?? const <String>[]),
          notes: (p['notes'] as String?) ?? '',
          isDraft: (p['isDraft'] as bool?) ?? false,
          verifiedByPharmacist: (p['verifiedByPharmacist'] as bool?) ?? false,
          verifiedByName: (p['verifiedByName'] as String?) ?? '',
          createdAt: DateTime.tryParse((p['createdAtIso'] as String?) ?? '') ??
              DateTime.now(),
        );
        await _users
            .doc(item.uid)
            .collection('savedPrescriptions')
            .doc(item.docId)
            .set(rx.toMap());
      case OutboxOpType.upsertReminder:
        final rem = MedicationReminder(
          id: item.docId,
          patientId: (p['patientId'] as String?) ?? item.uid,
          medicationId: (p['medicationId'] as String?) ?? '',
          medicineName: (p['medicineName'] as String?) ?? '',
          dosage: (p['dosage'] as String?) ?? '',
          scheduledTimes: List<String>.from(
            (p['scheduledTimes'] as List?) ?? const <String>[],
          ),
          daysOfWeek: List<int>.from(
            ((p['daysOfWeek'] as List?) ?? const <int>[1, 2, 3, 4, 5, 6, 7])
                .map((e) => (e as num).toInt()),
          ),
          isEnabled: (p['isEnabled'] as bool?) ?? true,
          createdAt: DateTime.tryParse((p['createdAtIso'] as String?) ?? '') ??
              DateTime.now(),
        );
        await _reminders
            .doc(item.docId)
            .set(rem.toMap(), SetOptions(merge: true));
      case OutboxOpType.deleteReminder:
        await _reminders.doc(item.docId).delete();
        try {
          await deletePendingTodayDoseLogs(item.docId, patientId: item.uid)
              .timeout(const Duration(seconds: 5));
        } catch (_) {}
      case OutboxOpType.sendCareMessage:
        await _sendCareMessageDirect(
          threadId: (p['threadId'] as String?) ?? '',
          msgId: item.docId,
          pharmacistId: (p['pharmacistId'] as String?) ?? '',
          patientId: (p['patientId'] as String?) ?? '',
          pharmacistName: (p['pharmacistName'] as String?) ?? '',
          patientName: (p['patientName'] as String?) ?? '',
          pharmacyName: (p['pharmacyName'] as String?) ?? '',
          senderId: (p['senderId'] as String?) ?? item.uid,
          senderRole: (p['senderRole'] as String?) ?? 'patient',
          senderName: (p['senderName'] as String?) ?? '',
          text: (p['text'] as String?) ?? '',
          clientCreatedAt:
              DateTime.tryParse((p['createdAtIso'] as String?) ?? ''),
        );
      case OutboxOpType.deleteCareMessageForEveryone:
        final threadId = (p['threadId'] as String?) ?? '';
        await _careThreads
            .doc(threadId)
            .collection(AppConstants.colCareMessages)
            .doc(item.docId)
            .update({
          'text': '',
          'deletedForEveryone': true,
          'deletedAt': FieldValue.serverTimestamp(),
        });
      case OutboxOpType.sendPharmacistAlert:
        await _notifications.doc(item.docId).set({
          'userId': p['userId'],
          'senderId': p['senderId'],
          'senderName': p['senderName'],
          'title': p['title'],
          'body': p['body'],
          'type': p['type'] ?? 'pharmacist_alert',
          'isRead': false,
          'createdAt': FieldValue.serverTimestamp(),
        });
      case OutboxOpType.saveAiMessage:
        final convId = (p['conversationId'] as String?) ?? '';
        final msg = AiChatMessage(
          id: item.docId,
          isUser: (p['isUser'] as bool?) ?? true,
          content: (p['content'] as String?) ?? '',
          disclaimer: p['disclaimer'] as String?,
          timestamp: DateTime.tryParse((p['timestampIso'] as String?) ?? '') ??
              DateTime.now(),
          provider: p['provider'] as String?,
          model: p['model'] as String?,
        );
        final medCtxRaw = p['medicineContext'];
        await saveAiConversationMessage(
          item.uid,
          convId,
          msg,
          isArabic: (p['isArabic'] as bool?) ?? false,
          isNewConversation: (p['isNewConversation'] as bool?) ?? false,
          medicineContext: medCtxRaw is Map
              ? MedicineAiContext.fromMap(Map<String, dynamic>.from(medCtxRaw))
              : null,
        );
      case OutboxOpType.deleteAiConversation:
        await _deleteAiConversationDirect(item.uid, item.docId);
      case OutboxOpType.deleteAiMessagePair:
        final convId = (p['conversationId'] as String?) ?? '';
        final ids = List<String>.from(
          (p['messageIds'] as List?) ?? const <String>[],
        );
        await _deleteAiMessagePairDirect(item.uid, convId, ids);
      case OutboxOpType.deleteNotification:
        await _notifications.doc(item.docId).delete();
      case OutboxOpType.clearNotifications:
        final ids = List<String>.from(
          (p['ids'] as List?) ?? const <String>[],
        );
        final batch = _db.batch();
        for (final id in ids) {
          if (id.isNotEmpty) batch.delete(_notifications.doc(id));
        }
        await batch.commit();
    }
  }
}

class _ReplayStreamEntry<T> {
  _ReplayStreamEntry(this._create);

  final Stream<T> Function() _create;
  final Set<MultiStreamController<T>> _controllers = {};
  StreamSubscription<T>? _sub;
  T? _lastValue;
  bool _hasValue = false;
  Object? _lastError;
  StackTrace? _lastStack;
  bool _hasError = false;
  bool _disposed = false;

  late final Stream<T> stream = Stream<T>.multi((controller) {
    if (_disposed) {
      controller.close();
      return;
    }
    if (_hasValue) {
      controller.add(_lastValue as T);
    } else if (_hasError && _sub != null) {
      controller.addError(_lastError!, _lastStack);
    }
    _controllers.add(controller);
    _ensureSubscribed();
    controller.onCancel = () {
      _controllers.remove(controller);
    };
  });

  void _ensureSubscribed() {
    if (_sub != null || _disposed) return;
    _hasError = false;
    _lastError = null;
    _lastStack = null;
    _sub = _create().listen(
      (data) {
        _lastValue = data;
        _hasValue = true;
        _hasError = false;
        for (final c in List<MultiStreamController<T>>.from(_controllers)) {
          if (!c.isClosed) c.add(data);
        }
      },
      onError: (Object error, StackTrace stack) {
        _lastError = error;
        _lastStack = stack;
        _hasError = true;
        // Cloud Firestore terminates the snapshot listener after an error;
        // reset _sub so future subscribers/retries re-subscribe cleanly.
        _sub?.cancel();
        _sub = null;
        for (final c in List<MultiStreamController<T>>.from(_controllers)) {
          if (!c.isClosed) c.addError(error, stack);
        }
      },
    );
  }

  void dispose() {
    _disposed = true;
    _sub?.cancel();
    _sub = null;
    for (final c in List<MultiStreamController<T>>.from(_controllers)) {
      if (!c.isClosed) c.close();
    }
    _controllers.clear();
  }
}
