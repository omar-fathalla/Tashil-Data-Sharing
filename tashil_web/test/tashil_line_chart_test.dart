import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/core/design/components/tashil_data_table.dart';
import 'package:tashil_web/core/design/components/tashil_line_chart.dart';
import 'package:tashil_web/core/theme/app_theme.dart';

import 'support/real_fonts.dart';

const _months = ['أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر'];

String _fmt(double v) => v.toStringAsFixed(2);

List<TashilChartSeries> _series() => [
      const TashilChartSeries(
        id: 'own',
        label: 'أدكو',
        tone: TashilChartTone.emphasis,
        emphasized: true,
        points: [
          TashilChartPoint(42.8, details: ['المؤشر 94.9', 'الكمية 100']),
          TashilChartPoint(43.5, details: ['المؤشر 96.1', 'الكمية 90']),
          TashilChartPoint.gap,
          TashilChartPoint(44.2, details: ['المؤشر 98.0', 'الكمية 80']),
          TashilChartPoint(45.0, details: ['المؤشر 99.5', 'الكمية 70']),
        ],
      ),
      const TashilChartSeries(
        id: 'avg',
        label: 'متوسط المنافسين',
        tone: TashilChartTone.reference,
        dashed: true,
        points: [
          TashilChartPoint(45.1),
          TashilChartPoint(45.4),
          TashilChartPoint(46.0),
          TashilChartPoint(46.2),
          TashilChartPoint(46.8),
        ],
      ),
      const TashilChartSeries(
        id: 'c1',
        label: 'بريل جل 4 كجم',
        tone: TashilChartTone.a,
        points: [
          TashilChartPoint(47.0),
          TashilChartPoint.gap,
          TashilChartPoint(48.5),
          TashilChartPoint(48.0),
          TashilChartPoint.gap,
        ],
      ),
    ];

