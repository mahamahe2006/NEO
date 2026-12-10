/// Result of evaluating password strength and requirements on Sign Up.
class PasswordStrengthResult {
  const PasswordStrengthResult({
    required this.hasMinLength,
    required this.hasUppercase,
    required this.hasNumber,
    required this.hasSpecialChar,
    required this.score,
    required this.label,
  });

  final bool hasMinLength;
  final bool hasUppercase;
  final bool hasNumber;
  final bool hasSpecialChar;
  final int score; // 0..4
  final String label;

  bool get meetsMinimum => hasMinLength && hasUppercase && hasNumber;
}

/// Form validation and password strength utilities for NEO AI authentication.
class NeoValidators {
  NeoValidators._();

  static final RegExp _emailRegex = RegExp(
    r'^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$',
  );
  static final RegExp _upperRegex = RegExp(r'[A-Z]');
  static final RegExp _numberRegex = RegExp(r'[0-9]');
  static final RegExp _specialRegex = RegExp(r'[^A-Za-z0-9]');

  static bool isValidEmail(String raw) => _emailRegex.hasMatch(raw.trim());

  static String? validateEmail(String? raw) {
    final String value = (raw ?? '').trim();
    if (!isValidEmail(value)) {
      return 'Enter a valid email address (e.g. name@domain.com).';
    }
    return null;
  }

  static String? validateLoginPassword(String? raw) {
    if ((raw ?? '').length < 6) {
      return 'Password must be at least 6 characters.';
    }
    return null;
  }

  static String? validateFullName(String? raw) {
    if ((raw ?? '').trim().length < 2) {
      return 'Please enter your full name.';
    }
    return null;
  }

  static PasswordStrengthResult evaluatePassword(String password) {
    if (password.isEmpty) {
      return const PasswordStrengthResult(
        hasMinLength: false,
        hasUppercase: false,
        hasNumber: false,
        hasSpecialChar: false,
        score: 0,
        label: 'Strength',
      );
    }

    final bool hasMinLength = password.length >= 8;
    final bool hasUppercase = _upperRegex.hasMatch(password);
    final bool hasNumber = _numberRegex.hasMatch(password);
    final bool hasSpecial = _specialRegex.hasMatch(password);

    int score = 0;
    if (hasMinLength) score++;
    if (hasUppercase) score++;
    if (hasNumber) score++;
    if (hasSpecial) score++;

    final String label = switch (score) {
      0 || 1 => 'Weak',
      2 => 'Fair',
      3 => 'Good',
      _ => 'Strong',
    };

    return PasswordStrengthResult(
      hasMinLength: hasMinLength,
      hasUppercase: hasUppercase,
      hasNumber: hasNumber,
      hasSpecialChar: hasSpecial,
      score: score,
      label: label,
    );
  }
}
