// Data models for the CPFR page (GET /api/v1/analytics/cpfr): Sell-In vs. Cashier Sell-Out per
// month, the running stock balance, SKU × region replenishment, the month-end forecast, brands,
// regions, reps, promotions and returns. Missing numbers stay missing: no field falls back to a
// fabricated constant, and undefined rates are null (shown as «—»).

double _d(Object? v) => (v as num?)?.toDouble() ?? 0.0;
double? _dn(Object? v) => (v as num?)?.toDouble();
int _i(Object? v) => (v as num?)?.toInt() ?? 0;
String _s(Object? v) => v as String? ?? '';
bool _b(Object? v) => v as bool? ?? false;
List<Map<String, dynamic>> _maps(Object? v) => (v as List<dynamic>? ?? const []).whereType<Map<String, dynamic>>().toList();
/// Rows built from chain files carry this team label instead of a rep.
const cpfrChainTeamPlaceholder = 'فريق مبيعات السلاسل';

/// True for an actual rep name: not blank, not the chain-files team label, not «غير محدد».
bool cpfrIsRealRep(String name) {
  final n = name.trim();
  return n.isNotEmpty && n != cpfrChainTeamPlaceholder && n != 'غير محدد';
}

String _rep(Object? v) {
  final n = _s(v).trim();
  return cpfrIsRealRep(n) ? n : '';
}

List<int> _ints(Object? v) => (v as List<dynamic>? ?? const []).whereType<num>().map((e) => e.toInt()).toList();

class ReconciliationMonthModel {
  final int year;
  final int monthNum;
  final String monthEn;
  final String monthAr;
  final String periodStatus;
  final bool hasActualSellOut;
  final int activeSkusCount;
  final double openingStockCases;
  final double openingStockValueEgp;
  final double sellInCases;
  final int sellInUnits;
  final double sellInValueEgp;
  final double sellInGrossInclVatEgp;
  final double sellInVatAmountEgp;
  final int sellOutUnits;
  final double sellOutEstCases;
  final double sellOutValueEgp;
  final double sellOutFactoryCostExclVatEgp;
  final double sellOutFactoryCostInclVatEgp;

  /// POS sales that have a real factory cost (basis of the chain margin).
  final double sellOutValueWithCostEgp;

  /// POS sales with no real factory cost — excluded from cost / margin.
  final double sellOutMissingCostValueEgp;
  final double chainGrossMarginEgp;
  final double chainGrossMarginPct;
  final double monthlyNetCases;
  final double monthlyNetValueEgp;
  final double closingStockCases;
  final double closingStockValueEgp;
  final double inventoryGapEgp;
  final double sellThroughRatePct;
  final int prevYearSellOutUnits;
  final double prevYearSellOutValueEgp;
  final double yoySellOutGrowthPct;
  final String stockHealthStatus;
  final String stockHealthLabelAr;
  final double weightTons;
  final double expectedCases;
  final double expectedValueEgp;

  /// False when either side of the month is 0: sell-through is «—».
  final bool sellThroughDefined;

  /// False for months without both Sell-In and Sell-Out: closing is «—», never frozen.
  final bool closingKnown;
  final bool yoyDefined;
  final bool partial;
  final bool estimated;
  final double sellInGrossEgp;
  final double sellInReturnsEgp;

  /// False when none of the month's Sell-Out has a factory cost (e.g. the
  /// month predates the price list): cost and margin are «—», not 0.
  final bool costAvailable;

  /// Margin and factory cost are shown only for months with costed Sell-Out.
  bool get marginKnown => hasActualSellOut && costAvailable;

  const ReconciliationMonthModel({
    required this.year,
    required this.monthNum,
    this.monthEn = '',
    this.monthAr = '',
    this.periodStatus = '',
    this.hasActualSellOut = false,
    this.activeSkusCount = 0,
    this.openingStockCases = 0.0,
    this.openingStockValueEgp = 0.0,
    required this.sellInCases,
    this.sellInUnits = 0,
    required this.sellInValueEgp,
    this.sellInGrossInclVatEgp = 0.0,
    this.sellInVatAmountEgp = 0.0,
    this.sellOutUnits = 0,
    this.sellOutEstCases = 0.0,
    this.sellOutValueEgp = 0.0,
    this.sellOutFactoryCostExclVatEgp = 0.0,
    this.sellOutFactoryCostInclVatEgp = 0.0,
    this.sellOutValueWithCostEgp = 0.0,
    this.sellOutMissingCostValueEgp = 0.0,
    this.chainGrossMarginEgp = 0.0,
    this.chainGrossMarginPct = 0.0,
    this.monthlyNetCases = 0.0,
    this.monthlyNetValueEgp = 0.0,
    this.closingStockCases = 0.0,
    this.closingStockValueEgp = 0.0,
    this.inventoryGapEgp = 0.0,
    this.sellThroughRatePct = 0.0,
    this.prevYearSellOutUnits = 0,
    this.prevYearSellOutValueEgp = 0.0,
    this.yoySellOutGrowthPct = 0.0,
    this.stockHealthStatus = '',
    this.stockHealthLabelAr = '',
    this.weightTons = 0.0,
    this.expectedCases = 0.0,
    this.expectedValueEgp = 0.0,
    this.sellThroughDefined = false,
    this.closingKnown = false,
    this.yoyDefined = false,
    this.partial = false,
    this.estimated = false,
    this.sellInGrossEgp = 0.0,
    this.sellInReturnsEgp = 0.0,
    this.costAvailable = true,
  });

  factory ReconciliationMonthModel.fromJson(Map<String, dynamic> json) {
    final str = _d(json['sell_through_rate_pct']);
    final closing = _d(json['closing_stock_cases']);
    return ReconciliationMonthModel(
      year: _i(json['year']),
      monthNum: _i(json['month_num']),
      monthEn: _s(json['month_en']),
      monthAr: _s(json['month_ar']),
      periodStatus: _s(json['period_status']),
      hasActualSellOut: _b(json['has_actual_sell_out']),
      activeSkusCount: _i(json['active_skus_count']),
      openingStockCases: _d(json['opening_stock_cases']),
      openingStockValueEgp: _d(json['opening_stock_value_egp']),
      sellInCases: _d(json['sell_in_cases']),
      sellInUnits: _i(json['sell_in_units']),
      sellInValueEgp: _d(json['sell_in_value_egp']),
      sellInGrossInclVatEgp: _d(json['sell_in_gross_incl_vat_egp']),
      sellInVatAmountEgp: _d(json['sell_in_vat_amount_egp']),
      sellOutUnits: _i(json['sell_out_units']),
      sellOutEstCases: _d(json['sell_out_est_cases']),
      sellOutValueEgp: _d(json['sell_out_value_egp']),
      sellOutFactoryCostExclVatEgp: _d(json['sell_out_factory_cost_excl_vat_egp']),
      sellOutFactoryCostInclVatEgp: _d(json['sell_out_factory_cost_incl_vat_egp']),
      sellOutValueWithCostEgp: _d(json['sell_out_value_with_cost_egp']),
      sellOutMissingCostValueEgp: _d(json['sell_out_missing_cost_value_egp']),
      chainGrossMarginEgp: _d(json['chain_gross_margin_egp']),
      chainGrossMarginPct: _d(json['chain_gross_margin_pct']),
      monthlyNetCases: _d(json['monthly_net_cases']),
      monthlyNetValueEgp: _d(json['monthly_net_value_egp']),
      closingStockCases: closing,
      closingStockValueEgp: _d(json['closing_stock_value_egp']),
      inventoryGapEgp: _d(json['inventory_gap_egp']),
      sellThroughRatePct: str,
      prevYearSellOutUnits: _i(json['prev_year_sell_out_units']),
      prevYearSellOutValueEgp: _d(json['prev_year_sell_out_value_egp']),
      yoySellOutGrowthPct: _d(json['yoy_sell_out_growth_pct']),
      stockHealthStatus: _s(json['stock_health_status']),
      stockHealthLabelAr: _s(json['stock_health_label_ar']),
      weightTons: _d(json['weight_tons']),
      expectedCases: _d(json['expected_cases']),
      expectedValueEgp: _d(json['expected_value_egp']),
      // Older payloads without the flags: a non-zero figure is defined.
      sellThroughDefined: json['sell_through_defined'] as bool? ?? str != 0,
      closingKnown: json['closing_known'] as bool? ?? closing != 0,
      yoyDefined: json['yoy_defined'] as bool? ?? _d(json['prev_year_sell_out_value_egp']) > 0,
      partial: _b(json['partial']),
      estimated: _b(json['estimated']),
      sellInGrossEgp: _d(json['sell_in_gross_egp']),
      sellInReturnsEgp: _d(json['sell_in_returns_egp']),
      costAvailable: json['cost_available'] as bool? ?? _d(json['sell_out_value_with_cost_egp']) > 0,
    );
  }
}

