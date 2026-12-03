import 'package:tashil_web/core/network/api_client.dart';

/// The offline demo data [ApiClient] used to build inline. It only exists in
/// tests now: `flutter_test_config.dart` installs it so tests that run with
/// `allowMockFallback` keep their fixtures, while the app ships without it.
class TestApiMockFallbacks implements ApiMockFallbacks {
  const TestApiMockFallbacks();

  @override
  ExecutiveKPIsModel executiveKpis(
    ApiClient api,
    String period, {
    String? startDate,
    String? endDate,
    String? chain,
  }) {
    if (api.isCurrentTenantCleared) {
      return ExecutiveKPIsModel(
        totalRevenue: 0.0,
        totalMarketRevenue: 0.0,
        tenantMarketSharePct: 0.0,
        totalSkusCount: 0,
        totalMarketSkusCount: 0,
        competitorsCount: 0,
        revenueGrowthPct: 0.0,
        revenueYoyPct: 0.0,
        yoyAvailable: false,
        revenueMomPct: 0.0,
        totalUnitsSold: 0,
        unitsGrowthPct: 0.0,
        unitsYoyPct: 0.0,
        unitsMomPct: 0.0,
        activeStoresCount: 0,
        oosRatePct: 0.0,
        osaRatePct: 100.0,
        totalOOSIncidents: 0,
        estimatedLostRevenue: 0.0,
        currency: 'EGP',
        reportingPeriod: period,
        chainShares: const [],
        supplierShares: const [],
        dailyTrends: const [],
        categoryContributions: const [],
        paretoSkus: const [],
      );
    }
    final base = api.applyRbacToExecutiveKPIs(_baseExecutiveKpis(api, period));
    final hasChainFilter =
        chain != null && chain.isNotEmpty && chain != 'all' && chain != 'الكل';
    if ((startDate == null || startDate.isEmpty) &&
        (endDate == null || endDate.isEmpty) &&
        !hasChainFilter) {
      return base;
    }
    final filteredTrends = base.dailyTrends.where((d) {
      if (startDate != null && startDate.isNotEmpty && d.date.compareTo(startDate) < 0) {
        return false;
      }
      if (endDate != null && endDate.isNotEmpty && d.date.compareTo(endDate) > 0) {
        return false;
      }
      return true;
    }).toList();

    final trendsToUse = filteredTrends.isNotEmpty ? filteredTrends : base.dailyTrends;
    final periodLabel = (startDate != null && endDate != null && startDate.isNotEmpty && endDate.isNotEmpty)
        ? '$startDate إلى $endDate'
        : period;

    var totalRev = base.totalRevenue;
    var totalUnits = base.totalUnitsSold;
    var shares = base.chainShares;

    if (filteredTrends.isNotEmpty && filteredTrends.length < base.dailyTrends.length) {
      totalRev = filteredTrends.fold<double>(0.0, (sum, d) => sum + d.revenue);
      totalUnits = filteredTrends.fold<int>(0, (sum, d) => sum + d.units);
      shares = base.chainShares
          .map(
            (s) => ChainShareItem(
              retailerChain: s.retailerChain,
              displayName: s.displayName,
              totalRevenue: totalRev * (s.marketShare / 100.0),
              totalUnits: (totalUnits * (s.marketShare / 100.0)).round(),
              marketShare: s.marketShare,
            ),
          )
          .toList();
    }

    if (hasChainFilter) {
      shares = shares
          .where((s) => s.retailerChain.toLowerCase() == chain.toLowerCase())
          .map(
            (s) => ChainShareItem(
              retailerChain: s.retailerChain,
              displayName: s.displayName,
              totalRevenue: s.totalRevenue,
              totalUnits: s.totalUnits,
              marketShare: 100.0,
            ),
          )
          .toList();
      if (shares.isNotEmpty) {
        totalRev = shares.first.totalRevenue;
        totalUnits = shares.first.totalUnits;
      }
    }

    return ExecutiveKPIsModel(
      totalRevenue: totalRev,
      totalMarketRevenue: base.totalMarketRevenue,
      tenantMarketSharePct: base.tenantMarketSharePct,
      totalSkusCount: base.totalSkusCount,
      totalMarketSkusCount: base.totalMarketSkusCount,
      competitorsCount: base.competitorsCount,
      revenueGrowthPct: base.revenueGrowthPct,
      revenueYoyPct: base.revenueYoyPct,
      revenueMomPct: base.revenueMomPct,
      totalUnitsSold: totalUnits,
      unitsGrowthPct: base.unitsGrowthPct,
      unitsYoyPct: base.unitsYoyPct,
      unitsMomPct: base.unitsMomPct,
      yoyAvailable: base.yoyAvailable,
      activeStoresCount: base.activeStoresCount,
      oosRatePct: base.oosRatePct,
      osaRatePct: base.osaRatePct,
      oosAvailable: base.oosAvailable,
      totalOOSIncidents: base.totalOOSIncidents,
      estimatedLostRevenue: base.estimatedLostRevenue,
      currency: base.currency,
      reportingPeriod: periodLabel,
      chainShares: shares,
      supplierShares: base.supplierShares,
      dailyTrends: trendsToUse,
      categoryContributions: base.categoryContributions,
      paretoSkus: base.paretoSkus,
    );
  }

