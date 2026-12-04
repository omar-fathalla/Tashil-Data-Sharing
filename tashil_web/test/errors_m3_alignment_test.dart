// Errors (Data Quality) on the Tashil playground components: KPI cards,
// filter chips, report table, dialogs and Arabic copy. Real Cairo font at
// 1280, 1030 (live content width) and 1024.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/core/design/components/tashil_button_group.dart';
import 'package:tashil_web/core/theme/app_theme.dart';
import 'package:tashil_web/core/design/components/tashil_data_table.dart';
import 'package:tashil_web/core/design/components/tashil_filter_chip_group.dart';
import 'package:tashil_web/core/design/components/tashil_kpi_card.dart';
import 'package:tashil_web/core/design/components/tashil_status_tag.dart';
import 'package:tashil_web/core/utils/currency_formatter.dart';
import 'package:tashil_web/core/widgets/m3_button.dart';
import 'package:tashil_web/core/widgets/m3_dropdown.dart';
import 'package:tashil_web/features/data_quality/data/data_quality_repository.dart';
import 'package:tashil_web/features/data_quality/presentation/screens/data_quality_screen.dart';

import 'errors_m3_support.dart';
import 'support/live_viewport.dart';

bool _valueIsOneLine(WidgetTester tester, Finder valueFinder) {
  expect(valueFinder, findsOneWidget);
  final el = valueFinder.evaluate().single;
  final text = el.widget as Text;
  final p = tester
      .renderObject<RenderParagraph>(find.byElementPredicate((x) => x == el));
  final tp = TextPainter(
    text: TextSpan(text: text.data, style: text.style ?? p.text.style),
    textDirection: Directionality.of(el),
    textScaler: MediaQuery.textScalerOf(el),
    maxLines: 1,
  )..layout(maxWidth: p.size.width);
  return (p.size.height - tp.height).abs() <= 1.5 && !p.didExceedMaxLines;
}

Future<void> _pumpPage(
  WidgetTester tester, {
  required double width,
  ErrorsShotSource? source,
}) {
  return pumpErrors(
    tester,
    DataQualityScreen(
      dataSource: source ?? ErrorsShotSource(),
      pollInterval: const Duration(hours: 1),
    ),
    width: width,
    height: 3600,
  );
}

Finder _inTable(Finder f) =>
    find.descendant(of: find.byKey(const ValueKey('dq_table')), matching: f);

