import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

enum OutboxOpType {
  upsertMedication,
  deleteMedication,
  savePrescription,
  upsertReminder,
  deleteReminder,
  sendCareMessage,
  deleteCareMessageForEveryone,
  sendPharmacistAlert,
  saveAiMessage,
  deleteAiConversation,
  deleteAiMessagePair,
  deleteNotification,
  clearNotifications,
}

enum OutboxItemStatus {
  pending,
  syncing,
  failed,
}

enum OutboxOpOutcome {
  synced,
  queuedQuota,
  queuedOffline,
  failedRules,
}

/// Durable queued write operation with client-generated idempotency ID.
class OutboxItem {
  const OutboxItem({
    required this.id,
    required this.uid,
    required this.type,
    required this.docId,
    required this.payload,
    required this.createdAt,
    required this.updatedAt,
    this.retryCount = 0,
    this.status = OutboxItemStatus.pending,
    this.errorMessage,
    this.isQuotaBlocked = false,
  });

  final String id;
  final String uid;
  final OutboxOpType type;
  final String docId;
  final Map<String, dynamic> payload;
  final DateTime createdAt;
  final DateTime updatedAt;
  final int retryCount;
  final OutboxItemStatus status;
  final String? errorMessage;
  final bool isQuotaBlocked;

  OutboxItem copyWith({
    int? retryCount,
    OutboxItemStatus? status,
    String? errorMessage,
    bool clearError = false,
    bool? isQuotaBlocked,
    DateTime? updatedAt,
  }) {
    return OutboxItem(
      id: id,
      uid: uid,
      type: type,
      docId: docId,
      payload: payload,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      retryCount: retryCount ?? this.retryCount,
      status: status ?? this.status,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      isQuotaBlocked: isQuotaBlocked ?? this.isQuotaBlocked,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'uid': uid,
        'type': type.name,
        'docId': docId,
        'payload': payload,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
        'retryCount': retryCount,
        'status': status.name,
        if (errorMessage != null) 'errorMessage': errorMessage,
        'isQuotaBlocked': isQuotaBlocked,
      };

  factory OutboxItem.fromJson(Map<String, dynamic> json) {
    final typeName = (json['type'] as String?) ?? '';
    final statusName = (json['status'] as String?) ?? '';
    return OutboxItem(
      id: (json['id'] as String?) ?? '',
      uid: (json['uid'] as String?) ?? '',
      type: OutboxOpType.values.firstWhere(
        (e) => e.name == typeName,
        orElse: () => OutboxOpType.upsertMedication,
      ),
      docId: (json['docId'] as String?) ?? '',
      payload: Map<String, dynamic>.from(
        (json['payload'] as Map?) ?? const <String, dynamic>{},
      ),
      createdAt:
          DateTime.tryParse((json['createdAt'] as String?) ?? '') ??
              DateTime.now(),
      updatedAt:
          DateTime.tryParse((json['updatedAt'] as String?) ?? '') ??
              DateTime.now(),
      retryCount: (json['retryCount'] as num?)?.toInt() ?? 0,
      status: OutboxItemStatus.values.firstWhere(
        (e) => e.name == statusName,
        orElse: () => OutboxItemStatus.pending,
      ),
      errorMessage: json['errorMessage'] as String?,
      isQuotaBlocked: (json['isQuotaBlocked'] as bool?) ?? false,
    );
  }
}

/// Abstract durable storage backend (JSON file on mobile/desktop, in-memory in tests/web).
abstract class OutboxStorageAdapter {
  Future<Map<String, dynamic>> read(String uid);
  Future<void> write(String uid, Map<String, dynamic> data);
}

class FileOutboxStorageAdapter implements OutboxStorageAdapter {
  const FileOutboxStorageAdapter();

  Future<File?> _fileFor(String uid) async {
    if (kIsWeb || uid.isEmpty) return null;
    try {
      final dir = await getApplicationDocumentsDirectory();
      final safeUid = uid.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
      return File('${dir.path}/pharma_ai_outbox_$safeUid.json');
    } catch (e) {
      debugPrint('[Outbox] _fileFor error: $e');
      return null;
    }
  }

