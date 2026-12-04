import 'dart:async';
import 'package:tashil_web/core/theme/m3_typography.dart';
import 'package:flutter/material.dart';
import '../../../../core/theme/m3_shape.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/security/zero_trust_digest.dart';
import '../../../../core/widgets/m3_button.dart';
import 'forgot_password_screen.dart';
import '../../../../main.dart';
import '../widgets/auth_form_parts.dart';
import '../widgets/auth_split_layout.dart';
import 'package:tashil_web/core/design/tokens.dart';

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
          throw Exception(
            'تم إيقاف المحاولات مؤقتاً لمدة 30 ثانية لحماية البوابة من الاختراق (Brute-Force Protection)',
          );
        }
        throw Exception(
          'رفض الوصول الأمني: البريد الإلكتروني أو كلمة المرور غير مصرح لها بدخول بوابة الإدارة المركزية',
        );
      }

      final res = await widget.apiClient.login(
        tenantId: 'system',
        email: email,
        password: password,
      );

      if (!res.user.isSuperAdmin) {
        throw Exception('رفض الوصول: هذا الحساب لا يمتلك صلاحيات Super Admin');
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
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return Scaffold(
      backgroundColor: cs.surfaceContainerLowest,
      body: AuthSplitLayout(
        isArabic: appLocaleNotifier.value.languageCode == 'ar',
        form: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const AuthSecurityChip(label: 'Zero-Trust Gate'),
              const SizedBox(height: TashilSpacing.lg),

              // Unified M3 Header Rule: Left Bold English Title + Right Arabic Subtitle
              Directionality(
                textDirection: TextDirection.ltr,
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    'Super Admin Security Gate',
                    style: tt.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: cs.onSurface,
                      letterSpacing: -0.3,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Directionality(
                textDirection: TextDirection.rtl,
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: Text(
                    'بوابة التحكم المركزي المشفرة لإدارة الشركات وسلاسل التجزئة وسجلات التدقيق',
                    style: tt.bodyMedium?.copyWith(
                      color: cs.onSurfaceVariant,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: TashilSpacing.xl),

              if (_errorMsg != null) ...[
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: cs.errorContainer.withValues(alpha: 0.75),
                    borderRadius: M3Shape.radiusMd,
                    border: Border.all(
                      color: cs.error.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.gpp_bad_rounded,
                        color: cs.onErrorContainer,
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _errorMsg!,
                          style: tt.bodySmall?.copyWith(
                            color: cs.onErrorContainer,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
              ],

              // Email Input (LTR)
              Directionality(
                textDirection: TextDirection.ltr,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const AuthFieldLabel('Super Admin Email'),
                    TextFormField(
                      key: const ValueKey('super_admin_email_field'),
                      controller: _emailCtrl,
                      enabled: !_isLockedOut && !_isLoading,
                      keyboardType: TextInputType.emailAddress,
                      autocorrect: false,
                      decoration: authInputDecoration(
                        context,
                        hintText: 'name@domain.com',
                        prefixIcon: Icons.alternate_email_rounded,
                      ),
                      validator: (v) {
                        if (v == null || v.trim().isEmpty) {
                          return 'يرجى إدخال البريد الإلكتروني للمسؤول';
                        }
                        if (!v.contains('@') || !v.contains('.')) {
                          return 'صيغة البريد الإلكتروني غير صحيحة';
                        }
                        return null;
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: TashilSpacing.lg),

              // Password Input (LTR)
              Directionality(
                textDirection: TextDirection.ltr,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const AuthFieldLabel('Master Security Password'),
                    TextFormField(
                      key: const ValueKey('super_admin_password_field'),
                      controller: _passwordCtrl,
                      enabled: !_isLockedOut && !_isLoading,
                      obscureText: _obscurePassword,
                      onFieldSubmitted: (_) => _submitLogin(),
                      decoration: authInputDecoration(
                        context,
                        hintText: '••••••••••••',
                        prefixIcon: Icons.lock_outline_rounded,
                        suffixIcon: IconButton(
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
                          return 'يرجى إدخال كلمة المرور السرية';
                        }
                        return null;
                      },
                    ),
                  ],
                ),
              ),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton(
                  key: const ValueKey('super_admin_forgot_password'),
                  onPressed: _isLoading ? null : _openForgotPassword,
                  child: const Text('نسيت كلمة المرور؟'),
                ),
              ),
              const SizedBox(height: TashilSpacing.xl),

              // Connected M3 Action Button Group
              SizedBox(
                width: double.infinity,
                child: M3ActionButtonGroup(
                  actions: [
                    M3ActionItem(
                      label: _isLockedOut
                          ? 'Locked (${_remainingLockoutSeconds}s)'
                          : (_isLoading ? 'Verifying...' : 'Sign In'),
                      icon: _isLockedOut
                          ? Icons.timer_rounded
                          : Icons.login_rounded,
                      isPrimary: true,
                      onPressed:
                          (_isLoading || _isLockedOut) ? null : _submitLogin,
                    ),
                    M3ActionItem(
                      label: 'Portal',
                      icon: Icons.storefront_rounded,
                      onPressed: _isLoading ? null : widget.onCancel,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              // Security Protection Notice Chips
              Wrap(
                spacing: TashilSpacing.sm,
                runSpacing: TashilSpacing.sm,
                alignment: WrapAlignment.center,
                children: [
                  _buildSecurityBadgeChip(
                    cs,
                    tt,
                    Icons.enhanced_encryption_rounded,
                    'Zero Plaintext Secrets',
                  ),
                  _buildSecurityBadgeChip(
                    cs,
                    tt,
                    Icons.shield_rounded,
                    'RLS Multi-Tenant Guard',
                  ),
                  _buildSecurityBadgeChip(
                    cs,
                    tt,
                    Icons.policy_rounded,
                    'Brute-Force Lockout',
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSecurityBadgeChip(
    ColorScheme cs,
    TextTheme tt,
    IconData icon,
    String text,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHigh.withValues(alpha: 0.65),
        borderRadius: M3Shape.radiusSm,
        border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.5)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: cs.primary),
          const SizedBox(width: 5),
          Text(
            text,
            style: tt.labelSmall?.copyWith(
              color: cs.onSurfaceVariant,
              fontWeight: FontWeight.w700,
              fontSize: M3FontSize.labelSmall,
            ),
          ),
        ],
      ),
    );
  }
}
