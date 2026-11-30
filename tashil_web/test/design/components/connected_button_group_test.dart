import 'dart:ui' show SemanticsAction, Tristate;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/core/design/components/tashil_button_group.dart';
import 'package:tashil_web/core/design/tokens.dart';

import 'component_harness.dart';

const _segments = <TashilSegment<String>>[
  TashilSegment(value: 'a', label: 'اليوم', semanticsIdentifier: 'seg-a'),
  TashilSegment(value: 'b', label: 'أسبوعي', semanticsIdentifier: 'seg-b'),
  TashilSegment(
      value: 'c', label: 'الشهر الحالي', semanticsIdentifier: 'seg-c'),
];

Finder _seg(String v) => find.byKey(ValueKey('tashil_segment_$v'));

RoundedRectangleBorder _shape(WidgetTester tester, String v) {
  final material = tester.widget<Material>(
    find.descendant(of: _seg(v), matching: find.byType(Material)).first,
  );
  return material.shape! as RoundedRectangleBorder;
}

BorderRadius _radius(WidgetTester tester, String v,
        [TextDirection d = TextDirection.rtl]) =>
    _shape(tester, v).borderRadius.resolve(d);

Widget _group({
  String selected = 'a',
  ValueChanged<String>? onChanged,
  List<TashilSegment<String>> segments = _segments,
  TashilConnectedShape shape = TashilConnectedShape.connected,
  bool showCheckmark = true,
  TashilButtonSize size = TashilButtonSize.small,
}) =>
    TashilConnectedButtonGroup<String>(
      segments: segments,
      selected: selected,
      onChanged: onChanged ?? (_) {},
      shape: shape,
      showCheckmark: showCheckmark,
      size: size,
    );

