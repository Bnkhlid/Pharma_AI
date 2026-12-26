import 'dart:typed_data';
import 'package:firebase_storage/firebase_storage.dart';
import '../core/constants/app_constants.dart';
import 'remote_config_service.dart';

/// Firebase Storage service for prescription images and user profile avatars.
/// Reads [RemoteConfigService.enableCloudStorage] (with safe local default `false`).
class StorageService {
  StorageService({
    this._storage,
    this._remoteConfig,
  });

  final FirebaseStorage? _storage;
  final RemoteConfigService? _remoteConfig;

  bool get isEnabled =>
      _remoteConfig?.enableCloudStorage ?? AppConstants.enableCloudStorage;

  FirebaseStorage get _client {
    if (!isEnabled) {
      throw StateError(
        'Cloud Storage is disabled (enableCloudStorage = false).',
      );
    }
    return _storage ?? FirebaseStorage.instance;
  }

  Future<String> uploadPrescriptionImage({
    required String patientId,
    required String prescriptionId,
    required Uint8List bytes,
    String contentType = 'image/jpeg',
  }) async {
    final ref = _client
        .ref()
        .child(AppConstants.storagePrescriptions)
        .child(patientId)
        .child('$prescriptionId.jpg');
    final task = await ref.putData(
      bytes,
      SettableMetadata(contentType: contentType),
    );
    return task.ref.getDownloadURL();
  }

  Future<String> uploadAvatar({
    required String uid,
    required Uint8List bytes,
    String contentType = 'image/jpeg',
  }) async {
    final ref = _client
        .ref()
        .child(AppConstants.storageAvatars)
        .child(uid)
        .child('avatar.jpg');
    final task = await ref.putData(
      bytes,
      SettableMetadata(contentType: contentType),
    );
    return task.ref.getDownloadURL();
  }

  Future<void> deleteByUrl(String downloadUrl) async {
    await _client.refFromURL(downloadUrl).delete();
  }
}
