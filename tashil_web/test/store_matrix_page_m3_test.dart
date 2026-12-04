// Store Matrix on the design-system playground standard: only Tashil
// components, Arabic-only copy, 48dp table rows, equal KPI cards, unclipped
// filter labels, display-only shared prefix stripping. Real Cairo font at
// 1280 (with sidebar) and 1024.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:tashil_web/core/data/app_cache.dart';
import 'package:tashil_web/core/design/components/tashil_banner.dart';
import 'package:tashil_web/core/design/components/tashil_button_group.dart';
import 'package:tashil_web/core/design/components/tashil_card.dart';
import 'package:tashil_web/core/design/components/tashil_data_table.dart';
import 'package:tashil_web/core/design/components/tashil_filter_chip_group.dart';
import 'package:tashil_web/core/design/components/tashil_money_text.dart';
import 'package:tashil_web/core/design/components/tashil_search_field.dart';
import 'package:tashil_web/core/design/components/tashil_status_tag.dart';
import 'package:tashil_web/core/network/api_client.dart';
import 'package:tashil_web/core/theme/app_theme.dart';
import 'package:tashil_web/core/widgets/m3_button.dart';
import 'package:tashil_web/core/widgets/m3_summary_kpi_card.dart';
import 'package:tashil_web/features/navigation/presentation/desktop_sidebar.dart';
import 'package:tashil_web/features/store_benchmark/presentation/screens/store_matrix_screen.dart';

import 'support/real_fonts.dart';
import 'support/store_matrix_fixtures.dart';

const _prefix = 'عائلة فتح الله ماركت - ';

final kLiveLikeStores = <StoreBenchmarkItem>[
  smItem('s1', '$_prefixفرع سموحة التجاري الجديد بجوار سيتي سنتر الإسكندرية',
      revenue: 127133355, units: 81294, velocity: 124.7, months: 12, days: 365),
  smItem('s2', '$_prefixفرع المنشية البحري المطل على الميدان الرئيسي',
      region: 'غرب الإسكندرية', tier: 'Tier B', revenue: 18450220, units: 22011, velocity: 41.3, months: 12),
  smItem('s3', '$_prefixفرع ستانلي على الكورنيش بجوار فندق الشيراتون',
      tier: 'Tier C', revenue: 9622110, units: 15440, velocity: 22.8, months: 12),
];

/// Live-like branch names (after the shared «فتح الله - » prefix is stripped).
final kRealisticStores = <StoreBenchmarkItem>[
  smItem('r1', 'فتح الله - سيدي جابر المحطة', revenue: 127133355, units: 81294, velocity: 1124.7, months: 12),
  smItem('r2', 'فتح الله - كفر الدوار - مول', region: 'الدلتا والبحيرة', tier: 'Tier B', revenue: 18450220, units: 22011, velocity: 41.3, months: 12),
  smItem('r3', 'فتح الله - الدخيلة مينى 2', region: 'غرب الإسكندرية', tier: 'Tier C', revenue: 9622110, units: 15440, velocity: 22.8, months: 12),
  smItem('r4', 'فتح الله - أمواج - الساحل الشمالي',
      region: 'غرب الإسكندرية', tier: 'Tier C', revenue: 2622110, units: 5440, velocity: 12.8),
];

const kStrippedNames = [
  'فرع سموحة التجاري الجديد بجوار سيتي سنتر الإسكندرية',
  'فرع المنشية البحري المطل على الميدان الرئيسي',
  'فرع ستانلي على الكورنيش بجوار فندق الشيراتون',
];

