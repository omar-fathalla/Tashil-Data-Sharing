// Store Matrix behaviour: filters, latest-year default, search that never
// moves the KPIs, unallocated banner, error/empty/loading states, stale
// response guard, sorting, branch side sheet and Excel export.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/core/data/app_cache.dart';
import 'package:tashil_web/core/design/components/tashil_banner.dart';
import 'package:tashil_web/core/design/components/tashil_data_table.dart';
import 'package:tashil_web/core/design/components/tashil_states.dart';
import 'package:tashil_web/core/design/components/tashil_status_tag.dart';
import 'package:tashil_web/core/network/api_client.dart';
import 'package:tashil_web/core/theme/app_theme.dart';
import 'package:tashil_web/core/utils/arabic_plural.dart';
import 'package:tashil_web/core/utils/bidi_text.dart';
import 'package:tashil_web/core/utils/excel_export_service.dart';
import 'package:tashil_web/core/utils/export_columns.dart';
import 'package:tashil_web/features/store_benchmark/presentation/screens/store_matrix_screen.dart';

import 'support/store_matrix_fixtures.dart';
import 'support/xlsx_reader.dart';

List<StoreBenchmarkItem> _fixture() => [
      smItem('fat_smouha', 'فتح الله - سموحة', revenue: 2400000, units: 2000, months: 3, days: 90, velocity: 22.2),
      smItem('fat_mansheya', 'فتح الله - المنشية', region: 'غرب الإسكندرية', tier: 'Tier B', revenue: 1200000, units: 1500),
      smItem('fat_tanta', 'فتح الله - طنطا', region: 'الدلتا والبحيرة', tier: 'Tier C', revenue: 300000, units: 900),
      smItem('bet_kafr', 'بيت الجملة - كفر الدوار',
          chain: 'beet-elgomla', chainName: 'بيت الجملة (Beet El Gomla)', region: 'الدلتا والبحيرة', tier: 'Tier B', revenue: 900000, units: 700),
      smItem('bet_october', 'بيت الجملة - أكتوبر',
          chain: 'beet-elgomla', chainName: 'بيت الجملة', region: 'القاهرة الكبرى', tier: 'Tier C', revenue: 200000, units: 300),
    ];

Future<StoreMatrixFixtureRepo> _pump(
  WidgetTester tester, {
  StoreMatrixFixtureRepo? repo,
  Size size = const Size(2400, 2400),
  ApiClient? api,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final client = api ?? ApiClient();
  final r = repo ?? StoreMatrixFixtureRepo(client, items: _fixture(), unallocatedRevenue: 192900);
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
      child: Scaffold(body: StoreMatrixScreen(apiClient: client, repository: r)),
    ),
  ));
  await tester.pumpAndSettle();
  return r;
}

bool _rowShown(WidgetTester tester, String id) {
  final table = tester.widget<DataTable>(find.byType(DataTable));
  return table.rows.any((r) => r.key == ValueKey('store_row_$id'));
}

List<String> _rowOrder(WidgetTester tester) => find.byType(DataTable).evaluate().isEmpty
    ? const []
    : [
        for (final r in tester.widget<DataTable>(find.byType(DataTable)).rows)
          (r.key! as ValueKey<String>).value.replaceFirst('store_row_', ''),
      ];

