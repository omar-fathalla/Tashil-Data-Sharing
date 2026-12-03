import 'dart:async';

import 'package:tashil_web/core/data/result.dart';
import 'package:tashil_web/core/network/api_client.dart';
import 'package:tashil_web/features/store_benchmark/data/store_benchmark_repository.dart';

StoreBenchmarkItem smItem(
  String id,
  String name, {
  String chain = 'fathalla',
  String chainName = 'أسواق فتح الله',
  String region = 'شرق الإسكندرية',
  String tier = 'Tier A',
  double revenue = 1000000,
  int units = 1000,
  double velocity = 10,
  int rank = 1,
  double? monthlyAvg,
  int months = 1,
  int days = 31,
  String firstMonth = '',
}) =>
    StoreBenchmarkItem(
      storeId: id,
      storeName: name,
      retailerChain: chain,
      retailerChainName: chainName,
      region: region,
      tier: tier,
      totalRevenue: revenue,
      totalUnits: units,
      velocityUnitsPerDay: velocity,
      rank: rank,
      monthlyAvgRevenue: monthlyAvg ?? revenue / months,
      monthsWithData: months,
      firstMonth: firstMonth,
      daysCovered: days,
    );

/// One recorded [StoreBenchmarkRepository.loadMatrix] call.
class SmCall {
  SmCall(this.region, this.tier, this.chain, this.year, this.latestYear, this.month, this.forceRefresh);
  final String? region;
  final String? tier;
  final String? chain;
  final int? year;
  final bool latestYear;
  final int? month;
  final bool forceRefresh;
}

/// Filters [items] like the backend: region/tier/chain/year, re-ranks 1..n,
/// tier counts before the tier filter, and reports the period options.
class StoreMatrixFixtureRepo extends StoreBenchmarkRepository {
  StoreMatrixFixtureRepo(
    super.api, {
    required this.items,
    this.unallocatedRevenue = 0,
    this.years = const [2025, 2026],
    this.months = const [1, 2, 3],
    this.periodMonths = const [],
    this.chains = const [
      StoreMatrixChainOption(key: 'fathalla', displayName: 'أسواق فتح الله'),
      StoreMatrixChainOption(key: 'beet-elgomla', displayName: 'بيت الجملة'),
    ],
  });

  List<StoreBenchmarkItem> items;
  double unallocatedRevenue;
  final List<int> years;
  final List<int> months;

  /// `YYYY-MM` months with data in the period (empty = unknown).
  final List<String> periodMonths;
  final List<StoreMatrixChainOption> chains;
  final calls = <SmCall>[];

  /// When set, the next calls fail with this message.
  String? failWith;

  /// When set, the next call waits for this completer.
  Completer<void>? gate;

  @override
  Future<Result<StoreMatrixResponse>> loadMatrix({
    String? region,
    String? tier,
    String? chain,
    int? year,
    bool latestYear = false,
    int? month,
    bool forceRefresh = false,
  }) async {
    calls.add(SmCall(region, tier, chain, year, latestYear, month, forceRefresh));
    final g = gate;
    gate = null;
    if (g != null) await g.future;
    if (failWith != null) return Failure(AppError.unknown(failWith!));
    var scoped = items
        .where((s) => region == null || s.region == region)
        .where((s) => chain == null || s.retailerChain == chain)
        .toList();
    final tiers = StoreMatrixResponse.summarize(scoped);
    if (tier != null) scoped = scoped.where((s) => s.tier == tier).toList();
    scoped.sort((a, b) => b.totalRevenue.compareTo(a.totalRevenue));
    final ranked = [
      for (final (i, s) in scoped.indexed)
        smItem(
          s.storeId,
          s.storeName,
          chain: s.retailerChain,
          chainName: s.retailerChainName,
          region: s.region,
          tier: s.tier,
          revenue: s.totalRevenue,
          units: s.totalUnits,
          velocity: s.velocityUnitsPerDay,
          rank: i + 1,
          monthlyAvg: s.monthlyAvgRevenue,
          months: s.monthsWithData,
          days: s.daysCovered,
          firstMonth: s.firstMonth,
        ),
    ];
    return Success(StoreMatrixResponse(
      stores: ranked,
      total: ranked.length,
      tiers: tiers,
      chains: chains,
      unallocated: StoreMatrixUnallocated(totalRevenue: region == null ? unallocatedRevenue : 0),
      period: StoreMatrixPeriod(
        year: year ?? (latestYear ? years.last : 0),
        month: month ?? 0,
        months: periodMonths,
        availableYears: years,
        availableMonths: months,
      ),
      tierRuleAr: 'الفئة حسب متوسط المبيعات الشهري للفرع في الفترة',
    ));
  }
}
