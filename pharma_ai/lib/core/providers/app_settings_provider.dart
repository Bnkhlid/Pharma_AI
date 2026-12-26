import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../services/local_prefs_store.dart';

/// Holds global UI settings: locale (EN LTR / AR RTL), ThemeMode (light/dark),
/// and whether first-launch onboarding has been completed.
/// Persisted locally so users never repeat onboarding or language setup.
class AppSettingsProvider extends ChangeNotifier {
  AppSettingsProvider({bool loadPersisted = true}) {
    if (loadPersisted) {
      unawaited(load());
    }
  }

  Locale _locale = const Locale('en');
  ThemeMode _themeMode = ThemeMode.light;
  bool _onboardingDone = false;
  bool _loaded = false;

  Locale get locale => _locale;
  ThemeMode get themeMode => _themeMode;
  bool get isArabic => _locale.languageCode == 'ar';
  bool get isDark => _themeMode == ThemeMode.dark;
  bool get onboardingDone => _onboardingDone;
  bool get isLoaded => _loaded;

  Future<void> load() async {
    final data = await LocalPrefsStore.readAll();
    final lang = data['languageCode'] as String?;
    final dark = data['isDark'] as bool?;
    final done = data['onboardingDone'] as bool?;
    if (lang == 'ar' || lang == 'en') {
      _locale = Locale(lang!);
    }
    if (dark != null) {
      _themeMode = dark ? ThemeMode.dark : ThemeMode.light;
    }
    if (done != null) {
      _onboardingDone = done;
    }
    _loaded = true;
    notifyListeners();
  }

  void _persist() {
    unawaited(
      LocalPrefsStore.writeAll({
        'languageCode': _locale.languageCode,
        'isDark': isDark,
        'onboardingDone': _onboardingDone,
      }),
    );
  }

  void setLocale(Locale locale) {
    if (_locale == locale) return;
    _locale = locale;
    _persist();
    notifyListeners();
  }

  void setLanguageCode(String code) {
    setLocale(Locale(code == 'ar' ? 'ar' : 'en'));
  }

  void setThemeMode(ThemeMode mode) {
    if (_themeMode == mode) return;
    _themeMode = mode;
    _persist();
    notifyListeners();
  }

  void toggleTheme() {
    setThemeMode(isDark ? ThemeMode.light : ThemeMode.dark);
  }

  void markOnboardingDone() {
    if (_onboardingDone) return;
    _onboardingDone = true;
    _persist();
    notifyListeners();
  }
}
