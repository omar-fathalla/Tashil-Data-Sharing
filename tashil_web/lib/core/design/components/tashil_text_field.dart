import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../digits.dart';
import '../tokens.dart';

/// Turns Arabic-Indic and Persian digits typed by the user into Western ones,
/// so "١٢٣" is stored and parsed as "123" (guide 4.9: Western digits).
class TashilDigitsFormatter extends TextInputFormatter {
  const TashilDigitsFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final text = TashilDigits.toWestern(newValue.text);
    if (text == newValue.text) return newValue;
    return newValue.copyWith(text: text);
  }
}

/// Outlined text field (guide C-08). The look comes from the theme's
/// `inputDecorationTheme`; this adds the rules:
///
/// - the label is always shown, short and on one line; [required] adds `*`;
/// - the error replaces the helper text and comes with an icon, so an error
///   is never colour-only;
/// - a read-only field looks normal and says "للقراءة فقط" (use [enabled] false
///   only for fields that do not apply right now);
/// - [maxLines] above 1 is capped at 4 lines;
/// - a currency goes after the amount: pass [suffixText] "ج.م".
///
/// Use inside a [TashilFormColumn] so fields get the right width and spacing.
class TashilTextField extends StatelessWidget {
  const TashilTextField({
    super.key,
    required this.label,
    this.controller,
    this.initialValue,
    this.hint,
    this.helper,
    this.errorText,
    this.required = false,
    this.readOnly = false,
    this.enabled = true,
    this.leadingIcon,
    this.trailing,
    this.suffixText,
    this.obscureText = false,
    this.keyboardType,
    this.textInputAction,
    this.onChanged,
    this.onSubmitted,
    this.validator,
    this.maxLines = 1,
    this.maxLength,
    this.normalizeDigits = false,
    this.inputFormatters,
    this.autofillHints,
    this.focusNode,
    this.autofocus = false,
    this.autovalidateMode,
    this.autocorrect = true,
    this.enableSuggestions = true,
    this.textDirection,
    this.style,
    this.decoration,
    this.semanticsIdentifier,
  }) : assert(controller == null || initialValue == null);

  static const String readOnlyNote = 'للقراءة فقط';
  static const int maxMultilineLines = 4;

  final String label;
  final TextEditingController? controller;
  final String? initialValue;
  final String? hint;
  final String? helper;

  /// Externally supplied error (a server message). The `validator` error, when
  /// the field is inside a `Form`, is shown the same way.
  final String? errorText;
  final bool required;
  final bool readOnly;
  final bool enabled;
  final IconData? leadingIcon;
  final Widget? trailing;
  final String? suffixText;
  final bool obscureText;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final FormFieldValidator<String>? validator;
  final int maxLines;
  final int? maxLength;

  /// Convert Arabic digits to Western as the user types.
  final bool normalizeDigits;
  final List<TextInputFormatter>? inputFormatters;
  final Iterable<String>? autofillHints;
  final FocusNode? focusNode;
  final bool autofocus;
  final AutovalidateMode? autovalidateMode;
  final bool autocorrect;
  final bool enableSuggestions;
  final TextDirection? textDirection;
  final TextStyle? style;

  /// Optional full decoration override (e.g. `authInputDecoration` on login
  /// screens). When null, uses the standard M3 outlined decoration.
  final InputDecoration? decoration;
  final String? semanticsIdentifier;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final lines = obscureText ? 1 : maxLines.clamp(1, maxMultilineLines);
    final field = TextFormField(
      controller: controller,
      initialValue: initialValue,
      focusNode: focusNode,
      autofocus: autofocus,
      readOnly: readOnly,
      enabled: enabled,
      obscureText: obscureText,
      keyboardType: lines > 1 ? TextInputType.multiline : keyboardType,
      textInputAction: textInputAction,
      onChanged: onChanged,
      onFieldSubmitted: onSubmitted,
      validator: validator,
      forceErrorText: errorText,
      autovalidateMode: autovalidateMode,
      minLines: 1,
      maxLines: lines,
      maxLength: maxLength,
      autofillHints: autofillHints,
      autocorrect: autocorrect,
      enableSuggestions: enableSuggestions,
      textDirection: textDirection,
      style: style,
      inputFormatters: [
        if (normalizeDigits) const TashilDigitsFormatter(),
        ...?inputFormatters,
      ],
      decoration: decoration ??
          InputDecoration(
            labelText: required ? '$label *' : label,
            hintText: hint,
            helperText: readOnly ? (helper ?? readOnlyNote) : helper,
            helperMaxLines: 2,
            errorMaxLines: 3,
            counterText: maxLength == null ? null : '',
            prefixIcon: leadingIcon == null ? null : Icon(leadingIcon),
            suffixIcon: trailing,
            suffixText: suffixText,
          ),
      errorBuilder: (context, message) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_rounded, size: 16.0, color: scheme.error),
          const SizedBox(width: TashilSpacing.xs),
          Expanded(
            child: Text(message, style: TextStyle(color: scheme.error)),
          ),
        ],
      ),
    );
    if (semanticsIdentifier == null) return field;
    return Semantics(identifier: semanticsIdentifier, child: field);
  }
}

/// Stacks form fields 16dp apart. From 600dp wide the fields stop at 560dp so
/// a single column of inputs does not stretch across a desktop screen.
class TashilFormColumn extends StatelessWidget {
  const TashilFormColumn({
    super.key,
    required this.children,
    this.maxWidth = 560.0,
  });

  final List<Widget> children;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: AlignmentDirectional.topStart,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0) const SizedBox(height: TashilSpacing.lg),
              children[i],
            ],
          ],
        ),
      ),
    );
  }
}

/// One note above a form that has required fields, instead of a legend on
/// every field.
class TashilRequiredFieldsNote extends StatelessWidget {
  const TashilRequiredFieldsNote({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      '* حقول مطلوبة',
      style: theme.textTheme.bodySmall
          ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
    );
  }
}
