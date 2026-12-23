/// Result of a successful reset: [portal] is the company slug (or `admin`) whose login the user
/// should return to; empty when the server did not say.
class PasswordResetResult {
  const PasswordResetResult({required this.message, this.portal = ''});
  final String message;
  final String portal;
}

/// A password change / admin reset the server did not confirm (TDS-30). [message] is the
/// user-facing reason (server error text when it sent one); [statusCode] is null for network
/// errors and timeouts.
class PasswordWriteException implements Exception {
  const PasswordWriteException(this.message, {this.statusCode});
  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

/// Thrown when the backend rejects creating/moving a Sell-Out target because
/// another target already exists for the same (chain, year) (TDS-9).
class TargetYearConflictException implements Exception {
  const TargetYearConflictException(this.message);

  static const String defaultMessage =
      'يوجد مستهدف مسجّل بالفعل لهذه السنة. احذف المستهدف الحالي أولاً قبل إنشاء مستهدف جديد.';

  final String message;

  @override
  String toString() => message;
}

/// A rejected reset. [code] is stable: `token_invalid`, `token_expired`, `weak_password`,
/// `missing_fields`, `rate_limited`, `network`, `error`.
class PasswordResetException implements Exception {
  const PasswordResetException(this.code, this.message);
  final String code;
  final String message;

  bool get isLinkProblem => code == 'token_invalid' || code == 'token_expired';

  @override
  String toString() => message;
}

/// Password rules shown on the reset form (mirror of the backend policy).
abstract final class PasswordPolicy {
  static const minLength = 8;
  static bool hasMinLength(String p) => p.runes.length >= minLength;
  static bool hasLetter(String p) => RegExp(r'\p{L}', unicode: true).hasMatch(p);
  static bool hasNumber(String p) => RegExp(r'\p{Nd}', unicode: true).hasMatch(p);
  static bool isValid(String p) => hasMinLength(p) && hasLetter(p) && hasNumber(p);
}
