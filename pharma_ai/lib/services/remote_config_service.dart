import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:material_ui/material_ui.dart';
import '../core/constants/app_constants.dart';

/// Firebase Remote Config wrapper with safe local defaults for feature flags.
class RemoteConfigService extends ChangeNotifier {
  RemoteConfigService({this._remoteConfig});

  final FirebaseRemoteConfig? _remoteConfig;

  bool _enableCloudStorage = AppConstants.enableCloudStorage;
  bool _aiAssistantEnabled = true;
  bool _maintenanceMode = false;
  String _aiApiBaseUrl = AppConstants.defaultAiApiBaseUrl;
  bool _initialized = false;

  bool get enableCloudStorage => _enableCloudStorage;
  bool get aiAssistantEnabled => _aiAssistantEnabled;
  bool get maintenanceMode => _maintenanceMode;
  String get aiApiBaseUrl => _aiApiBaseUrl;
  bool get isInitialized => _initialized;

  static const Map<String, Object> defaultValues = {
    'enableCloudStorage': AppConstants.enableCloudStorage,
    'aiAssistantEnabled': true,
    'maintenanceMode': false,
    'aiApiBaseUrl': AppConstants.defaultAiApiBaseUrl,
  };

  Future<void> initialize() async {
    try {
      final rc = _remoteConfig ?? FirebaseRemoteConfig.instance;
      await rc.setConfigSettings(
        RemoteConfigSettings(
          fetchTimeout: const Duration(seconds: 10),
          minimumFetchInterval: const Duration(minutes: 15),
        ),
      );
      await rc.setDefaults(defaultValues);
      await rc.fetchAndActivate();
      _syncFrom(rc);
    } catch (_) {
      // Safe local defaults remain active if Remote Config fetch fails.
    } finally {
      _initialized = true;
      notifyListeners();
    }
  }

  Future<void> refresh() async {
    try {
      final rc = _remoteConfig ?? FirebaseRemoteConfig.instance;
      await rc.fetchAndActivate();
      _syncFrom(rc);
      notifyListeners();
    } catch (_) {
      // Keep last known / safe defaults.
    }
  }

  void _syncFrom(FirebaseRemoteConfig rc) {
    _enableCloudStorage = rc.getBool('enableCloudStorage');
    _aiAssistantEnabled = rc.getBool('aiAssistantEnabled');
    _maintenanceMode = rc.getBool('maintenanceMode');
    final remoteUrl = rc.getString('aiApiBaseUrl').trim();
    if (remoteUrl.startsWith('https://')) {
      _aiApiBaseUrl = remoteUrl;
    }
  }
}