void main() {
  group('TashilConnectedButtonGroup behaviour', () {
    testWidgets('renders every label and emits the tapped value',
        (tester) async {
      String? emitted;
      await pumpComponent(tester, _group(onChanged: (v) => emitted = v));
      for (final s in _segments) {
        expect(find.text(s.label), findsOneWidget);
      }
      await tester.tap(find.text('أسبوعي'));
      await tester.pumpAndSettle();
      expect(emitted, 'b');
    });

    testWidgets('tapping the selected segment does not emit', (tester) async {
      var calls = 0;
      await pumpComponent(tester, _group(onChanged: (_) => calls++));
      await tester.tap(find.text('اليوم'));
      await tester.pumpAndSettle();
      expect(calls, 0);
    });

    testWidgets('a disabled segment ignores taps', (tester) async {
      var calls = 0;
      await pumpComponent(
        tester,
        _group(
          onChanged: (_) => calls++,
          segments: const [
            TashilSegment(value: 'a', label: 'اليوم'),
            TashilSegment(value: 'b', label: 'أسبوعي', enabled: false),
          ],
        ),
      );
      await tester.tap(find.text('أسبوعي'));
      await tester.pumpAndSettle();
      expect(calls, 0);
    });

    testWidgets('Tab reaches a segment and Enter selects it', (tester) async {
      String? emitted;
      await pumpComponent(
        tester,
        _group(onChanged: (v) => emitted = v),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(emitted, 'b');
    });

    testWidgets('check mark only on the selected segment, and can be hidden',
        (tester) async {
      await pumpComponent(tester, _group(selected: 'b'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
            of: _seg('b'), matching: find.byIcon(Icons.check_rounded)),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);

      await pumpComponent(tester, _group(selected: 'b', showCheckmark: false));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.check_rounded), findsNothing);
    });

    testWidgets('a segment with an icon shows it until it is selected',
        (tester) async {
      const segs = [
        TashilSegment(value: 'a', label: 'قائمة', icon: Icons.list_rounded),
        TashilSegment(
            value: 'b', label: 'مصفوفة', icon: Icons.grid_view_rounded),
      ];
      await pumpComponent(tester, _group(segments: segs));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.list_rounded), findsNothing);
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);
      expect(find.byIcon(Icons.grid_view_rounded), findsOneWidget);
    });
  });

  group('TashilConnectedButtonGroup layout', () {
    testWidgets('RTL puts the first segment on the right', (tester) async {
      await pumpComponent(tester, _group());
      expect(
        tester.getCenter(_seg('a')).dx,
        greaterThan(tester.getCenter(_seg('b')).dx),
      );
      expect(
        tester.getCenter(_seg('b')).dx,
        greaterThan(tester.getCenter(_seg('c')).dx),
      );
    });

    testWidgets('LTR puts the first segment on the left', (tester) async {
      await pumpComponent(tester, _group(), direction: TextDirection.ltr);
      expect(
        tester.getCenter(_seg('a')).dx,
        lessThan(tester.getCenter(_seg('b')).dx),
      );
    });

    testWidgets('segments sit 2dp apart', (tester) async {
      await pumpComponent(tester, _group());
      final a = tester.getRect(_seg('a'));
      final b = tester.getRect(_seg('b'));
      expect(a.left - b.right, 2.0);
    });

    testWidgets('painted height follows the size, tap target is 48dp',
        (tester) async {
      for (final size in TashilButtonSize.values) {
        await pumpComponent(tester, _group(size: size));
        final material = tester.getSize(
          find.descendant(of: _seg('a'), matching: find.byType(Material)).first,
        );
        expect(material.height, size.height, reason: size.name);
        expect(
          tester.getSize(_seg('a')).height,
          size.height < TashilSizes.minTouch
              ? TashilSizes.minTouch
              : size.height,
          reason: size.name,
        );
      }
    });

    testWidgets('a tap in the 4dp margin above the segment still selects it',
        (tester) async {
      String? emitted;
      await pumpComponent(tester, _group(onChanged: (v) => emitted = v));
      final rect = tester.getRect(_seg('b'));
      await tester.tapAt(Offset(rect.center.dx, rect.top + 1));
      await tester.pumpAndSettle();
      expect(emitted, 'b');
    });

    testWidgets('wraps to a second row instead of overflowing', (tester) async {
      await pumpComponent(
        tester,
        _group(segments: const [
          TashilSegment(value: 'a', label: 'اليوم'),
          TashilSegment(value: 'b', label: 'أسبوعي'),
          TashilSegment(value: 'c', label: 'الشهر الحالي'),
          TashilSegment(value: 'd', label: 'الربع الحالي'),
          TashilSegment(value: 'e', label: 'السنة الحالية'),
        ]),
        width: 360,
      );
      expect(tester.takeException(), isNull);
      expect(
        tester.getSize(find.byType(TashilConnectedButtonGroup<String>)).width,
        lessThanOrEqualTo(360),
      );
    });

    testWidgets('a single segment is fully round on both sides',
        (tester) async {
      await pumpComponent(
        tester,
        _group(segments: const [TashilSegment(value: 'a', label: 'واحد')]),
      );
      final r = _radius(tester, 'a');
      for (final c in [r.topLeft, r.topRight, r.bottomLeft, r.bottomRight]) {
        expect(c.x, 20.0);
      }
    });
  });

  group('TashilConnectedButtonGroup shape', () {
    testWidgets('connected: outer corners round, inner 8dp, selected pill',
        (tester) async {
      await pumpComponent(tester, _group(selected: 'b'));
      await tester.pumpAndSettle();
      // RTL: a is on the right (start), c on the left (end).
      final a = _radius(tester, 'a');
      expect(a.topRight.x, 20.0, reason: 'outer start corner');
      expect(a.topLeft.x, TashilRadius.small, reason: 'inner corner');
      final b = _radius(tester, 'b');
      expect([
        b.topLeft.x,
        b.topRight.x,
        b.bottomLeft.x,
        b.bottomRight.x
      ], everyElement(20.0), reason: 'selected is a full pill');
      final c = _radius(tester, 'c');
      expect(c.topLeft.x, 20.0, reason: 'outer end corner');
      expect(c.topRight.x, TashilRadius.small, reason: 'inner corner');
    });

    testWidgets('pill: every segment is full-round at rest (owner rule F1)',
        (tester) async {
      await pumpComponent(
        tester,
        _group(shape: TashilConnectedShape.pill),
      );
      await tester.pumpAndSettle();
      for (final v in ['a', 'b', 'c']) {
        final r = _radius(tester, v);
        expect(
          [r.topLeft.x, r.topRight.x, r.bottomLeft.x, r.bottomRight.x],
          everyElement(20.0),
          reason: v,
        );
      }
    });

    testWidgets('pressing morphs the corners and releasing restores them',
        (tester) async {
      await pumpComponent(
        tester,
        _group(shape: TashilConnectedShape.pill),
      );
      final gesture = await tester.startGesture(tester.getCenter(_seg('b')));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(_radius(tester, 'b').topLeft.x,
          closeTo(TashilRadius.extraSmall, 0.5));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(_radius(tester, 'b').topLeft.x, closeTo(20.0, 0.5));
    });

    testWidgets('with reduced motion the morph is immediate', (tester) async {
      await pumpComponent(
        tester,
        _group(shape: TashilConnectedShape.pill),
        disableAnimations: true,
      );
      final gesture = await tester.startGesture(tester.getCenter(_seg('b')));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump();
      expect(_radius(tester, 'b').topLeft.x, TashilRadius.extraSmall);
      await gesture.up();
      await tester.pumpAndSettle();
    });

    testWidgets('selected segment uses secondaryContainer', (tester) async {
      await pumpComponent(tester, _group(selected: 'a'));
      await tester.pumpAndSettle();
      final scheme = Theme.of(tester.element(_seg('a'))).colorScheme;
      Color bg(String v) => tester
          .widget<Material>(find
              .descendant(of: _seg(v), matching: find.byType(Material))
              .first)
          .color!;
      expect(bg('a'), scheme.secondaryContainer);
      expect(bg('b'), Colors.transparent);
    });

    testWidgets('label never fades its edge (CanvasKit Arabic measurement)',
        (tester) async {
      await pumpComponent(tester, _group());
      final text = tester.widget<Text>(find.text('الشهر الحالي'));
      expect(text.overflow, TextOverflow.visible);
      expect(text.softWrap, isFalse);
    });
  });

  group('TashilConnectedButtonGroup semantics', () {
    testWidgets('exposes selected state, group exclusivity and identifier',
        (tester) async {
      final handle = tester.ensureSemantics();
      await pumpComponent(tester, _group(selected: 'b'));
      await tester.pumpAndSettle();

      final selected = tester.getSemantics(_seg('b'));
      expect(selected.label, 'أسبوعي');
      expect(selected.identifier, 'seg-b');
      final data = selected.getSemanticsData();
      expect(data.flagsCollection.isSelected, Tristate.isTrue);
      expect(data.flagsCollection.isButton, isTrue);
      expect(data.flagsCollection.isInMutuallyExclusiveGroup, isTrue);
      expect(data.hasAction(SemanticsAction.tap), isTrue);

      final other = tester.getSemantics(_seg('a')).getSemanticsData();
      expect(other.flagsCollection.isSelected, Tristate.isFalse);
      handle.dispose();
    });

    testWidgets('a disabled segment is reported as disabled', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpComponent(
        tester,
        _group(segments: const [
          TashilSegment(value: 'a', label: 'اليوم'),
          TashilSegment(value: 'b', label: 'أسبوعي', enabled: false),
        ]),
      );
      final data = tester.getSemantics(_seg('b')).getSemanticsData();
      expect(data.flagsCollection.isEnabled, Tristate.isFalse);
      expect(data.hasAction(SemanticsAction.tap), isFalse);
      handle.dispose();
    });

    testWidgets('ignores pointer buttons other than primary', (tester) async {
      var calls = 0;
      await pumpComponent(tester, _group(onChanged: (_) => calls++));
      final g = await tester.startGesture(
        tester.getCenter(_seg('b')),
        buttons: kSecondaryMouseButton,
        kind: PointerDeviceKind.mouse,
      );
      await g.up();
      await tester.pumpAndSettle();
      expect(calls, 0);
    });
  });
}