  ExecutiveKPIsModel _baseExecutiveKpis(ApiClient api, String period) {
    final cleanSlug = ApiClient.normalizeDataTenantSlug(api.tenantId);
    if (cleanSlug == 'unilever') {
      return ExecutiveKPIsModel(
        totalRevenue: 6420800.0,
        totalMarketRevenue: 24500000.0,
        tenantMarketSharePct: 26.2,
        totalSkusCount: 23,
        totalMarketSkusCount: 180,
        competitorsCount: 14,
        revenueGrowthPct: 18.4,
        revenueYoyPct: 29.8,
        revenueMomPct: 18.4,
        totalUnitsSold: 54210,
        unitsGrowthPct: 12.6,
        unitsYoyPct: 21.4,
        unitsMomPct: 12.6,
        activeStoresCount: 12,
        oosRatePct: 2.9,
        osaRatePct: 97.1,
        totalOOSIncidents: 11,
        estimatedLostRevenue: 94300.0,
        currency: 'EGP',
        reportingPeriod: period,
        chainShares: [
          ChainShareItem(retailerChain: 'carrefour', displayName: 'كارفور (Carrefour)', totalRevenue: 3980896.0, totalUnits: 33610, marketShare: 62.0),
          ChainShareItem(retailerChain: 'spinneys', displayName: 'سبينيس (Spinneys)', totalRevenue: 2439904.0, totalUnits: 20600, marketShare: 38.0),
        ],
        dailyTrends: [
          DailyTrendItem(date: '2026-03-01', revenue: 192000, units: 1620, storeCount: 12),
          DailyTrendItem(date: '2026-03-02', revenue: 208000, units: 1750, storeCount: 12),
          DailyTrendItem(date: '2026-03-03', revenue: 189000, units: 1590, storeCount: 12),
          DailyTrendItem(date: '2026-03-04', revenue: 224000, units: 1890, storeCount: 12),
          DailyTrendItem(date: '2026-03-05', revenue: 241000, units: 2040, storeCount: 12),
          DailyTrendItem(date: '2026-03-06', revenue: 268000, units: 2260, storeCount: 12),
          DailyTrendItem(date: '2026-03-07', revenue: 289000, units: 2440, storeCount: 12),
        ],
        categoryContributions: [
          CategoryContributionModel(category: 'مشروبات ساخنة وشاي', totalRevenue: 2696736.0, totalUnits: 22768, sharePct: 42.0, skuCount: 6),
          CategoryContributionModel(category: 'عناية شخصية', totalRevenue: 2118864.0, totalUnits: 17889, sharePct: 33.0, skuCount: 8),
          CategoryContributionModel(category: 'منظفات منزلية', totalRevenue: 1091536.0, totalUnits: 9216, sharePct: 17.0, skuCount: 5),
          CategoryContributionModel(category: 'إضافات طهي ومرقة', totalRevenue: 513664.0, totalUnits: 4337, sharePct: 8.0, skuCount: 4),
        ],
        paretoSkus: [
          ParetoSkuItemModel(barcode: '6221155101011', skuName: 'Lipton Yellow Label Tea 100 Bags', category: 'مشروبات ساخنة وشاي', totalRevenue: 2343590.0, totalUnits: 19800, revenueSharePct: 36.5, cumulativeSharePct: 36.5, isTop80Contributor: true),
          ParetoSkuItemModel(barcode: '6221155101028', skuName: 'Dove Moisturizing Beauty Bar 4x100g', category: 'عناية شخصية', totalRevenue: 1720770.0, totalUnits: 14500, revenueSharePct: 26.8, cumulativeSharePct: 63.3, isTop80Contributor: true),
          ParetoSkuItemModel(barcode: '6221155101035', skuName: 'Omo Automatic Laundry Powder 4kg', category: 'منظفات منزلية', totalRevenue: 1104380.0, totalUnits: 9200, revenueSharePct: 17.2, cumulativeSharePct: 80.5, isTop80Contributor: true),
          ParetoSkuItemModel(barcode: '6221155101042', skuName: 'Knorr Chicken Stock Cubes 24s', category: 'إضافات طهي ومرقة', totalRevenue: 738390.0, totalUnits: 6210, revenueSharePct: 11.5, cumulativeSharePct: 92.0, isTop80Contributor: false),
          ParetoSkuItemModel(barcode: '6221155101059', skuName: 'Axe Dark Temptation Deodorant 150ml', category: 'عناية شخصية', totalRevenue: 513670.0, totalUnits: 4500, revenueSharePct: 8.0, cumulativeSharePct: 100.0, isTop80Contributor: false),
        ],
      );
    }
    if (cleanSlug == 'pepsi') {
      return ExecutiveKPIsModel(
        totalRevenue: 8190500.0,
        totalMarketRevenue: 28000000.0,
        tenantMarketSharePct: 29.25,
        totalSkusCount: 20,
        totalMarketSkusCount: 150,
        competitorsCount: 11,
        revenueGrowthPct: 22.1,
        revenueYoyPct: 34.6,
        revenueMomPct: 22.1,
        totalUnitsSold: 96400,
        unitsGrowthPct: 15.3,
        unitsYoyPct: 24.8,
        unitsMomPct: 15.3,
        activeStoresCount: 18,
        oosRatePct: 3.5,
        osaRatePct: 96.5,
        totalOOSIncidents: 14,
        estimatedLostRevenue: 118200.0,
        currency: 'EGP',
        reportingPeriod: period,
        chainShares: [
          ChainShareItem(retailerChain: 'carrefour', displayName: 'كارفور (Carrefour)', totalRevenue: 3931440.0, totalUnits: 46270, marketShare: 48.0),
          ChainShareItem(retailerChain: 'fathalla', displayName: 'فتح الله (Fathalla)', totalRevenue: 2784770.0, totalUnits: 32776, marketShare: 34.0),
          ChainShareItem(retailerChain: 'gomla', displayName: 'جملة ماركت (Gomla)', totalRevenue: 1474290.0, totalUnits: 17354, marketShare: 18.0),
        ],
        dailyTrends: [
          DailyTrendItem(date: '2026-03-01', revenue: 245000, units: 2880, storeCount: 18),
          DailyTrendItem(date: '2026-03-02', revenue: 262000, units: 3080, storeCount: 18),
          DailyTrendItem(date: '2026-03-03', revenue: 251000, units: 2950, storeCount: 18),
          DailyTrendItem(date: '2026-03-04', revenue: 279000, units: 3280, storeCount: 18),
          DailyTrendItem(date: '2026-03-05', revenue: 298000, units: 3510, storeCount: 18),
          DailyTrendItem(date: '2026-03-06', revenue: 324000, units: 3810, storeCount: 18),
          DailyTrendItem(date: '2026-03-07', revenue: 352000, units: 4140, storeCount: 18),
        ],
        categoryContributions: [
          CategoryContributionModel(category: 'مشروبات غازية', totalRevenue: 4750490.0, totalUnits: 55912, sharePct: 58.0, skuCount: 9),
          CategoryContributionModel(category: 'مقرمشات وسناكس', totalRevenue: 2620960.0, totalUnits: 30848, sharePct: 32.0, skuCount: 7),
          CategoryContributionModel(category: 'مشروبات طاقة وعصائر', totalRevenue: 819050.0, totalUnits: 9640, sharePct: 10.0, skuCount: 4),
        ],
        paretoSkus: [
          ParetoSkuItemModel(barcode: '6221155201018', skuName: 'Pepsi Cola Cans Multipack 6x330ml', category: 'مشروبات غازية', totalRevenue: 3145150.0, totalUnits: 36900, revenueSharePct: 38.4, cumulativeSharePct: 38.4, isTop80Contributor: true),
          ParetoSkuItemModel(barcode: '6221155201025', skuName: 'Chipsy Family Pack Tomato 165g', category: 'مقرمشات وسناكس', totalRevenue: 2014860.0, totalUnits: 23700, revenueSharePct: 24.6, cumulativeSharePct: 63.0, isTop80Contributor: true),
          ParetoSkuItemModel(barcode: '6221155201032', skuName: 'Mirinda Orange 2L PET', category: 'مشروبات غازية', totalRevenue: 1376000.0, totalUnits: 16200, revenueSharePct: 16.8, cumulativeSharePct: 79.8, isTop80Contributor: true),
          ParetoSkuItemModel(barcode: '6221155201056', skuName: 'Doritos Nacho Cheese 140g', category: 'مقرمشات وسناكس', totalRevenue: 933720.0, totalUnits: 11100, revenueSharePct: 11.4, cumulativeSharePct: 91.2, isTop80Contributor: false),
          ParetoSkuItemModel(barcode: '6221155201049', skuName: '7UP Lemon & Lime 1L PET', category: 'مشروبات غازية', totalRevenue: 720770.0, totalUnits: 8500, revenueSharePct: 8.8, cumulativeSharePct: 100.0, isTop80Contributor: false),
        ],
      );
    }
    if (cleanSlug != 'adeco') {
      final brandTitle = ApiClient.formatBrandTitle(cleanSlug);
      return ExecutiveKPIsModel(
        totalRevenue: 3290400.0,
        totalMarketRevenue: 15600000.0,
        tenantMarketSharePct: 21.1,
        totalSkusCount: 10,
        totalMarketSkusCount: 95,
        competitorsCount: 8,
        revenueGrowthPct: 16.5,
        revenueYoyPct: 27.2,
        revenueMomPct: 16.5,
        totalUnitsSold: 41200,
        unitsGrowthPct: 11.4,
        unitsYoyPct: 19.1,
        unitsMomPct: 11.4,
        activeStoresCount: 10,
        oosRatePct: 3.1,
        osaRatePct: 96.9,
        totalOOSIncidents: 9,
        estimatedLostRevenue: 64200.0,
        currency: 'EGP',
        reportingPeriod: period,
        chainShares: [
          ChainShareItem(retailerChain: 'carrefour', displayName: 'كارفور (Carrefour)', totalRevenue: 1809720.0, totalUnits: 22660, marketShare: 55.0),
          ChainShareItem(retailerChain: 'fathalla', displayName: 'فتح الله (Fathalla)', totalRevenue: 987120.0, totalUnits: 12360, marketShare: 30.0),
          ChainShareItem(retailerChain: 'gomla', displayName: 'جملة ماركت (Gomla)', totalRevenue: 493560.0, totalUnits: 6180, marketShare: 15.0),
        ],
        dailyTrends: [
          DailyTrendItem(date: '2026-03-01', revenue: 98000, units: 1220, storeCount: 10),
          DailyTrendItem(date: '2026-03-02', revenue: 104000, units: 1300, storeCount: 10),
          DailyTrendItem(date: '2026-03-03', revenue: 101000, units: 1260, storeCount: 10),
          DailyTrendItem(date: '2026-03-04', revenue: 112000, units: 1400, storeCount: 10),
          DailyTrendItem(date: '2026-03-05', revenue: 119000, units: 1490, storeCount: 10),
          DailyTrendItem(date: '2026-03-06', revenue: 128000, units: 1600, storeCount: 10),
          DailyTrendItem(date: '2026-03-07', revenue: 136000, units: 1700, storeCount: 10),
        ],
        categoryContributions: [
          CategoryContributionModel(category: 'ألبان ومشتقاتها', totalRevenue: 2105856.0, totalUnits: 26368, sharePct: 64.0, skuCount: 6),
          CategoryContributionModel(category: 'عصائر ومشروبات', totalRevenue: 1184544.0, totalUnits: 14832, sharePct: 36.0, skuCount: 4),
        ],
        paretoSkus: [
          ParetoSkuItemModel(barcode: '6221155901010', skuName: '$brandTitle Full Cream Milk 1L', category: 'ألبان ومشتقاتها', totalRevenue: 1454356.0, totalUnits: 18210, revenueSharePct: 44.2, cumulativeSharePct: 44.2, isTop80Contributor: true),
          ParetoSkuItemModel(barcode: '6221155901027', skuName: '$brandTitle Natural Yogurt 6x105g', category: 'ألبان ومشتقاتها', totalRevenue: 1112155.0, totalUnits: 13920, revenueSharePct: 33.8, cumulativeSharePct: 78.0, isTop80Contributor: true),
          ParetoSkuItemModel(barcode: '6221155901034', skuName: '$brandTitle Pure Orange Juice 1L', category: 'عصائر ومشروبات', totalRevenue: 723889.0, totalUnits: 9070, revenueSharePct: 22.0, cumulativeSharePct: 100.0, isTop80Contributor: false),
        ],
      );
    }

    return ExecutiveKPIsModel(
      totalRevenue: 4850230.0,
      totalMarketRevenue: 51725316.94,
      tenantMarketSharePct: 18.44,
      totalSkusCount: 256,
      totalMarketSkusCount: 1808,
      competitorsCount: 81,
      revenueGrowthPct: 14.8,
      revenueYoyPct: 24.5,
      revenueMomPct: 14.8,
      totalUnitsSold: 38450,
      unitsGrowthPct: 9.2,
      unitsYoyPct: 16.4,
      unitsMomPct: 9.2,
      activeStoresCount: 34,
      oosRatePct: 3.2,
      osaRatePct: 96.8,
      totalOOSIncidents: 18,
      estimatedLostRevenue: 148500.0,
      currency: 'EGP',
      reportingPeriod: period,
      chainShares: [
        ChainShareItem(retailerChain: 'carrefour', displayName: 'كارفور (Carrefour)', totalRevenue: 2182600.0, totalUnits: 17200, marketShare: 45.0),
        ChainShareItem(retailerChain: 'fathalla', displayName: 'فتح الله (Fathalla)', totalRevenue: 1552070.0, totalUnits: 12500, marketShare: 32.0),
        ChainShareItem(retailerChain: 'gomla', displayName: 'جملة ماركت (Gomla)', totalRevenue: 727530.0, totalUnits: 5800, marketShare: 15.0),
        ChainShareItem(retailerChain: 'spinneys', displayName: 'سبينيس (Spinneys)', totalRevenue: 388030.0, totalUnits: 2950, marketShare: 8.0),
      ],
      supplierShares: const [
        SupplierShareModel(supplierName: 'ادكو', totalRevenue: 9536992.70, totalUnits: 112480, skuCount: 256, marketSharePct: 18.44, isTenantBrand: true, rank: 1),
        SupplierShareModel(supplierName: 'ارما التجارية', totalRevenue: 7198431.70, totalUnits: 89200, skuCount: 40, marketSharePct: 13.92, isTenantBrand: false, rank: 2),
        SupplierShareModel(supplierName: 'بروكتر و جامبل', totalRevenue: 5797866.22, totalUnits: 61400, skuCount: 109, marketSharePct: 11.21, isTenantBrand: false, rank: 3),
        SupplierShareModel(supplierName: 'هنكل برسيل', totalRevenue: 5112202.98, totalUnits: 58300, skuCount: 86, marketSharePct: 9.88, isTenantBrand: false, rank: 4),
        SupplierShareModel(supplierName: 'فريدال', totalRevenue: 4322274.26, totalUnits: 74900, skuCount: 153, marketSharePct: 8.36, isTenantBrand: false, rank: 5),
      ],
      dailyTrends: [
        DailyTrendItem(date: '2026-03-01', revenue: 142000, units: 1120, storeCount: 34),
        DailyTrendItem(date: '2026-03-02', revenue: 158000, units: 1240, storeCount: 34),
        DailyTrendItem(date: '2026-03-03', revenue: 139000, units: 1090, storeCount: 34),
        DailyTrendItem(date: '2026-03-04', revenue: 168000, units: 1310, storeCount: 34),
        DailyTrendItem(date: '2026-03-05', revenue: 184000, units: 1450, storeCount: 34),
        DailyTrendItem(date: '2026-03-06', revenue: 210000, units: 1680, storeCount: 34),
        DailyTrendItem(date: '2026-03-07', revenue: 235000, units: 1890, storeCount: 34),
      ],
      categoryContributions: [
        CategoryContributionModel(category: 'زيوت طعام', totalRevenue: 3104147.0, totalUnits: 24608, sharePct: 64.0, skuCount: 8, categoryMarketRevenue: 7420000.0, tenantCategorySharePct: 41.8),
        CategoryContributionModel(category: 'صلصة ومعلبات', totalRevenue: 1164055.0, totalUnits: 9228, sharePct: 24.0, skuCount: 5, categoryMarketRevenue: 4084000.0, tenantCategorySharePct: 28.5),
        CategoryContributionModel(category: 'بقوليات ومعلبات', totalRevenue: 582028.0, totalUnits: 4614, sharePct: 12.0, skuCount: 4, categoryMarketRevenue: 2101000.0, tenantCategorySharePct: 27.7),
      ],
      paretoSkus: [
        ParetoSkuItemModel(barcode: '6221155001234', skuName: 'Adeco Extra Virgin Olive Oil 500ml', category: 'زيوت طعام', totalRevenue: 1658778.0, totalUnits: 13150, revenueSharePct: 34.2, cumulativeSharePct: 34.2, isTop80Contributor: true),
        ParetoSkuItemModel(barcode: '6221155001241', skuName: 'Adeco Pure Sunflower Oil 1L', category: 'زيوت طعام', totalRevenue: 1299862.0, totalUnits: 10300, revenueSharePct: 26.8, cumulativeSharePct: 61.0, isTop80Contributor: true),
        ParetoSkuItemModel(barcode: '6221155001258', skuName: 'Adeco Pure Corn Oil 800ml', category: 'زيوت طعام', totalRevenue: 897292.0, totalUnits: 7110, revenueSharePct: 18.5, cumulativeSharePct: 79.5, isTop80Contributor: true),
        ParetoSkuItemModel(barcode: '6221155002019', skuName: 'Adeco Premium Tomato Paste 380g', category: 'صلصة ومعلبات', totalRevenue: 596578.0, totalUnits: 4730, revenueSharePct: 12.3, cumulativeSharePct: 91.8, isTop80Contributor: false),
        ParetoSkuItemModel(barcode: '6221155003016', skuName: 'Adeco Traditional Fava Beans 400g', category: 'بقوليات ومعلبات', totalRevenue: 397720.0, totalUnits: 3160, revenueSharePct: 8.2, cumulativeSharePct: 100.0, isTop80Contributor: false),
      ],
    );
  }

