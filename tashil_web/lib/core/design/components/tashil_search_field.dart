import 'dart:async';

import 'package:flutter/material.dart';

import '../tokens.dart';

/// Search bar (guide C-09): a pill on `surfaceContainerHigh` with a search
/// icon and, once there is text, a clear button.
///
/// [onSubmitted] runs on Enter, which is how a Bluetooth barcode scanner
/// (it types like a keyboard and presses Enter) triggers a search. [onChanged]
/// fires on every keystroke; [onDebouncedChanged] after [debounce] of quiet,
/// for searches that hit the server.
class TashilSearchField extends StatefulWidget {
  const TashilSearchField({
    super.key,
    this.controller,
    this.hintText = 'بحث',
    this.onChanged,
    this.onDebouncedChanged,
    this.onSubmitted,
    this.onCleared,
    this.debounce = const Duration(milliseconds: 350),
    this.autofocus = false,
    this.focusNode,
    this.semanticsIdentifier,
  });

  final TextEditingController? controller;
  final String hintText;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onDebouncedChanged;
  final ValueChanged<String>? onSubmitted;
  final VoidCallback? onCleared;
  final Duration debounce;
  final bool autofocus;
  final FocusNode? focusNode;
  final String? semanticsIdentifier;

  @override
  State<TashilSearchField> createState() => _TashilSearchFieldState();
}

class _TashilSearchFieldState extends State<TashilSearchField> {
  TextEditingController? _own;
  FocusNode? _ownFocus;
  Timer? _timer;

  TextEditingController get _controller =>
      widget.controller ?? (_own ??= TextEditingController());

  @override
  void initState() {
    super.initState();
    _controller.addListener(_rebuild);
  }

  @override
  void didUpdateWidget(TashilSearchField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      (oldWidget.controller ?? _own)?.removeListener(_rebuild);
      _controller.addListener(_rebuild);
    }
  }

  FocusNode get _focus => widget.focusNode ?? (_ownFocus ??= FocusNode());

  void _rebuild() => setState(() {});

  void _changed(String value) {
    widget.onChanged?.call(value);
    if (widget.onDebouncedChanged == null) return;
    _timer?.cancel();
    _timer = Timer(
      widget.debounce,
      () => widget.onDebouncedChanged!(value),
    );
  }

  /// Clears the text and puts the caret back in the field. Tapping the clear button moves
  /// focus away, and on the web the hidden `<input>` only re-syncs with the controller
  /// while it is focused; without this the old text stays in the DOM and in assistive tech.
  void _clear() {
    _controller.value = TextEditingValue.empty;
    _focus.requestFocus();
    _timer?.cancel();
    widget.onChanged?.call('');
    widget.onDebouncedChanged?.call('');
    widget.onCleared?.call();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.removeListener(_rebuild);
    _own?.dispose();
    _ownFocus?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bar = SearchBar(
      controller: _controller,
      focusNode: _focus,
      autoFocus: widget.autofocus,
      hintText: widget.hintText,
      elevation: const WidgetStatePropertyAll(0),
      backgroundColor: WidgetStatePropertyAll(scheme.surfaceContainerHigh),
      constraints: const BoxConstraints(minHeight: TashilSizes.minTouch),
      padding: const WidgetStatePropertyAll(
        EdgeInsetsDirectional.symmetric(horizontal: TashilSpacing.lg),
      ),
      leading: const Icon(Icons.search_rounded),
      trailing: [
        if (_controller.text.isNotEmpty)
          IconButton(
            tooltip: 'مسح',
            onPressed: _clear,
            icon: const Icon(Icons.close_rounded),
          ),
      ],
      onChanged: _changed,
      onSubmitted: widget.onSubmitted,
    );
    if (widget.semanticsIdentifier == null) return bar;
    return Semantics(identifier: widget.semanticsIdentifier, child: bar);
  }
}
