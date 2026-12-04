import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/core/data/result.dart';
import 'package:tashil_web/core/network/api_client.dart';
import 'package:tashil_web/features/cpfr_replenishment/data/cpfr_repository.dart';
import 'package:tashil_web/features/cpfr_replenishment/domain/cpfr_models.dart';

/// Made-up CPFR fixture shaped like GET /api/v1/analytics/cpfr, with long Arabic names for
/// layout tests. Numbers and names are fictional — never production data.
const kCpfrLongSkuName = 'منظف أرضيات تجريبي برائحة اللافندر عبوة اقتصادية كبيرة الحجم مع غطاء محكم';

const kCpfrLongBrand = 'علامة تجارية تجريبية للعناية المنزلية المتخصصة';

const kCpfrLongRep = 'مندوب المبيعات التجريبي لمنطقة القاهرة الكبرى والإسكندرية';

Map<String, dynamic> cpfrItemJson({
  required String code,
  required String name,
  String brand = 'فيبا (Feba)',
  String region = 'ALX',
  String regionLabel = 'الإسكندرية',
  String status = 'optimal',
  String statusAr = 'رصيد آمن',
  double stock = 40,
  double adr = 2,
  double doi = 20,
  int po = 0,
  double poEgp = 0,
  bool estimated = true,
  String rep = 'مندوب تجريبي',
}) =>
    {
      'item_code': code,
      'barcode': '622$code',
      'sku_name': name,
      'brand': brand,
      'sector': 'MT',
      'sector_label': 'المنظفات والعناية المنزلية',
      'region_code': region,
      'region_label': regionLabel,
      'governorate': regionLabel,
      'sales_rep': rep,
      'product_key': code,
      'sell_in_cases': 120.0,
      'matched_sell_in_cases': 100.0,
      'sell_out_est_cases': 60.0,
      'return_cases': 2.0,
      'estimated_stock_cases': stock,
      'estimated_stock_value_egp': stock * 300,
      'daily_run_rate_cases': adr,
      'days_of_inventory': doi,
      'doi_defined': adr > 0,
      'sell_through_pct': 60.0,
      'sell_through_defined': true,
      'stock_status': status,
      'stock_status_ar': statusAr,
      'suggested_po_cases': po,
      'suggested_po_value_egp': poEgp,
      'suggested_po_gross_incl_vat_egp': poEgp * 1.14,
      'oversold': stock < 0,
      'estimated': estimated,
      'estimate_reason': estimated ? 'مبيعات الكاشير متوزعة على المناطق حسب نصيبها من التوريد.' : '',
    };

Map<String, dynamic> cpfrMonthJson(int month, {bool matched = true, bool estimated = false}) => {
      'year': 2026,
      'month_num': month,
      'month_ar': '',
      'has_actual_sell_out': matched,
      'sell_in_value_egp': 100000.0 + month,
      'sell_in_gross_egp': 110000.0,
      'sell_in_returns_egp': 10000.0,
      'sell_in_cases': 400.0,
      'sell_out_value_egp': matched ? 80000.0 : 0.0,
      'sell_out_est_cases': matched ? 300.0 : 0.0,
      'sell_through_rate_pct': matched ? 75.0 - month : 0.0,
      'sell_through_defined': matched,
      'opening_stock_cases': 50.0,
      'closing_stock_cases': matched ? 150.0 : 0.0,
      'closing_stock_value_egp': matched ? 45000.0 : 0.0,
      'closing_known': matched,
      'chain_gross_margin_egp': matched ? 12000.0 : 0.0,
      'chain_gross_margin_pct': matched ? 15.0 : 0.0,
      'yoy_defined': false,
      'stock_health_status': matched ? 'balanced' : 'awaiting_sell_out',
      'stock_health_label_ar': matched ? 'تصريف متوازن' : 'بانتظار مبيعات الكاشير',
      'estimated': estimated,
    };

