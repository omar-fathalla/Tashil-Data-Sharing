import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/design/components/tashil_banner.dart';
import '../../../../core/design/components/tashil_button_group.dart';
import '../../../../core/design/components/tashil_status_tag.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/security/zero_trust_digest.dart';
import '../../../../main.dart';
import '../widgets/auth_form_parts.dart';
import '../widgets/auth_split_layout.dart';
import 'forgot_password_screen.dart';

class SuperAdminLoginScreen extends StatefulWidget {
  final ApiClient apiClient;
  final ValueChanged<LoginResultModel> onLoginSuccess;
  final VoidCallback onCancel;

  const SuperAdminLoginScreen({
    super.key,
    required this.apiClient,
    required this.onLoginSuccess,
    required this.onCancel,
  });

  @override
  State<SuperAdminLoginScreen> createState() => _SuperAdminLoginScreenState();
}

class _SuperAdminLoginScreenState extends State<SuperAdminLoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();

  bool _obscurePassword = true;
  bool _isLoading = false;
  String? _errorMsg;
  int _failedAttempts = 0;
  DateTime? _lockoutUntil;
  Timer? _lockoutTimer;

  @override
  void dispose() {
    _lockoutTimer?.cancel();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  bool get _isLockedOut {
    if (_lockoutUntil == null) return false;
    return DateTime.now().isBefore(_lockoutUntil!);
  }

  int get _remainingLockoutSeconds {
    if (!_isLockedOut) return 0;
    return _lockoutUntil!.difference(DateTime.now()).inSeconds.clamp(1, 300);
  }

  void _triggerLockout() {
    _lockoutUntil = DateTime.now().add(const Duration(seconds: 30));
    _lockoutTimer?.cancel();
    _lockoutTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (!_isLockedOut) {
        timer.cancel();
        setState(() {
          _failedAttempts = 0;
          _errorMsg = null;
        });
      } else {
        setState(() {});
      }
    });
  }

  void _openForgotPassword() {
    Navigator.of(context).push(
      ForgotPasswordScreen.route(
        context,
        apiClient: widget.apiClient,
        tenantSlug: 'admin',
        initialEmail: _emailCtrl.text.trim(),
      ),
    );
  }

  bool get _ar => appLocaleNotifier.value.languageCode == 'ar';

  String _t(String ar, String en) => _ar ? ar : en;

  Future<void> _submitLogin() async {
    if (_isLockedOut) return;
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _isLoading = true;
      _errorMsg = null;
    });

    final email = _emailCtrl.text.trim();
    final password = _passwordCtrl.text;

    try {
      // Client-side Zero-Trust SHA-256 cryptographic digest pre-verification
      // Email only: a password set through "forgot password" no longer matches the
      // build-time digest, so the server is the authority on the password.
      final isDigestValid = ZeroTrustDigest.isSuperAdminEmail(email);
      if (!isDigestValid) {
        _failedAttempts++;
        if (_failedAttempts >= 5) {
          _triggerLockout();
          throw Exception(_t(
            'تم إيقاف المحاولات مؤقتًا لمدة 30 ثانية لحماية البوابة من محاولات التخمين المتكررة.',
            'Sign-in is paused for 30 seconds to protect the portal from repeated guessing.',
          ));
        }
        throw Exception(_t(
          'رفض الوصول: البريد الإلكتروني أو كلمة المرور غير مصرح لهما بدخول بوابة الإدارة المركزية.',
          'Access denied: this e-mail or password is not authorised for the central admin portal.',
        ));
      }

      final res = await widget.apiClient.login(
        tenantId: 'system',
        email: email,
        password: password,
      );

      if (!res.user.isSuperAdmin) {
        throw Exception(_t(
          'رفض الوصول: هذا الحساب لا يملك صلاحيات مدير النظام.',
          'Access denied: this account does not have Super Admin rights.',
        ));
      }

      if (!mounted) return;
      _failedAttempts = 0;
      widget.onLoginSuccess(res);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMsg = e.toString().replaceAll('Exception: ', '');
      });
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Locale>(
      valueListenable: appLocaleNotifier,
      builder: (context, _, __) => _buildGate(context),
    );
  }

  Widget _buildGate(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final ar = _ar;

    return Scaffold(
      backgroundColor: cs.surfaceContainerLowest,
      body: Directionality(
        textDirection: ar ? TextDirection.rtl : TextDirection.ltr,
        child: AuthSplitLayout(
          isArabic: ar,
          onToggleLanguage: toggleAppLocale,
          form: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: AuthSecurityChip(
                      label: _t('بوابة محمية', 'Zero-Trust Gate')),
                ),
                TashilGap.lg,
                Text(
                  _t('بوابة أمان مدير النظام', 'Super Admin Security Gate'),
                  style: tt.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: cs.onSurface,
                  ),
                ),
                TashilGap.xs,
                Text(
                  _t(
                    'بوابة التحكم المركزي المشفرة لإدارة الشركات وسلاسل التجزئة وسجلات التدقيق.',
                    'Encrypted control centre for companies, retail chains and audit logs.',
                  ),
                  style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                ),
                TashilGap.xl,
                if (_errorMsg != null) ...[
                  TashilBanner(
                    key: const ValueKey('super_admin_login_error'),
                    tone: TashilStatusTone.error,
                    icon: Icons.gpp_bad_rounded,
                    message: _errorMsg!,
                  ),
                  TashilGap.xl,
                ],
                AuthFieldLabel(
                    _t('البريد الإلكتروني للمسؤول', 'Super Admin Email')),
                TextFormField(
                  key: const ValueKey('super_admin_email_field'),
                  controller: _emailCtrl,
                  enabled: !_isLockedOut && !_isLoading,
                  keyboardType: TextInputType.emailAddress,
                  autocorrect: false,
                  textDirection: TextDirection.ltr,
                  decoration: authInputDecoration(
                    context,
                    hintText: 'name@domain.com',
                    prefixIcon: Icons.alternate_email_rounded,
                  ),
                  validator: (v) {
                    if (v == null || v.trim().isEmpty) {
                      return _t('يرجى إدخال البريد الإلكتروني للمسؤول',
                          'Enter the administrator e-mail');
                    }
                    if (!v.contains('@') || !v.contains('.')) {
                      return _t('صيغة البريد الإلكتروني غير صحيحة',
                          'The e-mail format is not valid');
                    }
                    return null;
                  },
                ),
                TashilGap.lg,
                AuthFieldLabel(_t('كلمة المرور', 'Master Security Password')),
                TextFormField(
                  key: const ValueKey('super_admin_password_field'),
                  controller: _passwordCtrl,
                  enabled: !_isLockedOut && !_isLoading,
                  obscureText: _obscurePassword,
                  textDirection: TextDirection.ltr,
                  onFieldSubmitted: (_) => _submitLogin(),
                  decoration: authInputDecoration(
                    context,
                    hintText: '••••••••••••',
                    prefixIcon: Icons.lock_outline_rounded,
                    suffixIcon: IconButton(
                      tooltip: _obscurePassword
                          ? _t('إظهار كلمة المرور', 'Show password')
                          : _t('إخفاء كلمة المرور', 'Hide password'),
                      onPressed: () => setState(
                        () => _obscurePassword = !_obscurePassword,
                      ),
                      icon: Icon(
                        _obscurePassword
                            ? Icons.visibility_rounded
                            : Icons.visibility_off_rounded,
                      ),
                    ),
                  ),
                  validator: (v) {
                    if (v == null || v.isEmpty) {
                      return _t('يرجى إدخال كلمة المرور', 'Enter the password');
                    }
                    return null;
                  },
                ),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: TextButton(
                    key: const ValueKey('super_admin_forgot_password'),
                    onPressed: _isLoading ? null : _openForgotPassword,
                    child: Text(_t('نسيت كلمة المرور؟', 'Forgot password?')),
                  ),
                ),
                TashilGap.xl,
                TashilButtonGroup(
                  items: [
                    TashilButtonItem(
                      key: const ValueKey('super_admin_sign_in'),
                      label: _isLockedOut
                          ? _t('مقفلة ($_remainingLockoutSeconds ث)',
                              'Locked (${_remainingLockoutSeconds}s)')
                          : (_isLoading
                              ? _t('جارٍ التحقق…', 'Verifying…')
                              : _t('تسجيل الدخول', 'Sign In')),
                      icon: _isLockedOut
                          ? Icons.timer_rounded
                          : Icons.login_rounded,
                      kind: TashilButtonKind.filled,
                      onPressed:
                          (_isLoading || _isLockedOut) ? null : _submitLogin,
                    ),
                    TashilButtonItem(
                      key: const ValueKey('super_admin_back_to_portal'),
                      label: _t('بوابة الشركات', 'Portal'),
                      icon: Icons.storefront_rounded,
                      kind: TashilButtonKind.outlined,
                      onPressed: _isLoading ? null : widget.onCancel,
                    ),
                  ],
                ),
                TashilGap.xl,
                Wrap(
                  spacing: TashilSpacing.sm,
                  runSpacing: TashilSpacing.sm,
                  alignment: WrapAlignment.center,
                  children: [
                    TashilStatusTag(
                      icon: Icons.enhanced_encryption_rounded,
                      label: _t('لا تُحفظ كلمات المرور كنص',
                          'Zero Plaintext Secrets'),
                    ),
                    TashilStatusTag(
                      icon: Icons.shield_rounded,
                      label: _t('عزل بيانات كل شركة', 'RLS Multi-Tenant Guard'),
                    ),
                    TashilStatusTag(
                      icon: Icons.policy_rounded,
                      label:
                          _t('قفل المحاولات المتكررة', 'Brute-Force Lockout'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
