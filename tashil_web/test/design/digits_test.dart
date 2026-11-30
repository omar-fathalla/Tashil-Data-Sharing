import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/core/design/digits.dart';

void main() {
  group('TashilDigits', () {
    test('maps Arabic-Indic digits to Western', () {
      expect(TashilDigits.toWestern('٠١٢٣٤٥٦٧٨٩'), '0123456789');
    });

    test('maps Persian digits to Western', () {
      expect(TashilDigits.toWestern('۰۱۲۳۴۵۶۷۸۹'), '0123456789');
    });

    test('maps Arabic decimal and thousands separators', () {
      expect(TashilDigits.toWestern('١٬٢٥٠٫٥٠'), '1,250.50');
    });

    test('leaves Western digits and text alone', () {
      expect(
          TashilDigits.toWestern('فاتورة 1,250.50 ج.م'), 'فاتورة 1,250.50 ج.م');
      expect(TashilDigits.toWestern(''), '');
    });

    test('mixed input', () {
      expect(TashilDigits.toWestern('INV-٢٠٢٦-007'), 'INV-2026-007');
    });

    test('hasNonWestern', () {
      expect(TashilDigits.hasNonWestern('١٢٣'), isTrue);
      expect(TashilDigits.hasNonWestern('۱'), isTrue);
      expect(TashilDigits.hasNonWestern('123 أحمد'), isFalse);
    });
  });
}