/// One payload for [year]/[month]; [items] defaults to three rows incl. a long-name row.
Map<String, dynamic> cpfrPayloadJson({
  int year = 2026,
  int month = 5,
  String chain = '',
  String region = '',
  String stockStatus = '',
  bool showFinancials = true,
  bool chainLocked = false,
  bool regionLocked = false,
  bool estimated = true,
  bool dataReady = true,
  List<Map<String, dynamic>>? items,
  int rejected = 0,
  List<Map<String, dynamic>> chainBreakdown = const [],
  double? unmatchedSellOut,
  List<String> unmatchedChains = const [],
  double sellInNet = 500000.0,
  String? section,
  bool repDataAvailable = true,
  List<Map<String, dynamic>>? reps,
  List<Map<String, dynamic>>? returnItems,
  double overallReturnPct = 9.09,
  double grossSales = 550000.0,
  List<int> availableYears = const [2026, 2025],
}) {
  // Like the server: a section request carries only that section's lists.
  bool has(String s) => section == null || section == s;
  final rows = items ??
      [
        cpfrItemJson(
            code: 'FG001',
            name: 'سائل فيبا ليمون غسيل أطباق 1 لتر',
            status: 'urgent_replenishment',
            statusAr: 'نفاد قريب',
            stock: 4,
            adr: 3,
            doi: 1.3,
            po: 30,
            poEgp: 9000),
        cpfrItemJson(
            code: 'FG002',
            name: 'إسفنجة مطبخ',
            brand: 'ديفا (Diva)',
            region: 'BRG',
            regionLabel: 'برج العرب',
            stock: 60,
            rep: 'أحمد سمير'),
        cpfrItemJson(
            code: 'FG003',
            name: kCpfrLongSkuName,
            brand: kCpfrLongBrand,
            region: 'LXR',
            regionLabel: 'الأقصر',
            status: 'overstock',
            statusAr: 'تكدس',
            stock: 300,
            adr: 1,
            doi: 300,
            rep: kCpfrLongRep),
      ];
  return {
    'tenant_id': 'tenant-adeco',
    'retailer_chain': chain,
    'source_filename': 'cpfr_fixture.xlsx',
    'data_ready': dataReady,
    'year': year,
    'month': month,
    'period_label': month > 0 ? 'مايو $year' : 'سنة $year',
    'available_years': availableYears,
    'available_months': [1, 2, 3, 4, 5],
    'chain_options': [
      {'value': 'fathalla', 'label': 'أسواق فتح الله (Fathalla Market)'},
      {'value': 'beet-elgomla', 'label': 'بيت الجملة'},
    ],
    'region_options': [
      {'value': 'ALX', 'label': 'الإسكندرية'},
      {'value': 'BRG', 'label': 'برج العرب'},
      {'value': 'LXR', 'label': 'الأقصر'},
    ],
    'sector_options': [
      {'value': 'MT', 'label': 'المنظفات والعناية المنزلية'},
      {'value': 'CC', 'label': 'العناية بالسيارات'},
    ],
    'applied_filters': {
      'chain': chain,
      'sector': '',
      'region': region,
      'stock_status': stockStatus,
      'year': year,
      'month': month,
      'lead_time_days': 4,
      'safety_stock_days': 7,
    },
    'scope': {
      'chain_locked': chainLocked,
      'region_locked': regionLocked,
      'chain': chainLocked ? 'fathalla' : '',
      'region': regionLocked ? 'ALX' : '',
      'show_financials': showFinancials,
    },
    'summary': {
      'sell_in_net_egp': sellInNet,
      'sell_in_gross_egp': 550000.0,
      'sell_in_returns_egp': 50000.0,
      'sell_in_cases': 2000.0,
      'sell_out_egp': 400000.0,
      'sell_out_cases': 1500.0,
      'sell_through_pct': 62.5,
      'closing_stock_cases': 364.0,
      'closing_stock_egp': showFinancials ? 109200.0 : null,
      'closing_month': 4,
      'chain_margin_egp': showFinancials ? 60000.0 : null,
      'chain_margin_pct': showFinancials ? 15.0 : null,
      'return_rate_pct': 9.09,
      'yoy_sell_out_pct': null,
      'matched_months': 4,
      'pending_months': 1,
      'active_skus': 3,
      'mt_net_egp': 500000.0,
      'cc_net_egp': 0.0,
      'estimated': estimated,
      'unmatched_sell_out_egp': unmatchedSellOut,
      'unmatched_sell_out_chains': unmatchedChains,
    },
    'forecast': {
      'year': year,
      'month': month == 0 ? 5 : month,
      'period_label': 'مايو $year',
      'partial': false,
      'basis': 'actual',
      'basis_label': 'الشهر خلص: المتوقع = الفعلي',
      'actual_egp': 100005.0,
      'actual_cases': 400.0,
      'projected_egp': 100005.0,
      'projected_cases': 400.0,
    },
    'stock_counts': {
      'rows': 3,
      'urgent': 1,
      'optimal': 1,
      'overstock': 1,
      'no_sales': 0,
      'urgent_skus': 1,
      'distinct_skus': 3,
      'overstock_doi_days': 30,
    },
    'total_estimated_stock_cases': 364.0,
    'total_estimated_stock_egp': 109200.0,
    'total_suggested_po_cases': 30,
    'total_suggested_po_egp': 9000.0,
    'lead_time_days': 4,
    'safety_stock_days': 7,
    'monthly_reconciliation': [
      for (var m = 1; m <= 4; m++) cpfrMonthJson(m),
      cpfrMonthJson(5, matched: false),
    ],
    'inventory_and_po_items': has('stock') ? rows : const <Map<String, dynamic>>[],
    'po_total_items': rows.length,
    'brand_forecasts': !has('forecast') ? const <Map<String, dynamic>>[] : [
      {
        'sector': 'MT',
        'sector_name_ar': 'المنظفات والعناية المنزلية',
        'brand': 'فيبا (Feba)',
        'active_skus_count': 2,
        'actual_value_egp': 300000.0,
        'actual_cases': 1200.0,
        'expected_value_egp': 0.0,
        'achievement_rate_pct': null,
        'share_of_total_pct': 60.0,
      },
      {
        'sector': 'MT',
        'sector_name_ar': 'المنظفات والعناية المنزلية',
        'brand': kCpfrLongBrand,
        'active_skus_count': 1,
        'actual_value_egp': 200000.0,
        'actual_cases': 800.0,
        'expected_value_egp': 250000.0,
        'achievement_rate_pct': 80.0,
        'share_of_total_pct': 40.0,
      },
    ],
    'region_performances': !has('breakdown') ? const <Map<String, dynamic>>[] : [
      {'region_code': 'ALX', 'region_label': 'الإسكندرية', 'actual_value_egp': 300000.0, 'share_pct': 60.0},
      {'region_code': 'BRG', 'region_label': 'برج العرب', 'actual_value_egp': 150000.0, 'share_pct': 30.0},
      {'region_code': 'LXR', 'region_label': 'الأقصر', 'actual_value_egp': 50000.0, 'share_pct': 10.0},
    ],
    'rep_data_available': repDataAvailable,
    'sales_rep_scorecards': showFinancials && has('breakdown') && repDataAvailable
        ? reps ?? [
            {
              'sales_rep': kCpfrLongRep,
              'region_code': 'ALX',
              'region_label': 'الإسكندرية',
              'served_branches_count': 3,
              'actual_value_egp': 500000.0,
              'gross_value_egp': 550000.0,
              'return_value_egp': 50000.0,
              'return_rate_pct': 9.09,
            },
          ]
        : const <Map<String, dynamic>>[],
    'promo_and_returns': {
      'promo_value_egp': 20000.0,
      'promo_value_share_pct': 4.0,
      'total_return_value_egp': 50000.0,
      'total_return_cases': 200.0,
      'overall_return_pct': overallReturnPct,
      'gross_sales_value_egp': grossSales,
      'top_return_items': !has('breakdown') ? const <Map<String, dynamic>>[] : returnItems ?? [
        {
          'item_name': '=HYPERLINK("x")',
          'brand': 'فيبا (Feba)',
          'region_code': 'ALX',
          'region_label': 'الإسكندرية',
          'product_key': 'FG001',
          'return_value_egp': 30000.0,
          'return_cases': 100.0,
          'gross_value_egp': 0.0,
          'return_rate_pct': null,
        },
      ],
    },
    'missing_cost_items': showFinancials
        ? [
            {'item_code': 'X1', 'sku_name': 'صنف من غير تكلفة', 'units_sold': 5, 'sales_value_egp': 750.0},
          ]
        : const <Map<String, dynamic>>[],
    'sell_through_threshold_pct': 75,
    'is_estimated': estimated,
    'estimate_notes': estimated ? ['مبيعات الكاشير مش متسجلة بالمنطقة، فمبيعات المنطقة متوزعة حسب نصيبها من التوريد لكل عائلة أصناف.'] : <String>[],
    'rejected_sell_out_rows': rejected,
    'pending_sell_out_months': [5],
    'chain_breakdown': chainBreakdown,
    'sections': [if (section != null) section],
  };
}