  @override
  List<SellOutRecordModel> records(
    ApiClient api, {
    String? chain,
    String? storeId,
    String? category,
    String? query,
    String? startDate,
    String? endDate,
  }) {
    if (api.isCurrentTenantCleared) {
      return const [];
    }
    final cleanSlug = ApiClient.normalizeDataTenantSlug(api.tenantId);
    List<SellOutRecordModel> list;

    if (cleanSlug == 'unilever') {
      list = [
        SellOutRecordModel(
          recordId: 'rec_uni_001',
          retailerChain: 'carrefour',
          storeId: 'uni_crf_cairo_festival',
          storeName: 'كارفور كايرو فيستيفال سيتي',
          barcode: '6221155101011',
          skuName: 'Lipton Yellow Label Tea 100 Bags',
          category: 'مشروبات ساخنة وشاي',
          quantitySold: 220,
          netRevenue: 20900.0,
          unitPrice: 95.0,
          transactionDate: '2026-03-07',
        ),
        SellOutRecordModel(
          recordId: 'rec_uni_002',
          retailerChain: 'spinneys',
          storeId: 'uni_spi_cairo_rehab',
          storeName: 'سبينيس - مدينة الرحاب',
          barcode: '6221155101028',
          skuName: 'Dove Moisturizing Beauty Bar 4x100g',
          category: 'عناية شخصية',
          quantitySold: 145,
          netRevenue: 20300.0,
          unitPrice: 140.0,
          transactionDate: '2026-03-07',
        ),
        SellOutRecordModel(
          recordId: 'rec_uni_003',
          retailerChain: 'carrefour',
          storeId: 'uni_crf_alex_citycentre',
          storeName: 'كارفور سيتي سنتر الإسكندرية',
          barcode: '6221155101035',
          skuName: 'Omo Automatic Laundry Powder 4kg',
          category: 'منظفات منزلية',
          quantitySold: 110,
          netRevenue: 28600.0,
          unitPrice: 260.0,
          transactionDate: '2026-03-06',
        ),
        SellOutRecordModel(
          recordId: 'rec_uni_004',
          retailerChain: 'spinneys',
          storeId: 'uni_spi_giza_sheikhzayed',
          storeName: 'سبينيس - الشيخ زايد',
          barcode: '6221155101042',
          skuName: 'Knorr Chicken Stock Cubes 24s',
          category: 'إضافات طهي ومرقة',
          quantitySold: 260,
          netRevenue: 16900.0,
          unitPrice: 65.0,
          transactionDate: '2026-03-06',
        ),
        SellOutRecordModel(
          recordId: 'rec_uni_005',
          retailerChain: 'carrefour',
          storeId: 'uni_crf_cairo_maadi',
          storeName: 'كارفور المعادي سيتي سنتر',
          barcode: '6221155101059',
          skuName: 'Axe Dark Temptation Deodorant 150ml',
          category: 'عناية شخصية',
          quantitySold: 130,
          netRevenue: 14950.0,
          unitPrice: 115.0,
          transactionDate: '2026-03-05',
        ),
      ];
    } else if (cleanSlug == 'pepsi') {
      list = [
        SellOutRecordModel(
          recordId: 'rec_pep_001',
          retailerChain: 'carrefour',
          storeId: 'pep_crf_cairo_citystars',
          storeName: 'كارفور سيتي ستارز',
          barcode: '6221155201018',
          skuName: 'Pepsi Cola Cans Multipack 6x330ml',
          category: 'مشروبات غازية',
          quantitySold: 310,
          netRevenue: 27900.0,
          unitPrice: 90.0,
          transactionDate: '2026-03-07',
        ),
        SellOutRecordModel(
          recordId: 'rec_pep_002',
          retailerChain: 'fathalla',
          storeId: 'pep_fat_alex_smouha',
          storeName: 'فتح الله جملة ماركت - سموحة',
          barcode: '6221155201025',
          skuName: 'Chipsy Family Pack Tomato 165g',
          category: 'مقرمشات وسناكس',
          quantitySold: 450,
          netRevenue: 11250.0,
          unitPrice: 25.0,
          transactionDate: '2026-03-07',
        ),
        SellOutRecordModel(
          recordId: 'rec_pep_003',
          retailerChain: 'gomla',
          storeId: 'pep_gom_cairo_nasrcity',
          storeName: 'جملة ماركت - مدينة نصر',
          barcode: '6221155201032',
          skuName: 'Mirinda Orange 2L PET',
          category: 'مشروبات غازية',
          quantitySold: 380,
          netRevenue: 13300.0,
          unitPrice: 35.0,
          transactionDate: '2026-03-06',
        ),
        SellOutRecordModel(
          recordId: 'rec_pep_004',
          retailerChain: 'carrefour',
          storeId: 'pep_crf_giza_dandy',
          storeName: 'كارفور داندي مول',
          barcode: '6221155201049',
          skuName: '7UP Lemon & Lime 1L PET',
          category: 'مشروبات غازية',
          quantitySold: 290,
          netRevenue: 6380.0,
          unitPrice: 22.0,
          transactionDate: '2026-03-06',
        ),
        SellOutRecordModel(
          recordId: 'rec_pep_005',
          retailerChain: 'fathalla',
          storeId: 'pep_fat_alex_stanley',
          storeName: 'فتح الله - ستانلي',
          barcode: '6221155201056',
          skuName: 'Doritos Nacho Cheese 140g',
          category: 'مقرمشات وسناكس',
          quantitySold: 265,
          netRevenue: 7950.0,
          unitPrice: 30.0,
          transactionDate: '2026-03-05',
        ),
      ];
    } else if (cleanSlug != 'adeco') {
      final brandTitle = ApiClient.formatBrandTitle(cleanSlug);
      list = [
        SellOutRecordModel(
          recordId: 'rec_${cleanSlug}_001',
          retailerChain: 'carrefour',
          storeId: '${cleanSlug}_crf_cairo_maadi',
          storeName: 'كارفور المعادي سيتي سنتر',
          barcode: '6221155901010',
          skuName: '$brandTitle Full Cream Milk 1L',
          category: 'ألبان ومشتقاتها',
          quantitySold: 240,
          netRevenue: 10800.0,
          unitPrice: 45.0,
          transactionDate: '2026-03-07',
        ),
        SellOutRecordModel(
          recordId: 'rec_${cleanSlug}_002',
          retailerChain: 'fathalla',
          storeId: '${cleanSlug}_fat_alex_smouha',
          storeName: 'فتح الله جملة ماركت - سموحة',
          barcode: '6221155901027',
          skuName: '$brandTitle Natural Yogurt 6x105g',
          category: 'ألبان ومشتقاتها',
          quantitySold: 195,
          netRevenue: 9360.0,
          unitPrice: 48.0,
          transactionDate: '2026-03-07',
        ),
        SellOutRecordModel(
          recordId: 'rec_${cleanSlug}_003',
          retailerChain: 'gomla',
          storeId: '${cleanSlug}_gom_cairo_nasrcity',
          storeName: 'جملة ماركت - مدينة نصر',
          barcode: '6221155901034',
          skuName: '$brandTitle Pure Orange Juice 1L',
          category: 'عصائر ومشروبات',
          quantitySold: 170,
          netRevenue: 6800.0,
          unitPrice: 40.0,
          transactionDate: '2026-03-06',
        ),
      ];
    } else {
      list = [
        SellOutRecordModel(
          recordId: 'rec_adco_legacy_001',
          retailerChain: 'carrefour',
          storeId: 'crf_cairo_maadi',
          storeName: 'كارفور المعادي سيتي سنتر',
          barcode: '6221155001014',
          skuName: 'Adeco Extra Virgin Olive Oil 500ml',
          category: 'زيوت ودهون',
          quantitySold: 120,
          netRevenue: 18000.0,
          unitPrice: 150.0,
          transactionDate: '2026-03-07',
        ),
        SellOutRecordModel(
          recordId: 'rec_adco_legacy_002',
          retailerChain: 'fathalla',
          storeId: 'fat_alex_smouha',
          storeName: 'فتح الله جملة ماركت - سموحة',
          barcode: '6221155001021',
          skuName: 'Adeco Sunflower Oil 1L',
          category: 'زيوت ودهون',
          quantitySold: 250,
          netRevenue: 22500.0,
          unitPrice: 90.0,
          transactionDate: '2026-03-07',
        ),
        SellOutRecordModel(
          recordId: 'rec_adco_legacy_003',
          retailerChain: 'gomla',
          storeId: 'gom_cairo_nasrcity',
          storeName: 'جملة ماركت - مدينة نصر',
          barcode: '6221155001038',
          skuName: 'Adeco Corn Oil 1.5L',
          category: 'زيوت ودهون',
          quantitySold: 180,
          netRevenue: 23400.0,
          unitPrice: 130.0,
          transactionDate: '2026-03-06',
        ),
        SellOutRecordModel(
          recordId: 'rec_adco_legacy_004',
          retailerChain: 'spinneys',
          storeId: 'spi_giza_mollarab',
          storeName: 'سبينيس - مول العرب',
          barcode: '6221155001045',
          skuName: 'Adeco Natural Tomato Paste 380g',
          category: 'صلصة ومعجون طماطم',
          quantitySold: 300,
          netRevenue: 7500.0,
          unitPrice: 25.0,
          transactionDate: '2026-03-06',
        ),
        SellOutRecordModel(
          recordId: 'rec_adco_legacy_005',
          retailerChain: 'fathalla',
          storeId: 'fat_alex_stanley',
          storeName: 'فتح الله - ستانلي',
          barcode: '6221155001052',
          skuName: 'Adeco Green Olives Pitted 400g',
          category: 'مخللات ومعلبات',
          quantitySold: 150,
          netRevenue: 6000.0,
          unitPrice: 40.0,
          transactionDate: '2026-03-05',
        ),
        SellOutRecordModel(
          recordId: 'rec_adco_001',
          retailerChain: 'fathalla',
          storeId: 'fat_rehab_city',
          storeName: 'فرع فتح الله - مدينة الرحاب',
          barcode: '62230004145650',
          skuName: 'ديفا هاند ووش500مل بامب + لتر هديه توت برى',
          category: 'هاند وواش',
          quantitySold: 1455,
          netRevenue: 105921.0,
          unitPrice: 73.0,
          transactionDate: '2026-01-31',
        ),
        SellOutRecordModel(
          recordId: 'rec_adco_002',
          retailerChain: 'beet-elgomla',
          storeId: 'beet_mohandessin',
          storeName: 'فرع بيت الجملة - المهندسين',
          barcode: '6223000239438',
          skuName: 'فيبا 3 كجم 1 روائح عاديه + 1 روائح مميزه',
          category: 'صابون سائل اطباق',
          quantitySold: 623,
          netRevenue: 99043.0,
          unitPrice: 159.0,
          transactionDate: '2026-01-31',
        ),
        SellOutRecordModel(
          recordId: 'rec_adco_003',
          retailerChain: 'institutions',
          storeId: 'inst_giza_b2b',
          storeName: 'قطاع المؤسسات والفنادق - توريد الجيزة',
          barcode: '6223000239438',
          skuName: 'فيبا 3 كجم 1 روائح عاديه + 1 روائح مميزه براميل توريدات',
          category: 'صابون سائل اطباق',
          quantitySold: 498,
          netRevenue: 74417.0,
          unitPrice: 149.0,
          transactionDate: '2026-01-31',
        ),
        SellOutRecordModel(
          recordId: 'rec_adco_004',
          retailerChain: 'gomla',
          storeId: 'gom_loran',
          storeName: 'فرع جملة ماركت - لوران الإسكندرية',
          barcode: '6223000232514',
          skuName: 'فيبا صابون سائل للاطباق بالليمون 2 لتر',
          category: 'صابون سائل اطباق',
          quantitySold: 567,
          netRevenue: 65175.0,
          unitPrice: 115.0,
          transactionDate: '2026-01-31',
        ),
        SellOutRecordModel(
          recordId: 'rec_adco_005',
          retailerChain: 'carrefour',
          storeId: 'crf_maadi',
          storeName: 'كارفور المعادي سيتي سنتر',
          barcode: '6223000239438',
          skuName: 'فيبا 3 كجم 1 روائح عاديه + 1 روائح مميزه',
          category: 'صابون سائل اطباق',
          quantitySold: 362,
          netRevenue: 55607.0,
          unitPrice: 154.0,
          transactionDate: '2026-01-31',
        ),
        SellOutRecordModel(
          recordId: 'rec_adco_006',
          retailerChain: 'beet-elgomla',
          storeId: 'beet_tagamoa',
          storeName: 'فرع بيت الجملة - التجمع الخامس',
          barcode: '6223000239438',
          skuName: 'فيبا 3 كجم 1 روائح عاديه + 1 روائح مميزه',
          category: 'صابون سائل اطباق',
          quantitySold: 364,
          netRevenue: 53266.0,
          unitPrice: 146.0,
          transactionDate: '2026-01-31',
        ),
        SellOutRecordModel(
          recordId: 'rec_adco_007',
          retailerChain: 'institutions',
          storeId: 'inst_hospitals',
          storeName: 'قطاع المستشفيات والشركات - التوريدات الطبية',
          barcode: '6223000239438',
          skuName: 'فيبا 3 كجم 1 روائح عاديه + 1 روائح مميزه',
          category: 'صابون سائل اطباق',
          quantitySold: 266,
          netRevenue: 42492.0,
          unitPrice: 160.0,
          transactionDate: '2026-01-31',
        ),
        SellOutRecordModel(
          recordId: 'rec_adco_008',
          retailerChain: 'spinneys',
          storeId: 'spi_mollarab',
          storeName: 'سبينيس - مول العرب',
          barcode: '62230004145643',
          skuName: 'فلمنجا جيل اوتوماتيك لافندر 2.5كجم',
          category: 'مساحيق جيل اوتوماتيك',
          quantitySold: 294,
          netRevenue: 41829.0,
          unitPrice: 142.0,
          transactionDate: '2026-01-31',
        ),
        SellOutRecordModel(
          recordId: 'rec_adco_009',
          retailerChain: 'fathalla',
          storeId: 'fat_gardenia',
          storeName: 'فرع فتح الله - جاردينيا',
          barcode: '6223000239438',
          skuName: 'فيبا 3 كجم 1 روائح عاديه + 1 روائح مميزه',
          category: 'صابون سائل اطباق',
          quantitySold: 253,
          netRevenue: 38771.0,
          unitPrice: 153.0,
          transactionDate: '2026-01-31',
        ),
        SellOutRecordModel(
          recordId: 'rec_adco_010',
          retailerChain: 'beet-elgomla',
          storeId: 'beet_nasrcity',
          storeName: 'فرع بيت الجملة - مدينة نصر',
          barcode: '62230004145643',
          skuName: 'فلمنجا جيل اوتوماتيك لافندر 2.5كجم',
          category: 'مساحيق جيل اوتوماتيك',
          quantitySold: 255,
          netRevenue: 38122.0,
          unitPrice: 150.0,
          transactionDate: '2026-01-31',
        ),
        SellOutRecordModel(
          recordId: 'rec_adco_011',
          retailerChain: 'institutions',
          storeId: 'inst_ministries',
          storeName: 'قطاع الوزارات والهيئات - التوريد المركزي',
          barcode: '6223000232620',
          skuName: 'فيبا كلور مبيض للأقمشة والأسطح 1 لتر',
          category: 'كلور ابيض و الوان',
          quantitySold: 310,
          netRevenue: 28900.0,
          unitPrice: 93.0,
          transactionDate: '2026-01-31',
        ),
      ];
    }

    var filtered = list;
    if (chain != null && chain.isNotEmpty && chain != 'all' && chain != 'الكل') {
      filtered = filtered.where((r) => r.retailerChain.toLowerCase() == chain.toLowerCase()).toList();
    }
    if (storeId != null && storeId.isNotEmpty && storeId != 'all' && storeId != 'الكل') {
      final s = storeId.toLowerCase().trim();
      filtered = filtered.where((r) =>
          r.storeId.toLowerCase() == s ||
          r.storeName.toLowerCase() == s ||
          r.storeName.toLowerCase().contains(s) ||
          s.contains(r.storeId.toLowerCase()) ||
          (s.startsWith('fat_') && r.storeId.toLowerCase().contains(s.substring(4)))).toList();
    }
    if (category != null && category.isNotEmpty) {
      filtered = filtered.where((r) => r.category == category).toList();
    }
    if (query != null && query.isNotEmpty) {
      final q = query.toLowerCase();
      filtered = filtered.where((r) =>
          r.skuName.toLowerCase().contains(q) ||
          r.barcode.toLowerCase().contains(q) ||
          r.storeName.toLowerCase().contains(q) ||
          r.category.toLowerCase().contains(q)).toList();
    }
    if (startDate != null && startDate.startsWith('2025')) {
      filtered = filtered
          .map(
            (r) => SellOutRecordModel(
              recordId: '${r.recordId}_2025',
              retailerChain: r.retailerChain,
              storeId: r.storeId,
              storeName: r.storeName,
              barcode: r.barcode,
              skuName: r.skuName,
              category: r.category,
              supplier: r.supplier,
              isOwnBrand: r.isOwnBrand,
              quantitySold: (r.quantitySold * 0.85).round().clamp(1, 999999),
              netRevenue: double.parse((r.netRevenue * 0.793).toStringAsFixed(2)),
              unitPrice: r.unitPrice,
              recommendedPrice: r.recommendedPrice,
              transactionDate: r.transactionDate.replaceFirst('2026-', '2025-'),
            ),
          )
          .toList();
    }
    if (startDate != null && startDate.isNotEmpty) {
      filtered = filtered.where((r) => r.transactionDate.compareTo(startDate) >= 0).toList();
    }
    if (endDate != null && endDate.isNotEmpty) {
      filtered = filtered.where((r) => r.transactionDate.compareTo(endDate) <= 0).toList();
    }
    return filtered;
  }

