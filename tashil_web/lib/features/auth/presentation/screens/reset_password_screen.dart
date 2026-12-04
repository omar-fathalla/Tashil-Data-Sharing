import 'package:flutter/material.dart';
import 'package:tashil_web/core/design/components/tashil_banner.dart';
import 'package:tashil_web/core/design/components/tashil_status_tag.dart';
import 'package:tashil_web/core/design/tokens.dart';
import 'package:tashil_web/core/network/api_client.dart';
import 'package:tashil_web/core/network/password_reset.dart';
import '../../../../core/theme/m3_shape.dart';
import '../../../../main.dart' show appLocaleNotifier;
import '../password_reset_copy.dart';
import '../widgets/auth_card_page.dart';
import 'forgot_password_screen.dart';

/// `/reset-password?token=...&portal=...` — stage 4 (new password) and stage 5 (success), plus
/// the invalid / expired / already-used link state.
class ResetPasswordScreen extends StatefulWidget {
  const ResetPasswordScreen({
    super.key,
    required this.apiClient,
    required this.token,
    required this.portal,
    required this.onGoToLogin,
  });

  final ApiClient apiClient;

  /// Raw token from the link; empty when the link has none.
  final String token;

  /// Portal from the link (`adeco`, `admin`, ...); the server's answer wins after a reset.
  final String portal;

  /// Opens the login page of the portal (company slug, `admin`, or '' for the generic login).
  final ValueChanged<String> onGoToLogin;

  @override
  State<ResetPasswordScreen> createState() => _ResetPasswordScreenState();
}

enum _Stage { form, success, invalid }

