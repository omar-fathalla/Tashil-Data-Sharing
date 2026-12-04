// مقارنة المنافسين behaviour: server-resolved defaults (chain, latest complete month), every
// filter reaching the query, «سعر السلسلة» fallback and «الفرع فقط», KPIs, per-category
// tables, the inline SKU panel (pin/exclude, chart, lifetime), the chain → branch cascade, offers, data quality overrides, error state, stale
// responses, Arabic-only copy and the compare-* semantics ids.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/core/data/app_cache.dart';
import 'package:tashil_web/core/design/components/tashil_data_table.dart';
import 'package:tashil_web/core/design/components/tashil_line_chart.dart';
import 'package:tashil_web/core/network/api_client.dart';
import 'package:tashil_web/core/network/backend_http.dart';
import 'package:tashil_web/core/testing/test_semantics.dart';
import 'package:tashil_web/core/theme/app_theme.dart';
import 'package:tashil_web/core/utils/excel_export_service.dart';
import 'package:tashil_web/features/competitor_comparison/domain/compare_panel_logic.dart';
import 'package:tashil_web/features/competitor_comparison/presentation/screens/competitor_comparison_screen.dart';
import 'package:tashil_web/features/competitor_comparison/presentation/widgets/competitor_suggestions_review.dart';

import 'support/compare_unit_index_fixture.dart';

ApiClient _owner() => ApiClient(tenantId: 'tenant-adeco')
  ..currentUser = TenantUserModel(
    userId: 'u1',
    tenantId: 'adeco',
    email: 'owner@adeco.test',
    fullName: 'Owner',
    role: 'vendor_admin',
  );

Widget _app(ApiClient client, FakeUnitIndexRepository repo) => MaterialApp(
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
        child: Scaffold(body: CompetitorComparisonScreen(apiClient: client, repository: repo)),
      ),
    );

