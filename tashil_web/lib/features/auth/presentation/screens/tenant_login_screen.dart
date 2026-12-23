import 'package:flutter/material.dart';
import '../../../../core/testing/test_semantics.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/storage/session_storage.dart';
import '../../../../core/theme/m3_shape.dart';
import '../../../../core/widgets/m3_feedback.dart';
import '../../../../main.dart';
import '../widgets/auth_form_parts.dart';
import '../widgets/auth_split_layout.dart';
import 'forgot_password_screen.dart';
import 'package:tashil_web/core/design/components/tashil_text_field.dart';
import 'package:tashil_web/core/design/tokens.dart';

/// TenantLoginScreen provides unified Material Design 3 login experience
/// matching the Tashil ecosystem design system (Tashil / Data Sharing).
class TenantLoginScreen extends StatefulWidget {
  final ApiClient apiClient;
  final String tenantSlug;
  final ValueChanged<LoginResultModel> onLoginSuccess;
  final VoidCallback? onNavigateToAdmin;
  final bool isGenericCompanyPortal;

  /// Colours the brand panel from the ambient (company) theme instead of the
  /// fixed Tashil green. Set on `/portal/<slug>/login`.
  final bool useTenantBrand;

  const TenantLoginScreen({
    super.key,
    required this.apiClient,
    required this.tenantSlug,
    required this.onLoginSuccess,
    this.onNavigateToAdmin,
    this.isGenericCompanyPortal = false,
    this.useTenantBrand = false,
  });

  @override
  State<TenantLoginScreen> createState() => _TenantLoginScreenState();
}

