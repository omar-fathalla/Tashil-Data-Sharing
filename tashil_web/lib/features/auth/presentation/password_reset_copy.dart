/// Every user-facing string of the forgot / reset flow, Arabic and English, in one place.
class PasswordResetCopy {
  const PasswordResetCopy(this.isArabic);

  final bool isArabic;

  String _t(String ar, String en) => isArabic ? ar : en;

  String get brandName => _t('تسهيل', 'Tashil');
  String get brandTagline => _t('منصة مشاركة البيانات', 'Data Sharing Platform');
  String get chip => _t('استعادة كلمة المرور', 'Password recovery');
  String get backToLogin => _t('العودة إلى تسجيل الدخول', 'Back to login');

  String get forgotTitle => _t('نسيت كلمة المرور؟', 'Forgot your password?');
  String get forgotBody => _t(
        'أدخل بريدك الإلكتروني المسجل وسنرسل لك رابطاً آمناً لتعيين كلمة مرور جديدة.',
        'Enter your registered email and we will send you a secure link to set a new password.',
      );
  String get emailLabel => _t('البريد الإلكتروني', 'Email');
  String get emailHint => 'name@company.com';
  String get emailRequired => _t('يرجى إدخال البريد الإلكتروني', 'Please enter your email');
  String get emailInvalid => _t('صيغة البريد الإلكتروني غير صحيحة', 'The email format is invalid');
  String get sendLink => _t('إرسال رابط الاستعادة', 'Send recovery link');
  String get neverAskPassword => _t(
        'لن نطلب منك كلمة المرور الحالية أبداً.',
        'We will never ask for your current password.',
      );

  String get inboxTitle => _t('تحقق من بريدك الإلكتروني', 'Check your email');
  String get inboxBody => _t(
        'إذا كان البريد مسجلاً لدينا، فستصلك رسالة تحتوي على رابط الاستعادة.',
        'If the email is registered with us, you will receive a message with the recovery link.',
      );
  String get inboxSpamHint => _t(
        'لم تصلك الرسالة؟ تحقق من البريد غير المرغوب فيه',
        "Didn't get it? Check your spam folder",
      );
  String resendIn(int seconds) => _t(
        'إعادة الإرسال بعد $seconds ثانية',
        'Resend in $seconds seconds',
      );
  String get resend => _t('إعادة إرسال الرابط', 'Resend link');
  String get linkValid30 => _t('الرابط صالح لمدة 30 دقيقة', 'The link is valid for 30 minutes');
  String get connectionError => _t(
        'تعذر الاتصال بالخادم. تحقق من الاتصال وحاول مرة أخرى.',
        'Could not reach the server. Check your connection and try again.',
      );

  String get resetTitle => _t('أنشئ كلمة مرور جديدة', 'Create a new password');
  String get resetBody => _t(
        'اختر كلمة مرور قوية ومختلفة عن كلمات المرور التي استخدمتها سابقاً.',
        'Choose a strong password that is different from ones you used before.',
      );
  String get newPasswordLabel => _t('كلمة المرور الجديدة', 'New password');
  String get newPasswordHint => _t('8 أحرف على الأقل', 'At least 8 characters');
  String get confirmPasswordLabel => _t('تأكيد كلمة المرور', 'Confirm password');
  String get confirmPasswordHint => _t('أعد إدخال كلمة المرور', 'Re-enter the password');
  String get showPassword => _t('إظهار كلمة المرور', 'Show password');
  String get hidePassword => _t('إخفاء كلمة المرور', 'Hide password');
  String get ruleLength => _t('8 أحرف على الأقل', 'At least 8 characters');
  String get ruleLetterNumber => _t('تتضمن حرفاً ورقماً', 'Includes a letter and a number');
  String get passwordPolicyError => _t(
        'كلمة المرور يجب أن تضم 8 أحرف على الأقل وتتضمن حرفاً ورقماً',
        'The password must have at least 8 characters, including a letter and a number',
      );
  String get passwordsMismatch => _t('كلمتا المرور غير متطابقتين', 'The passwords do not match');
  String get savePassword => _t('حفظ كلمة المرور الجديدة', 'Save new password');

  String get successTitle => _t('تم تغيير كلمة المرور', 'Password changed');
  String get successBody => _t(
        'يمكنك الآن تسجيل الدخول إلى حسابك باستخدام كلمة المرور الجديدة.',
        'You can now sign in to your account with your new password.',
      );
  String get successPill => _t('تم تأمين حسابك بنجاح', 'Your account is secured');
  String get signedOutElsewhere => _t(
        'تم تسجيل خروجك من جميع الأجهزة الأخرى',
        'You have been signed out of all other devices',
      );

  String get invalidTitle => _t('الرابط غير صالح أو منتهي الصلاحية', 'This link is invalid or has expired');
  String get invalidBody => _t(
        'اطلب رابطاً جديداً لاستعادة كلمة المرور.',
        'Request a new link to recover your password.',
      );
  String get requestNewLink => _t('طلب رابط جديد', 'Request a new link');
}
