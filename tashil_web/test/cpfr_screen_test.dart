// CPFR page behaviour: latest-period default, months with data only, one section switcher,
// role scope (locked chain / region, hidden financials), estimated tags and banners, instant
// Arabic-folded PO search, sorting, «ظاهر X من N» paging, side sheets, per-section CSV export
// with a formula guard, error / no-data states, stale-response guard and tenant reset.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tashil_web/core/data/app_cache.dart';
import 'package:tashil_web/core/design/components/tashil_data_table.dart';
import 'package:tashil_web/core/design/components/tashil_states.dart';
import 'package:tashil_web/core/network/api_client.dart';
import 'package:tashil_web/core/theme/app_theme.dart';
import 'package:tashil_web/core/utils/excel_export_service.dart';
import 'package:tashil_web/core/utils/export_columns.dart';
import 'package:tashil_web/features/cpfr_replenishment/data/cpfr_repository.dart';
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

/// The visible text of a KPI value (plain or money text).
String _kpiText(WidgetTester tester, String key) {
  final f = find.byKey(ValueKey(key));
  final w = tester.widget(f);
  if (w is Text) return w.data ?? w.textSpan!.toPlainText();
  return tester.widgetList<Text>(find.descendant(of: f, matching: find.byType(Text))).map((t) => t.data ?? t.textSpan!.toPlainText()).join();
}

