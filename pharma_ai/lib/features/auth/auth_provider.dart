import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '../../models/patient_model.dart';
import '../../models/user_model.dart';
import '../../services/auth_service.dart';
import '../../services/firestore_service.dart';
import '../../services/messaging_service.dart';
import '../../services/offline_outbox_service.dart';

enum PreAuthStep {
  splash,
  language,
  onboarding,
  accountType,
  login,
  register,
  forgotPassword,
}

/// Manages Firebase Auth session, pre-auth onboarding progression,
/// selected account type, and Firestore `users/{uid}` profile state.
class AppAuthProvider extends ChangeNotifier {
  AppAuthProvider({
    required this._authService,
    required this._firestoreService,
    required this._messagingService,
    this._outboxService,
  }) {
    _authSub = _authService.authStateChanges.listen(_onAuthChanged);
  }

  final AuthService _authService;
  final FirestoreService _firestoreService;
  final MessagingService _messagingService;
  final OfflineOutboxService? _outboxService;

  StreamSubscription<User?>? _authSub;
  StreamSubscription<AppUser?>? _userSub;

  User? _firebaseUser;
  AppUser? _appUser;
  PreAuthStep _preAuthStep = PreAuthStep.splash;
  UserRole _selectedRole = UserRole.patient;
  bool _isBusy = false;
  bool _loadingProfile = false;
  String? _errorMessage;
  String? _tokenSyncedForUid;

  User? get firebaseUser => _firebaseUser;
  AppUser? get appUser => _appUser;
  PreAuthStep get preAuthStep => _preAuthStep;
  UserRole get selectedRole => _selectedRole;
  bool get isBusy => _isBusy;
  bool get isLoadingProfile => _loadingProfile;
  String? get errorMessage => _errorMessage;
  bool _pendingEmailVerification = false;
  static final DateTime _verificationRolloutUtc =
      DateTime.utc(2026, 12, 17, 23, 59);

  bool get needsEmailVerification {
    final user = _firebaseUser;
    if (user == null || user.emailVerified) return false;
    final isGoogleUser =
        user.providerData.any((p) => p.providerId == 'google.com');
    final isPasswordUser = user.providerData.isEmpty ||
        user.providerData.any((p) => p.providerId == 'password');
    if (isGoogleUser || !isPasswordUser) return false;
    final createdAfterRollout = user.metadata.creationTime != null &&
        user.metadata.creationTime!.isAfter(_verificationRolloutUtc);
    return _pendingEmailVerification || createdAfterRollout;
  }
  String localizedError(String key) => key.contains(' ') || key.contains('Exception') || key.contains('FirebaseAuthException') ? 'authFriendlyError' : key;

  bool get isAuthenticated => _firebaseUser != null && _appUser != null;

  void _onAuthChanged(User? user) {
    _firebaseUser = user;
    _userSub?.cancel();
    if (user == null) {
      _firestoreService.clearStreamCache();
      _outboxService?.initForUser('');
      _appUser = null;
      _tokenSyncedForUid = null;
      _loadingProfile = false;
      notifyListeners();
      return;
    }

    _loadingProfile = true;
    notifyListeners();
    final outboxReady = _outboxService?.initForUser(user.uid) ?? Future.value();
    outboxReady.then((_) {
      _outboxService?.processQueue();
    });
    _userSub = _firestoreService.watchUser(user.uid).listen(
      (profile) async {
        await outboxReady;
        var resolved = profile;
        resolved ??= await _firestoreService.getUser(user.uid).catchError((_) => null);
        if (_firebaseUser?.uid != user.uid) return;
        _appUser = resolved;
        if (resolved != null) {
          _selectedRole = resolved.role;
        }
        _loadingProfile = false;
        notifyListeners();
        if (resolved != null &&
            resolved.profileCompleted &&
            _tokenSyncedForUid != user.uid) {
          _tokenSyncedForUid = user.uid;
          _messagingService
              .syncTokenForUser(
                user.uid,
                existingTokens: resolved.fcmTokens,
              )
              .catchError((_) {});
        }
      },
      onError: (_) {
        _loadingProfile = false;
        notifyListeners();
      },
    );
  }

  void setPreAuthStep(PreAuthStep step) {
    _errorMessage = null;
    _preAuthStep = step;
    notifyListeners();
  }

  void setSelectedRole(UserRole role) {
    _selectedRole = role;
    notifyListeners();
  }

  void clearError() {
    if (_errorMessage != null) {
      _errorMessage = null;
      notifyListeners();
    }
  }

  Future<bool> signInWithEmail({
    required String email,
    required String password,
  }) async {
    return _runGuarded(() async {
      await _authService.signInWithEmail(email: email, password: password);
      await _authService.reloadUser();
      _firebaseUser = _authService.currentUser;
    });
  }

