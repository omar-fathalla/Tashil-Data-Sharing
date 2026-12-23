import 'package:flutter/material.dart';

/// Widest a dialog gets on a large screen (guide 5.6). Narrower screens use
/// the theme's own inset padding.
const double kTashilDialogMaxWidth = 560.0;

/// Opens [builder] as a dialog on the root navigator.
///
/// One entry point so every dialog gets the same barrier, Esc handling and
/// width cap. [barrierDismissible] defaults to true; pass false while a save
/// is running or when the user must answer.
Future<T?> showTashilDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
  String? barrierLabel,
  double maxWidth = kTashilDialogMaxWidth,
}) {
  // The root navigator sits above the shell's RTL Directionality.
  final direction = Directionality.maybeOf(context) ?? TextDirection.rtl;
  return showDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierLabel: barrierLabel,
    builder: (ctx) => Directionality(
      textDirection: direction,
      child: Align(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: Builder(builder: builder),
        ),
      ),
    ),
  );
}

/// The dialog surface: title, scrollable content and actions. Styling comes
/// from `dialogTheme` (28dp corners, surfaceContainerHigh).
class TashilDialog extends StatelessWidget {
  const TashilDialog({
    super.key,
    required this.title,
    required this.content,
    this.actions = const [],
    this.icon,
    this.iconColor,
    this.centered = false,
  });

  final String title;
  final Widget content;
  final List<Widget> actions;

  /// Optional icon above the title (warnings and errors only).
  final IconData? icon;
  final Color? iconColor;

  /// Centre the title and content (warnings with a single action).
  final bool centered;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      scrollable: true,
      icon: icon == null
          ? null
          : Icon(icon, size: 36.0, color: iconColor ?? theme.colorScheme.error),
      title: Text(
        title,
        textAlign: centered ? TextAlign.center : null,
        style: theme.textTheme.headlineSmall,
      ),
      content: content,
      actionsAlignment: centered ? MainAxisAlignment.center : null,
      actions: actions,
    );
  }
}

/// Confirm dialog. The confirm button names what will happen
/// ("إلغاء الفاتورة", not "نعم"). [danger] switches it to the error tonal
/// style for actions that cannot be undone.
class TashilConfirmDialog extends StatelessWidget {
  const TashilConfirmDialog({
    super.key,
    required this.title,
    required this.message,
    required this.confirmLabel,
    this.cancelLabel = 'إلغاء',
    this.danger = false,
    this.onConfirm,
    this.confirmKey,
  });

  final String title;
  final String message;
  final String confirmLabel;
  final String cancelLabel;
  final bool danger;
  final VoidCallback? onConfirm;
  final Key? confirmKey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final confirm = onConfirm ?? () => Navigator.of(context).pop(true);
    return TashilDialog(
      title: title,
      content: Text(message, style: theme.textTheme.bodyMedium),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(cancelLabel),
        ),
        if (danger)
          FilledButton.tonal(
            key: confirmKey,
            style: FilledButton.styleFrom(
              backgroundColor: scheme.errorContainer,
              foregroundColor: scheme.onErrorContainer,
            ),
            onPressed: confirm,
            child: Text(confirmLabel),
          )
        else
          FilledButton(
              key: confirmKey,
              onPressed: confirm,
              child: Text(confirmLabel)),
      ],
    );
  }
}

/// Shows a [TashilConfirmDialog]; completes with true only when confirmed
/// (false or null otherwise).
Future<bool?> showTashilConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  String cancelLabel = 'إلغاء',
  bool danger = false,
  Key? confirmKey,
}) {
  return showTashilDialog<bool>(
    context: context,
    builder: (ctx) => TashilConfirmDialog(
      title: title,
      message: message,
      confirmLabel: confirmLabel,
      cancelLabel: cancelLabel,
      danger: danger,
      confirmKey: confirmKey,
      onConfirm: () => Navigator.of(ctx).pop(true),
    ),
  );
}

/// One option of [showTashilChoiceDialog].
class TashilChoice<T> {
  const TashilChoice({required this.value, required this.label, this.subtitle});

  final T value;
  final String label;
  final String? subtitle;
}

/// Pick one value from a short list. Tapping an option closes the dialog
/// with that value; Cancel (or Esc) completes with null.
Future<T?> showTashilChoiceDialog<T>(
  BuildContext context, {
  required String title,
  required List<TashilChoice<T>> choices,
  T? selected,
  String cancelLabel = 'إلغاء',
}) {
  return showTashilDialog<T>(
    context: context,
    builder: (ctx) {
      final scheme = Theme.of(ctx).colorScheme;
      return TashilDialog(
        title: title,
        content: SizedBox(
          width: double.maxFinite,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final c in choices)
                Semantics(
                  inMutuallyExclusiveGroup: true,
                  selected: c.value == selected,
                  child: ListTile(
                    key: ValueKey('tashil_choice_${c.value}'),
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      c.value == selected
                          ? Icons.radio_button_checked_rounded
                          : Icons.radio_button_unchecked_rounded,
                      color: c.value == selected
                          ? scheme.primary
                          : scheme.onSurfaceVariant,
                    ),
                    title: Text(c.label),
                    subtitle: c.subtitle == null ? null : Text(c.subtitle!),
                    onTap: () => Navigator.of(ctx).pop(c.value),
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(cancelLabel),
          ),
        ],
      );
    },
  );
}

/// Dialog around a form. Submit runs [onSubmit]; while it runs both buttons
/// are disabled, the submit button shows a spinner and the dialog cannot be
/// dismissed by Esc. [onSubmit] returns true to close the dialog (result true)
/// or false to stay open (for example after showing a server error).
///
/// Pass [formKey] to validate the [form] first; submit does nothing while it
/// is invalid.
class TashilFormDialog extends StatefulWidget {
  const TashilFormDialog({
    super.key,
    required this.title,
    required this.form,
    required this.onSubmit,
    this.formKey,
    this.submitLabel = 'حفظ',
    this.cancelLabel = 'إلغاء',
  });

  final String title;
  final Widget form;
  final Future<bool> Function() onSubmit;
  final GlobalKey<FormState>? formKey;
  final String submitLabel;
  final String cancelLabel;

  static Future<bool?> show(
    BuildContext context, {
    required String title,
    required Widget form,
    required Future<bool> Function() onSubmit,
    GlobalKey<FormState>? formKey,
    String submitLabel = 'حفظ',
    String cancelLabel = 'إلغاء',
  }) {
    return showTashilDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => TashilFormDialog(
        title: title,
        form: form,
        onSubmit: onSubmit,
        formKey: formKey,
        submitLabel: submitLabel,
        cancelLabel: cancelLabel,
      ),
    );
  }

  @override
  State<TashilFormDialog> createState() => _TashilFormDialogState();
}

class _TashilFormDialogState extends State<TashilFormDialog> {
  bool _busy = false;

  Future<void> _submit() async {
    if (widget.formKey?.currentState?.validate() == false) return;
    setState(() => _busy = true);
    var close = false;
    try {
      close = await widget.onSubmit();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (close && mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_busy,
      child: TashilDialog(
        title: widget.title,
        content: widget.form,
        actions: [
          TextButton(
            onPressed: _busy ? null : () => Navigator.of(context).pop(false),
            child: Text(widget.cancelLabel),
          ),
          FilledButton(
            onPressed: _busy ? null : _submit,
            child: _busy
                ? SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  )
                : Text(widget.submitLabel),
          ),
        ],
      ),
    );
  }
}
