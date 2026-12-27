/// Form rules. Kept in step with backend/src/validation.js.
class Validators {
  Validators._();

  static final _email = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');
  // Bangladeshi mobile: 01XXXXXXXXX, or the same number as +8801XXXXXXXXX.
  static final _bdPhone = RegExp(r'^(?:\+?880|0)1[3-9]\d{8}$');

  static String? fullName(String? value) {
    final v = value?.trim() ?? '';
    if (v.length < 2) return 'Enter your full name.';
    if (v.length > 120) return 'Name must be 120 characters or fewer.';
    return null;
  }

  static String? email(String? value) {
    final v = value?.trim() ?? '';
    if (v.isEmpty) return 'Enter your email address.';
    if (!_email.hasMatch(v)) return 'Enter a valid email address.';
    return null;
  }

  static String? phone(String? value) {
    final v = (value ?? '').replaceAll(RegExp(r'[\s-]'), '');
    if (v.isEmpty) return 'Enter your mobile number.';
    if (!_bdPhone.hasMatch(v)) return 'Enter an 11-digit mobile number, e.g. 01712345678.';
    return null;
  }

  /// Sign-in field that accepts either an email or a phone number.
  static String? emailOrPhone(String? value) {
    final v = value?.trim() ?? '';
    if (v.isEmpty) return 'Enter your email or phone number.';
    return v.contains('@') ? email(v) : phone(v);
  }

  static String? newPassword(String? value) {
    final v = value ?? '';
    if (v.length < 8) return 'Password must be at least 8 characters.';
    if (!RegExp(r'[A-Za-z]').hasMatch(v) || !RegExp(r'\d').hasMatch(v)) {
      return 'Password must include at least one letter and one number.';
    }
    if (v.length > 72) return 'Password must be 72 characters or fewer.';
    return null;
  }

  static String? resetCode(String? value) =>
      RegExp(r'^\d{6}$').hasMatch(value ?? '') ? null : 'Enter the 6-digit code from the email.';

  static String? loginPassword(String? value) {
    if ((value ?? '').isEmpty) return 'Enter your password.';
    return null;
  }

  static String? confirmPassword(String? value, String original) {
    if ((value ?? '').isEmpty) return 'Re-enter your password.';
    if (value != original) return 'Passwords do not match.';
    return null;
  }

  // --- Shared helpers --------------------------------------------------------

  static String? required(String? value, String message, {int max = 255}) {
    final v = value?.trim() ?? '';
    if (v.isEmpty) return message;
    if (v.length > max) return 'Must be $max characters or fewer.';
    return null;
  }

  static String? optionalEmail(String? value) =>
      (value?.trim() ?? '').isEmpty ? null : email(value);

  static String? optionalPhone(String? value) =>
      (value?.trim() ?? '').isEmpty ? null : phone(value);

  // --- Vehicles --------------------------------------------------------------

  static String? registrationNumber(String? value) {
    final v = value?.trim() ?? '';
    if (v.length < 3) return 'Enter the registration number.';
    if (v.length > 30) return 'Registration number is too long.';
    return null;
  }

  static String? modelYear(String? value, {DateTime? now}) {
    final v = value?.trim() ?? '';
    if (v.isEmpty) return null;
    final year = int.tryParse(v);
    final maxYear = (now ?? DateTime.now()).year + 1;
    if (year == null || year < 1950 || year > maxYear) {
      return 'Enter a year between 1950 and $maxYear.';
    }
    return null;
  }

  static String? mileage(String? value) {
    final v = value?.trim().replaceAll(',', '') ?? '';
    if (v.isEmpty) return null;
    final km = int.tryParse(v);
    if (km == null || km < 0 || km > 2000000) return 'Enter mileage in km (0 - 2,000,000).';
    return null;
  }

  // --- Garage ----------------------------------------------------------------

  static String? price(String? value) {
    final p = double.tryParse(value?.trim().replaceAll(',', '') ?? '');
    if (p == null || p < 0 || p > 1000000) return 'Enter a price (BDT).';
    return null;
  }

  static String? minutes(String? value) {
    final v = value?.trim() ?? '';
    if (v.isEmpty) return null;
    final m = int.tryParse(v);
    if (m == null || m < 5 || m > 1440) return '5 - 1440 min';
    return null;
  }
}