  Future<bool> registerWithEmail({
    required String name,
    required String email,
    required String phone,
    required String password,
    required String locale,
  }) async {
    return _runGuarded(() async {
      _pendingEmailVerification = true;
      final created = await _authService.registerWithEmail(
        name: name,
        email: email,
        phone: phone,
        password: password,
        role: _selectedRole,
        locale: locale,
      );
      _appUser = created;
      _selectedRole = created.role;
      _firestoreService.invalidateStream('user:${created.uid}');
    });
  }

  Future<bool> resendVerificationEmail() => _runGuarded(_authService.sendEmailVerification);

  Future<bool> refreshEmailVerification() async {
    await _authService.reloadUser();
    _firebaseUser = _authService.currentUser;
    if (_firebaseUser?.emailVerified == true) {
      _pendingEmailVerification = false;
      notifyListeners();
    }
    return _firebaseUser?.emailVerified == true;
  }

  Future<bool> signInWithGoogle({required String locale}) async {
    return _runGuarded(() async {
      await _authService.signInWithGoogle(
        defaultRole: _selectedRole,
        locale: locale,
      );
    });
  }

  Future<bool> sendPasswordReset(String email) async {
    return _runGuarded(() async {
      await _authService.sendPasswordResetEmail(email);
    });
  }

  Future<bool> completeProfileSetup({
    required String phone,
    String? pharmacyName,
    String? licenseNumber,
    List<String> allergies = const [],
    List<String> chronicConditions = const [],
    String? locale,
  }) async {
    final uid = _firebaseUser?.uid;
    final current = _appUser;
    if (uid == null) return false;

    return _runGuarded(() async {
      final resolvedPhone = phone.trim().isNotEmpty
          ? phone.trim()
          : (current?.phone ?? _firebaseUser?.phoneNumber ?? '');
      final base = current ??
          AppUser(
            uid: uid,
            name: _firebaseUser?.displayName ?? '',
            email: _firebaseUser?.email ?? '',
            phone: resolvedPhone,
            role: _selectedRole,
            locale: locale ?? 'en',
          );

      final updated = base.copyWith(
        phone: resolvedPhone,
        pharmacyName: pharmacyName?.trim(),
        licenseNumber: licenseNumber?.trim(),
        allergies: allergies,
        chronicConditions: chronicConditions,
        locale: locale ?? base.locale,
        profileCompleted: true,
        updatedAt: DateTime.now(),
      );
      await _firestoreService.upsertUser(updated);

      if (updated.isPatient) {
        await _firestoreService.savePatient(
          PatientProfile(
            id: uid,
            patientUid: uid,
            assignedPharmacistId: '',
            name: updated.name,
            phone: updated.phone,
            email: updated.email,
            allergies: updated.allergies,
            conditions: updated.chronicConditions,
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
          ),
        );
      }

      _appUser = updated;
      if (_tokenSyncedForUid != uid) {
        _tokenSyncedForUid = uid;
        await _messagingService
            .syncTokenForUser(uid, existingTokens: updated.fcmTokens)
            .catchError((_) {});
      }
    });
  }

  Future<void> signOut() async {
    await _authService.signOut();
    _firestoreService.clearStreamCache();
    await _outboxService?.initForUser('');
    _pendingEmailVerification = false;
    _tokenSyncedForUid = null;
    _selectedRole = UserRole.patient;
    _appUser = null;
    _preAuthStep = PreAuthStep.login;
    notifyListeners();
  }

  Future<bool> _runGuarded(Future<void> Function() action) async {
    _isBusy = true;
    _errorMessage = null;
    notifyListeners();
    try {
      await action();
      return true;
    } on FirebaseAuthException catch (e) {
      debugPrint('[AppAuthProvider] FirebaseAuthException [${e.code}]: ${e.message}');
      _errorMessage = switch (e.code) {
        'email-not-verified' => 'emailNotVerified',
        'email-already-in-use' => 'emailAlreadyInUse',
        'weak-password' => 'weakPassword',
        'invalid-email' => 'invalidEmail',
        'network-request-failed' => 'authNetworkError',
        'operation-not-allowed' => 'operationNotAllowed',
        'too-many-requests' => 'tooManyRequests',
        'clientConfigurationError' || 'google_sign_in_failed' => 'googleSetupError',
        'wrong-password' || 'user-not-found' || 'invalid-credential' => 'authFriendlyError',
        _ => 'authFriendlyError',
      };
      return false;
    } catch (e) {
      debugPrint('[AppAuthProvider] Auth error: $e');
      final raw = e.toString().toLowerCase();
      if (raw.contains('serverclientid') ||
          raw.contains('clientconfigurationerror') ||
          raw.contains('developer_error') ||
          raw.contains('10:')) {
        _errorMessage = 'googleSetupError';
      } else if (raw.contains('cancel')) {
        _errorMessage = 'googleSignInCancelled';
      } else {
        _errorMessage = 'authFriendlyError';
      }
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _authSub?.cancel();
    _userSub?.cancel();
    super.dispose();
  }
}