  @override
  Future<Map<String, dynamic>> read(String uid) async {
    try {
      final f = await _fileFor(uid);
      if (f == null) return const {};
      if (await f.exists()) {
        final raw = await f.readAsString();
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          debugPrint(
            '[Outbox] Read ok uid=$uid queue=${(decoded['queue'] as List?)?.length ?? 0} deletedMeds=${(decoded['deletedMedicationIds'] as List?)?.length ?? 0} deletedRems=${(decoded['deletedReminderIds'] as List?)?.length ?? 0}',
          );
          return decoded;
        }
      }
      final bak = File('${f.path}.bak');
      if (await bak.exists()) {
        final raw = await bak.readAsString();
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          debugPrint('[Outbox] Restored from .bak for uid=$uid');
          return decoded;
        }
      }
      return const {};
    } catch (e) {
      debugPrint('[Outbox] Local read warning: $e');
      return const {};
    }
  }

  @override
  Future<void> write(String uid, Map<String, dynamic> data) async {
    try {
      final f = await _fileFor(uid);
      if (f == null) return;
      final encoded = jsonEncode(data);
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(encoded, flush: true);
      try {
        if (await f.exists()) {
          await f.copy('${f.path}.bak');
        }
        await tmp.rename(f.path);
      } catch (renameErr) {
        debugPrint('[Outbox] rename fallback: $renameErr');
        await f.writeAsString(encoded, flush: true);
      }
    } catch (e) {
      debugPrint('[Outbox] Local write warning: $e');
    }
  }
}

class MemoryOutboxStorageAdapter implements OutboxStorageAdapter {
  final Map<String, Map<String, dynamic>> _store = {};

  @override
  Future<Map<String, dynamic>> read(String uid) async =>
      Map<String, dynamic>.from(_store[uid] ?? const {});

  @override
  Future<void> write(String uid, Map<String, dynamic> data) async {
    _store[uid] = Map<String, dynamic>.from(data);
  }
}

typedef OutboxUploader = Future<void> Function(OutboxItem item);

/// Offline-first durable outbox queue + local tombstones + conflict resolver.
///
/// Conflict rules:
/// 1. Medications & Reminders: last-write-wins by `updatedAt`; deletes ALWAYS win
///    over edits (`deletedMedicationIds` / `deletedReminderIds` tombstones).
/// 2. Care Chat & Alerts: append-only ordered by `createdAt`; local pending items
///    merge cleanly with server items without being overwritten.
/// 3. Delete-for-me & Clear-chat: durable local tombstones (`hiddenMessageIds`,
///    `clearedBeforeMs`) prevent peer/server sync from resurrecting hidden msgs.
/// 4. Quota backoff: `resource-exhausted` pauses retries until `quotaBackoffUntil`
///    (next Spark reset window or backoff floor), never dropping queued writes.
class OfflineOutboxService extends ChangeNotifier {
  OfflineOutboxService({
    OutboxStorageAdapter? storage,
  }) : _storage = storage ?? const FileOutboxStorageAdapter();

  final OutboxStorageAdapter _storage;

  String _uid = '';
  bool _loaded = false;
  bool _syncing = false;
  bool _rerunRequested = false;
  bool _rerunForce = false;
  Future<void> _persistChain = Future<void>.value();
  DateTime? _quotaBackoffUntil;
  OutboxUploader? _uploader;

  final List<OutboxItem> _queue = <OutboxItem>[];

  // Local durable overlays & tombstones (survive app restarts & reboots)
  final Map<String, Map<String, dynamic>> _localMedications = {};
  final Set<String> _deletedMedicationIds = {};
  final Map<String, Map<String, dynamic>> _localReminders = {};
  final Set<String> _deletedReminderIds = {};
  final Map<String, Map<String, dynamic>> _localPrescriptions = {};
  final Map<String, Map<String, dynamic>> _localCareMessages = {};
  final Map<String, List<Map<String, dynamic>>> _cachedCareMessagesByThread = {};
  final Set<String> _deletedForEveryoneMsgIds = {};
  final Set<String> _hiddenCareMsgIds = {};
  final Map<String, int> _clearedThreadBeforeMs = {};
  final Set<String> _deletedAiConvIds = {};
  final Set<String> _deletedAiMsgIds = {};
  final Set<String> _deletedNotificationIds = {};
  final Set<String> _localOnlyDocIds = {};
  final Set<String> _dispatchedUpsertDocIds = {};
  final Map<String, Map<String, dynamic>> _localAiMessages = {};

  String get currentUid => _uid;
  bool get isLoaded => _loaded;
  bool get isSyncing => _syncing;
  DateTime? get quotaBackoffUntil => _quotaBackoffUntil;

