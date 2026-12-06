/// Display names are user-supplied labels, not verified legal identities.
abstract final class ProfileName {
  static const int maxLength = 80;

  static String normalize(String? value) =>
      (value ?? '').trim().replaceAll(RegExp(r'\s+'), ' ');

  static String? validate(String? value) {
    final name = normalize(value);
    if (name.isEmpty) {
      return 'Please enter your name.';
    }
    if (name.runes.length > maxLength) {
      return 'Use no more than $maxLength characters.';
    }
    if (name.contains('@') || name.contains(RegExp(r'[\x00-\x1f\x7f-\x9f]'))) {
      return 'Enter your name, not an email address or control characters.';
    }
    return null;
  }

  static String requireValid(String? value) {
    final error = validate(value);
    if (error != null) {
      throw ArgumentError(error);
    }
    return normalize(value);
  }

  static String greeting(String? displayName) {
    if (validate(displayName) != null) {
      return 'Friend';
    }
    return normalize(displayName).split(' ').first;
  }
}

/// Account creation succeeded, but the separate profile update did not.
/// Do not ask the user to register the account a second time.
class RegistrationNameSaveException implements Exception {
  const RegistrationNameSaveException();
}
