import 'package:flutter/material.dart';

import '../../../../core/design/tokens.dart';
import '../../../../core/testing/test_semantics.dart';
import '../oos_chat_strings.dart';

/// Question box. Enter sends (single-line keyboard action, text wraps up to
/// four lines); the button is disabled while a question runs or the daily
/// quota is spent.
class OosChatComposer extends StatefulWidget {
  const OosChatComposer({
    super.key,
    required this.onSend,
    required this.enabled,
    required this.sending,
  });

  final ValueChanged<String> onSend;
  final bool enabled;
  final bool sending;

  static const int maxLength = 500;

  @override
  State<OosChatComposer> createState() => _OosChatComposerState();
}

class _OosChatComposerState extends State<OosChatComposer> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _controller.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  bool get _canSend => widget.enabled && _controller.text.trim().isNotEmpty;

  void _submit() {
    if (!_canSend) return;
    final text = _controller.text.trim();
    _controller.clear();
    widget.onSend(text);
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final t = OosChatStrings.of(context);
    final theme = Theme.of(context);
    final sendLabel = widget.sending ? t.sending : t.send;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: TextField(
            key: const ValueKey('oos_chat_input'),
            controller: _controller,
            focusNode: _focus,
            enabled: widget.enabled || widget.sending,
            readOnly: !widget.enabled,
            minLines: 1,
            maxLines: 4,
            maxLength: OosChatComposer.maxLength,
            keyboardType: TextInputType.text,
            textInputAction: TextInputAction.send,
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              labelText: t.composerLabel,
              hintText: t.composerHint,
              helperText: t.composerHelper,
              counterText: '',
              border: const OutlineInputBorder(
                borderRadius: TashilRadius.fullBorder,
              ),
              contentPadding: const EdgeInsetsDirectional.symmetric(
                horizontal: TashilSpacing.xl,
                vertical: TashilSpacing.md,
              ),
            ),
            style: theme.textTheme.bodyLarge,
          ),
        ),
        const SizedBox(width: TashilSpacing.md),
        Padding(
          padding: const EdgeInsetsDirectional.only(top: TashilSpacing.xs),
          child: TestSemantics.button(
            identifier: TestIds.oosChatSend,
            label: sendLabel,
            onPressed: _canSend ? _submit : null,
            child: FilledButton.icon(
              key: const ValueKey('oos_chat_send'),
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, TashilSizes.minTouch),
              ),
              onPressed: _canSend ? _submit : null,
              icon: widget.sending
                  ? const SizedBox.square(
                      dimension: TashilSizes.iconDense,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.send_rounded, size: TashilSizes.iconDense),
              label: Text(sendLabel),
            ),
          ),
        ),
      ],
    );
  }
}
