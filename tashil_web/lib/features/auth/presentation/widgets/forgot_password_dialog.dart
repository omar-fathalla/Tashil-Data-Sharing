import 'package:flutter/material.dart';
import 'package:tashil_web/core/design/components/tashil_banner.dart';
import 'package:tashil_web/core/design/components/tashil_dialogs.dart';
import 'package:tashil_web/core/design/components/tashil_status_tag.dart';
import 'package:tashil_web/core/design/components/tashil_text_field.dart';
import 'package:tashil_web/core/design/tokens.dart';
import 'package:tashil_web/core/network/api_client.dart';
import 'package:tashil_web/core/network/password_reset.dart';

/// "Forgot password" dialog: asks for the email and asks the backend to email a reset link.
///
/// The server answers the same generic message whether or not the email is registered, so the
/// success state never says whether an account exists. All copy lives in [PasswordResetCopy].
class ForgotPasswordDialog extends StatefulWidget {
  const ForgotPasswordDialog({
    super.key,
    required this.apiClient,
    required this.tenantSlug,
    this.initialEmail,
  });

  final ApiClient apiClient;

  /// Portal the request comes from (company slug, or `admin`); a hint for the server.
  final String tenantSlug;
  final String? initialEmail;

  @override
  State<ForgotPasswordDialog> createState() => _ForgotPasswordDialogState();
}

class _ForgotPasswordDialogState extends State<ForgotPasswordDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _email =
      TextEditingController(text: widget.initialEmail ?? '');
  bool _busy = false;
  String? _sentMessage;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  String? _validateEmail(String? v) {
    final value = (v ?? '').trim();
    if (value.isEmpty) return PasswordResetCopy.emailRequired;
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(value)) {
      return PasswordResetCopy.emailInvalid;
    }
    return null;
  }

  Future<void> _submit() async {
    if (_busy || !(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final message = await widget.apiClient.forgotPassword(
        tenantId: widget.tenantSlug,
        email: _email.text.trim(),
      );
      if (mounted) setState(() => _sentMessage = message);
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString().replaceFirst(RegExp(r'^Exception:\s*'), ''));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sent = _sentMessage != null;
    return TashilDialog(
      title: PasswordResetCopy.forgotTitle,
      content: SizedBox(
        width: 440.0,
        child: sent
            ? TashilBanner(
                key: const ValueKey('forgot_success'),
                tone: TashilStatusTone.success,
                message: _sentMessage!,
              )
            : Form(
                key: _formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(PasswordResetCopy.forgotIntro),
                    const SizedBox(height: TashilSpacing.lg),
                    Directionality(
                      textDirection: TextDirection.ltr,
                      child: TashilTextField(
                        key: const ValueKey('forgot_email_field'),
                        label: PasswordResetCopy.emailLabel,
                        controller: _email,
                        enabled: !_busy,
                        autofocus: true,
                        leadingIcon: Icons.alternate_email_rounded,
                        keyboardType: TextInputType.emailAddress,
                        textInputAction: TextInputAction.done,
                        autofillHints: const [AutofillHints.email],
                        validator: _validateEmail,
                        onSubmitted: (_) => _submit(),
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
                  ],
                ),
              ),
      ),
      actions: [
        TextButton(
          key: const ValueKey('forgot_close'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text(PasswordResetCopy.close),
        ),
        if (!sent)
          FilledButton(
            key: const ValueKey('forgot_submit'),
            onPressed: _busy ? null : _submit,
            child: _busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text(PasswordResetCopy.sendLink),
          ),
      ],
    );
  }
}
