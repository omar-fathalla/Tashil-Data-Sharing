import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/core/design/tokens.dart';
import 'package:tashil_web/core/theme/m3_spacing.dart';

void main() {
  group('TashilSpacing', () {
    test('values match the guide table', () {
      expect(TashilSpacing.xs, 4);
      expect(TashilSpacing.sm, 8);
      expect(TashilSpacing.md, 12);
      expect(TashilSpacing.lg, 16);
      expect(TashilSpacing.xl, 24);
      expect(TashilSpacing.xxl, 32);
      expect(TashilSpacing.page, 16);
    });

    test('every token sits on the 4dp grid and the scale ascends', () {
      for (final v in TashilSpacing.scale) {
        expect(v % 4, 0, reason: '$v is off the 4dp grid');
      }
      final sorted = [...TashilSpacing.scale]..sort();
      expect(TashilSpacing.scale, sorted);
    });

    test('legacy M3Spacing values are untouched', () {
      expect(M3Spacing.xxs, 4);
      expect(M3Spacing.xs, 8);
      expect(M3Spacing.s12, 12);
      expect(M3Spacing.sm, 16);
      expect(M3Spacing.md, 24);
      expect(M3Spacing.lg, 32);
    });

    test('legacyRename preserves the dp value', () {
      const legacy = <String, double>{
        'M3Spacing.xxs': M3Spacing.xxs,
        'M3Spacing.xs': M3Spacing.xs,
        'M3Spacing.s12': M3Spacing.s12,
        'M3Spacing.sm': M3Spacing.sm,
        'M3Spacing.md': M3Spacing.md,
        'M3Spacing.lg': M3Spacing.lg,
      };
      const next = <String, double>{
        'TashilSpacing.xs': TashilSpacing.xs,
        'TashilSpacing.sm': TashilSpacing.sm,
        'TashilSpacing.md': TashilSpacing.md,
        'TashilSpacing.lg': TashilSpacing.lg,
        'TashilSpacing.xl': TashilSpacing.xl,
        'TashilSpacing.xxl': TashilSpacing.xxl,
      };
      expect(TashilSpacing.legacyRename.keys.toSet(), legacy.keys.toSet());
      TashilSpacing.legacyRename.forEach((from, to) {
        expect(legacy[from], next[to], reason: '$from -> $to changes size');
      });
    });

    test('page margin: 16dp under 600dp, 24dp from 600dp', () {
      expect(TashilSpacing.pageMarginForWidth(599.9), 16);
      expect(TashilSpacing.pageMarginForWidth(600), 24);
      expect(TashilSpacing.pageMarginForWidth(1440), 24);
    });

    test('inset helpers are directional', () {
      expect(TashilSpacing.allLg, isA<EdgeInsetsDirectional>());
      expect(TashilSpacing.allLg.start, 16);
    });

    test('divider insets', () {
      expect(TashilDividerInset.both, 16);
      expect(TashilDividerInset.afterIcon, 56);
      expect(TashilDividerInset.afterThumbnail, 88);
    });
  });

  group('TashilRadius', () {
    test('values match the guide table', () {
      expect(TashilRadius.none, 0);
      expect(TashilRadius.extraSmall, 4);
      expect(TashilRadius.small, 8);
      expect(TashilRadius.medium, 12);
      expect(TashilRadius.large, 16);
      expect(TashilRadius.extraLarge, 28);
      expect(TashilRadius.full, 999);
    });

    test('border radii and shapes use the same values', () {
      expect(TashilRadius.mediumBorder, BorderRadius.circular(12));
      expect(
          TashilRadius.extraLargeShape.borderRadius, BorderRadius.circular(28));
      expect(TashilRadius.fullShape, isA<StadiumBorder>());
    });
  });

  group('TashilSizes', () {
    test('touch targets', () {
      expect(TashilSizes.minTouch, 48);
      expect(TashilSizes.minPointer, 44);
      expect(TashilSizes.targetGap, 8);
      expect(TashilSizes.thumbnail, 56);
    });

    test('targetFor picks 44 with a mouse and 48 otherwise', () {
      expect(TashilSizes.targetFor(pointerIsMouse: true), 44);
      expect(TashilSizes.targetFor(pointerIsMouse: false), 48);
    });

    test('navigation rail widths follow the guide', () {
      expect(TashilSizes.navRailCollapsed, 96);
      expect(TashilSizes.navRailExtended, 240);
    });
  });

  group('TashilContrast', () {
    test('levels map to ColorScheme contrastLevel', () {
      expect(TashilContrast.standard.level, 0);
      expect(TashilContrast.medium.level, 0.5);
      expect(TashilContrast.high.level, 1);
    });

    test('high contrast request selects the high level', () {
      expect(TashilContrast.fromHighContrast(true), TashilContrast.high);
      expect(TashilContrast.fromHighContrast(false), TashilContrast.standard);
    });

    testWidgets('of(context) follows MediaQuery.highContrast', (tester) async {
      late TashilContrast seen;
      Future<void> pump(bool high) => tester.pumpWidget(
            MediaQuery(
              data: MediaQueryData(highContrast: high),
              child: Builder(builder: (context) {
                seen = TashilContrast.of(context);
                return const SizedBox();
              }),
            ),
          );
      await pump(false);
      expect(seen, TashilContrast.standard);
      await pump(true);
      expect(seen, TashilContrast.high);
    });

    test('ratio is symmetric and spans 1..21', () {
      const black = Color(0xFF000000);
      const white = Color(0xFFFFFFFF);
      expect(TashilContrast.ratio(black, white), closeTo(21, 0.01));
      expect(TashilContrast.ratio(white, black), closeTo(21, 0.01));
      expect(TashilContrast.ratio(white, white), 1);
    });

    test('a higher level yields a higher contrast scheme', () {
      const seed = Color(0xFF35A211);
      double onPrimary(TashilContrast c) {
        final s = ColorScheme.fromSeed(
          seedColor: seed,
          contrastLevel: c.level,
          dynamicSchemeVariant: DynamicSchemeVariant.tonalSpot,
        );
        return TashilContrast.ratio(s.primary, s.onPrimary);
      }

      expect(onPrimary(TashilContrast.high),
          greaterThan(onPrimary(TashilContrast.standard)));
      expect(onPrimary(TashilContrast.high), greaterThanOrEqualTo(7));
    });
  });

  group('TashilInsets and TashilGap match the legacy M3Spacing values', () {
    test('insets', () {
      expect(TashilInsets.allSm, M3Spacing.pXs);
      expect(TashilInsets.allLg, M3Spacing.pSm);
      expect(TashilInsets.allXl, M3Spacing.pMd);
      expect(TashilInsets.allXxl, M3Spacing.pLg);
      expect(TashilInsets.hLg, M3Spacing.pHSm);
      expect(TashilInsets.hXl, M3Spacing.pHMd);
      expect(TashilInsets.hXxl, M3Spacing.pHLg);
      expect(TashilInsets.vLg, M3Spacing.pVSm);
      expect(TashilInsets.vXl, M3Spacing.pVMd);
    });

    test('gaps', () {
      bool same(SizedBox a, SizedBox b) =>
          a.width == b.width && a.height == b.height;
      expect(same(TashilGap.xs, M3Spacing.gapXXS), isTrue);
      expect(same(TashilGap.sm, M3Spacing.gapXS), isTrue);
      expect(same(TashilGap.lg, M3Spacing.gapSM), isTrue);
      expect(same(TashilGap.xl, M3Spacing.gapMD), isTrue);
      expect(same(TashilGap.xxl, M3Spacing.gapLG), isTrue);
      expect(same(TashilGap.hSm, M3Spacing.hGapXS), isTrue);
      expect(same(TashilGap.hLg, M3Spacing.hGapSM), isTrue);
      expect(same(TashilGap.hXl, M3Spacing.hGapMD), isTrue);
    });
  });
}
