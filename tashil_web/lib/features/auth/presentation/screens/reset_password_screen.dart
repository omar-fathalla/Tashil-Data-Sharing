import 'package:flutter/material.dart';
import 'package:tashil_web/core/design/components/tashil_banner.dart';
import 'package:tashil_web/core/design/components/tashil_card.dart';
import 'package:tashil_web/core/design/components/tashil_states.dart';
import 'package:tashil_web/core/design/components/tashil_status_tag.dart';
import 'package:tashil_web/core/design/components/tashil_text_field.dart';
import 'package:tashil_web/core/design/tokens.dart';
import 'package:tashil_web/core/network/api_client.dart';
import 'package:tashil_web/core/network/password_reset.dart';
import '../widgets/forgot_password_dialog.dart';

/// `/reset-password?token=...&portal=...` — set a new password from the emailed link.
///
/// Stages: form, success, invalid link, expired link. Structure only (no custom styling) so the
/// final design can be applied on top; all copy lives in [PasswordResetCopy].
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

  /// Opens the login page of [portal] (company slug, `admin`, or '' for the generic login).
  final ValueChanged<String> onGoToLogin;

  @override
  State<ResetPasswordScreen> createState() => _ResetPasswordScreenState();
}

enum _Stage { form, success, invalid, expired }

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

  Future<void> _submit() async {
    if (_busy) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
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
        if (e.code == 'token_expired') {
          _stage = _Stage.expired;
        } else if (e.code == 'token_invalid') {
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
    showDialog<void>(
      context: context,
      builder: (_) => ForgotPasswordDialog(
        apiClient: widget.apiClient,
        tenantSlug: _portal,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(TashilSpacing.xl),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: TashilCard(
                  padding: const EdgeInsets.all(TashilSpacing.xl),
                  child: switch (_stage) {
                    _Stage.form => _buildForm(context),
                    _Stage.success => _buildSuccess(),
                    _Stage.invalid => _buildLinkProblem(
                        key: const ValueKey('reset_invalid'),
                        title: PasswordResetCopy.invalidTitle,
                        message: PasswordResetCopy.invalidBody,
                      ),
                    _Stage.expired => _buildLinkProblem(
                        key: const ValueKey('reset_expired'),
                        title: PasswordResetCopy.expiredTitle,
                        message: PasswordResetCopy.expiredBody,
                      ),
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLinkProblem({
    required Key key,
    required String title,
    required String message,
  }) {
    return Column(
      key: key,
      mainAxisSize: MainAxisSize.min,
      children: [
        TashilErrorState(title: title, message: message),
        const SizedBox(height: TashilSpacing.lg),
        FilledButton(
          key: const ValueKey('reset_request_new_link'),
          onPressed: _requestNewLink,
          child: const Text(PasswordResetCopy.requestNewLink),
        ),
        const SizedBox(height: TashilSpacing.sm),
        TextButton(
          key: const ValueKey('reset_go_login'),
          onPressed: () => widget.onGoToLogin(_portal),
          child: const Text(PasswordResetCopy.goToLogin),
        ),
      ],
    );
  }

  Widget _buildSuccess() {
    return Column(
      key: const ValueKey('reset_success'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const TashilBanner(
          tone: TashilStatusTone.success,
          title: PasswordResetCopy.successTitle,
          message: PasswordResetCopy.successBody,
        ),
        const SizedBox(height: TashilSpacing.lg),
        FilledButton(
          key: const ValueKey('reset_success_login'),
          onPressed: () => widget.onGoToLogin(_portal),
          child: const Text(PasswordResetCopy.goToLogin),
        ),
      ],
    );
  }

  Widget _eye({
    required Key key,
    required bool shown,
    required VoidCallback onTap,
  }) {
    return IconButton(
      key: key,
      tooltip: shown ? PasswordResetCopy.hidePassword : PasswordResetCopy.showPassword,
      onPressed: onTap,
      icon: Icon(shown ? Icons.visibility_off_rounded : Icons.visibility_rounded),
    );
  }

  Widget _buildForm(BuildContext context) {
    final theme = Theme.of(context);
    return Form(
      key: _formKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(PasswordResetCopy.resetTitle, style: theme.textTheme.headlineSmall),
          const SizedBox(height: TashilSpacing.lg),
          Directionality(
            textDirection: TextDirection.ltr,
            child: TashilTextField(
              key: const ValueKey('reset_password_field'),
              label: PasswordResetCopy.newPasswordLabel,
              controller: _password,
              enabled: !_busy,
              obscureText: !_showPassword,
              leadingIcon: Icons.lock_outline_rounded,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.newPassword],
              onChanged: (_) => setState(() {}),
              trailing: _eye(
                key: const ValueKey('reset_password_eye'),
                shown: _showPassword,
                onTap: () => setState(() => _showPassword = !_showPassword),
              ),
              validator: (v) =>
                  PasswordPolicy.isValid(v ?? '') ? null : PasswordResetCopy.passwordPolicy,
            ),
          ),
          const SizedBox(height: TashilSpacing.md),
          Directionality(
            textDirection: TextDirection.ltr,
            child: TashilTextField(
              key: const ValueKey('reset_confirm_field'),
              label: PasswordResetCopy.confirmPasswordLabel,
              controller: _confirm,
              enabled: !_busy,
              obscureText: !_showConfirm,
              leadingIcon: Icons.lock_outline_rounded,
              textInputAction: TextInputAction.done,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _submit(),
              trailing: _eye(
                key: const ValueKey('reset_confirm_eye'),
                shown: _showConfirm,
                onTap: () => setState(() => _showConfirm = !_showConfirm),
              ),
              validator: (v) => v == _password.text ? null : PasswordResetCopy.passwordsMismatch,
            ),
          ),
          const SizedBox(height: TashilSpacing.lg),
          _buildRules(theme),
          if (_serverError != null) ...[
            const SizedBox(height: TashilSpacing.md),
            TashilBanner(
              key: const ValueKey('reset_error'),
              tone: TashilStatusTone.error,
              message: _serverError!,
            ),
          ],
          const SizedBox(height: TashilSpacing.lg),
          FilledButton(
            key: const ValueKey('reset_submit'),
            onPressed: _busy ? null : _submit,
            child: _busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text(PasswordResetCopy.savePassword),
          ),
        ],
      ),
    );
  }

  Widget _buildRules(ThemeData theme) {
    final p = _password.text;
    final rules = <(String, bool)>[
      (PasswordResetCopy.ruleLength, PasswordPolicy.hasMinLength(p)),
      (PasswordResetCopy.ruleLetter, PasswordPolicy.hasLetter(p)),
      (PasswordResetCopy.ruleNumber, PasswordPolicy.hasNumber(p)),
      (PasswordResetCopy.ruleMatch, p.isNotEmpty && p == _confirm.text),
    ];
    return Column(
      key: const ValueKey('reset_rules'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(PasswordResetCopy.rulesTitle, style: theme.textTheme.titleSmall),
        const SizedBox(height: TashilSpacing.xs),
        for (final (label, ok) in rules)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              children: [
                Icon(
                  ok ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                  size: 18,
                  color: ok ? theme.colorScheme.primary : theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: TashilSpacing.sm),
                Expanded(child: Text(label, style: theme.textTheme.bodyMedium)),
              ],
            ),
          ),
      ],
    );
  }
}