  @override
  List<OOSAlertModel> oosAlerts(ApiClient api) {
    if (api.isCurrentTenantCleared) {
      return const [];
    }
    final cleanSlug = ApiClient.normalizeDataTenantSlug(api.tenantId);
    if (cleanSlug == 'unilever') {
      return [
        OOSAlertModel(
          alertId: 'oos_uni_001',
          retailerChain: 'carrefour',
          storeId: 'uni_crf_cairo_festival',
          storeName: 'كارفور كايرو فيستيفال سيتي',
          barcode: '6221155101011',
          skuName: 'Lipton Yellow Label Tea 100 Bags',
          category: 'مشروبات ساخنة وشاي',
          estimatedLostDailyCost: 11400.0,
          consecutiveDaysOOS: 4,
          severity: 'critical',
        ),
        OOSAlertModel(
          alertId: 'oos_uni_002',
          retailerChain: 'spinneys',
          storeId: 'uni_spi_cairo_rehab',
          storeName: 'سبينيس - مدينة الرحاب',
          barcode: '6221155101028',
          skuName: 'Dove Moisturizing Beauty Bar 4x100g',
          category: 'عناية شخصية',
          estimatedLostDailyCost: 6250.0,
          consecutiveDaysOOS: 3,
          severity: 'high',
        ),
        OOSAlertModel(
          alertId: 'oos_uni_003',
          retailerChain: 'carrefour',
          storeId: 'uni_crf_alex_citycentre',
          storeName: 'كارفور سيتي سنتر الإسكندرية',
          barcode: '6221155101035',
          skuName: 'Omo Automatic Laundry Powder 4kg',
          category: 'منظفات منزلية',
          estimatedLostDailyCost: 4800.0,
          consecutiveDaysOOS: 2,
          severity: 'medium',
        ),
      ];
    }
    if (cleanSlug == 'pepsi') {
      return [
        OOSAlertModel(
          alertId: 'oos_pep_001',
          retailerChain: 'carrefour',
          storeId: 'pep_crf_cairo_citystars',
          storeName: 'كارفور سيتي ستارز',
          barcode: '6221155201018',
          skuName: 'Pepsi Cola Cans Multipack 6x330ml',
          category: 'مشروبات غازية',
          estimatedLostDailyCost: 14200.0,
          consecutiveDaysOOS: 5,
          severity: 'critical',
        ),
        OOSAlertModel(
          alertId: 'oos_pep_002',
          retailerChain: 'fathalla',
          storeId: 'pep_fat_alex_smouha',
          storeName: 'فتح الله جملة ماركت - سموحة',
          barcode: '6221155201025',
          skuName: 'Chipsy Family Pack Tomato 165g',
          category: 'مقرمشات وسناكس',
          estimatedLostDailyCost: 5900.0,
          consecutiveDaysOOS: 3,
          severity: 'high',
        ),
        OOSAlertModel(
          alertId: 'oos_pep_003',
          retailerChain: 'gomla',
          storeId: 'pep_gom_cairo_nasrcity',
          storeName: 'جملة ماركت - مدينة نصر',
          barcode: '6221155201032',
          skuName: 'Mirinda Orange 2L PET',
          category: 'مشروبات غازية',
          estimatedLostDailyCost: 3100.0,
          consecutiveDaysOOS: 2,
          severity: 'medium',
        ),
      ];
    }
    if (cleanSlug != 'adeco') {
      final brandTitle = ApiClient.formatBrandTitle(cleanSlug);
      return [
        OOSAlertModel(
          alertId: 'oos_${cleanSlug}_001',
          retailerChain: 'carrefour',
          storeId: '${cleanSlug}_crf_cairo_maadi',
          storeName: 'كارفور المعادي سيتي سنتر',
          barcode: '6221155901010',
          skuName: '$brandTitle Full Cream Milk 1L',
          category: 'ألبان ومشتقاتها',
          estimatedLostDailyCost: 7800.0,
          consecutiveDaysOOS: 4,
          severity: 'critical',
        ),
        OOSAlertModel(
          alertId: 'oos_${cleanSlug}_002',
          retailerChain: 'fathalla',
          storeId: '${cleanSlug}_fat_alex_smouha',
          storeName: 'فتح الله جملة ماركت - سموحة',
          barcode: '6221155901027',
          skuName: '$brandTitle Natural Yogurt 6x105g',
          category: 'ألبان ومشتقاتها',
          estimatedLostDailyCost: 4200.0,
          consecutiveDaysOOS: 3,
          severity: 'high',
        ),
      ];
    }

    return [
      OOSAlertModel(
        alertId: 'oos_adco_001',
        retailerChain: 'fathalla',
        storeId: 'fat_cairo_badr',
        storeName: 'فتح الله - مدينة بدر',
        barcode: '6221155001011',
        skuName: 'فيبا سائل غسيل أطباق بالليمون 4 لتر',
        brand: 'فيبا / فيفا (Feba / Viva)',
        category: 'منظفات منزلية',
        estimatedLostDailyCost: 4500.0,
        consecutiveDaysOOS: 6,
        severity: 'critical',
      ),
      OOSAlertModel(
        alertId: 'oos_adco_002',
        retailerChain: 'fathalla',
        storeId: 'fat_alex_nice',
        storeName: 'فتح الله - نيس',
        barcode: '6221155001028',
        skuName: 'ديفا مسحوق غسيل أوتوماتيك 8 كجم',
        brand: 'ديفا (Diva)',
        category: 'مساحيق غسيل',
        estimatedLostDailyCost: 6200.0,
        consecutiveDaysOOS: 5,
        severity: 'high',
      ),
      OOSAlertModel(
        alertId: 'oos_adco_003',
        retailerChain: 'fathalla',
        storeId: 'fat_alex_asafra',
        storeName: 'فتح الله - العصافرة',
        barcode: '6221155001035',
        skuName: 'فيبا سائل غسيل أطباق تفاح 3 لتر',
        brand: 'فيبا / فيفا (Feba / Viva)',
        category: 'منظفات منزلية',
        estimatedLostDailyCost: 5100.0,
        consecutiveDaysOOS: 7,
        severity: 'critical',
      ),
      OOSAlertModel(
        alertId: 'oos_adco_004',
        retailerChain: 'fathalla',
        storeId: 'fat_alex_smouha',
        storeName: 'فتح الله - سموحة',
        barcode: '6221155001042',
        skuName: 'نيفيا مزيل عرق رول أون 50 مل',
        brand: 'نيفيا (Nivea)',
        category: 'عناية شخصية',
        estimatedLostDailyCost: 2800.0,
        consecutiveDaysOOS: 3,
        severity: 'high',
      ),
      OOSAlertModel(
        alertId: 'oos_adco_005',
        retailerChain: 'fathalla',
        storeId: 'fat_cairo_badr',
        storeName: 'فتح الله - مدينة بدر',
        barcode: '6221155001059',
        skuName: 'نيفيا كريم ترطيب عميق 250 مل',
        brand: 'نيفيا (Nivea)',
        category: 'عناية شخصية',
        estimatedLostDailyCost: 3600.0,
        consecutiveDaysOOS: 4,
        severity: 'critical',
      ),
      OOSAlertModel(
        alertId: 'oos_adco_006',
        retailerChain: 'fathalla',
        storeId: 'fat_alex_sanstefano',
        storeName: 'فتح الله - سان ستيفانو',
        barcode: '6221155001066',
        skuName: 'ماكسيل ماجيك منظف أفران وشوايات 500 مل',
        brand: 'ماكسيل (Maxell)',
        category: 'منظفات متخصصة',
        estimatedLostDailyCost: 3400.0,
        consecutiveDaysOOS: 4,
        severity: 'high',
      ),
      OOSAlertModel(
        alertId: 'oos_adco_007',
        retailerChain: 'fathalla',
        storeId: 'fat_alex_mansheya',
        storeName: 'فتح الله - المنشية',
        barcode: '6221155001073',
        skuName: 'فلڤيتا منعم ومعطر أقمشة مركز 1.5 لتر',
        brand: 'فلڤيتا (Velveta)',
        category: 'عناية بالأقمشة',
        estimatedLostDailyCost: 4100.0,
        consecutiveDaysOOS: 3,
        severity: 'high',
      ),
      OOSAlertModel(
        alertId: 'oos_adco_008',
        retailerChain: 'fathalla',
        storeId: 'fat_alex_nice',
        storeName: 'فتح الله - نيس',
        barcode: '6221155001080',
        skuName: 'كلوريل مبيض ومعقم ملابس 1 لتر',
        brand: 'كلوريل (Clorel)',
        category: 'منظفات منزلية',
        estimatedLostDailyCost: 2900.0,
        consecutiveDaysOOS: 2,
        severity: 'medium',
      ),
    ];
  }