  List<OutboxItem> get items => List<OutboxItem>.unmodifiable(_queue);
  int get pendingCount => _queue
      .where((e) => e.status == OutboxItemStatus.pending || e.status == OutboxItemStatus.syncing)
      .length;
  int get failedCount =>
      _queue.where((e) => e.status == OutboxItemStatus.failed).length;
  bool get hasQuotaPause =>
      _quotaBackoffUntil != null && DateTime.now().isBefore(_quotaBackoffUntil!);

  Set<String> get pendingDocIds => _queue
      .where((e) => e.status != OutboxItemStatus.failed)
      .map((e) => e.docId)
      .toSet();

  Map<String, OutboxItem> get failedByDocId => {
        for (final item in _queue)
          if (item.status == OutboxItemStatus.failed) item.docId: item,
      };

  void attachUploader(OutboxUploader uploader) {
    _uploader = uploader;
  }

  Future<void> initForUser(String uid) async {
    if (uid.isEmpty) {
      _clearInMemory();
      notifyListeners();
      return;
    }
    if (_uid == uid && _loaded) return;
    _clearInMemory();
    _uid = uid;
    final data = await _storage.read(uid);
    _restoreFromMap(data);
    _loaded = true;
    notifyListeners();
  }

  void _clearInMemory() {
    _uid = '';
    _loaded = false;
    _syncing = false;
    _rerunRequested = false;
    _rerunForce = false;
    _quotaBackoffUntil = null;
    _queue.clear();
    _localMedications.clear();
    _deletedMedicationIds.clear();
    _localReminders.clear();
    _deletedReminderIds.clear();
    _localPrescriptions.clear();
    _localCareMessages.clear();
    _cachedCareMessagesByThread.clear();
    _deletedForEveryoneMsgIds.clear();
    _hiddenCareMsgIds.clear();
    _clearedThreadBeforeMs.clear();
    _deletedAiConvIds.clear();
    _deletedAiMsgIds.clear();
    _deletedNotificationIds.clear();
    _localOnlyDocIds.clear();
    _dispatchedUpsertDocIds.clear();
    _localAiMessages.clear();
  }

  void _restoreFromMap(Map<String, dynamic> data) {
    final qRaw = (data['queue'] as List?) ?? const [];
    for (final raw in qRaw) {
      if (raw is Map) {
        _queue.add(OutboxItem.fromJson(Map<String, dynamic>.from(raw)));
      }
    }
    final backoffStr = data['quotaBackoffUntil'] as String?;
    _quotaBackoffUntil =
        backoffStr != null ? DateTime.tryParse(backoffStr) : null;

    _restoreMapOverlay(data['localMedications'], _localMedications);
    _restoreSet(data['deletedMedicationIds'], _deletedMedicationIds);
    _restoreMapOverlay(data['localReminders'], _localReminders);
    _restoreSet(data['deletedReminderIds'], _deletedReminderIds);
    _restoreMapOverlay(data['localPrescriptions'], _localPrescriptions);
    _restoreMapOverlay(data['localCareMessages'], _localCareMessages);
    final cachedCareRaw = data['cachedCareMessagesByThread'];
    if (cachedCareRaw is Map) {
      for (final e in cachedCareRaw.entries) {
        if (e.value is List) {
          _cachedCareMessagesByThread[e.key.toString()] = (e.value as List)
              .whereType<Map>()
              .map((m) => Map<String, dynamic>.from(m))
              .toList();
        }
      }
    }
    _restoreSet(data['deletedForEveryoneMsgIds'], _deletedForEveryoneMsgIds);
    _restoreSet(data['hiddenCareMsgIds'], _hiddenCareMsgIds);
    final clearedRaw = data['clearedThreadBeforeMs'];
    if (clearedRaw is Map) {
      for (final e in clearedRaw.entries) {
        final v = (e.value as num?)?.toInt();
        if (v != null) _clearedThreadBeforeMs[e.key.toString()] = v;
      }
    }
    _restoreSet(data['deletedAiConvIds'], _deletedAiConvIds);
    _restoreSet(data['deletedAiMsgIds'], _deletedAiMsgIds);
    _restoreSet(data['deletedNotificationIds'], _deletedNotificationIds);
    _restoreSet(data['localOnlyDocIds'], _localOnlyDocIds);
    _restoreSet(data['dispatchedUpsertDocIds'], _dispatchedUpsertDocIds);
    _restoreMapOverlay(data['localAiMessages'], _localAiMessages);
  }

