import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/core/design/layout.dart';
import 'package:tashil_web/core/design/tokens.dart';
import 'package:tashil_web/core/layout/window_size_classes.dart';

void main() {
  group('TashilBreakpoint', () {
    test('boundaries', () {
      final cases = <double, TashilBreakpoint>{
        0: TashilBreakpoint.compact,
        360: TashilBreakpoint.compact,
        599.9: TashilBreakpoint.compact,
        600: TashilBreakpoint.medium,
        839.9: TashilBreakpoint.medium,
        840: TashilBreakpoint.expanded,
        1199.9: TashilBreakpoint.expanded,
        1200: TashilBreakpoint.large,
        1599.9: TashilBreakpoint.large,
        1600: TashilBreakpoint.extraLarge,
        3840: TashilBreakpoint.extraLarge,
      };
      cases.forEach((w, expected) {
        expect(TashilBreakpoint.fromWidth(w), expected, reason: 'width $w');
      });
    });

    test('same thresholds as the legacy M3WindowSizeClass', () {
      const legacy = <M3WindowSizeClass, TashilBreakpoint>{
        M3WindowSizeClass.compact: TashilBreakpoint.compact,
        M3WindowSizeClass.medium: TashilBreakpoint.medium,
        M3WindowSizeClass.expanded: TashilBreakpoint.expanded,
        M3WindowSizeClass.large: TashilBreakpoint.large,
        M3WindowSizeClass.extraLarge: TashilBreakpoint.extraLarge,
      };
      for (var w = 0.0; w <= 2000; w += 10) {
        final old = M3Layout.fromDimensions(w, 800).sizeClass;
        expect(TashilBreakpoint.fromWidth(w), legacy[old], reason: 'width $w');
      }
      for (final w in [
        599.0,
        600.0,
        839.0,
        840.0,
        1199.0,
        1200.0,
        1599.0,
        1600.0
      ]) {
        expect(TashilBreakpoint.fromWidth(w),
            legacy[M3Layout.fromDimensions(w, 800).sizeClass]);
      }
    });

    test('table: columns, margin, panes (guide 4.8)', () {
      const rows = <TashilBreakpoint, (int, double, int)>{
        TashilBreakpoint.compact: (4, 16, 1),
        TashilBreakpoint.medium: (8, 24, 1),
        TashilBreakpoint.expanded: (8, 24, 2),
        TashilBreakpoint.large: (12, 24, 2),
        TashilBreakpoint.extraLarge: (12, 24, 3),
      };
      rows.forEach((b, r) {
        expect(b.columns, r.$1, reason: '$b columns');
        expect(b.margin, r.$2, reason: '$b margin');
        expect(b.maxPanes, r.$3, reason: '$b panes');
      });
    });

    test('fixed pane widths: 360 expanded, 412 large and up, none below', () {
      expect(TashilBreakpoint.compact.fixedPaneWidth, isNull);
      expect(TashilBreakpoint.medium.fixedPaneWidth, isNull);
      expect(TashilBreakpoint.expanded.fixedPaneWidth, 360);
      expect(TashilBreakpoint.large.fixedPaneWidth, 412);
      expect(TashilBreakpoint.extraLarge.fixedPaneWidth, 412);
    });

    test('comparison operators follow the order', () {
      expect(TashilBreakpoint.compact < TashilBreakpoint.medium, isTrue);
      expect(TashilBreakpoint.large >= TashilBreakpoint.expanded, isTrue);
      expect(TashilBreakpoint.medium > TashilBreakpoint.large, isFalse);
      expect(TashilBreakpoint.medium <= TashilBreakpoint.medium, isTrue);
    });
  });

  group('TashilLayoutMetrics', () {
    test('navigation mode per breakpoint', () {
      TashilNavigationMode at(double w, {bool extended = false}) =>
          TashilLayoutMetrics.fromWidth(w)
              .navigationMode(allowExtended: extended);
      expect(at(400), TashilNavigationMode.bottomBar);
      expect(at(700), TashilNavigationMode.railCollapsed);
      expect(at(900), TashilNavigationMode.railCollapsed);
      expect(at(900, extended: true), TashilNavigationMode.railExtended);
      expect(at(1280), TashilNavigationMode.railExtended);
      expect(at(1920), TashilNavigationMode.railExtended);
    });

    test('navigation widths', () {
      expect(TashilLayoutMetrics.fromWidth(400).navigationWidth(), 0);
      expect(TashilLayoutMetrics.fromWidth(700).navigationWidth(), 96);
      expect(TashilLayoutMetrics.fromWidth(1280).navigationWidth(), 240);
    });

    test('dialogs are full-screen on compact only', () {
      expect(TashilLayoutMetrics.fromWidth(599).dialogsAreFullScreen, isTrue);
      expect(TashilLayoutMetrics.fromWidth(600).dialogsAreFullScreen, isFalse);
    });

    testWidgets('of(context) and fromConstraints read the right width',
        (tester) async {
      tester.view.physicalSize = const Size(1000, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      late TashilLayoutMetrics fromContext;
      late TashilBreakpoint fromBox;
      await tester.pumpWidget(MaterialApp(
        home: Builder(builder: (context) {
          fromContext = TashilLayout.of(context);
          return Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 500,
              child: LayoutBuilder(builder: (context, c) {
                fromBox = TashilLayout.fromConstraints(c).size;
                return const SizedBox();
              }),
            ),
          );
        }),
      ));
      expect(fromContext.size, TashilBreakpoint.expanded);
      expect(fromBox, TashilBreakpoint.compact);
    });
  });

  group('TashilPaneLayout', () {
    setUp(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      binding.platformDispatcher.views.first.physicalSize =
          const Size(2000, 900);
      binding.platformDispatcher.views.first.devicePixelRatio = 1;
    });
    tearDown(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      binding.platformDispatcher.views.first.resetPhysicalSize();
      binding.platformDispatcher.views.first.resetDevicePixelRatio();
    });

    Widget host(double width, Widget child) => Directionality(
          textDirection: TextDirection.rtl,
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(width: width, child: child),
          ),
        );

    const primary = SizedBox(key: Key('primary'), height: 100);
    const secondary = SizedBox(key: Key('secondary'), height: 100);

    testWidgets('expanded: fixed 360 supporting pane, primary fills the rest',
        (tester) async {
      await tester.pumpWidget(host(
        900,
        const TashilPaneLayout(primary: primary, secondary: secondary),
      ));
      expect(tester.getSize(find.byKey(const Key('secondary'))).width, 360);
      expect(tester.getSize(find.byKey(const Key('primary'))).width,
          900 - 360 - 24);
    });

    testWidgets('large: supporting pane is 412', (tester) async {
      await tester.pumpWidget(host(
        1280,
        const TashilPaneLayout(primary: primary, secondary: secondary),
      ));
      expect(tester.getSize(find.byKey(const Key('secondary'))).width, 412);
    });

    testWidgets('RTL: primary pane sits on the right, supporting on the left',
        (tester) async {
      await tester.pumpWidget(host(
        1000,
        const TashilPaneLayout(primary: primary, secondary: secondary),
      ));
      final p = tester.getCenter(find.byKey(const Key('primary'))).dx;
      final s = tester.getCenter(find.byKey(const Key('secondary'))).dx;
      expect(p, greaterThan(s));
    });

    testWidgets('LTR mirrors it', (tester) async {
      await tester.pumpWidget(const Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 1000,
            child: TashilPaneLayout(primary: primary, secondary: secondary),
          ),
        ),
      ));
      expect(tester.getCenter(find.byKey(const Key('primary'))).dx,
          lessThan(tester.getCenter(find.byKey(const Key('secondary'))).dx));
    });

    testWidgets('compact reflows the supporting pane under the primary one',
        (tester) async {
      await tester.pumpWidget(host(
        400,
        const TashilPaneLayout(primary: primary, secondary: secondary),
      ));
      final p = tester.getTopLeft(find.byKey(const Key('primary')));
      final s = tester.getTopLeft(find.byKey(const Key('secondary')));
      expect(s.dy, greaterThan(p.dy));
      expect(s.dx, p.dx);
    });

    testWidgets('hide adaptation drops the supporting pane when narrow',
        (tester) async {
      await tester.pumpWidget(host(
        400,
        const TashilPaneLayout(
          primary: primary,
          secondary: secondary,
          adaptation: TashilPaneAdaptation.hide,
        ),
      ));
      expect(find.byKey(const Key('secondary')), findsNothing);
      expect(find.byKey(const Key('primary')), findsOneWidget);
    });

    testWidgets('medium shows two panes only for light content',
        (tester) async {
      await tester.pumpWidget(host(
        700,
        const TashilPaneLayout(primary: primary, secondary: secondary),
      ));
      expect(tester.getTopLeft(find.byKey(const Key('secondary'))).dy,
          greaterThan(0));

      await tester.pumpWidget(host(
        700,
        const TashilPaneLayout(
            primary: primary, secondary: secondary, lightContent: true),
      ));
      expect(tester.getTopLeft(find.byKey(const Key('secondary'))).dy, 0);
    });

    testWidgets('without a secondary it is just the primary pane',
        (tester) async {
      await tester
          .pumpWidget(host(900, const TashilPaneLayout(primary: primary)));
      expect(find.byKey(const Key('primary')), findsOneWidget);
    });
  });

  group('TashilDensity', () {
    test('each step removes 4dp, floor at zero', () {
      expect(TashilDensity.standard.paddingReduction, 0);
      expect(TashilDensity.compact.paddingReduction, 4);
      expect(TashilDensity.dense.paddingReduction, 8);
      expect(TashilDensity.denser.paddingReduction, 12);
      expect(TashilDensity.dense.reduce(16), 8);
      expect(TashilDensity.denser.reduce(8), 0);
    });

    test('visual density mirrors the step and touch targets stay put', () {
      expect(TashilDensity.dense.visualDensity.horizontal, -2);
      expect(TashilDensity.denser.visualDensity.vertical, -3);
      expect(TashilSizes.minTouch, 48);
    });
  });
}