/// [groupLabel] only documents which filter group the tap belongs to.
Future<void> _tapIn(WidgetTester tester, String groupLabel, Finder target) async {
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    AppCache.clear();
    ExcelExportService.resetDownloadHistory();
  });

  testWidgets('Arabic header, playground filters and ranked table', (tester) async {
    await _pump(tester);
    expect(find.text('مصفوفة الفروع'), findsOneWidget);
    expect(find.textContaining('Store Matrix'), findsNothing);
    for (final label in ['السنة', 'الشهر', 'السلسلة', 'المنطقة', 'الفئة']) {
      expect(find.text(label), findsWidgets, reason: label);
    }
    expect(find.text('فئة أ'), findsWidgets);
    expect(find.text('فئة ب'), findsWidgets);
    expect(find.text('فئة ج'), findsWidgets);
    expect(find.textContaining('Tier'), findsNothing);
    expect(find.byType(TashilDataTable), findsOneWidget);
    expect(_rowOrder(tester), ['fat_smouha', 'fat_mansheya', 'bet_kafr', 'fat_tanta', 'bet_october']);
    // Chain labels are Arabic-only, never «(Beet El Gomla)».
    expect(find.textContaining('Beet'), findsNothing);
    expect(find.text('بيت الجملة'), findsWidgets);
  });

  testWidgets('defaults to the latest year with data, then sends explicit filters', (tester) async {
    final repo = await _pump(tester);
    expect(repo.calls.first.latestYear, isTrue);
    expect(repo.calls.first.year, isNull);
    final seg2026 = find.byKey(const ValueKey('tashil_segment_2026'));
    expect(seg2026, findsOneWidget);
    expect(find.byKey(const ValueKey('tashil_segment_0')), findsOneWidget);
    expect(find.text('كل السنوات'), findsOneWidget);
    // The resolved default year is not an active filter.
    ButtonStyleButton clear() =>
        tester.widget<ButtonStyleButton>(find.byKey(const ValueKey('store_matrix_clear_filters')));
    expect(clear().onPressed, isNull);

    await _tapIn(tester, 'السنة', find.byKey(const ValueKey('tashil_segment_2025')));
    expect(repo.calls.last.year, 2025);
    expect(repo.calls.last.latestYear, isFalse);
    expect(clear().onPressed, isNotNull);

    await _tapIn(tester, 'الشهر', find.byKey(const ValueKey('tashil_chip_2')));
    expect(repo.calls.last.month, 2);

    await _tapIn(tester, 'السلسلة', find.byKey(const ValueKey('tashil_chip_beet-elgomla')));
    expect(repo.calls.last.chain, 'beet-elgomla');
    expect(_rowOrder(tester), ['bet_kafr', 'bet_october']);

    await _tapIn(tester, 'السلسلة', find.byKey(const ValueKey('tashil_chip_الكل')).first);
    await _tapIn(tester, 'المنطقة', find.byKey(const ValueKey('tashil_chip_الدلتا والبحيرة')));
    expect(repo.calls.last.region, 'الدلتا والبحيرة');
    expect(_rowOrder(tester), ['bet_kafr', 'fat_tanta']);
    // Ranks restart at 1 inside the filter.
    expect(find.descendant(of: find.byType(DataTable), matching: find.text('1')), findsOneWidget);
    expect(find.descendant(of: find.byType(DataTable), matching: find.text('2')), findsOneWidget);

    await _tapIn(tester, 'الفئة', find.byKey(const ValueKey('tashil_segment_Tier C')));
    expect(repo.calls.last.tier, 'Tier C');
    expect(_rowOrder(tester), ['fat_tanta']);
  });

  testWidgets('search folds Arabic spelling, ignores Latin chain junk and never moves the KPIs', (tester) async {
    await _pump(tester);
    String kpi(String tier) => tester.widget<Text>(find.byKey(ValueKey('store_matrix_kpi_count_$tier'))).data!;
    final before = [kpi('Tier A'), kpi('Tier B'), kpi('Tier C')];
    expect(before, [countBranches(1), countBranches(2), countBranches(2)]);

    final search = find.byKey(const ValueKey('store_matrix_search'));
    final field = find.descendant(of: search, matching: find.byType(EditableText));

    await tester.enterText(field, 'اسكندريه');
    await tester.pumpAndSettle();
    expect(_rowOrder(tester), ['fat_smouha', 'fat_mansheya']);
    expect([kpi('Tier A'), kpi('Tier B'), kpi('Tier C')], before);

    await tester.enterText(field, 'الإسكندرية');
    await tester.pumpAndSettle();
    expect(_rowOrder(tester), ['fat_smouha', 'fat_mansheya']);

    await tester.enterText(field, 'Beet');
    await tester.pumpAndSettle();
    expect(_rowOrder(tester), ['bet_kafr', 'bet_october'], reason: 'the chain key and its Latin name are searchable');
    await tester.enterText(field, 'zzz');
    await tester.pumpAndSettle();
    expect(_rowOrder(tester), isEmpty);
    expect(find.byKey(const ValueKey('store_matrix_empty')), findsOneWidget);
    expect([kpi('Tier A'), kpi('Tier B'), kpi('Tier C')], before);

    await tester.enterText(field, 'Kafr');
    await tester.pumpAndSettle();
    expect(_rowOrder(tester), ['bet_kafr']);

    await tester.enterText(field, 'فئة ج');
    await tester.pumpAndSettle();
    expect(_rowOrder(tester), ['fat_tanta', 'bet_october']);
    expect(find.textContaining('${countBranches(2)} من ${countBranches(5)}'), findsOneWidget);
  });

  testWidgets('unallocated revenue is a banner, never a ranked row', (tester) async {
    await _pump(tester);
    final banner = find.byKey(const ValueKey('store_matrix_unallocated_banner'));
    expect(banner, findsOneWidget);
    expect(tester.widget<TashilBanner>(banner).message, contains('192,900'));
    expect(find.text('غير موزع على فرع'), findsNothing);
    expect(find.textContaining(countBranches(5)), findsWidgets);
  });

  testWidgets('failure shows TashilErrorState with retry and no stale rows', (tester) async {
    final repo = await _pump(tester);
    expect(_rowShown(tester, 'fat_smouha'), isTrue);
    repo.failWith = 'تعذّر تحميل البيانات من الخادم';
    await _tapIn(tester, 'المنطقة', find.byKey(const ValueKey('tashil_chip_القاهرة الكبرى')));
    expect(find.byType(TashilErrorState), findsOneWidget);
    expect(find.byType(DataTable), findsNothing);
    expect(find.text('تعذّر تحميل البيانات من الخادم'), findsOneWidget);

    repo.failWith = null;
    await tester.tap(find.text('إعادة المحاولة'));
    await tester.pumpAndSettle();
    expect(repo.calls.last.forceRefresh, isTrue);
    expect(repo.calls.last.region, 'القاهرة الكبرى');
    expect(_rowOrder(tester), ['bet_october']);
  });

  testWidgets('a slow older response never overwrites a newer one; loading hides stale rows and count',
      (tester) async {
    final repo = await _pump(tester);
    final slow = Completer<void>();
    repo.gate = slow;
    await tester.ensureVisible(find.byKey(const ValueKey('tashil_chip_غرب الإسكندرية')));
    await tester.tap(find.byKey(const ValueKey('tashil_chip_غرب الإسكندرية')));
    await tester.pump();
    final table = tester.widget<TashilDataTable>(find.byType(TashilDataTable));
    expect(table.isLoading, isTrue);
    expect(table.subtitle, 'جارٍ التحميل');
    expect(find.byType(DataTable), findsNothing, reason: 'no stale rows under the new filter');

    await tester.tap(find.byKey(const ValueKey('tashil_chip_الدلتا والبحيرة')));
    await tester.pumpAndSettle();
    expect(_rowOrder(tester), ['bet_kafr', 'fat_tanta']);

    slow.complete();
    await tester.pumpAndSettle();
    expect(_rowOrder(tester), ['bet_kafr', 'fat_tanta'], reason: 'stale West-Alexandria response ignored');
  });

  testWidgets('empty result shows TashilEmptyState whose action clears the filters', (tester) async {
    final repo = await _pump(tester);
    await _tapIn(tester, 'الفئة', find.byKey(const ValueKey('tashil_segment_Tier A')));
    await _tapIn(tester, 'المنطقة', find.byKey(const ValueKey('tashil_chip_القاهرة الكبرى')));
    expect(find.byType(TashilEmptyState), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('store_matrix_empty_clear')));
    await tester.tap(find.byKey(const ValueKey('store_matrix_empty_clear')));
    await tester.pumpAndSettle();
    final last = repo.calls.last;
    expect([last.region, last.tier, last.chain, last.month, last.latestYear], [null, null, null, null, true]);
    expect(_rowOrder(tester), hasLength(5));
  });

  testWidgets('every column sorts; ties keep rank order', (tester) async {
    await _pump(tester);
    await tester.tap(find.text('الوحدات'));
    await tester.pumpAndSettle();
    expect(_rowOrder(tester), ['bet_october', 'bet_kafr', 'fat_tanta', 'fat_mansheya', 'fat_smouha']);
    await tester.tap(find.text('الوحدات'));
    await tester.pumpAndSettle();
    expect(_rowOrder(tester).first, 'fat_smouha');
    final dt = tester.widget<DataTable>(find.byType(DataTable));
    expect(dt.columns.every((c) => c.onSort != null), isTrue);
    expect(dt.columns.where((c) => c.numeric).length, 4);
  });

  testWidgets('tapping a branch opens a side sheet with its details', (tester) async {
    await _pump(tester);
    await tester.tap(find.descendant(of: find.byType(DataTable), matching: find.text('سموحة')));
    await tester.pumpAndSettle();
    final sheet = find.byKey(const ValueKey('store_matrix_branch_fat_smouha'));
    expect(sheet, findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.text('متوسط المبيعات الشهري')), findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.text('90')), findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.text('22.2 وحدة')), findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.text('فئة أ')), findsOneWidget);
  });

  testWidgets('a branch with fewer months than the period says how many and since when', (tester) async {
    tester.view.physicalSize = const Size(2400, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final client = ApiClient();
    final repo = StoreMatrixFixtureRepo(
      client,
      periodMonths: const ['2026-01', '2026-02', '2026-03', '2026-04', '2026-05', '2026-06', '2026-07', '2026-08'],
      items: [
        smItem('fat_smouha', 'فتح الله - سموحة', revenue: 2400000, months: 8, firstMonth: '2026-01'),
        smItem('fat_badr_city', 'فرع فتح الله - مدينة بدر',
            region: 'القاهرة الكبرى', tier: 'Tier B', revenue: 900000, months: 4, firstMonth: '2026-05'),
        smItem('fat_new', 'فتح الله - فرع جديد', region: 'غير محدد', tier: 'Tier C', revenue: 100000, months: 1, firstMonth: '2026-08'),
      ],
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
        child: Scaffold(body: StoreMatrixScreen(apiClient: client, repository: repo)),
      ),
    ));
    await tester.pumpAndSettle();

    // Row: secondary text under the branch name; none for the full-period branch.
    expect(find.byKey(const ValueKey('store_partial_months_fat_smouha')), findsNothing);
    expect(find.descendant(of: find.byType(DataTable), matching: find.text(rtlIsolate('4 شهور • من مايو'))), findsOneWidget);
    expect(find.descendant(of: find.byType(DataTable), matching: find.text(rtlIsolate('شهر واحد • من أغسطس'))), findsOneWidget);
    expect(find.descendant(of: find.byType(DataTable), matching: find.text('غير محدد')), findsOneWidget);

    // Side sheet: a status tag with the same label.
    await tester.tap(find.descendant(of: find.byType(DataTable), matching: find.text('فرع فتح الله - مدينة بدر')));
    await tester.pumpAndSettle();
    final sheet = find.byKey(const ValueKey('store_matrix_branch_fat_badr_city'));
    expect(sheet, findsOneWidget);
    final tag = find.descendant(of: sheet, matching: find.byKey(const ValueKey('store_matrix_partial_tag_fat_badr_city')));
    expect(tag, findsOneWidget);
    expect(tester.widget<TashilStatusTag>(tag).label, rtlIsolate('4 شهور • من مايو'));
  });

  test('partial-months label: only below the period count, plurals, unknown first month', () {
    StoreBenchmarkItem item(int months, [String first = '']) =>
        smItem('a', 'a', months: months, firstMonth: first);
    expect(storeMatrixPartialMonthsLabel(item(6, '2026-05'), 8), '6 شهور • من مايو');
    expect(storeMatrixPartialMonthsLabel(item(2, '2026-11'), 3), 'شهران • من نوفمبر');
    expect(storeMatrixPartialMonthsLabel(item(11, '2026-02'), 12), '11 شهرًا • من فبراير');
    expect(storeMatrixPartialMonthsLabel(item(6), 8), '6 شهور', reason: 'no first month from an old backend');
    expect(storeMatrixPartialMonthsLabel(item(8, '2026-01'), 8), isNull);
    expect(storeMatrixPartialMonthsLabel(item(3, '2026-01'), 0), isNull, reason: 'unknown period');
  });

  testWidgets('export is a real .xlsx of the visible rows with Arabic headers and numeric cells', (tester) async {
    await _pump(tester);
    expect(find.text('تصدير إكسل'), findsOneWidget, reason: 'the label matches the file type');
    final field = find.descendant(
        of: find.byKey(const ValueKey('store_matrix_search')), matching: find.byType(EditableText));
    await tester.enterText(field, 'بيت');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('store_matrix_export')));
    await tester.pumpAndSettle();
    expect(ExcelExportService.lastDownloadedFilename, 'store_matrix_2026_all.xlsx');
    expect(ExcelExportService.lastDownloadedMimeType,
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');
    expect(ExcelExportService.lastDownloadedContent, isNull, reason: 'binary download, not CSV text');
    final bytes = ExcelExportService.lastDownloadedBytes!;
    expect(bytes.take(4).toList(), [0x50, 0x4B, 0x03, 0x04], reason: 'zip signature');

    final xlsx = XlsxFile.parse(bytes);
    expect(xlsx.entries.keys, containsAll(['[Content_Types].xml', 'xl/workbook.xml', 'xl/worksheets/sheet1.xml']));
    expect(xlsx.text('xl/worksheets/sheet1.xml'), contains('rightToLeft="1"'), reason: 'the sheet reads right-to-left');
    final rows = xlsx.rows;
    expect(rows.first, ExportColumns.storeMatrix);
    expect(rows, hasLength(3));
    expect(rows[1], [3, 'كفر الدوار', 'بيت الجملة', 'الدلتا والبحيرة', 'فئة ب', 900000.0, 900000.0, 700, 10.0, 1, 31]);
    expect(rows[1][5], isA<num>(), reason: 'revenue stays a number');
    expect(rows.map((r) => r.join('|')).join(), isNot(contains('سموحة')));
    expect(rows.map((r) => r.join('|')).join(), isNot(contains('Beet')));
  });

  testWidgets('Latin search is case-insensitive and finds chains and branches; Arabic-Indic digits fold', (tester) async {
    final client = ApiClient();
    final repo = StoreMatrixFixtureRepo(client, items: [
      ..._fixture(),
      smItem('fat_12', 'فتح الله - فرع 12', revenue: 150000),
      smItem('bet_n3', 'بيت الجملة - فرع ٣', chain: 'beet-elgomla', chainName: 'بيت الجملة', revenue: 140000),
    ]);
    await _pump(tester, repo: repo, api: client);
    final field = find.descendant(
        of: find.byKey(const ValueKey('store_matrix_search')), matching: find.byType(EditableText));
    Future<List<String>> search(String q) async {
      await tester.enterText(field, q);
      await tester.pumpAndSettle();
      return _rowOrder(tester);
    }

    expect(await search('SMOUHA'), ['fat_smouha']);
    expect(await search('Smouha'), ['fat_smouha']);
    expect(await search('Tanta'), ['fat_tanta']);
    expect(await search('MANSHEYA'), ['fat_mansheya']);
    expect(await search('october'), ['bet_october']);
    expect(await search('Fathalla'), ['fat_smouha', 'fat_mansheya', 'fat_tanta', 'fat_12']);
    expect(await search('FATHALLA'), ['fat_smouha', 'fat_mansheya', 'fat_tanta', 'fat_12']);
    expect(await search('Beet El-Gomla'), ['bet_kafr', 'bet_october', 'bet_n3']);
    expect(await search('beet_elgomla'), ['bet_kafr', 'bet_october', 'bet_n3']);
    expect(await search('Kafr El Dawar'), ['bet_kafr']);
    expect(await search('alex'), ['fat_smouha', 'fat_mansheya', 'fat_12', 'bet_n3'], reason: 'Alexandria regions');
    expect(await search('فرع ١٢'), ['fat_12'], reason: 'Arabic-Indic query digits match Latin digits in the name');
    expect(await search('فرع 3'), ['bet_n3'], reason: 'Latin query digit matches an Arabic-Indic digit in the name');
    expect(await search('فرع ۳'), ['bet_n3'], reason: 'Eastern Arabic-Indic digits too');
    expect(await search('fat_smouha'), ['fat_smouha'], reason: 'branch id');
    expect(await search('  SMOUHA  '), ['fat_smouha'], reason: 'surrounding spaces');
  });

  testWidgets('KAM and field supervisor do not get filters they cannot use', (tester) async {
    final kam = ApiClient()
      ..currentUser = TenantUserModel(
        userId: 'u-kam',
        tenantId: 'tenant-adeco',
        email: 'kam@x.com',
        fullName: 'مدير حساب',
        role: 'chain_kam',
        assignedChain: 'fathalla',
      );
    await _pump(tester, api: kam);
    expect(find.byKey(const ValueKey('tashil_chip_beet-elgomla')), findsNothing);
    expect(find.byKey(const ValueKey('tashil_chip_شرق الإسكندرية')), findsOneWidget);

    AppCache.clear();
    final sup = ApiClient()
      ..currentUser = TenantUserModel(
        userId: 'u-sup',
        tenantId: 'tenant-adeco',
        email: 'sup@x.com',
        fullName: 'مشرف',
        role: 'field_supervisor',
        assignedRegion: 'شرق الإسكندرية',
      );
    await _pump(tester, api: sup);
    expect(find.byKey(const ValueKey('tashil_chip_غرب الإسكندرية')), findsNothing);
    expect(find.byKey(const ValueKey('tashil_chip_beet-elgomla')), findsOneWidget);
  });

  testWidgets('compact 360dp viewport renders without overflow', (tester) async {
    await _pump(tester, size: const Size(360, 3200));
    expect(tester.takeException(), isNull);
    expect(find.text('مصفوفة الفروع'), findsOneWidget);
  });

  test('digit folding and Latin normalisation helpers', () {
    expect(foldStoreMatrixDigits('فرع ٠١٢٣٤٥٦٧٨٩ ۰۱۲'), 'فرع 0123456789 012');
    expect(normalizeStoreMatrixArabicQuery('Fathalla-Market_٣'), 'fathalla market 3');
    expect(normalizeStoreMatrixLatinQuery('Kafr El-Dawar ٢'), 'kafr el dawar 2');
    expect(storeMatrixArabicAliases('SMO'), ['سموحة']);
    expect(storeMatrixArabicAliases('sm'), isEmpty, reason: 'under 3 letters is not an alias');
    expect(storeMatrixArabicAliases('Kafr'), ['كفر الدوار']);
    expect(storeMatrixArabicAliases('xyz'), isEmpty);
  });

  test('the partial-months label keeps the count on the right even when the paragraph resolves LTR', () {
    const label = '6 شهور • من مايو';
    double left(String text, String of, TextDirection dir) {
      final painter = TextPainter(text: TextSpan(text: text), textDirection: dir)..layout();
      final at = text.indexOf(of);
      return painter.getBoxesForSelection(TextSelection(baseOffset: at, extentOffset: at + of.length)).first.left;
    }

    // Bare label in an LTR paragraph: the digit lands at the far left, after the Arabic words.
    expect(left(label, '6', TextDirection.ltr), lessThan(left(label, 'شهور', TextDirection.ltr)),
        reason: 'this is the reversed rendering reported on the live page');
    for (final dir in TextDirection.values) {
      final shown = rtlIsolate(label);
      expect(left(shown, '6', dir), greaterThan(left(shown, 'شهور', dir)), reason: 'count right of «شهور» in $dir');
      expect(left(shown, 'شهور', dir), greaterThan(left(shown, 'مايو', dir)), reason: 'month last, at the left in $dir');
    }
    expect(rtlIsolate(rtlIsolate(label)), rtlIsolate(label), reason: 'idempotent');
    expect(rtlIsolate(''), '');
  });
}