  static void _restoreMapOverlay(
    dynamic raw,
    Map<String, Map<String, dynamic>> target,
  ) {
    if (raw is! Map) return;
    for (final e in raw.entries) {
      if (e.value is Map) {
        target[e.key.toString()] = Map<String, dynamic>.from(e.value as Map);
      }
    }
  }

  static void _restoreSet(dynamic raw, Set<String> target) {
    if (raw is! List) return;
    for (final item in raw) {
      final s = item?.toString() ?? '';
      if (s.isNotEmpty) target.add(s);
    }
  }

  Future<void> _persist() {
    if (_uid.isEmpty) return Future<void>.value();
    final uidSnapshot = _uid;
    // Snapshot state synchronously so concurrent _persist() calls never interleave
    // or write stale/partial JSON to disk.
    final payload = jsonDecode(jsonEncode({
      'queue': _queue.map((e) => e.toJson()).toList(),
      if (_quotaBackoffUntil != null)
        'quotaBackoffUntil': _quotaBackoffUntil!.toIso8601String(),
      'localMedications': _localMedications,
      'deletedMedicationIds': _deletedMedicationIds.toList(),
      'localReminders': _localReminders,
      'deletedReminderIds': _deletedReminderIds.toList(),
      'localPrescriptions': _localPrescriptions,
      'localCareMessages': _localCareMessages,
      'cachedCareMessagesByThread': _cachedCareMessagesByThread,
      'deletedForEveryoneMsgIds': _deletedForEveryoneMsgIds.toList(),
      'hiddenCareMsgIds': _hiddenCareMsgIds.toList(),
      'clearedThreadBeforeMs': _clearedThreadBeforeMs,
      'deletedAiConvIds': _deletedAiConvIds.toList(),
      'deletedAiMsgIds': _deletedAiMsgIds.toList(),
      'deletedNotificationIds': _deletedNotificationIds.toList(),
      'localOnlyDocIds': _localOnlyDocIds.toList(),
      'dispatchedUpsertDocIds': _dispatchedUpsertDocIds.toList(),
      'localAiMessages': _localAiMessages,
    })) as Map<String, dynamic>;

    final next = _persistChain.catchError((_) {}).then(
          (_) => _storage.write(uidSnapshot, payload),
        );
    _persistChain = next;
    return next;
  }

