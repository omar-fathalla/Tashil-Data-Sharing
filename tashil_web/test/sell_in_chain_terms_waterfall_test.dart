import 'dart:io';

import 'package:flutter/material.dart';
import 'package:tashil_web/core/design/components/tashil_status_tag.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/core/data/app_cache.dart';
import 'package:tashil_web/core/network/api_client.dart';
import 'package:tashil_web/core/theme/app_theme.dart';
import 'package:tashil_web/features/cpfr_replenishment/domain/cpfr_models.dart';
import 'package:tashil_web/features/sell_out_analytics/presentation/screens/sell_in_explorer_screen.dart';
import 'package:tashil_web/features/sell_out_analytics/presentation/widgets/chain_default_terms_note.dart';
import 'package:tashil_web/features/sell_out_analytics/presentation/widgets/sell_in_price_waterfall_card.dart';

import 'oos_m3_support.dart';
import 'support/sell_in_waterfall_fixture.dart';

class _WaterfallApi extends ApiClient {
  _WaterfallApi(this.response) : super(tenantId: 'tenant-adeco');
  final SellInExplorerResponse response;

  @override
  Future<SellInExplorerResponse> getSellInRecords({
    String? chain,
    int? year,
    int? month,
    String? region,
    String? sector,
    String? brand,
    String? query,
    int limit = 250,
    int offset = 0,
    bool cacheable = true,
  }) async =>
      response;
}

Future<void> _pump(WidgetTester tester, ApiClient api) async {
  tester.view.physicalSize = const Size(1600, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.light(),
    home: Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(body: SellInExplorerScreen(apiClient: api)),
    ),
  ));
  await tester.pumpAndSettle();
}

/// The card alone at a page content width, in the 250dp-sidebar shell, with the real Cairo font.
Future<void> _pumpCard(WidgetTester tester, double viewport, SellInExplorerResponse data, {bool loading = false}) async {
  tester.view.physicalSize = Size(viewport, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.light(),
    locale: const Locale('ar'),
    supportedLocales: const [Locale('ar'), Locale('en')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    home: Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        body: Row(children: [
          const SizedBox(width: 250),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: SellInPriceWaterfallCard(data: data, chainLabel: (c) => c, loading: loading),
            ),
          ),
        ]),
      ),
    ),
  ));
  await tester.pump();
}

String _value(WidgetTester tester, String key) =>
    tester.widget<Text>(find.byKey(ValueKey('sellin_waterfall_${key}_value'))).data!;

String _badge(WidgetTester tester, String key) => tester
    .widget<Text>(find.descendant(
        of: find.byKey(ValueKey('sellin_waterfall_${key}_badge')), matching: find.byType(Text)))
    .data!;

String _tooltip(WidgetTester tester, String key) => tester
    .widget<Tooltip>(find.ancestor(of: find.byKey(ValueKey('sellin_waterfall_$key')), matching: find.byType(Tooltip)).first)
    .message!;

const _labels = [
  'السعر الرسمي',
  'خصم الفاتورة',
  'الفاتورة المتوقعة',
  'فروق التنفيذ',
  'بلا سعر رسمي',
  'صافي التوريد',
  'الضريبة',
  'الفواتير',
  'الصافي الفعلي',
  'خصم إضافي',
  'الصافي بعد الخصم',
];

const _chipKeys = [
  'official', 'invoice', 'expected', //
  'execution', 'unpriced', 'net', 'vat', 'invoices', //
  'rebate_net', 'extra', 'net_after_rebate',
];