class _TenantLoginScreenState extends State<TenantLoginScreen>
    with SingleTickerProviderStateMixin {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _obscurePassword = true;
  bool _rememberMe = false;
  bool _isLoading = false;
  late AnimationController _animationController;
  late Animation<double> _fadeAnimation;
  late Animation<Offset> _slideAnimation;

  @override
  void initState() {
    super.initState();
    _fillDefaultCredentials();

    _animationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1000),
    );

    _fadeAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _animationController,
        curve: const Interval(0.0, 0.6, curve: Curves.decelerate),
      ),
    );

    _slideAnimation = Tween<Offset>(
      begin: const Offset(0, 0.15),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(
        parent: _animationController,
        curve: const Interval(0.2, 1.0, curve: Curves.easeOutCubic),
      ),
    );

    _animationController.forward();
  }

  @override
  void didUpdateWidget(covariant TenantLoginScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tenantSlug != widget.tenantSlug ||
        oldWidget.isGenericCompanyPortal != widget.isGenericCompanyPortal) {
      _fillDefaultCredentials();
    }
  }

  @override
  void dispose() {
    _animationController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  void _fillDefaultCredentials() {
    final rememberedEmail = SessionStorage.loadRememberedEmail();
    _emailController.text = rememberedEmail ?? '';
    _passwordController.text = '';
    _rememberMe = rememberedEmail != null;
  }

  bool get _isArabic => appLocaleNotifier.value.languageCode == 'ar';

  void _toggleLanguage() {
    toggleAppLocale();
    setState(() {});
  }

  Future<void> _handleLogin() async {
    if (_isLoading) return;
    if (_formKey.currentState != null && !_formKey.currentState!.validate()) {
      return;
    }

    final email = _emailController.text.trim();
    final password = _passwordController.text.trim();

    if (email.isEmpty || password.isEmpty) {
      M3Feedback.showError(
        context,
        _isArabic
            ? 'يرجى إدخال البريد الإلكتروني وكلمة المرور'
            : 'Please enter email and password',
      );
      return;
    }

    setState(() => _isLoading = true);

    try {
      final isGeneric = widget.isGenericCompanyPortal ||
          widget.tenantSlug == 'company' ||
          widget.tenantSlug == 'portal';

      final resolvedTenant = isGeneric
          ? ApiClient.findTenantSlugForEmail(email)
          : widget.tenantSlug;

      final res = await widget.apiClient.login(
        tenantId: resolvedTenant,
        email: email,
        password: password,
        rememberMe: _rememberMe,
      );

      if (_rememberMe) {
        SessionStorage.saveRememberedEmail(email);
      } else {
        SessionStorage.clearRememberedEmail();
      }

      if (mounted) {
        setState(() => _isLoading = false);
        M3Feedback.showSuccess(
          context,
          _isArabic ? 'مرحباً بك! تم تسجيل الدخول بنجاح' : 'Login Successful!',
        );
        widget.onLoginSuccess(res);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        // Prefer backend Arabic error (e.g. rate-limit 429); avoid generic credentials copy.
        var msg = e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '').trim();
        if (msg.isEmpty) {
          msg = _isArabic
              ? 'فشل تسجيل الدخول: يرجى التأكد من صحة البيانات'
              : 'Login failed: Please verify your credentials';
        }
        M3Feedback.showError(context, msg);
      }
    }
  }

  void _openSupport() {
    showAuthSupportDialog(context, isArabic: _isArabic);
  }

  void _openForgotPassword() {
    Navigator.of(context).push(
      ForgotPasswordScreen.route(
        context,
        apiClient: widget.apiClient,
        tenantSlug: widget.tenantSlug,
        initialEmail: _emailController.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final isArabic = _isArabic;

    return Directionality(
      textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        backgroundColor: colorScheme.surfaceContainerLowest,
        body: AuthSplitLayout(
          isArabic: isArabic,
          onToggleLanguage: _toggleLanguage,
          useTenantBrand: widget.useTenantBrand,
          entrance: _fadeAnimation,
          form: SlideTransition(
            position: _slideAnimation,
            child: FadeTransition(
              opacity: _fadeAnimation,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AuthSecurityChip(
                    label: isArabic
                        ? 'دخول آمن إلى مساحة عملك'
                        : 'Secure access to your workspace',
                  ),
                  const SizedBox(height: TashilSpacing.lg),
                  Text(
                    isArabic ? 'مرحباً بعودتك' : 'Welcome back',
                    style: textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: colorScheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: TashilSpacing.sm),
                  Text(
                    isArabic
                        ? 'سجّل الدخول للوصول إلى بيانات شركتك وتقاريرك.'
                        : 'Sign in to access your company data and reports.',
                    style: textTheme.bodyLarge?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: TashilSpacing.xl),
                  _buildForm(context, isArabic),
                  const SizedBox(height: TashilSpacing.xl),
                  Center(
                    child: Wrap(
                      alignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          isArabic
                              ? 'تحتاج مساعدة في الدخول؟'
                              : 'Need help signing in?',
                          style: textTheme.bodyMedium?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                        TextButton(
                          onPressed: _openSupport,
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(
                              horizontal: TashilSpacing.sm,
                              vertical: TashilSpacing.xs,
                            ),
                          ),
                          child: Text(
                            isArabic ? 'تواصل مع الدعم' : 'Contact support',
                            style: textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: colorScheme.primary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (widget.onNavigateToAdmin != null)
                    Center(
                      child: TextButton.icon(
                        icon: const Icon(
                          Icons.admin_panel_settings_rounded,
                          size: 16,
                        ),
                        label: Text(
                          isArabic
                              ? 'التبديل إلى بوابة مدير المنصة (Super Admin)'
                              : 'Switch to Super Admin Portal',
                          style: textTheme.bodySmall,
                        ),
                        onPressed: widget.onNavigateToAdmin,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildForm(BuildContext context, bool isArabic) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    return Form(
      key: _formKey,
      child: AutofillGroup(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AuthFieldLabel(isArabic ? 'البريد الإلكتروني' : 'Email'),
            // Keep the TextField's own semantics (excludeSemantics/onTap
            // wrappers make web flt-semantics pointer-events:none, so the
            // flutter-view intercepts clicks).
            TestSemantics(
              identifier: TestIds.loginEmail,
              label: isArabic ? 'البريد الإلكتروني' : 'Email',
              textField: true,
              child: TashilTextField(
                label: isArabic ? 'البريد الإلكتروني' : 'Email',
                controller: _emailController,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                autocorrect: false,
                enableSuggestions: false,
                autofillHints: const [AutofillHints.email],
                textDirection: TextDirection.ltr,
                style: textTheme.bodyLarge?.copyWith(
                  color: colorScheme.onSurface,
                ),
                decoration: authInputDecoration(
                  context,
                  hintText: 'name@company.com',
                  prefixIcon: Icons.mail_outline_rounded,
                ),
                validator: (value) {
                  if (value == null || value.trim().isEmpty) {
                    return isArabic
                        ? 'يرجى إدخال البريد الإلكتروني'
                        : 'Please enter email';
                  }
                  return null;
                },
              ),
            ),
            const SizedBox(height: TashilSpacing.lg),
            AuthFieldLabel(isArabic ? 'كلمة المرور' : 'Password'),
            TestSemantics(
              identifier: TestIds.loginPassword,
              label: isArabic ? 'كلمة المرور' : 'Password',
              textField: true,
              child: TashilTextField(
                label: isArabic ? 'كلمة المرور' : 'Password',
                controller: _passwordController,
                keyboardType: TextInputType.visiblePassword,
                textInputAction: TextInputAction.done,
                autocorrect: false,
                enableSuggestions: false,
                autofillHints: const [AutofillHints.password],
                onSubmitted: (_) => _handleLogin(),
                textDirection: TextDirection.ltr,
                obscureText: _obscurePassword,
                style: textTheme.bodyLarge?.copyWith(
                  color: colorScheme.onSurface,
                ),
                decoration: authInputDecoration(
                  context,
                  hintText:
                      isArabic ? 'أدخل كلمة المرور' : 'Enter your password',
                  prefixIcon: Icons.lock_outline_rounded,
                  suffixIcon: IconButton(
                    icon: Icon(
                      _obscurePassword
                          ? Icons.visibility_off_rounded
                          : Icons.visibility_rounded,
                      color: colorScheme.onSurfaceVariant,
                      size: 22,
                    ),
                    onPressed: () {
                      setState(() => _obscurePassword = !_obscurePassword);
                    },
                  ),
                ),
                validator: (value) {
                  if (value == null || value.isEmpty) {
                    return isArabic
                        ? 'يرجى إدخال كلمة المرور'
                        : 'Please enter password';
                  }
                  return null;
                },
              ),
            ),
            const SizedBox(height: TashilSpacing.lg),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        height: 24,
                        width: 24,
                        child: Checkbox(
                          value: _rememberMe,
                          onChanged: (value) {
                            setState(() => _rememberMe = value ?? false);
                          },
                          activeColor: colorScheme.primary,
                          shape: const RoundedRectangleBorder(
                            borderRadius: M3Shape.radiusXs,
                          ),
                        ),
                      ),
                      const SizedBox(width: TashilSpacing.sm),
                      Flexible(
                        child: GestureDetector(
                          onTap: () {
                            setState(() => _rememberMe = !_rememberMe);
                          },
                          child: Text(
                            isArabic ? 'تذكرني' : 'Remember Me',
                            style: textTheme.bodyMedium?.copyWith(
                              color: colorScheme.onSurface,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: _openForgotPassword,
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(
                      horizontal: TashilSpacing.sm,
                      vertical: TashilSpacing.xs,
                    ),
                  ),
                  child: Text(
                    isArabic ? 'نسيت كلمة المرور؟' : 'Forgot Password?',
                    style: textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: colorScheme.primary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: TashilSpacing.xl),
            SizedBox(
              width: double.infinity,
              child: TestSemantics(
                identifier: TestIds.loginSubmit,
                label: isArabic ? 'تسجيل الدخول' : 'Login',
                button: true,
                child: FilledButton(
                  onPressed: _isLoading ? null : _handleLogin,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(kAuthControlHeight),
                    backgroundColor: colorScheme.primary,
                    foregroundColor: colorScheme.onPrimary,
                    disabledBackgroundColor:
                        colorScheme.primary.withValues(alpha: 0.6),
                    elevation: 2,
                    shadowColor: colorScheme.primary.withValues(alpha: 0.25),
                    shape: const RoundedRectangleBorder(
                      borderRadius: M3Shape.radiusMd,
                    ),
                  ),
                  child: _isLoading
                      ? SizedBox(
                          height: 22,
                          width: 22,
                          child: CircularProgressIndicator(
                            color: colorScheme.onPrimary,
                            strokeWidth: 2.5,
                          ),
                        )
                      : Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              isArabic ? 'تسجيل الدخول' : 'Login',
                              style: textTheme.labelLarge?.copyWith(
                                color: colorScheme.onPrimary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(width: TashilSpacing.sm),
                            // Mirrors with the text direction: points left in RTL.
                            const Icon(Icons.arrow_forward_rounded, size: 20),
                          ],
                        ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