Finder _searchBox() => find.descendant(of: find.byKey(const ValueKey('cpfr_po_search')), matching: find.byType(TextField));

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

  testWidgets('a filter change keeps the page under a progress bar and sends one request per burst of taps',
      (tester) async {
    final repo = await _pump(tester);
    final before = repo.queries.length;
    final rows = _rowKeys(tester, 'cpfr_monthly_table');
    final sellIn = _kpiText(tester, 'cpfr_kpi_sell_in_value');
    await tester.ensureVisible(_chip('cpfr_filter_month', 2));
    await tester.tap(_chip('cpfr_filter_month', 2));
    await tester.pump();
    expect(tester.widget<FilterChip>(_chip('cpfr_filter_month', 2)).selected, isTrue, reason: 'the chip reacts at once');
    expect(find.byKey(const ValueKey('cpfr_refreshing')), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.byType(TashilSkeleton), findsNothing, reason: 'no skeletons once data is on screen');
    expect(tester.widget<TashilDataTable>(find.byKey(const ValueKey('cpfr_monthly_table'))).isLoading, isFalse);
    expect(_rowKeys(tester, 'cpfr_monthly_table'), rows, reason: 'the previous rows stay visible');
    expect(_kpiText(tester, 'cpfr_kpi_sell_in_value'), sellIn);
    await tester.tap(_chip('cpfr_filter_month', 3));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(_chip('cpfr_filter_month', 4));
    await tester.pump(const Duration(milliseconds: 100));
    expect(repo.queries.length, before, reason: 'nothing is sent while the user is still tapping');
    await tester.pump(cpfrFilterDebounce);
    expect(repo.queries.length, before + 1);
    expect(repo.queries.last.month, 4);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('cpfr_refreshing')), findsNothing);
  });

  testWidgets('an older response never overwrites a newer filter', (tester) async {
    final repo = await _pump(tester);
    final slow = Completer<void>();
    repo.gate = slow;
    await tester.ensureVisible(_chip('cpfr_filter_month', 2));
    await tester.tap(_chip('cpfr_filter_month', 2));
    await tester.pump(cpfrFilterDebounce);
    expect(repo.queries.last.month, 2);
    await tester.tap(_chip('cpfr_filter_month', 4));
    await tester.pump(cpfrFilterDebounce);
    await tester.pump();
    expect(repo.queries.last.month, 4);
    slow.complete();
    await tester.pumpAndSettle();
    expect(tester.widget<FilterChip>(_chip('cpfr_filter_month', 4)).selected, isTrue,
        reason: 'the late February response did not win');
  });

  testWidgets('each section loads only its own lists; the cards stay while a section table loads', (tester) async {
    final repo = await _pump(tester);
    expect(repo.queries.last.section, 'reconciliation');
    final slow = Completer<void>();
    repo.gate = slow;
    await tester.ensureVisible(_segment('cpfr_sections', CpfrSection.stock));
    await tester.tap(_segment('cpfr_sections', CpfrSection.stock));
    await tester.pump();
    expect(repo.queries.last.section, 'stock');
    expect(tester.widget<TashilDataTable>(find.byKey(const ValueKey('cpfr_po_table'))).isLoading, isTrue,
        reason: 'PO rows are not loaded yet');
    expect(_text(tester, 'cpfr_kpi_urgent_value'), '1', reason: 'the stock cards come with every response');
    slow.complete();
    await tester.pumpAndSettle();
    expect(_rowKeys(tester, 'cpfr_po_table'), hasLength(3));
    final n = repo.queries.length;
    await _section(tester, CpfrSection.reconciliation);
    expect(repo.queries.length, n, reason: 'the reconciliation section needs nothing more');
    await _tap(tester, _chip('cpfr_filter_chain', 'fathalla'));
    expect(repo.queries.last.section, 'reconciliation');
    expect(repo.queries.last.chain, 'fathalla');
  });

  testWidgets('chain banners and the per-chain table say where the supply is recorded', (tester) async {
    Map<String, dynamic> respond(CpfrQuery q) => cpfrPayloadJson(
          chain: q.chain ?? '',
          section: q.section,
          chainBreakdown: [
            cpfrChainJson('fathalla', 'أسواق فتح الله (Fathalla Market)',
                sellIn: 500000, share: 100, sellOut: 400000, matched: 4, st: 62.5, selected: q.chain == 'fathalla'),
            cpfrChainJson('beet-elgomla', 'بيت الجملة', share: 0, sellOut: 90000, selected: q.chain == 'beet-elgomla'),
          ],
          unmatchedSellOut: q.chain == null ? 90000 : null,
          unmatchedChains: const ['بيت الجملة'],
        );
    await _pump(tester, repo: FakeCpfrRepository(respond: respond));
    expect(find.byKey(const ValueKey('cpfr_unmatched_sell_out_banner')), findsOneWidget);
    expect(_rowKeys(tester, 'cpfr_chains_table'), ['cpfr_chain_fathalla', 'cpfr_chain_beet-elgomla']);

    await _tap(tester, _chip('cpfr_filter_chain', 'fathalla'));
    expect(find.byKey(const ValueKey('cpfr_chain_all_supply_banner')), findsOneWidget);
    expect(find.textContaining('كل التوريد في الفترة دي متسجل على أسواق فتح الله'), findsOneWidget);
    expect(find.byKey(const ValueKey('cpfr_unmatched_sell_out_banner')), findsNothing);
    expect(_table(tester, 'cpfr_chains_table').rows.first.selected, isTrue);

    await _tap(tester, _chip('cpfr_filter_chain', 'beet-elgomla'));
    expect(find.byKey(const ValueKey('cpfr_chain_all_supply_banner')), findsNothing);
    expect(find.byKey(const ValueKey('cpfr_chain_no_supply_banner')), findsOneWidget);
    expect(find.textContaining('أسواق فتح الله (100.0%)'), findsOneWidget);

    await _tap(tester, find.descendant(of: find.byKey(const ValueKey('cpfr_chains_table')), matching: find.text('بيت الجملة')));
    expect(find.byKey(const ValueKey('cpfr_chain_details_beet-elgomla')), findsOneWidget);
  });

  testWidgets('«مسح الفلاتر» resets every filter, the search and the sort', (tester) async {
    final repo = await _pump(tester);
    await _tap(tester, _chip('cpfr_filter_month', 3));
    await _tap(tester, _chip('cpfr_filter_chain', 'fathalla'));
    await _tap(tester, _chip('cpfr_filter_sector', 'CC'));
    await _tap(tester, _chip('cpfr_filter_region', 'BRG'));
    await _section(tester, CpfrSection.stock);
    await _tap(tester, _chip('cpfr_filter_status', 'overstock'));
    await _tap(tester, _segment('cpfr_filter_lead', 7));
    await _tap(tester, _segment('cpfr_filter_safety', 3));
    await tester.enterText(_searchBox(), 'فيبا');
    await tester.pump();
    await _tap(tester, find.descendant(of: find.byKey(const ValueKey('cpfr_po_table')), matching: find.text('الرصيد (كرتونة)')));
    expect(_table(tester, 'cpfr_po_table').sortColumnIndex, isNotNull);

    await _tap(tester, find.byKey(const ValueKey('cpfr_clear_filters')));
    final q = repo.queries.last;
    expect([q.year, q.month, q.chain, q.sector, q.region, q.stockStatus, q.leadTimeDays, q.safetyStockDays],
        [null, null, null, null, null, null, 4, 7]);
    expect(find.byKey(const ValueKey('cpfr_section_reconciliation')), findsOneWidget, reason: 'section is reset too');
    expect(_button(tester, 'cpfr_clear_filters').onPressed, isNull);
    await _section(tester, CpfrSection.stock);
    expect(tester.widget<TextField>(_searchBox()).controller!.text, isEmpty);
    expect(_table(tester, 'cpfr_po_table').sortColumnIndex, isNull);
    expect(_rowKeys(tester, 'cpfr_po_table'), hasLength(3));
    expect(tester.widget<FilterChip>(_chip('cpfr_filter_chain', '')).selected, isTrue);
    expect(tester.widget<FilterChip>(_chip('cpfr_filter_status', '')).selected, isTrue);
  });

  testWidgets('search: Latin and Arabic-Indic input, the clear button, and export follows the visible rows',
      (tester) async {
    await _pump(tester);
    await _section(tester, CpfrSection.stock);
    await tester.enterText(_searchBox(), 'FEBA');
    await tester.pump();
    expect(_rowKeys(tester, 'cpfr_po_table'), ['cpfr_po_FG001_ALX'], reason: 'Latin brand, any case');
    await tester.enterText(_searchBox(), 'fg٠٠٢');
    await tester.pump();
    expect(_rowKeys(tester, 'cpfr_po_table'), ['cpfr_po_FG002_BRG'], reason: 'Arabic-Indic digits');
    await tester.enterText(_searchBox(), 'مفيش');
    await tester.pump();
    expect(_button(tester, 'cpfr_export').onPressed, isNull, reason: 'nothing visible to export');
    await _tap(tester, find.descendant(of: find.byKey(const ValueKey('cpfr_po_search')), matching: find.byIcon(Icons.close_rounded)));
    expect(_rowKeys(tester, 'cpfr_po_table'), hasLength(3));
    expect(find.textContaining('ظاهر 3 من 3'), findsOneWidget);
    expect(_button(tester, 'cpfr_export').onPressed, isNotNull);
    await _tap(tester, find.byKey(const ValueKey('cpfr_export')));
    expect(_csv().skip(1).map((r) => r.first), ['FG001', 'FG002', 'FG003']);
  });

  testWidgets('the breakdown switch shows each table with its own CSV; region cells show the label of the code',
      (tester) async {
    await _pump(tester, api: _as('admin'));
    await _section(tester, CpfrSection.breakdown);
    expect(_rowKeys(tester, 'cpfr_regions_table'), ['cpfr_region_ALX', 'cpfr_region_BRG', 'cpfr_region_LXR']);
    expect(find.descendant(of: find.byKey(const ValueKey('cpfr_regions_table')), matching: find.text('برج العرب')),
        findsOneWidget);
    await _tap(tester, find.byKey(const ValueKey('cpfr_export')));
    expect(_csv().first, ExportColumns.cpfrRegions);
    expect(_csv(), hasLength(4));
    await _tap(tester, _segment('cpfr_breakdown_switch', CpfrBreakdown.reps));
    expect(find.byKey(const ValueKey('cpfr_reps_table')), findsOneWidget);
    await _tap(tester, find.byKey(const ValueKey('cpfr_export')));
    expect(_csv().first, ExportColumns.cpfrReps);
    await _tap(tester, _segment('cpfr_breakdown_switch', CpfrBreakdown.returns));
    expect(find.byKey(const ValueKey('cpfr_returns_table')), findsOneWidget);
    await _tap(tester, find.byKey(const ValueKey('cpfr_export')));
    expect(_csv().first, ExportColumns.cpfrReturns);
    await _section(tester, CpfrSection.stock);
    expect(find.descendant(of: find.byKey(const ValueKey('cpfr_po_table')), matching: find.text('الأقصر')), findsOneWidget);
  });

  testWidgets('a year without Cashier shows «—» for every Sell-Out figure', (tester) async {
    Map<String, dynamic> respond(CpfrQuery q) {
      final json = cpfrPayloadJson(year: 2025, month: 0, section: q.section, estimated: false);
      (json['summary'] as Map<String, dynamic>)
        ..['sell_out_egp'] = null
        ..['sell_out_cases'] = null
        ..['sell_through_pct'] = null
        ..['closing_stock_cases'] = null
        ..['closing_stock_egp'] = null
        ..['closing_month'] = 0
        ..['chain_margin_egp'] = null
        ..['chain_margin_pct'] = null
        ..['matched_months'] = 0;
      json['monthly_reconciliation'] = [
        for (var m = 1; m <= 12; m++) {...cpfrMonthJson(m, matched: false), 'year': 2025},
      ];
      return json;
    }

    await _pump(tester, repo: FakeCpfrRepository(respond: respond));
    for (final k in ['cpfr_kpi_sell_out_value', 'cpfr_kpi_sell_through_value', 'cpfr_kpi_closing_value', 'cpfr_kpi_margin_value']) {
      expect(_kpiText(tester, k), '—', reason: k);
    }
    expect(find.text('مفيش مبيعات كاشير في الفترة دي'), findsOneWidget);
    final rows = _table(tester, 'cpfr_monthly_table').rows;
    expect(rows, hasLength(12));
    // Cashier, sell-through, closing cases, closing value, margin and growth: «—» on every month.
    expect(find.descendant(of: find.byKey(const ValueKey('cpfr_monthly_table')), matching: find.text('—')),
        findsNWidgets(12 * 6));
  });

  testWidgets('a chain chip reaches the API request (real repository and HTTP client)', (tester) async {
    final seen = <Uri>[];
    final client = MockClient((req) async {
      seen.add(req.url);
      final q = req.url.queryParameters;
      return http.Response(
        jsonEncode(cpfrPayloadJson(chain: q['chain'] ?? '', region: q['region'] ?? '', section: q['sections'])),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    await http.runWithClient(() async {
      tester.view.physicalSize = const Size(2400, 4000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = ApiClient(tenantId: 'tenant-adeco');
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light(),
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(body: CPFRDashboardScreen(apiClient: api)),
        ),
      ));
      await tester.pumpAndSettle();
      expect(seen.last.queryParameters.containsKey('chain'), isFalse, reason: 'all chains = no chain param');
      expect(seen.last.queryParameters['sections'], 'reconciliation');
      await _tap(tester, _chip('cpfr_filter_chain', 'fathalla'));
      expect(seen.last.queryParameters['chain'], 'fathalla');
      await _tap(tester, _chip('cpfr_filter_region', 'BRG'));
      expect(seen.last.queryParameters['chain'], 'fathalla');
      expect(seen.last.queryParameters['region'], 'BRG');
      await _tap(tester, _chip('cpfr_filter_chain', ''));
      expect(seen.last.queryParameters.containsKey('chain'), isFalse);
      expect(seen.last.queryParameters['region'], 'BRG');
    }, () => client);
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

  Map<String, dynamic> repJson(String name, {required double gross, required double returns, required double? rate}) => {
        'sales_rep': name,
        'region_code': 'ALX',
        'region_label': 'الإسكندرية',
        'served_branches_count': 2,
        'actual_value_egp': gross - returns,
        'gross_value_egp': gross,
        'return_value_egp': returns,
        'return_rate_pct': rate,
      };

  Map<String, dynamic> returnItemJson(String name, String key, {required double gross, required double returns, required double? rate}) => {
        'item_name': name,
        'brand': 'فيبا (Feba)',
        'region_code': 'ALX',
        'region_label': 'الإسكندرية',
        'product_key': key,
        'return_value_egp': returns,
        'return_cases': 10.0,
        'gross_value_egp': gross,
        'return_rate_pct': rate,
      };

  testWidgets('a return rate above 100% is capped and one on tiny supply is «—», both with a tooltip', (tester) async {
    Map<String, dynamic> respond(CpfrQuery q) => cpfrPayloadJson(
          section: q.section,
          overallReturnPct: 633.0,
          grossSales: 5000,
          reps: [
            repJson('أحمد سمير', gross: 5000, returns: 31650, rate: 633.0),
            repJson('منى علي', gross: 400, returns: 200, rate: 50.0),
            repJson('كريم حسن', gross: 100000, returns: 9000, rate: 9.0),
            repJson('سلمى أيمن', gross: 0, returns: 500, rate: null),
          ],
          returnItems: [
            returnItemJson('صنف مرتجعه كبير', 'R1', gross: 5000, returns: 31650, rate: 633.0),
            returnItemJson('صنف توريده بسيط', 'R2', gross: 400, returns: 200, rate: 50.0),
            returnItemJson('صنف عادي', 'R3', gross: 100000, returns: 9000, rate: 9.0),
          ],
        );
    await _pump(tester, repo: FakeCpfrRepository(respond: respond), api: _as('admin'));
    await _section(tester, CpfrSection.breakdown);

    expect(_kpiText(tester, 'cpfr_kpi_overall_return_value'), 'أكتر من 100%');
    expect(find.byTooltip(RegExp('المرتجعات \\(31,650 ج.م\\) أكبر من التوريد')), findsNothing,
        reason: 'the KPI tooltip uses the period totals (returns 50,000 / supply 5,000)');
    expect(find.byTooltip(RegExp('أكبر من التوريد \\(5,000 ج.م\\)')), findsOneWidget);
    expect(find.text('633.0%'), findsNothing, reason: 'the raw figure must not be shown');

    await _tap(tester, _segment('cpfr_breakdown_switch', CpfrBreakdown.reps));
    List<String> texts(String row) {
      final table = row.startsWith('cpfr_rep_') ? 'cpfr_reps_table' : 'cpfr_returns_table';
      final r = _table(tester, table).rows.firstWhere((r) => (r.key! as ValueKey<String>).value == row);
      return [
        for (final c in r.cells)
          tester
              .widgetList<Text>(find.descendant(of: find.byWidget(c.child), matching: find.byType(Text)))
              .map((t) => t.data ?? t.textSpan?.toPlainText() ?? '')
              .join(),
      ];
    }
    expect(texts('cpfr_rep_أحمد سمير').last, 'أكتر من 100%');
    expect(texts('cpfr_rep_منى علي').last, '—', reason: 'supply of 400 EGP is too small for a rate');
    expect(texts('cpfr_rep_كريم حسن').last, '9.0%');
    expect(texts('cpfr_rep_سلمى أيمن').last, '—', reason: 'no supply at all');
    expect(find.byTooltip(RegExp('أقل من 1,000 ج.م')), findsOneWidget);
    expect(find.byTooltip('مفيش توريد في الفترة دي، فنسبة المرتجع مش معرّفة'), findsOneWidget);

    await _tap(tester, find.byKey(const ValueKey('cpfr_export')));
    final repsCsv = _csv();
    expect(repsCsv.first, ExportColumns.cpfrReps);
    final rate = {for (final r in repsCsv.skip(1)) r.first: r.last};
    expect(rate['أحمد سمير'], 'أكتر من 100%');
    expect(rate['منى علي'], isEmpty);
    expect(rate['كريم حسن'], '9.0');
    expect(rate['سلمى أيمن'], isEmpty);

    await _tap(tester, _segment('cpfr_breakdown_switch', CpfrBreakdown.returns));
    expect(texts('cpfr_return_R1_ALX').last, 'أكتر من 100%');
    expect(texts('cpfr_return_R2_ALX').last, '—');
    expect(texts('cpfr_return_R3_ALX').last, '9.0%');
    await _tap(tester, find.descendant(of: find.byKey(const ValueKey('cpfr_returns_table')), matching: find.text('صنف مرتجعه كبير')));
    expect(find.byKey(const ValueKey('cpfr_return_details_R1_ALX')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('cpfr_return_details_R1_ALX')), matching: find.text('أكتر من 100%')),
        findsOneWidget);
  });

  testWidgets('picking a chain with data in another year only explains the jump with a banner', (tester) async {
    Map<String, dynamic> respond(CpfrQuery q) {
      if (q.chain == 'beet-elgomla') {
        final requested = q.year;
        return cpfrPayloadJson(
          chain: 'beet-elgomla',
          year: requested == 2026 ? 2026 : 2025,
          month: requested == 2026 ? 0 : 12,
          availableYears: const [2025],
          section: q.section,
        );
      }
      return cpfrPayloadJson(year: q.year ?? 2026, month: q.month ?? 5, section: q.section);
    }

    final repo = await _pump(tester, repo: FakeCpfrRepository(respond: respond));
    expect(find.byKey(const ValueKey('cpfr_chain_year_banner')), findsNothing);
    await _tap(tester, _chip('cpfr_filter_chain', 'beet-elgomla'));
    expect(repo.queries.last.year, isNull, reason: 'fell back to the latest year that has data');
    final banner = find.byKey(const ValueKey('cpfr_chain_year_banner'));
    expect(banner, findsOneWidget);
    expect(find.descendant(of: banner, matching: find.textContaining('بيت الجملة ليها بيانات 2025 بس')), findsOneWidget);
    expect(find.descendant(of: banner, matching: find.textContaining('في 2026')), findsOneWidget);
    expect(tester.widget<ButtonStyleButton>(find.byKey(const ValueKey('cpfr_clear_filters'))).onPressed, isNotNull);

    await _tap(tester, _chip('cpfr_filter_chain', ''));
    expect(find.byKey(const ValueKey('cpfr_chain_year_banner')), findsNothing, reason: 'back on all chains');
    await _tap(tester, _segment('cpfr_filter_year', 2026));
    await _tap(tester, _chip('cpfr_filter_chain', 'beet-elgomla'));
    expect(find.byKey(const ValueKey('cpfr_chain_year_banner')), findsOneWidget);
    await _tap(tester, find.byKey(const ValueKey('cpfr_clear_filters')));
    expect(find.byKey(const ValueKey('cpfr_chain_year_banner')), findsNothing);
  });

  testWidgets('«مسح الفلاتر» also resets the section, the breakdown view and the sort', (tester) async {
    await _pump(tester, api: _as('admin'));
    expect(_button(tester, 'cpfr_clear_filters').onPressed, isNull);
    await _section(tester, CpfrSection.breakdown);
    expect(_button(tester, 'cpfr_clear_filters').onPressed, isNotNull, reason: 'a changed section is a changed view');
    await _tap(tester, _segment('cpfr_breakdown_switch', CpfrBreakdown.returns));
    await _tap(tester, find.descendant(of: find.byKey(const ValueKey('cpfr_returns_table')), matching: find.text('نسبة المرتجع')));
    expect(_table(tester, 'cpfr_returns_table').sortColumnIndex, isNotNull);

    await _tap(tester, find.byKey(const ValueKey('cpfr_clear_filters')));
    expect(find.byKey(const ValueKey('cpfr_section_reconciliation')), findsOneWidget);
    expect(find.byKey(const ValueKey('cpfr_section_breakdown')), findsNothing);
    expect(_button(tester, 'cpfr_clear_filters').onPressed, isNull);
    await _section(tester, CpfrSection.breakdown);
    expect(find.byKey(const ValueKey('cpfr_regions_table')), findsOneWidget, reason: 'breakdown is back on regions');
    await _tap(tester, _segment('cpfr_breakdown_switch', CpfrBreakdown.returns));
    expect(_table(tester, 'cpfr_returns_table').sortColumnIndex, isNull);
  });

  testWidgets('without rep data the reps view explains it instead of listing a fake rep', (tester) async {
    int uploads = 0;
    await _pump(
      tester,
      repo: FakeCpfrRepository(respond: (q) => cpfrPayloadJson(section: q.section, repDataAvailable: false)),
      api: _as('admin'),
      onOpenUpload: () => uploads++,
    );
    await _section(tester, CpfrSection.breakdown);
    await _tap(tester, _segment('cpfr_breakdown_switch', CpfrBreakdown.reps));
    expect(find.byKey(const ValueKey('cpfr_reps_table')), findsNothing);
    final empty = find.byKey(const ValueKey('cpfr_reps_no_data'));
    expect(empty, findsOneWidget);
    expect(find.descendant(of: empty, matching: find.text('مفيش بيانات مندوبين')), findsOneWidget);
    expect(find.textContaining('مفيهاش اسم مندوب'), findsOneWidget);
    expect(_button(tester, 'cpfr_export').onPressed, isNull, reason: 'nothing to export');
    await _tap(tester, find.byKey(const ValueKey('cpfr_reps_no_data_upload')));
    expect(uploads, 1);
  });

  testWidgets('the chain-files team label is never shown as a rep', (tester) async {
    Map<String, dynamic> respond(CpfrQuery q) => cpfrPayloadJson(
          section: q.section,
          items: [cpfrItemJson(code: 'FG001', name: 'صنف', rep: 'فريق مبيعات السلاسل')],
          reps: [repJson('فريق مبيعات السلاسل', gross: 1000000, returns: 0, rate: 0)],
        )..remove('rep_data_available');
    await _pump(tester, repo: FakeCpfrRepository(respond: respond), api: _as('admin'));
    await _section(tester, CpfrSection.breakdown);
    await _tap(tester, _segment('cpfr_breakdown_switch', CpfrBreakdown.reps));
    expect(find.byKey(const ValueKey('cpfr_reps_table')), findsNothing, reason: 'an old payload still lists the team label');
    expect(find.byKey(const ValueKey('cpfr_reps_no_data')), findsOneWidget);
    expect(find.text('فريق مبيعات السلاسل'), findsNothing);
    await _section(tester, CpfrSection.stock);
    await _tap(tester, find.descendant(of: find.byKey(const ValueKey('cpfr_po_table')), matching: find.text('صنف')));
    expect(find.text('المندوب'), findsNothing);
  });

  testWidgets('chains without saved discount terms get a visible default-terms note; saved chains do not',
      (tester) async {
    await _pump(
      tester,
      repo: FakeCpfrRepository(
          respond: (_) => cpfrPayloadJson()..['chains_without_discount_profile'] = ['gomla']),
    );
    final note = find.byKey(const ValueKey('chain_default_terms_note'));
    expect(note, findsOneWidget);
    expect(find.descendant(of: note, matching: find.textContaining('جملة ماركت')), findsOneWidget);
    expect(find.descendant(of: note, matching: find.textContaining('بنستخدم الافتراضي')), findsOneWidget);
  });

  testWidgets('every chain has its own saved terms: no default-terms note', (tester) async {
    await _pump(tester, repo: FakeCpfrRepository(respond: (_) => cpfrPayloadJson()));
    expect(find.byKey(const ValueKey('chain_default_terms_note')), findsNothing);
  });

  testWidgets('roles without financials never see the default-terms note', (tester) async {
    await _pump(
      tester,
      api: _as('chain_kam', chain: 'fathalla'),
      repo: FakeCpfrRepository(
          respond: (_) => cpfrPayloadJson(chainLocked: true, showFinancials: false)
            ..['chains_without_discount_profile'] = ['fathalla']),
    );
    expect(find.byKey(const ValueKey('chain_default_terms_note')), findsNothing);
  });
}
