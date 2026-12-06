import 'package:firebase_auth/firebase_auth.dart';
import 'profile_name.dart';

abstract final class AuthErrorMapper {
  static String getMessage(Object error) {
    if (error is RegistrationNameSaveException) {
      return 'Your account was created, but your name was not saved. '
          'Continue with email verification and set your name in More > Edit Profile.';
    }
    if (error is FirebaseAuthException) {
      return switch (error.code) {
        'invalid-email' => 'Please enter a valid email address.',

        'invalid-credential' ||
        'wrong-password' ||
        'user-not-found' => 'Incorrect email or password.',

        'email-already-in-use' => 'An account already exists with this email.',

        'weak-password' => 'Please choose a stronger password.',

        'user-disabled' => 'This account has been disabled.',

        'too-many-requests' => 'Too many attempts. Please try again later.',

        'network-request-failed' =>
          'Please check your internet connection and try again.',

        'operation-not-allowed' =>
          'This authentication method is currently unavailable.',

        'requires-recent-login' => 'Please sign in again to continue.',

        'user-token-expired' || 'invalid-user-token' =>
          'Your session has expired. Please sign in again.',

        _ => 'Authentication failed. Please try again.',
      };
    }

    return 'Something went wrong. Please try again.';
  }
}
