// TDS-34: temporary passwords use Random.secure() with length & character variety;
// no fixed or time-derived passwords remain in tashil_web/lib.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/core/network/password_reset.dart';
import 'package:tashil_web/core/security/secure_password_generator.dart';

void main() {
  group('SecurePasswordGenerator', () {
    test('produces 16-char passwords with upper, lower, digit, and symbol', () {
      for (var i = 0; i < 50; i++) {
        final pw = SecurePasswordGenerator.generate();
        expect(pw.length, SecurePasswordGenerator.defaultLength);
        expect(RegExp(r'[A-Z]').hasMatch(pw), isTrue, reason: 'missing upper: $pw');
        expect(RegExp(r'[a-z]').hasMatch(pw), isTrue, reason: 'missing lower: $pw');
        expect(RegExp(r'[0-9]').hasMatch(pw), isTrue, reason: 'missing digit: $pw');
        expect(RegExp(r'[^A-Za-z0-9]').hasMatch(pw), isTrue, reason: 'missing symbol: $pw');
        expect(PasswordPolicy.isValid(pw), isTrue);
      }
    });

    test('produces distinct values across repeated calls', () {
      final generated = <String>{
        for (var i = 0; i < 100; i++) SecurePasswordGenerator.generate(),
      };
      expect(generated.length, 100);
    });

    test('rejects length below minLength', () {
      expect(
        () => SecurePasswordGenerator.generate(length: 8),
        throwsArgumentError,
      );
    });

    test('uses Random.secure() and never DateTime', () {
      final src =
          File('lib/core/security/secure_password_generator.dart').readAsStringSync();
      expect(src, contains('Random.secure()'));
      expect(src, isNot(contains('DateTime')));
    });

    test('no fixed or time-derived temporary passwords remain in lib/', () {
      final forbidden = RegExp(
        r'Tsh!|TashilPass2026|Tsh!Reset2026|millisecondsSinceEpoch.*Pass',
      );
      final libDir = Directory('lib');
      for (final entity in libDir.listSync(recursive: true)) {
        if (entity is File && entity.path.endsWith('.dart')) {
          final content = entity.readAsStringSync();
          expect(
            forbidden.hasMatch(content),
            isFalse,
            reason: 'forbidden fixed/time-derived password pattern in ${entity.path}',
          );
        }
      }
    });
  });
}