class SKUBranchInventoryModel {
  final String itemCode;
  final String barcode;
  final String itemType;
  final String departmentAr;
  final double factoryCartonCost;
  final double officialCartonExclVatEgp;
  final double officialCartonInclVatEgp;
  final double officialUnitInclVatEgp;
  final double avgRetailPosPriceEgp;
  final double retailerMarginPct;
  final String skuName;
  final String brand;
  final String sector;
  final String subCategory;
  final String regionCode;
  final String governorate;
  final String salesRep;
  final int unitsPerCarton;
  final double sellInCases;
  final int sellInUnits;
  final double sellInValueEgp;
  final double sellInGrossInclVatEgp;
  final double matchedSellInCases;
  final double matchedSellInValueEgp;
  final double pendingSellInCases;
  final double pendingSellInValueEgp;
  final int sellOutUnits;
  final double sellOutEstCases;
  final double sellOutValueEgp;
  final double sellOutFactoryCostEgp;
  final double chainGrossMarginEgp;

  /// True when the item has no real factory cost: cost and margin must show "—".
  final bool factoryCostMissing;
  final double returnCases;
  final double returnValueEgp;
  final double estimatedStockCases;
  final int estimatedStockUnits;
  final double estimatedStockValueEgp;
  final double matchedRemainingCases;
  final double matchedRemainingValueEgp;
  final double sellThroughPct;
  final double dailyRunRateCases;
  final double daysOfInventory;
  final String stockStatus;
  final String stockStatusAr;
  final double casePriceEgp;
  final double weightTons;
  final int suggestedPoCases;
  final double suggestedPoValueEgp;
  final double suggestedPoGrossInclVatEgp;
  final double suggestedPoTons;
  final String productKey;
  final String regionLabel;
  final String sectorLabel;
  final bool sellThroughDefined;

  /// False when the row has no Cashier Sell-Out (no daily rate): cover days are «—».
  final bool doiDefined;
  final bool oversold;
  final bool estimated;
  final String estimateReason;

  const SKUBranchInventoryModel({
    this.itemCode = '',
    this.barcode = '',
    this.itemType = '',
    this.departmentAr = '',
    this.factoryCartonCost = 0.0,
    this.officialCartonExclVatEgp = 0.0,
    this.officialCartonInclVatEgp = 0.0,
    this.officialUnitInclVatEgp = 0.0,
    this.avgRetailPosPriceEgp = 0.0,
    this.retailerMarginPct = 0.0,
    required this.skuName,
    this.brand = '',
    this.sector = '',
    this.subCategory = '',
    this.regionCode = '',
    this.governorate = '',
    this.salesRep = '',
    this.unitsPerCarton = 0,
    this.sellInCases = 0.0,
    this.sellInUnits = 0,
    this.sellInValueEgp = 0.0,
    this.sellInGrossInclVatEgp = 0.0,
    this.matchedSellInCases = 0.0,
    this.matchedSellInValueEgp = 0.0,
    this.pendingSellInCases = 0.0,
    this.pendingSellInValueEgp = 0.0,
    this.sellOutUnits = 0,
    this.sellOutEstCases = 0.0,
    this.sellOutValueEgp = 0.0,
    this.sellOutFactoryCostEgp = 0.0,
    this.chainGrossMarginEgp = 0.0,
    this.factoryCostMissing = false,
    this.returnCases = 0.0,
    this.returnValueEgp = 0.0,
    this.estimatedStockCases = 0.0,
    this.estimatedStockUnits = 0,
    this.estimatedStockValueEgp = 0.0,
    this.matchedRemainingCases = 0.0,
    this.matchedRemainingValueEgp = 0.0,
    this.sellThroughPct = 0.0,
    this.dailyRunRateCases = 0.0,
    this.daysOfInventory = 0.0,
    this.stockStatus = '',
    this.stockStatusAr = '',
    this.casePriceEgp = 0.0,
    this.weightTons = 0.0,
    this.suggestedPoCases = 0,
    this.suggestedPoValueEgp = 0.0,
    this.suggestedPoGrossInclVatEgp = 0.0,
    this.suggestedPoTons = 0.0,
    this.productKey = '',
    this.regionLabel = '',
    this.sectorLabel = '',
    this.sellThroughDefined = false,
    this.doiDefined = false,
    this.oversold = false,
    this.estimated = false,
    this.estimateReason = '',
  });

  factory SKUBranchInventoryModel.fromJson(Map<String, dynamic> json) {
    final sku = _s(json['sku_name']);
    final str = _d(json['sell_through_pct']);
    final doi = _d(json['days_of_inventory']);
    return SKUBranchInventoryModel(
      itemCode: _s(json['item_code']),
      barcode: _s(json['barcode']),
      itemType: _s(json['item_type']),
      departmentAr: _s(json['department_ar']),
      factoryCartonCost: _d(json['factory_carton_cost']),
      officialCartonExclVatEgp: _d(json['official_carton_excl_vat_egp']),
      officialCartonInclVatEgp: _d(json['official_carton_incl_vat_egp']),
      officialUnitInclVatEgp: _d(json['official_unit_incl_vat_egp']),
      avgRetailPosPriceEgp: _d(json['avg_retail_pos_price_egp']),
      retailerMarginPct: _d(json['retailer_margin_pct']),
      skuName: sku,
      brand: SmartBrandExtractor.inferBrand(
        sku,
        existingBrand: json['brand'] as String?,
        subCategory: json['sub_category'] as String?,
      ),
      sector: _s(json['sector']),
      subCategory: _s(json['sub_category']),
      regionCode: _s(json['region_code']),
      governorate: _s(json['governorate']),
      salesRep: _rep(json['sales_rep']),
      unitsPerCarton: _i(json['units_per_carton']),
      sellInCases: _d(json['sell_in_cases']),
      sellInUnits: _i(json['sell_in_units']),
      sellInValueEgp: _d(json['sell_in_value_egp']),
      sellInGrossInclVatEgp: _d(json['sell_in_gross_incl_vat_egp']),
      matchedSellInCases: _d(json['matched_sell_in_cases']),
      matchedSellInValueEgp: _d(json['matched_sell_in_value_egp']),
      pendingSellInCases: _d(json['pending_sell_in_cases']),
      pendingSellInValueEgp: _d(json['pending_sell_in_value_egp']),
      sellOutUnits: _i(json['sell_out_units']),
      sellOutEstCases: _d(json['sell_out_est_cases']),
      sellOutValueEgp: _d(json['sell_out_value_egp']),
      sellOutFactoryCostEgp: _d(json['sell_out_factory_cost_egp']),
      chainGrossMarginEgp: _d(json['chain_gross_margin_egp']),
      factoryCostMissing: _b(json['factory_cost_missing']),
      returnCases: _d(json['return_cases']),
      returnValueEgp: _d(json['return_value_egp']),
      estimatedStockCases: _d(json['estimated_stock_cases']),
      estimatedStockUnits: _i(json['estimated_stock_units']),
      estimatedStockValueEgp: _d(json['estimated_stock_value_egp']),
      matchedRemainingCases: _d(json['matched_remaining_cases']),
      matchedRemainingValueEgp: _d(json['matched_remaining_value_egp']),
      sellThroughPct: str,
      dailyRunRateCases: _d(json['daily_run_rate_cases']),
      daysOfInventory: doi,
      stockStatus: _s(json['stock_status']),
      stockStatusAr: _s(json['stock_status_ar']),
      casePriceEgp: _d(json['case_price_egp']),
      weightTons: _d(json['weight_tons']),
      suggestedPoCases: _i(json['suggested_po_cases']),
      suggestedPoValueEgp: _d(json['suggested_po_value_egp']),
      suggestedPoGrossInclVatEgp: _d(json['suggested_po_gross_incl_vat_egp']),
      suggestedPoTons: _d(json['suggested_po_tons']),
      productKey: _s(json['product_key']),
      regionLabel: _s(json['region_label']),
      sectorLabel: _s(json['sector_label']),
      sellThroughDefined: json['sell_through_defined'] as bool? ?? str != 0,
      doiDefined: json['doi_defined'] as bool? ?? doi != 0,
      oversold: _b(json['oversold']),
      estimated: _b(json['estimated']),
      estimateReason: _s(json['estimate_reason']),
    );
  }
}

