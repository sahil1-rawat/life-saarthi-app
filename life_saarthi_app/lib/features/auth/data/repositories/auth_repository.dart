import 'package:firebase_auth/firebase_auth.dart';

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
  }) {
    return _firebaseAuth.createUserWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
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
