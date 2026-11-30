/// Western-digit helpers (guide 4.11): the UI always shows 0-9, while input
/// fields accept Arabic-Indic digits (U+0660..U+0669) and Persian digits
/// (U+06F0..U+06F9) typed on an Arabic keyboard.
abstract final class TashilDigits {
  /// Replaces Arabic-Indic and Persian digits with ASCII digits. Also maps the
  /// Arabic decimal (U+066B) and thousands (U+066C) separators to `.` and `,`.
  static String toWestern(String input) {
    if (input.isEmpty) return input;
    final out = StringBuffer();
    for (final unit in input.codeUnits) {
      if (unit >= 0x0660 && unit <= 0x0669) {
        out.writeCharCode(0x30 + unit - 0x0660);
      } else if (unit >= 0x06F0 && unit <= 0x06F9) {
        out.writeCharCode(0x30 + unit - 0x06F0);
      } else if (unit == 0x066B) {
        out.write('.');
      } else if (unit == 0x066C) {
        out.write(',');
      } else {
        out.writeCharCode(unit);
      }
    }
    return out.toString();
  }

  /// True when [input] contains any Arabic-Indic or Persian digit.
  static bool hasNonWestern(String input) {
    for (final unit in input.codeUnits) {
      if ((unit >= 0x0660 && unit <= 0x0669) ||
          (unit >= 0x06F0 && unit <= 0x06F9)) {
        return true;
      }
    }
    return false;
  }
}