class BrandForecastModel {
  final String sector;
  final String sectorNameAr;
  final String brand;
  final int activeSkusCount;
  final double actualCases;
  final double actualValueEgp;
  final double expectedCases;
  final double expectedValueEgp;
  final double forecastUpliftEgp;

  /// Actual ÷ expected; null when there is no expected value.
  final double? achievementRatePct;
  final double weightTons;
  final double shareOfTotalPct;

  const BrandForecastModel({
    required this.sector,
    this.sectorNameAr = '',
    required this.brand,
    this.activeSkusCount = 0,
    this.actualCases = 0.0,
    required this.actualValueEgp,
    this.expectedCases = 0.0,
    this.expectedValueEgp = 0.0,
    this.forecastUpliftEgp = 0.0,
    this.achievementRatePct,
    this.weightTons = 0.0,
    this.shareOfTotalPct = 0.0,
  });

  factory BrandForecastModel.fromJson(Map<String, dynamic> json) => BrandForecastModel(
        sector: _s(json['sector']),
        sectorNameAr: _s(json['sector_name_ar']),
        brand: _s(json['brand']),
        activeSkusCount: _i(json['active_skus_count']),
        actualCases: _d(json['actual_cases']),
        actualValueEgp: _d(json['actual_value_egp']),
        expectedCases: _d(json['expected_cases']),
        expectedValueEgp: _d(json['expected_value_egp']),
        forecastUpliftEgp: _d(json['forecast_uplift_egp']),
        achievementRatePct: _dn(json['achievement_rate_pct']),
        weightTons: _d(json['weight_tons']),
        shareOfTotalPct: _d(json['share_of_total_pct']),
      );
}

class RegionPerformanceModel {
  final String regionCode;
  final String governorate;
  final String regionLabel;
  final int recordsCount;
  final double actualCases;
  final double actualValueEgp;
  final double expectedCases;
  final double expectedValueEgp;
  final double? achievementPct;
  final double weightTons;
  final double sharePct;

  const RegionPerformanceModel({
    required this.regionCode,
    this.governorate = '',
    this.regionLabel = '',
    this.recordsCount = 0,
    this.actualCases = 0.0,
    required this.actualValueEgp,
    this.expectedCases = 0.0,
    this.expectedValueEgp = 0.0,
    this.achievementPct,
    this.weightTons = 0.0,
    this.sharePct = 0.0,
  });

  /// The Arabic region name from the backend code table (never the stored governorate).
  String get label => regionLabel.isNotEmpty ? regionLabel : (governorate.isNotEmpty ? governorate : regionCode);

  factory RegionPerformanceModel.fromJson(Map<String, dynamic> json) => RegionPerformanceModel(
        regionCode: _s(json['region_code']),
        governorate: _s(json['governorate']),
        regionLabel: _s(json['region_label']),
        recordsCount: _i(json['records_count']),
        actualCases: _d(json['actual_cases']),
        actualValueEgp: _d(json['actual_value_egp']),
        expectedCases: _d(json['expected_cases']),
        expectedValueEgp: _d(json['expected_value_egp']),
        achievementPct: _dn(json['achievement_pct']),
        weightTons: _d(json['weight_tons']),
        sharePct: _d(json['share_pct']),
      );
}

class SalesRepScorecardModel {
  final String salesRep;
  final String kaOfficer;
  final String salesManager;
  final String regionCode;
  final String governorate;
  final String regionLabel;
  final int servedBranchesCount;
  final int activeSkusCount;
  final int recordsCount;
  final double actualCases;
  final double actualValueEgp;
  final double expectedCases;
  final double expectedValueEgp;
  final double? achievementPct;
  final double weightTons;
  final double promoValueEgp;
  final double promoSharePct;
  final double returnCases;
  final double returnValueEgp;

  /// Returns ÷ gross sales (the Returns page definition); null when gross is 0.
  final double? returnRatePct;
  final double grossValueEgp;
  final double mtValueEgp;
  final double ccValueEgp;

  const SalesRepScorecardModel({
    required this.salesRep,
    this.kaOfficer = '',
    this.salesManager = '',
    this.regionCode = '',
    this.governorate = '',
    this.regionLabel = '',
    this.servedBranchesCount = 0,
    this.activeSkusCount = 0,
    this.recordsCount = 0,
    this.actualCases = 0.0,
    required this.actualValueEgp,
    this.expectedCases = 0.0,
    this.expectedValueEgp = 0.0,
    this.achievementPct,
    this.weightTons = 0.0,
    this.promoValueEgp = 0.0,
    this.promoSharePct = 0.0,
    this.returnCases = 0.0,
    this.returnValueEgp = 0.0,
    this.returnRatePct,
    this.grossValueEgp = 0.0,
    this.mtValueEgp = 0.0,
    this.ccValueEgp = 0.0,
  });

  factory SalesRepScorecardModel.fromJson(Map<String, dynamic> json) => SalesRepScorecardModel(
        salesRep: _rep(json['sales_rep']),
        kaOfficer: _s(json['ka_officer']),
        salesManager: _s(json['sales_manager']),
        regionCode: _s(json['region_code']),
        governorate: _s(json['governorate']),
        regionLabel: _s(json['region_label']),
        servedBranchesCount: _i(json['served_branches_count']),
        activeSkusCount: _i(json['active_skus_count']),
        recordsCount: _i(json['records_count']),
        actualCases: _d(json['actual_cases']),
        actualValueEgp: _d(json['actual_value_egp']),
        expectedCases: _d(json['expected_cases']),
        expectedValueEgp: _d(json['expected_value_egp']),
        achievementPct: _dn(json['achievement_pct']),
        weightTons: _d(json['weight_tons']),
        promoValueEgp: _d(json['promo_value_egp']),
        promoSharePct: _d(json['promo_share_pct']),
        returnCases: _d(json['return_cases']),
        returnValueEgp: _d(json['return_value_egp']),
        returnRatePct: _dn(json['return_rate_pct']),
        grossValueEgp: _d(json['gross_value_egp']),
        mtValueEgp: _d(json['mt_value_egp']),
        ccValueEgp: _d(json['cc_value_egp']),
      );
}

