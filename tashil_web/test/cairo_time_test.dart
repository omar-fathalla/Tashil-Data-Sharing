import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/core/utils/cairo_time.dart';

void main() {
  test('winter time is UTC+2', () {
    expect(CairoTime.format(DateTime.utc(2026, 12, 2, 10, 5)), '2026-12-02 12:05');
    expect(CairoTime.format(DateTime.utc(2026, 12, 31, 22, 30)), '2027-01-01 00:30');
  });

  test('summer time is UTC+3 from the last Friday of April', () {
    // 2026: last Friday of April = 24th; DST starts 23rd 22:00 UTC.
    expect(CairoTime.isDst(DateTime.utc(2026, 4, 23, 21, 59)), isFalse);
    expect(CairoTime.isDst(DateTime.utc(2026, 4, 23, 22, 0)), isTrue);
    expect(CairoTime.format(DateTime.utc(2026, 7, 1, 10, 0)), '2026-07-01 13:00');
  });

  test('summer time ends after the last Thursday of October', () {
    // 2026: last Thursday of October = 29th; DST ends 29th 21:00 UTC.
    expect(CairoTime.isDst(DateTime.utc(2026, 10, 29, 20, 59)), isTrue);
    expect(CairoTime.isDst(DateTime.utc(2026, 10, 29, 21, 0)), isFalse);
    expect(CairoTime.format(DateTime.utc(2026, 11, 1, 10, 0)), '2026-11-01 12:00');
  });
}
