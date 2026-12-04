/// Result of a successful reset: [portal] is the company slug (or `admin`) whose login the user
/// should return to; empty when the server did not say.
class PasswordResetResult {
  const PasswordResetResult({required this.message, this.portal = ''});
  final String message;
  final String portal;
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

/// All user-facing copy of the forgot / reset flow in one place, so the final design texts can be
/// swapped here without touching widgets.
abstract final class PasswordResetCopy {
  static const forgotTitle = 'استعادة كلمة المرور';
  static const forgotIntro = 'أدخل بريدك الإلكتروني وسنرسل لك رابطاً لتعيين كلمة مرور جديدة.';
  static const emailLabel = 'البريد الإلكتروني';
  static const emailRequired = 'يرجى إدخال البريد الإلكتروني';
  static const emailInvalid = 'صيغة البريد الإلكتروني غير صحيحة';
  static const sendLink = 'إرسال الرابط';
  static const close = 'إغلاق';
  static const requestSent =
      'إذا كان البريد مسجلاً لدينا، سيصلك رابط لتغيير كلمة المرور خلال دقائق';

  static const resetTitle = 'تعيين كلمة مرور جديدة';
  static const newPasswordLabel = 'كلمة المرور الجديدة';
  static const confirmPasswordLabel = 'تأكيد كلمة المرور';
  static const showPassword = 'إظهار كلمة المرور';
  static const hidePassword = 'إخفاء كلمة المرور';
  static const rulesTitle = 'شروط كلمة المرور';
  static const ruleLength = '8 أحرف على الأقل';
  static const ruleLetter = 'تحتوي على حرف واحد على الأقل';
  static const ruleNumber = 'تحتوي على رقم واحد على الأقل';
  static const ruleMatch = 'كلمتا المرور متطابقتان';
  static const passwordsMismatch = 'كلمتا المرور غير متطابقتين';
  static const passwordPolicy = 'كلمة المرور لا تستوفي الشروط';
  static const savePassword = 'حفظ كلمة المرور';

  static const successTitle = 'تم تغيير كلمة المرور';
  static const successBody = 'يمكنك الآن تسجيل الدخول بكلمة المرور الجديدة.';
  static const goToLogin = 'الذهاب إلى تسجيل الدخول';

  static const invalidTitle = 'الرابط غير صالح';
  static const invalidBody = 'هذا الرابط غير صالح أو تم استخدامه من قبل. اطلب رابطاً جديداً.';
  static const expiredTitle = 'انتهت صلاحية الرابط';
  static const expiredBody = 'صلاحية الرابط 30 دقيقة وقد انتهت. اطلب رابطاً جديداً.';
  static const requestNewLink = 'طلب رابط جديد';
}

/// Password rules shown on the reset form (mirror of the backend policy).
abstract final class PasswordPolicy {
  static const minLength = 8;
  static bool hasMinLength(String p) => p.runes.length >= minLength;
  static bool hasLetter(String p) => RegExp(r'\p{L}', unicode: true).hasMatch(p);
  static bool hasNumber(String p) => RegExp(r'\p{Nd}', unicode: true).hasMatch(p);
  static bool isValid(String p) => hasMinLength(p) && hasLetter(p) && hasNumber(p);
}
