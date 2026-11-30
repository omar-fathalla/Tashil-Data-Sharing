import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/core/design/components/tashil_status_tag.dart';
import 'package:tashil_web/core/design/tokens.dart';
import 'package:tashil_web/core/theme/app_theme.dart';

import 'component_harness.dart';

void main() {
  group('TashilStatusTag', () {
    testWidgets('is 24dp tall when dense and 32dp otherwise', (tester) async {
      await pumpComponent(
        tester,
        const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TashilStatusTag(key: ValueKey('d'), label: 'متاح'),
            TashilStatusTag(key: ValueKey('r'), label: 'متاح', dense: false),
            TashilStatusTag(
              key: ValueKey('i'),
              label: 'متاح',
              icon: Icons.check_circle_rounded,
            ),
          ],
        ),
      );
      expect(tester.getSize(find.byKey(const ValueKey('d'))).height, 24);
      expect(tester.getSize(find.byKey(const ValueKey('r'))).height, 32);
      expect(tester.getSize(find.byKey(const ValueKey('i'))).height, 24);
    });

    testWidgets('is read-only: no ink, no tap target', (tester) async {
      await pumpComponent(tester, const TashilStatusTag(label: 'متاح'));
      expect(find.byType(InkWell), findsNothing);
      expect(find.byType(Chip), findsNothing);
      expect(find.byType(GestureDetector), findsNothing);
    });

    testWidgets('is a pill', (tester) async {
      await pumpComponent(tester, const TashilStatusTag(label: 'متاح'));
      final box = tester.widget<DecoratedBox>(find.descendant(
          of: find.byType(TashilStatusTag),
          matching: find.byType(DecoratedBox)));
      expect((box.decoration as ShapeDecoration).shape, isA<StadiumBorder>());
    });

    testWidgets('semanticsLabel replaces the visible label for readers',
        (tester) async {
      final handle = tester.ensureSemantics();
      await pumpComponent(
        tester,
        const TashilStatusTag(
          label: 'متاح',
          tone: TashilStatusTone.success,
          semanticsLabel: 'الحالة: متاح',
        ),
      );
      expect(find.bySemanticsLabel('الحالة: متاح'), findsOneWidget);
      handle.dispose();
    });

    for (final dark in [false, true]) {
      for (final contrast in TashilContrast.values) {
        testWidgets(
            'every tone passes contrast (${dark ? 'dark' : 'light'}, ${contrast.name})',
            (tester) async {
          final theme = dark
              ? AppTheme.dark(contrast: contrast)
              : AppTheme.light(contrast: contrast);
          late BuildContext ctx;
          await pumpComponent(
            tester,
            Builder(builder: (c) {
              ctx = c;
              return const SizedBox();
            }),
            theme: theme,
          );
          final min = contrast == TashilContrast.high ? 7.0 : 4.5;
          for (final tone in TashilStatusTone.values) {
            final (bg, fg) = TashilStatusTag.colorsFor(ctx, tone);
            expect(TashilContrast.ratio(bg, fg), greaterThanOrEqualTo(min),
                reason: tone.name);
          }
        });
      }
    }

    testWidgets('tones are visually distinct', (tester) async {
      late BuildContext ctx;
      await pumpComponent(
        tester,
        Builder(builder: (c) {
          ctx = c;
          return const SizedBox();
        }),
      );
      final bgs = {
        for (final t in TashilStatusTone.values)
          TashilStatusTag.colorsFor(ctx, t).$1,
      };
      expect(bgs.length, TashilStatusTone.values.length);
    });
  });
}
