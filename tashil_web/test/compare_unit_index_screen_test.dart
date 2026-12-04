// مقارنة المنافسين behaviour: server-resolved defaults (chain, latest complete month), every
// filter reaching the query, «سعر السلسلة» fallback and «الفرع فقط», KPIs, per-category
// tables, SKU sheet pin/exclude, offers, data quality overrides, error state, stale
// responses, Arabic-only copy and the compare-* semantics ids.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/core/data/app_cache.dart';
import 'package:tashil_web/core/design/components/tashil_data_table.dart';
import 'package:tashil_web/core/network/api_client.dart';
import 'package:tashil_web/core/network/backend_http.dart';
import 'package:tashil_web/core/testing/test_semantics.dart';
import 'package:tashil_web/core/theme/app_theme.dart';
import 'package:tashil_web/core/utils/excel_export_service.dart';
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

  testWidgets('SKU sheet lists candidates and saves pin / exclude for the scope chain', (tester) async {
    final repo = await _pump(tester);
    await _tap(tester, find.text('فيبا جل 4 كجم').first);
    expect(repo.skuCalls, ['111']);
    expect(find.byKey(const ValueKey('compare_sku_sheet_111')), findsOneWidget);
    expect(find.text('بريل جل 4 كجم'), findsOneWidget);
    expect(find.text('الحجم خارج النطاق'), findsOneWidget);
    expect(find.text('المنافس الأول (بريل)'), findsOneWidget);
    expect(find.text('سبتمبر 2026'), findsOneWidget);

    await _tap(tester, find.byKey(const ValueKey('compare_peer_exclude_901')));
    expect(repo.choices, isEmpty, reason: 'nothing is written before the owner confirms');
    await _tap(tester, find.byKey(const ValueKey('compare_peer_confirm')));
    expect(repo.choices.single.kind, 'exclude');
    expect(repo.choices.single.chain, 'fathalla');
    expect(repo.choices.single.ownBarcode, '111');
    expect(find.text('مستبعد'), findsOneWidget);

    await _tap(tester, find.byKey(const ValueKey('compare_peer_unexclude_901')));
    await _tap(tester, find.byKey(const ValueKey('compare_peer_confirm')));
    expect(repo.choices.last.kind, isNull);

    await _tap(tester, find.byKey(const ValueKey('compare_peer_pin_902')));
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
    expect(find.byKey(const ValueKey('compare_peer_exclude_901')), findsNothing);
    expect(find.byKey(const ValueKey('compare_peer_pin_902')), findsNothing);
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

  group('SKU sheet competitors', () {
    Future<FakeUnitIndexRepository> open(WidgetTester tester) async {
      final repo = FakeUnitIndexRepository()..detailBuild = (bc) => compareManyBrandsDetailJson(barcode: bc);
      await _pump(tester, repo: repo);
      await _tap(tester, find.text('فيبا جل 4 كجم').first);
      expect(find.byKey(const ValueKey('compare_sku_sheet_111')), findsOneWidget);
      return repo;
    }

    double top(WidgetTester tester, String key) => tester.getTopLeft(find.byKey(ValueKey(key))).dy;

    testWidgets('groups by brand: leader brand first, then by volume, cheapest SKU first inside', (tester) async {
      await open(tester);
      final order = ['ريفولي', 'دوش', 'بريل', 'فيري', 'لوكس'];
      for (var i = 1; i < order.length; i++) {
        expect(top(tester, 'compare_brand_${order[i]}'), greaterThan(top(tester, 'compare_brand_${order[i - 1]}')),
            reason: '${order[i]} comes after ${order[i - 1]}');
      }
      expect(find.byKey(const ValueKey('compare_peer_r1')), findsOneWidget, reason: 'the leader\'s SKUs are in the list');
      expect(top(tester, 'compare_peer_d2'), lessThan(top(tester, 'compare_peer_d1')), reason: '20 EGP/L before 30 EGP/L');
      final header = find.byKey(const ValueKey('compare_brand_دوش'));
      expect(find.descendant(of: header, matching: find.text('2 منتج · متوسط 26.67 ج.م/لتر')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('compare_brand_ريفولي')), matching: find.text('المنافس الأول')),
          findsOneWidget);
    });

    testWidgets('only the top 5 brands show until «عرض الكل»', (tester) async {
      await open(tester);
      expect(find.byKey(const ValueKey('compare_brand_ديتول')), findsNothing);
      expect(find.byKey(const ValueKey('compare_brand_سانيتا')), findsNothing);
      await _tap(tester, find.byKey(const ValueKey('compare_brands_show_all')));
      expect(find.byKey(const ValueKey('compare_brand_ديتول')), findsOneWidget);
      expect(find.byKey(const ValueKey('compare_brand_سانيتا')), findsOneWidget);
      await _tap(tester, find.byKey(const ValueKey('compare_brands_show_less')));
      expect(find.byKey(const ValueKey('compare_brand_سانيتا')), findsNothing);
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
      expect(find.byKey(const ValueKey('compare_peer_d1')), findsOneWidget);
      expect(find.byKey(const ValueKey('compare_peer_b1')), findsNothing);

      await tester.enterText(field, 'مفيش حاجة كده');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('compare_peer_search_empty')), findsOneWidget);
    });

    testWidgets('summary says SKUs and brands; help line explains pin and exclude', (tester) async {
      await open(tester);
      expect(find.text('273 منتج من 7 ماركة · سعر السلسلة'), findsOneWidget);
      final help = tester.widget<Text>(find.byKey(const ValueKey('compare_peer_help'))).data!;
      expect(help, contains('«ثبّت»'));
      expect(help, contains('«استبعد»'));
      expect(help, contains('كل اللي بيستخدموا الصفحة'));
    });

    testWidgets('pin and exclude ask first, say it applies to everyone, and cancel writes nothing', (tester) async {
      final repo = await open(tester);
      await _tap(tester, find.byKey(const ValueKey('compare_peer_pin_d1')));
      expect(find.textContaining('لكل اللي بيستخدموا الصفحة دي'), findsOneWidget);
      await tester.tap(find.text('إلغاء').last);
      await tester.pumpAndSettle();
      expect(repo.choices, isEmpty);
      expect(find.byKey(const ValueKey('compare_sku_sheet_111')), findsOneWidget, reason: 'cancel leaves the sheet open');

      await _tap(tester, find.byKey(const ValueKey('compare_peer_exclude_d1')));
      await _tap(tester, find.byKey(const ValueKey('compare_peer_confirm')));
      expect(repo.choices.single.kind, 'exclude');
      expect(repo.choices.single.competitorBarcode, 'd1');
    });
  });

  group('SKU sheet lifetime', () {
    const sheet = ValueKey('compare_sku_sheet_111');

    Future<FakeUnitIndexRepository> open(WidgetTester tester) async {
      final repo = await _pump(tester);
      await _tap(tester, find.text('فيبا جل 4 كجم').first);
      expect(find.byKey(sheet), findsOneWidget);
      return repo;
    }

    testWidgets('stays open across a data refresh, a rebuild and idle time', (tester) async {
      final repo = await open(tester);
      final callsBefore = repo.calls.length;

      BackendHttp.dataRevision.value++;
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(repo.calls.length, greaterThan(callsBefore), reason: 'the page refreshed silently behind the sheet');
      expect(find.byKey(sheet), findsOneWidget);

      await tester.pumpWidget(_app(_owner(), repo));
      await tester.pump(const Duration(seconds: 1));
      expect(find.byKey(sheet), findsOneWidget, reason: 'a rebuild of the page must not pop the sheet');

      await tester.pump(const Duration(seconds: 30));
      expect(find.byKey(sheet), findsOneWidget);
    });

    testWidgets('ignores a browser history step (back button or trackpad swipe)', (tester) async {
      await open(tester);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byKey(sheet), findsOneWidget);
    });

    testWidgets('closes from the close button, the scrim and Escape', (tester) async {
      await open(tester);
      await tester.tap(find.byTooltip('إغلاق'));
      await tester.pumpAndSettle();
      expect(find.byKey(sheet), findsNothing);

      await _tap(tester, find.text('فيبا جل 4 كجم').first);
      expect(find.byKey(sheet), findsOneWidget);
      await tester.tapAt(const Offset(2300, 300));
      await tester.pumpAndSettle();
      expect(find.byKey(sheet), findsNothing);

      await _tap(tester, find.text('فيبا جل 4 كجم').first);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byKey(sheet), findsNothing);
    });
  });
}
