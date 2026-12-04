import 'package:flutter/material.dart';

import '../../../core/design/components/tashil_button_group.dart';
import '../../../core/design/components/tashil_dialogs.dart';
import '../../../core/design/components/tashil_text_field.dart';
import '../../../core/design/tokens.dart';
import '../../../core/widgets/m3_feedback.dart';
import '../data/oos_chat_models.dart';
import '../data/oos_chat_repository.dart';
import 'oos_chat_controller.dart';
import 'oos_chat_strings.dart';

/// Wraps content shown in a route (dialog, sheet) so it keeps the chat
/// language and text direction, which a route does not inherit from the page.
Widget oosChatScope({required bool english, required Widget child}) {
  return OosChatLanguage(
    english: english,
    child: Directionality(
      textDirection: english ? TextDirection.ltr : TextDirection.rtl,
      child: child,
    ),
  );
}

String oosActionFailureText(OosChatException e, OosChatStrings t) {
  switch (e.kind) {
    case OosChatFailureKind.tooLarge:
      return t.tooLarge;
    case OosChatFailureKind.notFound:
      return t.notFound;
    case OosChatFailureKind.quotaExceeded:
      return t.quotaTitle;
    case OosChatFailureKind.network:
      return t.errorNetwork;
    case OosChatFailureKind.unauthorized:
      return t.errorUnauthorized;
    default:
      return t.actionFailed;
  }
}

/// User-facing saved-report operations: dialogs, confirmation and feedback on
/// top of [OosChatController]. [context] must sit under the chat language
/// scope and stay mounted (the workspace context, not a sheet's).
class OosSavedActions {
  OosSavedActions({required this.controller, required this.context});

  final OosChatController controller;
  final BuildContext context;

  OosChatStrings get _t => OosChatStrings.of(context);
  bool get _english => OosChatLanguage.of(context);

  void _failed(OosChatException e) {
    if (!context.mounted) return;
    M3Feedback.showError(context, oosActionFailureText(e, _t));
  }

  void _done(String message) {
    if (!context.mounted) return;
    M3Feedback.showSuccess(context, message);
  }

  Future<void> save(OosChatTurn turn) async {
    final report = turn.report;
    if (report == null || turn.savedId != null || turn.saving) return;
    final result = await showTashilDialog<OosSaveRequest>(
      context: context,
      builder: (_) => oosChatScope(
        english: _english,
        child: OosSaveDialog(
          initialTitle: report.title.isNotEmpty ? report.title : turn.question,
        ),
      ),
    );
    if (result == null) return;
    final error = await controller.saveTurn(
      turn,
      title: result.title,
      mode: result.mode,
    );
    if (error != null) {
      _failed(error);
    } else {
      _done(_t.savedOk);
    }
  }

  Future<void> rename(OosSavedReport item) async {
    final title = await showTashilDialog<String>(
      context: context,
      builder: (_) => oosChatScope(
        english: _english,
        child: OosRenameDialog(initialTitle: item.title),
      ),
    );
    if (title == null || title == item.title) return;
    final error = await controller.rename(item.id, title);
    if (error != null) {
      _failed(error);
    } else {
      _done(_t.renamedOk);
    }
  }

  Future<void> togglePin(OosSavedReport item) async {
    final pin = !item.pinned;
    final error = await controller.setPinned(item.id, pin);
    if (error != null) {
      _failed(error);
    } else {
      _done(pin ? _t.pinnedOk : _t.unpinnedOk);
    }
  }

  Future<void> toggleMode(OosSavedReport item) async {
    final next = item.mode == OosSaveMode.snapshot
        ? OosSaveMode.rerun
        : OosSaveMode.snapshot;
    final error = await controller.setMode(item.id, next);
    if (error != null) {
      _failed(error);
    } else {
      _done(_t.modeChangedOk);
    }
  }

  Future<void> rerun(String id) async {
    final error = await controller.rerunSaved(id);
    if (error != null) {
      _failed(error);
    } else {
      _done(_t.rerunOk);
    }
  }