void main() {
  setUp(AppCache.clear);

  test('SellInExplorerResponse parses the expected invoice, off-invoice rebate, execution and chain terms', () {
    final r = SellInExplorerResponse.fromJson({
      'total_value_egp': 140.0,
      'total_net_excl_vat_egp': 140.0,
      'total_official_list_excl_vat_egp': 100.0,
      'total_invoice_discount_egp': 10.0,
      'total_extra_chain_discount_egp': 4.5,
      'total_off_invoice_rebate_egp': 4.5,
      'total_net_after_rebate_egp': 135.5,
      'total_expected_net_egp': 90.0,
      'total_execution_difference_egp': 0.0,
      'total_other_difference_egp': 0.0,
      'total_unpriced_net_egp': 50.0,
      'invoice_discount_pct': 10.0,
      'extra_discount_pct': 5.0,
      'terms_averaged': false,
      'vat_rate_pct': 14.0,
      'chain_terms': [
        {'chain': 'fathalla', 'saved': true, 'invoice_discount_pct': 10, 'extra_discount_pct': 5, 'vat_rate_pct': 14,
          'off_invoice_rebate_egp': 4.5},
      ],
    });
    expect(r.totalExpectedNetEgp, 90.0);
    expect(r.totalOffInvoiceRebateEgp, 4.5);
    expect(r.totalNetAfterRebateEgp, 135.5);
    expect(r.chainTerms.single.offInvoiceRebateEgp, 4.5);
    expect(r.totalUnpricedNetEgp, 50.0);
    expect(r.extraDiscountPct, 5.0);
    expect(r.termsAveraged, isFalse);
    expect(r.chainTerms.single.saved, isTrue);
    expect(r.chainTerms.single.extraDiscountPct, 5.0);
  });

  test('older payloads still add up: the whole list − net gap is the execution difference', () {
    final r = SellInExplorerResponse.fromJson({
      'total_value_egp': 900.0,
      'total_official_list_excl_vat_egp': 1000.0,
      'total_discount_granted_egp': 100.0,
    });
    expect(r.vatRatePct, 14.0);
    expect(r.totalExpectedNetEgp, 1000.0);
    expect(r.totalExecutionDifferenceEgp, 100.0);
    expect(r.totalUnpricedNetEgp, 0.0);
    expect(r.invoiceDiscountPct, 0.0);
  });

  test('older payloads without the rebate keys fall back to the extra discount', () {
    final r = SellInExplorerResponse.fromJson({
      'total_net_excl_vat_egp': 90.0,
      'total_official_list_excl_vat_egp': 100.0,
      'total_invoice_discount_egp': 10.0,
      'total_extra_chain_discount_egp': 4.5,
      'total_expected_net_egp': 90.0,
    });
    expect(r.totalOffInvoiceRebateEgp, 4.5);
    expect(r.totalNetAfterRebateEgp, 85.5);
  });

  test('expected carton price = list × (1 − invoice) only; the extra discount is after the invoice', () {
    final rows = {for (final r in demoRecords) r.recordId: r};
    expect(rows['a']!.expectedCartonExclVatEgp, 90.0);
    expect(rows['a']!.expectedNetAfterRebateCartonExclVatEgp, closeTo(85.5, 1e-9));
    expect(rows['f']!.expectedCartonExclVatEgp, 90.0);
    expect(rows['f']!.expectedNetAfterRebateCartonExclVatEgp, 90.0);
    expect(rows['e']!.expectedCartonExclVatEgp, 0.0);
  });

  test('demo fixture reconciles like the backend card', () {
    for (final d in [demoWaterfallResponse(demoAllChains), demoWaterfallResponse(demoFathalla)]) {
      int c(double v) => (v * 100).round();
      expect(c(d.totalOfficialListExclVatEgp) - c(d.totalInvoiceDiscountEgp), c(d.totalExpectedNetEgp));
      expect(c(d.totalNetExclVatEgp) - c(d.totalOffInvoiceRebateEgp), c(d.totalNetAfterRebateEgp));
      expect(c(d.totalExpectedNetEgp) - c(d.totalExecutionDifferenceEgp) + c(d.totalUnpricedNetEgp),
          c(d.totalNetExclVatEgp));
      expect(c(d.totalNetExclVatEgp) + c(d.totalVat14Egp), c(d.totalGrossInclVatEgp));
    }
  });

  test('CPFR payload carries the matched factory cost excl. VAT', () {
    expect(
        CPFRDashboardModel.fromJson({
          'matched_sell_out_factory_cost_egp': 114.0,
          'matched_sell_out_factory_cost_excl_vat_egp': 100.0,
        }).matchedSellOutFactoryCostExclVatEgp,
        100.0);
    expect(
        CPFRDashboardModel.fromJson({
          'matched_sell_out_factory_cost_egp': 114.0,
        }).matchedSellOutFactoryCostExclVatEgp,
        114.0);
  });

  testWidgets('one chain: badges show the saved terms exactly (extra 5%, not 4.5% of official)', (tester) async {
    await _pump(tester, _WaterfallApi(demoWaterfallResponse(demoFathalla)));
    expect(find.byKey(const ValueKey('sellin_waterfall_row_settings')), findsOneWidget);
    expect(find.byKey(const ValueKey('sellin_waterfall_row_actual')), findsOneWidget);
    expect(find.byKey(const ValueKey('sellin_waterfall_row_after_invoice')), findsOneWidget);
    for (final l in _labels) {
      expect(find.text(l), findsWidgets, reason: 'missing $l');
    }
    expect(find.text('فروق أخرى'), findsNothing);
    expect(_badge(tester, 'invoice'), '10%');
    expect(_badge(tester, 'extra'), '5%');
    expect(_badge(tester, 'vat'), '14%');
    expect(find.text('fathalla • إعدادات محفوظة'), findsNothing); // chain names are localised
    expect(find.text('فتح الله • إعدادات محفوظة'), findsOneWidget);
    // Amounts in M; the full value is in the tooltip.
    expect(_value(tester, 'official'), contains('80'));
    expect(_value(tester, 'official'), contains('M'));
    expect(_tooltip(tester, 'expected'), contains('72,000,000.00'));
    expect(_tooltip(tester, 'expected'), isNot(contains('الخصم الإضافي')));
    expect(_tooltip(tester, 'extra'), contains(SellInPriceWaterfallCard.rebateExplanation));
    expect(_tooltip(tester, 'extra'), contains('3,600,000.00'));
    expect(find.text('أعلى من المتوقع'), findsNothing);
    // Saved terms: no default-terms note.
    expect(find.byKey(const ValueKey('chain_default_terms_note')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('invoices at K × (1 − invoice) are not an execution difference', (tester) async {
    await _pump(tester, _WaterfallApi(demoWaterfallResponse(demoFathalla, records: [demoRecords.first], cases: 1, units: 10)));
    expect(find.text('أعلى من المتوقع'), findsNothing);
    final diff = tester.widget(find.byKey(const ValueKey('sellin_record_expected_carton_diff')));
    expect(diff is Text ? diff.data : (diff as TashilStatusTag).label, 'مطابق');
    if (diff is TashilStatusTag) expect(diff.tone, isNot(TashilStatusTone.error));
    expect(tester.takeException(), isNull);
  });

  testWidgets('no extra discount anywhere: the after-invoice row is hidden', (tester) async {
    await _pumpCard(tester, 1280, demoWaterfallResponse(const [DemoChain('gomla', 1000, saved: true)]));
    expect(find.byKey(const ValueKey('sellin_waterfall_row_after_invoice')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a chain with no saved terms shows the default-terms note', (tester) async {
    await _pump(tester, _WaterfallApi(demoWaterfallResponse(const [DemoChain('gomla', 1000)])));
    final note = find.byKey(const ValueKey('chain_default_terms_note'));
    expect(note, findsOneWidget);
    expect(find.descendant(of: note, matching: find.textContaining('مفيش خصومات متسجلة للسلسلة دي—بنستخدم الافتراضي')),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('two chains with their own saved terms and one without: the note names only the default one',
      (tester) async {
    await _pump(tester, _WaterfallApi(demoWaterfallResponse(demoAllChains)));
    final note = find.byKey(const ValueKey('chain_default_terms_note'));
    expect(note, findsOneWidget);
    final text = ChainDefaultTermsNote.messageFor(const ['gomla']);
    expect(find.descendant(of: note, matching: find.text(text)), findsOneWidget);
    expect(text, contains('جملة ماركت'));
    expect(text, isNot(contains('فتح الله')));
    expect(text, isNot(contains('كارفور')));
    expect(tester.takeException(), isNull);
  });

  testWidgets('all chains: weighted «متوسط» badges with the per-chain breakdown in the tooltip', (tester) async {
    final data = demoWaterfallResponse(demoAllChains);
    await _pump(tester, _WaterfallApi(data));
    expect(_badge(tester, 'invoice'), 'متوسط ${SellInPriceWaterfallCard.pct(data.invoiceDiscountPct, decimals: 1)}');
    expect(_tooltip(tester, 'invoice'), contains(SellInPriceWaterfallCard.pct(data.invoiceDiscountPct)));
    expect(_badge(tester, 'extra'), startsWith('متوسط '));
    expect(find.text('كل السلاسل • كل سلسلة بإعداداتها'), findsOneWidget);
    final tip = _tooltip(tester, 'extra');
    expect(tip, contains('فتح الله: 5%'));
    expect(tip, contains('جملة ماركت: 0% (افتراضي)'));
    expect(tip, contains('كارفور: 2%'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('execution differences can be negative (rows invoiced above expected)', (tester) async {
    await _pump(
        tester, _WaterfallApi(demoWaterfallResponse(const [DemoChain('fathalla', 100, extraPct: 5, saved: true, execution: -15)])));
    expect(find.text('أعلى من المتوقع'), findsOneWidget);
    expect(_value(tester, 'execution'), contains('\u2212'));
    expect(_value(tester, 'net'), contains('105'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('loading shows skeletons instead of amounts', (tester) async {
    await _pumpCard(tester, 1280, demoWaterfallResponse(demoFathalla), loading: true);
    expect(find.byKey(const ValueKey('sell_in_waterfall_skeleton')), findsNWidgets(_chipKeys.length));
    expect(find.byKey(const ValueKey('sellin_waterfall_net_value')), findsNothing);
  });

  group('layout with the real Cairo font', () {
    setUpAll(loadOosFonts);

    for (final width in const [1024.0, 1280.0, 1440.0]) {
      for (final entry in {'all chains': demoAllChains, 'one chain': demoFathalla}.entries) {
        testWidgets('no clipped label or amount @$width (${entry.key})', (tester) async {
          await _pumpCard(tester, width, demoWaterfallResponse(entry.value));
          final strip = find.byKey(const ValueKey('sellin_waterfall_strip'));
          final stripRect = tester.getRect(strip);
          final chipRects = <Rect>[];
          for (final key in _chipKeys) {
            final chip = find.byKey(ValueKey('sellin_waterfall_$key'));
            final r = tester.getRect(chip);
            expect(r.left, greaterThanOrEqualTo(stripRect.left - 0.5), reason: '$key clipped');
            expect(r.right, lessThanOrEqualTo(stripRect.right + 0.5), reason: '$key clipped');
            for (final other in chipRects) {
              expect(r.overlaps(other.deflate(0.5)), isFalse, reason: '$key overlaps another step');
            }
            chipRects.add(r);
            for (final p in tester.renderObjectList<RenderParagraph>(find.descendant(of: chip, matching: find.byType(RichText)))) {
              expect(p.didExceedMaxLines, isFalse, reason: '$key: "${p.text.toPlainText()}" ellipsized');
            }
          }
          // Wide enough: each row stays on one line, all with the row label beside the chips.
          if (width >= 1280) {
            bool oneLine(Iterable<Rect> rs) => rs.every((r) => (r.top - rs.first.top).abs() < 1);
            expect(oneLine(chipRects.take(3)), isTrue);
            expect(oneLine(chipRects.skip(3).take(5)), isTrue);
            expect(oneLine(chipRects.skip(8)), isTrue);
            expect(chipRects[3].right, closeTo(chipRects[0].right, 1), reason: 'row 2 fell back to stacked label');
            expect(chipRects[8].right, closeTo(chipRects[0].right, 1), reason: 'row 3 fell back to stacked label');
          }
          expect(tester.takeException(), isNull);
        });
      }
    }
  });

  testWidgets('records table: expected carton price and its difference vs actual', (tester) async {
    await _pump(
        tester,
        _WaterfallApi(demoWaterfallResponse(demoFathalla, records: demoRecords, cases: 6, units: 60)));
    expect(find.byKey(const ValueKey('sellin_expected_carton_header')), findsOneWidget);
    final expected = tester.widgetList<Text>(find.byKey(const ValueKey('sellin_record_expected_carton'))).map((t) => t.data).toList();
    final diffs = tester
        .widgetList(find.byKey(const ValueKey('sellin_record_expected_carton_diff')))
        .map((w) => w is Text ? w.data! : (w as TashilStatusTag).label)
        .toList();
    expect(expected.first, contains('90.00'));
    expect(expected.contains('—'), isTrue); // unpriced row
    expect(diffs.first, 'مطابق');
    expect(diffs[1], contains('10.00'));
    expect(diffs[1], contains('\u2212'));
    expect(diffs[2], contains('4.50'));
    expect(diffs[3], contains('+15.00'));
    expect(tester.takeException(), isNull);
  });

  group('TDS-20 price-list coverage', () {
    // Synthetic: 600,000 official, 10% invoice; 3% execution; months before the list carry 800,000.
    const covered = DemoChain('fathalla', 600000, saved: true, execution: 16200, unpriced: 4000, beforeList: 800000);
    SellInExplorerResponse partial({List<DemoChain> chains = const [covered]}) =>
        demoWaterfallResponse(chains, cases: 40, units: 400, priceListEffectiveFrom: '2026-08-01');

    // First line of a chip's tooltip is the full amount: «1,234.50 ج.م».
    double amount(WidgetTester tester, String key) {
      final first = _tooltip(tester, key).split('\n').first;
      return double.parse(RegExp(r'[\d,]+\.\d+').firstMatch(first)!.group(0)!.replaceAll(',', ''));
    }

    int cents(double v) => (v * 100).round();

    test('payload parsing: the new fields default to 0 / "" / false on an older backend', () {
      final old = SellInExplorerResponse.fromJson({'total_net_excl_vat_egp': 100.0});
      expect(old.totalBeforePriceListNetEgp, 0.0);
      expect(old.priceListEffectiveFrom, '');
      expect(old.priceListPartial, isFalse);
      expect(old.hasBeforePriceListNet, isFalse);
      expect(old.coveredNetEgp, 100.0);
      final r = SellInExplorerResponse.fromJson({
        'total_net_excl_vat_egp': 535.5,
        'total_before_price_list_net_egp': 230.0,
        'price_list_effective_from': '2026-08-01',
        'price_list_partial': true,
        'chain_terms': [
          {'chain': 'fathalla', 'before_price_list_net_egp': 230.0},
          {'chain': 'gomla'},
        ],
      });
      expect(r.totalBeforePriceListNetEgp, 230.0);
      expect(r.priceListEffectiveFrom, '2026-08-01');
      expect(r.hasBeforePriceListNet, isTrue);
      expect(r.coveredNetEgp, 305.5);
      expect(r.chainTerms.first.beforePriceListNetEgp, 230.0);
      expect(r.chainTerms.last.beforePriceListNetEgp, 0.0);
    });

    testWidgets('nothing before the list: the card is the one it always was', (tester) async {
      await _pumpCard(tester, 1280, demoWaterfallResponse(demoFathalla, priceListEffectiveFrom: '2026-08-01'));
      expect(find.byKey(const ValueKey('sellin_waterfall_row_before_list')), findsNothing);
      expect(find.byKey(const ValueKey('sellin_waterfall_before_list_note')), findsNothing);
      expect(find.byKey(const ValueKey('sellin_waterfall_price_list_from')), findsNothing);
      expect(find.text('قبل قائمة الأسعار'), findsNothing);
      expect(find.text(SellInPriceWaterfallCard.beforeListNote), findsNothing);
      expect(find.byKey(const ValueKey('sellin_waterfall_net_covered')), findsNothing);
      // صافي التوريد, الضريبة and الفواتير are still in the «الفعلي» row.
      for (final k in ['net', 'vat', 'invoices']) {
        expect(
            find.descendant(
                of: find.byKey(const ValueKey('sellin_waterfall_row_actual')),
                matching: find.byKey(ValueKey('sellin_waterfall_$k'))),
            findsOneWidget,
            reason: k);
      }
      // A backend that flags partial but sends 0 is treated as «nothing before the list».
      final flaggedZero = SellInExplorerResponse.fromJson({
        'total_net_excl_vat_egp': 100.0,
        'price_list_partial': true,
        'total_before_price_list_net_egp': 0.0,
      });
      expect(flaggedZero.hasBeforePriceListNet, isFalse);
    });

    testWidgets('months before the list: new row, note, covered-from tag, and the sums add up', (tester) async {
      final data = partial();
      await _pumpCard(tester, 1280, data);

      // «الفعلي» now ends at the covered net; the all-months row carries net / VAT / invoices.
      final actual = find.byKey(const ValueKey('sellin_waterfall_row_actual'));
      final beforeRow = find.byKey(const ValueKey('sellin_waterfall_row_before_list'));
      expect(beforeRow, findsOneWidget);
      expect(find.descendant(of: actual, matching: find.byKey(const ValueKey('sellin_waterfall_net_covered'))),
          findsOneWidget);
      expect(find.descendant(of: actual, matching: find.text('صافي الشهور المغطاة بقائمة الأسعار')), findsOneWidget);
      for (final k in ['covered_in', 'before_list', 'net', 'vat', 'invoices']) {
        expect(find.descendant(of: beforeRow, matching: find.byKey(ValueKey('sellin_waterfall_$k'))), findsOneWidget,
            reason: '$k belongs to the all-months row');
      }
      expect(find.descendant(of: actual, matching: find.byKey(const ValueKey('sellin_waterfall_net'))), findsNothing);
      expect(find.descendant(of: beforeRow, matching: find.text('قبل قائمة الأسعار')), findsOneWidget);
      expect(find.descendant(of: beforeRow, matching: find.text('صافي الشهور المغطاة')), findsOneWidget);

      // Note + info tag (design-system TashilStatusTag, info tone).
      expect(find.text('قبل قائمة الأسعار — مش محسوب في الفرق'), findsOneWidget);
      final tag = tester.widget<TashilStatusTag>(find.byKey(const ValueKey('sellin_waterfall_price_list_from')));
      expect(tag.label, 'قائمة الأسعار سارية من أغسطس 2026');
      expect(tag.tone, TashilStatusTone.info);

      // The numbers on screen add up to the piastre.
      final expected = amount(tester, 'expected');
      final execution = amount(tester, 'execution');
      final unpriced = amount(tester, 'unpriced');
      final coveredNet = amount(tester, 'net_covered');
      final coveredIn = amount(tester, 'covered_in');
      final before = amount(tester, 'before_list');
      final net = amount(tester, 'net');
      final vat = amount(tester, 'vat');
      final invoices = amount(tester, 'invoices');
      expect(cents(expected) - cents(execution) + cents(unpriced), cents(coveredNet));
      expect(cents(coveredIn), cents(coveredNet));
      expect(cents(coveredNet) + cents(before), cents(net));
      expect(cents(net) + cents(vat), cents(invoices));
      expect(cents(amount(tester, 'official')) - cents(amount(tester, 'invoice')), cents(expected));
      expect(net, data.totalNetExclVatEgp);
      expect(before, 800000.0);

      // The percent is over the covered expected invoice, not over expected + before-list months.
      expect(_badge(tester, 'execution'), SellInPriceWaterfallCard.pct(execution / expected * 100));
      expect(tester.takeException(), isNull);
    });

    testWidgets('the whole period is before the list: no execution %, the whole net apart', (tester) async {
      const bayt = DemoChain('beet-elgomla', 0, beforeList: 38879000.93);
      await _pumpCard(tester, 1280, partial(chains: const [bayt]));
      expect(find.byKey(const ValueKey('sellin_waterfall_execution_badge')), findsNothing);
      expect(amount(tester, 'expected'), 0.0);
      expect(amount(tester, 'execution'), 0.0);
      expect(amount(tester, 'net_covered'), 0.0);
      expect(amount(tester, 'before_list'), 38879000.93);
      expect(amount(tester, 'net'), 38879000.93);
      expect(find.text(SellInPriceWaterfallCard.beforeListNote), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('several chains: each chain with months before the list is named under the note', (tester) async {
      const a = DemoChain('fathalla', 100000, saved: true, beforeList: 50000);
      const b = DemoChain('gomla', 80000, beforeList: 0);
      const c = DemoChain('carrefour', 60000, saved: true, beforeList: 25000);
      await _pumpCard(tester, 1280, partial(chains: const [a, b, c]));
      final line = tester.widget<Text>(find.byKey(const ValueKey('sellin_waterfall_before_list_by_chain'))).data!;
      // _pumpCard labels a chain by its key.
      expect(line, contains('fathalla'));
      expect(line, contains('carrefour'));
      expect(line, isNot(contains('gomla')), reason: 'a chain with nothing before the list is left out');
      expect(_tooltip(tester, 'before_list'), contains('fathalla: '));
      expect(tester.takeException(), isNull);
    });

    testWidgets('one chain: no per-chain caption (it equals the total)', (tester) async {
      await _pumpCard(tester, 1280, partial());
      expect(find.byKey(const ValueKey('sellin_waterfall_before_list_by_chain')), findsNothing);
    });

    testWidgets('loading: skeletons, no note', (tester) async {
      await _pumpCard(tester, 1280, partial(), loading: true);
      expect(find.byKey(const ValueKey('sellin_waterfall_row_before_list')), findsOneWidget);
      expect(find.byKey(const ValueKey('sellin_waterfall_before_list_note')), findsNothing);
      expect(find.byKey(const ValueKey('sell_in_waterfall_skeleton')), findsWidgets);
    });

    testWidgets('on the Sell-In page the new row renders without errors', (tester) async {
      await _pump(tester, _WaterfallApi(partial()));
      expect(find.byKey(const ValueKey('sellin_waterfall_row_before_list')), findsOneWidget);
      expect(find.text(SellInPriceWaterfallCard.beforeListNote), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    group('layout with the real Cairo font', () {
      setUpAll(loadOosFonts);
      const keys = [
        'official', 'invoice', 'expected', //
        'execution', 'unpriced', 'net_covered', //
        'covered_in', 'before_list', 'net', 'vat', 'invoices',
      ];
      for (final width in const [1024.0, 1280.0, 1440.0]) {
        testWidgets('no clipped chip and a one-line note @$width', (tester) async {
          await _pumpCard(tester, width, partial(chains: const [
            DemoChain('fathalla', 600000, saved: true, execution: 16200, unpriced: 4000, beforeList: 800000),
            DemoChain('gomla', 300000, execution: 9000, beforeList: 250000),
          ]));
          final stripRect = tester.getRect(find.byKey(const ValueKey('sellin_waterfall_strip')));
          final rects = <Rect>[];
          for (final k in keys) {
            final chip = find.byKey(ValueKey('sellin_waterfall_$k'));
            final r = tester.getRect(chip);
            expect(r.left, greaterThanOrEqualTo(stripRect.left - 0.5), reason: '$k clipped');
            expect(r.right, lessThanOrEqualTo(stripRect.right + 0.5), reason: '$k clipped');
            for (final other in rects) {
              expect(r.overlaps(other.deflate(0.5)), isFalse, reason: '$k overlaps another step');
            }
            rects.add(r);
            for (final p in tester.renderObjectList<RenderParagraph>(
                find.descendant(of: chip, matching: find.byType(RichText)))) {
              expect(p.didExceedMaxLines, isFalse, reason: '$k: "${p.text.toPlainText()}" ellipsized');
            }
          }
          final note = tester.getRect(find.byKey(const ValueKey('sellin_waterfall_before_list_note')));
          expect(note.right, lessThanOrEqualTo(stripRect.right + 0.5));
          expect(note.top, greaterThan(rects.skip(6).map((r) => r.bottom).reduce((a, b) => a > b ? a : b) - 1));
          expect(tester.takeException(), isNull);
        });
      }
    });
  });

  test('card file follows the M3 conventions', () {
    final src = File('lib/features/sell_out_analytics/presentation/widgets/sell_in_price_waterfall_card.dart').readAsStringSync();
    expect(RegExp(r'(?<![A-Za-z0-9_])Colors\.').hasMatch(src), isFalse);
    expect(src.contains('purple'), isFalse, reason: 'VAT uses a theme colour role, not violet');
    expect(RegExp(r'fontSize:\s*[\d.]+').hasMatch(src), isFalse);
  });
}