class ReturnItemSummaryModel {
  final String itemName;
  final String brand;
  final String sector;
  final String regionCode;
  final String governorate;
  final String regionLabel;
  final String salesRep;
  final String productKey;
  final double returnCases;
  final double returnValueEgp;
  final double grossValueEgp;

  /// Returns ÷ gross sales of the same SKU and region; null when gross is 0.
  final double? returnRatePct;

  const ReturnItemSummaryModel({
    required this.itemName,
    this.brand = '',
    this.sector = '',
    this.regionCode = '',
    this.governorate = '',
    this.regionLabel = '',
    this.salesRep = '',
    this.productKey = '',
    this.returnCases = 0.0,
    required this.returnValueEgp,
    this.grossValueEgp = 0.0,
    this.returnRatePct,
  });

  factory ReturnItemSummaryModel.fromJson(Map<String, dynamic> json) => ReturnItemSummaryModel(
        itemName: _s(json['item_name']),
        brand: _s(json['brand']),
        sector: _s(json['sector']),
        regionCode: _s(json['region_code']),
        governorate: _s(json['governorate']),
        regionLabel: _s(json['region_label']),
        salesRep: _rep(json['sales_rep']),
        productKey: _s(json['product_key']),
        returnCases: _d(json['return_cases']),
        returnValueEgp: _d(json['return_value_egp']),
        grossValueEgp: _d(json['gross_value_egp']),
        returnRatePct: _dn(json['return_rate_pct']),
      );
}

class PromoAndReturnSummaryModel {
  final int regularRecordsCount;
  final double regularCases;
  final double regularValueEgp;
  final double regularTons;
  final int promoRecordsCount;
  final double promoCases;
  final double promoValueEgp;
  final double promoTons;
  final double promoValueSharePct;
  final double promoVolumeSharePct;
  final double avgPromoCaseTons;
  final int returnRecordsCount;
  final double totalReturnCases;
  final double totalReturnValueEgp;

  /// Returns ÷ gross sales; null when gross is 0.
  final double? overallReturnPct;
  final double grossSalesValueEgp;
  final List<ReturnItemSummaryModel> topReturnItems;

  const PromoAndReturnSummaryModel({
    this.regularRecordsCount = 0,
    this.regularCases = 0.0,
    this.regularValueEgp = 0.0,
    this.regularTons = 0.0,
    this.promoRecordsCount = 0,
    this.promoCases = 0.0,
    this.promoValueEgp = 0.0,
    this.promoTons = 0.0,
    this.promoValueSharePct = 0.0,
    this.promoVolumeSharePct = 0.0,
    this.avgPromoCaseTons = 0.0,
    this.returnRecordsCount = 0,
    this.totalReturnCases = 0.0,
    this.totalReturnValueEgp = 0.0,
    this.overallReturnPct,
    this.grossSalesValueEgp = 0.0,
    this.topReturnItems = const [],
  });

  factory PromoAndReturnSummaryModel.fromJson(Map<String, dynamic> json) => PromoAndReturnSummaryModel(
        regularRecordsCount: _i(json['regular_records_count']),
        regularCases: _d(json['regular_cases']),
        regularValueEgp: _d(json['regular_value_egp']),
        regularTons: _d(json['regular_tons']),
        promoRecordsCount: _i(json['promo_records_count']),
        promoCases: _d(json['promo_cases']),
        promoValueEgp: _d(json['promo_value_egp']),
        promoTons: _d(json['promo_tons']),
        promoValueSharePct: _d(json['promo_value_share_pct']),
        promoVolumeSharePct: _d(json['promo_volume_share_pct']),
        avgPromoCaseTons: _d(json['avg_promo_case_tons']),
        returnRecordsCount: _i(json['return_records_count']),
        totalReturnCases: _d(json['total_return_cases']),
        totalReturnValueEgp: _d(json['total_return_value_egp']),
        overallReturnPct: _dn(json['overall_return_pct']),
        grossSalesValueEgp: _d(json['gross_sales_value_egp']),
        topReturnItems: _maps(json['top_return_items']).map(ReturnItemSummaryModel.fromJson).toList(),
      );
}

/// One filter choice: [value] goes back as the query parameter, [label] is Arabic.
class CPFROptionModel {
  final String value;
  final String label;
  const CPFROptionModel(this.value, this.label);

  factory CPFROptionModel.fromJson(Map<String, dynamic> json) => CPFROptionModel(_s(json['value']), _s(json['label']));
}

/// The selected period (one month, or the whole year). Null = undefined («—»).
class CPFRPeriodSummaryModel {
  final double sellInNetEgp;
  final double sellInGrossEgp;
  final double sellInReturnsEgp;
  final double sellInCases;
  final double? sellOutEgp;
  final double? sellOutCases;
  final double? sellThroughPct;
  final double? closingStockCases;
  final double? closingStockEgp;
  final int closingMonth;
  final double? chainMarginEgp;
  final double? chainMarginPct;
  final double? returnRatePct;
  final double? yoySellOutPct;
  final int matchedMonths;
  final int pendingMonths;
  final double pendingSellInEgp;
  final int activeSkus;
  final double mtNetEgp;
  final double ccNetEgp;
  final bool estimated;

  /// Cashier in the period from chain-months with no Sell-In (outside sell-through and the
  /// balance); null when there is none.
  final double? unmatchedSellOutEgp;
  final List<String> unmatchedSellOutChains;

  /// First and last months (YYYY-MM) whose Sell-Out has a cost: the chain
  /// margin covers only these months.
  final String chainMarginFrom;
  final String chainMarginTo;

  const CPFRPeriodSummaryModel({
    this.sellInNetEgp = 0,
    this.sellInGrossEgp = 0,
    this.sellInReturnsEgp = 0,
    this.sellInCases = 0,
    this.sellOutEgp,
    this.sellOutCases,
    this.sellThroughPct,
    this.closingStockCases,
    this.closingStockEgp,
    this.closingMonth = 0,
    this.chainMarginEgp,
    this.chainMarginPct,
    this.returnRatePct,
    this.yoySellOutPct,
    this.matchedMonths = 0,
    this.pendingMonths = 0,
    this.pendingSellInEgp = 0,
    this.activeSkus = 0,
    this.mtNetEgp = 0,
    this.ccNetEgp = 0,
    this.estimated = false,
    this.unmatchedSellOutEgp,
    this.unmatchedSellOutChains = const [],
    this.chainMarginFrom = '',
    this.chainMarginTo = '',
  });

  factory CPFRPeriodSummaryModel.fromJson(Map<String, dynamic> json) => CPFRPeriodSummaryModel(
        sellInNetEgp: _d(json['sell_in_net_egp']),
        sellInGrossEgp: _d(json['sell_in_gross_egp']),
        sellInReturnsEgp: _d(json['sell_in_returns_egp']),
        sellInCases: _d(json['sell_in_cases']),
        sellOutEgp: _dn(json['sell_out_egp']),
        sellOutCases: _dn(json['sell_out_cases']),
        sellThroughPct: _dn(json['sell_through_pct']),
        closingStockCases: _dn(json['closing_stock_cases']),
        closingStockEgp: _dn(json['closing_stock_egp']),
        closingMonth: _i(json['closing_month']),
        chainMarginEgp: _dn(json['chain_margin_egp']),
        chainMarginPct: _dn(json['chain_margin_pct']),
        returnRatePct: _dn(json['return_rate_pct']),
        yoySellOutPct: _dn(json['yoy_sell_out_pct']),
        matchedMonths: _i(json['matched_months']),
        pendingMonths: _i(json['pending_months']),
        pendingSellInEgp: _d(json['pending_sell_in_egp']),
        activeSkus: _i(json['active_skus']),
        mtNetEgp: _d(json['mt_net_egp']),
        ccNetEgp: _d(json['cc_net_egp']),
        estimated: _b(json['estimated']),
        unmatchedSellOutEgp: _dn(json['unmatched_sell_out_egp']),
        unmatchedSellOutChains:
            (json['unmatched_sell_out_chains'] as List<dynamic>? ?? const []).map((e) => e.toString()).toList(),
        chainMarginFrom: json['chain_margin_from'] as String? ?? '',
        chainMarginTo: json['chain_margin_to'] as String? ?? '',
      );
}

