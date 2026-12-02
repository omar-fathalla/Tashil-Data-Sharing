/// Africa/Cairo wall-clock time without a timezone database.
///
/// Egypt is UTC+2 (EET) and UTC+3 (EEST) from the last Friday of April,
/// 00:00 local, until the last Thursday of October, 24:00 local.
abstract final class CairoTime {
  static DateTime _lastWeekday(int year, int month, int weekday) {
    var d = DateTime.utc(year, month + 1, 0);
    while (d.weekday != weekday) {
      d = d.subtract(const Duration(days: 1));
    }
    return d;
  }

  /// True when [utc] falls inside Egypt's daylight-saving period.
  static bool isDst(DateTime utc) {
    final u = utc.toUtc();
    // 00:00 EET on the last Friday of April = 22:00 UTC the day before.
    final start = _lastWeekday(u.year, 4, DateTime.friday)
        .subtract(const Duration(hours: 2));
    // 24:00 EEST on the last Thursday of October = 21:00 UTC that Thursday.
    final end = _lastWeekday(u.year, 10, DateTime.thursday)
        .add(const Duration(hours: 21));
    return !u.isBefore(start) && u.isBefore(end);
  }

  /// [utc] shifted to Cairo wall-clock time (the result is flagged UTC but its
  /// fields read as Cairo local time).
  static DateTime fromUtc(DateTime utc) {
    final u = utc.toUtc();
    return u.add(Duration(hours: isDst(u) ? 3 : 2));
  }

  /// `YYYY-MM-DD HH:mm` in Cairo time, Western digits.
  static String format(DateTime utc) {
    final c = fromUtc(utc);
    String two(int v) => v.toString().padLeft(2, '0');
    return '${c.year}-${two(c.month)}-${two(c.day)} ${two(c.hour)}:${two(c.minute)}';
  }
}