/// One row of `chain_breakdown`.
Map<String, dynamic> cpfrChainJson(String chain, String label,
        {double sellIn = 0, double? share, double? sellOut, int matched = 0, double? st, bool selected = false}) =>
    {
      'chain': chain,
      'label': label,
      'sell_in_net_egp': sellIn,
      'sell_in_share_pct': share,
      'sell_out_egp': sellOut,
      'matched_months': matched,
      'sell_through_pct': st,
      'selected': selected,
    };

/// Injectable repository: records each query and answers with [respond] (or throws [error]).
class FakeCpfrRepository implements CpfrRepository {
  FakeCpfrRepository({this.respond, this.error});

  Map<String, dynamic> Function(CpfrQuery q)? respond;
  Object? error;
  final List<CpfrQuery> queries = [];
  int forceRefreshes = 0;

  /// When set, only the next call waits for it (to deliver a response late).
  Completer<void>? gate;

  @override
  Future<Result<CPFRDashboardModel>> load(CpfrQuery q, {bool forceRefresh = false}) async {
    queries.add(q);
    if (forceRefresh) forceRefreshes++;
    final g = gate;
    gate = null;
    if (g != null) await g.future;
    final e = error;
    if (e != null) return Failure(AppError.from(e));
    final json = (respond ??
        (q) => cpfrPayloadJson(
              year: q.year ?? 2026,
              month: q.month ?? 5,
              chain: q.chain ?? '',
              region: q.region ?? '',
              stockStatus: q.stockStatus ?? '',
              section: q.section,
            ))(q);
    return Success(CPFRDashboardModel.fromJson(json));
  }
}

/// ApiClient stand-in for screens that only need a tenant and no signed-in user.
class MockCPFRApiClient extends Fake implements ApiClient {
  MockCPFRApiClient({this.role});

  final String? role;

  @override
  String get tenantId => 'tenant-adeco';

  @override
  TenantUserModel? get currentUser => role == null
      ? null
      : TenantUserModel(
          userId: 'u1',
          tenantId: 'tenant-adeco',
          email: 'u@test',
          fullName: 'مستخدم',
          role: role!,
        );

  @override
  Future<CPFRDashboardModel> fetchCPFRDashboard({
    String chain = 'all',
    String sector = 'all',
    String region = 'all',
    String brand = 'all',
    String rep = 'all',
    String stockStatus = 'all',
    int? year,
    int? month,
    bool latestPeriod = false,
    int? poLimit,
    int leadTimeDays = 4,
    int safetyStockDays = 7,
    String? sections,
  }) async =>
      CPFRDashboardModel.fromJson(cpfrPayloadJson(year: year ?? 2026, month: month ?? 5));
}