/// One chain's share of the period under every filter except the chain pick.
class CPFRChainBreakdownModel {
  final String chain;
  final String label;
  final double sellInNetEgp;
  final double? sellInSharePct;

  /// Null under a region pick (Cashier rows carry no region).
  final double? sellOutEgp;
  final double? sellOutSharePct;
  final int matchedMonths;
  final double? sellThroughPct;
  final bool selected;

  const CPFRChainBreakdownModel({
    this.chain = '',
    this.label = '',
    this.sellInNetEgp = 0,
    this.sellInSharePct,
    this.sellOutEgp,
    this.sellOutSharePct,
    this.matchedMonths = 0,
    this.sellThroughPct,
    this.selected = false,
  });

  factory CPFRChainBreakdownModel.fromJson(Map<String, dynamic> json) => CPFRChainBreakdownModel(
        chain: _s(json['chain']),
        label: _s(json['label']),
        sellInNetEgp: _d(json['sell_in_net_egp']),
        sellInSharePct: _dn(json['sell_in_share_pct']),
        sellOutEgp: _dn(json['sell_out_egp']),
        sellOutSharePct: _dn(json['sell_out_share_pct']),
        matchedMonths: _i(json['matched_months']),
        sellThroughPct: _dn(json['sell_through_pct']),
        selected: _b(json['selected']),
      );
}

/// Month-end projection for one named month.
class CPFRForecastModel {
  final int year;
  final int month;
  final String periodLabel;
  final bool partial;

  /// exp | run_rate | actual | none
  final String basis;
  final String basisLabel;
  final double actualEgp;
  final double actualCases;
  final double projectedEgp;
  final double projectedCases;

  const CPFRForecastModel({
    this.year = 0,
    this.month = 0,
    this.periodLabel = '',
    this.partial = false,
    this.basis = 'none',
    this.basisLabel = '',
    this.actualEgp = 0,
    this.actualCases = 0,
    this.projectedEgp = 0,
    this.projectedCases = 0,
  });

  bool get hasData => basis != 'none' && month > 0;

  factory CPFRForecastModel.fromJson(Map<String, dynamic> json) => CPFRForecastModel(
        year: _i(json['year']),
        month: _i(json['month']),
        periodLabel: _s(json['period_label']),
        partial: _b(json['partial']),
        basis: json['basis'] as String? ?? 'none',
        basisLabel: _s(json['basis_label']),
        actualEgp: _d(json['actual_egp']),
        actualCases: _d(json['actual_cases']),
        projectedEgp: _d(json['projected_egp']),
        projectedCases: _d(json['projected_cases']),
      );
}

/// SKU × region rows by stock status over every row in scope (the status filter never changes it).
class CPFRStockCountsModel {
  final int rows;
  final int urgent;
  final int optimal;
  final int overstock;
  final int noSales;
  final int urgentSkus;
  final int distinctSkus;
  final int overstockDoiDays;

  const CPFRStockCountsModel({
    this.rows = 0,
    this.urgent = 0,
    this.optimal = 0,
    this.overstock = 0,
    this.noSales = 0,
    this.urgentSkus = 0,
    this.distinctSkus = 0,
    this.overstockDoiDays = 30,
  });

  factory CPFRStockCountsModel.fromJson(Map<String, dynamic> json) => CPFRStockCountsModel(
        rows: _i(json['rows']),
        urgent: _i(json['urgent']),
        optimal: _i(json['optimal']),
        overstock: _i(json['overstock']),
        noSales: _i(json['no_sales']),
        urgentSkus: _i(json['urgent_skus']),
        distinctSkus: _i(json['distinct_skus']),
        overstockDoiDays: (json['overstock_doi_days'] as num?)?.toInt() ?? 30,
      );
}

/// Filters the backend pinned for the caller's role.
class CPFRScopeModel {
  final bool chainLocked;
  final bool regionLocked;
  final String chain;
  final String region;
  final bool showFinancials;

  const CPFRScopeModel({
    this.chainLocked = false,
    this.regionLocked = false,
    this.chain = '',
    this.region = '',
    this.showFinancials = true,
  });

  factory CPFRScopeModel.fromJson(Map<String, dynamic> json) => CPFRScopeModel(
        chainLocked: _b(json['chain_locked']),
        regionLocked: _b(json['region_locked']),
        chain: _s(json['chain']),
        region: _s(json['region']),
        showFinancials: json['show_financials'] as bool? ?? true,
      );
}

/// The filters the backend actually used (after defaults and role scope).
class CPFRAppliedFiltersModel {
  final String chain;
  final String sector;
  final String region;
  final String stockStatus;
  final int year;
  final int month;
  final int leadTimeDays;
  final int safetyStockDays;

  const CPFRAppliedFiltersModel({
    this.chain = '',
    this.sector = '',
    this.region = '',
    this.stockStatus = '',
    this.year = 0,
    this.month = 0,
    this.leadTimeDays = 4,
    this.safetyStockDays = 7,
  });

  factory CPFRAppliedFiltersModel.fromJson(Map<String, dynamic> json) => CPFRAppliedFiltersModel(
        chain: _s(json['chain']),
        sector: _s(json['sector']),
        region: _s(json['region']),
        stockStatus: _s(json['stock_status']),
        year: _i(json['year']),
        month: _i(json['month']),
        leadTimeDays: (json['lead_time_days'] as num?)?.toInt() ?? 4,
        safetyStockDays: (json['safety_stock_days'] as num?)?.toInt() ?? 7,
      );
}

class CPFRDashboardModel {
  final String tenantId;
  final String retailerChain;
  final String sourceFilename;
  final int totalRecords;
  final int activeSkusCount;
  final int activeRepsCount;
  final String salesManagerName;
  final String kaOfficerName;
  final double jan2026SellInEgp;
  final double jan2026SellOutEgp;
  final double jan2026GapEgp;
  final double jan2026SellThroughPct;
  final double ytd2026SellInEgp;
  final double ytd2026SellInCases;
  final double ytd2026WeightTons;
  final double ytd2026ExpectedEgp;
  final double ytd2026GrossInclVatEgp;
  final double ytd2026VatAmountEgp;
  final int ytd2026TotalUnits;
  final double octW1W2ActualEgp;
  final double octW1W2ActualCases;
  final double octProjectedMonthEndEgp;
  final double octProjectedCases;
  final double mtRevenueEgp;
  final double mtSharePct;
  final double ccRevenueEgp;
  final double ccSharePct;
  final double totalEstimatedStockCases;
  final double totalEstimatedStockEgp;
  final int totalSuggestedPoCases;
  final double totalSuggestedPoEgp;
  final double totalSuggestedPoTons;
  final int urgentReplenishmentCount;
  final int overstockAlertCount;
  final int leadTimeDays;
  final int safetyStockDays;
  final int matchedMonthsCount;
  final String matchedPeriodLabel;
  final double matchedSellInCases;
  final double matchedSellInValueExclVatEgp;
  final double matchedSellInGrossInclVatEgp;
  final int matchedSellOutUnits;
  final double matchedSellOutCases;
  final double matchedSellOutPosValueEgp;
  final double matchedSellOutFactoryCostEgp;

