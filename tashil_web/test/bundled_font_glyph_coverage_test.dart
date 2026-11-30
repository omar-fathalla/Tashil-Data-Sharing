// Every character we put on screen (signed percents, money, ▲▼, LRI/PDI
// isolates) must exist in the fonts shipped with the app. CanvasKit does
// not use the browser's system fallback, so a missing glyph paints tofu.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:tashil_web/core/theme/app_theme.dart';
import 'package:tashil_web/core/theme/m3_typography.dart';
import 'package:tashil_web/core/utils/currency_formatter.dart';

import 'support/font_cmap.dart';

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  late Set<int> covered;

  setUpAll(() {
    final cairo = File('test/fonts/Cairo-Variable.ttf').readAsBytesSync();
    final symbolsPath = File('fonts/NotoSansSymbols2-Arrows.ttf').existsSync()
        ? 'fonts/NotoSansSymbols2-Arrows.ttf'
        : 'test/fonts/NotoSansSymbols2-Arrows.ttf';
    final symbols = File(symbolsPath).readAsBytesSync();
    covered = {
      ...cmapCodepoints(Uint8List.fromList(cairo)),
      ...cmapCodepoints(Uint8List.fromList(symbols)),
    };
  });

  test('bundled fonts cover every formatter / arrow / isolate character', () {
    const formatChars = {0x2060, 0x2066, 0x2067, 0x2068, 0x2069};
    final samples = <String>[
      CurrencyFormatter.formatSignedPct(-17.9),
      CurrencyFormatter.formatSignedPct(12),
      CurrencyFormatter.formatSignedPct(0),
      CurrencyFormatter.formatSignedPct(0, plusForZero: true),
      CurrencyFormatter.formatCompactEGP(-847),
      CurrencyFormatter.formatCompactEGP(-45080),
      CurrencyFormatter.formatCompactEGP(401000),
      CurrencyFormatter.formatCompactEGP(1850000),
      CurrencyFormatter.formatUnits(-847),
      CurrencyFormatter.formatMarginSummary(-4600000, -60.3),
      '▲243 ▼46',
      '▲ زاد · ▼ نزل · يناير - أكتوبر',
      '98.0 ▲',
      '46.5 ▼',
      'نسبة\u00A0%',
      'هامش السلسلة: ${CurrencyFormatter.formatSignedPct(-5.0)}',
      '${CurrencyFormatter.formatSignedPct(0, plusForZero: true)} عن الشهر السابق',
    ];
    final missing = <String>[];
    for (final sample in samples) {
      for (final cp in sample.runes) {
        // Spaces / newlines are always fine; skip ASCII control except we
        // explicitly require the bidi isolates to have a (zero-width) glyph.
        if (cp < 0x20) continue;
        if (!covered.contains(cp)) {
          missing.add(
            'U+${cp.toRadixString(16).toUpperCase().padLeft(4, '0')} '
            '${String.fromCharCode(cp)} in "$sample"',
          );
        }
      }
    }
    expect(missing, isEmpty, reason: missing.join('; '));
    for (final cp in formatChars) {
      expect(covered.contains(cp), isTrue, reason: 'isolate U+${cp.toRadixString(16)}');
    }
    for (final cp in [0x25B2, 0x25BC, 0x2212]) {
      expect(covered.contains(cp), isTrue, reason: 'U+${cp.toRadixString(16)}');
    }
  });

  test('AppFontFallback is applied on every text role of a theme', () {
    const base = TextTheme(
      headlineSmall: TextStyle(fontFamily: 'Cairo'),
      titleLarge: TextStyle(fontFamily: 'Cairo'),
      titleMedium: TextStyle(fontFamily: 'Cairo'),
      bodySmall: TextStyle(fontFamily: 'Cairo'),
      bodyMedium: TextStyle(fontFamily: 'Cairo'),
      labelSmall: TextStyle(fontFamily: 'Cairo'),
      labelMedium: TextStyle(fontFamily: 'Cairo'),
    );
    final theme = AppFontFallback.apply(base);
    for (final style in [
      theme.headlineSmall,
      theme.titleLarge,
      theme.titleMedium,
      theme.bodySmall,
      theme.bodyMedium,
      theme.labelSmall,
      theme.labelMedium,
    ]) {
      expect(
        style?.fontFamilyFallback,
        contains(AppFontFallback.symbolFamily),
      );
    }
  });

  testWidgets('AppTheme.light registers the symbol fallback', (tester) async {
    late TextTheme theme;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light(),
      home: Builder(builder: (context) {
        theme = Theme.of(context).textTheme;
        return const SizedBox();
      }),
    ));
    expect(
      theme.bodySmall?.fontFamilyFallback,
      contains(AppFontFallback.symbolFamily),
    );
    expect(
      theme.headlineSmall?.fontFamilyFallback,
      contains(AppFontFallback.symbolFamily),
    );
  });
}
