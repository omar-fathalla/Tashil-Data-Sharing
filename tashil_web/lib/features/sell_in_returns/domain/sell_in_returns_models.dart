// المرتجعات — models for GET /api/v1/analytics/sell-in-returns.

double _d(Object? v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;

double? _nd(Object? v) => v is num ? v.toDouble() : (v == null ? null : double.tryParse('$v'));

int _i(Object? v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? 0;

String _s(Object? v) => v?.toString() ?? '';

List<Map<String, dynamic>> _maps(Object? v) =>
    v is List ? v.whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList() : const [];

List<int> _ints(Object? v) => v is List ? v.map(_i).where((x) => x > 0).toList() : const [];

Map<int, SellInReturnsCell> _byMonth(Object? v) {
  if (v is! Map) return const {};
  final out = <int, SellInReturnsCell>{};
  v.forEach((k, cell) {
    final m = int.tryParse('$k') ?? 0;
    if (m >= 1 && m <= 12 && cell is Map) {
      out[m] = SellInReturnsCell.fromJson(Map<String, dynamic>.from(cell));
    }
  });
  return out;
}

const List<String> arabicMonthNames = [
  '',
  'يناير',
  'فبراير',
  'مارس',
  'أبريل',
  'مايو',
  'يونيو',
  'يوليو',
  'أغسطس',
  'سبتمبر',
  'أكتوبر',
  'نوفمبر',
  'ديسمبر',
];

String arabicMonth(int m) => m >= 1 && m <= 12 ? arabicMonthNames[m] : '';

/// Gross / returns / net for one slice. [returnPctOfGross] is null when gross is 0.
class SellInReturnsCell {
  final double grossValueEgp;
  final double returnsValueEgp;
  final double returnsQty;
  final double netValueEgp;
  final double? returnPctOfGross;
  final double reversalsValueEgp;
  final double reversalsQty;

  const SellInReturnsCell({
    this.grossValueEgp = 0,
    this.returnsValueEgp = 0,
    this.returnsQty = 0,
    this.netValueEgp = 0,
    this.returnPctOfGross,
    this.reversalsValueEgp = 0,
    this.reversalsQty = 0,
  });

  static const empty = SellInReturnsCell();

  factory SellInReturnsCell.fromJson(Map<String, dynamic> j) => SellInReturnsCell(
        grossValueEgp: _d(j['gross_value_egp']),
        returnsValueEgp: _d(j['returns_value_egp']),
        returnsQty: _d(j['returns_qty']),
        netValueEgp: _d(j['net_value_egp']),
        returnPctOfGross: _nd(j['return_pct_of_gross']),
        reversalsValueEgp: _d(j['reversals_value_egp']),
        reversalsQty: _d(j['reversals_qty']),
      );
}

class SellInReturnsBranchRow {
  final String branchKey;
  final String branchName;
  final String chain;
  final String chainName;
  final String region;
  final Map<int, SellInReturnsCell> byMonth;
  final SellInReturnsCell total;

  const SellInReturnsBranchRow({
    required this.branchKey,
    required this.branchName,
    this.chain = '',
    this.chainName = '',
    this.region = '',
    this.byMonth = const {},
    this.total = SellInReturnsCell.empty,
  });

  factory SellInReturnsBranchRow.fromJson(Map<String, dynamic> j) => SellInReturnsBranchRow(
        branchKey: _s(j['branch_key']),
        branchName: _s(j['branch_name']),
        chain: _s(j['retailer_chain']),
        chainName: _s(j['retailer_chain_name']),
        region: _s(j['region']),
        byMonth: _byMonth(j['by_month']),
        total: j['total'] is Map
            ? SellInReturnsCell.fromJson(Map<String, dynamic>.from(j['total'] as Map))
            : SellInReturnsCell.empty,
      );
}

class SellInReturnsMonthPoint {
  final int year;
  final int month;
  final bool partial;
  final SellInReturnsCell cell;

  const SellInReturnsMonthPoint({
    required this.year,
    required this.month,
    this.partial = false,
    this.cell = SellInReturnsCell.empty,
  });

  factory SellInReturnsMonthPoint.fromJson(Map<String, dynamic> j) => SellInReturnsMonthPoint(
        year: _i(j['year']),
        month: _i(j['month_num']),
        partial: j['partial'] == true,
        cell: SellInReturnsCell.fromJson(j),
      );
}

class SellInReturnsKpis {
  final SellInReturnsCell cell;
  final double? momChangePct;
  final String momDirection;
  final int focusYear;
  final int focusMonth;
  final bool focusPartial;
  final double focusReturnsEgp;
  final int prevYear;
  final int prevMonth;
  final bool prevHasData;
  final double prevReturnsEgp;

  const SellInReturnsKpis({
    this.cell = SellInReturnsCell.empty,
    this.momChangePct,
    this.momDirection = 'n/a',
    this.focusYear = 0,
    this.focusMonth = 0,
    this.focusPartial = false,
    this.focusReturnsEgp = 0,
    this.prevYear = 0,
    this.prevMonth = 0,
    this.prevHasData = false,
    this.prevReturnsEgp = 0,
  });

  factory SellInReturnsKpis.fromJson(Map<String, dynamic> j) => SellInReturnsKpis(
        cell: SellInReturnsCell.fromJson(j),
        momChangePct: _nd(j['mom_change_pct']),
        momDirection: _s(j['mom_direction']).isEmpty ? 'n/a' : _s(j['mom_direction']),
        focusYear: _i(j['focus_year']),
        focusMonth: _i(j['focus_month']),
        focusPartial: j['focus_partial'] == true,
        focusReturnsEgp: _d(j['focus_returns_value_egp']),
        prevYear: _i(j['prev_year']),
        prevMonth: _i(j['prev_month']),
        prevHasData: j['prev_has_data'] == true,
        prevReturnsEgp: _d(j['prev_returns_value_egp']),
      );
}

class SellInReturnsTopProduct {
  final int rank;
  final String productCode;
  final String productName;
  final String productGroup;
  final double returnsValueEgp;
  final double returnsQty;
  final double grossValueEgp;
  final double? returnPctOfGross;
  final double? shareOfReturns;

  const SellInReturnsTopProduct({
    required this.rank,
    required this.productCode,
    required this.productName,
    this.productGroup = '',
    this.returnsValueEgp = 0,
    this.returnsQty = 0,
    this.grossValueEgp = 0,
    this.returnPctOfGross,
    this.shareOfReturns,
  });

  factory SellInReturnsTopProduct.fromJson(Map<String, dynamic> j) => SellInReturnsTopProduct(
        rank: _i(j['rank']),
        productCode: _s(j['product_code']),
        productName: _s(j['product_name']),
        productGroup: _s(j['product_group']),
        returnsValueEgp: _d(j['returns_value_egp']),
        returnsQty: _d(j['returns_qty']),
        grossValueEgp: _d(j['gross_value_egp']),
        returnPctOfGross: _nd(j['return_pct_of_gross']),
        shareOfReturns: _nd(j['share_of_returns']),
      );
}

/// One value of a filter list. [key] is what the API filters on (exact match).
class SellInReturnsOption {
  final String key;
  final String name;
  final String group;

  const SellInReturnsOption({required this.key, required this.name, this.group = ''});

  factory SellInReturnsOption.fromJson(Map<String, dynamic> j) {
    final rawKey = _s(j['key']);
    final key = rawKey.isEmpty ? _s(j['display_name']) : rawKey;
    final name = _s(j['name'] ?? j['display_name']);
    return SellInReturnsOption(key: key, name: name.isEmpty ? key : name, group: _s(j['group']));
  }
}

class SellInReturnsUnallocated {
  final int rows;
  final Map<int, SellInReturnsCell> byMonth;
  final SellInReturnsCell total;

  const SellInReturnsUnallocated({
    this.rows = 0,
    this.byMonth = const {},
    this.total = SellInReturnsCell.empty,
  });

  factory SellInReturnsUnallocated.fromJson(Map<String, dynamic> j) => SellInReturnsUnallocated(
        rows: _i(j['rows']),
        byMonth: _byMonth(j['by_month']),
        total: j['total'] is Map
            ? SellInReturnsCell.fromJson(Map<String, dynamic>.from(j['total'] as Map))
            : SellInReturnsCell.empty,
      );
}

/// The filters the server actually applied (stale values are dropped there).
class SellInReturnsApplied {
  final int month;
  final String chain;
  final String branch;
  final String product;
  final String productGroup;

  const SellInReturnsApplied({
    this.month = 0,
    this.chain = '',
    this.branch = '',
    this.product = '',
    this.productGroup = '',
  });

  factory SellInReturnsApplied.fromJson(Map<String, dynamic> j) => SellInReturnsApplied(
        month: _i(j['month']),
        chain: _s(j['chain']),
        branch: _s(j['branch']),
        product: _s(j['product']),
        productGroup: _s(j['product_group']),
      );
}

class SellInReturnsReport {
  final int year;
  final int month;
  final List<int> months;
  final SellInReturnsKpis kpis;
  final List<SellInReturnsMonthPoint> monthly;
  final List<SellInReturnsBranchRow> branches;
  final Map<int, SellInReturnsCell> columnTotals;
  final SellInReturnsCell grandTotal;
  final SellInReturnsUnallocated unallocated;
  final List<SellInReturnsTopProduct> topProducts;
  final List<int> availableYears;
  final List<int> availableMonths;
  final List<SellInReturnsOption> chains;
  final List<SellInReturnsOption> branchOptions;
  final List<SellInReturnsOption> productGroups;
  final List<SellInReturnsOption> productOptions;
  final SellInReturnsApplied applied;
  final double warningPct;
  final double errorPct;
  final String returnRule;

  const SellInReturnsReport({
    this.year = 0,
    this.month = 0,
    this.months = const [],
    this.kpis = const SellInReturnsKpis(),
    this.monthly = const [],
    this.branches = const [],
    this.columnTotals = const {},
    this.grandTotal = SellInReturnsCell.empty,
    this.unallocated = const SellInReturnsUnallocated(),
    this.topProducts = const [],
    this.availableYears = const [],
    this.availableMonths = const [],
    this.chains = const [],
    this.branchOptions = const [],
    this.productGroups = const [],
    this.productOptions = const [],
    this.applied = const SellInReturnsApplied(),
    this.warningPct = 5,
    this.errorPct = 10,
    this.returnRule = '',
  });

  /// No data in the selected period (the monthly table is context, not the result).
  bool get isEmpty =>
      kpis.cell.grossValueEgp == 0 && kpis.cell.returnsValueEgp == 0 && branches.isEmpty && unallocated.rows == 0;

  factory SellInReturnsReport.fromJson(Map<String, dynamic> j) {
    final th = j['thresholds'] is Map ? Map<String, dynamic>.from(j['thresholds'] as Map) : const {};
    List<SellInReturnsOption> opts(Object? v) => _maps(v).map(SellInReturnsOption.fromJson).toList();
    return SellInReturnsReport(
      year: _i(j['year']),
      month: _i(j['month']),
      months: _ints(j['months']),
      kpis: j['kpis'] is Map
          ? SellInReturnsKpis.fromJson(Map<String, dynamic>.from(j['kpis'] as Map))
          : const SellInReturnsKpis(),
      monthly: _maps(j['monthly']).map(SellInReturnsMonthPoint.fromJson).toList(),
      branches: _maps(j['branches']).map(SellInReturnsBranchRow.fromJson).toList(),
      columnTotals: _byMonth(j['column_totals']),
      grandTotal: j['grand_total'] is Map
          ? SellInReturnsCell.fromJson(Map<String, dynamic>.from(j['grand_total'] as Map))
          : SellInReturnsCell.empty,
      unallocated: j['unallocated'] is Map
          ? SellInReturnsUnallocated.fromJson(Map<String, dynamic>.from(j['unallocated'] as Map))
          : const SellInReturnsUnallocated(),
      topProducts: _maps(j['top_returned_products']).map(SellInReturnsTopProduct.fromJson).toList(),
      availableYears: _ints(j['available_years']),
      availableMonths: _ints(j['available_months']).where((m) => m <= 12).toList(),
      chains: opts(j['chains']),
      branchOptions: opts(j['branch_options']),
      productGroups: opts(j['product_groups']),
      productOptions: opts(j['product_options']),
      applied: j['applied_filters'] is Map
          ? SellInReturnsApplied.fromJson(Map<String, dynamic>.from(j['applied_filters'] as Map))
          : const SellInReturnsApplied(),
      warningPct: th['warning_pct'] is num ? (th['warning_pct'] as num).toDouble() : 5,
      errorPct: th['error_pct'] is num ? (th['error_pct'] as num).toDouble() : 10,
      returnRule: _s(j['return_rule']),
    );
  }
}
