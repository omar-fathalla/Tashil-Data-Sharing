import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/core/design/components/tashil_button_group.dart';
import 'package:tashil_web/core/design/tokens.dart';

import 'component_harness.dart';

ButtonStyleButton _button(WidgetTester tester, String label) =>
    tester.widget<ButtonStyleButton>(
      find.ancestor(
        of: find.text(label),
        matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
      ),
    );

void main() {
  group('TashilButtonGroup', () {
    testWidgets('renders every kind and fires onPressed', (tester) async {
      final pressed = <String>[];
      await pumpComponent(
        tester,
        TashilButtonGroup(items: [
          TashilButtonItem(
              label: 'حفظ',
              kind: TashilButtonKind.filled,
              onPressed: () => pressed.add('save')),
          TashilButtonItem(
              label: 'تصدير',
              icon: Icons.download_rounded,
              onPressed: () => pressed.add('export')),
          TashilButtonItem(
              label: 'إلغاء',
              kind: TashilButtonKind.text,
              onPressed: () => pressed.add('cancel')),
          TashilButtonItem(
              label: 'تحديث',
              kind: TashilButtonKind.outlined,
              onPressed: () => pressed.add('refresh')),
          TashilButtonItem(
              label: 'حذف',
              kind: TashilButtonKind.danger,
              onPressed: () => pressed.add('delete')),
        ]),
      );
      for (final l in ['حفظ', 'تصدير', 'إلغاء', 'تحديث', 'حذف']) {
        await tester.tap(find.text(l));
      }
      expect(pressed, ['save', 'export', 'cancel', 'refresh', 'delete']);
      expect(find.byIcon(Icons.download_rounded), findsOneWidget);
    });

    testWidgets('buttons are 12dp apart and wrap instead of overflowing',
        (tester) async {
      await pumpComponent(
        tester,
        TashilButtonGroup(items: [
          for (final l in ['واحد', 'اثنين', 'ثلاثة', 'أربعة'])
            TashilButtonItem(label: l, onPressed: () {}),
        ]),
        width: 220,
      );
      expect(tester.takeException(), isNull);
      final a = tester.getRect(find.text('واحد'));
      final b = tester.getRect(find.text('اثنين'));
      if ((a.center.dy - b.center.dy).abs() < 1) {
        // Same row: padding on both buttons plus the 12dp gap.
        expect((a.left - b.right) > TashilSpacing.md, isTrue);
      }
    });

    testWidgets('a loading item is disabled and shows a spinner',
        (tester) async {
      var calls = 0;
      await pumpComponent(
        tester,
        TashilButtonGroup(items: [
          TashilButtonItem(
              label: 'رفع', isLoading: true, onPressed: () => calls++),
        ]),
      );
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(_button(tester, 'رفع').onPressed, isNull);
      await tester.tap(find.text('رفع'), warnIfMissed: false);
      expect(calls, 0);
    });

    testWidgets('pressed shape is 8dp, resting shape is a stadium',
        (tester) async {
      await pumpComponent(
        tester,
        TashilButtonGroup(items: [
          TashilButtonItem(label: 'تصدير', onPressed: () {}),
        ]),
      );
      final style = _button(tester, 'تصدير').style!;
      expect(style.shape!.resolve({}), isA<StadiumBorder>());
      final pressed = style.shape!.resolve({WidgetState.pressed})!
          as RoundedRectangleBorder;
      expect(pressed.borderRadius, TashilRadius.smallBorder);
    });

    testWidgets('size sets the minimum height', (tester) async {
      for (final size in TashilButtonSize.values) {
        await pumpComponent(
          tester,
          TashilButtonGroup(
            size: size,
            items: [TashilButtonItem(label: 'زر', onPressed: () {})],
          ),
        );
        final style = _button(tester, 'زر').style!;
        expect(style.minimumSize!.resolve({})!.height, size.height);
      }
    });

    testWidgets('toggle selected uses the secondary fill, danger the error one',
        (tester) async {
      await pumpComponent(
        tester,
        TashilButtonGroup(items: [
          TashilButtonItem(label: 'مفعّل', selected: true, onPressed: () {}),
          TashilButtonItem(
              label: 'حذف', kind: TashilButtonKind.danger, onPressed: () {}),
        ]),
      );
      final scheme = Theme.of(tester.element(find.text('مفعّل'))).colorScheme;
      expect(_button(tester, 'مفعّل').style!.backgroundColor!.resolve({}),
          scheme.secondary);
      expect(_button(tester, 'حذف').style!.backgroundColor!.resolve({}),
          scheme.errorContainer);
    });

    testWidgets('tooltip and semantics identifier are attached',
        (tester) async {
      final handle = tester.ensureSemantics();
      await pumpComponent(
        tester,
        TashilButtonGroup(items: [
          TashilButtonItem(
            label: 'تصدير',
            tooltip: 'تصدير إلى Excel',
            semanticsIdentifier: 'export-btn',
            onPressed: () {},
          ),
        ]),
      );
      expect(find.byTooltip('تصدير إلى Excel'), findsOneWidget);
      expect(
        find.bySemanticsIdentifier('export-btn'),
        findsOneWidget,
      );
      handle.dispose();
    });
  });
}
