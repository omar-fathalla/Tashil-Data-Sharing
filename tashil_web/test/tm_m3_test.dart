// Trade Marketing & ROI on playground components: TashilKpiCard KPIs with
// equal heights, «—» for missing YoY/MoM baselines (no fake +0.0%), an empty
// state when there are no expenses, chains from the tenant and the data (no
// hard-coded chain list), Arabic copy only, Tashil dialogs. Real Cairo font;
// made-up fixtures.
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:tashil_web/core/data/app_cache.dart';
import 'package:tashil_web/core/design/components/tashil_kpi_card.dart';
import 'package:tashil_web/core/network/api_client.dart';
import 'package:tashil_web/core/theme/app_theme.dart';
import 'package:tashil_web/core/utils/currency_formatter.dart';
import 'package:tashil_web/core/widgets/m3_button.dart';
import 'package:tashil_web/core/widgets/m3_summary_kpi_card.dart';
import 'package:tashil_web/features/trade_marketing/domain/roi_lift.dart';
import 'package:tashil_web/features/trade_marketing/domain/trade_marketing_models.dart';
import 'package:tashil_web/features/trade_marketing/presentation/screens/trade_marketing_roi_screen.dart';

import 'support/live_viewport.dart';
import 'support/real_fonts.dart';
import 'support/tm_fixture.dart';

Future<void> _pump(WidgetTester tester, double width, Widget page) async {
  tester.view.physicalSize = Size(width, 4000);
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
    home: Directionality(textDirection: TextDirection.rtl, child: Scaffold(body: page)),
  ));
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

Widget _tm({
  bool withLastYear = true,
  bool withExpenses = true,
  bool withPreviousMonth = true,
}) =>
    TradeMarketingRoiScreen(
        apiClient: ApiClient(),
        repository: TmLiveScaleRepo(
          withLastYear: withLastYear,
          withExpenses: withExpenses,
          withPreviousMonth: withPreviousMonth,
        ));

const _kpiKeys = ['tm_kpi_spend', 'tm_kpi_mom', 'tm_kpi_yoy', 'tm_kpi_romi'];

void _expectNoClippedText(WidgetTester tester, Finder scope) {
  for (final e in find.descendant(of: scope, matching: find.byType(RichText)).evaluate()) {
    final p = e.renderObject! as RenderParagraph;
    expect(p.didExceedMaxLines, isFalse, reason: p.text.toPlainText());
  }
}

