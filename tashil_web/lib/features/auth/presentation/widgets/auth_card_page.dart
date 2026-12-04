import 'package:flutter/material.dart';
import 'package:tashil_web/core/design/tokens.dart';
import '../../../../core/theme/m3_shape.dart';
import '../../../../main.dart' show toggleAppLocale;
import '../password_reset_copy.dart';
import 'auth_form_parts.dart';
import 'auth_split_layout.dart' show AuthBrandLockup;

const double _cardMaxWidth = 520.0;
const BorderRadius _cardRadius = BorderRadius.all(Radius.circular(24));
const double _compactBreakpoint = 600.0;

/// Page shell of the password-recovery stages: a top bar with the brand and one white card
/// centred on the page background. Below 600dp the card goes full width without a border.
class AuthCardPage extends StatelessWidget {
  const AuthCardPage({super.key, required this.copy, required this.children});

  final PasswordResetCopy copy;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final compact = MediaQuery.sizeOf(context).width < _compactBreakpoint;
    return Directionality(
      textDirection: copy.isArabic ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        backgroundColor: scheme.surface,
        body: SafeArea(
          child: Column(
            children: [
              Container(
                key: const ValueKey('auth_top_bar'),
                height: compact ? 64.0 : 112.0,
                padding: EdgeInsets.symmetric(
                  horizontal: compact ? TashilSpacing.lg : 72.0,
                ),
                decoration: BoxDecoration(
                  border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: AuthBrandLockup(isArabic: copy.isArabic),
                      ),
                    ),
                    TextButton(
                      key: const ValueKey('auth_language_toggle'),
                      onPressed: toggleAppLocale,
                      child: Text(copy.isArabic ? 'English' : 'العربية'),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Center(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.symmetric(
                      horizontal: compact ? TashilSpacing.lg : TashilSpacing.xl,
                      vertical: compact ? TashilSpacing.lg : TashilSpacing.xxl,
                    ),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: _cardMaxWidth),
                      child: Container(
                        key: const ValueKey('auth_card'),
                        width: double.infinity,
                        padding: EdgeInsets.symmetric(
                          horizontal: compact ? TashilSpacing.sm : 40.0,
                          vertical: compact ? TashilSpacing.sm : 44.0,
                        ),
                        decoration: BoxDecoration(
                          color: compact ? Colors.transparent : scheme.surfaceContainerLowest,
                          borderRadius: _cardRadius,
                          border: compact ? null : Border.all(color: scheme.outlineVariant),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: children,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Icon tile + chip + title + description that open every stage.
class AuthStageHeader extends StatelessWidget {
  const AuthStageHeader({
    super.key,
    required this.copy,
    required this.icon,
    required this.title,
    required this.body,
    this.error = false,
    this.showChip = true,
  });

  final PasswordResetCopy copy;
  final IconData icon;
  final String title;
  final String body;
  final bool error;
  final bool showChip;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 66,
          height: 66,
          decoration: BoxDecoration(
            color: error ? scheme.errorContainer : scheme.secondaryContainer,
            borderRadius: M3Shape.radiusLargeIncreased,
          ),
          alignment: Alignment.center,
          child: Icon(
            icon,
            size: 30,
            color: error ? scheme.onErrorContainer : scheme.primary,
          ),
        ),
        const SizedBox(height: TashilSpacing.lg),
        if (showChip)
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: TashilSpacing.lg,
              vertical: TashilSpacing.xs + 2,
            ),
            decoration: BoxDecoration(
              color: scheme.secondaryContainer,
              borderRadius: M3Shape.radiusFull,
            ),
            child: Text(
              copy.chip,
              style: theme.textTheme.labelSmall?.copyWith(
                color: scheme.primary,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        const SizedBox(height: TashilSpacing.lg),
        Text(
          title,
          textAlign: TextAlign.center,
          style: theme.textTheme.headlineMedium?.copyWith(
            fontWeight: FontWeight.w700,
            color: scheme.onSurface,
          ),
        ),
        const SizedBox(height: TashilSpacing.md),
        Text(
          body,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyLarge?.copyWith(color: scheme.onSurfaceVariant),
        ),
      ],
    );
  }
}

/// Field with its bold label above (start-aligned), as drawn.
class AuthField extends StatelessWidget {
  const AuthField({
    super.key,
    required this.label,
    required this.controller,
    required this.hint,
    required this.icon,
    this.obscureText = false,
    this.enabled = true,
    this.ltr = true,
    this.trailing,
    this.validator,
    this.onChanged,
    this.onSubmitted,
    this.keyboardType,
    this.textInputAction,
    this.autofillHints,
    this.autofocus = false,
    this.fieldKey,
  });

  final String label;
  final TextEditingController controller;
  final String hint;
  final IconData icon;
  final bool obscureText;
  final bool enabled;
  final bool ltr;
  final Widget? trailing;
  final FormFieldValidator<String>? validator;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final Iterable<String>? autofillHints;
  final bool autofocus;
  final Key? fieldKey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // The value is typed left to right, but an Arabic hint («8 أحرف على
    // الأقل») keeps the page direction so its number does not jump to the end.
    final pageDirection = Directionality.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        AuthFieldLabel(label),
        Directionality(
          textDirection: ltr ? TextDirection.ltr : Directionality.of(context),
          child: TextFormField(
            key: fieldKey,
            controller: controller,
            enabled: enabled,
            obscureText: obscureText,
            autofocus: autofocus,
            keyboardType: keyboardType,
            textInputAction: textInputAction,
            autofillHints: autofillHints,
            onChanged: onChanged,
            onFieldSubmitted: onSubmitted,
            validator: validator,
            style: theme.textTheme.bodyMedium,
            decoration: authInputDecoration(
              context,
              hintText: hint,
              prefixIcon: icon,
              suffixIcon: trailing,
            ).copyWith(
              constraints: const BoxConstraints(minHeight: kAuthControlHeight),
              errorMaxLines: 3,
              hintTextDirection: pageDirection,
            ),
          ),
        ),
      ],
    );
  }
}

/// Full-width 56dp primary button; shows a spinner while [busy].
class AuthPrimaryButton extends StatelessWidget {
  const AuthPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.busy = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return SizedBox(
      height: kAuthControlHeight,
      child: FilledButton(
        onPressed: busy ? null : onPressed,
        style: FilledButton.styleFrom(
          shape: const RoundedRectangleBorder(borderRadius: M3Shape.radiusMd),
          textStyle: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700),
          disabledBackgroundColor: busy ? scheme.primary : null,
          disabledForegroundColor: busy ? scheme.onPrimary : null,
        ),
        child: busy
            ? SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2.5, color: scheme.onPrimary),
              )
            : Text(label),
      ),
    );
  }
}

/// Centred text link in the primary colour.
class AuthTextLink extends StatelessWidget {
  const AuthTextLink({
    super.key,
    required this.label,
    required this.onPressed,
    this.bold = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: TextButton(
        onPressed: onPressed,
        child: Text(
          label,
          style: theme.textTheme.labelLarge?.copyWith(
            color: theme.colorScheme.primary,
            fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ),
    );
  }
}
