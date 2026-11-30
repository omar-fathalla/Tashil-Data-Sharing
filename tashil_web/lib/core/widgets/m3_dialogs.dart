import 'package:flutter/material.dart';

import '../design/components/tashil_dialogs.dart';

/// Shared confirm dialog: cancel [TextButton] + confirm filled or danger tonal.
/// Kept for existing callers; renders a [TashilConfirmDialog].
class M3ConfirmDialog extends StatelessWidget {
  const M3ConfirmDialog({
    super.key,
    required this.title,
    required this.message,
    required this.confirmLabel,
    this.cancelLabel = 'إلغاء',
    this.danger = false,
    this.onConfirm,
  });

  final String title;
  final String message;
  final String confirmLabel;
  final String cancelLabel;
  final bool danger;
  final VoidCallback? onConfirm;

  static Future<bool?> show(
    BuildContext context, {
    required String title,
    required String message,
    required String confirmLabel,
    String cancelLabel = 'إلغاء',
    bool danger = false,
  }) {
    return showTashilConfirmDialog(
      context,
      title: title,
      message: message,
      confirmLabel: confirmLabel,
      cancelLabel: cancelLabel,
      danger: danger,
    );
  }

  @override
  Widget build(BuildContext context) => TashilConfirmDialog(
        title: title,
        message: message,
        confirmLabel: confirmLabel,
        cancelLabel: cancelLabel,
        danger: danger,
        onConfirm: onConfirm,
      );
}
