import 'package:flutter/material.dart';

import '../../../../core/design/components/tashil_status_tag.dart';
import '../../../../core/utils/cairo_time.dart';

/// Formatting and Arabic labels shared by the AI usage page, its tables and
/// its details sheet. Values are plain strings; [ltr] isolates a value that
/// sits inside an Arabic sentence so `$`, `%`, `-` and `.` stay in place.
abstract final class AiUsageFormat {
  /// Left-to-right isolate (LRI … PDI) for a value inside Arabic text.
  static String ltr(String value) => '\u2066$value\u2069';

  /// `$12.50`; amounts under a dollar get 3–4 decimals so cents stay visible.
  static String usd(double v, {int? digits}) {
    final abs = v.abs();
    final d = digits ?? (abs == 0 || abs >= 1 ? 2 : (abs >= 0.01 ? 3 : 4));
    final s = '\$${abs.toStringAsFixed(d)}';
    return v < 0 ? '-$s' : s;
  }

  /// A per-million rate without trailing zeros: `$2`, `$2.5`.
  static String rate(double v) {
    var s = v.toStringAsFixed(2);
    if (s.contains('.')) {
      s = s.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
    }
    return '\$$s';
  }

  /// `1,234,567` with Western digits.
  static String count(int v) {
    final s = v.abs().toString();
    final b = StringBuffer(v < 0 ? '-' : '');
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
      b.write(s[i]);
    }
    return b.toString();
  }

  /// `1.84M`, `146.2K`, `950`.
  static String compact(int v) {
    if (v.abs() >= 1000000) return '${_trim(v / 1000000, 2)}M';
    if (v.abs() >= 1000) return '${_trim(v / 1000, 1)}K';
    return '$v';
  }

  static String _trim(double v, int digits) {
    var s = v.toStringAsFixed(digits);
    if (s.contains('.')) {
      s = s.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
    }
    return s;
  }

  /// `62.2%`.
  static String percent(double v) => '${v.toStringAsFixed(1)}%';

  /// Duration in seconds with one decimal: `4.2 ث`.
  static String seconds(int ms) => '${(ms / 1000).toStringAsFixed(1)} ث';

  static const monthNames = [
    'يناير',
    'فبراير',
    'مارس',
    'أبريل',
    'مايو',
    'يونيو',
    'يوليو',
    'أغسطس',
    'سبتمبر',
    'أكتوبر',
    'نوفمبر',
    'ديسمبر',
  ];

  /// `ديسمبر 2026` for `2026-12`.
  static String monthLabel(String month) {
    final y = month.substring(0, 4);
    final m = int.parse(month.substring(5, 7));
    return '${monthNames[m - 1]} $y';
  }

  /// `10 ديسمبر` for `2026-12-10`.
  static String dayLabel(String day) {
    final m = int.tryParse(day.length >= 7 ? day.substring(5, 7) : '') ?? 1;
    final d = int.tryParse(day.length >= 10 ? day.substring(8, 10) : '') ?? 1;
    return '$d ${monthNames[(m - 1).clamp(0, 11)]}';
  }

  /// Cairo date (`2026-12-02`) and time (`12:05`) as separate strings, so they
  /// are never joined into one run that BiDi can reorder.
  static (String date, String time) cairo(DateTime utc) {
    final s = CairoTime.format(utc);
    final i = s.indexOf(' ');
    return (s.substring(0, i), s.substring(i + 1));
  }

  /// `2026-12-02 10:05 UTC`.
  static String utc(DateTime utc) {
    final u = utc.toUtc();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${u.year}-${two(u.month)}-${two(u.day)} ${two(u.hour)}:${two(u.minute)} UTC';
  }

  /// Provider bucket used by the model filter.
  static String providerKey(String provider) {
    final p = provider.trim().toLowerCase();
    return p.isEmpty || p == 'none' ? 'none' : p;
  }

  /// Short provider name for filters and the recent table.
  static String providerName(String provider) =>
      switch (providerKey(provider)) {
        'anthropic' => 'Claude',
        'gemini' => 'Gemini',
        'none' => 'بدون نموذج',
        final other => other,
      };

  /// Model name without the provider repeated after it.
  static String modelName(String provider, String model) {
    if (model.trim().isNotEmpty) return model.trim();
    return providerKey(provider) == 'none' ? 'بدون نموذج' : provider;
  }

  /// Provider tag shown under a model: paid Anthropic, the free Gemini
  /// fallback, or no model at all.
  static (String, TashilStatusTone) providerTag(String provider) =>
      switch (providerKey(provider)) {
        'anthropic' => ('Anthropic مدفوع', TashilStatusTone.info),
        'gemini' => ('Gemini بديل', TashilStatusTone.warning),
        'none' => ('بدون نموذج', TashilStatusTone.neutral),
        final other => (other, TashilStatusTone.neutral),
      };

  /// `ok` / `fallback` / `error` → label, tone and icon.
  static (String, TashilStatusTone, IconData) outcome(String outcome) =>
      switch (outcome) {
        'fallback' => (
            'تحويل لـ Gemini',
            TashilStatusTone.warning,
            Icons.swap_horiz_rounded
          ),
        'error' => ('خطأ', TashilStatusTone.error, Icons.error_rounded),
        _ => ('ناجح', TashilStatusTone.success, Icons.check_circle_rounded),
      };

  /// Question status from the chat log, in Arabic.
  static String status(String status) => switch (status) {
        '' || 'ok' => 'مكتمل',
        'insufficient_data' => 'بيانات غير كافية',
        'refused' => 'مرفوض حسب القواعد',
        'data_unavailable' => 'بيانات الشركة غير متاحة',
        'quota_exceeded' => 'تجاوز الحد اليومي',
        final other => other,
      };
}