  @override
  OOSMonitorResponseModel oosReport(ApiClient api, List<OOSAlertModel> alerts) {
    final brandMap = <String, OOSBrandSummaryModel>{};
    final branchMap = <String, OOSBranchSummaryModel>{};
    final brandBranchSeen = <String, Set<String>>{};
    final branchBrandSeen = <String, Set<String>>{};

    double totalCost = 0.0;
    int criticalCount = 0;

    for (final a in alerts) {
      totalCost += a.estimatedLostDailyCost;
      if (a.severity == 'critical') criticalCount++;

      final bName = a.brand.isNotEmpty ? a.brand : 'أصناف عامة';
      final existingBrand = brandMap[bName];
      brandBranchSeen.putIfAbsent(bName, () => <String>{});
      if (a.storeName.isNotEmpty) {
        brandBranchSeen[bName]!.add(a.storeName);
      }

      if (existingBrand == null) {
        brandMap[bName] = OOSBrandSummaryModel(
          brand: bName,
          oosItemsCount: 1,
          impactedBranches: brandBranchSeen[bName]!.toList(),
          branchesCount: brandBranchSeen[bName]!.length,
          totalLostDailyCost: a.estimatedLostDailyCost,
          maxDaysOOS: a.consecutiveDaysOOS,
        );
      } else {
        brandMap[bName] = OOSBrandSummaryModel(
          brand: bName,
          oosItemsCount: existingBrand.oosItemsCount + 1,
          impactedBranches: brandBranchSeen[bName]!.toList(),
          branchesCount: brandBranchSeen[bName]!.length,
          totalLostDailyCost: existingBrand.totalLostDailyCost + a.estimatedLostDailyCost,
          maxDaysOOS: a.consecutiveDaysOOS > existingBrand.maxDaysOOS ? a.consecutiveDaysOOS : existingBrand.maxDaysOOS,
        );
      }

      final brName = a.storeName.isNotEmpty ? a.storeName : a.storeId;
      branchBrandSeen.putIfAbsent(brName, () => <String>{});
      if (bName.isNotEmpty) branchBrandSeen[brName]!.add(bName);

      final existingBranch = branchMap[brName];
      if (existingBranch == null) {
        branchMap[brName] = OOSBranchSummaryModel(
          branchName: brName,
          retailerChain: a.retailerChain,
          oosItemsCount: 1,
          brandsAffected: branchBrandSeen[brName]!.toList(),
          totalLostDailyCost: a.estimatedLostDailyCost,
        );
      } else {
        branchMap[brName] = OOSBranchSummaryModel(
          branchName: brName,
          retailerChain: a.retailerChain,
          oosItemsCount: existingBranch.oosItemsCount + 1,
          brandsAffected: branchBrandSeen[brName]!.toList(),
          totalLostDailyCost: existingBranch.totalLostDailyCost + a.estimatedLostDailyCost,
        );
      }
    }

    final brandSummaries = brandMap.values.toList()
      ..sort((a, b) => b.totalLostDailyCost.compareTo(a.totalLostDailyCost));
    final branchSummaries = branchMap.values.toList()
      ..sort((a, b) => b.totalLostDailyCost.compareTo(a.totalLostDailyCost));

    final topBrand = brandSummaries.isNotEmpty ? brandSummaries.first.brand : 'غير متوفر';
    final topBranch = branchSummaries.isNotEmpty ? branchSummaries.first.branchName : 'غير متوفر';
    final monthlyLoss = totalCost * 30.0;

    final aiAnalysis = OOSAIAnalysisModel(
      modelUsed: 'Gemini 1.5 Pro / CPFR Intelligence Engine',
      generatedAt: DateTime.now().toString().substring(0, 16),
      executiveSummaryAr:
          'تحليل الذكاء الاصطناعي (Gemini Root-Cause AI Engine): تم رصد ${alerts.length} حالة انعدام مخزون (OOS) بإجمالي خسارة يومية مقدرة ${totalCost.toStringAsFixed(0)} ج.م (ما يعادل ${monthlyLoss.toStringAsFixed(0)} ج.م شهرياً). العلامة التجارية الأكثر تضرراً هي "$topBrand" وأكثر الفروع تأثراً هو "$topBranch". يوصى بالتدخل الفوري لإعادة التوازن المخزني عبر إصدار أوامر توريد طارئة.',
      executiveSummaryEn:
          'Gemini Root-Cause AI Analysis: ${alerts.length} OOS incidents detected with estimated daily lost revenue of ${totalCost.toStringAsFixed(0)} EGP. Top impacted brand is "$topBrand" and top branch is "$topBranch". Immediate replenishment recommended.',
      rootCausesAr: [
        'تأخر دورات التوريد وإعادة الطلب (Supply Lead-Time Lag) مقارنة بمعدلات السحب اليومي المرتفعة بالهايبر ماركت.',
        'تركّز العجز في علامات تجارية أساسية عالية الدوران ($topBrand) مما يؤثر مباشرة على حصة الرف وحجم المبيعات.',
        'اختناقات لوجستية وتفاوت في أولوية التوزيع الإقليمي بين الفروع المركزية والفروع الطرفية.',
        'عدم انضباط الحد الأدنى لمخزون الأمان (Safety Stock Threshold) في نقاط البيع المذكورة.',
      ],
      immediateActionsAr: [
        'إصدار أمر توريد طارئ (Emergency Purchase Order) للأصناف التابعة لـ $topBrand خلال 24 ساعة.',
        'إعادة موازنة المخزون (Inter-branch Stock Transfer) لصالح $topBranch من أقرب مستودع إقليمي.',
        'رفع حد نقطة إعادة الطلب (ROP) بنسبة 20% لتجنب تكرار الانعدام خلال عطلات نهاية الأسبوع ومواسم الذروة.',
        'تفعيل تنبيهات فورية للمشرفين الميدانيين لمتابعة ملء الأرفف فور استلام التوريدات.',
      ],
      criticalSKUsCount: criticalCount,
      topImpactedBranch: topBranch,
      topImpactedBrand: topBrand,
      projectedMonthlyLossEGP: monthlyLoss,
    );

    return OOSMonitorResponseModel(
      totalIncidents: alerts.length,
      totalLostDailyCost: totalCost,
      alerts: alerts,
      brandSummaries: brandSummaries,
      branchSummaries: branchSummaries,
      aiAnalysis: aiAnalysis,
    );
  }

