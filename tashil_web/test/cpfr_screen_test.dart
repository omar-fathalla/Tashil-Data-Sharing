// CPFR page behaviour: latest-period default, months with data only, one section switcher,
// role scope (locked chain / region, hidden financials), estimated tags and banners, instant
// Arabic-folded PO search, sorting, «ظاهر X من N» paging, side sheets, per-section CSV export
// with a formula guard, error / no-data states, stale-response guard and tenant reset.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/core/data/app_cache.dart';
import 'package:tashil_web/core/design/components/tashil_data_table.dart';
import 'package:tashil_web/core/design/components/tashil_states.dart';
import 'package:tashil_web/core/network/api_client.dart';
import 'package:tashil_web/core/theme/app_theme.dart';
import 'package:tashil_web/core/utils/excel_export_service.dart';
import 'package:tashil_web/core/utils/export_columns.dart';
import 'package:tashil_web/features/cpfr_replenishment/presentation/screens/cpfr_dashboard_screen.dart';

import 'support/cpfr_fixtures.dart';

Widget _app(ApiClient api, FakeCpfrRepository repo, {VoidCallback? onOpenUpload}) => MaterialApp(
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
          body: CPFRDashboardScreen(
            apiClient: api,
            repository: repo,
            onOpenUpload: onOpenUpload,
            now: () => DateTime(2026, 12, 3),
          ),
        ),
      ),
    );

