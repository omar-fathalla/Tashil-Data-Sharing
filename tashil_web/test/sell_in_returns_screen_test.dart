// المرتجعات behaviour: latest-year default, exact branch/product keys, stale filters,
// signed net, «—» for undefined rates, MoM across the year boundary, partial month,
// unallocated banner, pivot toggle/tags/totals, side sheet, CSV export, error/empty states,
// stale-response guard, tenant switch and role scope.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/core/data/app_cache.dart';
import 'package:tashil_web/core/design/components/tashil_banner.dart';
import 'package:tashil_web/core/design/components/tashil_data_table.dart';
import 'package:tashil_web/core/design/components/tashil_money_text.dart';
import 'package:tashil_web/core/design/components/tashil_states.dart';
import 'package:tashil_web/core/design/components/tashil_status_tag.dart';
import 'package:tashil_web/core/network/api_client.dart';
import 'package:tashil_web/core/theme/app_theme.dart';
import 'package:tashil_web/core/utils/excel_export_service.dart';
import 'package:tashil_web/core/utils/export_columns.dart';
import 'package:tashil_web/features/sell_in_returns/presentation/screens/sell_in_returns_screen.dart';

import 'support/returns_fixture.dart';

Widget _app(ApiClient client, ReturnsFixtureRepo repo) => MaterialApp(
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
        child: Scaffold(body: SellInReturnsScreen(apiClient: client, repository: repo)),
      ),
    );