  @override
  List<StoreBenchmarkItem> storeMatrix(ApiClient api, {String? region, String? tier, String? chain, int? year}) {
    if (api.isCurrentTenantCleared) {
      return const [];
    }
    final cleanSlug = ApiClient.normalizeDataTenantSlug(api.tenantId);
    if (cleanSlug == 'adeco' &&
        year != null &&
        chain != null &&
        chain.toLowerCase() == 'fathalla') {
      final double yrFactor = year == 2025 ? 0.793 : (year == 2024 ? 0.65 : 1.0);
      final baseRevs = <double>[
        6332337.0, 2989619.0, 2737349.0, 2385410.0, 2145820.0, 1984310.0,
        1842600.0, 1712400.0, 1598200.0, 1485900.0, 1392400.0, 1284500.0,
        1195200.0, 1124800.0, 1054300.0, 984200.0, 912500.0, 845600.0,
        782400.0, 724100.0, 668500.0, 612400.0, 558900.0, 504200.0,
        452800.0, 402100.0, 354600.0, 308400.0, 264200.0, 218500.0,
        168400.0, 114200.0, 52443.0, 38936.5,
      ];
      final result = <StoreBenchmarkItem>[];
      for (int i = 0; i < ApiClient.defaultFathalla34Branches.length; i++) {
        final b = ApiClient.defaultFathalla34Branches[i];
        final baseRev = i < baseRevs.length ? baseRevs[i] : 50000.0;
        final rev = double.parse((baseRev * yrFactor).toStringAsFixed(2));
        final units = (rev / 73.5).round();
        result.add(
          StoreBenchmarkItem(
            storeId: (b['id'] ?? 'fat_$i').toString(),
            storeName: (b['branch_name'] ?? 'فرع فتح الله').toString(),
            retailerChain: 'fathalla',
            region: (b['governorate'] ?? 'الإسكندرية').toString(),
            tier: rev >= 1500000 ? 'Tier A' : (rev >= 500000 ? 'Tier B' : 'Tier C'),
            totalRevenue: rev,
            totalUnits: units,
            velocityUnitsPerDay: double.parse((units / 30.0).toStringAsFixed(1)),
            rank: i + 1,
          ),
        );
      }
      return result;
    }
    List<StoreBenchmarkItem> list;

    if (cleanSlug == 'unilever') {
      list = [
        StoreBenchmarkItem(
          storeId: 'uni_crf_cairo_festival',
          storeName: 'كارفور كايرو فيستيفال سيتي',
          retailerChain: 'carrefour',
          region: 'القاهرة الكبرى',
          tier: 'Tier A',
          totalRevenue: 984200.0,
          totalUnits: 8420,
          velocityUnitsPerDay: 280.7,
          rank: 1,
        ),
        StoreBenchmarkItem(
          storeId: 'uni_crf_cairo_maadi',
          storeName: 'كارفور المعادي سيتي سنتر',
          retailerChain: 'carrefour',
          region: 'القاهرة الكبرى',
          tier: 'Tier A',
          totalRevenue: 845600.0,
          totalUnits: 7180,
          velocityUnitsPerDay: 239.3,
          rank: 2,
        ),
        StoreBenchmarkItem(
          storeId: 'uni_spi_cairo_rehab',
          storeName: 'سبينيس - مدينة الرحاب',
          retailerChain: 'spinneys',
          region: 'القاهرة الكبرى',
          tier: 'Tier A',
          totalRevenue: 662400.0,
          totalUnits: 5620,
          velocityUnitsPerDay: 187.3,
          rank: 3,
        ),
        StoreBenchmarkItem(
          storeId: 'uni_crf_alex_citycentre',
          storeName: 'كارفور سيتي سنتر الإسكندرية',
          retailerChain: 'carrefour',
          region: 'شرق الإسكندرية',
          tier: 'Tier B',
          totalRevenue: 518900.0,
          totalUnits: 4410,
          velocityUnitsPerDay: 147.0,
          rank: 4,
        ),
        StoreBenchmarkItem(
          storeId: 'uni_spi_giza_sheikhzayed',
          storeName: 'سبينيس - الشيخ زايد',
          retailerChain: 'spinneys',
          region: 'القاهرة الكبرى',
          tier: 'Tier B',
          totalRevenue: 392100.0,
          totalUnits: 3340,
          velocityUnitsPerDay: 111.3,
          rank: 5,
        ),
      ];
    } else if (cleanSlug == 'pepsi') {
      list = [
        StoreBenchmarkItem(
          storeId: 'pep_crf_cairo_citystars',
          storeName: 'كارفور سيتي ستارز',
          retailerChain: 'carrefour',
          region: 'القاهرة الكبرى',
          tier: 'Tier A',
          totalRevenue: 1125400.0,
          totalUnits: 14200,
          velocityUnitsPerDay: 473.3,
          rank: 1,
        ),
        StoreBenchmarkItem(
          storeId: 'pep_fat_alex_smouha',
          storeName: 'فتح الله جملة ماركت - سموحة',
          retailerChain: 'fathalla',
          region: 'شرق الإسكندرية',
          tier: 'Tier A',
          totalRevenue: 894200.0,
          totalUnits: 11480,
          velocityUnitsPerDay: 382.7,
          rank: 2,
        ),
        StoreBenchmarkItem(
          storeId: 'pep_crf_giza_dandy',
          storeName: 'كارفور داندي مول',
          retailerChain: 'carrefour',
          region: 'القاهرة الكبرى',
          tier: 'Tier A',
          totalRevenue: 742800.0,
          totalUnits: 9520,
          velocityUnitsPerDay: 317.3,
          rank: 3,
        ),
        StoreBenchmarkItem(
          storeId: 'pep_gom_cairo_nasrcity',
          storeName: 'جملة ماركت - مدينة نصر',
          retailerChain: 'gomla',
          region: 'القاهرة الكبرى',
          tier: 'Tier B',
          totalRevenue: 564100.0,
          totalUnits: 7240,
          velocityUnitsPerDay: 241.3,
          rank: 4,
        ),
        StoreBenchmarkItem(
          storeId: 'pep_fat_alex_stanley',
          storeName: 'فتح الله - ستانلي',
          retailerChain: 'fathalla',
          region: 'شرق الإسكندرية',
          tier: 'Tier B',
          totalRevenue: 438500.0,
          totalUnits: 5620,
          velocityUnitsPerDay: 187.3,
          rank: 5,
        ),
      ];
    } else if (cleanSlug != 'adeco') {
      list = [
        StoreBenchmarkItem(
          storeId: '${cleanSlug}_crf_cairo_maadi',
          storeName: 'كارفور المعادي سيتي سنتر',
          retailerChain: 'carrefour',
          region: 'القاهرة الكبرى',
          tier: 'Tier A',
          totalRevenue: 712400.0,
          totalUnits: 6180,
          velocityUnitsPerDay: 206.0,
          rank: 1,
        ),
        StoreBenchmarkItem(
          storeId: '${cleanSlug}_fat_alex_smouha',
          storeName: 'فتح الله جملة ماركت - سموحة',
          retailerChain: 'fathalla',
          region: 'شرق الإسكندرية',
          tier: 'Tier A',
          totalRevenue: 624800.0,
          totalUnits: 5420,
          velocityUnitsPerDay: 180.7,
          rank: 2,
        ),
        StoreBenchmarkItem(
          storeId: '${cleanSlug}_gom_cairo_nasrcity',
          storeName: 'جملة ماركت - مدينة نصر',
          retailerChain: 'gomla',
          region: 'القاهرة الكبرى',
          tier: 'Tier B',
          totalRevenue: 468200.0,
          totalUnits: 4120,
          velocityUnitsPerDay: 137.3,
          rank: 3,
        ),
      ];
    } else {
      list = [
        StoreBenchmarkItem(
          storeId: 'crf_cairo_maadi',
          storeName: 'كارفور المعادي سيتي سنتر',
          retailerChain: 'carrefour',
          region: 'القاهرة الكبرى',
          tier: 'Tier A',
          totalRevenue: 852400.0,
          totalUnits: 7210,
          velocityUnitsPerDay: 240.3,
          rank: 1,
        ),
        StoreBenchmarkItem(
          storeId: 'crf_cairo_citystars',
          storeName: 'كارفور سيتي ستارز',
          retailerChain: 'carrefour',
          region: 'القاهرة الكبرى',
          tier: 'Tier A',
          totalRevenue: 785100.0,
          totalUnits: 6650,
          velocityUnitsPerDay: 221.7,
          rank: 2,
        ),
        StoreBenchmarkItem(
          storeId: 'fat_alex_smouha',
          storeName: 'فتح الله جملة ماركت - سموحة',
          retailerChain: 'fathalla',
          region: 'شرق الإسكندرية',
          tier: 'Tier A',
          totalRevenue: 692800.0,
          totalUnits: 5890,
          velocityUnitsPerDay: 196.3,
          rank: 3,
        ),
        StoreBenchmarkItem(
          storeId: 'gom_cairo_nasrcity',
          storeName: 'جملة ماركت - مدينة نصر',
          retailerChain: 'gomla',
          region: 'القاهرة الكبرى',
          tier: 'Tier B',
          totalRevenue: 548200.0,
          totalUnits: 4620,
          velocityUnitsPerDay: 154.0,
          rank: 4,
        ),
        StoreBenchmarkItem(
          storeId: 'crf_giza_dandy',
          storeName: 'كارفور داندي مول',
          retailerChain: 'carrefour',
          region: 'القاهرة الكبرى',
          tier: 'Tier B',
          totalRevenue: 489500.0,
          totalUnits: 4150,
          velocityUnitsPerDay: 138.3,
          rank: 5,
        ),
        StoreBenchmarkItem(
          storeId: 'fat_alex_stanley',
          storeName: 'فتح الله - ستانلي',
          retailerChain: 'fathalla',
          region: 'شرق الإسكندرية',
          tier: 'Tier B',
          totalRevenue: 421600.0,
          totalUnits: 3580,
          velocityUnitsPerDay: 119.3,
          rank: 6,
        ),
        StoreBenchmarkItem(
          storeId: 'spi_giza_mollarab',
          storeName: 'سبينيس - مول العرب',
          retailerChain: 'spinneys',
          region: 'القاهرة الكبرى',
          tier: 'Tier B',
          totalRevenue: 364900.0,
          totalUnits: 3100,
          velocityUnitsPerDay: 103.3,
          rank: 7,
        ),
        StoreBenchmarkItem(
          storeId: 'fat_alex_mansheya',
          storeName: 'فتح الله - المنشية',
          retailerChain: 'fathalla',
          region: 'غرب الإسكندرية',
          tier: 'Tier C',
          totalRevenue: 228300.0,
          totalUnits: 1940,
          velocityUnitsPerDay: 64.7,
          rank: 8,
        ),
      ];
    }

    var filtered = list;
    if (region != null && region.isNotEmpty && region != 'الكل' && region != 'all') {
      filtered = filtered.where((s) => s.region == region).toList();
    }
    if (tier != null && tier.isNotEmpty && tier != 'الكل' && tier != 'all') {
      filtered = filtered.where((s) => s.tier.toLowerCase() == tier.toLowerCase()).toList();
    }
    if (chain != null && chain.isNotEmpty && chain != 'الكل' && chain != 'all') {
      filtered = filtered.where((s) => s.retailerChain.toLowerCase() == chain.toLowerCase()).toList();
    }
    return filtered;
  }

