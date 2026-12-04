// TashilKpiCard keeps one height and never cuts its value; dialogs and side
// sheets opened from the RTL shell stay RTL even though the root navigator
// sits under an English MaterialApp (the Store Matrix «من 6 شهور» tag read
// reversed).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/core/design/components/tashil_dialogs.dart';
import 'package:tashil_web/core/design/components/tashil_kpi_card.dart';
import 'package:tashil_web/core/design/components/tashil_sheets.dart';
import 'package:tashil_web/core/theme/app_theme.dart';

Widget _rtlApp(Widget child) => MaterialApp(
      theme: AppTheme.light(),
      locale: const Locale('en'),
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(body: child),
      ),
    );

void main() {
  testWidgets('KPI cards share the minimum height and scale long values',
      (tester) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(_rtlApp(Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: const [
        SizedBox(
          width: 180,
          child: TashilKpiCard(
            key: ValueKey('a'),
            title: 'إجمالي المبيعات',
            value: '1,234,567,890.00 ج.م',
            valueKey: ValueKey('a_value'),
            icon: Icons.payments_outlined,
          ),
        ),
        SizedBox(
          width: 180,
          child: TashilKpiCard(
            key: ValueKey('b'),
            title: 'الفروع',
            value: '34',
            detail: 'فرع نشط في الفترة',
            isLoading: false,
          ),
        ),
      ],
    )));
    expect(tester.takeException(), isNull);
    final a = tester.getSize(find.byKey(const ValueKey('a')));
    final b = tester.getSize(find.byKey(const ValueKey('b')));
    expect(a.height, TashilKpiCard.minHeight);
    expect(b.height, TashilKpiCard.minHeight);
    final value = tester.renderObject<RenderBox>(
        find.byKey(const ValueKey('a_value')));
    expect(value.localToGlobal(Offset.zero).dx, greaterThanOrEqualTo(0));
    expect(find.text('1,234,567,890.00 ج.م'), findsOneWidget);
  });

  testWidgets('loading KPI card shows skeletons, not a value', (tester) async {
    await tester.pumpWidget(_rtlApp(const TashilKpiCard(
        title: 'المبيعات', value: '12', isLoading: true)));
    expect(find.text('12'), findsNothing);
  });

  for (final kind in ['dialog', 'side sheet']) {
    testWidgets('$kind keeps the caller\'s RTL under an English app',
        (tester) async {
      await tester.pumpWidget(_rtlApp(Builder(
        builder: (context) => TextButton(
          onPressed: () {
            const body = Text('من 6 شهور', key: ValueKey('body'));
            if (kind == 'dialog') {
              showTashilDialog<void>(
                  context: context, builder: (_) => const Dialog(child: body));
            } else {
              showTashilSideSheet<void>(
                  context: context, title: 'التفاصيل', builder: (_) => body);
            }
          },
          child: const Text('open'),
        ),
      )));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(Directionality.of(tester.element(find.byKey(const ValueKey('body')))),
          TextDirection.rtl);
    });
  }
}
