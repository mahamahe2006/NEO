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
  static final RegExp _letterRegex = RegExp(r'[A-Za-z\u00C0-\u024F\u0B80-\u0BFF]');
  static final RegExp _upperRegex = RegExp(r'[A-Z]');
  static final RegExp _numberRegex = RegExp(r'[0-9]');
  static final RegExp _specialRegex = RegExp(r'[^A-Za-z0-9]');

  static bool isValidEmail(String raw) => _emailRegex.hasMatch(raw.trim());

  static bool isValidFullName(String raw) {
    final String normalized = raw.trim().replaceAll(RegExp(r'\s+'), ' ');
    return normalized.length >= 2 &&
        normalized.length <= 120 &&
        _letterRegex.hasMatch(normalized);
  }

  static String? validateEmail(String? raw) {
    final String value = (raw ?? '').trim();
    if (value.isEmpty) {
      return 'Email address is required.';
    }
    if (!isValidEmail(value)) {
      return 'Enter a valid email address (e.g. name@domain.com).';
    }
    return null;
  }

  static String? validateLoginPassword(String? raw) {
    final String value = raw ?? '';
    if (value.isEmpty) {
      return 'Password is required.';
    }
    if (value.length < 6) {
      return 'Password must be at least 6 characters.';
    }
    return null;
  }

  static String? validateFullName(String? raw) {
    final String normalized = (raw ?? '').trim().replaceAll(RegExp(r'\s+'), ' ');
    if (normalized.isEmpty) {
      return 'Full name is required.';
    }
    if (normalized.length < 2) {
      return 'Full name must be at least 2 characters.';
    }
    if (normalized.length > 120) {
      return 'Full name cannot exceed 120 characters.';
    }
    if (!_letterRegex.hasMatch(normalized)) {
      return 'Please enter a valid full name.';
    }
    return null;
  }

  static String? validateSignUpPassword(String? raw) {
    final String value = raw ?? '';
    if (value.isEmpty) {
      return 'Password is required.';
    }
    final PasswordStrengthResult strength = evaluatePassword(value);
    if (!strength.hasMinLength) {
      return 'Use at least 8 characters.';
    }
    if (!strength.hasUppercase) {
      return 'Include at least 1 uppercase letter.';
    }
    if (!strength.hasNumber) {
      return 'Include at least 1 number.';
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