  @override
  List<PricingComplianceItem> pricingCompliance(ApiClient api, {String? chain, String? category, bool? violationOnly}) {
    if (api.isCurrentTenantCleared) {
      return const [];
    }
    final cleanSlug = ApiClient.normalizeDataTenantSlug(api.tenantId);
    List<PricingComplianceItem> list;

    if (cleanSlug == 'unilever') {
      list = [
        PricingComplianceItem(
          skuName: 'Lipton Yellow Label Tea 100 Bags',
          barcode: '6221155101011',
          category: 'مشروبات ساخنة وشاي',
          retailerChain: 'carrefour',
          storeName: 'كارفور كايرو فيستيفال سيتي',
          actualPrice: 86.0,
          recommendedPrice: 95.0,
          priceDeltaPct: -9.5,
          violationType: 'under_cutting',
          isPromoActive: true,
          promoUpliftPct: 33.4,
        ),
        PricingComplianceItem(
          skuName: 'Dove Moisturizing Beauty Bar 4x100g',
          barcode: '6221155101028',
          category: 'عناية شخصية',
          retailerChain: 'carrefour',
          storeName: 'كارفور كايرو فيستيفال سيتي',
          actualPrice: 140.0,
          recommendedPrice: 140.0,
          priceDeltaPct: 0.0,
          violationType: 'compliant',
          isPromoActive: false,
          promoUpliftPct: 0.0,
        ),
        PricingComplianceItem(
          skuName: 'Omo Automatic Laundry Powder 4kg',
          barcode: '6221155101035',
          category: 'منظفات منزلية',
          retailerChain: 'spinneys',
          storeName: 'سبينيس - مدينة الرحاب',
          actualPrice: 288.0,
          recommendedPrice: 260.0,
          priceDeltaPct: 10.8,
          violationType: 'price_gouging',
          isPromoActive: false,
          promoUpliftPct: 0.0,
        ),
        PricingComplianceItem(
          skuName: 'Knorr Chicken Stock Cubes 24s',
          barcode: '6221155101042',
          category: 'إضافات طهي ومرقة',
          retailerChain: 'spinneys',
          storeName: 'سبينيس - الشيخ زايد',
          actualPrice: 65.0,
          recommendedPrice: 65.0,
          priceDeltaPct: 0.0,
          violationType: 'compliant',
          isPromoActive: false,
          promoUpliftPct: 0.0,
        ),
      ];
    } else if (cleanSlug == 'pepsi') {
      list = [
        PricingComplianceItem(
          skuName: 'Pepsi Cola Cans Multipack 6x330ml',
          barcode: '6221155201018',
          category: 'مشروبات غازية',
          retailerChain: 'carrefour',
          storeName: 'كارفور سيتي ستارز',
          actualPrice: 80.0,
          recommendedPrice: 90.0,
          priceDeltaPct: -11.1,
          violationType: 'under_cutting',
          isPromoActive: true,
          promoUpliftPct: 39.2,
        ),
        PricingComplianceItem(
          skuName: 'Chipsy Family Pack Tomato 165g',
          barcode: '6221155201025',
          category: 'مقرمشات وسناكس',
          retailerChain: 'fathalla',
          storeName: 'فتح الله جملة ماركت - سموحة',
          actualPrice: 25.0,
          recommendedPrice: 25.0,
          priceDeltaPct: 0.0,
          violationType: 'compliant',
          isPromoActive: false,
          promoUpliftPct: 0.0,
        ),
        PricingComplianceItem(
          skuName: 'Mirinda Orange 2L PET',
          barcode: '6221155201032',
          category: 'مشروبات غازية',
          retailerChain: 'gomla',
          storeName: 'جملة ماركت - مدينة نصر',
          actualPrice: 39.0,
          recommendedPrice: 35.0,
          priceDeltaPct: 11.4,
          violationType: 'price_gouging',
          isPromoActive: false,
          promoUpliftPct: 0.0,
        ),
        PricingComplianceItem(
          skuName: 'Doritos Nacho Cheese 140g',
          barcode: '6221155201056',
          category: 'مقرمشات وسناكس',
          retailerChain: 'fathalla',
          storeName: 'فتح الله - ستانلي',
          actualPrice: 30.0,
          recommendedPrice: 30.0,
          priceDeltaPct: 0.0,
          violationType: 'compliant',
          isPromoActive: false,
          promoUpliftPct: 0.0,
        ),
      ];
    } else if (cleanSlug != 'adeco') {
      final brandTitle = ApiClient.formatBrandTitle(cleanSlug);
      list = [
        PricingComplianceItem(
          skuName: '$brandTitle Full Cream Milk 1L',
          barcode: '6221155901010',
          category: 'ألبان ومشتقاتها',
          retailerChain: 'carrefour',
          storeName: 'كارفور المعادي سيتي سنتر',
          actualPrice: 41.0,
          recommendedPrice: 45.0,
          priceDeltaPct: -8.9,
          violationType: 'under_cutting',
          isPromoActive: true,
          promoUpliftPct: 31.5,
        ),
        PricingComplianceItem(
          skuName: '$brandTitle Natural Yogurt 6x105g',
          barcode: '6221155901027',
          category: 'ألبان ومشتقاتها',
          retailerChain: 'fathalla',
          storeName: 'فتح الله جملة ماركت - سموحة',
          actualPrice: 48.0,
          recommendedPrice: 48.0,
          priceDeltaPct: 0.0,
          violationType: 'compliant',
          isPromoActive: false,
          promoUpliftPct: 0.0,
        ),
        PricingComplianceItem(
          skuName: '$brandTitle Pure Orange Juice 1L',
          barcode: '6221155901034',
          category: 'عصائر ومشروبات',
          retailerChain: 'gomla',
          storeName: 'جملة ماركت - مدينة نصر',
          actualPrice: 44.0,
          recommendedPrice: 40.0,
          priceDeltaPct: 10.0,
          violationType: 'price_gouging',
          isPromoActive: false,
          promoUpliftPct: 0.0,
        ),
      ];
    } else {
      list = [
        PricingComplianceItem(
          skuName: 'Adeco Pure Sunflower Oil 1L',
          barcode: '6221155001241',
          category: 'زيوت طعام',
          retailerChain: 'carrefour',
          storeName: 'كارفور المعادي سيتي سنتر',
          actualPrice: 98.0,
          recommendedPrice: 110.0,
          priceDeltaPct: -10.9,
          violationType: 'under_cutting',
          isPromoActive: true,
          promoUpliftPct: 34.5,
        ),
        PricingComplianceItem(
          skuName: 'Adeco Pure Corn Oil 800ml',
          barcode: '6221155001258',
          category: 'زيوت طعام',
          retailerChain: 'carrefour',
          storeName: 'كارفور المعادي سيتي سنتر',
          actualPrice: 105.0,
          recommendedPrice: 120.0,
          priceDeltaPct: -12.5,
          violationType: 'under_cutting',
          isPromoActive: true,
          promoUpliftPct: 28.4,
        ),
        PricingComplianceItem(
          skuName: 'Adeco Extra Virgin Olive Oil 500ml',
          barcode: '6221155001234',
          category: 'زيوت طعام',
          retailerChain: 'carrefour',
          storeName: 'كارفور المعادي سيتي سنتر',
          actualPrice: 250.0,
          recommendedPrice: 250.0,
          priceDeltaPct: 0.0,
          violationType: 'compliant',
          isPromoActive: false,
          promoUpliftPct: 0.0,
        ),
        PricingComplianceItem(
          skuName: 'Adeco Premium Tomato Paste 380g',
          barcode: '6221155002019',
          category: 'صلصة ومعلبات',
          retailerChain: 'carrefour',
          storeName: 'كارفور المعادي سيتي سنتر',
          actualPrice: 38.0,
          recommendedPrice: 38.0,
          priceDeltaPct: 0.0,
          violationType: 'compliant',
          isPromoActive: false,
          promoUpliftPct: 0.0,
        ),
        PricingComplianceItem(
          skuName: 'Adeco Canola Blend 750ml',
          barcode: '6221155001265',
          category: 'زيوت طعام',
          retailerChain: 'carrefour',
          storeName: 'كارفور داندي مول',
          actualPrice: 108.0,
          recommendedPrice: 120.0,
          priceDeltaPct: -10.0,
          violationType: 'under_cutting',
          isPromoActive: true,
          promoUpliftPct: 32.0,
        ),
        PricingComplianceItem(
          skuName: 'Adeco Peeled Whole Tomatoes 400g',
          barcode: '6221155002026',
          category: 'صلصة ومعلبات',
          retailerChain: 'carrefour',
          storeName: 'كارفور داندي مول',
          actualPrice: 45.0,
          recommendedPrice: 45.0,
          priceDeltaPct: 0.0,
          violationType: 'compliant',
          isPromoActive: false,
          promoUpliftPct: 0.0,
        ),
        PricingComplianceItem(
          skuName: 'Adeco Premium Tomato Paste 380g',
          barcode: '6221155002019',
          category: 'صلصة ومعلبات',
          retailerChain: 'fathalla',
          storeName: 'فتح الله جملة ماركت - سموحة',
          actualPrice: 33.0,
          recommendedPrice: 38.0,
          priceDeltaPct: -13.2,
          violationType: 'under_cutting',
          isPromoActive: true,
          promoUpliftPct: 41.2,
        ),
        PricingComplianceItem(
          skuName: 'Adeco Pure Sunflower Oil 1L',
          barcode: '6221155001241',
          category: 'زيوت طعام',
          retailerChain: 'fathalla',
          storeName: 'فتح الله جملة ماركت - سموحة',
          actualPrice: 110.0,
          recommendedPrice: 110.0,
          priceDeltaPct: 0.0,
          violationType: 'compliant',
          isPromoActive: false,
          promoUpliftPct: 0.0,
        ),
        PricingComplianceItem(
          skuName: 'Adeco Extra Virgin Olive Oil 500ml',
          barcode: '6221155001234',
          category: 'زيوت طعام',
          retailerChain: 'fathalla',
          storeName: 'فتح الله جملة ماركت - سموحة',
          actualPrice: 250.0,
          recommendedPrice: 250.0,
          priceDeltaPct: 0.0,
          violationType: 'compliant',
          isPromoActive: false,
          promoUpliftPct: 0.0,
        ),
        PricingComplianceItem(
          skuName: 'Adeco Traditional Fava Beans 400g',
          barcode: '6221155003016',
          category: 'بقوليات ومعلبات',
          retailerChain: 'fathalla',
          storeName: 'فتح الله جملة ماركت - سموحة',
          actualPrice: 28.0,
          recommendedPrice: 28.0,
          priceDeltaPct: 0.0,
          violationType: 'compliant',
          isPromoActive: false,
          promoUpliftPct: 0.0,
        ),
        PricingComplianceItem(
          skuName: 'Adeco Traditional Fava Beans 400g',
          barcode: '6221155003016',
          category: 'بقوليات ومعلبات',
          retailerChain: 'fathalla',
          storeName: 'فتح الله - ستانلي',
          actualPrice: 25.0,
          recommendedPrice: 28.0,
          priceDeltaPct: -10.7,
          violationType: 'under_cutting',
          isPromoActive: true,
          promoUpliftPct: 38.5,
        ),
        PricingComplianceItem(
          skuName: 'Adeco Pure Corn Oil 800ml',
          barcode: '6221155001258',
          category: 'زيوت طعام',
          retailerChain: 'fathalla',
          storeName: 'فتح الله - ستانلي',
          actualPrice: 120.0,
          recommendedPrice: 120.0,
          priceDeltaPct: 0.0,
          violationType: 'compliant',
          isPromoActive: false,
          promoUpliftPct: 0.0,
        ),
        PricingComplianceItem(
          skuName: 'Adeco Premium Tomato Paste 380g',
          barcode: '6221155002019',
          category: 'صلصة ومعلبات',
          retailerChain: 'gomla',
          storeName: 'جملة ماركت - مدينة نصر',
          actualPrice: 42.0,
          recommendedPrice: 38.0,
          priceDeltaPct: 10.5,
          violationType: 'price_gouging',
          isPromoActive: false,
          promoUpliftPct: 0.0,
        ),
        PricingComplianceItem(
          skuName: 'Adeco Pure Sunflower Oil 1L',
          barcode: '6221155001241',
          category: 'زيوت طعام',
          retailerChain: 'gomla',
          storeName: 'جملة ماركت - مدينة نصر',
          actualPrice: 102.0,
          recommendedPrice: 110.0,
          priceDeltaPct: -7.3,
          violationType: 'under_cutting',
          isPromoActive: true,
          promoUpliftPct: 29.8,
        ),
        PricingComplianceItem(
          skuName: 'Adeco Peeled Whole Tomatoes 400g',
          barcode: '6221155002026',
          category: 'صلصة ومعلبات',
          retailerChain: 'gomla',
          storeName: 'جملة ماركت - مدينة نصر',
          actualPrice: 45.0,
          recommendedPrice: 45.0,
          priceDeltaPct: 0.0,
          violationType: 'compliant',
          isPromoActive: false,
          promoUpliftPct: 0.0,
        ),
        PricingComplianceItem(
          skuName: 'Adeco Extra Virgin Olive Oil 500ml',
          barcode: '6221155001234',
          category: 'زيوت طعام',
          retailerChain: 'spinneys',
          storeName: 'سبينيس - مول العرب',
          actualPrice: 285.0,
          recommendedPrice: 250.0,
          priceDeltaPct: 14.0,
          violationType: 'price_gouging',
          isPromoActive: false,
          promoUpliftPct: 0.0,
        ),
        PricingComplianceItem(
          skuName: 'Adeco Canola Blend 750ml',
          barcode: '6221155001265',
          category: 'زيوت طعام',
          retailerChain: 'spinneys',
          storeName: 'سبينيس - مول العرب',
          actualPrice: 135.0,
          recommendedPrice: 120.0,
          priceDeltaPct: 12.5,
          violationType: 'price_gouging',
          isPromoActive: false,
          promoUpliftPct: 0.0,
        ),
        PricingComplianceItem(
          skuName: 'Adeco Pure Sunflower Oil 1L',
          barcode: '6221155001241',
          category: 'زيوت طعام',
          retailerChain: 'spinneys',
          storeName: 'سبينيس - مول العرب',
          actualPrice: 110.0,
          recommendedPrice: 110.0,
          priceDeltaPct: 0.0,
          violationType: 'compliant',
          isPromoActive: false,
          promoUpliftPct: 0.0,
        ),
      ];
    }

    var filtered = list;
    if (chain != null && chain.isNotEmpty && chain != 'الكل' && chain != 'all') {
      filtered = filtered.where((c) => c.retailerChain.toLowerCase() == chain.toLowerCase()).toList();
    }
    if (category != null && category.isNotEmpty && category != 'الكل' && category != 'all') {
      final targetCat = ApiClient.normalizeCategoryName(category);
      filtered = filtered.where((c) => ApiClient.normalizeCategoryName(c.category) == targetCat).toList();
    }
    if (violationOnly == true) {
      filtered = filtered.where((c) => c.violationType != 'compliant').toList();
    }
    return filtered;
  }