void main() {
  ignoreGoogleFontLoadErrors();
  setUpAll(loadErrorsFonts);

  for (final width in [1280.0, kLiveContentWidth, 1024.0]) {
    testWidgets('report table renders every column at ${width.toInt()}',
        (tester) async {
      await _pumpPage(tester, width: width);
      expect(tester.takeException(), isNull);

      final table = find.byKey(const ValueKey('dq_table'));
      expect(table, findsOneWidget);
      expect(tester.widget(table), isA<TashilDataTable>());
      expect(find.byType(DataTable), findsOneWidget);
      expect(
          find.byKey(const ValueKey('dq_table_tonal_surface')), findsOneWidget);

      for (final header in [
        'الخطورة',
        'النوع',
        'كود الصنف',
        'اسم الصنف',
        'الموجود / المتوقع',
        'التأثير',
        'الحالة',
      ]) {
        expect(_inTable(find.text(header)), findsOneWidget, reason: header);
      }
      for (final folded in ['الصف', 'الباركود', 'الموجود', 'المتوقع']) {
        expect(_inTable(find.text(folded)), findsNothing,
            reason: '$folded is folded into another column');
      }
      expect(find.byKey(const ValueKey('dq_item_name')), findsWidgets);
      expect(
          _inTable(find.descendant(
              of: find.byKey(const ValueKey('dq_item_name')).first,
              matching: find.text(kLongSkuName))),
          findsOneWidget);
      expect(_inTable(find.textContaining(kLongExpected)), findsOneWidget);
      expect(_inTable(find.textContaining(kLongFound)), findsOneWidget);
      expect(_inTable(find.textContaining('الموجود: ')), findsWidgets);
      expect(_inTable(find.textContaining('المتوقع: ')), findsWidgets);
      expect(find.byKey(const ValueKey('dq_item_code_$kLiveMissingCode')),
          findsOneWidget);
      expect(find.byKey(const ValueKey('dq_status_e1')), findsOneWidget);
      expect(_inTable(find.text('مفتوحة')), findsWidgets);
      expect(_inTable(find.text('حرجة')), findsWidgets);
      expect(_inTable(find.text('تحذير')), findsWidgets);

      for (final c
          in tester.widget<DataTable>(find.byType(DataTable)).columns) {
        expect(c.headingRowAlignment, MainAxisAlignment.center);
      }
    });

    testWidgets(
        'KPI cards are TashilKpiCard with their keys at ${width.toInt()}',
        (tester) async {
      await _pumpPage(tester, width: width);
      expect(find.byKey(const ValueKey('dq_kpi_grid')), findsOneWidget);
      expect(find.byType(TashilKpiCard), findsNWidgets(4));

      for (final (key, title) in [
        ('dq_cleanliness_card', 'نظافة البيانات'),
        ('dq_open_card', 'مفتوحة'),
        ('dq_resolved_card', 'اتصلّحت'),
        ('dq_ignored_card', 'متجاهلة'),
      ]) {
        final card = find.byKey(ValueKey(key));
        expect(card, findsOneWidget, reason: key);
        expect(tester.widget(card), isA<TashilKpiCard>());
        final titleFinder =
            find.descendant(of: card, matching: find.text(title));
        expect(titleFinder, findsOneWidget, reason: title);
        final titleBox = tester.getRect(titleFinder);
        final cardBox = tester.getRect(card);
        expect(titleBox.left >= cardBox.left - 1.5, isTrue, reason: title);
        expect(titleBox.right <= cardBox.right + 1.5, isTrue, reason: title);
      }

      for (final key in [
        'dq_cleanliness',
        'dq_value_open',
        'dq_value_resolved',
        'dq_value_ignored',
      ]) {
        expect(_valueIsOneLine(tester, find.byKey(ValueKey(key))), isTrue,
            reason: '$key must stay on one line at ${width.toInt()}');
      }
      expect(find.byKey(const ValueKey('dq_title_open')), findsOneWidget);
      expect(find.byKey(const ValueKey('dq_cleanliness_subtitle')),
          findsOneWidget);

      // Live-like 2004 ends 03–10 → plural "أخطاء".
      expect(find.text('2004 أخطاء'), findsWidgets);
      expect(find.text('90.2%'), findsOneWidget);
    });
  }

  testWidgets('live shell: 1280 viewport with the 250dp sidebar open',
      (tester) async {
    final overflows = <FlutterErrorDetails>[];
    final old = FlutterError.onError;
    FlutterError.onError = (d) {
      if (d.exceptionAsString().contains('overflowed')) overflows.add(d);
    };
    addTearDown(() => FlutterError.onError = old);

    tester.view.physicalSize = const Size(kLiveViewportWidth, 3600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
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
              const SizedBox(
                width: kLiveSidebarWidth,
                child: ColoredBox(color: Color(0xFF1A1C19)),
              ),
              Expanded(
                child: DataQualityScreen(
                  dataSource: ErrorsShotSource(),
                  pollInterval: const Duration(hours: 1),
                ),
              ),
            ],
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    FlutterError.onError = old;

    expect(overflows, isEmpty,
        reason: overflows.map((e) => e.exceptionAsString()).join('\n'));
    expect(tester.takeException(), isNull);

    const contentWidth = kLiveViewportWidth - kLiveSidebarWidth;
    final table = find.byKey(const ValueKey('dq_table'));
    expect(tester.getRect(table).right, lessThanOrEqualTo(contentWidth + 0.5));

    // No horizontal scroll: every column fits the content width.
    final scroller = tester
        .widgetList<SingleChildScrollView>(find.descendant(
            of: table, matching: find.byType(SingleChildScrollView)))
        .firstWhere((w) => w.scrollDirection == Axis.horizontal);
    expect(scroller.controller!.position.maxScrollExtent, lessThan(1.0),
        reason: 'the table must not need horizontal scroll at 1280+sidebar');

    for (final header in [
      'الخطورة',
      'النوع',
      'كود الصنف',
      'اسم الصنف',
      'الموجود / المتوقع',
      'التأثير',
      'الحالة',
    ]) {
      final r = tester.getRect(_inTable(find.text(header)));
      expect(r.left, greaterThanOrEqualTo(-0.5), reason: '$header off-screen');
      expect(r.right, lessThanOrEqualTo(contentWidth + 0.5),
          reason: '$header past the content edge');
    }
    final action = tester.getRect(find.byKey(const ValueKey('dq_status_e1')));
    expect(action.right, lessThanOrEqualTo(contentWidth + 0.5));
    expect(action.left, greaterThanOrEqualTo(-0.5));

    // The folded fields open from the item name.
    await tester.tap(find.byKey(const ValueKey('dq_item_name')).first);
    await tester.pumpAndSettle();
    final sheet = find.byKey(const ValueKey('dq_details_e1'));
    expect(sheet, findsOneWidget);
    for (final label in ['الباركود', 'الصف', 'الموجود', 'المتوقع']) {
      expect(find.descendant(of: sheet, matching: find.text(label)),
          findsOneWidget,
          reason: label);
    }
    expect(find.descendant(of: sheet, matching: find.text(kLongExpected)),
        findsOneWidget);
  });

  testWidgets('filters are chips and segments, not dropdowns; tapping filters',
      (tester) async {
    final src = ErrorsShotSource();
    await _pumpPage(tester, width: 1280, source: src);
    expect(find.byType(DropdownButton<String>), findsNothing);
    expect(find.byType(DropdownMenu<String>), findsNothing);
    expect(find.byType(PopupMenuButton<String>), findsNothing);
    expect(find.byType(M3Dropdown<String>), findsNothing);

    expect(find.byKey(const ValueKey('dq_filter_status')), findsOneWidget);
    expect(find.byKey(const ValueKey('dq_filter_severity')), findsOneWidget);
    expect(find.byKey(const ValueKey('dq_filter_source')), findsOneWidget);
    expect(find.byKey(const ValueKey('dq_filter_type')), findsOneWidget);
    expect(find.byKey(const ValueKey('dq_search')), findsOneWidget);
    expect(src.calls.last, 'issues:');

    final status = find.byKey(const ValueKey('dq_filter_status'));
    expect(tester.widget(status), isA<TashilConnectedButtonGroup<String>>());
    await tester.tap(find.descendant(
        of: status,
        matching: find.byKey(const ValueKey('tashil_segment_$kDqIgnored'))));
    await tester.pumpAndSettle();
    expect(src.calls.last, 'issues:$kDqIgnored');

    await tester.tap(find.descendant(
        of: status,
        matching: find.byKey(const ValueKey('tashil_segment_all'))));
    await tester.pumpAndSettle();
    expect(src.calls.last, 'issues:all');

    final type = find.byKey(const ValueKey('dq_filter_type'));
    expect(tester.widget(type), isA<TashilFilterChipGroup<String>>());
    for (final label in [
      kLongTypeMissing,
      kLongTypeDuplicate,
      kLongTypeMismatch
    ]) {
      expect(find.descendant(of: type, matching: find.text(label)),
          findsOneWidget);
    }
    await tester.tap(find.descendant(
        of: type,
        matching: find.byKey(const ValueKey('tashil_chip_missing_sku'))));
    await tester.pumpAndSettle();
    expect(src.calls.length, greaterThanOrEqualTo(4));
  });

  testWidgets('search filters rows on type (debounced)', (tester) async {
    await _pumpPage(tester, width: 1280);
    expect(find.byKey(const ValueKey('dq_status_e2')), findsOneWidget);
    await tester.enterText(
        find.descendant(
            of: find.byKey(const ValueKey('dq_search')),
            matching: find.byType(EditableText)),
        kLiveFgccCode);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('dq_status_e2')), findsOneWidget);
    expect(find.byKey(const ValueKey('dq_status_e1')), findsNothing);
  });

  testWidgets(
      'Status dialog wraps long type and item names; ignore needs a reason',
      (tester) async {
    await _pumpPage(tester, width: 1280);
    final btn = find.byKey(const ValueKey('dq_status_e1'));
    expect(btn, findsOneWidget);
    await tester.ensureVisible(btn);
    await tester.pumpAndSettle();
    await tester.tap(btn);
    await tester.pumpAndSettle();

    expect(find.text('تغيير حالة الخطأ'), findsOneWidget);
    expect(find.textContaining(kLongTypeMissing), findsWidgets);
    expect(
        find.descendant(
            of: find.byType(AlertDialog), matching: find.text(kLongSkuName)),
        findsOneWidget);
    expect(find.byKey(const ValueKey('dq_status_select')), findsOneWidget);
    expect(find.byType(DropdownButton<String>), findsNothing);

    await tester.tap(find.byKey(const ValueKey('dq_status_save')));
    await tester.pumpAndSettle();
    expect(find.text('السبب مطلوب عند التجاهل'), findsOneWidget);
  });

  testWidgets('Type summary strip: short tag + description + meta',
      (tester) async {
    await _pumpPage(tester, width: 1280);
    final strip = find.byKey(const ValueKey('dq_type_summary_strip'));
    expect(strip, findsOneWidget);

    final chip = find.byKey(const ValueKey('dq_type_chip_missing_sku'));
    expect(chip, findsOneWidget);
    expect(find.descendant(of: strip, matching: chip), findsOneWidget);
    expect(tester.widget(chip), isA<TashilStatusTag>());
    expect(tester.widget<TashilStatusTag>(chip).label, 'ناقص');

    final desc = find.byKey(const ValueKey('dq_type_desc_missing_sku'));
    expect(desc, findsOneWidget);
    expect(tester.widget<Text>(desc).data, kLongTypeMissing);
    expect(tester.widget<Text>(desc).maxLines, 3);
    expect(
        find.byKey(const ValueKey('dq_type_meta_missing_sku')), findsOneWidget);
    expect(
        tester
            .widget<TashilStatusTag>(
                find.byKey(const ValueKey('dq_type_chip_duplicate_barcode')))
            .label,
        'مكرر');
    expect(
        tester
            .widget<TashilStatusTag>(
                find.byKey(const ValueKey('dq_type_chip_price_mismatch')))
            .label,
        'سعر');
  });

  testWidgets('empty rows show — cleanliness gauge, never fake 100.0%',
      (tester) async {
    await pumpErrors(
      tester,
      DataQualityScreen(
        dataSource: ErrorsShotSource(
          sum: const DataQualitySummary(
            types: [],
            totalRows: 0,
            criticalRows: 0,
            cleanlinessPct: 100,
            open: 79,
            resolved: 4,
          ),
          list: const [],
        ),
        pollInterval: const Duration(hours: 1),
      ),
      width: 1280,
    );
    expect(find.text('—'), findsOneWidget);
    expect(find.text('مفيش صفوف اتفحصت'), findsOneWidget);
    expect(find.text('100.0%'), findsNothing);
    expect(find.text('100%'), findsNothing);
    expect(find.byKey(const ValueKey('dq_empty')), findsOneWidget);
    expect(find.text('مفيش أخطاء مطابقة للفلاتر'), findsOneWidget);
  });

  testWidgets('missing impact cells show — not fake zeros', (tester) async {
    await pumpErrors(
      tester,
      DataQualityScreen(
        dataSource: ErrorsShotSource(
          sum: DataQualitySummary(
            types: kErrorsLiveSummary.types,
            totalRows: kErrorsLiveSummary.totalRows,
            criticalRows: kErrorsLiveSummary.criticalRows,
            issueRows: kErrorsLiveSummary.issueRows,
            cleanlinessPct: kErrorsLiveSummary.cleanlinessPct,
            open: 1,
            resolved: 0,
            ignored: 0,
            updatedAt: kErrorsLiveSummary.updatedAt,
          ),
          list: const [
            DataQualityIssue(
              id: 'no-impact',
              source: 'sell_out',
              type: 'missing_sku',
              typeLabel: kLongTypeMissing,
              severity: kDqWarning,
              itemCode: 'NO-IMPACT-1',
              itemName: 'صنف بدون تأثير محسوب',
              status: kDqOpen,
            ),
          ],
        ),
        pollInterval: const Duration(hours: 1),
      ),
      width: 1280,
    );
    expect(find.text('—'), findsWidgets);
    expect(find.text('0.00'), findsNothing);
    expect(find.text('0.0'), findsNothing);
    expect(find.textContaining('+0.0%'), findsNothing);
  });

  testWidgets('page header is a local Arabic header with Tashil actions',
      (tester) async {
    await _pumpPage(tester, width: 1280);
    expect(find.byType(M3PageHeader), findsNothing);
    expect(find.text('Errors'), findsNothing);
    expect(find.text('الأخطاء وجودة البيانات'), findsOneWidget);
    expect(find.byType(TashilButtonGroup), findsOneWidget);
    expect(find.byKey(const ValueKey('dq_refresh')), findsOneWidget);
    expect(find.byKey(const ValueKey('dq_export')), findsOneWidget);
    expect(find.text('تصدير CSV'), findsOneWidget);
  });

  testWidgets('table severity/type use short tag + description underneath',
      (tester) async {
    await _pumpPage(tester, width: 1280);
    expect(_inTable(find.text('حرجة')), findsWidgets);
    expect(_inTable(find.text('تحذير')), findsWidgets);
    expect(_inTable(find.text('ناقص')), findsWidgets);
    expect(_inTable(find.text(kLongTypeMissing)), findsWidgets);

    final typeDesc = _inTable(find.text(kLongTypeMissing)).first;
    final descText = tester.widget<Text>(typeDesc);
    expect(descText.maxLines, 3);
    expect(descText.textAlign, TextAlign.center);
    final tag = find.byKey(const ValueKey('dq_row_type_chip_e1'));
    expect(tag, findsOneWidget);
    expect(tester.widget<TashilStatusTag>(tag).label, 'ناقص');
    expect(find.byKey(const ValueKey('dq_row_type_strip_e1')), findsOneWidget);
    final chipBox = tester.getRect(tag);
    final descBox = tester.getRect(typeDesc);
    expect(descBox.top, greaterThan(chipBox.bottom - 0.5),
        reason: 'description sits under the type tag');
    expect((descBox.center.dx - chipBox.center.dx).abs(), lessThan(4.0),
        reason: 'tag and description share a centered axis');
  });

  testWidgets('long type short tag «باركود ناقص» stays one line',
      (tester) async {
    await pumpErrors(
      tester,
      DataQualityScreen(
        dataSource: ErrorsShotSource(
          sum: DataQualitySummary(
            types: const [
              DataQualityTypeSummary(
                source: 'product_master',
                type: 'missing_barcode',
                typeLabel: 'باركود الصنف ناقص',
                severity: kDqWarning,
                total: 3,
                open: 3,
                impactEgp: 0,
              ),
            ],
            totalRows: 10,
            criticalRows: 0,
            cleanlinessPct: 100,
            open: 3,
            updatedAt: DateTime.utc(2026, 11, 15),
          ),
          list: const [
            DataQualityIssue(
              id: 'mb1',
              source: 'product_master',
              type: 'missing_barcode',
              typeLabel: 'باركود الصنف ناقص',
              severity: kDqWarning,
              itemCode: 'BC-MISS-1',
              itemName: 'صنف بدون باركود',
              status: kDqOpen,
            ),
          ],
        ),
        pollInterval: const Duration(hours: 1),
      ),
      width: kLiveContentWidth,
    );
    final rowChip = find.byKey(const ValueKey('dq_row_type_chip_mb1'));
    expect(rowChip, findsOneWidget);
    final textFinder =
        find.descendant(of: rowChip, matching: find.byType(Text)).first;
    expect(tester.widget<Text>(textFinder).data, 'باركود ناقص');
    expect(_valueIsOneLine(tester, textFinder), isTrue);
    expect(tester.getSize(rowChip).height, lessThanOrEqualTo(40.0));
    expect(find.byKey(const ValueKey('dq_row_type_strip_mb1')), findsOneWidget);
  });

  testWidgets('التأثير keeps the compact amount on one line', (tester) async {
    await _pumpPage(tester, width: kLiveContentWidth);
    final compact = CurrencyFormatter.formatCompactEGP(401000);
    expect(compact, contains(CurrencyFormatter.scaleJoiner));
    expect(compact.split(' ').last, 'ج.م');

    final chip = find.byKey(const ValueKey('dq_impact_chip_e2'));
    expect(chip, findsOneWidget);
    final amount = find.descendant(of: chip, matching: find.byType(Text));
    expect(amount, findsOneWidget);
    expect(tester.widget<Text>(amount).data, compact);
    expect(tester.widget<Text>(amount).maxLines, 1);
    expect(_valueIsOneLine(tester, amount), isTrue);
  });

  testWidgets('load failure shows an Arabic error state, never the raw error',
      (tester) async {
    await pumpErrors(
      tester,
      DataQualityScreen(
        dataSource: _FailingSource(),
        pollInterval: const Duration(hours: 1),
      ),
      width: 1280,
    );
    expect(find.byKey(const ValueKey('dq_error')), findsOneWidget);
    expect(find.text('تعذر تحميل الأخطاء'), findsOneWidget);
    expect(find.text('إعادة المحاولة'), findsOneWidget);
    expect(find.textContaining('boom'), findsNothing);
    expect(find.textContaining('Exception'), findsNothing);
  });
}

class _FailingSource implements DataQualityDataSource {
  @override
  Future<DataQualitySummary> summary() async =>
      throw Exception('boom: socket closed');

  @override
  Future<List<DataQualityIssue>> issues(DataQualityFilter f) async =>
      throw Exception('boom: socket closed');

  @override
  Future<DataQualityIssue> updateStatus(
          String id, String status, String reason) async =>
      throw Exception('boom');
}
