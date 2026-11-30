import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../digits.dart';
import 'tashil_text_field.dart';

/// Date field (guide C-14): type day/month/year (Arabic digits are accepted
/// and converted) or open the calendar. Dates read `dd/MM/yyyy`.
class TashilDateField extends StatefulWidget {
  const TashilDateField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    required this.firstDate,
    required this.lastDate,
    this.required = false,
    this.errorText,
    this.enabled = true,
    this.helper,
    this.semanticsIdentifier,
  });

  final String label;
  final DateTime? value;
  final ValueChanged<DateTime?> onChanged;
  final DateTime firstDate;
  final DateTime lastDate;
  final bool required;
  final String? errorText;
  final bool enabled;
  final String? helper;
  final String? semanticsIdentifier;

  static const String formatError = 'اكتب التاريخ بصيغة يوم/شهر/سنة';
  static const String rangeError = 'التاريخ خارج المدى المسموح';

  /// `dd/MM/yyyy` with Western digits.
  static String format(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year.toString().padLeft(4, '0')}';

  /// Parses `d/M/yyyy` (or `-` / `.` separators, Arabic digits); null when the
  /// text is not a real calendar date (31/02 is rejected, not rolled over).
  static DateTime? parse(String text) {
    final m = RegExp(r'^\s*(\d{1,2})[/\-.](\d{1,2})[/\-.](\d{4})\s*$')
        .firstMatch(TashilDigits.toWestern(text));
    if (m == null) return null;
    final d = int.parse(m.group(1)!);
    final mo = int.parse(m.group(2)!);
    final y = int.parse(m.group(3)!);
    final date = DateTime(y, mo, d);
    if (date.year != y || date.month != mo || date.day != d) return null;
    return date;
  }

  @override
  State<TashilDateField> createState() => _TashilDateFieldState();
}

class _TashilDateFieldState extends State<TashilDateField> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(
      text: widget.value == null ? '' : TashilDateField.format(widget.value!),
    );
  }

  @override
  void didUpdateWidget(TashilDateField oldWidget) {
    super.didUpdateWidget(oldWidget);
    final current = TashilDateField.parse(_controller.text);
    if (widget.value != current && widget.value != oldWidget.value) {
      _controller.text =
          widget.value == null ? '' : TashilDateField.format(widget.value!);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool _inRange(DateTime d) =>
      !d.isBefore(widget.firstDate) && !d.isAfter(widget.lastDate);

  String? _validate(String? text) {
    final t = (text ?? '').trim();
    if (t.isEmpty) return widget.required ? 'التاريخ مطلوب' : null;
    final d = TashilDateField.parse(t);
    if (d == null) return TashilDateField.formatError;
    if (!_inRange(d)) return TashilDateField.rangeError;
    return null;
  }

  void _typed(String text) {
    if (text.trim().isEmpty) {
      widget.onChanged(null);
      return;
    }
    final d = TashilDateField.parse(text);
    if (d != null && _inRange(d)) widget.onChanged(d);
  }

  Future<void> _pick() async {
    final initial = TashilDateField.parse(_controller.text);
    final picked = await showDatePicker(
      context: context,
      initialDate: initial != null && _inRange(initial)
          ? initial
          : (DateTime.now().isBefore(widget.firstDate)
              ? widget.firstDate
              : (DateTime.now().isAfter(widget.lastDate)
                  ? widget.lastDate
                  : DateTime.now())),
      firstDate: widget.firstDate,
      lastDate: widget.lastDate,
    );
    if (picked == null) return;
    _controller.text = TashilDateField.format(picked);
    widget.onChanged(picked);
  }

  @override
  Widget build(BuildContext context) {
    return TashilTextField(
      label: widget.label,
      controller: _controller,
      required: widget.required,
      enabled: widget.enabled,
      errorText: widget.errorText,
      helper: widget.helper ?? 'يوم/شهر/سنة',
      hint: 'dd/mm/yyyy',
      keyboardType: TextInputType.datetime,
      normalizeDigits: true,
      inputFormatters: [
        FilteringTextInputFormatter.allow(RegExp(r'[0-9/\-.]')),
        LengthLimitingTextInputFormatter(10),
      ],
      validator: _validate,
      autovalidateMode: AutovalidateMode.onUserInteraction,
      onChanged: _typed,
      semanticsIdentifier: widget.semanticsIdentifier,
      trailing: IconButton(
        tooltip: 'اختيار من التقويم',
        onPressed: widget.enabled ? _pick : null,
        icon: const Icon(Icons.calendar_month_rounded),
      ),
    );
  }
}
