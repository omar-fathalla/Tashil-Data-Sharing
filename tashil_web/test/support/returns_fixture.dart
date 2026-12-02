import 'dart:async';

import 'package:tashil_web/core/data/result.dart';
import 'package:tashil_web/features/sell_in_returns/data/sell_in_returns_repository.dart';
import 'package:tashil_web/features/sell_in_returns/domain/sell_in_returns_models.dart';

/// Fictional prefix shared by every fixture branch (display-only stripping).
const kReturnsFixturePrefix = 'سلسلة تجريبية XYZ - ';

const kReturnsLongProductName =
    'صنف تجريبي طويل الاسم جداً للتحقق من لف الكلام لثلاثة سطور في جدول أعلى الأصناف المرتجعة';

/// One made-up Sell-In slice (already split into gross and returns, like the backend does).
/// An empty [branch] is «غير موزع على فرع».
class RetRow {
  const RetRow({
    required this.year,
    required this.month,
    this.branch = 'b1',
    this.branchName,
    this.chain = 'fathalla',
    this.product = 'P1',
    this.productName,
    this.group = 'منظفات',
    this.gross = 0,
    this.returns = 0,
    this.qty = 0,
    this.reversals = 0,
  });

  final int year;
  final int month;
  final String branch;
  final String? branchName;
  final String chain;
  final String product;
  final String? productName;
  final String group;
  final double gross;
  final double returns;
  final double qty;
  final double reversals;
}

double _r2(double v) => (v * 100).roundToDouble() / 100;

class _Acc {
  double gross = 0, returns = 0, qty = 0, reversals = 0;
  int rows = 0;

  void add(RetRow r) {
    gross += r.gross;
    returns += r.returns;
    qty += r.qty;
    reversals += r.reversals;
    rows++;
  }

  SellInReturnsCell get cell => SellInReturnsCell(
        grossValueEgp: _r2(gross),
        returnsValueEgp: _r2(returns),
        returnsQty: _r2(qty),
        netValueEgp: _r2(gross - returns),
        returnPctOfGross: gross <= 0.005 ? null : _r2(returns / gross * 100),
        reversalsValueEgp: _r2(reversals),
      );
}

const kReturnsProductNames = {
  'P1': 'منظف تجريبي',
  'P2': 'ملمع تجريبي',
  'P10': kReturnsLongProductName,
};

String _productName(RetRow? r, String key) => r?.productName ?? kReturnsProductNames[key] ?? 'صنف تجريبي';

const kReturnsChainNames = {
  'fathalla': 'أسواق فتح الله',
  'beet-elgomla': 'بيت الجملة (Beet El Gomla)',
};

/// Default rows: two chains, three branches with a shared prefix, two groups, Dec 2025 – Mar 2026,
/// one blank-branch row, one branch above 10% and one between 5% and 10%.
List<RetRow> returnsFixtureRows() => [
      const RetRow(
          year: 2025,
          month: 12,
          branch: 'smouha',
          branchName: '$kReturnsFixturePrefixسموحة',
          gross: 100000,
          returns: 4000,
          qty: 4),
      const RetRow(
          year: 2026,
          month: 1,
          branch: 'smouha',
          branchName: '$kReturnsFixturePrefixسموحة',
          gross: 100000,
          returns: 2000,
          qty: 2),
      const RetRow(
          year: 2026,
          month: 2,
          branch: 'smouha',
          branchName: '$kReturnsFixturePrefixسموحة',
          gross: 100000,
          returns: 12000,
          qty: 9.006),
      const RetRow(
          year: 2026,
          month: 3,
          branch: 'smouha',
          branchName: '$kReturnsFixturePrefixسموحة',
          gross: 100000,
          returns: 3000,
          qty: 0.5),
      const RetRow(
          year: 2026,
          month: 1,
          branch: 'mansheya',
          branchName: '$kReturnsFixturePrefixالمنشية',
          gross: 50000,
          returns: 3000,
          qty: 3,
          product: 'P2',
          productName: 'ملمع تجريبي',
          group: 'عناية'),
      const RetRow(
          year: 2026,
          month: 3,
          branch: 'mansheya',
          branchName: '$kReturnsFixturePrefixالمنشية',
          gross: 50000,
          returns: 1000,
          qty: 1,
          product: 'P2',
          productName: 'ملمع تجريبي',
          group: 'عناية'),
      const RetRow(
          year: 2026,
          month: 2,
          branch: 'kafr',
          branchName: '$kReturnsFixturePrefixكفر الدوار',
          chain: 'beet-elgomla',
          gross: 80000,
          returns: 800,
          qty: 1,
          product: 'P10',
          productName: kReturnsLongProductName),
      const RetRow(year: 2026, month: 2, branch: '', gross: 5000, returns: 700, qty: 1),
    ];