Future<StoreMatrixFixtureRepo> pumpStoreMatrix(
  WidgetTester tester, {
  double width = 1280,
  double height = 3000,
  bool sidebar = false,
  List<StoreBenchmarkItem>? items,
}) async {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final api = ApiClient();
  final repo = StoreMatrixFixtureRepo(api, items: items ?? kLiveLikeStores, unallocatedRevenue: 192900);
  final page = StoreMatrixScreen(apiClient: api, repository: repo);
  await tester.pumpWidget(
    MaterialApp(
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
          body: sidebar
              ? Row(
                  children: [
                    DesktopSidebar(
                      selectedIndex: 6,
                      onDestinationSelected: (_) {},
                      activeTenant: 'adeco',
                      onTenantChanged: (_) {},
                    ),
                    Expanded(child: page),
                  ],
                )
              : page,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return repo;
}

Finder _inPage(Finder f) => find.descendant(of: find.byType(StoreMatrixScreen), matching: f);

void expectTextFullyVisible(WidgetTester tester, Finder f, String what) {
  expect(f, findsWidgets, reason: what);
  final p = tester.renderObject<RenderParagraph>(
    find.descendant(of: f.first, matching: find.byType(RichText), matchRoot: true).first,
  );
  expect(p.didExceedMaxLines, isFalse, reason: '$what is truncated');
}

void expectInViewport(WidgetTester tester, Finder f, double width, String what) {
  expect(f, findsWidgets, reason: what);
  final r = tester.getRect(f.first);
  expect(r.left, greaterThanOrEqualTo(-0.5), reason: '$what $r');
  expect(r.right, lessThanOrEqualTo(width + 0.5), reason: '$what $r');
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  setUpAll(loadRealCairoFont);
  setUp(AppCache.clear);

  for (final width in const [1280.0, 1024.0]) {
    testWidgets('built from playground components only @${width.toInt()}', (tester) async {
      await pumpStoreMatrix(tester, width: width, sidebar: width >= 1280);
      expect(tester.takeException(), isNull);
      expect(_inPage(find.byType(TashilDataTable)), findsOneWidget);
      expect(_inPage(find.byType(TashilButtonGroup)), findsOneWidget);
      expect(_inPage(find.byType(TashilConnectedButtonGroup<int>)), findsOneWidget);
      expect(_inPage(find.byType(TashilConnectedButtonGroup<String>)), findsOneWidget);
      expect(_inPage(find.byType(TashilFilterChipGroup<int>)), findsOneWidget);
      expect(_inPage(find.byType(TashilFilterChipGroup<String>)), findsNWidgets(2));
      expect(_inPage(find.byType(TashilSearchField)), findsOneWidget);
      expect(_inPage(find.byType(TashilBanner)), findsOneWidget);
      expect(_inPage(find.byType(TashilCard)), findsNWidgets(4));
      expect(_inPage(find.byType(TashilMoneyText)), findsWidgets);
      expect(_inPage(find.byType(TashilStatusTag)), findsWidgets);
      expect(_inPage(find.byType(M3PageHeader)), findsNothing);
      expect(_inPage(find.byType(M3SummaryKpiCard)), findsNothing);
      expect(_inPage(find.byType(DropdownMenu<int>)), findsNothing);
      expect(_inPage(find.byType(DropdownMenu<String>)), findsNothing);
    });
  }

  for (final width in const [1280.0, 1024.0]) {
    testWidgets('live-like table fits without horizontal scroll @${width.toInt()}', (tester) async {
      await pumpStoreMatrix(tester, width: width, sidebar: width >= 1280, items: kRealisticStores);
      final dt = _inPage(find.byType(DataTable));
      final scrollable = find.ancestor(
        of: dt,
        matching: find.byWidgetPredicate((w) =>
            w is Scrollable && w.axisDirection != AxisDirection.down && w.axisDirection != AxisDirection.up),
      );
      expect(tester.state<ScrollableState>(scrollable.first).position.maxScrollExtent, lessThanOrEqualTo(2.0));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('every visible string is Arabic-only and has no trailing colon', (tester) async {
    await pumpStoreMatrix(tester, sidebar: true, items: kRealisticStores);
    final latin = RegExp('[A-Za-z]');
    final bad = <String>[];
    for (final e in _inPage(find.byType(RichText)).evaluate()) {
      final text = (e.widget as RichText).text.toPlainText();
      if (text.trim().isEmpty) continue;
      if (latin.hasMatch(text) || text.trim().endsWith(':')) bad.add(text);
    }
    expect(bad, isEmpty, reason: bad.join('\n'));
  });

  testWidgets('table rows are at least 48dp and numeric columns are flagged', (tester) async {
    await pumpStoreMatrix(tester, sidebar: true);
    // The rendered DataTable gets directional columns (numeric columns become
    // end-aligned), so the numeric flags are read from the table's input.
    final dt = tester.widget<TashilDataTable>(_inPage(find.byType(TashilDataTable)));
    expect(dt.columns.map((c) => c.numeric), [true, false, false, false, false, true, true, true]);
    final tops = [for (final n in kStrippedNames) tester.getRect(find.text(n)).center.dy]..sort();
    for (var i = 1; i < tops.length; i++) {
      expect(tops[i] - tops[i - 1], greaterThanOrEqualTo(TashilDataTable.comfortableRowHeight - 0.5));
    }
    for (final n in kStrippedNames) {
      final cell = find.ancestor(of: find.text(n), matching: find.byType(TableCell)).first;
      expect(tester.getSize(cell).height, greaterThanOrEqualTo(48 - 0.5), reason: n);
    }
  });

  testWidgets('shared branch prefix is stripped on display only', (tester) async {
    await pumpStoreMatrix(tester, width: 1280, sidebar: true);
    for (final name in kStrippedNames) {
      expect(find.text(name), findsOneWidget);
      expectTextFullyVisible(tester, find.text(name), name);
    }
    expect(find.textContaining('عائلة فتح الله ماركت'), findsNothing);
  });

  testWidgets('filter chips and segments are fully visible at 1280 with sidebar', (tester) async {
    await pumpStoreMatrix(tester, width: 1280, sidebar: true);
    const labels = [
      'كل السنوات', '2026', '2025',
      'كل الشهور', 'يناير', 'فبراير', 'مارس',
      'كل السلاسل', 'أسواق فتح الله', 'بيت الجملة',
      'كل المناطق', 'شرق الإسكندرية', 'غرب الإسكندرية', 'الدلتا والبحيرة', 'القاهرة الكبرى',
      'كل الفئات', 'فئة أ', 'فئة ب', 'فئة ج',
    ];
    final filters = find.byKey(const ValueKey('store_matrix_filters'));
    for (final label in labels) {
      final f = find.descendant(of: filters, matching: find.text(label));
      expectInViewport(tester, f, 1280, label);
      expectTextFullyVisible(tester, f, label);
    }
    expect(tester.takeException(), isNull);
  });

  for (final width in const [1280.0, 1024.0]) {
    testWidgets('tier KPI cards are equal and values stay on one line @${width.toInt()}', (tester) async {
      await pumpStoreMatrix(tester, width: width, sidebar: width >= 1280);
      final sizes = [
        for (final t in const ['Tier A', 'Tier B', 'Tier C'])
          tester.getSize(find.byKey(ValueKey('store_matrix_kpi_$t'))),
      ];
      expect(sizes[1].width, closeTo(sizes[0].width, 0.5));
      expect(sizes[2].width, closeTo(sizes[0].width, 0.5));
      expect(sizes[1].height, closeTo(sizes[0].height, 0.5));
      expect(sizes[2].height, closeTo(sizes[0].height, 0.5));
      for (final t in const ['Tier A', 'Tier B', 'Tier C']) {
        final value = find.byKey(ValueKey('store_matrix_kpi_value_$t'));
        expect(value, findsOneWidget);
        final p = tester.renderObject<RenderParagraph>(
            find.descendant(of: value, matching: find.byType(RichText)).first);
        expect(p.didExceedMaxLines, isFalse, reason: t);
        expect(p.size.height, lessThan(48), reason: '$t value wraps');
      }
    });
  }

  testWidgets('empty tiers say so in Arabic instead of a bare count', (tester) async {
    await pumpStoreMatrix(tester, items: [kLiveLikeStores.first]);
    expect(tester.widget<Text>(find.byKey(const ValueKey('store_matrix_kpi_count_Tier B'))).data,
        'مفيش فروع في الفئة دي');
    expect(tester.widget<Text>(find.byKey(const ValueKey('store_matrix_kpi_count_Tier A'))).data, 'فرع واحد');
  });

  testWidgets('page title stays on one line at 880', (tester) async {
    await pumpStoreMatrix(tester, width: 880);
    final title = find.text('مصفوفة الفروع');
    final p = tester.renderObject<RenderParagraph>(title);
    expect(p.didExceedMaxLines, isFalse);
    expect(p.size.height, lessThan(48));
  });

  test('English Kafr prefixes map to Arabic كفر الدوار', () {
    expect(storeMatrixArabicFromEnglishQuery('kafr'), 'كفر الدوار');
    expect(storeMatrixArabicFromEnglishQuery('kafr el dawar'), 'كفر الدوار');
    expect(
      storeMatrixArabicFromEnglishQuery(normalizeStoreMatrixLatinQuery('Kafr El-Dawar')),
      'كفر الدوار',
    );
    expect(storeMatrixArabicFromEnglishQuery('smouha'), isNull);
  });

  test('Arabic search normalization folds hamza, taa marbuta, alef maqsura, tatweel and diacritics', () {
    expect(normalizeStoreMatrixArabicQuery('الإسكندريـــة'), 'الاسكندريه');
    expect(normalizeStoreMatrixArabicQuery('آمِنَة'), 'امنه');
    expect(normalizeStoreMatrixArabicQuery('مصطفى  أحمد'), 'مصطفي احمد');
    expect(normalizeStoreMatrixArabicQuery('Smouha'), 'smouha');
    expect(storeMatrixArabicChainLabel('بيت الجملة (Beet El Gomla)'), 'بيت الجملة');
    expect(storeMatrixArabicChainLabel('Metro'), 'Metro');
    expect(storeMatrixTierLabel('Tier A'), 'فئة أ');
    expect(storeMatrixTierTone('Tier B'), TashilStatusTone.info);
    expect(storeMatrixTierTone('Tier C'), TashilStatusTone.neutral);
  });

  testWidgets('search Kafr and kafr el dawar find both Arabic كفر الدوار rows', (tester) async {
    await pumpStoreMatrix(tester, items: [
      smItem('fat_kafr_eldawar', 'فرع فتح الله - كفر الدوار', region: 'الدلتا والبحيرة', tier: 'Tier B', revenue: 1118669.75),
      smItem('fat_kafr_eldawar_mall', 'فرع فتح الله - كفر الدوار - مول', region: 'الدلتا والبحيرة', tier: 'Tier B', revenue: 1761058.25),
      smItem('fat_smouha', 'فرع فتح الله - سموحة', revenue: 2000000),
    ]);
    List<String> ids() => [
          for (final r in tester.widget<DataTable>(find.byType(DataTable)).rows)
            (r.key! as ValueKey<String>).value,
        ];
    final field = find.descendant(
        of: find.byKey(const ValueKey('store_matrix_search')), matching: find.byType(EditableText));
    for (final q in ['Kafr', 'kafr el dawar', 'كفر الدوار']) {
      await tester.enterText(field, q);
      await tester.pumpAndSettle();
      expect(ids(), unorderedEquals(['store_row_fat_kafr_eldawar', 'store_row_fat_kafr_eldawar_mall']), reason: q);
    }
  });
}