  /// Matched factory cost without VAT (the basis of the chain margin).
  final double matchedSellOutFactoryCostExclVatEgp;
  final double matchedRemainingCases;
  final double matchedRemainingFactoryValueEgp;
  final double matchedSellThroughPct;
  final double matchedChainGrossMarginEgp;
  final double matchedChainGrossMarginPct;
  final double matchedSellOutValueWithCostEgp;
  final double matchedMissingCostSellOutEgp;
  final int matchedMissingCostSellOutUnits;
  final List<MissingCostItemModel> missingCostItems;
  final double matchedYoyUnitsGrowthPct;
  final double matchedYoyValueGrowthPct;

  /// False when no matched month has last-year Sell-Out (backend
  /// `matched_yoy_available`); the YoY card then shows "—", not +0.0%.
  final bool matchedYoyAvailable;
  final int pendingSellOutMonthsCount;
  final String pendingSellOutPeriodLabel;
  final double pendingSellOutCases;
  final double pendingSellOutValueEgp;
  final List<ReconciliationMonthModel> monthlyReconciliation;
  final List<SKUBranchInventoryModel> inventoryAndPoItems;
  final List<BrandForecastModel> brandForecasts;
  final List<RegionPerformanceModel> regionPerformances;
  final List<SalesRepScorecardModel> salesRepScorecards;
  final PromoAndReturnSummaryModel promoAndReturns;

  /// False when the tenant has no Sell-In and no Sell-Out at all.
  final bool dataReady;
  final int year;

  /// 0 = whole year.
  final int month;
  final String periodLabel;
  final List<int> availableYears;
  final List<int> availableMonths;
  final List<CPFROptionModel> chainOptions;
  final List<CPFROptionModel> regionOptions;
  final List<CPFROptionModel> sectorOptions;
  final CPFRAppliedFiltersModel applied;
  final CPFRScopeModel scope;
  final CPFRPeriodSummaryModel summary;
  final CPFRForecastModel forecast;
  final CPFRStockCountsModel stockCounts;

  /// SKU × region rows matching the filters before the row limit.
  final int poTotalItems;
  final double sellThroughThresholdPct;
  final bool isEstimated;
  final List<String> estimateNotes;
  final int rejectedSellOutRows;

  /// False when no uploaded Sell-In row names a real rep (chain files carry only a team placeholder).
  final bool repDataAvailable;
  final List<int> pendingSellOutMonths;
  final List<CPFRChainBreakdownModel> chainBreakdown;

  /// Sections whose lists the response carries; empty = every list.
  final List<String> sections;

  /// Chain keys in view with no saved discount profile: their cost uses the default terms.
  final List<String> chainsWithoutDiscountProfile;

  const CPFRDashboardModel({
    this.tenantId = '',
    this.retailerChain = '',
    this.sourceFilename = '',
    this.totalRecords = 0,
    this.activeSkusCount = 0,
    this.activeRepsCount = 0,
    this.salesManagerName = '',
    this.kaOfficerName = '',
    this.jan2026SellInEgp = 0.0,
    this.jan2026SellOutEgp = 0.0,
    this.jan2026GapEgp = 0.0,
    this.jan2026SellThroughPct = 0.0,
    this.ytd2026SellInEgp = 0.0,
    this.ytd2026SellInCases = 0.0,
    this.ytd2026WeightTons = 0.0,
    this.ytd2026ExpectedEgp = 0.0,
    this.ytd2026GrossInclVatEgp = 0.0,
    this.ytd2026VatAmountEgp = 0.0,
    this.ytd2026TotalUnits = 0,
    this.octW1W2ActualEgp = 0.0,
    this.octW1W2ActualCases = 0.0,
    this.octProjectedMonthEndEgp = 0.0,
    this.octProjectedCases = 0.0,
    this.mtRevenueEgp = 0.0,
    this.mtSharePct = 0.0,
    this.ccRevenueEgp = 0.0,
    this.ccSharePct = 0.0,
    this.totalEstimatedStockCases = 0.0,
    this.totalEstimatedStockEgp = 0.0,
    this.totalSuggestedPoCases = 0,
    this.totalSuggestedPoEgp = 0.0,
    this.totalSuggestedPoTons = 0.0,
    this.urgentReplenishmentCount = 0,
    this.overstockAlertCount = 0,
    this.leadTimeDays = 4,
    this.safetyStockDays = 7,
    this.matchedMonthsCount = 0,
    this.matchedPeriodLabel = '',
    this.matchedSellInCases = 0.0,
    this.matchedSellInValueExclVatEgp = 0.0,
    this.matchedSellInGrossInclVatEgp = 0.0,
    this.matchedSellOutUnits = 0,
    this.matchedSellOutCases = 0.0,
    this.matchedSellOutPosValueEgp = 0.0,
    this.matchedSellOutFactoryCostEgp = 0.0,
    this.matchedSellOutFactoryCostExclVatEgp = 0.0,
    this.matchedRemainingCases = 0.0,
    this.matchedRemainingFactoryValueEgp = 0.0,
    this.matchedSellThroughPct = 0.0,
    this.matchedChainGrossMarginEgp = 0.0,
    this.matchedChainGrossMarginPct = 0.0,
    this.matchedSellOutValueWithCostEgp = 0.0,
    this.matchedMissingCostSellOutEgp = 0.0,
    this.matchedMissingCostSellOutUnits = 0,
    this.missingCostItems = const [],
    this.matchedYoyUnitsGrowthPct = 0.0,
    this.matchedYoyValueGrowthPct = 0.0,
    this.matchedYoyAvailable = false,
    this.pendingSellOutMonthsCount = 0,
    this.pendingSellOutPeriodLabel = '',
    this.pendingSellOutCases = 0.0,
    this.pendingSellOutValueEgp = 0.0,
    this.monthlyReconciliation = const [],
    this.inventoryAndPoItems = const [],
    this.brandForecasts = const [],
    this.regionPerformances = const [],
    this.salesRepScorecards = const [],
    this.promoAndReturns = const PromoAndReturnSummaryModel(),
    this.dataReady = true,
    this.year = 0,
    this.month = 0,
    this.periodLabel = '',
    this.availableYears = const [],
    this.availableMonths = const [],
    this.chainOptions = const [],
    this.regionOptions = const [],
    this.sectorOptions = const [],
    this.applied = const CPFRAppliedFiltersModel(),
    this.scope = const CPFRScopeModel(),
    this.summary = const CPFRPeriodSummaryModel(),
    this.forecast = const CPFRForecastModel(),
    this.stockCounts = const CPFRStockCountsModel(),
    this.poTotalItems = 0,
    this.sellThroughThresholdPct = 75,
    this.isEstimated = false,
    this.estimateNotes = const [],
    this.rejectedSellOutRows = 0,
    this.repDataAvailable = true,
    this.pendingSellOutMonths = const [],
    this.chainBreakdown = const [],
    this.sections = const [],
    this.chainsWithoutDiscountProfile = const [],
  });

  /// Whether the lists of [section] (reconciliation, stock, forecast, breakdown) are included.
  bool hasSection(String section) => sections.isEmpty || sections.contains(section);

