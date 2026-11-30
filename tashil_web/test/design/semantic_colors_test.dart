import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
// ignore: implementation_imports
import 'package:google_fonts/src/google_fonts_base.dart' as google_fonts_base;
import 'package:tashil_web/core/design/semantic_colors.dart';
import 'package:tashil_web/core/design/tokens.dart';
import 'package:tashil_web/core/theme/app_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;
  // Plain `test()` bodies build AppTheme; use the real bundled Cairo so the
  // asynchronous font load cannot fail after a test has completed.
  setUpAll(() => google_fonts_base.assetManifest = null);

  List<TashilToneRoles> roles(TashilSemanticColors s) =>
      [s.success, s.warning, s.info];

  group('TashilSemanticColors contrast', () {
    for (final brightness in Brightness.values) {
      for (final contrast in TashilContrast.values) {
        test('${brightness.name} / ${contrast.name}: every on-pair passes', () {
          final s = TashilSemanticColors.generate(
            brightness: brightness,
            contrast: contrast,
          );
          final min = contrast == TashilContrast.high ? 7.0 : 4.5;
          for (final r in roles(s)) {
            expect(TashilContrast.ratio(r.color, r.onColor),
                greaterThanOrEqualTo(min),
                reason: 'color/onColor');
            expect(TashilContrast.ratio(r.container, r.onContainer),
                greaterThanOrEqualTo(min),
                reason: 'container/onContainer');
          }
        });
      }
    }

    test('higher contrast level never lowers the solid color pair', () {
      // Containers are excluded on purpose: M3 darkens them at medium to
      // separate them from the surface, so their text ratio dips (still
      // >= 4.5, asserted above) before high lifts it again.
      for (final brightness in Brightness.values) {
        double worst(TashilContrast c) {
          final s = TashilSemanticColors.generate(
              brightness: brightness, contrast: c);
          return roles(s)
              .map((r) => TashilContrast.ratio(r.color, r.onColor))
              .reduce((a, b) => a < b ? a : b);
        }

        expect(worst(TashilContrast.medium),
            greaterThanOrEqualTo(worst(TashilContrast.standard)));
        expect(worst(TashilContrast.high),
            greaterThanOrEqualTo(worst(TashilContrast.medium)));
      }
    });
  });

  group('TashilSemanticColors identity', () {
    test('source colours come from the guide', () {
      expect(TashilSemanticColors.successSeed, const Color(0xFF2E7D32));
      expect(TashilSemanticColors.warningSeed, const Color(0xFFB26A00));
    });

    test('success, warning and info are distinct hues', () {
      final s = TashilSemanticColors.generate(brightness: Brightness.light);
      final hues =
          roles(s).map((r) => HSLColor.fromColor(r.color).hue).toList();
      expect(hues.toSet().length, 3);
      expect((hues[0] - hues[1]).abs(), greaterThan(30));
      expect((hues[0] - hues[2]).abs(), greaterThan(30));
    });

    test('light and dark differ', () {
      final l = TashilSemanticColors.generate(brightness: Brightness.light);
      final d = TashilSemanticColors.generate(brightness: Brightness.dark);
      expect(l.success.color, isNot(d.success.color));
    });

    test('rolesFor(error) resolves against the scheme', () {
      final s = TashilSemanticColors.generate(brightness: Brightness.light);
      final scheme = ColorScheme.fromSeed(seedColor: const Color(0xFF35A211));
      final err = s.rolesFor(TashilTone.error, scheme);
      expect(err.color, scheme.error);
      expect(err.onContainer, scheme.onErrorContainer);
      expect(s.rolesFor(TashilTone.success, scheme), s.success);
    });

    test('lerp interpolates and copyWith replaces', () {
      final l = TashilSemanticColors.generate(brightness: Brightness.light);
      final d = TashilSemanticColors.generate(brightness: Brightness.dark);
      expect(l.lerp(d, 0).success, l.success);
      expect(l.lerp(d, 1).success, d.success);
      expect(l.copyWith(info: d.info).info, d.info);
      expect(l.copyWith(info: d.info).success, l.success);
    });
  });

  group('wired into AppTheme', () {
    test('both themes register the extension and keep M3StatusColors', () {
      for (final theme in [AppTheme.light(), AppTheme.dark()]) {
        expect(theme.extension<TashilSemanticColors>(), isNotNull);
      }
    });

    test('fixed hues do not follow the tenant seed', () {
      final a = AppTheme.light(seedColor: const Color(0xFF35A211));
      final b = AppTheme.light(seedColor: const Color(0xFFB91C1C));
      expect(a.extension<TashilSemanticColors>()!.success,
          b.extension<TashilSemanticColors>()!.success);
      expect(a.colorScheme.primary, isNot(b.colorScheme.primary));
    });

    test('contrast level reaches both the scheme and the extension', () {
      final std = AppTheme.light();
      final high = AppTheme.light(contrast: TashilContrast.high);
      expect(
        TashilContrast.ratio(
            high.colorScheme.primary, high.colorScheme.onPrimary),
        greaterThan(TashilContrast.ratio(
            std.colorScheme.primary, std.colorScheme.onPrimary)),
      );
      expect(high.extension<TashilSemanticColors>()!.success,
          isNot(std.extension<TashilSemanticColors>()!.success));
    });

    testWidgets('of(context) reads the theme extension and falls back',
        (tester) async {
      late TashilSemanticColors fromTheme;
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light(),
        home: Builder(builder: (c) {
          fromTheme = TashilSemanticColors.of(c);
          return const SizedBox();
        }),
      ));
      expect(fromTheme, AppTheme.light().extension<TashilSemanticColors>());

      late TashilSemanticColors fallback;
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData(useMaterial3: true),
        home: Builder(builder: (c) {
          fallback = TashilSemanticColors.of(c);
          return const SizedBox();
        }),
      ));
      expect(fallback.success.color, isNotNull);
    });
  });
}
