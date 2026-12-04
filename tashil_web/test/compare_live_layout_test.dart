// Live shell layout of مقارنة المنافسين: a 1280dp window with the 250dp sidebar leaves
// 1030dp, and every table on the comparison, price ladder, offers and quality tabs must
// fit it with the real Cairo font, long Arabic names, no overflow and no horizontal scroll
// (same bar as the Data Errors table, #294).
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/core/data/app_cache.dart';
import 'package:tashil_web/core/design/components/tashil_data_table.dart';
import 'package:tashil_web/core/network/api_client.dart';
import 'package:tashil_web/core/theme/app_theme.dart';
import 'package:tashil_web/features/competitor_comparison/data/unit_index_repository.dart';
import 'package:tashil_web/features/competitor_comparison/presentation/screens/competitor_comparison_screen.dart';

import 'support/compare_unit_index_fixture.dart';
import 'support/live_viewport.dart';
import 'support/real_fonts.dart';

const _longOwn = 'عرض شرنك فيبا بلس + 3 كجم & فيبا 3 كجم - 3 مجموعه ليمون وبرتقال';
const _longComp = 'منظف أرضيات متعدد الاستخدامات برائحة الليمون الطبيعي والنعناع الفواح 1.5 لتر';

Map<String, dynamic> _liveReport(UnitIndexQuery q) {
  final r = compareReportJson();
  final cats = (r['result'] as Map<String, dynamic>)['categories'] as List;
  final skus = (cats.first as Map<String, dynamic>)['skus'] as List;
  skus.add(compareSkuJson(
      barcode: '6223000239438',
      name: _longOwn,
      size: '3 كجم + 3 كجم',
      qty: 6,
      kind: 'multipack',
      chainFallback: true,
      refSource: 'chain',
      lowCoverage: true,
      nPeers: 2));
  final result = r['result'] as Map<String, dynamic>;
  final offers = result['offers'] as List;
  offers.add({
    'barcode': '6223000239438',
    'name': _longOwn,
    'category': 'صابون سائل اطباق',
    'kind': 'multipack',
    'size': '3 كجم + 3 كجم',
    'units': 1234,
    'revenue': 98765,
    'pack_price': 295.1,
    'unit_price': 49.18,
    'single_unit_price': 53.4,
    'discount_pct': 7.9,
    'in_index': true,
    'index': 101.5,
    'status': 'matched',
  });
  final quality = result['quality'] as Map<String, dynamic>;
  (quality['own_issues'] as List).add({
    'barcode': '6223000111111',
    'name': _longOwn,
    'category': 'صابون سائل اطباق',
    'is_own': true,
    'confidence': 'review',
    'rule': '',
    'size': '3 كجم',
    'revenue': 123456,
  });
  (quality['competitor_issues'] as List).add({
    'barcode': '6221000222222',
    'name': _longComp,
    'category': 'صابون سائل اطباق',
    'is_own': false,
    'confidence': 'none',
    'rule': '',
    'size': '',
    'revenue': 654321,
  });
  (quality['outliers'] as List).add({
    'barcode': '6221000333333',
    'name': _longComp,
    'category': 'صابون سائل اطباق',
    'unit': 'L',
    'unit_price': 987.65,
    'ref_median': 44.5,
    'revenue': 45678,
    'rows': 4,
  });
  quality['outlier_skus'] = 2;
  final ladder = (cats.first as Map<String, dynamic>)['ladder'] as List;
  ladder.add({
    'barcode': '6221000444444',
    'name': _longComp,
    'line': 'ماركة بأسم طويل جدًا',
    'is_own': false,
    'size': '1.5 لتر',
    'qty': 1.5,
    'unit': 'L',
    'kind': 'single',
    'unit_price': 61.23,
    'revenue': 3000,
    'inversion_vs': '902',
  });
  return r;
}