  /// Enqueues an idempotent operation, applying local state & conflict rules first.
  /// Pass [isNew] = true when creating a brand-new entity ID that has never been
  /// synced to Firestore yet; deleting it before its first upload cancels the
  /// pending create locally instead of issuing a delete against a non-existent
  /// server doc (which hits `resource.data` null rules -> permission-denied).
  Future<void> enqueue({
    required String id,
    required OutboxOpType type,
    required String docId,
    required Map<String, dynamic> payload,
    String? uidOverride,
    bool isNew = false,
  }) async {
    final targetUid = uidOverride ?? _uid;
    if (targetUid.isEmpty) return;
    if (_uid != targetUid || !_loaded) {
      await initForUser(targetUid);
    }

    final now = DateTime.now();
    _applyLocalEffect(type, docId, payload, now);

    if (isNew &&
        (type == OutboxOpType.upsertMedication ||
            type == OutboxOpType.upsertReminder)) {
      _localOnlyDocIds.add(docId);
    }

    // If deleting a brand-new doc whose upsert was NEVER dispatched into
    // Firestore's SDK/SQLite queue, simply drop the pending create and keep the
    // local tombstone — avoids hitting `resource.data.patientId`
    // permission-denied on a non-existent doc.
    // If the upsert WAS already dispatched (even offline, it sits in Firestore's
    // persistent SQLite mutation queue!), we MUST enqueue a matching server
    // delete so Firestore applies set -> delete in exact order.
    if (type == OutboxOpType.deleteMedication) {
      final wasLocalOnly = _localOnlyDocIds.remove(docId);
      final wasDispatched = _dispatchedUpsertDocIds.remove(docId);
      if (wasLocalOnly && !wasDispatched) {
        _queue.removeWhere(
          (e) => e.type == OutboxOpType.upsertMedication && e.docId == docId,
        );
        await _persist();
        notifyListeners();
        return;
      }
    }
    if (type == OutboxOpType.deleteReminder) {
      final wasLocalOnly = _localOnlyDocIds.remove(docId);
      final wasDispatched = _dispatchedUpsertDocIds.remove(docId);
      if (wasLocalOnly && !wasDispatched) {
        _queue.removeWhere(
          (e) => e.type == OutboxOpType.upsertReminder && e.docId == docId,
        );
        await _persist();
        notifyListeners();
        return;
      }
    }

    // Coalesce/dedupe: if an item with the same id or same (type+docId) for mutable
    // entities is already queued, update it in place rather than duplicating.
    final idx = _queue.indexWhere((e) =>
        e.id == id ||
        (_isMutableEntityOp(type) && e.type == type && e.docId == docId));
    final op = OutboxItem(
      id: id,
      uid: targetUid,
      type: type,
      docId: docId,
      payload: Map<String, dynamic>.from(payload),
      createdAt: idx >= 0 ? _queue[idx].createdAt : now,
      updatedAt: now,
      retryCount: 0,
      status: OutboxItemStatus.pending,
    );
    if (idx >= 0) {
      _queue[idx] = op;
    } else {
      _queue.add(op);
    }

    // Deletes win over pending edits for the same entity.
    if (type == OutboxOpType.deleteMedication) {
      _queue.removeWhere(
        (e) => e.type == OutboxOpType.upsertMedication && e.docId == docId,
      );
    } else if (type == OutboxOpType.deleteReminder) {
      _queue.removeWhere(
        (e) => e.type == OutboxOpType.upsertReminder && e.docId == docId,
      );
    } else if (type == OutboxOpType.deleteCareMessageForEveryone) {
      _queue.removeWhere(
        (e) => e.type == OutboxOpType.sendCareMessage && e.docId == docId,
      );
    } else if (type == OutboxOpType.deleteAiConversation) {
      _queue.removeWhere(
        (e) =>
            (e.type == OutboxOpType.saveAiMessage ||
                e.type == OutboxOpType.deleteAiMessagePair) &&
            e.payload['conversationId'] == docId,
      );
    } else if (type == OutboxOpType.clearNotifications) {
      final ids = ((payload['ids'] as List?) ?? const [])
          .map((e) => e.toString())
          .toSet();
      _queue.removeWhere(
        (e) => e.type == OutboxOpType.deleteNotification && ids.contains(e.docId),
      );
    }

    await _persist();
    notifyListeners();
  }

  static bool _isMutableEntityOp(OutboxOpType t) =>
      t == OutboxOpType.upsertMedication ||
      t == OutboxOpType.upsertReminder ||
      t == OutboxOpType.savePrescription;

  void _applyLocalEffect(
    OutboxOpType type,
    String docId,
    Map<String, dynamic> payload,
    DateTime now,
  ) {
    switch (type) {
      case OutboxOpType.upsertMedication:
        if (_deletedMedicationIds.contains(docId)) return; // Delete wins.
        _localMedications[docId] = {
          ...payload,
          'id': docId,
          'updatedAtMs': now.millisecondsSinceEpoch,
        };
      case OutboxOpType.deleteMedication:
        _deletedMedicationIds.add(docId);
        _localMedications.remove(docId);
      case OutboxOpType.upsertReminder:
        if (_deletedReminderIds.contains(docId)) return; // Delete wins.
        _localReminders[docId] = {
          ...payload,
          'id': docId,
          'updatedAtMs': now.millisecondsSinceEpoch,
        };
      case OutboxOpType.deleteReminder:
        _deletedReminderIds.add(docId);
        _localReminders.remove(docId);
      case OutboxOpType.savePrescription:
        _localPrescriptions[docId] = {
          ...payload,
          'id': docId,
        };
      case OutboxOpType.sendCareMessage:
        _localCareMessages[docId] = {
          ...payload,
          'id': docId,
        };
      case OutboxOpType.deleteCareMessageForEveryone:
        _deletedForEveryoneMsgIds.add(docId);
        final existing = _localCareMessages[docId];
        if (existing != null) {
          _localCareMessages[docId] = {
            ...existing,
            'text': '',
            'deletedForEveryone': true,
            'deletedAtMs': now.millisecondsSinceEpoch,
          };
        }
      case OutboxOpType.saveAiMessage:
        _localAiMessages[docId] = {
          ...payload,
          'id': docId,
        };
      case OutboxOpType.deleteAiConversation:
        _deletedAiConvIds.add(docId);
        _localAiMessages.removeWhere(
          (_, v) => v['conversationId'] == docId,
        );
      case OutboxOpType.deleteAiMessagePair:
        final ids = (payload['messageIds'] as List?) ?? const [];
        for (final mid in ids) {
          final s = mid.toString();
          _deletedAiMsgIds.add(s);
          _localAiMessages.remove(s);
        }
      case OutboxOpType.sendPharmacistAlert:
        break;
      case OutboxOpType.deleteNotification:
        _deletedNotificationIds.add(docId);
      case OutboxOpType.clearNotifications:
        final ids = (payload['ids'] as List?) ?? const [];
        for (final nid in ids) {
          final s = nid.toString();
          if (s.isNotEmpty) _deletedNotificationIds.add(s);
        }
    }
  }