class ReturnsCall {
  ReturnsCall(this.query, this.forceRefresh);
  final SellInReturnsQuery query;
  final bool forceRefresh;
}

/// Aggregates [rows] like GET /analytics/sell-in-returns: latest-year default, exact keys,
/// stale filters dropped and echoed in `applied`, unallocated outside the branch rows,
/// MoM against the previous calendar month.
class ReturnsFixtureRepo implements SellInReturnsRepository {
  ReturnsFixtureRepo({List<RetRow>? rows, this.partial}) : rows = rows ?? returnsFixtureRows();

  List<RetRow> rows;

  /// (year, month) still running.
  (int, int)? partial;

  final calls = <ReturnsCall>[];

  /// When set, the next calls fail with this message.
  String? failWith;

  /// When set, the next call waits for this completer.
  Completer<void>? gate;

  @override
  Future<Result<SellInReturnsReport>> load(SellInReturnsQuery q, {bool forceRefresh = false}) async {
    calls.add(ReturnsCall(q, forceRefresh));
    final g = gate;
    gate = null;
    if (g != null) await g.future;
    if (failWith != null) return Failure(AppError.unknown(failWith!));
    return Success(aggregate(q));
  }

  SellInReturnsReport aggregate(SellInReturnsQuery q) {
    final years = {for (final r in rows) r.year}.toList()..sort();
    if (years.isEmpty) return const SellInReturnsReport();
    final year = q.year ?? years.last;
    final chains = {for (final r in rows) r.chain}.toList()..sort();
    final chain = chains.contains(q.chain) ? q.chain! : '';
    final inChain = rows.where((r) => r.year == year && (chain.isEmpty || r.chain == chain)).toList();
    final groups = {for (final r in inChain) r.group}.toList()..sort();
    final group = groups.contains(q.productGroup) ? q.productGroup! : '';
    final products = <String, RetRow>{
      for (final r in inChain)
        if (group.isEmpty || r.group == group) r.product: r,
    };
    final product = products.containsKey(q.product) ? q.product! : '';
    final branchOpts = <String, String>{
      for (final r in inChain)
        if (r.branch.isNotEmpty) r.branch: r.branchName ?? r.branch,
    };
    final branch = branchOpts.containsKey(q.branch) ? q.branch! : '';
    final months = {for (final r in inChain) r.month}.toList()..sort();
    final month = months.contains(q.month) ? q.month! : 0;

    bool matches(RetRow r) =>
        (chain.isEmpty || r.chain == chain) &&
        (group.isEmpty || r.group == group) &&
        (product.isEmpty || r.product == product) &&
        (branch.isEmpty || r.branch == branch);

    final filtered = rows.where((r) => r.year == year && matches(r)).toList();
    final period = filtered.where((r) => month == 0 || r.month == month).toList();

    final monthly = <int, _Acc>{};
    for (final r in filtered) {
      monthly.putIfAbsent(r.month, _Acc.new).add(r);
    }
    final byBranch = <String, Map<int, _Acc>>{};
    final branchTotals = <String, _Acc>{};
    final unByMonth = <int, _Acc>{};
    final unTotal = _Acc();
    final kpi = _Acc();
    final productAcc = <String, _Acc>{};
    for (final r in period) {
      kpi.add(r);
      productAcc.putIfAbsent(r.product, _Acc.new).add(r);
      if (r.branch.isEmpty) {
        unByMonth.putIfAbsent(r.month, _Acc.new).add(r);
        unTotal.add(r);
        continue;
      }
      byBranch.putIfAbsent(r.branch, () => {}).putIfAbsent(r.month, _Acc.new).add(r);
      branchTotals.putIfAbsent(r.branch, _Acc.new).add(r);
    }
    final pivotMonths = month > 0 ? [month] : ({for (final r in period) r.month}.toList()..sort());
    final colTotals = <int, _Acc>{};
    final grand = _Acc();
    for (final r in period.where((r) => r.branch.isNotEmpty)) {
      colTotals.putIfAbsent(r.month, _Acc.new).add(r);
      grand.add(r);
    }
    final branchKeys = byBranch.keys.toList()
      ..sort((a, b) {
        final c = branchTotals[b]!.returns.compareTo(branchTotals[a]!.returns);
        return c != 0 ? c : a.compareTo(b);
      });

    final focus =
        month > 0 ? month : (filtered.isEmpty ? 0 : filtered.map((r) => r.month).reduce((a, b) => a > b ? a : b));
    final prevYear = focus <= 1 ? year - 1 : year;
    final prevMonth = focus <= 1 ? 12 : focus - 1;
    final prev = _Acc();
    if (focus > 0) {
      for (final r in rows.where((r) => r.year == prevYear && r.month == prevMonth && matches(r))) {
        prev.add(r);
      }
    }
    final focusAcc = monthly[focus] ?? _Acc();
    double? mom;
    if (prev.rows > 0 && prev.returns > 0.005 && focus > 0) {
      mom = _r2((focusAcc.returns - prev.returns) / prev.returns * 100);
    }
    bool isPartial(int y, int m) => partial != null && partial!.$1 == y && partial!.$2 == m;

    final ranked = productAcc.entries.where((e) => e.value.returns > 0).toList()
      ..sort((a, b) => b.value.returns.compareTo(a.value.returns));

    return SellInReturnsReport(
      year: year,
      month: month,
      months: pivotMonths,
      kpis: SellInReturnsKpis(
        cell: kpi.cell,
        momChangePct: mom,
        momDirection: mom == null ? 'n/a' : (mom > 0 ? 'up' : 'down'),
        focusYear: year,
        focusMonth: focus,
        focusPartial: isPartial(year, focus),
        focusReturnsEgp: _r2(focusAcc.returns),
        prevYear: prevYear,
        prevMonth: prevMonth,
        prevHasData: prev.rows > 0,
        prevReturnsEgp: _r2(prev.returns),
      ),
      monthly: [
        for (final m in monthly.keys.toList()..sort())
          SellInReturnsMonthPoint(year: year, month: m, partial: isPartial(year, m), cell: monthly[m]!.cell),
      ],
      branches: [
        for (final k in branchKeys)
          SellInReturnsBranchRow(
            branchKey: k,
            branchName: branchOpts[k] ?? k,
            chain: rows.firstWhere((r) => r.branch == k).chain,
            chainName: kReturnsChainNames[rows.firstWhere((r) => r.branch == k).chain] ?? '',
            region: 'شرق الإسكندرية',
            byMonth: {for (final e in byBranch[k]!.entries) e.key: e.value.cell},
            total: branchTotals[k]!.cell,
          ),
      ],
      columnTotals: {for (final e in colTotals.entries) e.key: e.value.cell},
      grandTotal: grand.cell,
      unallocated: SellInReturnsUnallocated(
        rows: unTotal.rows,
        byMonth: {for (final e in unByMonth.entries) e.key: e.value.cell},
        total: unTotal.cell,
      ),
      topProducts: [
        for (final (i, e) in ranked.indexed)
          SellInReturnsTopProduct(
            rank: i + 1,
            productCode: e.key,
            productName: _productName(products[e.key], e.key),
            productGroup: products[e.key]?.group ?? '',
            returnsValueEgp: _r2(e.value.returns),
            returnsQty: _r2(e.value.qty),
            grossValueEgp: _r2(e.value.gross),
            returnPctOfGross: e.value.cell.returnPctOfGross,
            shareOfReturns: kpi.returns <= 0 ? null : _r2(e.value.returns / kpi.returns * 100),
          ),
      ],
      availableYears: years,
      availableMonths: months,
      chains: [for (final c in chains) SellInReturnsOption(key: c, name: kReturnsChainNames[c] ?? c)],
      branchOptions: [
        for (final e in branchOpts.entries) SellInReturnsOption(key: e.key, name: e.value),
      ],
      productGroups: [for (final g in groups) SellInReturnsOption(key: g, name: g)],
      productOptions: [
        for (final e in products.entries)
          SellInReturnsOption(key: e.key, name: _productName(e.value, e.key), group: e.value.group),
      ],
      applied: SellInReturnsApplied(month: month, chain: chain, branch: branch, product: product, productGroup: group),
      warningPct: 5,
      errorPct: 10,
      returnRule: 'المرتجع = أي سطر توريد كميته أو قيمته بالسالب أو نوعه «مرتجع».',
    );
  }
}