Future<void> _pumpLive(WidgetTester tester, FakeUnitIndexRepository repo) async {
  tester.view.physicalSize = const Size(kLiveViewportWidth, 6000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final client = ApiClient(tenantId: 'tenant-adeco')
    ..currentUser = TenantUserModel(
      userId: 'u1',
      tenantId: 'adeco',
      email: 'owner@adeco.test',
      fullName: 'Owner',
      role: 'vendor_admin',
    );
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
        body: Row(
          textDirection: TextDirection.rtl,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(width: kLiveSidebarWidth, child: ColoredBox(color: Color(0xFF1A1C19))),
            Expanded(child: CompetitorComparisonScreen(apiClient: client, repository: repo)),
          ],
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadRealCairoFont);
  setUp(AppCache.clear);

  for (final (tab, label) in [
    (CompareTab.comparison, 'comparison'),
    (CompareTab.ladder, 'price ladder'),
    (CompareTab.offers, 'offers'),
    (CompareTab.quality, 'quality'),
  ]) {
    testWidgets('1280 viewport + 250dp sidebar: $label tables fit 1030dp, no overflow, no horizontal scroll',
        (tester) async {
      final overflows = <String>[];
      final old = FlutterError.onError;
      FlutterError.onError = (d) {
        if (d.exceptionAsString().contains('overflowed')) overflows.add(d.exceptionAsString());
      };
      addTearDown(() => FlutterError.onError = old);

      await _pumpLive(tester, FakeUnitIndexRepository(build: _liveReport));
      await tester.tap(find.byKey(ValueKey('tashil_segment_$tab')));
      await tester.pumpAndSettle();
      FlutterError.onError = old;

      expect(overflows, isEmpty, reason: overflows.join('\n'));
      expect(tester.takeException(), isNull);

      const contentWidth = kLiveContentWidth;
      final tables = find.byType(TashilDataTable);
      expect(tables, findsWidgets);
      for (final table in tables.evaluate()) {
        final f = find.byElementPredicate((e) => e == table);
        final rect = tester.getRect(f);
        expect(rect.right, lessThanOrEqualTo(contentWidth + 0.5), reason: '$label table wider than the page');
        final scrollers = tester
            .widgetList<SingleChildScrollView>(
                find.descendant(of: f, matching: find.byType(SingleChildScrollView)))
            .where((w) => w.scrollDirection == Axis.horizontal);
        for (final s in scrollers) {
          expect(s.controller!.position.maxScrollExtent, lessThan(1.0),
              reason: '$label table needs horizontal scroll at 1280 + sidebar');
        }
      }
    });
  }

  testWidgets('1280 viewport + 250dp sidebar: the open SKU panel, its chart and its tables fit 1030dp with every brand expanded',
      (tester) async {
    final overflows = <String>[];
    final old = FlutterError.onError;
    FlutterError.onError = (d) {
      if (d.exceptionAsString().contains('overflowed')) overflows.add(d.exceptionAsString());
    };
    addTearDown(() => FlutterError.onError = old);

    final repo = FakeUnitIndexRepository(build: _liveReport)
      ..detailBuild = (bc) {
        final j = compareManyBrandsDetailJson(barcode: bc);
        final competitors = (j['detail'] as Map<String, dynamic>)['competitors'] as Map<String, dynamic>;
        (competitors['r1'] as Map<String, dynamic>)['name'] = _longComp;
        (competitors['d1'] as Map<String, dynamic>)['name'] = '$_longComp شرنك عرض';
        return j;
      };
    await _pumpLive(tester, repo);
    await tester.tap(find.text('فيبا جل 4 كجم').first);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('compare_brands_show_all')));
    await tester.tap(find.byKey(const ValueKey('compare_brands_show_all')));
    await tester.pumpAndSettle();
    for (final b in ['دوش', 'بريل', 'فيري', 'لوكس', 'ديتول', 'سانيتا']) {
      final f = find.byKey(ValueKey('compare_brand_$b'));
      await tester.ensureVisible(f);
      await tester.tap(f, warnIfMissed: false);
      await tester.pumpAndSettle();
    }
    FlutterError.onError = old;

    expect(overflows, isEmpty, reason: overflows.join('\n'));
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('compare_panel_111')), findsOneWidget);

    const contentWidth = kLiveContentWidth;
    final panelRect = tester.getRect(find.byKey(const ValueKey('compare_panel_111')));
    expect(panelRect.width, greaterThan(contentWidth - 80), reason: 'the panel spans the page width');
    expect(panelRect.right, lessThanOrEqualTo(contentWidth + 0.5));

    final tables = find.byType(TashilDataTable);
    expect(tables, findsWidgets);
    for (final table in tables.evaluate()) {
      final f = find.byElementPredicate((e) => e == table);
      final rect = tester.getRect(f);
      expect(rect.right, lessThanOrEqualTo(contentWidth + 0.5), reason: 'table wider than the page');
      final scrollers = tester
          .widgetList<SingleChildScrollView>(find.descendant(of: f, matching: find.byType(SingleChildScrollView)))
          .where((w) => w.scrollDirection == Axis.horizontal);
      for (final sc in scrollers) {
        expect(sc.controller!.position.maxScrollExtent, lessThan(1.0),
            reason: '${table.widget.key} in the panel scrolls sideways (table width ${rect.width})');
      }
    }
    final chart = tester.getRect(find.byKey(const ValueKey('compare_price_chart')));
    expect(chart.right, lessThanOrEqualTo(contentWidth + 0.5));

    // The table is split around the panel; the head and tail keep the same column x.
    final head = find.byKey(const ValueKey('compare_category_صابون سائل اطباق_head'));
    final tail = find.byKey(const ValueKey('compare_category_صابون سائل اطباق_tail'));
    expect(head, findsOneWidget);
    expect(tail, findsOneWidget);
    for (final header in ['المباع', 'المؤشر']) {
      final a = tester.getTopLeft(find.descendant(of: head, matching: find.text(header)));
      final b = tester.getTopLeft(find.descendant(of: tail, matching: find.text(header)));
      expect(a.dx, closeTo(b.dx, 0.5), reason: 'column «$header» lines up above and below the panel');
    }
  });
}