  factory CPFRDashboardModel.fromJson(Map<String, dynamic> json) {
    final inv = _maps(json['inventory_and_po_items']).map(SKUBranchInventoryModel.fromJson).toList();
    final reps = _maps(json['sales_rep_scorecards'])
        .map(SalesRepScorecardModel.fromJson)
        .where((r) => r.salesRep.isNotEmpty)
        .toList();
    Map<String, dynamic> obj(String k) => json[k] as Map<String, dynamic>? ?? const {};
    List<CPFROptionModel> opts(String k) => _maps(json[k]).map(CPFROptionModel.fromJson).toList();
    return CPFRDashboardModel(
      tenantId: _s(json['tenant_id']),
      retailerChain: _s(json['retailer_chain']),
      chainsWithoutDiscountProfile: (json['chains_without_discount_profile'] as List<dynamic>? ?? const [])
          .whereType<String>()
          .where((c) => c.trim().isNotEmpty)
          .toList(growable: false),
      sourceFilename: _s(json['source_filename']),
      totalRecords: _i(json['total_records']),
      activeSkusCount: _i(json['active_skus_count']),
      activeRepsCount: _i(json['active_reps_count']),
      salesManagerName: _s(json['sales_manager_name']),
      kaOfficerName: _s(json['ka_officer_name']),
      jan2026SellInEgp: _d(json['jan_2026_sell_in_egp']),
      jan2026SellOutEgp: _d(json['jan_2026_sell_out_egp']),
      jan2026GapEgp: _d(json['jan_2026_gap_egp']),
      jan2026SellThroughPct: _d(json['jan_2026_sell_through_pct']),
      ytd2026SellInEgp: _d(json['ytd_2026_sell_in_egp']),
      ytd2026SellInCases: _d(json['ytd_2026_sell_in_cases']),
      ytd2026WeightTons: _d(json['ytd_2026_weight_tons']),
      ytd2026ExpectedEgp: _d(json['ytd_2026_expected_egp']),
      ytd2026GrossInclVatEgp: _d(json['ytd_2026_gross_incl_vat_egp']),
      ytd2026VatAmountEgp: _d(json['ytd_2026_vat_amount_egp']),
      ytd2026TotalUnits: _i(json['ytd_2026_total_units']),
      octW1W2ActualEgp: _d(json['oct_w1w2_actual_egp']),
      octW1W2ActualCases: _d(json['oct_w1w2_actual_cases']),
      octProjectedMonthEndEgp: _d(json['oct_projected_month_end_egp']),
      octProjectedCases: _d(json['oct_projected_cases']),
      mtRevenueEgp: _d(json['mt_revenue_egp']),
      mtSharePct: _d(json['mt_share_pct']),
      ccRevenueEgp: _d(json['cc_revenue_egp']),
      ccSharePct: _d(json['cc_share_pct']),
      totalEstimatedStockCases: _d(json['total_estimated_stock_cases']),
      totalEstimatedStockEgp: _d(json['total_estimated_stock_egp']),
      totalSuggestedPoCases: _i(json['total_suggested_po_cases']),
      totalSuggestedPoEgp: _d(json['total_suggested_po_egp']),
      totalSuggestedPoTons: _d(json['total_suggested_po_tons']),
      urgentReplenishmentCount: _i(json['urgent_replenishment_count']),
      overstockAlertCount: _i(json['overstock_alert_count']),
      leadTimeDays: (json['lead_time_days'] as num?)?.toInt() ?? 4,
      safetyStockDays: (json['safety_stock_days'] as num?)?.toInt() ?? 7,
      matchedMonthsCount: _i(json['matched_months_count']),
      matchedPeriodLabel: _s(json['matched_period_label']),
      matchedSellInCases: _d(json['matched_sell_in_cases']),
      matchedSellInValueExclVatEgp: _d(json['matched_sell_in_value_excl_vat_egp']),
      matchedSellInGrossInclVatEgp: _d(json['matched_sell_in_gross_incl_vat_egp']),
      matchedSellOutUnits: _i(json['matched_sell_out_units']),
      matchedSellOutCases: _d(json['matched_sell_out_cases']),
      matchedSellOutPosValueEgp: _d(json['matched_sell_out_pos_value_egp']),
      matchedSellOutFactoryCostEgp: _d(json['matched_sell_out_factory_cost_egp']),
      matchedSellOutFactoryCostExclVatEgp:
          _dn(json['matched_sell_out_factory_cost_excl_vat_egp']) ?? _d(json['matched_sell_out_factory_cost_egp']),
      matchedRemainingCases: _d(json['matched_remaining_cases']),
      matchedRemainingFactoryValueEgp: _d(json['matched_remaining_factory_value_egp']),
      matchedSellThroughPct: _d(json['matched_sell_through_pct']),
      matchedChainGrossMarginEgp: _d(json['matched_chain_gross_margin_egp']),
      matchedChainGrossMarginPct: _d(json['matched_chain_gross_margin_pct']),
      matchedSellOutValueWithCostEgp: _d(json['matched_sell_out_value_with_cost_egp']),
      matchedMissingCostSellOutEgp: _d(json['matched_missing_cost_sell_out_egp']),
      matchedMissingCostSellOutUnits: _i(json['matched_missing_cost_sell_out_units']),
      missingCostItems: _maps(json['missing_cost_items']).map(MissingCostItemModel.fromJson).toList(),
      matchedYoyUnitsGrowthPct: _d(json['matched_yoy_units_growth_pct']),
      matchedYoyValueGrowthPct: _d(json['matched_yoy_value_growth_pct']),
      // Older payloads without the flag: a non-zero growth means last year existed.
      matchedYoyAvailable: json['matched_yoy_available'] as bool? ??
          (_d(json['matched_yoy_value_growth_pct']) != 0 || _d(json['matched_yoy_units_growth_pct']) != 0),
      pendingSellOutMonthsCount: _i(json['pending_sell_out_months_count']),
      pendingSellOutPeriodLabel: _s(json['pending_sell_out_period_label']),
      pendingSellOutCases: _d(json['pending_sell_out_cases']),
      pendingSellOutValueEgp: _d(json['pending_sell_out_value_egp']),
      monthlyReconciliation: _maps(json['monthly_reconciliation']).map(ReconciliationMonthModel.fromJson).toList(),
      inventoryAndPoItems: inv,
      brandForecasts: _maps(json['brand_forecasts']).map(BrandForecastModel.fromJson).toList(),
      regionPerformances: _maps(json['region_performances']).map(RegionPerformanceModel.fromJson).toList(),
      salesRepScorecards: reps,
      promoAndReturns: PromoAndReturnSummaryModel.fromJson(obj('promo_and_returns')),
      dataReady: json['data_ready'] as bool? ?? true,
      year: _i(json['year']),
      month: _i(json['month']),
      periodLabel: _s(json['period_label']),
      availableYears: _ints(json['available_years']),
      availableMonths: _ints(json['available_months']),
      chainOptions: opts('chain_options'),
      regionOptions: opts('region_options'),
      sectorOptions: opts('sector_options'),
      applied: CPFRAppliedFiltersModel.fromJson(obj('applied_filters')),
      scope: CPFRScopeModel.fromJson(obj('scope')),
      summary: CPFRPeriodSummaryModel.fromJson(obj('summary')),
      forecast: CPFRForecastModel.fromJson(obj('forecast')),
      stockCounts: CPFRStockCountsModel.fromJson(obj('stock_counts')),
      poTotalItems: (json['po_total_items'] as num?)?.toInt() ?? inv.length,
      sellThroughThresholdPct: (json['sell_through_threshold_pct'] as num?)?.toDouble() ?? 75,
      isEstimated: _b(json['is_estimated']),
      estimateNotes: (json['estimate_notes'] as List<dynamic>? ?? const []).map((e) => e.toString()).toList(),
      rejectedSellOutRows: _i(json['rejected_sell_out_rows']),
      repDataAvailable: json['rep_data_available'] as bool? ?? reps.isNotEmpty,
      pendingSellOutMonths: _ints(json['pending_sell_out_months']),
      chainBreakdown: _maps(json['chain_breakdown']).map(CPFRChainBreakdownModel.fromJson).toList(),
      sections: (json['sections'] as List<dynamic>? ?? const []).map((e) => e.toString()).toList(),
    );
  }
}

