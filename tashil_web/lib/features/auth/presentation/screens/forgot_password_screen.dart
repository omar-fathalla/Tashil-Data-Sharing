import 'dart:async';

import 'package:flutter/material.dart';
import 'package:tashil_web/core/design/components/tashil_banner.dart';
import 'package:tashil_web/core/design/components/tashil_status_tag.dart';
import 'package:tashil_web/core/design/tokens.dart';
import 'package:tashil_web/core/network/api_client.dart';
import '../../../../core/theme/m3_shape.dart';
import '../../../../main.dart' show appLocaleNotifier;
import '../password_reset_copy.dart';
import '../widgets/auth_card_page.dart';

const int kResendCooldownSeconds = 60;

/// `/forgot-password` — stage 1 (ask for the email) and stage 2 (check your inbox).
///
/// Every request lands on stage 2 whatever the email is, so the page never reveals whether an
/// account exists.
class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({
    super.key,
    required this.apiClient,
    required this.tenantSlug,
    required this.onBackToLogin,
    this.initialEmail,
  });

  final ApiClient apiClient;

  /// Portal the user came from (company slug or `admin`); sent as a hint to the server.
  final String tenantSlug;
  final String? initialEmail;
  final VoidCallback onBackToLogin;

  /// Page route that keeps the caller's theme and sets the browser URL to
  /// `/forgot-password?portal=<slug>`. Going back pops it.
  static Route<void> route(
    BuildContext context, {
    required ApiClient apiClient,
    required String tenantSlug,
    String? initialEmail,
  }) {
    final theme = Theme.of(context);
    return MaterialPageRoute<void>(
      settings: RouteSettings(
        name: '/forgot-password?portal=${Uri.encodeQueryComponent(tenantSlug)}',
      ),
      builder: (routeContext) => Theme(
        data: theme,
        child: ForgotPasswordScreen(
          apiClient: apiClient,
          tenantSlug: tenantSlug,
          initialEmail: initialEmail,
          onBackToLogin: () => Navigator.of(routeContext).maybePop(),
        ),
      ),
    );
  }

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _email =
      TextEditingController(text: widget.initialEmail ?? '');
  Timer? _timer;
  bool _busy = false;
  bool _sent = false;
  String _sentEmail = '';
  String? _error;
  int _secondsLeft = 0;

  @override
  void dispose() {
    _timer?.cancel();
    _email.dispose();
    super.dispose();
  }

  void _startCooldown() {
    _timer?.cancel();
    setState(() => _secondsLeft = kResendCooldownSeconds);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      setState(() => _secondsLeft = _secondsLeft - 1);
      if (_secondsLeft <= 0) t.cancel();
    });
  }

  Future<void> _request(String email, PasswordResetCopy copy) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.apiClient.forgotPassword(tenantId: widget.tenantSlug, email: email);
      if (!mounted) return;
      setState(() {
        _sent = true;
        _sentEmail = email;
      });
      _startCooldown();
    } catch (e) {
      if (mounted) {
        setState(() => _error = _friendly(e, copy));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _friendly(Object e, PasswordResetCopy copy) {
    final text = e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '');
    return text.isEmpty ? copy.connectionError : text;
  }

  Future<void> _submit(PasswordResetCopy copy) async {
    if (_busy || !(_formKey.currentState?.validate() ?? false)) return;
    await _request(_email.text.trim(), copy);
  }

  String? _validateEmail(String? v, PasswordResetCopy copy) {
    final value = (v ?? '').trim();
    if (value.isEmpty) return copy.emailRequired;
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(value)) return copy.emailInvalid;
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Locale>(
      valueListenable: appLocaleNotifier,
      builder: (context, locale, _) {
        final copy = PasswordResetCopy(locale.languageCode == 'ar');
        return AuthCardPage(
          copy: copy,
          children: _sent ? _inbox(context, copy) : _request1(context, copy),
        );
      },
    );
  }

  List<Widget> _request1(BuildContext context, PasswordResetCopy copy) {
    final theme = Theme.of(context);
    return [
      AuthStageHeader(
        copy: copy,
        icon: Icons.lock_outline_rounded,
        title: copy.forgotTitle,
        body: copy.forgotBody,
      ),
      const SizedBox(height: TashilSpacing.xl),
      Form(
        key: _formKey,
        child: AuthField(
          fieldKey: const ValueKey('forgot_email_field'),
          label: copy.emailLabel,
          controller: _email,
          hint: copy.emailHint,
          icon: Icons.mail_outline_rounded,
          enabled: !_busy,
          autofocus: true,
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.done,
          autofillHints: const [AutofillHints.email],
          validator: (v) => _validateEmail(v, copy),
          onSubmitted: (_) => _submit(copy),
        ),
      ),
      if (_error != null) ...[
        const SizedBox(height: TashilSpacing.md),
        TashilBanner(
          key: const ValueKey('forgot_error'),
          tone: TashilStatusTone.error,
          message: _error!,
        ),
      ],
      const SizedBox(height: TashilSpacing.xl),
      AuthPrimaryButton(
        key: const ValueKey('forgot_submit'),
        label: copy.sendLink,
        busy: _busy,
        onPressed: () => _submit(copy),
      ),
      const SizedBox(height: TashilSpacing.lg),
      Text(
        copy.neverAskPassword,
        textAlign: TextAlign.center,
        style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
      ),
      const SizedBox(height: TashilSpacing.lg),
      AuthTextLink(
        key: const ValueKey('forgot_back_to_login'),
        label: copy.backToLogin,
        onPressed: widget.onBackToLogin,
      ),
    ];
  }

  List<Widget> _inbox(BuildContext context, PasswordResetCopy copy) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final canResend = _secondsLeft <= 0 && !_busy;
    return [
      AuthStageHeader(
        copy: copy,
        icon: Icons.mark_email_unread_rounded,
        title: copy.inboxTitle,
        body: copy.inboxBody,
      ),
      const SizedBox(height: TashilSpacing.xl),
      Center(
        child: Container(
          key: const ValueKey('inbox_email_pill'),
          constraints: const BoxConstraints(minHeight: 40, maxWidth: 360),
          padding: const EdgeInsets.symmetric(horizontal: TashilSpacing.xl),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: scheme.surfaceContainerLow,
            borderRadius: M3Shape.radiusFull,
          ),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Text(
              _sentEmail,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.w500,
                color: scheme.onSurface,
              ),
            ),
          ),
        ),
      ),
      const SizedBox(height: TashilSpacing.xl),
      Text(
        copy.inboxSpamHint,
        textAlign: TextAlign.center,
        style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
      ),
      const SizedBox(height: TashilSpacing.xs),
      if (canResend)
        AuthTextLink(
          key: const ValueKey('inbox_resend'),
          label: copy.resend,
          bold: true,
          onPressed: () => _request(_sentEmail, copy),
        )
      else
        Padding(
          padding: const EdgeInsets.symmetric(vertical: TashilSpacing.md),
          child: _busy
              ? const Center(
                  child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              : Text(
                  copy.resendIn(_secondsLeft),
                  key: const ValueKey('inbox_countdown'),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontWeight: FontWeight.w500,
                  ),
                ),
        ),
      if (_error != null) ...[
        const SizedBox(height: TashilSpacing.sm),
        TashilBanner(
          key: const ValueKey('inbox_error'),
          tone: TashilStatusTone.error,
          message: _error!,
        ),
      ],
      const SizedBox(height: TashilSpacing.lg),
      Container(
        key: const ValueKey('inbox_info_box'),
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.symmetric(horizontal: TashilSpacing.lg),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: scheme.secondaryContainer,
          borderRadius: M3Shape.radiusMd,
        ),
        child: Text(
          copy.linkValid30,
          textAlign: TextAlign.center,
          style: theme.textTheme.labelMedium?.copyWith(
            color: scheme.primary,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
      const SizedBox(height: TashilSpacing.lg),
      AuthTextLink(
        key: const ValueKey('inbox_back_to_login'),
        label: copy.backToLogin,
        onPressed: widget.onBackToLogin,
      ),
    ];
  }
}
