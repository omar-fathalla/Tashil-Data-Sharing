// TDS-21: a Pricing row whose item was only guessed by name is flagged; a refused guess shows no
// cost or margin. Made-up fixture names.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/core/data/app_cache.dart';
import 'package:tashil_web/core/design/components/tashil_status_tag.dart';
import 'package:tashil_web/core/network/api_client.dart';
import 'package:tashil_web/features/pricing_compliance/presentation/screens/pricing_compliance_screen.dart';

import 'pricing_m3_support.dart';

class _FlaggedApiClient extends PricingShotApiClient {
  @override
  Future<List<PricingComplianceItem>> getPricingCompliance({
    String? chain,
    String? category,
    bool? violationOnly,
    bool? promoOnly,
    int? year,
    int? month,
    int? limit,
    int? offset,
    String? search,
  }) async {
    await super.getPricingCompliance(limit: limit, offset: offset);
    final items = [
      PricingComplianceItem(
        itemCode: 'FGPC-0500-0101',
        skuName: 'صنف مؤكد بالباركود',
        barcode: '6221133011111',
        category: 'منظفات',
        retailerChain: 'fathalla',
        storeName: 'فرع تجريبي',
        actualPrice: 15,
        recommendedPrice: 12,
        factoryUnitCost: 9,
        retailerMarginPct: 40,
        priceDeltaPct: 25,
        violationType: 'price_gouging',
        isPromoActive: false,
        promoUpliftPct: 0,
      ),
      PricingComplianceItem(
        itemCode: 'FGPC-0500-0102',
        skuName: 'صنف اتربط بالاسم',
        barcode: '6221133012222',
        category: 'منظفات',
        retailerChain: 'fathalla',
        storeName: 'فرع تجريبي',
        actualPrice: 15,
        recommendedPrice: 12,
        factoryUnitCost: 9,
        retailerMarginPct: 40,
        priceDeltaPct: 25,
        violationType: 'price_gouging',
        isPromoActive: false,
        promoUpliftPct: 0,
        itemMatchStatus: 'suggested',
      ),
      PricingComplianceItem(
        skuName: 'صنف مرفوض التخمين',
        barcode: '6221133013333',
        category: 'منظفات',
        retailerChain: 'fathalla',
        storeName: 'فرع تجريبي',
        actualPrice: 15,
        recommendedPrice: 0,
        priceDeltaPct: 0,
        violationType: 'compliant',
        isPromoActive: false,
        promoUpliftPct: 0,
        itemMatchStatus: 'suggested',
        suggestedItemCode: 'FGPC-0500-0101',
        suggestedItemName: 'ديفا جارد اقتصادي',
      ),
    ];
    final meta = lastPricingComplianceMeta!;
    lastPricingComplianceMeta = PricingCompliancePageResult(
      items: items,
      totalCount: items.length,
      summaryTotalCount: items.length,
      limit: meta.limit,
      offset: meta.offset,
      compliantCount: 1,
      violationCount: 2,
      complianceRatePct: 33.3,
      avgPromoUpliftPct: 0,
      availableCategories: meta.availableCategories,
    );
    return items;
  }
}

void main() {
  ignoreGoogleFontLoadErrors();
  setUpAll(loadPricingFonts);
  setUp(AppCache.clear);

  test('item match fields parse and default to empty', () {
    final plain = PricingComplianceItem.fromJson({'sku_name': 'x', 'item_code': 'A'});
    expect(plain.itemMatchStatus, '');
    expect(plain.hasUnconfirmedSuggestion, isFalse);
    expect(plain.isNameGuess, isFalse);
    final refused = PricingComplianceItem.fromJson({
      'sku_name': 'x',
      'item_match_status': 'suggested',
      'suggested_item_code': 'FGPC-1',
      'suggested_item_name': 'ديفا',
    });
    expect(refused.hasUnconfirmedSuggestion, isTrue);
    expect(refused.isNameGuess, isFalse);
    expect(PricingComplianceItem.fromJson(refused.toJson()).suggestedItemName, 'ديفا');
  });

  testWidgets('only guessed rows carry the review tag; a refused guess shows no margin', (tester) async {
    await pumpPricing(tester, PricingComplianceScreen(apiClient: _FlaggedApiClient()), width: 1280);

    expect(find.byKey(const ValueKey('pricing_match_flag_6221133011111')), findsNothing,
        reason: 'a barcode match carries no flag');

    final guessed = find.byKey(const ValueKey('pricing_match_flag_6221133012222'));
    expect(guessed, findsOneWidget);
    expect(find.descendant(of: guessed, matching: find.text('مطابق بالاسم')), findsOneWidget);
    expect(tester.widget<TashilStatusTag>(guessed).tone, TashilStatusTone.warning);

    final refused = find.byKey(const ValueKey('pricing_match_flag_6221133013333'));
    expect(refused, findsOneWidget);
    expect(find.descendant(of: refused, matching: find.text('غير مؤكد')), findsOneWidget);

    // Two rows carry a margin line (the barcode match and the name guess); the refused row has none.
    expect(find.textContaining('هامش السلسلة'), findsNWidgets(2));
  });
}