Future<void> _tab(WidgetTester tester, String label) async {
  await tester.tap(find.text(label));
  for (var i = 0; i < 16; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

/// Every visible text on the page, joined.
String _allText(WidgetTester tester) => find
    .byType(RichText)
    .evaluate()
    .map((e) => (e.widget as RichText).text.toPlainText())
    .join('\n');

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  setUpAll(loadRealCairoFont);
  setUp(AppCache.clear);

  for (final width in const [1280.0, 1024.0]) {
    testWidgets('KPI cards are TashilKpiCard, equal size @$width', (tester) async {
      await _pump(tester, width, _tm());
      expect(tester.takeException(), isNull);
      final ref = tester.getSize(find.byKey(const ValueKey('tm_kpi_spend')));
      for (final k in _kpiKeys) {
        final card = find.byKey(ValueKey(k));
        expect(tester.widget(card), isA<TashilKpiCard>());
        final size = tester.getSize(card);
        expect(size.height, closeTo(ref.height, 0.5), reason: '$k $size vs $ref');
        expect(size.width, closeTo(ref.width, 0.5));
        _expectNoClippedText(tester, card);
      }
      expect(find.byType(M3SummaryKpiCard), findsNothing);
      expect(find.text('49.52${CurrencyFormatter.scaleJoiner}M ج.م'), findsOneWidget);
      expect(find.textContaining('180 نشاطًا'), findsOneWidget);
    });
  }

  testWidgets('no last-year data: «—» + «لا توجد بيانات للعام السابق»', (tester) async {
    await _pump(tester, 1024, _tm(withLastYear: false));
    final value = tester.widget<Text>(find.byKey(const ValueKey('tm_kpi_yoy_value')));
    expect(value.data, '—');
    final detail = tester.widget<Text>(find.byKey(const ValueKey('tm_kpi_yoy_detail')));
    expect(detail.data, 'لا توجد بيانات للعام السابق');
    expect(find.text('لا توجد بيانات للعام السابق'), findsWidgets);
    expect(find.textContaining('% YoY'), findsNothing);
  });

  testWidgets('no expenses: empty state, «—» KPIs and no fake +0', (tester) async {
    await _pump(tester, 1024, _tm(withExpenses: false));
    expect(tester.widget<Text>(find.byKey(const ValueKey('tm_kpi_spend_value'))).data, '—');
    expect(tester.widget<Text>(find.byKey(const ValueKey('tm_kpi_mom_value'))).data, '—');
    expect(tester.widget<Text>(find.byKey(const ValueKey('tm_kpi_mom_detail'))).data, 'لا توجد حملات للمقارنة');
    expect(tester.widget<Text>(find.byKey(const ValueKey('tm_kpi_romi_value'))).data, '—');
    expect(find.textContaining('+0'), findsNothing);
    expect(find.textContaining('+0.0%'), findsNothing);
    expect(find.byKey(const ValueKey('tm_empty')), findsOneWidget);
    expect(find.text('مفيش مصروفات تسويقية مسجلة'), findsOneWidget);
    expect(find.byKey(const ValueKey('tm_empty_add')), findsOneWidget);
    // Export / print have nothing to export.
    final export = tester.widget<ButtonStyleButton>(find.byKey(const ValueKey('btn_export_roi_excel')));
    expect(export.onPressed, isNull);

    await _tab(tester, 'سجل المصروفات');
    expect(find.byKey(const ValueKey('tm_empty')), findsOneWidget);
    await _tab(tester, 'تحليل الأنشطة');
    expect(find.byKey(const ValueKey('tm_category_empty')), findsOneWidget);
  });

  testWidgets('campaigns without previous-month sales: MoM «—» + «لا توجد بيانات للمقارنة»', (tester) async {
    await _pump(tester, 1024, _tm(withPreviousMonth: false));
    expect(tester.widget<Text>(find.byKey(const ValueKey('tm_kpi_mom_value'))).data, '—');
    expect(tester.widget<Text>(find.byKey(const ValueKey('tm_kpi_mom_detail'))).data, 'لا توجد بيانات للمقارنة');
    expect(find.textContaining('+0.0% عن الشهر السابق'), findsNothing);
  });

  testWidgets('matrix and ledger are TashilDataTables; long text wraps', (tester) async {
    await _pump(tester, 1280, _tm());
    expect(find.byKey(const ValueKey('tm_matrix_table')), findsOneWidget);
    await _tab(tester, 'سجل المصروفات');
    expect(find.byKey(const ValueKey('tm_ledger_table')), findsOneWidget);
    final title = find.text(tmLongCampaignTitle).first;
    expect(tester.widget<Text>(title).maxLines, 3);
    expect(tester.takeException(), isNull);
  });

  testWidgets('category cards: equal-height grid, nothing clipped', (tester) async {
    await _pump(tester, 1024, _tm());
    await _tab(tester, 'تحليل الأنشطة');
    expect(find.byKey(const ValueKey('tm_category_grid')), findsOneWidget);
    final hs = find
        .byWidgetPredicate((w) =>
            w.key is ValueKey<String> &&
            (w.key as ValueKey<String>).value.startsWith('tm_cat_') &&
            !(w.key as ValueKey<String>).value.startsWith('tm_cat_value_'))
        .evaluate()
        .map((e) => tester.getSize(find.byWidget(e.widget)).height)
        .toSet();
    expect(hs.length, 1, reason: 'unequal heights $hs');
    _expectNoClippedText(tester, find.byKey(const ValueKey('tm_category_grid')));
  });

  test('Arabic plural for activities', () {
    expect(tmActivitiesCount(1), 'نشاط واحد');
    expect(tmActivitiesCount(2), 'نشاطان');
    expect(tmActivitiesCount(5), '5 أنشطة');
    expect(tmActivitiesCount(30), '30 نشاطًا');
    expect(tmActivitiesCount(300), '300 نشاط');
  });

  test('chains come from the tenant and the data, never a hard-coded list', () {
    final registered = [
      RetailChainModel(chainId: '1', displayName: 'أسواق فتح الله (Fathalla Market)', code: 'fathalla'),
      RetailChainModel(chainId: '2', displayName: 'سعودي ماركت (Seoudi)', code: 'seoudi'),
    ];
    final expenses = [
      MarketingExpenseItem(
        id: 'a',
        year: 2026,
        month: 1,
        chainName: 'Fathalla',
        category: MarketingExpenseCategory.floorRental,
        brandName: '',
        campaignTitle: 'x',
        vendorOrAgency: '',
        amountEgp: 1,
        notes: '',
        createdAt: DateTime(2026),
      ),
      MarketingExpenseItem(
        id: 'b',
        year: 2026,
        month: 1,
        chainName: 'Kazyon',
        category: MarketingExpenseCategory.floorRental,
        brandName: '',
        campaignTitle: 'y',
        vendorOrAgency: '',
        amountEgp: 1,
        notes: '',
        createdAt: DateTime(2026),
      ),
    ];
    final options = tmChainOptions(registered, expenses);
    expect(options.map((o) => o.key), ['fathalla', 'seoudi', 'kazyon']);
    expect(options.first.label, 'أسواق فتح الله');
    for (final hardCoded in ['gomla', 'beetelgomla', 'elwakala', 'zahran', 'metro']) {
      expect(options.any((o) => o.key == hardCoded), isFalse, reason: hardCoded);
    }
  });

  testWidgets('header, sections and KPI cards stay inside 1280-with-sidebar content; Arabic only', (tester) async {
    await _pump(tester, kLiveContentWidth, _tm());
    expect(tester.takeException(), isNull);
    expect(find.byType(M3PageHeader), findsNothing);
    expect(find.text('التسويق التجاري والعائد'), findsOneWidget);
    final romi = tester.getRect(find.byKey(const ValueKey('tm_kpi_romi')));
    expect(romi.right, lessThanOrEqualTo(kLiveContentWidth + 0.5));
    expect(romi.left, greaterThanOrEqualTo(-0.5));
    final text = _allText(tester);
    for (final english in [
      'Trade Marketing',
      'ROI & Growth Matrix',
      'Campaigns & Expense Ledger',
      'Activity & Brand Analytics',
      'Retail Chain',
      'Add Expense',
      'CSV Template',
      'ROI Simulator',
      'Export Excel',
      'Print PDF',
      'All Chains',
      'Fathalla',
    ]) {
      expect(text.contains(english), isFalse, reason: 'English label on the page: $english');
    }
  });

  testWidgets('ROMI method tooltip appears on card hover', (tester) async {
    await _pump(tester, kLiveContentWidth, _tm());
    final tooltip = tester.widget<Tooltip>(find
        .ancestor(of: find.byKey(const ValueKey('tm_kpi_romi_value')), matching: find.byType(Tooltip))
        .first);
    expect(tooltip.message, kRoiLiftMethodExplainerAr);
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: tester.getCenter(find.byKey(const ValueKey('tm_kpi_romi'))));
    addTearDown(gesture.removePointer);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('العائد = (مبيعات الشهر الحالي'), findsWidgets);
  });

  testWidgets('ROI simulator: Tashil dialog inside a 1280 viewport, no default budget or chain', (tester) async {
    await _pump(tester, kLiveViewportWidth, _tm());
    await tester.ensureVisible(find.byKey(const ValueKey('btn_roi_simulator')));
    await tester.tap(find.byKey(const ValueKey('btn_roi_simulator')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('dlg_roi_simulator')), findsOneWidget);
    final dialog = find.byType(AlertDialog);
    final rect = tester.getRect(dialog);
    expect(rect.left, greaterThanOrEqualTo(-0.5));
    expect(rect.right, lessThanOrEqualTo(kLiveViewportWidth + 0.5));
    expect(find.text('محاكي العائد التسويقي'), findsOneWidget);
    expect(find.text('اختار السلسلة عشان نحسب التوقع.'), findsOneWidget);
    expect(find.text('100,000'), findsNothing);
  });

  testWidgets('Add expense: no default chain or brand; chain and month required', (tester) async {
    await _pump(tester, kLiveViewportWidth, _tm());
    await tester.ensureVisible(find.byKey(const ValueKey('btn_add_marketing_expense')));
    await tester.tap(find.byKey(const ValueKey('btn_add_marketing_expense')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('tm_expense_form')), findsOneWidget);
    expect(find.text('Diva'), findsNothing);
    expect(find.text('Fathalla'), findsNothing);
    await tester.tap(find.text('حفظ المصروف'));
    await tester.pumpAndSettle();
    expect(find.text('اختار السلسلة'), findsOneWidget);
    expect(find.text('اختار الشهر'), findsOneWidget);
    expect(find.text('اكتب مبلغ أكبر من صفر'), findsOneWidget);
  });
}