  /// Local-only delete-for-me tombstone for a single care message (never syncs).
  Future<void> hideCareMessageLocally(String messageId) async {
    _hiddenCareMsgIds.add(messageId);
    await _persist();
    notifyListeners();
  }

  Future<void> unhideCareMessageLocally(String messageId) async {
    _hiddenCareMsgIds.remove(messageId);
    await _persist();
    notifyListeners();
  }

  /// Local-only clear-chat tombstone for a care thread (never removes linking).
  Future<void> clearCareThreadLocally(String threadId, DateTime before) async {
    _clearedThreadBeforeMs[threadId] = before.millisecondsSinceEpoch;
    await _persist();
    notifyListeners();
  }

  /// Retries a single failed outbox item on user tap.
  Future<void> retryItem(String id) async {
    final idx = _queue.indexWhere((e) => e.id == id);
    if (idx < 0) return;
    _queue[idx] = _queue[idx].copyWith(
      status: OutboxItemStatus.pending,
      clearError: true,
      isQuotaBlocked: false,
      updatedAt: DateTime.now(),
    );
    _quotaBackoffUntil = null;
    await _persist();
    notifyListeners();
    await processQueue(force: true);
  }

  /// Discards a failed item (e.g. a rules-rejected care message) from local queue.
  Future<void> discardFailedByDocId(String docId) async {
    _queue.removeWhere(
      (e) => e.docId == docId && e.status == OutboxItemStatus.failed,
    );
    _localCareMessages.remove(docId);
    await _persist();
    notifyListeners();
  }

  /// Removes a queued item once a direct server write succeeds (keeps local overlay intact).
  Future<void> markSyncedExternally(String id) async {
    final matched = _queue.where((e) => e.id == id).toList();
    final before = _queue.length;
    _queue.removeWhere((e) => e.id == id);
    if (_queue.length != before) {
      for (final item in matched) {
        if (item.type == OutboxOpType.upsertMedication ||
            item.type == OutboxOpType.upsertReminder) {
          _localOnlyDocIds.remove(item.docId);
        }
      }
      _quotaBackoffUntil = null;
      await _persist();
      notifyListeners();
    }
  }

  /// Marks a queued item permanently failed (e.g. Firestore security rules denial).
  Future<void> markFailedExternally(String id, Object error) async {
    final idx = _queue.indexWhere((e) => e.id == id);
    if (idx < 0) return;
    _queue[idx] = _queue[idx].copyWith(
      status: OutboxItemStatus.failed,
      errorMessage: error.toString(),
      retryCount: _queue[idx].retryCount + 1,
      updatedAt: DateTime.now(),
    );
    await _persist();
    notifyListeners();
  }

  /// Persists the last-known server care messages per thread for instant offline-first open.
  Future<void> cacheCareMessages(
    String threadId,
    List<Map<String, dynamic>> messages, {
    bool notify = false,
  }) async {
    if (_uid.isEmpty || threadId.isEmpty) return;
    final trimmed = messages.length > 100
        ? messages.sublist(messages.length - 100)
        : messages;
    final prev = _cachedCareMessagesByThread[threadId];
    if (prev != null && prev.length == trimmed.length) {
      final prevSig = prev.map((m) => '${m['id']}:${m['text']}:${m['deletedForEveryone']}').join('|');
      final nextSig = trimmed.map((m) => '${m['id']}:${m['text']}:${m['deletedForEveryone']}').join('|');
      if (prevSig == nextSig) return;
    }
    _cachedCareMessagesByThread[threadId] = trimmed;
    await _persist();
    if (notify) notifyListeners();
  }

