import '../../../core/data/app_cache.dart';
import '../../../core/data/cache_store.dart';
import '../../../core/data/result.dart';
import '../../../core/network/api_client.dart';
import '../domain/cpfr_models.dart';

class CpfrQuery {
  /// null = the latest year with data (resolved by the backend).
  final int? year;

  /// null = the latest month of [year]; 0 = the whole year.
  final int? month;
  final String? chain;
  final String? sector;
  final String? region;
  final String? stockStatus;
  final int leadTimeDays;
  final int safetyStockDays;

  /// Page section whose lists to load (reconciliation, stock, forecast, breakdown); null = all.
  /// Summary, monthly rows, options and banners come with every section.
  final String? section;

  const CpfrQuery({
    this.year,
    this.month,
    this.chain,
    this.sector,
    this.region,
    this.stockStatus,
    this.leadTimeDays = 4,
    this.safetyStockDays = 7,
    this.section,
  });

  List<Object?> get parts => [year, month, chain, sector, region, stockStatus, leadTimeDays, safetyStockDays, section];
}

/// Loads the CPFR page payload with every SKU × region row. Injectable for widget tests.
abstract class CpfrRepository {
  Future<Result<CPFRDashboardModel>> load(CpfrQuery q, {bool forceRefresh = false});
}

class ApiCpfrRepository implements CpfrRepository {
  static const feature = 'cpfr';

  final ApiClient api;
  final CacheStore cache;

  ApiCpfrRepository(this.api, {CacheStore? cache}) : cache = cache ?? AppCache.forApi(api);

  @override
  Future<Result<CPFRDashboardModel>> load(CpfrQuery q, {bool forceRefresh = false}) {
    final u = api.currentUser;
    final k = CacheStore.key(api.tenantId, feature, [u?.role, u?.assignedChain, u?.assignedRegion, ...q.parts]);
    if (forceRefresh) cache.invalidate(k);
    return Result.guard(() => cache.getOrLoad<CPFRDashboardModel>(
          k,
          () => api.fetchCPFRDashboard(
            chain: q.chain ?? 'all',
            sector: q.sector ?? 'all',
            region: q.region ?? 'all',
            stockStatus: q.stockStatus ?? 'all',
            year: q.year,
            month: q.month,
            latestPeriod: true,
            poLimit: -1,
            leadTimeDays: q.leadTimeDays,
            safetyStockDays: q.safetyStockDays,
            sections: q.section,
          ),
        ));
  }
}
