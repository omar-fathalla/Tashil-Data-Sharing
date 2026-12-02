// المرتجعات layout on the design system: playground components only, no overflow from 360 to
// 1440, one-line Arabic title, KPI cards in an even row, «—» instead of fabricated zeros,
// shared branch prefixes stripped, and a 12-month pivot that scrolls instead of overflowing.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/core/data/app_cache.dart';
import 'package:tashil_web/core/design/components/tashil_card.dart';
import 'package:tashil_web/core/design/components/tashil_data_table.dart';
import 'package:tashil_web/core/design/components/tashil_search_field.dart';
import 'package:tashil_web/core/network/api_client.dart';
import 'package:tashil_web/core/theme/app_theme.dart';
import 'package:tashil_web/core/widgets/m3_button.dart';
import 'package:tashil_web/core/widgets/m3_summary_kpi_card.dart';
import 'package:tashil_web/features/sell_in_returns/presentation/screens/sell_in_returns_screen.dart';

import 'support/returns_fixture.dart';

Future<void> _pump(WidgetTester tester, double width, {ReturnsFixtureRepo? repo, double height = 5000}) async {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  AppCache.clear();
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.light(),
    locale: const Locale('ar'),
    supportedLocales: const [Locale('ar'), Locale('en')],
    localizationsDelegates: const [
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    home: Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        body: SellInReturnsScreen(apiClient: ApiClient(), repository: repo ?? ReturnsFixtureRepo()),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

const _kpiKeys = ['returns_kpi_returns', 'returns_kpi_rate', 'returns_kpi_net', 'returns_kpi_mom'];

/// Twelve months for every branch, so the pivot is as wide as it gets.
List<RetRow> _fullYear() => [
      for (final (b, name) in const [('alpha', 'ألفا'), ('beta', 'بيتا'), ('gamma', 'جاما'), ('delta', 'دلتا')])
        for (var m = 1; m <= 12; m++)
          RetRow(
            year: 2026,
            month: m,
            branch: b,
            branchName: '$kReturnsFixturePrefixفرع $name',
            gross: 900000 + m * 1000,
            returns: m * 9000.0,
            qty: m * 1.25,
          ),
    ];

void main() {
  for (final width in const [1440.0, 1280.0, 1024.0, 600.0, 360.0]) {
    group('returns @$width', () {
      testWidgets('renders without overflow, with playground components only', (tester) async {
        await _pump(tester, width);
        expect(tester.takeException(), isNull);
        expect(find.byType(M3PageHeader), findsNothing);
        expect(find.byType(M3SummaryKpiCard), findsNothing);
        expect(find.byType(DropdownButton<String>), findsNothing);
        expect(find.byType(RefreshIndicator), findsNothing);
        expect(find.byType(TashilDataTable), findsNWidgets(3));
        expect(find.byType(TashilSearchField), findsNWidgets(2));
        for (final k in _kpiKeys) {
          final card = find.byKey(ValueKey(k));
          expect(card, findsOneWidget, reason: k);
          expect(find.descendant(of: card, matching: find.byType(TashilCard)), findsOneWidget);
        }
      });

      testWidgets('the 12-month pivot scrolls instead of overflowing', (tester) async {
        await _pump(tester, width, repo: ReturnsFixtureRepo(rows: _fullYear()));
        expect(tester.takeException(), isNull);
        final pivot = find.byKey(const ValueKey('returns_pivot_table'));
        expect(tester.widget<DataTable>(find.descendant(of: pivot, matching: find.byType(DataTable))).columns,
            hasLength(14));
        expect(find.descendant(of: pivot, matching: find.byType(Scrollable)), findsWidgets);
      });
    });
  }

  testWidgets('title is one line and KPI cards share one row at 1280', (tester) async {
    await _pump(tester, 1280);
    final title = tester.renderObject<RenderParagraph>(find.text('المرتجعات'));
    expect(title.didExceedMaxLines, isFalse);
    expect(title.size.height, lessThan(40));
    final rects = [for (final k in _kpiKeys) tester.getRect(find.byKey(ValueKey(k)))];
    for (final r in rects) {
      expect(r.top, rects.first.top);
      expect((r.width - rects.first.width).abs(), lessThan(1));
    }
  });

  testWidgets('KPI cards stack at 360 and pair up at 1024', (tester) async {
    await _pump(tester, 360);
    final narrow = [for (final k in _kpiKeys) tester.getRect(find.byKey(ValueKey(k)))];
    for (var i = 1; i < narrow.length; i++) {
      expect(narrow[i].top, greaterThan(narrow[i - 1].bottom - 1));
    }
    await _pump(tester, 1024);
    final mid = [for (final k in _kpiKeys) tester.getRect(find.byKey(ValueKey(k)))];
    expect(mid[0].top, mid[1].top);
    expect(mid[2].top, mid[3].top);
    expect(mid[2].top, greaterThan(mid[0].bottom - 1));
  });

  testWidgets('KPI labels and values are never clipped', (tester) async {
    await _pump(tester, 1024);
    for (final k in _kpiKeys) {
      for (final p in tester.renderObjectList<RenderParagraph>(
          find.descendant(of: find.byKey(ValueKey(k)), matching: find.byType(RichText)))) {
        expect(p.didExceedMaxLines, isFalse, reason: '$k: ${p.text.toPlainText()}');
      }
    }
  });

  testWidgets('no data: KPIs show — instead of 0 ج.م or 0.0%', (tester) async {
    await _pump(tester, 1280, repo: ReturnsFixtureRepo(rows: const []));
    for (final k in ['returns_kpi_returns_value', 'returns_kpi_rate_value', 'returns_kpi_net_value', 'returns_kpi_mom_value']) {
      expect(tester.widget<Text>(find.byKey(ValueKey(k))).data, returnsNoValue, reason: k);
    }
    for (final k in _kpiKeys) {
      expect(find.descendant(of: find.byKey(ValueKey(k)), matching: find.textContaining('0 ج.م')), findsNothing);
      expect(find.descendant(of: find.byKey(ValueKey(k)), matching: find.textContaining('0.0%')), findsNothing);
    }
    expect(tester.widget<ButtonStyleButton>(find.byKey(const ValueKey('returns_export'))).onPressed, isNull);
  });

  testWidgets('shared branch prefix is stripped in the pivot and the picker', (tester) async {
    await _pump(tester, 1280);
    final pivot = find.byKey(const ValueKey('returns_pivot_table'));
    expect(find.descendant(of: pivot, matching: find.text('سموحة')), findsOneWidget);
    expect(find.textContaining(kReturnsFixturePrefix.trim()), findsNothing);
    await tester.enterText(
        find.descendant(of: find.byKey(const ValueKey('returns_filter_branch')), matching: find.byType(EditableText)),
        'سموحه');
    await tester.pumpAndSettle();
    expect(
        find.descendant(of: find.byKey(const ValueKey('returns_filter_branch')), matching: find.text('سموحة')), findsOneWidget);
  });

  testWidgets('the value / % toggle sits on one line in the pivot header', (tester) async {
    await _pump(tester, 1024);
    final toggle = find.byKey(const ValueKey('returns_pivot_mode'));
    expect(toggle, findsOneWidget);
    for (final label in ['القيمة', 'النسبة']) {
      final p = tester.renderObject<RenderParagraph>(find.descendant(of: toggle, matching: find.text(label)));
      expect(p.didExceedMaxLines, isFalse);
      expect(p.size.height, lessThan(32), reason: label);
    }
  });

  testWidgets('a long product name wraps inside the top-products table', (tester) async {
    await _pump(tester, 1024);
    expect(tester.takeException(), isNull);
    final top = find.byKey(const ValueKey('returns_top_products_table'));
    expect(find.descendant(of: top, matching: find.text(kReturnsLongProductName)), findsOneWidget);
  });
}
