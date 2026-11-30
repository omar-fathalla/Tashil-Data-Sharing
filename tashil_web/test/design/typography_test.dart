import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
// ignore: implementation_imports
import 'package:google_fonts/src/google_fonts_base.dart' as google_fonts_base;
import 'package:tashil_web/core/design/typography.dart';
import 'package:tashil_web/core/theme/app_theme.dart';
import 'package:tashil_web/core/theme/m3_typography.dart';

/// Guide 4.3 table: role, size, latin line height, arabic line height,
/// regular weight, emphasized weight.
const _guide = <TashilTextRole, (double, double, double, int, int)>{
  TashilTextRole.displayLarge: (57, 64, 68, 400, 500),
  TashilTextRole.displayMedium: (45, 52, 56, 400, 500),
  TashilTextRole.displaySmall: (36, 44, 47, 400, 500),
  TashilTextRole.headlineLarge: (32, 40, 43, 400, 500),
  TashilTextRole.headlineMedium: (28, 36, 39, 400, 500),
  TashilTextRole.headlineSmall: (24, 32, 34, 400, 500),
  TashilTextRole.titleLarge: (22, 28, 30, 400, 500),
  TashilTextRole.titleMedium: (16, 24, 26, 500, 700),
  TashilTextRole.titleSmall: (14, 20, 21, 500, 700),
  TashilTextRole.bodyLarge: (16, 24, 26, 400, 500),
  TashilTextRole.bodyMedium: (14, 20, 21, 400, 500),
  TashilTextRole.bodySmall: (12, 16, 17, 400, 500),
  TashilTextRole.labelLarge: (14, 20, 21, 500, 700),
  TashilTextRole.labelMedium: (12, 16, 17, 500, 700),
  TashilTextRole.labelSmall: (11, 16, 17, 500, 700),
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;
  // Plain `test()` bodies build AppTheme; use the real bundled Cairo so the
  // asynchronous font load cannot fail after a test has completed.
  setUpAll(() => google_fonts_base.assetManifest = null);

  group('TashilType scale', () {
    test('covers all 15 roles', () {
      expect(TashilType.scale.length, 15);
      expect(TashilType.scale.keys.toSet(), TashilTextRole.values.toSet());
    });

    test('matches the guide table', () {
      _guide.forEach((role, g) {
        final s = TashilType.scale[role]!;
        expect(s.size, g.$1, reason: '$role size');
        expect(s.latinLineHeight, g.$2, reason: '$role latin line height');
        expect(s.arabicLineHeight, g.$3, reason: '$role arabic line height');
        expect(s.weight.value, g.$4, reason: '$role weight');
        expect(s.emphasizedWeight.value, g.$5, reason: '$role emphasized');
      });
    });

    test('Arabic line height is Latin + 7%, rounded to the dp', () {
      for (final e in TashilType.scale.entries) {
        final s = e.value;
        expect(
          s.arabicLineHeight,
          closeTo(s.latinLineHeight * TashilType.arabicLineHeightFactor, 0.5),
          reason: '${e.key}',
        );
        expect(s.arabicLineHeight, greaterThan(s.latinLineHeight));
      }
    });

    test('no weight in the scale exceeds w700', () {
      for (final s in TashilType.scale.values) {
        expect(TashilType.isWithinMaxWeight(s.weight), isTrue);
        expect(TashilType.isWithinMaxWeight(s.emphasizedWeight), isTrue);
        expect(s.emphasizedWeight.value, greaterThan(s.weight.value));
      }
      expect(TashilType.isWithinMaxWeight(FontWeight.w800), isFalse);
      expect(TashilType.isWithinMaxWeight(FontWeight.w900), isFalse);
    });

    test('Cairo is both the brand and the plain family', () {
      expect(TashilType.brandFont, 'Cairo');
      expect(TashilType.plainFont, 'Cairo');
    });
  });

  group('AppTheme text theme', () {
    TextTheme textOf(ThemeData t) => t.textTheme;

    test('keeps the pre-design-system sizes, weights and line heights', () {
      // Frozen values of the theme before the design system landed. A change
      // here is a visible change on every page: do it deliberately.
      const frozen = <TashilTextRole, (double, int, double)>{
        TashilTextRole.displayLarge: (57, 400, 64 / 57),
        TashilTextRole.displayMedium: (45, 400, 52 / 45),
        TashilTextRole.displaySmall: (36, 400, 44 / 36),
        TashilTextRole.headlineLarge: (32, 400, 40 / 32),
        TashilTextRole.headlineMedium: (28, 400, 36 / 28),
        TashilTextRole.headlineSmall: (24, 400, 32 / 24),
        TashilTextRole.titleLarge: (22, 400, 28 / 22),
        TashilTextRole.titleMedium: (16, 500, 24 / 16),
        TashilTextRole.titleSmall: (14, 500, 20 / 14),
        TashilTextRole.bodyLarge: (16, 400, 24 / 16),
        TashilTextRole.bodyMedium: (14, 400, 20 / 14),
        TashilTextRole.bodySmall: (12, 400, 16 / 12),
        TashilTextRole.labelLarge: (14, 500, 20 / 14),
        TashilTextRole.labelMedium: (12, 500, 16 / 12),
        TashilTextRole.labelSmall: (11, 500, 16 / 11),
      };
      for (final theme in [AppTheme.light(), AppTheme.dark()]) {
        frozen.forEach((role, f) {
          final style = TashilType.styleFor(textOf(theme), role)!;
          expect(style.fontSize, f.$1, reason: '$role size');
          expect(style.fontWeight, FontWeight.values[f.$2 ~/ 100 - 1],
              reason: '$role weight');
          expect(style.height, f.$3, reason: '$role height');
        });
      }
    });

    test('text colours are unchanged (onSurface / onSurfaceVariant)', () {
      final t = AppTheme.light();
      final s = t.colorScheme;
      expect(t.textTheme.titleLarge!.color, s.onSurface);
      expect(t.textTheme.bodyLarge!.color, s.onSurface);
      expect(t.textTheme.titleSmall!.color, s.onSurfaceVariant);
      expect(t.textTheme.bodyMedium!.color, s.onSurfaceVariant);
      expect(t.textTheme.bodySmall!.color, s.onSurfaceVariant);
      expect(t.textTheme.labelLarge!.letterSpacing, 0.1);
    });

    test('symbol fallback font is still applied to every role', () {
      final t = AppTheme.light().textTheme;
      for (final role in TashilTextRole.values) {
        expect(TashilType.styleFor(t, role)!.fontFamilyFallback,
            contains(AppFontFallback.symbolFamily),
            reason: '$role');
      }
    });

    test('theme default weights never exceed w700', () {
      for (final theme in [AppTheme.light(), AppTheme.dark()]) {
        final styles = <String, TextStyle?>{
          for (final role in TashilTextRole.values)
            role.name: TashilType.styleFor(theme.textTheme, role),
          'popupMenu': theme.popupMenuTheme.textStyle,
          'dropdownMenu': theme.dropdownMenuTheme.textStyle,
          'chipLabel': theme.chipTheme.labelStyle,
          'chipSecondaryLabel': theme.chipTheme.secondaryLabelStyle,
          'tabLabel': theme.tabBarTheme.labelStyle,
          'appBarTitle': theme.appBarTheme.titleTextStyle,
          'snackBar': theme.snackBarTheme.contentTextStyle,
          'dataHeading': theme.dataTableTheme.headingTextStyle,
          'dataCell': theme.dataTableTheme.dataTextStyle,
          'tooltip': theme.tooltipTheme.textStyle,
          'listTileTitle': theme.listTileTheme.titleTextStyle,
        };
        styles.forEach((name, style) {
          expect(TashilType.isWithinMaxWeight(style?.fontWeight), isTrue,
              reason: '$name uses ${style?.fontWeight}');
        });
      }
    });
  });

  group('arabicLineHeight switch', () {
    test('off by default', () {
      final style = AppTheme.light().textTheme.bodyMedium!;
      expect(style.height! * style.fontSize!, closeTo(20, 1e-9));
    });

    test('on gives the Arabic column of the guide', () {
      final t = AppTheme.light(arabicLineHeight: true).textTheme;
      for (final role in TashilTextRole.values) {
        final s = TashilType.styleFor(t, role)!;
        final spec = TashilType.scale[role]!;
        expect(s.height! * s.fontSize!, closeTo(spec.arabicLineHeight, 1e-9),
            reason: '$role');
      }
    });

    test('only line height changes', () {
      final off = AppTheme.light().textTheme;
      final on = AppTheme.light(arabicLineHeight: true).textTheme;
      for (final role in TashilTextRole.values) {
        final a = TashilType.styleFor(off, role)!;
        final b = TashilType.styleFor(on, role)!;
        expect(b.fontSize, a.fontSize);
        expect(b.fontWeight, a.fontWeight);
        expect(b.color, a.color);
        expect(b.height, isNot(a.height));
      }
    });
  });

  group('emphasized and tabular', () {
    test('emphasized raises the weight by the guide step, max w700', () {
      final t = AppTheme.light().textTheme;
      expect(TashilType.emphasized(t, TashilTextRole.bodyMedium).fontWeight,
          FontWeight.w500);
      expect(TashilType.emphasized(t, TashilTextRole.titleMedium).fontWeight,
          FontWeight.w700);
      expect(TashilType.emphasized(t, TashilTextRole.labelLarge).fontWeight,
          FontWeight.w700);
      for (final role in TashilTextRole.values) {
        expect(
            TashilType.isWithinMaxWeight(
                TashilType.emphasized(t, role).fontWeight),
            isTrue);
      }
    });

    test('emphasized keeps size and colour of the base style', () {
      final t = AppTheme.light().textTheme;
      final base = t.titleSmall!;
      final e = TashilType.emphasized(t, TashilTextRole.titleSmall);
      expect(e.fontSize, base.fontSize);
      expect(e.color, base.color);
    });

    test('tabular adds the feature once and keeps existing ones', () {
      final s = TashilType.tabular(const TextStyle(
        fontFeatures: [FontFeature.slashedZero()],
      ));
      expect(s.fontFeatures, contains(const FontFeature.tabularFigures()));
      expect(s.fontFeatures, contains(const FontFeature.slashedZero()));
      expect(TashilType.tabular(const TextStyle()).fontFeatures!.length, 1);
    });
  });
}