Widget _host({TextDirection direction = TextDirection.rtl, double width = 640, List<TashilChartSeries>? series, bool toggle = true}) => MaterialApp(
      theme: AppTheme.light(),
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      debugShowCheckedModeBanner: false,
      home: Directionality(
        textDirection: direction,
        child: Scaffold(
          body: Center(
            child: SizedBox(
              width: width,
              child: RepaintBoundary(
                key: const ValueKey('chart_boundary'),
                child: ColoredBox(
                  color: Colors.white,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: TashilLineChart(
                      categories: _months,
                      series: series ?? _series(),
                      semanticsLabel: 'سعر الكيلو بالشهر',
                      axisCaption: 'ج.م لكل كجم / لتر',
                      valueLabel: _fmt,
                      showTableToggle: toggle,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

void main() {
  setUpAll(loadRealCairoFont);

  testWidgets('Arabic legend names every series and the chart has a spoken summary', (tester) async {
    final handle = tester.ensureSemantics();
    tester.view.physicalSize = const Size(900, 700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(_host());
    await tester.pumpAndSettle();
    for (final id in ['own', 'avg', 'c1']) {
      expect(find.byKey(ValueKey('tashil_chart_legend_$id')), findsOneWidget);
    }
    expect(find.text('متوسط المنافسين'), findsOneWidget);
    expect(find.text('ج.م لكل كجم / لتر'), findsOneWidget);
    final node = tester.getSemantics(find.bySemanticsLabel(RegExp('سعر الكيلو بالشهر')).first);
    expect(node.label, contains('سعر الكيلو بالشهر'));
    expect(node.value, contains('أدكو: أغسطس 42.80'));
    expect(node.value, contains('أكتوبر مفيش بيانات'), reason: 'a month without a sale is spoken as no data, not as 0');
    expect(node.value, isNot(contains('0.00')));
    handle.dispose();
  });

  testWidgets('the table fallback lists every month and shows gaps as a dash', (tester) async {
    tester.view.physicalSize = const Size(900, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(_host());
    expect(find.byType(TashilDataTable), findsNothing);
    await tester.tap(find.byKey(const ValueKey('tashil_chart_table_toggle')));
    await tester.pumpAndSettle();
    final table = find.byKey(const ValueKey('tashil_chart_table'));
    expect(table, findsOneWidget);
    for (final m in _months) {
      expect(find.descendant(of: table, matching: find.text(m)), findsOneWidget);
    }
    expect(find.descendant(of: table, matching: find.text('42.80')), findsOneWidget);
    expect(find.descendant(of: table, matching: find.text('—')), findsNWidgets(3), reason: '1 own gap + 2 competitor gaps');
    await tester.tap(find.byKey(const ValueKey('tashil_chart_table_toggle')));
    await tester.pumpAndSettle();
    expect(find.byType(TashilDataTable), findsNothing);
  });

  testWidgets('RTL: the first month is on the right; hover shows month, price, index and units', (tester) async {
    tester.view.physicalSize = const Size(900, 700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(_host());
    await tester.pumpAndSettle();
    final box = tester.getRect(find.byType(TashilLineChart));

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(Offset(box.right - 70, box.top + 100));
    await tester.pump();
    final tip = find.byKey(const ValueKey('tashil_chart_tooltip'));
    expect(tip, findsOneWidget);
    expect(find.descendant(of: tip, matching: find.text('أغسطس')), findsOneWidget, reason: 'RTL reads from the right');
    expect(find.descendant(of: tip, matching: find.text('أدكو: 42.80')), findsOneWidget);
    expect(find.descendant(of: tip, matching: find.text('المؤشر 94.9')), findsOneWidget);
    expect(find.descendant(of: tip, matching: find.text('الكمية 100')), findsOneWidget);

    await mouse.moveTo(Offset(box.left + 20, box.top + 100));
    await tester.pump();
    expect(find.descendant(of: tip, matching: find.text('ديسمبر')), findsOneWidget, reason: 'the last month is on the left');

    final gapX = box.left + (box.right - box.left) / 2;
    await mouse.moveTo(Offset(gapX, box.top + 100));
    await tester.pump();
    expect(find.descendant(of: tip, matching: find.text('أكتوبر')), findsOneWidget);
    expect(find.descendant(of: tip, matching: find.textContaining('أدكو:')), findsNothing, reason: 'no own sale in October');
    expect(find.descendant(of: tip, matching: find.text('متوسط المنافسين: 46.00')), findsOneWidget);

    await mouse.moveTo(Offset.zero);
    await tester.pump();
    expect(tip, findsNothing);
  });

  testWidgets('LTR: the first month is on the left', (tester) async {
    tester.view.physicalSize = const Size(900, 700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(_host(direction: TextDirection.ltr));
    await tester.pumpAndSettle();
    final box = tester.getRect(find.byType(TashilLineChart));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(Offset(box.left + 70, box.top + 100));
    await tester.pump();
    expect(find.descendant(of: find.byKey(const ValueKey('tashil_chart_tooltip')), matching: find.text('أغسطس')), findsOneWidget);
  });

  testWidgets('an all-gap chart shows the empty message, never a flat zero line', (tester) async {
    await tester.pumpWidget(_host(series: [
      const TashilChartSeries(id: 'x', label: 'س', points: [TashilChartPoint.gap, TashilChartPoint.gap, TashilChartPoint.gap, TashilChartPoint.gap, TashilChartPoint.gap]),
    ]));
    expect(find.text('مفيش بيانات للرسم'), findsOneWidget);
  });

  testWidgets('draws Adeco, an average and six competitor lines (every tone) without errors', (tester) async {
    final many = [
      ..._series().take(2),
      for (var i = 0; i < 6; i++)
        TashilChartSeries(
          id: 'p$i',
          label: 'منافس ${i + 1}',
          tone: TashilChartTone.values[2 + i],
          points: [for (var m = 0; m < _months.length; m++) m == 2 ? TashilChartPoint.gap : TashilChartPoint(40.0 + i + m)],
        ),
    ];
    await tester.pumpWidget(_host(series: many));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    for (var i = 1; i <= 6; i++) {
      expect(find.text('منافس $i'), findsOneWidget, reason: 'legend entry $i');
    }
  });

  for (final (dir, name) in [(TextDirection.rtl, 'rtl'), (TextDirection.ltr, 'ltr')]) {
    testWidgets('golden: line chart $name with a dashed average, gaps and a competitor', (tester) async {
      tester.view.physicalSize = const Size(700, 420);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(_host(direction: dir, width: 668, toggle: false));
      await tester.pumpAndSettle();
      await expectLater(find.byKey(const ValueKey('chart_boundary')), matchesGoldenFile('goldens/tashil_line_chart_$name.png'));
    });
  }
}