Future<FakeUnitIndexRepository> _pump(
  WidgetTester tester, {
  FakeUnitIndexRepository? repo,
  ApiClient? api,
  Size size = const Size(2400, 4000),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final r = repo ?? FakeUnitIndexRepository();
  await tester.pumpWidget(_app(api ?? _owner(), r));
  await tester.pumpAndSettle();
  return r;
}

Finder _in(String group, Finder f) => find.descendant(of: find.byKey(ValueKey(group)), matching: f);

Finder _chip(String group, Object value) => _in(group, find.byKey(ValueKey('tashil_chip_$value')));

Finder _segment(String group, Object value) => _in(group, find.byKey(ValueKey('tashil_segment_$value')));

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

String _text(WidgetTester tester, String key) => tester.widget<Text>(find.byKey(ValueKey(key))).data!;

/// Opens a competitor row's ⋮ menu and taps one of its items (chart / pin / unpin / exclude / unexclude).
Future<void> _menuAction(WidgetTester tester, String action, String barcode) async {
  await _tap(tester, find.byKey(ValueKey('compare_peer_menu_$barcode')));
  await _tap(tester, find.byKey(ValueKey('compare_peer_${action}_$barcode')));
}

void main() {
  setUp(() {
    AppCache.clear();
    ExcelExportService.resetDownloadHistory();
  });

  testWidgets('first load leaves chain and period to the server and shows the resolved scope', (tester) async {
    final repo = await _pump(tester);
    expect(repo.calls, hasLength(1));
    expect(repo.calls.first.params, isEmpty, reason: 'top chain and latest complete month come from the server');
    expect(find.text('مقارنة المنافسين'), findsOneWidget);
    final banner = find.byKey(const ValueKey('compare_scope_banner'));
    expect(find.descendant(of: banner, matching: find.textContaining('فتح الله · كل الفروع · أكتوبر 2026 (آخر شهر مكتمل)')),
        findsOneWidget);
    expect(find.descendant(of: banner, matching: find.textContaining('شامل الضريبة')), findsOneWidget);
    expect(find.descendant(of: banner, matching: find.textContaining('0.5× لـ 2×')), findsOneWidget);
    expect(find.byKey(const ValueKey('compare_chain_fallback_banner')), findsNothing);
    // Selected chips mirror the server scope.
    final month = tester.widget<FilterChip>(_chip('compare_filter_month', 10));
    expect(month.selected, isTrue);
  });

  testWidgets('five KPIs: index with delta and median, coverage, positions, leader, volume share', (tester) async {
    await _pump(tester);
    expect(_text(tester, 'compare_kpi_index_value'), '94.9');
    expect(_text(tester, 'compare_kpi_index_note'), '\u22121.2 نقطة عن سبتمبر 2026 · الوسيط 98.2');
    expect(_text(tester, 'compare_kpi_coverage_value'), '3 من 4');
    expect(_text(tester, 'compare_kpi_position_value'), '1 · 1 · 1');
    expect(_text(tester, 'compare_kpi_leader_value'), '88.1');
    expect(_text(tester, 'compare_kpi_share_value'), '23.6%');
    expect(find.text('من مبيعات فتح الله للتصنيف (كجم / لتر)'), findsOneWidget);
    expect(_in('compare_kpi_index', find.text('أرخص')), findsOneWidget);
  });

  testWidgets('one table per category with every Adeco SKU, unit prices and status', (tester) async {
    await _pump(tester);
    expect(find.byKey(const ValueKey('compare_category_صابون سائل اطباق')), findsOneWidget);
    expect(find.byKey(const ValueKey('compare_category_مسحوق غسيل')), findsOneWidget);
    expect(find.text('42.82 ج.م/كجم'), findsWidgets);
    expect(find.text('37.40 ج.م/كجم'), findsOneWidget, reason: 'shrink pack normalized per kg');
    expect(find.text('الحجم مش واضح'), findsOneWidget, reason: 'unmatched SKU stays listed');
    expect(find.text('تغطية قليلة'), findsOneWidget);
    expect(find.textContaining('المنافس الأول: بريل'), findsOneWidget);
  });

  testWidgets('month, «كل الشهور», year, category and search all reach the query', (tester) async {
    final repo = await _pump(tester);
    await _tap(tester, _chip('compare_filter_month', 9));
    expect(repo.calls.last.params, {'chain': 'fathalla', 'year': '2026', 'month': '9'});

    await _tap(tester, _chip('compare_filter_month', 0));
    expect(repo.calls.last.params, {'chain': 'fathalla', 'year': '2026', 'month': '0'});
    expect(find.text('كل الشهور مجمّعة · الوسيط 98.2'), findsOneWidget);

    await _tap(tester, _segment('compare_filter_year', 2025));
    expect(repo.calls.last.params, {'chain': 'fathalla', 'year': '2025', 'month': '0'});

    await _tap(tester, _chip('compare_filter_category', 'مسحوق غسيل'));
    expect(repo.calls.last.category, 'مسحوق غسيل');

    await tester.enterText(find.descendant(of: find.byKey(const ValueKey('compare_search')), matching: find.byType(TextField)), 'فيبا');
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(repo.calls.last.search, 'فيبا');

    await _tap(tester, find.byKey(const ValueKey('compare_clear_filters')));
    expect(repo.calls.last.params, isEmpty);
  });

  testWidgets('chain switch resets the branch; KAM never sends a chain', (tester) async {
    final repo = await _pump(tester);
    await tester.enterText(
        find.descendant(of: find.byKey(const ValueKey('compare_filter_branch_search')), matching: find.byType(TextField)),
        'الرحاب');
    await tester.pumpAndSettle();
    await _tap(tester, _chip('compare_filter_branch', 'fat_rehab_city'));
    expect(repo.calls.last.store, 'fat_rehab_city');
    await _tap(tester, _chip('compare_filter_chain', 'kazyon'));
    expect(repo.calls.last.chain, 'kazyon');
    expect(repo.calls.last.store, '');

    final kam = ApiClient(tenantId: 'tenant-adeco')
      ..currentUser = TenantUserModel(
        userId: 'k',
        tenantId: 'adeco',
        email: 'kam@adeco.test',
        fullName: 'KAM',
        role: 'chain_kam',
        assignedChain: 'fathalla',
      );
    final kamRepo = FakeUnitIndexRepository();
    await tester.pumpWidget(_app(kam, kamRepo));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('compare_filter_chain')), findsNothing);
    expect(kamRepo.calls.every((q) => q.chain == null), isTrue);
  });

  testWidgets('branch scope: «سعر السلسلة» fallback banner and the «الفرع فقط» toggle', (tester) async {
    final repo = await _pump(tester);
    await tester.enterText(
        find.descendant(of: find.byKey(const ValueKey('compare_filter_branch_search')), matching: find.byType(TextField)),
        'رحاب');
    await tester.pumpAndSettle();
    await _tap(tester, _chip('compare_filter_branch', 'fat_rehab_city'));
    expect(repo.calls.last.params, {'chain': 'fathalla', 'store': 'fat_rehab_city'});
    expect(find.textContaining('فتح الله · مدينة الرحاب'), findsOneWidget);
    expect(find.byKey(const ValueKey('compare_chain_fallback_banner')), findsOneWidget);
    expect(find.text('سعر السلسلة'), findsWidgets);

    await _tap(tester, _segment('compare_branch_only', true));
    expect(repo.calls.last.params, {'chain': 'fathalla', 'store': 'fat_rehab_city', 'branch_only': 'true'});
    expect(find.byKey(const ValueKey('compare_chain_fallback_banner')), findsNothing);

    await _tap(tester, _chip('compare_filter_branch', '\u0000all'));
    expect(repo.calls.last.params, {'chain': 'fathalla'}, reason: 'leaving the branch drops «الفرع فقط»');
    expect(find.byKey(const ValueKey('compare_branch_only')), findsNothing);
  });

  testWidgets('SKU panel opens under its row, lists candidates and saves pin / exclude for the scope chain', (tester) async {
    final repo = await _pump(tester);
    await _tap(tester, find.text('فيبا جل 4 كجم').first);
    expect(repo.skuCalls, ['111']);
    expect(find.byKey(const ValueKey('compare_panel_111')), findsOneWidget);
    expect(find.text('بريل جل 4 كجم'), findsOneWidget);
    expect(find.text('المنافس الأول (بريل)'), findsOneWidget);
    expect(find.text('سبتمبر 2026'), findsOneWidget);

    await _tap(tester, find.byKey(const ValueKey('compare_brand_وفير')));
    expect(find.text('الحجم خارج النطاق'), findsOneWidget);

    await _menuAction(tester, 'exclude', '901');
    expect(repo.choices, isEmpty, reason: 'nothing is written before the owner confirms');
    await _tap(tester, find.byKey(const ValueKey('compare_peer_confirm')));
    expect(repo.choices.single.kind, 'exclude');
    expect(repo.choices.single.chain, 'fathalla');
    expect(repo.choices.single.ownBarcode, '111');
    expect(find.text('مستبعد'), findsOneWidget);

    await _menuAction(tester, 'unexclude', '901');
    await _tap(tester, find.byKey(const ValueKey('compare_peer_confirm')));
    expect(repo.choices.last.kind, isNull);

    await _menuAction(tester, 'pin', '902');
    await _tap(tester, find.byKey(const ValueKey('compare_peer_confirm')));
    expect(repo.choices.last.kind, 'pin');
    expect(repo.choices.last.competitorBarcode, '902');
  });

  testWidgets('viewers without a write role see no pin / exclude actions', (tester) async {
    final viewer = ApiClient(tenantId: 'tenant-adeco')
      ..currentUser = TenantUserModel(
        userId: 'v',
        tenantId: 'adeco',
        email: 'v@adeco.test',
        fullName: 'Viewer',
        role: 'field_supervisor',
      );
    await _pump(tester, api: viewer);
    await _tap(tester, find.text('فيبا جل 4 كجم').first);
    expect(find.byKey(const ValueKey('compare_panel_111')), findsOneWidget);
    expect(find.byKey(const ValueKey('compare_peer_exclude_901')), findsNothing);
    expect(find.byKey(const ValueKey('compare_peer_pin_901')), findsNothing);
    expect(find.byKey(const ValueKey('compare_peer_chart_901')), findsNothing, reason: 'the chart picker belongs to the editing roles');
    expect(find.byKey(const ValueKey('compare_peer_menu_901')), findsNothing, reason: 'no ⋮ button without edit rights');
  });

  testWidgets('offers tab: shrink packs in the index, mixed bundles shown only here', (tester) async {
    await _pump(tester);
    await _tap(tester, _segment('compare_tabs', CompareTab.offers));
    final table = find.byKey(const ValueKey('compare_offers_table'));
    expect(table, findsOneWidget);
    expect(find.descendant(of: table, matching: find.text('في المؤشر 101.0')), findsOneWidget);
    expect(find.descendant(of: table, matching: find.text('في العروض بس')), findsOneWidget);
    expect(find.descendant(of: table, matching: find.text('خصم 12.7%')), findsOneWidget);
  });

  testWidgets('data quality: exclusions, own sizes to fix and the override form', (tester) async {
    final repo = await _pump(tester);
    await _tap(tester, _segment('compare_tabs', CompareTab.quality));
    expect(find.text('السعر × الكمية بيختلف عن القيمة بأكتر من 5%'), findsOneWidget);

    await _tap(tester, find.byKey(const ValueKey('compare_override_113')));
    expect(find.byKey(const ValueKey('compare_override_form_113')), findsOneWidget);
    await _tap(tester, find.byKey(const ValueKey('compare_override_save')));
    expect(find.byKey(const ValueKey('compare_override_error')), findsOneWidget, reason: 'size is required');
    expect(repo.saved, isEmpty);

    await tester.enterText(
        find.descendant(of: find.byKey(const ValueKey('compare_override_qty')), matching: find.byType(TextField)), '0.5');
    await _tap(tester, _segment('compare_override_unit', 'L'));
    await tester.enterText(
        find.descendant(of: find.byKey(const ValueKey('compare_override_multiplier')), matching: find.byType(TextField)), '12');
    await _tap(tester, _chip('compare_override_kind', 'multipack'));
    await _tap(tester, find.byKey(const ValueKey('compare_override_save')));
    expect(repo.saved.single.barcode, '113');
    expect(repo.saved.single.qty, 0.5);
    expect(repo.saved.single.unit, 'L');
    expect(repo.saved.single.multiplier, 12);
    expect(repo.saved.single.kind, 'multipack');
    expect(find.byKey(const ValueKey('compare_override_form_113')), findsNothing);
    expect(find.byKey(const ValueKey('compare_override_delete_113')), findsOneWidget);
  });

  testWidgets('AI tab reuses the suggestion queue for the scope chain', (tester) async {
    await _pump(tester);
    await _tap(tester, _segment('compare_tabs', CompareTab.ai));
    final review = tester.widget<CompetitorSuggestionsReview>(find.byType(CompetitorSuggestionsReview));
    expect(review.chain, 'fathalla');
    expect(review.year, 2026);
    expect(review.isOwner, isTrue);
  });

  testWidgets('error state shows the Arabic server message and retries', (tester) async {
    final repo = FakeUnitIndexRepository()..failWith = Exception('الفرع غير موجود في السلسلة المختارة');
    await _pump(tester, repo: repo);
    expect(find.text('تعذّر تحميل مقارنة المنافسين'), findsOneWidget);
    expect(find.textContaining('الفرع غير موجود'), findsOneWidget);
    repo.failWith = null;
    await _tap(tester, find.text('إعادة المحاولة'));
    expect(find.byKey(const ValueKey('compare_error')), findsNothing);
    expect(_text(tester, 'compare_kpi_index_value'), '94.9');
  });

  testWidgets('an older response never overwrites a newer one', (tester) async {
    final repo = await _pump(tester);
    final slow = Completer<void>();
    repo.gate = slow;
    await tester.tap(_chip('compare_filter_month', 9));
    await tester.pump();
    repo.gate = null;
    await tester.tap(_chip('compare_filter_month', 8));
    await tester.pumpAndSettle();
    slow.complete();
    await tester.pumpAndSettle();
    final month = tester.widget<FilterChip>(_chip('compare_filter_month', 8));
    expect(month.selected, isTrue);
  });

  testWidgets('CSV export downloads every SKU in scope', (tester) async {
    await _pump(tester);
    await _tap(tester, find.byKey(const ValueKey('compare_export')));
    expect(ExcelExportService.lastDownloadedFilename, 'compare_fathalla_2026_10.csv');
    final lines = ExcelExportService.lastDownloadedContent!.substring(1).trim().split('\n');
    expect(lines, hasLength(5));
    expect(lines.first, startsWith('"التصنيف","الباركود","الصنف"'));
  });

  testWidgets('Arabic-only copy and compare-* semantics ids', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(tester);
    final latin = RegExp('[A-Za-z]');
    final offenders = [
      for (final t in tester.widgetList<Text>(find.byType(Text)))
        if ((t.data ?? '').replaceAll('CSV', '').contains(latin)) t.data,
    ];
    expect(offenders, isEmpty);
    for (final id in [
      TestIds.compareRefresh,
      TestIds.compareExport,
      TestIds.compareFilterChain,
      TestIds.compareFilterMonth,
      TestIds.compareFilterCategory,
      TestIds.compareSearch,
      TestIds.compareScopeBanner,
      TestIds.compareKpiIndex,
      TestIds.compareKpiCoverage,
      TestIds.compareKpiPosition,
      TestIds.compareKpiLeader,
      TestIds.compareKpiShare,
      TestIds.compareTabOffers,
      TestIds.compareSku('111'),
    ]) {
      expect(find.bySemanticsIdentifier(id), findsWidgets, reason: id);
    }
    expect(TestIds.compareSku('6223 000'), 'compare-sku-6223-000');
    handle.dispose();
  });

  testWidgets('compact width stacks KPIs and keeps every table', (tester) async {
    await _pump(tester, size: const Size(420, 5000));
    expect(find.byType(TashilDataTable), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  group('SKU panel competitors', () {
    Future<FakeUnitIndexRepository> open(WidgetTester tester) async {
      final repo = FakeUnitIndexRepository()..detailBuild = (bc) => compareManyBrandsDetailJson(barcode: bc);
      await _pump(tester, repo: repo);
      await _tap(tester, find.text('فيبا جل 4 كجم').first);
      expect(find.byKey(const ValueKey('compare_panel_111')), findsOneWidget);
      return repo;
    }

    double top(WidgetTester tester, String key) => tester.getTopLeft(find.byKey(ValueKey(key))).dy;

    testWidgets('groups by brand: leader first, cheapest brand second, then by volume; cheapest SKU first inside', (tester) async {
      await open(tester);
      final order = ['ريفولي', 'سانيتا', 'دوش', 'بريل', 'فيري'];
      for (var i = 1; i < order.length; i++) {
        expect(top(tester, 'compare_brand_${order[i]}'), greaterThan(top(tester, 'compare_brand_${order[i - 1]}')),
            reason: '${order[i]} comes after ${order[i - 1]}');
      }
      expect(find.byKey(const ValueKey('compare_peer_r1')), findsOneWidget, reason: 'the leader brand opens by default');
      expect(find.byKey(const ValueKey('compare_peer_d1')), findsNothing, reason: 'other brands start collapsed');
      await _tap(tester, find.byKey(const ValueKey('compare_brand_دوش')));
      expect(top(tester, 'compare_peer_d2'), lessThan(top(tester, 'compare_peer_d1')), reason: '20 EGP/L before 30 EGP/L');
      expect(find.text('26.67 ج.م/لتر'), findsOneWidget, reason: 'volume-weighted price of the brand roll-up');
      expect(find.text('2 منتج'), findsNWidgets(2), reason: 'ريفولي and دوش have two SKUs each');
      expect(find.text('أرخص عبوة 20.00 ج.م'), findsOneWidget);
      final leader = find.byKey(const ValueKey('compare_brand_ريفولي'));
      expect(find.descendant(of: leader, matching: find.text('المنافس الأول')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('compare_brand_سانيتا')), matching: find.text('الأرخص')), findsOneWidget);
      await _tap(tester, find.byKey(const ValueKey('compare_brand_دوش')));
      expect(find.byKey(const ValueKey('compare_peer_d1')), findsNothing, reason: 'tapping a brand again collapses it');
    });

    testWidgets('only the top 5 brands show until «عرض الكل»', (tester) async {
      await open(tester);
      expect(find.byKey(const ValueKey('compare_brand_ديتول')), findsNothing);
      expect(find.byKey(const ValueKey('compare_brand_لوكس')), findsNothing);
      await _tap(tester, find.byKey(const ValueKey('compare_brands_show_all')));
      expect(find.byKey(const ValueKey('compare_brand_ديتول')), findsOneWidget);
      expect(find.byKey(const ValueKey('compare_brand_لوكس')), findsOneWidget);
      await _tap(tester, find.byKey(const ValueKey('compare_brands_show_less')));
      expect(find.byKey(const ValueKey('compare_brand_لوكس')), findsNothing);
    });

    testWidgets('search filters by name or brand across hidden brands', (tester) async {
      await open(tester);
      final field = find.descendant(of: find.byKey(const ValueKey('compare_peer_search')), matching: find.byType(TextField));
      await tester.enterText(field, 'ديتول');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('compare_brand_ديتول')), findsOneWidget, reason: 'a hidden brand shows when searched');
      expect(find.byKey(const ValueKey('compare_brand_دوش')), findsNothing);

      await tester.enterText(field, 'استحمام');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('compare_peer_d1')), findsOneWidget, reason: 'matches are expanded');
      expect(find.byKey(const ValueKey('compare_peer_b1')), findsNothing);

      await tester.enterText(field, 'مفيش حاجة كده');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('compare_peer_search_empty')), findsOneWidget);
    });

    testWidgets('summary says SKUs and brands; help line explains pin and exclude', (tester) async {
      await open(tester);
      expect(find.text('273 منتج من 7 ماركة · سعر السلسلة'), findsOneWidget);
      final help = tester.widget<Text>(find.byKey(const ValueKey('compare_peer_help'))).data!;
      expect(help, contains('«تثبيت»'));
      expect(help, contains('«استبعاد»'));
      expect(help, contains('«إضافة للرسم»'));
      expect(help, contains('قائمة ⋮'));
      expect(help, contains('كل اللي بيستخدموا الصفحة'));
    });

    testWidgets('pin and exclude ask first, say it applies to everyone, and cancel writes nothing', (tester) async {
      final repo = await open(tester);
      await _tap(tester, find.byKey(const ValueKey('compare_brand_دوش')));
      await _menuAction(tester, 'pin', 'd1');
      expect(find.textContaining('لكل اللي بيستخدموا الصفحة دي'), findsOneWidget);
      await tester.tap(find.text('إلغاء').last);
      await tester.pumpAndSettle();
      expect(repo.choices, isEmpty);
      expect(find.byKey(const ValueKey('compare_panel_111')), findsOneWidget, reason: 'cancel leaves the panel open');

      await _menuAction(tester, 'exclude', 'd1');
      await _tap(tester, find.byKey(const ValueKey('compare_peer_confirm')));
      expect(repo.choices.single.kind, 'exclude');
      expect(repo.choices.single.competitorBarcode, 'd1');
    });

    testWidgets('head-to-head strip: Adeco against the leading and the cheapest brand, with the ±1.5% gap chip', (tester) async {
      await open(tester);
      final leader = find.byKey(const ValueKey('compare_h2h_leader'));
      final cheapest = find.byKey(const ValueKey('compare_h2h_cheapest'));
      expect(find.descendant(of: leader, matching: find.textContaining('ريفولي')), findsWidgets);
      expect(find.descendant(of: leader, matching: find.textContaining('أرخص 39.9%')), findsOneWidget, reason: '49.18 vs 81.86');
      expect(find.descendant(of: cheapest, matching: find.textContaining('سانيتا')), findsWidgets);
      expect(find.descendant(of: cheapest, matching: find.textContaining('أغلى 123.5%')), findsOneWidget, reason: '49.18 vs 22');
    });

    testWidgets('coverage strip counts peers, brands, offers and dropped outliers, and flags the chain fallback', (tester) async {
      await open(tester);
      final strip = find.byKey(const ValueKey('compare_coverage_strip'));
      expect(find.descendant(of: strip, matching: find.text('273 منتج منافس')), findsOneWidget);
      expect(find.descendant(of: strip, matching: find.text('7 ماركة')), findsOneWidget);
      expect(find.descendant(of: strip, matching: find.textContaining('عرض في التصنيف')), findsOneWidget);
      expect(find.descendant(of: strip, matching: find.textContaining('سعر شاذ مستبعد')), findsOneWidget);
      expect(find.descendant(of: strip, matching: find.text('سعر السلسلة')), findsOneWidget);
    });

    testWidgets('gap chip on every peer row, month-on-month change from the series, and a gap is never a zero', (tester) async {
      await open(tester);
      await _tap(tester, find.byKey(const ValueKey('compare_brand_سانيتا')));
      expect(find.text('أغلى 123.5%'), findsWidgets);
      // s1: Sep 21.5 -> Oct 22 is +2.3%; r1: Sep 80 -> Oct 81.86 is +2.3%.
      expect(find.text('+2.3%'), findsWidgets);
      await _tap(tester, find.byKey(const ValueKey('compare_brand_بريل')));
      expect(find.text('—'), findsWidgets, reason: 'b1 has no September sale, so no change is shown');
    });

    testWidgets('chart: Adeco, the average and the default leader + cheapest lines; months without a sale are gaps', (tester) async {
      await open(tester);
      final chart = tester.widget<TashilLineChart>(find.byKey(const ValueKey('compare_price_chart')));
      expect(chart.categories, ['أغسطس', 'سبتمبر', 'أكتوبر']);
      expect(chart.series.map((x) => x.id), ['own', 'avg', 'peer_r1', 'peer_s1']);
      final own = chart.series.first;
      expect(own.emphasized, isTrue);
      expect(own.points[1].value, isNull, reason: 'no Adeco sale in September: a gap, not zero');
      expect(chart.series[1].dashed, isTrue);
      final r1 = chart.series[2];
      expect(r1.points[0].value, isNull, reason: 'the leader did not sell in August');
      expect(r1.points[2].details, containsAll(['سعر العبوة 81.86 ج.م', 'الكمية المباعة 50']));
      expect(chart.series[3].points.map((p) => p.value), [21, 21.5, 22]);
    });

    testWidgets('ticking a competitor adds its line, the cap is 6, and own volume sits under the chart', (tester) async {
      await open(tester);
      await _tap(tester, find.byKey(const ValueKey('compare_brands_show_all')));
      for (final b in ['دوش', 'بريل', 'فيري', 'لوكس', 'ديتول']) {
        await _tap(tester, find.byKey(ValueKey('compare_brand_$b')));
      }
      Future<void> tick(String bc) => _menuAction(tester, 'chart', bc);
      List<String> ids() => tester.widget<TashilLineChart>(find.byKey(const ValueKey('compare_price_chart'))).series.map((x) => x.id).toList();

      await tick('b1');
      expect(ids(), contains('peer_b1'));
      await tick('d1');
      await tick('f1');
      await tick('l1');
      expect(ids().where((i) => i.startsWith('peer_')), hasLength(compareMaxChartLines));
      await _tap(tester, find.byKey(const ValueKey('compare_peer_menu_t1')));
      final blocked = tester.widget<MenuItemButton>(find.byKey(const ValueKey('compare_peer_chart_t1')));
      expect(blocked.onPressed, isNull, reason: 'a seventh line is not allowed');
      expect(find.text('الحد الأقصى $compareMaxChartLines منافسين في الرسم'), findsOneWidget, reason: 'the menu says why');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await tick('b1');
      expect(ids(), isNot(contains('peer_b1')), reason: 'unticking frees a slot');

      final volume = find.byKey(const ValueKey('compare_volume_table'));
      expect(find.descendant(of: volume, matching: find.text('عبوات')), findsOneWidget);
      expect(find.descendant(of: volume, matching: find.text('12')), findsNWidgets(2), reason: 'October units, and the same in L (1 L packs)');
    });

    testWidgets('size-band ladder, monthly trend and branch tables render in the panel', (tester) async {
      await open(tester);
      final ladder = find.byKey(const ValueKey('compare_ladder_table'));
      expect(find.descendant(of: ladder, matching: find.textContaining('شريحة أدكو')), findsOneWidget);
      final trend = find.byKey(const ValueKey('compare_trend_table'));
      expect(find.descendant(of: trend, matching: find.text('أكتوبر 2026')), findsOneWidget);
      final branches = find.byKey(const ValueKey('compare_branch_table'));
      expect(find.descendant(of: branches, matching: find.text('مدينة الرحاب')), findsOneWidget);
      expect(find.descendant(of: branches, matching: find.text('سعر السلسلة')), findsOneWidget, reason: 'fallback badge on the branch with 2 peers');
    });

    testWidgets('promo words in a name show as inferred chips', (tester) async {
      final repo = FakeUnitIndexRepository()
        ..detailBuild = (bc) {
          final j = compareManyBrandsDetailJson(barcode: bc);
          (j['detail']['competitors'] as Map)['r1']['name'] = 'ريفولي جل 1 لتر شرنك عرض';
          return j;
        };
      await _pump(tester, repo: repo);
      await _tap(tester, find.text('فيبا جل 4 كجم').first);
      expect(find.text('شرنك'), findsOneWidget);
      expect(find.text('عرض'), findsOneWidget);
      expect(find.byKey(const ValueKey('compare_peer_promo_r1')), findsOneWidget);
      expect(find.text('مستنتج من الاسم'), findsOneWidget, reason: 'labelled as a guess from the name');
    });

    testWidgets('export downloads the panel as CSV with the Adeco row, the average and every peer', (tester) async {
      await open(tester);
      await _tap(tester, find.byKey(const ValueKey('compare_panel_export')));
      expect(ExcelExportService.lastDownloadedFilename, 'compare_sku_111_2026.csv');
      final lines = ExcelExportService.lastDownloadedContent!.substring(1).trim().split('\n');
      expect(lines.first, startsWith('"الماركة","الصنف"'));
      expect(lines.first, contains('سعر الوحدة أكتوبر 2026'));
      expect(lines, hasLength(1 + 2 + 9));
      expect(lines[1], startsWith('"أدكو"'));
    });
  });

  group('SKU panel lifetime', () {
    const panel = ValueKey('compare_panel_111');

    Future<FakeUnitIndexRepository> open(WidgetTester tester) async {
      final repo = await _pump(tester);
      await _tap(tester, find.text('فيبا جل 4 كجم').first);
      expect(find.byKey(panel), findsOneWidget);
      return repo;
    }

    testWidgets('stays open across a data refresh, a rebuild and idle time', (tester) async {
      final repo = await open(tester);
      final callsBefore = repo.calls.length;

      BackendHttp.dataRevision.value++;
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(repo.calls.length, greaterThan(callsBefore), reason: 'the page refreshed silently around the panel');
      expect(repo.skuCalls.length, greaterThan(1), reason: 'the open panel re-read its detail with the new report');
      expect(find.byKey(panel), findsOneWidget);

      await tester.pump(const Duration(seconds: 30));
      expect(find.byKey(panel), findsOneWidget);
    });

    testWidgets('keeps the open panel and its chart ticks when the page reloads for a filter or a refresh', (tester) async {
      final repo = await open(tester);
      await _tap(tester, find.byKey(const ValueKey('compare_brand_وفير')));
      await _menuAction(tester, 'chart', '902');
      await _tap(tester, find.byKey(const ValueKey('compare_refresh')));
      expect(find.byKey(panel), findsOneWidget);
      expect(find.byType(TashilLineChart), findsOneWidget);
      expect(
        tester.widget<TashilLineChart>(find.byKey(const ValueKey('compare_price_chart'))).series.map((x) => x.id),
        contains('peer_902'),
        reason: 'ticks survive a refresh',
      );
      expect(repo.skuCalls.length, greaterThanOrEqualTo(1));
    });

    testWidgets('«مسح الفلاتر» collapses the open panel and it does not reopen', (tester) async {
      final repo = await open(tester);
      await _tap(tester, _chip('compare_filter_month', 9));
      expect(find.byKey(panel), findsOneWidget, reason: 'the same SKU is still listed after a filter change');

      await _tap(tester, find.byKey(const ValueKey('compare_clear_filters')));
      expect(find.byKey(panel), findsNothing);

      BackendHttp.dataRevision.value++;
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.byKey(panel), findsNothing, reason: 'a refresh after clearing never reopens it');
      expect(repo.calls, isNotEmpty);
    });

    testWidgets('a panel whose SKU leaves the list is dropped, not remembered', (tester) async {
      final repo = FakeUnitIndexRepository(
        build: (q) => compareReportJson(chain: q.chain ?? 'fathalla', search: q.search ?? '', categories: (q.search ?? '').isEmpty ? null : const []),
      );
      await _pump(tester, repo: repo);
      await _tap(tester, find.text('فيبا جل 4 كجم').first);
      expect(find.byKey(panel), findsOneWidget);
      final field = find.descendant(of: find.byKey(const ValueKey('compare_search')), matching: find.byType(TextField));
      await tester.enterText(field, 'لا يوجد');
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.byKey(panel), findsNothing);
      await _tap(tester, find.descendant(of: find.byKey(const ValueKey('compare_search')), matching: find.byTooltip('مسح')));
      expect(find.byKey(panel), findsNothing, reason: 'it does not pop back open when the SKU returns');
    });

    testWidgets('survives the screen being rebuilt with the same repository', (tester) async {
      final repo = await open(tester);
      await tester.pumpWidget(_app(_owner(), repo));
      await tester.pump(const Duration(seconds: 1));
      expect(find.byKey(panel), findsOneWidget, reason: 'a rebuild of the page must not close the panel');
    });

    testWidgets('ignores a browser history step (back button or trackpad swipe)', (tester) async {
      await open(tester);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byKey(panel), findsOneWidget);
    });

    testWidgets('clicking the row again, or «إغلاق», collapses it; only one panel is open at a time', (tester) async {
      await open(tester);
      await _tap(tester, find.text('فيبا جل 4 كجم').first);
      expect(find.byKey(panel), findsNothing);

      await _tap(tester, find.text('فيبا جل 4 كجم').first);
      expect(find.byKey(panel), findsOneWidget);
      await _tap(tester, find.byKey(const ValueKey('compare_panel_close')));
      expect(find.byKey(panel), findsNothing);

      await _tap(tester, find.text('فيبا جل 4 كجم').first);
      await _tap(tester, find.text('فيبا شرنك 6 كجم').first);
      expect(find.byKey(panel), findsNothing, reason: 'opening another SKU closes the first');
      expect(find.byKey(const ValueKey('compare_panel_112')), findsOneWidget);
    });

    testWidgets('the panel goes away for good when its SKU leaves the data (another chain sells nothing of it)', (tester) async {
      final repo = FakeUnitIndexRepository(
        build: (q) => q.chain == 'kazyon'
            ? compareReportJson(chain: 'kazyon', chainLabel: 'كازيون', categories: const [])
            : compareReportJson(chain: q.chain ?? 'fathalla'),
      );
      await _pump(tester, repo: repo);
      await _tap(tester, find.text('فيبا جل 4 كجم').first);
      expect(find.byKey(panel), findsOneWidget);
      await _tap(tester, _chip('compare_filter_chain', 'kazyon'));
      expect(find.byKey(panel), findsNothing);
      await _tap(tester, _chip('compare_filter_chain', 'fathalla'));
      expect(find.byKey(panel), findsNothing, reason: 'a panel closed because its SKU left the list does not reopen by itself');
    });
  });

  group('product search', () {
    Finder field() => find.descendant(of: find.byKey(const ValueKey('compare_search')), matching: find.byType(TextField));
    String typed(WidgetTester tester) => tester.widget<TextField>(field()).controller!.text;

    FakeUnitIndexRepository emptyOnSearch() => FakeUnitIndexRepository(
          build: (q) => compareReportJson(
            chain: q.chain ?? 'fathalla',
            search: q.search ?? '',
            categories: (q.search ?? '').isEmpty ? null : const [],
          ),
        );

    testWidgets('the clear (X) button empties the typed text and reloads without the search', (tester) async {
      final repo = await _pump(tester);
      await tester.enterText(field(), 'فيبا');
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(repo.calls.last.search, 'فيبا');
      expect(typed(tester), 'فيبا');

      await _tap(tester, find.descendant(of: find.byKey(const ValueKey('compare_search')), matching: find.byTooltip('مسح')));
      expect(typed(tester), isEmpty);
      expect(repo.calls.last.search, '');
      expect(find.descendant(of: find.byKey(const ValueKey('compare_search')), matching: find.byTooltip('مسح')), findsNothing);
    });

    testWidgets('focus, type, X, focus again: no exception, no rebuild loop, the page stays mounted', (tester) async {
      final errors = <FlutterErrorDetails>[];
      final previous = FlutterError.onError;
      FlutterError.onError = errors.add;
      addTearDown(() => FlutterError.onError = previous);

      final repo = await _pump(tester, size: const Size(1280, 800));
      final x = find.descendant(of: find.byKey(const ValueKey('compare_search')), matching: find.byTooltip('مسح'));

      await tester.ensureVisible(field());
      await tester.tap(field());
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(field()).focusNode!.hasFocus, isTrue);
      expect(find.byType(CompetitorComparisonScreen), findsOneWidget);

      await tester.enterText(field(), 'دوش');
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(repo.calls.last.search, 'دوش');

      await _tap(tester, x);
      expect(typed(tester), isEmpty);
      expect(repo.calls.last.search, '');

      await tester.tap(field());
      await tester.pumpAndSettle();
      await tester.enterText(field(), 'فيبا');
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      await _tap(tester, find.byKey(const ValueKey('compare_clear_filters')));
      expect(typed(tester), isEmpty);

      expect(tester.binding.hasScheduledFrame, isFalse, reason: 'no setState-in-build / listener loop keeps scheduling frames');
      expect(tester.takeException(), isNull);
      expect(errors, isEmpty, reason: errors.map((e) => e.exceptionAsString()).join('\n'));
      expect(find.byType(CompetitorComparisonScreen), findsOneWidget);
    });

    testWidgets('the clear (X) button also works from the «مفيش أصناف أدكو مباعة» empty state', (tester) async {
      final repo = await _pump(tester, repo: emptyOnSearch());
      await tester.enterText(field(), 'مفيش حاجة');
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('compare_index_empty')), findsOneWidget);
      expect(typed(tester), 'مفيش حاجة');

      await _tap(tester, find.descendant(of: find.byKey(const ValueKey('compare_search')), matching: find.byTooltip('مسح')));
      expect(typed(tester), isEmpty);
      expect(repo.calls.last.search, '');
      expect(find.byKey(const ValueKey('compare_index_empty')), findsNothing);
    });

    testWidgets('clearing before the debounce fired still empties the field and drops the pending search', (tester) async {
      final repo = await _pump(tester);
      final before = repo.calls.length;
      await tester.enterText(field(), 'فيبا');
      await tester.pump(const Duration(milliseconds: 100));
      await _tap(tester, find.descendant(of: find.byKey(const ValueKey('compare_search')), matching: find.byTooltip('مسح')));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(typed(tester), isEmpty);
      expect(repo.calls.length, before, reason: 'no request for a search that was cleared');
    });
  });

  group('chain → branch cascade', () {
    testWidgets('the branch picker is in the filter bar as the chain\'s child and lists only that chain\'s branches', (tester) async {
      await _pump(tester);
      expect(find.byKey(const ValueKey('compare_branch_child')), findsOneWidget);
      expect(find.text('الفرع (من فروع فتح الله)'), findsOneWidget);
      expect(_chip('compare_filter_branch', '\u0000all'), findsOneWidget);
      expect(_chip('compare_filter_branch', 'fat_rehab_city'), findsOneWidget);
      expect(_chip('compare_filter_branch', 'fat_smouha'), findsOneWidget);
      expect(find.text('مدينة الرحاب · 900 منافس'), findsOneWidget, reason: 'Arabic name and competitor count');
      expect(find.text('سموحة · 600 منافس'), findsOneWidget);
      expect(tester.widget<FilterChip>(_chip('compare_filter_branch', '\u0000all')).selected, isTrue, reason: '«كل الفروع» by default');
    });

    testWidgets('picking another chain swaps the list to its branches and resets the branch to «كل الفروع»', (tester) async {
      final repo = await _pump(tester);
      await _tap(tester, _chip('compare_filter_branch', 'fat_rehab_city'));
      expect(repo.calls.last.store, 'fat_rehab_city');

      await _tap(tester, _chip('compare_filter_chain', 'kazyon'));
      expect(repo.calls.last.chain, 'kazyon');
      expect(repo.calls.last.store, '');
      expect(find.text('الفرع (من فروع كازيون)'), findsOneWidget);
      expect(_chip('compare_filter_branch', 'kaz_nasr'), findsOneWidget);
      expect(_chip('compare_filter_branch', 'fat_rehab_city'), findsNothing, reason: 'no branch of another chain');
      expect(tester.widget<FilterChip>(_chip('compare_filter_branch', '\u0000all')).selected, isTrue);
    });

    testWidgets('a chain round trip never leaks branches, a typed branch search or «الفرع فقط» across chains', (tester) async {
      final repo = await _pump(tester);
      final search = find.descendant(of: find.byKey(const ValueKey('compare_filter_branch_search')), matching: find.byType(TextField));
      await tester.enterText(search, 'سموح');
      await tester.pumpAndSettle();
      await _tap(tester, _chip('compare_filter_branch', 'fat_smouha'));
      expect(repo.calls.last.store, 'fat_smouha');

      await _tap(tester, _chip('compare_filter_chain', 'kazyon'));
      expect(repo.calls.last.store, '');
      expect(repo.calls.last.branchOnly, isFalse);
      expect(tester.widget<TextField>(search).controller!.text, isEmpty, reason: 'the branch search is cleared with the chain');
      expect(_chip('compare_filter_branch', 'kaz_nasr'), findsOneWidget);
      expect(_chip('compare_filter_branch', 'fat_smouha'), findsNothing);

      await _tap(tester, _chip('compare_filter_chain', 'fathalla'));
      expect(repo.calls.last.store, '');
      expect(_chip('compare_filter_branch', 'fat_rehab_city'), findsOneWidget);
      expect(_chip('compare_filter_branch', 'fat_smouha'), findsOneWidget);
      expect(_chip('compare_filter_branch', 'kaz_nasr'), findsNothing);
      expect(tester.widget<FilterChip>(_chip('compare_filter_branch', '\u0000all')).selected, isTrue);
    });

    testWidgets('search inside the branch list narrows it and says when nothing matches', (tester) async {
      await _pump(tester);
      final field = find.descendant(of: find.byKey(const ValueKey('compare_filter_branch_search')), matching: find.byType(TextField));
      await tester.enterText(field, 'سموح');
      await tester.pumpAndSettle();
      expect(_chip('compare_filter_branch', 'fat_smouha'), findsOneWidget);
      expect(_chip('compare_filter_branch', 'fat_rehab_city'), findsNothing);
      expect(_chip('compare_filter_branch', '\u0000all'), findsOneWidget, reason: '«كل الفروع» stays reachable');
      await tester.enterText(field, 'مفيش');
      await tester.pumpAndSettle();
      expect(find.text('مفيش فرع مطابق'), findsOneWidget);
    });

    testWidgets('a chain without branches says so instead of rendering an empty control', (tester) async {
      final repo = FakeUnitIndexRepository(
        build: (q) => compareReportJson(chain: q.chain ?? 'fathalla', stores: const []),
      );
      await _pump(tester, repo: repo);
      expect(find.byKey(const ValueKey('compare_branch_none')), findsOneWidget);
    });
  });
}
