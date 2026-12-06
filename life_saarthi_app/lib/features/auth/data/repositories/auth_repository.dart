import 'package:firebase_auth/firebase_auth.dart';
import '../../utils/profile_name.dart';

class AuthRepository {
  AuthRepository({FirebaseAuth? firebaseAuth})
    : _firebaseAuth = firebaseAuth ?? FirebaseAuth.instance;

  final FirebaseAuth _firebaseAuth;

  // Current authenticated user
  User? get currentUser => _firebaseAuth.currentUser;

  // Listen to authentication and user profile changes
  Stream<User?> get authStateChanges => _firebaseAuth.userChanges();

  // Register
  Future<UserCredential> register({
    required String email,
    required String password,
    required String fullName,
  }) async {
    // Validate before creating an account.
    final name = ProfileName.requireValid(fullName);
    final credential = await _firebaseAuth.createUserWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
    // Account creation and profile update are separate Firebase operations.
    // Never retry account creation just because saving the name failed.
    try {
      final user = credential.user;
      if (user == null) {
        throw StateError('Registered user is unavailable.');
      }
      await updateDisplayName(expectedUid: user.uid, fullName: name);
    } catch (_) {
      throw const RegistrationNameSaveException();
    }
    return credential;
  }

  Future<void> updateDisplayName({
    required String expectedUid,
    required String fullName,
  }) async {
    final name = ProfileName.requireValid(fullName);
    final user = currentUser;
    if (user == null || user.uid != expectedUid) {
      throw StateError('The authenticated account has changed.');
    }
    await user.updateDisplayName(name);
    if (currentUser?.uid != expectedUid) {
      throw StateError('The authenticated account has changed.');
    }
  }

  // Login
  Future<UserCredential> login({
    required String email,
    required String password,
  }) {
    return _firebaseAuth.signInWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
  }

  // Logout
  Future<void> logout() {
    return _firebaseAuth.signOut();
  }

  // Reset password
  Future<void> resetPassword({required String email}) {
    return _firebaseAuth.sendPasswordResetEmail(email: email.trim());
  }

  // Send email verification
  Future<void> sendEmailVerification() async {
    final user = currentUser;

    if (user == null) {
      throw StateError('No authenticated user.');
    }

    if (!user.emailVerified) {
      await user.sendEmailVerification();
    }
  }

  // Refresh current user information
  Future<void> reloadUser() async {
    final user = currentUser;

    if (user == null) {
      throw StateError('No authenticated user.');
    }

    await user.reload();
  }
}
