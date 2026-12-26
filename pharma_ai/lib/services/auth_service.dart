import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import '../models/user_model.dart';
import 'firestore_service.dart';

/// Firebase Authentication service supporting Email/Password and Google Sign-In.
class AuthService {
  AuthService({
    FirebaseAuth? auth,
    FirestoreService? firestoreService,
  })  : _auth = auth ?? FirebaseAuth.instance,
        _firestoreService = firestoreService ?? FirestoreService();

  final FirebaseAuth _auth;
  final FirestoreService _firestoreService;

  Future<void>? _googleInitFuture;

  Stream<User?> get authStateChanges => _auth.authStateChanges();
  User? get currentUser => _auth.currentUser;

  Future<void> _ensureGoogleInitialized() {
    return _googleInitFuture ??= GoogleSignIn.instance.initialize(
      serverClientId: _serverClientId.isEmpty ? null : _serverClientId,
    );
  }

  static const _serverClientId = String.fromEnvironment('GOOGLE_SERVER_CLIENT_ID');

  Future<void> sendEmailVerification() async {
    final user = _auth.currentUser;
    if (user == null) {
      throw FirebaseAuthException(
        code: 'user-not-found',
        message: 'No signed-in user to verify.',
      );
    }
    try {
      await user.sendEmailVerification();
      debugPrint('[AuthService] sendEmailVerification succeeded for ${user.email}');
    } on FirebaseAuthException catch (e) {
      debugPrint('[AuthService] sendEmailVerification failed [${e.code}]: ${e.message}');
      rethrow;
    } catch (e) {
      debugPrint('[AuthService] sendEmailVerification unexpected error: $e');
      rethrow;
    }
  }

  Future<void> reloadUser() async => _auth.currentUser?.reload();

  Future<UserCredential> signInWithEmail({
    required String email,
    required String password,
  }) {
    return _auth.signInWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
  }

  /// Registers a Firebase Auth user and persists name, email, phone, and role
  /// to Firestore `users/{uid}` immediately.
  Future<AppUser> registerWithEmail({
    required String name,
    required String email,
    required String phone,
    required String password,
    required UserRole role,
    String locale = 'en',
  }) async {
    final credential = await _auth.createUserWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
    final user = credential.user;
    if (user == null) {
      throw FirebaseAuthException(
        code: 'user-creation-failed',
        message: 'Failed to create Firebase user.',
      );
    }

    try {
      await user.updateDisplayName(name.trim());
    } catch (e) {
      debugPrint('[AuthService] updateDisplayName skipped: $e');
    }

    final appUser = AppUser(
      uid: user.uid,
      name: name.trim(),
      email: email.trim(),
      phone: phone.trim(),
      role: role,
      locale: locale,
      profileCompleted: false,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );

    await _firestoreService.upsertUser(appUser);
    debugPrint(
      '[AuthService] registerWithEmail wrote users/${user.uid} role=${role.name}',
    );
    // Do NOT fail registration if the verification email hits a transient error
    // after the account and Firestore profile were already created.
    // The user will land on VerifyEmailScreen where they can resend safely.
    try {
      await user.sendEmailVerification();
      debugPrint(
        '[AuthService] Registration verification email sent to ${user.email}',
      );
    } on FirebaseAuthException catch (e) {
      debugPrint(
        '[AuthService] Post-register sendEmailVerification failed [${e.code}]: ${e.message}',
      );
    } catch (e) {
      debugPrint(
        '[AuthService] Post-register sendEmailVerification unexpected error: $e',
      );
    }
    return appUser;
  }

  /// Authenticates with Google: uses Firebase `signInWithPopup` on Web
  /// (zero clientId meta-tag required) and `google_sign_in` v7 on mobile.
  /// If this is a new user, caller must collect/confirm role and phone in Profile Setup.
  Future<UserCredential> signInWithGoogle({
    UserRole? defaultRole,
    String locale = 'en',
  }) async {
    final UserCredential userCredential;
    if (kIsWeb) {
      final provider = GoogleAuthProvider()
        ..addScope('email')
        ..addScope('profile')
        ..setCustomParameters({'prompt': 'select_account'});
      userCredential = await _auth.signInWithPopup(provider);
    } else {
      await _ensureGoogleInitialized();
      final googleAccount = await GoogleSignIn.instance.authenticate();
      final idToken = googleAccount.authentication.idToken;
      final authz = await googleAccount.authorizationClient
          .authorizationForScopes(const ['email', 'profile']);

      final credential = GoogleAuthProvider.credential(
        accessToken: authz?.accessToken,
        idToken: idToken,
      );
      userCredential = await _auth.signInWithCredential(credential);
    }
    final firebaseUser = userCredential.user;
    if (firebaseUser != null) {
      final existing = await _firestoreService.getUser(firebaseUser.uid);
      if (existing == null && defaultRole != null) {
        await _firestoreService.upsertUser(
          AppUser(
            uid: firebaseUser.uid,
            name: firebaseUser.displayName ?? '',
            email: firebaseUser.email ?? '',
            phone: firebaseUser.phoneNumber ?? '',
            role: defaultRole,
            locale: locale,
            photoUrl: firebaseUser.photoURL,
            profileCompleted: false,
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
          ),
        );
      }
    }
    return userCredential;
  }

  Future<void> sendPasswordResetEmail(String email) {
    return _auth.sendPasswordResetEmail(email: email.trim());
  }

  Future<void> signOut() async {
    if (!kIsWeb) {
      try {
        await _ensureGoogleInitialized();
        await GoogleSignIn.instance.signOut();
      } catch (_) {
        // Ignore if Google Sign-In wasn't initialized.
      }
    }
    await _auth.signOut();
  }
}