/// A Sell-Out item with no real factory cost (not in the Sell-Out sheet and not
/// priced in the product master). Its cost/margin are left empty, never guessed.
class MissingCostItemModel {
  final String itemCode;
  final String barcode;
  final String skuName;
  final List<String> chains;
  final int unitsSold;
  final double salesValueEgp;
  final String reason;
  final String reasonAr;
  final String masterItemCode;
  final String masterName;

  const MissingCostItemModel({
    this.itemCode = '',
    this.barcode = '',
    this.skuName = '',
    this.chains = const [],
    this.unitsSold = 0,
    this.salesValueEgp = 0.0,
    this.reason = '',
    this.reasonAr = '',
    this.masterItemCode = '',
    this.masterName = '',
  });

  factory MissingCostItemModel.fromJson(Map<String, dynamic> json) {
    return MissingCostItemModel(
      itemCode: json['item_code'] as String? ?? '',
      barcode: json['barcode'] as String? ?? '',
      skuName: json['sku_name'] as String? ?? '',
      chains: (json['chains'] as List<dynamic>? ?? []).map((e) => e.toString()).toList(),
      unitsSold: (json['units_sold'] as num?)?.toInt() ?? 0,
      salesValueEgp: (json['sales_value_egp'] as num?)?.toDouble() ?? 0.0,
      reason: json['reason'] as String? ?? '',
      reasonAr: json['reason_ar'] as String? ?? '',
      masterItemCode: json['master_item_code'] as String? ?? '',
      masterName: json['master_name'] as String? ?? '',
    );
  }
}

/// SmartBrandExtractor provides AI-grade brand extraction for FMCG & retail items.
/// Recognizes popular Egyptian & international FMCG brands, and provides intelligent
/// token inference for any new company or novel catalog uploaded to the system.
class SmartBrandExtractor {
  static const Map<String, String> _knownBrands = {
    'ماكسيل': 'ماكسيل (Maxell)',
    'maxel': 'ماكسيل (Maxell)',
    // Longer tokens first so "ديفاتول" is not swallowed by "ديفا".
    // Adeco: Divatol is a Diva-line SKU → same brand filter bucket.
    'ديفاتول': 'ديفا (Diva)',
    'divatol': 'ديفا (Diva)',
    'ديفا': 'ديفا (Diva)',
    'diva': 'ديفا (Diva)',
    'فلڤيتا': 'فلڤيتا (Velveta)',
    'فلفيتا': 'فلڤيتا (Velveta)',
    'velveta': 'فلڤيتا (Velveta)',
    'فيبا': 'فيبا (Feba)',
    'feba': 'فيبا (Feba)',
    'فيفا': 'فيفا (Viva)',
    'viva': 'فيفا (Viva)',
    'نيفيا': 'نيفيا (Nivea)',
    'nivea': 'نيفيا (Nivea)',
    'دوف': 'دوف (Dove)',
    'dove': 'دوف (Dove)',
    'رابيدو': 'رابيدو (Rapido)',
    'rapido': 'رابيدو (Rapido)',
    'جلاسي': 'رابيدو (Rapido)',
    'جلاسى': 'رابيدو (Rapido)',
    'سبيد': 'رابيدو (Rapido)',
    'فما': 'فيما (Fema)',
    'فيما': 'فيما (Fema)',
    'fema': 'فيما (Fema)',
    'كلوريل': 'كلوريل (Clorel)',
    'clorel': 'كلوريل (Clorel)',
    'جنرال': 'جنرال (General)',
    'general': 'جنرال (General)',
    'أريال': 'أريال (Ariel)',
    'اريال': 'أريال (Ariel)',
    'ariel': 'أريال (Ariel)',
    'برسيل': 'برسيل (Persil)',
    'persil': 'برسيل (Persil)',
    'كلوركس': 'كلوركس (Clorox)',
    'clorox': 'كلوركس (Clorox)',
    'ديتول': 'ديتول (Dettol)',
    'dettol': 'ديتول (Dettol)',
    'فاين': 'فاين (Fine)',
    'fine': 'فاين (Fine)',
    'زينة': 'زينة (Zeina)',
    'zeina': 'زينة (Zeina)',
    'بامبرز': 'بامبرز (Pampers)',
    'pampers': 'بامبرز (Pampers)',
    'مولفيكس': 'مولفيكس (Molfix)',
    'molfix': 'مولفيكس (Molfix)',
    'جهينة': 'جهينة (Juhayna)',
    'juhayna': 'جهينة (Juhayna)',
    'المراعي': 'المراعي (Almarai)',
    'almarai': 'المراعي (Almarai)',
    'ليبتون': 'ليبتون (Lipton)',
    'lipton': 'ليبتون (Lipton)',
    'نسكافيه': 'نسكافيه (Nescafe)',
    'nescafe': 'نسكافيه (Nescafe)',
    'بيبسي': 'بيبسي (Pepsi)',
    'pepsi': 'بيبسي (Pepsi)',
    'كوكاكولا': 'كوكاكولا (Coca-Cola)',
    'coca': 'كوكاكولا (Coca-Cola)',
  };

  /// Dynamically infers and extracts the Brand name from SKU name, category, itemCode, or existing brand.
  static String inferBrand(
    String skuName, {
    String? existingBrand,
    String? subCategory,
    String? itemCode,
  }) {
    final eb = existingBrand?.trim() ?? '';
    if (eb.isNotEmpty &&
        eb != 'عام' &&
        eb.toLowerCase() != 'other' &&
        eb.toLowerCase() != 'general' &&
        eb != 'منتجات الشركة' &&
        !eb.contains('أصناف عامة')) {
      return eb;
    }

    final text = '${skuName.trim()} ${subCategory ?? ''}'.toLowerCase();
    // Prefer longer keys so multi-token brands (ديفاتول) win over prefixes (ديفا).
    final entries = _knownBrands.entries.toList()
      ..sort((a, b) => b.key.length.compareTo(a.key.length));
    for (final entry in entries) {
      if (text.contains(entry.key)) {
        return entry.value;
      }
    }

    final codeUpper = (itemCode ?? '').trim().toUpperCase();
    if (codeUpper.startsWith('FGCL')) return 'كلوريل (Clorel)';
    if (codeUpper.startsWith('FGDW')) return 'فيبا (Feba)';
    if (codeUpper.startsWith('FGDG')) return 'ديفا (Diva)';
    if (codeUpper.startsWith('FGLC')) return 'فلڤيتا (Velveta)';
    if (codeUpper.startsWith('FGHC')) return 'كلوريل (Clorel)';

    // Dynamic AI token inference for any novel company
    final cleaned = skuName
        .replaceAll(RegExp(r'^[*0-9\-_./\s]+'), '')
        .replaceFirst(RegExp(r'^(عرض\s+\d*\s*)'), '')
        .trim();
    if (cleaned.isEmpty) {
      if (subCategory != null && subCategory.trim().isNotEmpty) {
        return subCategory.trim();
      }
      return 'أصناف عامة';
    }

    final tokens = cleaned.split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
    if (tokens.isNotEmpty) {
      final first = tokens[0];
      if (tokens.length > 1) {
        final second = tokens[1].toLowerCase();
        if (['ماجيك', 'جولد', 'بلس', 'magic', 'gold', 'plus', 'كلاسيك', 'classic'].contains(second)) {
          return '$first ${tokens[1]}';
        }
      }
      if (first.length >= 2) {
        return first;
      }
    }

    return 'أصناف عامة';
  }
}