  List<Map<String, dynamic>> cachedCareMessagesFor(String threadId) {
    final list = _cachedCareMessagesByThread[threadId];
    if (list == null) return const [];
    return List<Map<String, dynamic>>.unmodifiable(list);
  }

  bool hasCachedCareMessagesFor(String threadId) =>
      _cachedCareMessagesByThread.containsKey(threadId);

  /// Calculates the next retry window after quota exhaustion:
  /// caps backoff at 15 minutes so the app recovers promptly once Spark resets
  /// instead of staying silently locked out for up to 24 hours.
  static DateTime nextQuotaResetOrBackoff(DateTime now) {
    final utcNow = now.toUtc();
    var resetUtc = DateTime.utc(utcNow.year, utcNow.month, utcNow.day, 8, 0);
    if (!resetUtc.isAfter(utcNow)) {
      resetUtc = resetUtc.add(const Duration(days: 1));
    }
    final shortBackoff = now.add(const Duration(minutes: 15));
    final localReset = resetUtc.toLocal();
    return localReset.isBefore(shortBackoff) ? localReset : shortBackoff;
  }

  static bool isPermanentRulesError(Object error) {
    final raw = error.toString().toLowerCase();
    return raw.contains('permission-denied') ||
        raw.contains('unauthenticated') ||
        raw.contains('invalid-argument');
  }

  static bool isQuotaError(Object error) {
    final raw = error.toString().toLowerCase();
    return raw.contains('resource-exhausted') || raw.contains('quota');
  }

  static String _entityOrderingKey(OutboxItem item) {
    if (item.type == OutboxOpType.sendCareMessage ||
        item.type == OutboxOpType.deleteCareMessageForEveryone) {
      return 'care:${item.payload['threadId'] ?? item.docId}';
    }
    if (item.type == OutboxOpType.saveAiMessage ||
        item.type == OutboxOpType.deleteAiConversation ||
        item.type == OutboxOpType.deleteAiMessagePair) {
      return 'ai:${item.payload['conversationId'] ?? item.docId}';
    }
    return '${item.type.name}:${item.docId}';
  }