  @override
  ProductMasterSummaryModel productMasterSeed(ApiClient api) {
    const seedItems = <ProductMasterItemModel>[
      ProductMasterItemModel(
        serialNo: 1,
        itemCode: 'FGCL-0550-0001',
        itemCodePrefix: 'FGCL',
        erpPrefix: 'FGCL',
        departmentAr: 'قسم الكلور والمبيضات (Chlorine & Bleach)',
        officialName: 'كلوريل أبيض 1050 جم عبوة',
        barcode: '6221133000181',
        category: 'الكلور والمطهرات (Chlorine & Disinfectants)',
        brand: 'كلوريل (Clorel)',
        packagingType: 'عبوة',
        unitsPerCarton: 12,
        unitPriceExclVat: 15.79,
        vatRate: 0.14,
        unitPriceInclVat: 18.00,
        cartonPriceExclVat: 189.47,
        cartonPriceInclVat: 216.00,
        invoiceDiscountPct: 10.0,
        extraDiscountPct: 0.0,
        netUnitInvoiceCost: 16.20,
        netCartonInvoiceCost: 194.40,
        itemType: 'عادي',
        isActiveInChains: true,
        totalPosUnitsSold: 420,
        totalPosCartonsSold: 35.0,
        totalPosRevenue: 7560.0,
        avgRetailSellingPrice: 18.0,
        activeChains: ['fathalla', 'carrefour'],
        prevUnitPriceInclVat: 16.50,
        priceChangeDirection: 'up',
        priceChangeDiffEgp: 1.50,
        priceChangePct: 9.1,
      ),
      ProductMasterItemModel(
        serialNo: 42,
        itemCode: 'FGDW-0251-0002',
        itemCodePrefix: 'FGDW',
        erpPrefix: 'FGDW',
        departmentAr: 'قسم غسالات الأطباق الأوتوماتيك (Auto Dishwashing)',
        officialName: 'فيبا سائل أطباق ليمون 4 لتر جركن توفير',
        barcode: '6221133992356',
        category: 'منظفات الأطباق (Dishwashing)',
        brand: 'فيبا (Feba)',
        packagingType: 'جركن',
        unitsPerCarton: 4,
        unitPriceExclVat: 122.81,
        vatRate: 0.14,
        unitPriceInclVat: 140.00,
        cartonPriceExclVat: 491.23,
        cartonPriceInclVat: 560.00,
        invoiceDiscountPct: 10.0,
        extraDiscountPct: 0.0,
        netUnitInvoiceCost: 126.00,
        netCartonInvoiceCost: 504.00,
        itemType: 'عادي',
        isActiveInChains: true,
        totalPosUnitsSold: 120,
        totalPosCartonsSold: 30.0,
        totalPosRevenue: 16800.0,
        avgRetailSellingPrice: 140.0,
        activeChains: ['fathalla'],
        prevUnitPriceInclVat: 150.00,
        priceChangeDirection: 'down',
        priceChangeDiffEgp: -10.00,
        priceChangePct: -6.7,
      ),
      ProductMasterItemModel(
        serialNo: 88,
        itemCode: 'FGDG-0400-0012',
        itemCodePrefix: 'FGDG',
        erpPrefix: 'FGDG',
        departmentAr: 'قسم سائل غسيل الأطباق اليدوي (Hand Dishwashing)',
        officialName: 'ديفاتول مطهر عام برائحة الصنوبر 750 مل عبوة',
        barcode: '6221133010142',
        category: 'الكلور والمطهرات (Chlorine & Disinfectants)',
        brand: 'ديفاتول (Divatol)',
        packagingType: 'عبوة',
        unitsPerCarton: 12,
        unitPriceExclVat: 48.25,
        vatRate: 0.14,
        unitPriceInclVat: 55.00,
        cartonPriceExclVat: 578.95,
        cartonPriceInclVat: 660.00,
        invoiceDiscountPct: 10.0,
        extraDiscountPct: 0.0,
        netUnitInvoiceCost: 49.50,
        netCartonInvoiceCost: 594.00,
        itemType: 'عادي',
        isActiveInChains: false,
        priceChangeDirection: 'same',
      ),
      ProductMasterItemModel(
        serialNo: 145,
        itemCode: 'FGHC-0310-0005',
        itemCodePrefix: 'FGHC',
        erpPrefix: 'FGHC',
        departmentAr: 'قسم العناية المنزلية والمطهرات (Home Care & Disinfectants)',
        officialName: 'فلفيتا منعم أقمشة مركز لافندر 1 لتر عبوة',
        barcode: '6221133011903',
        category: 'منعم ومعطر الأقمشة (Fabric Softeners)',
        brand: 'فلفيتا (Velveta)',
        packagingType: 'عبوة',
        unitsPerCarton: 12,
        unitPriceExclVat: 42.11,
        vatRate: 0.14,
        unitPriceInclVat: 48.00,
        cartonPriceExclVat: 505.26,
        cartonPriceInclVat: 576.00,
        invoiceDiscountPct: 10.0,
        extraDiscountPct: 0.0,
        netUnitInvoiceCost: 43.20,
        netCartonInvoiceCost: 518.40,
        itemType: 'عادي',
        isActiveInChains: true,
        totalPosUnitsSold: 84,
        totalPosCartonsSold: 7.0,
        totalPosRevenue: 4032.0,
        avgRetailSellingPrice: 48.0,
        activeChains: ['fathalla'],
        priceChangeDirection: 'same',
      ),
      ProductMasterItemModel(
        serialNo: 210,
        itemCode: 'PRHC-0102-0015',
        itemCodePrefix: 'PRHC',
        erpPrefix: 'PRHC',
        departmentAr: 'قسم العروض الترويجية والباكتات (Promotional Bundles)',
        officialName: 'عرض فيبا توفير 3 لتر + 600 مل هدية شرنك',
        barcode: '6221133994121',
        category: 'منظفات الأطباق (Dishwashing)',
        brand: 'فيبا (Feba)',
        packagingType: 'شرنك',
        unitsPerCarton: 6,
        unitPriceExclVat: 96.49,
        vatRate: 0.14,
        unitPriceInclVat: 110.00,
        cartonPriceExclVat: 578.95,
        cartonPriceInclVat: 660.00,
        invoiceDiscountPct: 10.0,
        extraDiscountPct: 0.0,
        netUnitInvoiceCost: 99.00,
        netCartonInvoiceCost: 594.00,
        itemType: 'عرض',
        isActiveInChains: false,
        priceChangeDirection: 'new',
      ),
    ];
    return ProductMasterSummaryModel(
      tenantId: api.tenantId,
      companyName: 'شركة الإسكندرية للمنظفات والكيماويات (ادكو - Adeco)',
      sheetDateLabel: 'تحديث 01-08-2026',
      sourceFilename: 'adeco_product_master_2026_08_01.xlsx',
      defaultDiscountPct: 10.0,
      defaultVatRate: 0.14,
      totalSkus: seedItems.length,
      regularSkusCount: seedItems.where((e) => e.itemType != 'عرض').length,
      promoSkusCount: seedItems.where((e) => e.itemType == 'عرض').length,
      uniqueBarcodesCount: seedItems.map((e) => e.barcode).toSet().length,
      avgUnitsPerCarton: 9.2,
      activeInChainsCount: seedItems.where((e) => e.isActiveInChains).length,
      unpulledSkusCount: seedItems.where((e) => !e.isActiveInChains).length,
      priceIncreasedCount: seedItems.where((e) => e.priceChangeDirection == 'up').length,
      priceDecreasedCount: seedItems.where((e) => e.priceChangeDirection == 'down').length,
      priceUnchangedCount: seedItems.where((e) => e.priceChangeDirection == 'same').length,
      newSkusCount: seedItems.where((e) => e.priceChangeDirection == 'new').length,
      availablePrefixes: const ['FGCL', 'FGDG', 'FGDW', 'FGGC', 'FGHC', 'FGLC', 'FGPC', 'PR'],
      availableBrands: const [
        'فيبا (Feba)',
        'كلوريل (Clorel)',
        'فلفيتا (Velveta)',
        'ديفا (Diva)',
        'ديفاتول (Divatol)',
        'ماكسيل (Maxell)',
        'جلاسي (Glassy)',
        'سبيد (Speed)',
      ],
      availablePackaging: const ['عبوة', 'جركن', 'شرنك', 'باكت', 'بكته'],
      items: seedItems,
    );
  }
}