Future<FakeCpfrRepository> _pump(
  WidgetTester tester, {
  FakeCpfrRepository? repo,
  ApiClient? api,
  Size size = const Size(2400, 4000),
  VoidCallback? onOpenUpload,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final r = repo ?? FakeCpfrRepository();
  await tester.pumpWidget(_app(api ?? ApiClient(), r, onOpenUpload: onOpenUpload));
  await tester.pumpAndSettle();
  return r;
}

ApiClient _as(String role, {String? chain, String? region}) => ApiClient()
  ..currentUser = TenantUserModel(
    userId: 'u-$role',
    tenantId: 'tenant-adeco',
    email: '$role@x.com',
    fullName: 'مستخدم',
    role: role,
    assignedChain: chain,
    assignedRegion: region,
  );

Finder _in(String group, Finder f) => find.descendant(of: find.byKey(ValueKey(group)), matching: f);
Finder _chip(String group, Object value) => _in(group, find.byKey(ValueKey('tashil_chip_$value')));
Finder _segment(String group, Object value) => _in(group, find.byKey(ValueKey('tashil_segment_$value')));

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _section(WidgetTester tester, CpfrSection s) => _tap(tester, _segment('cpfr_sections', s));

DataTable _table(WidgetTester tester, String key) =>
    tester.widget<DataTable>(find.descendant(of: find.byKey(ValueKey(key)), matching: find.byType(DataTable)));

List<String> _rowKeys(WidgetTester tester, String table) =>
    [for (final r in _table(tester, table).rows) (r.key! as ValueKey<String>).value];

ButtonStyleButton _button(WidgetTester tester, String key) =>
    tester.widget<ButtonStyleButton>(find.byKey(ValueKey(key)));

String _text(WidgetTester tester, String key) => (tester.widget(find.byKey(ValueKey(key))) as Text).data!;

List<List<String>> _csv() => ExcelExportService.lastDownloadedContent!
    .substring(1)
    .trim()
    .split('\n')
    .map((l) => RegExp(r'"((?:[^"]|"")*)"').allMatches(l).map((m) => m.group(1)!.replaceAll('""', '"')).toList())
    .toList();

Map<String, dynamic> _manyItems(int n) => cpfrPayloadJson(items: [
      for (var i = 0; i < n; i++) cpfrItemJson(code: 'S${i.toString().padLeft(3, '0')}', name: 'صنف $i', po: i),
    ]);

void main() {
  setUp(() {
    AppCache.clear();
    ExcelExportService.resetDownloadHistory();
  });

  testWidgets('opens on the latest year and month; month chips list only months with data', (tester) async {
    final repo = await _pump(tester);
    expect(repo.queries.first.year, isNull);
    expect(repo.queries.first.month, isNull, reason: 'null = latest month, resolved by the server');
    expect(tester.widget<FilterChip>(_chip('cpfr_filter_month', 5)).selected, isTrue);
    expect(_chip('cpfr_filter_month', 6), findsNothing);
    expect(_chip('cpfr_filter_month', 0), findsOneWidget, reason: 'whole-year option');
    expect(_button(tester, 'cpfr_clear_filters').onPressed, isNull, reason: 'defaults are not filters');
    expect(find.byKey(const ValueKey('cpfr_section_reconciliation')), findsOneWidget);
  });

  testWidgets('every section follows the selected period; a new year resets to its latest month', (tester) async {
    final repo = await _pump(tester);
    await _tap(tester, _chip('cpfr_filter_month', 3));
    expect(repo.queries.last.year, 2026);
    expect(repo.queries.last.month, 3);
    expect(_button(tester, 'cpfr_clear_filters').onPressed, isNotNull);
    await _tap(tester, _segment('cpfr_filter_year', 2025));
    expect(repo.queries.last.year, 2025);
    expect(repo.queries.last.month, isNull);
    await _tap(tester, find.byKey(const ValueKey('cpfr_clear_filters')));
    expect(repo.queries.last.year, isNull);
    expect(repo.queries.last.month, isNull);
  });

  testWidgets('chain, sector and region filters come from the API and reach the query', (tester) async {
    final repo = await _pump(tester);
    expect(find.descendant(of: find.byKey(const ValueKey('cpfr_filter_chain')), matching: find.text('أسواق فتح الله')),
        findsOneWidget,
        reason: 'Latin part of the chain label dropped');
    await _tap(tester, _chip('cpfr_filter_chain', 'fathalla'));
    expect(repo.queries.last.chain, 'fathalla');
    await _tap(tester, _chip('cpfr_filter_sector', 'CC'));
    expect(repo.queries.last.sector, 'CC');
    await _tap(tester, _chip('cpfr_filter_region', 'BRG'));
    expect(repo.queries.last.region, 'BRG');
  });

  testWidgets('KPIs show «—» for undefined values and «تقديري» for estimates', (tester) async {
    await _pump(tester);
    expect(_text(tester, 'cpfr_kpi_yoy_value'), '—');
    expect(_text(tester, 'cpfr_kpi_sell_through_value'), '62.5%');
    expect(find.byKey(const ValueKey('cpfr_kpi_sell_in_estimated')), findsOneWidget);
    expect(find.byKey(const ValueKey('cpfr_estimate_banner')), findsOneWidget);
    expect(find.byKey(const ValueKey('cpfr_pending_banner')), findsOneWidget);
    final may = _table(tester, 'cpfr_monthly_table').rows.last;
    expect(may.key, const ValueKey('cpfr_month_2026_5'));
    expect(may.selected, isTrue, reason: 'the selected month is highlighted');
  });

  testWidgets('PO search is instant, folds Arabic spelling and searches code, brand and rep', (tester) async {
    final repo = await _pump(tester);
    await _section(tester, CpfrSection.stock);
    final calls = repo.queries.length;
    expect(_rowKeys(tester, 'cpfr_po_table'), hasLength(3));
    await tester.enterText(find.descendant(of: find.byKey(const ValueKey('cpfr_po_search')), matching: find.byType(TextField)), 'اسفنجه');
    await tester.pump();
    expect(_rowKeys(tester, 'cpfr_po_table'), ['cpfr_po_FG002_BRG']);
    expect(find.textContaining('ظاهر 1 من 1'), findsOneWidget);
    await tester.enterText(find.descendant(of: find.byKey(const ValueKey('cpfr_po_search')), matching: find.byType(TextField)), 'fg003');
    await tester.pump();
    expect(_rowKeys(tester, 'cpfr_po_table'), ['cpfr_po_FG003_LXR']);
    await tester.enterText(find.descendant(of: find.byKey(const ValueKey('cpfr_po_search')), matching: find.byType(TextField)), 'أحمد');
    await tester.pump();
    expect(_rowKeys(tester, 'cpfr_po_table'), ['cpfr_po_FG002_BRG']);
    await tester.enterText(find.descendant(of: find.byKey(const ValueKey('cpfr_po_search')), matching: find.byType(TextField)), 'xyz');
    await tester.pump();
    expect(find.byKey(const ValueKey('cpfr_po_search_empty')), findsOneWidget);
    expect(repo.queries.length, calls, reason: 'search never refetches');
  });

  testWidgets('status, lead time and safety stock go to the API; counts do not depend on the status', (tester) async {
    final repo = await _pump(tester);
    await _section(tester, CpfrSection.stock);
    expect(find.text('نفاد ونفاد قريب (1)'), findsOneWidget);
    await _tap(tester, _chip('cpfr_filter_status', 'overstock'));
    expect(repo.queries.last.stockStatus, 'overstock');
    expect(find.text('الكل (3)'), findsOneWidget);
    await _tap(tester, _segment('cpfr_filter_lead', 7));
    expect(repo.queries.last.leadTimeDays, 7);
    await _tap(tester, _segment('cpfr_filter_safety', 3));
    expect(repo.queries.last.safetyStockDays, 3);
    expect(_text(tester, 'cpfr_kpi_urgent_value'), '1');
    expect(_text(tester, 'cpfr_kpi_urgent_note'), contains('من 3 صنف'));
  });

  testWidgets('PO columns sort and the row count reads «ظاهر X من N» with show more', (tester) async {
    await _pump(tester, repo: FakeCpfrRepository(respond: (_) => _manyItems(60)));
    await _section(tester, CpfrSection.stock);
    expect(_rowKeys(tester, 'cpfr_po_table'), hasLength(cpfrPageSize));
    expect(find.textContaining('ظاهر 50 من 60'), findsOneWidget);
    await _tap(tester, find.byKey(const ValueKey('po_more')));
    expect(_rowKeys(tester, 'cpfr_po_table'), hasLength(60));
    await _tap(tester, find.descendant(of: find.byKey(const ValueKey('cpfr_po_table')), matching: find.text('أمر الشراء (كرتونة)')));
    expect(_rowKeys(tester, 'cpfr_po_table').first, 'cpfr_po_S000_ALX');
    await _tap(tester, find.descendant(of: find.byKey(const ValueKey('cpfr_po_table')), matching: find.text('أمر الشراء (كرتونة)')));
    expect(_rowKeys(tester, 'cpfr_po_table').first, 'cpfr_po_S059_ALX');
  });

  testWidgets('tapping a row opens its side sheet', (tester) async {
    await _pump(tester);
    await _section(tester, CpfrSection.stock);
    await _tap(tester, find.descendant(of: find.byKey(const ValueKey('cpfr_po_table')), matching: find.text('إسفنجة مطبخ')));
    expect(find.byKey(const ValueKey('cpfr_item_details_FG002_BRG')), findsOneWidget);
    expect(find.byKey(const ValueKey('cpfr_item_details_reason')), findsOneWidget);
    Navigator.of(tester.element(find.byKey(const ValueKey('cpfr_item_details_FG002_BRG')))).pop();
    await tester.pumpAndSettle();
    await _section(tester, CpfrSection.reconciliation);
    await _tap(tester, find.descendant(of: find.byKey(const ValueKey('cpfr_monthly_table')), matching: find.text('مارس')));
    expect(find.byKey(const ValueKey('cpfr_month_details_3')), findsOneWidget);
  });

  testWidgets('export writes exactly the active section with Arabic headers and a dated name', (tester) async {
    await _pump(tester);
    await _tap(tester, find.byKey(const ValueKey('cpfr_export')));
    expect(ExcelExportService.lastDownloadedFilename, 'cpfr_التوريد_والكاشير_2026_05_2026-12-03.csv');
    var rows = _csv();
    expect(rows.first, ExportColumns.cpfrMonthly);
    expect(rows, hasLength(6));

    await _section(tester, CpfrSection.stock);
    await tester.enterText(find.descendant(of: find.byKey(const ValueKey('cpfr_po_search')), matching: find.byType(TextField)), 'فيبا');
    await tester.pump();
    await _tap(tester, find.byKey(const ValueKey('cpfr_export')));
    expect(ExcelExportService.lastDownloadedFilename, 'cpfr_أمر_الشراء_2026_05_2026-12-03.csv');
    rows = _csv();
    expect(rows.first, ExportColumns.cpfrReplenishment);
    expect(rows.skip(1).map((r) => r.first), ['FG001'], reason: 'only rows matching the search');

    await _section(tester, CpfrSection.breakdown);
    await _tap(tester, _segment('cpfr_breakdown_switch', CpfrBreakdown.returns));
    await _tap(tester, find.byKey(const ValueKey('cpfr_export')));
    rows = _csv();
    expect(rows.first, ExportColumns.cpfrReturns);
    expect(rows[1].first, "'=HYPERLINK(\"x\")", reason: 'formula guard');
  });

  testWidgets('export is disabled when the active table is empty', (tester) async {
    await _pump(tester, repo: FakeCpfrRepository(respond: (_) => cpfrPayloadJson(items: const [])));
    expect(_button(tester, 'cpfr_export').onPressed, isNotNull);
    await _section(tester, CpfrSection.stock);
    expect(_button(tester, 'cpfr_export').onPressed, isNull);
    expect(find.byKey(const ValueKey('cpfr_po_empty')), findsOneWidget);
  });

  testWidgets('a failed load shows the error state with retry, never fabricated numbers', (tester) async {
    final repo = await _pump(tester, repo: FakeCpfrRepository(error: Exception('boom')));
    expect(find.byKey(const ValueKey('cpfr_error')), findsOneWidget);
    expect(find.byType(TashilErrorState), findsOneWidget);
    expect(find.byKey(const ValueKey('cpfr_kpi_sell_in')), findsNothing);
    expect(_button(tester, 'cpfr_export').onPressed, isNull);
    repo.error = null;
    await _tap(tester, find.text('إعادة المحاولة'));
    expect(repo.forceRefreshes, 1);
    expect(find.byKey(const ValueKey('cpfr_kpi_sell_in')), findsOneWidget);
  });

  testWidgets('no uploaded data points to the Upload page; the source line links there too', (tester) async {
    var opened = 0;
    await _pump(
      tester,
      repo: FakeCpfrRepository(respond: (_) => cpfrPayloadJson(dataReady: false)),
      onOpenUpload: () => opened++,
    );
    expect(find.byKey(const ValueKey('cpfr_no_data')), findsOneWidget);
    await _tap(tester, find.byKey(const ValueKey('cpfr_no_data_upload')));
    await _tap(tester, find.byKey(const ValueKey('cpfr_open_upload')));
    expect(opened, 2);
    expect(find.textContaining('cpfr_fixture.xlsx'), findsOneWidget);
  });

  testWidgets('Chain KAM sees the chain locked; non-financial roles lose cost, margin and reps', (tester) async {
    final repo = await _pump(
      tester,
      api: _as('chain_kam', chain: 'fathalla'),
      repo: FakeCpfrRepository(respond: (_) => cpfrPayloadJson(chainLocked: true, showFinancials: false)),
    );
    expect(find.byKey(const ValueKey('cpfr_filter_chain')), findsNothing);
    expect(find.byKey(const ValueKey('cpfr_filter_chain_locked')), findsOneWidget);
    expect(repo.queries.every((q) => q.chain == null), isTrue, reason: 'the backend pins the chain');
    expect(find.byKey(const ValueKey('cpfr_kpi_margin')), findsNothing);
    expect(find.byKey(const ValueKey('cpfr_financials_hidden_banner')), findsOneWidget);
    expect(find.byKey(const ValueKey('cpfr_missing_cost_banner')), findsNothing);
    await _section(tester, CpfrSection.breakdown);
    expect(_segment('cpfr_breakdown_switch', CpfrBreakdown.reps), findsNothing);
  });

  testWidgets('Field supervisor sees the region locked', (tester) async {
    final repo = await _pump(
      tester,
      api: _as('field_supervisor', region: 'ALX'),
      repo: FakeCpfrRepository(respond: (_) => cpfrPayloadJson(regionLocked: true, showFinancials: false)),
    );
    expect(find.byKey(const ValueKey('cpfr_filter_region')), findsNothing);
    expect(find.byKey(const ValueKey('cpfr_filter_region_locked')), findsOneWidget);
    expect(repo.queries.every((q) => q.region == null), isTrue);
  });

  testWidgets('admins see margin, missing-cost items and reps', (tester) async {
    await _pump(tester, api: _as('admin'));
    expect(find.byKey(const ValueKey('cpfr_kpi_margin')), findsOneWidget);
    await _tap(tester, find.text('عرض الأصناف'));
    expect(find.byKey(const ValueKey('cpfr_missing_cost_details')), findsOneWidget);
    Navigator.of(tester.element(find.byKey(const ValueKey('cpfr_missing_cost_details')))).pop();
    await tester.pumpAndSettle();
    await _section(tester, CpfrSection.breakdown);
    await _tap(tester, _segment('cpfr_breakdown_switch', CpfrBreakdown.reps));
    expect(find.text(kCpfrLongRep), findsOneWidget);
  });

  testWidgets('filter changes keep the page and show skeletons; an older response is ignored', (tester) async {
    final repo = await _pump(tester);
    final slow = Completer<void>();
    repo.gate = slow;
    await tester.ensureVisible(_chip('cpfr_filter_month', 2));
    await tester.tap(_chip('cpfr_filter_month', 2));
    await tester.pump();
    expect(tester.widget<TashilDataTable>(find.byKey(const ValueKey('cpfr_monthly_table'))).isLoading, isTrue);
    expect(find.byKey(const ValueKey('cpfr_filters')), findsOneWidget, reason: 'no full-page spinner');
    expect(find.byKey(const ValueKey('cpfr_section_reconciliation')), findsOneWidget);
    await tester.tap(_chip('cpfr_filter_month', 4));
    await tester.pumpAndSettle();
    slow.complete();
    await tester.pumpAndSettle();
    expect(repo.queries.last.month, 4);
    expect(tester.widget<FilterChip>(_chip('cpfr_filter_month', 4)).selected, isTrue,
        reason: 'the late February response did not win');
  });

  testWidgets('switching tenant resets filters and the period', (tester) async {
    final api = ApiClient();
    final repo = await _pump(tester, api: api);
    await _tap(tester, _chip('cpfr_filter_month', 2));
    await _tap(tester, _chip('cpfr_filter_chain', 'fathalla'));
    api.tenantId = 'tenant-other-${api.tenantId}';
    await tester.pumpWidget(_app(api, repo));
    await tester.pumpAndSettle();
    final q = repo.queries.last;
    expect([q.year, q.month, q.chain, q.stockStatus], [null, null, null, null]);
  });

  testWidgets('360dp, 1024dp and 1280dp render every section without overflow', (tester) async {
    for (final size in const [Size(360, 9000), Size(1024, 6000), Size(1280, 6000)]) {
      await _pump(tester, size: size);
      for (final s in CpfrSection.values) {
        await _section(tester, s);
        expect(tester.takeException(), isNull, reason: '$s at ${size.width}');
      }
    }
  });
}