class _ResetPasswordScreenState extends State<ResetPasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _showPassword = false;
  bool _showConfirm = false;
  bool _busy = false;
  String? _serverError;
  String _portal = '';
  late _Stage _stage;

  @override
  void initState() {
    super.initState();
    _portal = widget.portal;
    _stage = widget.token.trim().isEmpty ? _Stage.invalid : _Stage.form;
  }

  @override
  void dispose() {
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _submit(PasswordResetCopy copy) async {
    if (_busy || !(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _busy = true;
      _serverError = null;
    });
    try {
      final result = await widget.apiClient.resetPassword(
        token: widget.token.trim(),
        newPassword: _password.text,
      );
      if (!mounted) return;
      setState(() {
        if (result.portal.isNotEmpty) _portal = result.portal;
        _stage = _Stage.success;
      });
    } on PasswordResetException catch (e) {
      if (!mounted) return;
      setState(() {
        if (e.isLinkProblem) {
          _stage = _Stage.invalid;
        } else {
          _serverError = e.message;
        }
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _requestNewLink() {
    Navigator.of(context).push(
      ForgotPasswordScreen.route(
        context,
        apiClient: widget.apiClient,
        tenantSlug: _portal,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Locale>(
      valueListenable: appLocaleNotifier,
      builder: (context, locale, _) {
        final copy = PasswordResetCopy(locale.languageCode == 'ar');
        return AuthCardPage(
          copy: copy,
          children: switch (_stage) {
            _Stage.form => _form(context, copy),
            _Stage.success => _success(context, copy),
            _Stage.invalid => _invalid(copy),
          },
        );
      },
    );
  }

  List<Widget> _invalid(PasswordResetCopy copy) {
    return [
      AuthStageHeader(
        copy: copy,
        icon: Icons.link_off_rounded,
        title: copy.invalidTitle,
        body: copy.invalidBody,
        error: true,
        showChip: false,
      ),
      const SizedBox(height: TashilSpacing.xl),
      AuthPrimaryButton(
        key: const ValueKey('reset_request_new_link'),
        label: copy.requestNewLink,
        onPressed: _requestNewLink,
      ),
      const SizedBox(height: TashilSpacing.lg),
      AuthTextLink(
        key: const ValueKey('reset_go_login'),
        label: copy.backToLogin,
        onPressed: () => widget.onGoToLogin(_portal),
      ),
    ];
  }

  List<Widget> _success(BuildContext context, PasswordResetCopy copy) {
    final theme = Theme.of(context);
    final (pillBg, pillFg) =
        TashilStatusTag.colorsFor(context, TashilStatusTone.success);
    return [
      AuthStageHeader(
        copy: copy,
        icon: Icons.check_circle_outline_rounded,
        title: copy.successTitle,
        body: copy.successBody,
      ),
      const SizedBox(height: TashilSpacing.xl),
      AuthPrimaryButton(
        key: const ValueKey('reset_success_login'),
        label: copy.backToLogin,
        onPressed: () => widget.onGoToLogin(_portal),
      ),
      const SizedBox(height: TashilSpacing.xl),
      Center(
        child: Container(
          key: const ValueKey('reset_success_pill'),
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: TashilSpacing.xl),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: pillBg,
            borderRadius: M3Shape.radiusFull,
          ),
          child: Text(
            copy.successPill,
            style: theme.textTheme.labelMedium
                ?.copyWith(color: pillFg, fontWeight: FontWeight.w500),
          ),
        ),
      ),
      const SizedBox(height: TashilSpacing.md),
      Text(
        copy.signedOutElsewhere,
        key: const ValueKey('reset_signed_out_note'),
        textAlign: TextAlign.center,
        style: theme.textTheme.bodySmall
            ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
      ),
    ];
  }

  Widget _eye(PasswordResetCopy copy, Key key, bool shown, VoidCallback onTap) {
    return IconButton(
      key: key,
      tooltip: shown ? copy.hidePassword : copy.showPassword,
      onPressed: onTap,
      icon: Icon(
        shown ? Icons.visibility_off_rounded : Icons.visibility_rounded,
        size: 20,
      ),
    );
  }

  List<Widget> _form(BuildContext context, PasswordResetCopy copy) {
    return [
      AuthStageHeader(
        copy: copy,
        icon: Icons.lock_outline_rounded,
        title: copy.resetTitle,
        body: copy.resetBody,
      ),
      const SizedBox(height: TashilSpacing.xl),
      Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AuthField(
              fieldKey: const ValueKey('reset_password_field'),
              label: copy.newPasswordLabel,
              controller: _password,
              hint: copy.newPasswordHint,
              icon: Icons.lock_outline_rounded,
              enabled: !_busy,
              obscureText: !_showPassword,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.newPassword],
              onChanged: (_) => setState(() {}),
              trailing: _eye(
                copy,
                const ValueKey('reset_password_eye'),
                _showPassword,
                () => setState(() => _showPassword = !_showPassword),
              ),
              validator: (v) =>
                  PasswordPolicy.isValid(v ?? '') ? null : copy.passwordPolicyError,
            ),
            const SizedBox(height: TashilSpacing.lg),
            AuthField(
              fieldKey: const ValueKey('reset_confirm_field'),
              label: copy.confirmPasswordLabel,
              controller: _confirm,
              hint: copy.confirmPasswordHint,
              icon: Icons.lock_outline_rounded,
              enabled: !_busy,
              obscureText: !_showConfirm,
              textInputAction: TextInputAction.done,
              autofillHints: const [AutofillHints.newPassword],
              onSubmitted: (_) => _submit(copy),
              trailing: _eye(
                copy,
                const ValueKey('reset_confirm_eye'),
                _showConfirm,
                () => setState(() => _showConfirm = !_showConfirm),
              ),
              validator: (v) =>
                  v == _password.text ? null : copy.passwordsMismatch,
            ),
          ],
        ),
      ),
      const SizedBox(height: TashilSpacing.lg),
      _rules(context, copy),
      if (_serverError != null) ...[
        const SizedBox(height: TashilSpacing.md),
        TashilBanner(
          key: const ValueKey('reset_error'),
          tone: TashilStatusTone.error,
          message: _serverError!,
        ),
      ],
      const SizedBox(height: TashilSpacing.xl),
      AuthPrimaryButton(
        key: const ValueKey('reset_submit'),
        label: copy.savePassword,
        busy: _busy,
        onPressed: () => _submit(copy),
      ),
    ];
  }

  Widget _rules(BuildContext context, PasswordResetCopy copy) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final p = _password.text;
    final rules = <(String, bool, Key)>[
      (copy.ruleLength, PasswordPolicy.hasMinLength(p), const ValueKey('rule_length')),
      (
        copy.ruleLetterNumber,
        PasswordPolicy.hasLetter(p) && PasswordPolicy.hasNumber(p),
        const ValueKey('rule_letter_number'),
      ),
    ];
    return Wrap(
      key: const ValueKey('reset_rules'),
      alignment: WrapAlignment.center,
      spacing: TashilSpacing.xl,
      runSpacing: TashilSpacing.xs,
      children: [
        for (final (label, met, key) in rules)
          Row(
            key: key,
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                met ? Icons.check_circle_rounded : Icons.fiber_manual_record_rounded,
                size: met ? 16 : 6,
                color: met ? scheme.primary : scheme.onSurfaceVariant,
              ),
              const SizedBox(width: TashilSpacing.xs + 2),
              Text(
                label,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: met ? scheme.primary : scheme.onSurfaceVariant,
                  fontWeight: met ? FontWeight.w700 : FontWeight.w400,
                ),
              ),
            ],
          ),
      ],
    );
  }
}