  Future<void> delete(OosSavedReport item) async {
    final t = _t;
    final confirmed = await showTashilDialog<bool>(
      context: context,
      builder: (ctx) => oosChatScope(
        english: _english,
        child: TashilConfirmDialog(
          title: t.deleteTitle,
          message: t.deleteBody(item.title),
          confirmLabel: t.delete,
          cancelLabel: t.cancel,
          danger: true,
          onConfirm: () => Navigator.of(ctx).pop(true),
        ),
      ),
    );
    if (confirmed != true) return;
    final error = await controller.delete(item.id);
    if (error != null && error.kind != OosChatFailureKind.notFound) {
      _failed(error);
    } else {
      _done(_t.deletedOk);
    }
  }
}

class OosSaveRequest {
  const OosSaveRequest(this.title, this.mode);

  final String title;
  final OosSaveMode mode;
}

const int _kMaxTitle = 80;

class OosSaveDialog extends StatefulWidget {
  const OosSaveDialog({super.key, required this.initialTitle});

  final String initialTitle;

  @override
  State<OosSaveDialog> createState() => _OosSaveDialogState();
}

class _OosSaveDialogState extends State<OosSaveDialog> {
  late final TextEditingController _title =
      TextEditingController(text: widget.initialTitle);
  OosSaveMode _mode = OosSaveMode.snapshot;
  bool _showError = false;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  void _submit() {
    final v = _title.text.trim();
    if (v.isEmpty) {
      setState(() => _showError = true);
      return;
    }
    Navigator.of(context).pop(OosSaveRequest(v, _mode));
  }

  @override
  Widget build(BuildContext context) {
    final t = OosChatStrings.of(context);
    final theme = Theme.of(context);
    return TashilDialog(
      key: const ValueKey('oos_save_dialog'),
      title: t.saveDialogTitle,
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TashilTextField(
              key: const ValueKey('oos_save_name'),
              controller: _title,
              label: t.saveNameLabel,
              autofocus: true,
              maxLength: _kMaxTitle,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _submit(),
              onChanged: (_) {
                if (_showError) setState(() => _showError = false);
              },
              errorText: _showError ? t.nameRequired : null,
            ),
            const SizedBox(height: TashilSpacing.md),
            Text(t.saveModeLabel, style: theme.textTheme.labelLarge),
            const SizedBox(height: TashilSpacing.sm),
            TashilConnectedButtonGroup<OosSaveMode>(
              segments: [
                TashilSegment(
                  value: OosSaveMode.snapshot,
                  label: t.modeSnapshot,
                  icon: Icons.photo_camera_rounded,
                ),
                TashilSegment(
                  value: OosSaveMode.rerun,
                  label: t.modeRerun,
                  icon: Icons.sync_rounded,
                ),
              ],
              selected: _mode,
              onChanged: (v) => setState(() => _mode = v),
            ),
            const SizedBox(height: TashilSpacing.sm),
            Text(
              _mode == OosSaveMode.snapshot
                  ? t.modeSnapshotHint
                  : t.modeRerunHint,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(t.cancel),
        ),
        FilledButton(
          key: const ValueKey('oos_save_confirm'),
          onPressed: _submit,
          child: Text(t.saveConfirm),
        ),
      ],
    );
  }
}

class OosRenameDialog extends StatefulWidget {
  const OosRenameDialog({super.key, required this.initialTitle});

  final String initialTitle;

  @override
  State<OosRenameDialog> createState() => _OosRenameDialogState();
}

class _OosRenameDialogState extends State<OosRenameDialog> {
  late final TextEditingController _title =
      TextEditingController(text: widget.initialTitle);
  bool _showError = false;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  void _submit() {
    final v = _title.text.trim();
    if (v.isEmpty) {
      setState(() => _showError = true);
      return;
    }
    Navigator.of(context).pop(v);
  }

  @override
  Widget build(BuildContext context) {
    final t = OosChatStrings.of(context);
    return TashilDialog(
      key: const ValueKey('oos_rename_dialog'),
      title: t.renameDialogTitle,
      content: SizedBox(
        width: 420,
        child: TashilTextField(
          key: const ValueKey('oos_rename_name'),
          controller: _title,
          label: t.saveNameLabel,
          autofocus: true,
          maxLength: _kMaxTitle,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _submit(),
          onChanged: (_) {
            if (_showError) setState(() => _showError = false);
          },
          errorText: _showError ? t.nameRequired : null,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(t.cancel),
        ),
        FilledButton(
          key: const ValueKey('oos_rename_confirm'),
          onPressed: _submit,
          child: Text(t.renameConfirm),
        ),
      ],
    );
  }
}