Future<ReturnsFixtureRepo> _pump(
  WidgetTester tester, {
  ReturnsFixtureRepo? repo,
  Size size = const Size(2400, 4000),
  ApiClient? api,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final r = repo ?? ReturnsFixtureRepo();
  await tester.pumpWidget(_app(api ?? ApiClient(), r));
  await tester.pumpAndSettle();
  return r;
}

Finder _in(String group, Finder f) => find.descendant(of: find.byKey(ValueKey(group)), matching: f);

Finder _chip(String group, Object value) => _in(group, find.byKey(ValueKey('tashil_chip_$value')));

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

DataTable _table(WidgetTester tester, String key) =>
    tester.widget<DataTable>(find.descendant(of: find.byKey(ValueKey(key)), matching: find.byType(DataTable)));

/// Branch keys in pivot order (the total row is checked separately).
List<String> _pivotOrder(WidgetTester tester) => [
      for (final r in _table(tester, 'returns_pivot_table').rows)
        if (r.key != const ValueKey('returns_pivot_total'))
          (r.key! as ValueKey<String>).value.replaceFirst('returns_branch_', ''),
    ];

Key? _pivotLastRow(WidgetTester tester) => _table(tester, 'returns_pivot_table').rows.last.key;

String _kpiText(WidgetTester tester, String key) {
  final w = tester.widget(find.byKey(ValueKey(key)));
  if (w is Text) return w.data!;
  if (w is TashilMoneyText) return TashilMoneyText.format(w.amount);
  throw StateError('unexpected $w');
}

ButtonStyleButton _button(WidgetTester tester, String key) =>
    tester.widget<ButtonStyleButton>(find.byKey(ValueKey(key)));

void main() {
  setUp(() {
    AppCache.clear();
    ExcelExportService.resetDownloadHistory();
  });

  testWidgets('Arabic header, playground filters, KPIs and three tables', (tester) async {
    await _pump(tester);
    expect(find.text('المرتجعات'), findsOneWidget);
    for (final label in ['السنة', 'الشهر', 'السلسلة', 'مجموعة الأصناف', 'الفرع', 'الصنف']) {
      expect(find.text(label), findsWidgets, reason: label);
    }
    expect(find.byType(TashilDataTable), findsNWidgets(3));
    expect(find.text('تصدير'), findsOneWidget);
    expect(find.textContaining('Excel'), findsNothing);
    expect(find.textContaining('إكسل'), findsNothing);
    // Arabic-only UI: no Latin letters except the CSV label the owner asked for.
    final latin = RegExp('[A-Za-z]');
    final offenders = [
      for (final t in tester.widgetList<Text>(find.byType(Text)))
        if ((t.data ?? '').replaceAll('CSV', '').contains(latin)) t.data,
    ];
    expect(offenders, isEmpty);
    // Shared branch prefix is display-only.
    expect(find.textContaining(kReturnsFixturePrefix), findsNothing);
    expect(_pivotOrder(tester), ['smouha', 'mansheya', 'kafr']);
  });

  testWidgets('pivot subtitle counts supply accounts («55 حساب توريد»), not branches', (tester) async {
    final repo = ReturnsFixtureRepo(rows: [
      for (var i = 0; i < 55; i++)
        RetRow(
          year: 2026,
          month: 3,
          branch: 'acc$i',
          branchName: 'حساب ${i + 1}',
          gross: 1000.0 + i,
          returns: 10,
          qty: 1,
        ),
    ]);
    await _pump(tester, repo: repo);
    final pivot = find.byKey(const ValueKey('returns_pivot_table'));
    expect(find.descendant(of: pivot, matching: find.textContaining('55 حساب توريد')), findsOneWidget);
    expect(find.descendant(of: pivot, matching: find.textContaining('55 فرع')), findsNothing);
    expect(find.descendant(of: pivot, matching: find.textContaining('55 فروع')), findsNothing);
  });

  testWidgets('first load asks for the latest year; years and months come from the data', (tester) async {
    final repo = await _pump(tester);
    expect(repo.calls, hasLength(1), reason: 'no fallback-year request racing the real one');
    expect(repo.calls.first.query.year, isNull);
    expect(_in('returns_filter_year', find.byKey(const ValueKey('tashil_segment_2026'))), findsOneWidget);
    expect(_in('returns_filter_year', find.byKey(const ValueKey('tashil_segment_2025'))), findsOneWidget);
    expect(find.text('كل السنوات'), findsNothing);
    for (final m in [1, 2, 3]) {
      expect(_chip('returns_filter_month', m), findsOneWidget);
    }
    expect(_chip('returns_filter_month', 4), findsNothing, reason: 'only months with data');
    expect(_button(tester, 'returns_clear_filters').onPressed, isNull);

    await _tap(tester, _in('returns_filter_year', find.byKey(const ValueKey('tashil_segment_2025'))));
    expect(repo.calls.last.query.year, 2025);
    expect(_chip('returns_filter_month', 12), findsOneWidget);
    expect(_chip('returns_filter_month', 1), findsNothing);
    expect(_button(tester, 'returns_clear_filters').onPressed, isNotNull);

    await _tap(tester, find.byKey(const ValueKey('returns_clear_filters')));
    expect(repo.calls.last.query.year, isNull);
  });

  testWidgets('net is gross minus returns and keeps its sign', (tester) async {
    final repo = ReturnsFixtureRepo(rows: const [
      RetRow(year: 2026, month: 3, branch: 'rehab', branchName: 'الرحاب', gross: 895026.94, returns: 4878.05, qty: 5),
      RetRow(year: 2026, month: 3, branch: 'loss', branchName: 'فرع خسران', gross: 100, returns: 250, qty: 2),
    ]);
    await _pump(tester, repo: repo);
    expect(_kpiText(tester, 'returns_kpi_net_value'), TashilMoneyText.format(895126.94 - 4878.05 - 250));
    await _tap(tester, find.descendant(of: find.byType(DataTable), matching: find.text('فرع خسران')).first);
    final sheet = find.byKey(const ValueKey('returns_branch_details_loss'));
    final net = tester
        .widgetList<TashilMoneyText>(find.descendant(of: sheet, matching: find.byType(TashilMoneyText)))
        .firstWhere((m) => m.amount < 0);
    expect(net.amount, -150);
    expect(net.negativeIsError, isTrue);
    expect(TashilMoneyText.format(net.amount), contains('\u2212'));
  });

  testWidgets('a rate with zero gross shows — in the KPI, tables and CSV', (tester) async {
    final repo = ReturnsFixtureRepo(rows: const [
      RetRow(year: 2026, month: 2, branch: 'b1', branchName: 'فرع مرتجع بس', returns: 400, qty: 4),
    ]);
    await _pump(tester, repo: repo);
    expect(_kpiText(tester, 'returns_kpi_rate_value'), returnsNoValue);
    final monthly = _table(tester, 'returns_monthly_table');
    expect(monthly.rows, hasLength(1));
    await _tap(tester, find.byKey(const ValueKey('tashil_segment_true')));
    expect(find.descendant(of: find.byKey(const ValueKey('returns_pivot_table')), matching: find.text(returnsNoValue)),
        findsWidgets);
    expect(find.text('0.0%'), findsNothing);

    await _tap(tester, find.byKey(const ValueKey('returns_export')));
    final lines = ExcelExportService.lastDownloadedContent!.substring(1).trim().split('\n');
    expect(lines[1], endsWith('"$returnsNoValue"'));
  });

  testWidgets('MoM: latest month vs the previous one; January vs prior December; prev without returns is —',
      (tester) async {
    final repo = await _pump(tester);
    expect(_kpiText(tester, 'returns_kpi_mom_value'), contains('70.4%'));
    expect(_kpiText(tester, 'returns_kpi_mom_note'), 'مارس 2026 مقابل فبراير 2026');

    await _tap(tester, _chip('returns_filter_month', 1));
    expect(repo.calls.last.query.month, 1);
    expect(_kpiText(tester, 'returns_kpi_mom_value'), contains('+25.0%'));
    expect(_kpiText(tester, 'returns_kpi_mom_note'), 'يناير 2026 مقابل ديسمبر 2025');

    repo.rows = const [
      RetRow(year: 2026, month: 4, gross: 1000),
      RetRow(year: 2026, month: 5, gross: 1000, returns: 50, qty: 1),
    ];
    AppCache.clear();
    await _tap(tester, find.byKey(const ValueKey('returns_refresh')));
    expect(_kpiText(tester, 'returns_kpi_mom_value'), returnsNoValue);
    expect(_kpiText(tester, 'returns_kpi_mom_note'), contains('مفيهوش مرتجعات'));
  });

  testWidgets('a month that has not ended is tagged in the KPI and the monthly table', (tester) async {
    await _pump(tester, repo: ReturnsFixtureRepo(partial: (2026, 3)));
    expect(find.byKey(const ValueKey('returns_kpi_mom_partial')), findsOneWidget);
    final monthly = find.byKey(const ValueKey('returns_monthly_table'));
    expect(find.descendant(of: monthly, matching: find.text('الشهر لسه ما خلصش')), findsOneWidget);
  });

  testWidgets('branch picker searches, then filters on the exact branch key', (tester) async {
    final repo = await _pump(tester);
    final field = _in('returns_filter_branch', find.byType(EditableText));
    await tester.enterText(field, 'المنشيه');
    await tester.pumpAndSettle();
    expect(_chip('returns_filter_branch', 'mansheya'), findsOneWidget);
    expect(_chip('returns_filter_branch', 'smouha'), findsNothing);
    expect(repo.calls, hasLength(1), reason: 'typing alone never queries');

    await _tap(tester, _chip('returns_filter_branch', 'mansheya'));
    expect(repo.calls.last.query.branch, 'mansheya');
    expect(_pivotOrder(tester), ['mansheya']);
    expect(_chip('returns_filter_branch', 'mansheya'), findsOneWidget, reason: 'selection stays visible');

    await _tap(tester, _chip('returns_filter_branch', 'الكل'));
    expect(repo.calls.last.query.branch, isNull);
    expect(_pivotOrder(tester), hasLength(3));
  });

  testWidgets('changing the year resets the branch chip and its search', (tester) async {
    final repo = await _pump(tester);
    final field = _in('returns_filter_branch', find.byType(EditableText));
    await tester.enterText(field, 'المنشيه');
    await tester.pumpAndSettle();
    await _tap(tester, _chip('returns_filter_branch', 'mansheya'));
    expect(repo.calls.last.query.branch, 'mansheya');

    await _tap(tester, _in('returns_filter_year', find.byKey(const ValueKey('tashil_segment_2025'))));
    expect(repo.calls.last.query.year, 2025);
    expect(repo.calls.last.query.branch, isNull, reason: 'the branch belongs to the period it was picked in');
    expect(tester.widget<FilterChip>(_chip('returns_filter_branch', 'الكل')).selected, isTrue);
    expect(tester.widget<EditableText>(field).controller.text, isEmpty);

    await _tap(tester, _in('returns_filter_year', find.byKey(const ValueKey('tashil_segment_2026'))));
    await tester.enterText(field, 'المنشيه');
    await tester.pumpAndSettle();
    await _tap(tester, _chip('returns_filter_branch', 'mansheya'));
    await _tap(tester, _chip('returns_filter_month', 2));
    expect(repo.calls.last.query.branch, 'mansheya', reason: 'a month change keeps the branch');
  });

  testWidgets('product options follow the group; a product outside the new group is dropped', (tester) async {
    final repo = await _pump(tester);
    final field = _in('returns_filter_product', find.byType(EditableText));
    await tester.enterText(field, 'ملمع');
    await tester.pumpAndSettle();
    await _tap(tester, _chip('returns_filter_product', 'P2'));
    expect(repo.calls.last.query.product, 'P2');

    await _tap(tester, _chip('returns_filter_group', 'منظفات'));
    expect(repo.calls.last.query.productGroup, 'منظفات');
    expect(_chip('returns_filter_product', 'P2'), findsNothing, reason: 'cleared from the state');
    await _tap(tester, _chip('returns_filter_month', 2));
    expect(repo.calls.last.query.product, isNull, reason: 'cleared from the next query too');
    expect(repo.calls.last.query.productGroup, 'منظفات');
  });

  testWidgets('chain filter sends the chain key and shows Arabic-only labels', (tester) async {
    final repo = await _pump(tester);
    expect(_chip('returns_filter_chain', 'beet-elgomla'), findsOneWidget);
    expect(find.textContaining('Beet'), findsNothing);
    await _tap(tester, _chip('returns_filter_chain', 'beet-elgomla'));
    expect(repo.calls.last.query.chain, 'beet-elgomla');
    expect(_pivotOrder(tester), ['kafr']);
  });

  testWidgets('unallocated rows are a banner, counted in the KPIs, never a pivot row', (tester) async {
    await _pump(tester);
    final banner = find.byKey(const ValueKey('returns_unallocated_banner'));
    expect(banner, findsOneWidget);
    expect(tester.widget<TashilBanner>(banner).message, contains('700'));
    expect(_pivotOrder(tester), isNot(contains('')));
    expect(_kpiText(tester, 'returns_kpi_returns_value'), TashilMoneyText.format(22500));
  });

  testWidgets('pivot: total row and column, value/% toggle and one threshold scale', (tester) async {
    await _pump(tester);
    final pivot = _table(tester, 'returns_pivot_table');
    expect(pivot.columns, hasLength(5), reason: 'branch + Jan/Feb/Mar + total');
    expect(pivot.rows.last.key, const ValueKey('returns_pivot_total'));
    final pivotFinder = find.byKey(const ValueKey('returns_pivot_table'));
    expect(find.descendant(of: pivotFinder, matching: find.text('إجمالي الفروع')), findsOneWidget);

    List<TashilStatusTag> tags() => tester
        .widgetList<TashilStatusTag>(find.descendant(of: pivotFinder, matching: find.byType(TashilStatusTag)))
        .toList();
    // Smouha Feb 12% → error; Mansheya Jan 6%, Smouha total 5.67%, Feb column total 7.11% → warning.
    expect(tags().where((t) => t.tone == TashilStatusTone.error).map((t) => t.label), [TashilMoneyText.format(12000)]);
    expect(tags().where((t) => t.tone == TashilStatusTone.warning), hasLength(3));

    await _tap(tester, find.byKey(const ValueKey('tashil_segment_true')));
    expect(tags().where((t) => t.tone == TashilStatusTone.error).map((t) => t.label), ['12.0%']);
    expect(
        tags().where((t) => t.tone == TashilStatusTone.warning).map((t) => t.label).toSet(), {'6.0%', '5.7%', '7.1%'});
    expect(find.descendant(of: pivotFinder, matching: find.text(returnsNoValue)), findsWidgets,
        reason: 'months without data are —, not 0');
  });

  testWidgets('pivot columns sort; the total row stays last', (tester) async {
    await _pump(tester);
    await tester
        .tap(find.descendant(of: find.byKey(const ValueKey('returns_pivot_table')), matching: find.text('الإجمالي')));
    await tester.pumpAndSettle();
    expect(_pivotOrder(tester), ['kafr', 'mansheya', 'smouha']);
    expect(_pivotLastRow(tester), const ValueKey('returns_pivot_total'));
    await tester
        .tap(find.descendant(of: find.byKey(const ValueKey('returns_pivot_table')), matching: find.text('الإجمالي')));
    await tester.pumpAndSettle();
    expect(_pivotOrder(tester), ['smouha', 'mansheya', 'kafr']);
    expect(_pivotLastRow(tester), const ValueKey('returns_pivot_total'));
    expect(_table(tester, 'returns_pivot_table').columns.every((c) => c.onSort != null), isTrue);
  });

  testWidgets('tapping a branch opens a side sheet with its months', (tester) async {
    await _pump(tester);
    await _tap(tester, find.descendant(of: find.byType(DataTable), matching: find.text('سموحة')).first);
    final sheet = find.byKey(const ValueKey('returns_branch_details_smouha'));
    expect(sheet, findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.text('فبراير 2026')), findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.text('11.51 كرتونة')), findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.text('أسواق فتح الله')), findsOneWidget);
  });

  testWidgets('export writes one Arabic CSV with BOM; missing months stay empty', (tester) async {
    await _pump(tester);
    await _tap(tester, find.byKey(const ValueKey('returns_export')));
    final csv = ExcelExportService.lastDownloadedContent!;
    expect(ExcelExportService.lastDownloadedFilename, 'returns_2026_all.csv');
    expect(ExcelExportService.lastDownloadedMimeType, 'text/csv;charset=utf-8');
    expect(utf8.encode(csv).take(3).toList(), [0xEF, 0xBB, 0xBF]);
    final lines = csv.substring(1).trim().split('\n').map((l) => l.trim()).toList();
    expect(lines.first, ExportColumns.sellInReturns.map((h) => '"$h"').join(','));
    // 3 branches × (3 months + total) + unallocated (3 + 1) + grand total.
    expect(lines, hasLength(1 + 12 + 4 + 1));
    final kafrFeb = lines.firstWhere((l) => l.contains('"kafr"') && l.contains('فبراير 2026'));
    expect(kafrFeb, contains('"80000.00","800.00","1","79200.00","1.00"'));
    final kafrJan = lines.firstWhere((l) => l.contains('"kafr"') && l.contains('يناير 2026'));
    expect(kafrJan, endsWith('"يناير 2026","","","","",""'));
    expect(csv, isNot(contains('0.00","0.00","0","0.00"')), reason: 'no fabricated zero months');
    expect(lines.firstWhere((l) => l.contains('"smouha"') && l.contains('الإجمالي')), contains('"11.51"'));
    expect(csv.replaceAll(RegExp('kafr|smouha|mansheya'), '').contains(RegExp('[A-Za-z]')), isFalse,
        reason: 'Arabic-only CSV');
  });

  testWidgets('empty result: no export, TashilEmptyState with a clear action', (tester) async {
    final repo = ReturnsFixtureRepo(rows: const [
      RetRow(year: 2026, month: 1, branch: 'b1', branchName: 'فرع', product: 'P1', group: 'أ', gross: 100),
      RetRow(
          year: 2026, month: 2, branch: 'b2', branchName: 'فرع تاني', product: 'P2', group: 'ب', gross: 50, returns: 5),
    ]);
    await _pump(tester, repo: repo);
    await _tap(tester, _chip('returns_filter_month', 2));
    await _tap(tester, _chip('returns_filter_group', 'أ'));
    expect(repo.calls.last.query.month, 2);
    expect(find.byType(TashilEmptyState), findsWidgets);
    expect(_button(tester, 'returns_export').onPressed, isNull);
    await _tap(tester, find.byKey(const ValueKey('returns_pivot_empty_clear')));
    expect(repo.calls.last.query.productGroup, isNull);
    expect(repo.calls.last.query.year, isNull);
  });

  testWidgets('failure clears the report and options; retry forces a refresh', (tester) async {
    final repo = await _pump(tester);
    repo.failWith = 'بيانات التوريد لسه مش جاهزة على الخادم';
    await _tap(tester, _chip('returns_filter_month', 2));
    expect(find.byType(TashilErrorState), findsOneWidget);
    expect(find.text('بيانات التوريد لسه مش جاهزة على الخادم'), findsOneWidget);
    expect(find.byType(DataTable), findsNothing);
    expect(find.byKey(const ValueKey('tashil_segment_2026')), findsNothing, reason: 'stale options cleared');
    expect(_button(tester, 'returns_export').onPressed, isNull);

    repo.failWith = null;
    await _tap(tester, find.text('إعادة المحاولة'));
    expect(repo.calls.last.forceRefresh, isTrue);
    expect(_pivotOrder(tester), isNotEmpty);
  });

  testWidgets('a slow older response never overwrites a newer one', (tester) async {
    final repo = await _pump(tester);
    final slow = Completer<void>();
    repo.gate = slow;
    await tester.ensureVisible(_chip('returns_filter_month', 1));
    await tester.tap(_chip('returns_filter_month', 1));
    await tester.pump();
    expect(tester.widget<TashilDataTable>(find.byKey(const ValueKey('returns_pivot_table'))).isLoading, isTrue);
    await tester.tap(_chip('returns_filter_month', 2));
    await tester.pumpAndSettle();
    expect(_table(tester, 'returns_pivot_table').columns, hasLength(3), reason: 'February only');
    slow.complete();
    await tester.pumpAndSettle();
    expect(repo.calls.last.query.month, 2);
    expect(find.descendant(of: find.byKey(const ValueKey('returns_pivot_table')), matching: find.text('فبراير')),
        findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('returns_pivot_table')), matching: find.text('يناير')),
        findsNothing,
        reason: 'stale January response ignored');
  });

  testWidgets('switching tenant resets the filters', (tester) async {
    final api = ApiClient();
    final repo = await _pump(tester, api: api);
    await _tap(tester, _chip('returns_filter_month', 2));
    await _tap(tester, _chip('returns_filter_chain', 'fathalla'));
    expect(repo.calls.last.query.month, 2);
    api.tenantId = 'tenant-other-${api.tenantId}';
    await tester.pumpWidget(_app(api, repo));
    await tester.pumpAndSettle();
    final last = repo.calls.last.query;
    expect([last.year, last.month, last.chain, last.branch, last.product, last.productGroup],
        [null, null, null, null, null, null]);
  });

  testWidgets('Chain KAM gets no chain filter', (tester) async {
    final kam = ApiClient()
      ..currentUser = TenantUserModel(
        userId: 'u-kam',
        tenantId: 'tenant-adeco',
        email: 'kam@x.com',
        fullName: 'مدير حساب',
        role: 'chain_kam',
        assignedChain: 'fathalla',
      );
    final repo = await _pump(tester, api: kam);
    expect(find.byKey(const ValueKey('returns_filter_chain')), findsNothing);
    expect(repo.calls.last.query.chain, isNull, reason: 'the API client pins the KAM chain');
  });

  testWidgets('quantities use up to two decimals everywhere', (tester) async {
    await _pump(tester);
    expect(returnsQtyText(9.006), '9.01');
    expect(returnsQtyText(0.5), '0.5');
    expect(returnsQtyText(1234), '1,234');
    expect(_kpiText(tester, 'returns_kpi_returns_note'), startsWith('${returnsQtyText(17.51)} كرتونة'));
  });

  testWidgets('360dp and 1280dp render without overflow', (tester) async {
    await _pump(tester, size: const Size(360, 6000));
    expect(tester.takeException(), isNull);
    await _pump(tester, size: const Size(1280, 4000));
    expect(tester.takeException(), isNull);
  });
}
