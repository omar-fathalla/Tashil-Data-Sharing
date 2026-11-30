import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
// ignore: implementation_imports
import 'package:google_fonts/src/google_fonts_base.dart' as google_fonts_base;
import 'package:tashil_web/core/design/typography.dart';
import 'package:tashil_web/core/theme/app_theme.dart';

import '../support/font_cmap.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const weights = <String, int>{
    'Regular': 400,
    'Medium': 500,
    'SemiBold': 600,
    'Bold': 700,
  };

  group('bundled Cairo (assets/fonts/cairo)', () {
    test('pubspec declares the asset folder', () {
      expect(File('pubspec.yaml').readAsStringSync(),
          contains('assets/fonts/cairo/'));
    });

    test('license is shipped next to the fonts', () {
      expect(File('assets/fonts/cairo/OFL.txt').existsSync(), isTrue);
    });

    test('static instances for w400..w700 exist with the right weight class',
        () {
      weights.forEach((name, weight) {
        final file = File('assets/fonts/cairo/Cairo-$name.ttf');
        expect(file.existsSync(), isTrue, reason: '$name missing');
        final bytes = Uint8List.fromList(file.readAsBytesSync());
        expect(bytes.length, greaterThan(50 * 1024));
        expect(String.fromCharCodes(bytes.sublist(0, 4)),
            anyOf('\u0000\u0001\u0000\u0000', 'true'));
        expect(usWeightClass(bytes), weight, reason: '$name weight class');
      });
    });

    test(
        'every instance covers Western digits, Arabic letters and money glyphs',
        () {
      final required = <int>{
        for (var c = 0x30; c <= 0x39; c++) c,
        0x2C,
        0x2E,
        0x25,
        0x2B,
        0x2D,
        for (var c = 0x0627; c <= 0x063A; c++) c,
        for (var c = 0x0641; c <= 0x064A; c++) c,
        0x061F,
        0x066B,
        0x066C,
      };
      weights.forEach((name, _) {
        final bytes = Uint8List.fromList(
            File('assets/fonts/cairo/Cairo-$name.ttf').readAsBytesSync());
        final covered = cmapCodepoints(bytes);
        final missing = required.where((c) => !covered.contains(c)).toList();
        expect(missing, isEmpty,
            reason: '$name misses ${missing.map((c) => c.toRadixString(16))}');
      });
    });

    test(
        'same glyph coverage as the variable font used by the golden/fit tests',
        () {
      final variable = cmapCodepoints(Uint8List.fromList(
          File('test/fonts/Cairo-Variable.ttf').readAsBytesSync()));
      final regular = cmapCodepoints(Uint8List.fromList(
          File('assets/fonts/cairo/Cairo-Regular.ttf').readAsBytesSync()));
      expect(regular, variable);
    });

    testWidgets(
        'google_fonts resolves the theme weights from the bundle without the network',
        (tester) async {
      GoogleFonts.config.allowRuntimeFetching = false;
      // The suite-wide test config hides the bundled fonts; use the real manifest here.
      google_fonts_base.assetManifest = null;
      final logs = <String>[];
      await runZoned(
        () async {
          await tester.runAsync(() async {
            for (final role in TashilTextRole.values) {
              final style =
                  TashilType.styleFor(AppTheme.light().textTheme, role)!;
              expect(style.fontFamily, startsWith('Cairo_'));
            }
            for (final w in [
              FontWeight.w400,
              FontWeight.w500,
              FontWeight.w600,
              FontWeight.w700
            ]) {
              GoogleFonts.cairo(fontWeight: w);
            }
            await GoogleFonts.pendingFonts();
          });
        },
        zoneSpecification: ZoneSpecification(
          print: (self, parent, zone, line) => logs.add(line),
        ),
      );
      expect(logs.where((l) => l.contains('unable to load')), isEmpty,
          reason: logs.join('\n'));
    });
  });
}