  /// Processes queued items in FIFO order. Returns (`syncedCount`, `hitQuota`).
  /// If called while already syncing (e.g. `deleteReminder` immediately followed
  /// by `deletePatientMedication`), flags a rerun so the newly enqueued op is
  /// drained immediately instead of being silently dropped.
  Future<({int synced, bool hitQuota})> processQueue({bool force = false}) async {
    final uploader = _uploader;
    if (uploader == null || _uid.isEmpty) {
      return (synced: 0, hitQuota: false);
    }
    if (_syncing) {
      _rerunRequested = true;
      if (force) _rerunForce = true;
      return (synced: 0, hitQuota: false);
    }
    final now = DateTime.now();
    if (!force &&
        _quotaBackoffUntil != null &&
        now.isBefore(_quotaBackoffUntil!)) {
      return (synced: 0, hitQuota: true);
    }
    if (force) {
      _quotaBackoffUntil = null;
    }

    _syncing = true;
    notifyListeners();
    var synced = 0;
    var hitQuota = false;

    try {
      var passCount = 0;
      var keepGoing = true;
      while (keepGoing && passCount < 5) {
        passCount++;
        keepGoing = false;
        _rerunRequested = false;
        final passForce = _rerunForce;
        _rerunForce = false;
        if (passForce) _quotaBackoffUntil = null;
        if (!passForce &&
            _quotaBackoffUntil != null &&
            DateTime.now().isBefore(_quotaBackoffUntil!)) {
          hitQuota = true;
          break;
        }

        final snapshot = List<OutboxItem>.from(_queue);
        final blockedKeys = <String>{};
        for (final candidate in snapshot) {
          if (candidate.status == OutboxItemStatus.failed) continue;
          final entityKey = _entityOrderingKey(candidate);
          if (blockedKeys.contains(entityKey)) continue;
          final idx = _queue.indexWhere((e) => e.id == candidate.id);
          if (idx < 0) continue;

          _queue[idx] = _queue[idx].copyWith(
            status: OutboxItemStatus.syncing,
            updatedAt: DateTime.now(),
          );
          notifyListeners();

          try {
            // Never dispatch a stale upsert for an already-deleted entity.
            if (candidate.type == OutboxOpType.upsertMedication &&
                isMedicationDeleted(candidate.docId)) {
              _queue.removeWhere((e) => e.id == candidate.id);
              continue;
            }
            if (candidate.type == OutboxOpType.upsertReminder &&
                isReminderDeleted(candidate.docId)) {
              _queue.removeWhere((e) => e.id == candidate.id);
              continue;
            }
            // Mark dispatched BEFORE awaiting Firestore SDK so a concurrent
            // delete knows the mutation may already be in Firestore's SQLite queue.
            if (candidate.type == OutboxOpType.upsertMedication ||
                candidate.type == OutboxOpType.upsertReminder) {
              _dispatchedUpsertDocIds.add(candidate.docId);
              await _persist();
            }
            final liveIdx = _queue.indexWhere((e) => e.id == candidate.id);
            if (liveIdx < 0) continue;
            await uploader(_queue[liveIdx]).timeout(const Duration(seconds: 10));
            if (candidate.type == OutboxOpType.upsertMedication ||
                candidate.type == OutboxOpType.upsertReminder) {
              _localOnlyDocIds.remove(candidate.docId);
              _dispatchedUpsertDocIds.remove(candidate.docId);
            }
            _queue.removeWhere((e) => e.id == candidate.id);
            _quotaBackoffUntil = null;
            synced++;
          } catch (e) {
            final currentIdx = _queue.indexWhere((e) => e.id == candidate.id);
            if (currentIdx < 0) continue;
            if (isPermanentRulesError(e)) {
              _queue[currentIdx] = _queue[currentIdx].copyWith(
                status: OutboxItemStatus.failed,
                errorMessage: e.toString(),
                retryCount: _queue[currentIdx].retryCount + 1,
                updatedAt: DateTime.now(),
              );
            } else if (isQuotaError(e)) {
              _quotaBackoffUntil = nextQuotaResetOrBackoff(DateTime.now());
              _queue[currentIdx] = _queue[currentIdx].copyWith(
                status: OutboxItemStatus.pending,
                isQuotaBlocked: true,
                retryCount: _queue[currentIdx].retryCount + 1,
                updatedAt: DateTime.now(),
              );
              hitQuota = true;
              break; // Stop immediately on quota exhaustion; do not spin.
            } else {
              // Transient network/timeout: block only this entity/thread so
              // independent items (medicines, alerts, other chats) can still sync.
              _queue[currentIdx] = _queue[currentIdx].copyWith(
                status: OutboxItemStatus.pending,
                retryCount: _queue[currentIdx].retryCount + 1,
                updatedAt: DateTime.now(),
              );
              blockedKeys.add(entityKey);
            }
          }
        }
        await _persist();
        if (!hitQuota && _rerunRequested) {
          keepGoing = true;
        }
      }
    } finally {
      _syncing = false;
      notifyListeners();
    }
    return (synced: synced, hitQuota: hitQuota);
  }

  // ---------------- Merge Helpers (Conflict Resolution) ----------------

  bool isMedicationDeleted(String id) => _deletedMedicationIds.contains(id);
  bool isReminderDeleted(String id) => _deletedReminderIds.contains(id);
  bool isCareMessageHidden(String threadId, String msgId, DateTime createdAt) {
    if (_hiddenCareMsgIds.contains(msgId)) return true;
    final clearedMs = _clearedThreadBeforeMs[threadId];
    if (clearedMs != null && createdAt.millisecondsSinceEpoch <= clearedMs) {
      return true;
    }
    return false;
  }

  bool isCareMessageDeletedForEveryone(String msgId) =>
      _deletedForEveryoneMsgIds.contains(msgId);

  bool isAiConversationDeleted(String convId) =>
      _deletedAiConvIds.contains(convId);

  bool isAiMessageDeleted(String msgId) => _deletedAiMsgIds.contains(msgId);

  bool isNotificationDeleted(String notifId) =>
      _deletedNotificationIds.contains(notifId);

  Map<String, Map<String, dynamic>> get localMedications =>
      Map.unmodifiable(_localMedications);
  Map<String, Map<String, dynamic>> get localReminders =>
      Map.unmodifiable(_localReminders);
  Map<String, Map<String, dynamic>> get localPrescriptions =>
      Map.unmodifiable(_localPrescriptions);
  Map<String, Map<String, dynamic>> get localCareMessages =>
      Map.unmodifiable(_localCareMessages);
  Map<String, Map<String, dynamic>> get localAiMessages =>
      Map.unmodifiable(_localAiMessages);
}
