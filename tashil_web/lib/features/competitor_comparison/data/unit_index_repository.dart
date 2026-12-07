import '../../../core/data/app_cache.dart';
import '../../../core/data/cache_store.dart';
import '../../../core/data/result.dart';
import '../../../core/network/api_client.dart';
import '../domain/unit_index_models.dart';

class UnitIndexQuery {
  /// null = the chain with the most Adeco revenue (resolved by the backend).
  final String? chain;

  /// Store id; null = the whole chain.
  final String? store;

  /// null = the latest complete month (resolved by the backend).
  final int? year;

  /// null = the latest complete month; 0 = every month of [year] («كل الشهور»).
  final int? month;
  final String? category;
  final String? search;

  /// Branch prices only, with no fallback to the chain price («الفرع فقط»). The backend only
  /// honours it for periods whose competitor data is stored per branch.
  final bool branchOnly;

  const UnitIndexQuery({
    this.chain,
    this.store,
    this.year,
    this.month,
    this.category,
    this.search,
    this.branchOnly = false,
  });

  Map<String, String> get params {
    final p = <String, String>{};
    if (chain != null && chain!.isNotEmpty) p['chain'] = chain!;
    if (store != null && store!.isNotEmpty) p['store'] = store!;
    if (year != null && year! > 0) {
      p['year'] = '$year';
      p['month'] = '${month ?? 0}';
    } else if (month != null) {
      p['month'] = month == 0 ? '0' : '$month';
    }
    if (category != null && category!.isNotEmpty) p['category'] = category!;
    final q = search?.trim() ?? '';
    if (q.isNotEmpty) p['search'] = q;
    if (branchOnly && p.containsKey('store')) p['branch_only'] = 'true';
    return p;
  }

  List<Object?> get parts {
    final p = params;
    return [for (final k in (p.keys.toList()..sort())) '$k=${p[k]}'];
  }
}

/// Loads the Compare page and its SKU detail, and saves the owner's competitor
/// pins / exclusions and pack-size overrides. Injectable for widget tests.
abstract class UnitIndexRepository {
  Future<Result<UnitIndexReport>> load(UnitIndexQuery q, {bool forceRefresh = false});

  Future<Result<UnitIndexDetail>> loadSku(UnitIndexQuery q, String barcode, {bool forceRefresh = false});

  /// Pins ([kind] `pin`), excludes (`exclude`) or, with [kind] null, clears the owner's
  /// choice of [competitorBarcode] for [ownBarcode] in [chain].
  Future<Result<void>> setCompetitorChoice({
    required String chain,
    required String ownBarcode,
    required String competitorBarcode,
    required String? kind,
    String competitorName = '',
    String competitorBrand = '',
  });

  Future<Result<List<SkuPackOverride>>> listOverrides({bool forceRefresh = false});

  Future<Result<SkuPackOverride>> saveOverride(SkuPackOverride o);

  Future<Result<void>> deleteOverride(String id);
}

class ApiUnitIndexRepository implements UnitIndexRepository {
  static const feature = 'compare_unit_index';

  final ApiClient api;
  final CacheStore cache;

  ApiUnitIndexRepository(this.api, {CacheStore? cache}) : cache = cache ?? AppCache.forApi(api);

  List<Object?> get _who {
    final u = api.currentUser;
    return [u?.role, u?.assignedChain, u?.assignedRegion];
  }

  void _invalidate() => cache.invalidatePrefix(CacheStore.prefix(api.tenantId, feature));

  @override
  Future<Result<UnitIndexReport>> load(UnitIndexQuery q, {bool forceRefresh = false}) {
    final k = CacheStore.key(api.tenantId, feature, [..._who, 'index', ...q.parts]);
    if (forceRefresh) cache.invalidate(k);
    return Result.guard(() => cache.getOrLoad<UnitIndexReport>(k, () => api.getCompetitiveUnitIndex(q.params)));
  }

  @override
  Future<Result<UnitIndexDetail>> loadSku(UnitIndexQuery q, String barcode, {bool forceRefresh = false}) {
    final k = CacheStore.key(api.tenantId, feature, [..._who, 'sku', barcode, ...q.parts]);
    if (forceRefresh) cache.invalidate(k);
    return Result.guard(
        () => cache.getOrLoad<UnitIndexDetail>(k, () => api.getCompetitiveUnitIndexSku(barcode, q.params)));
  }

  @override
  Future<Result<void>> setCompetitorChoice({
    required String chain,
    required String ownBarcode,
    required String competitorBarcode,
    required String? kind,
    String competitorName = '',
    String competitorBrand = '',
  }) =>
      Result.guard(() async {
        if (kind == null) {
          final existing = await api.listCompetitorMappings(chain: chain, ownBarcode: ownBarcode);
          for (final m in existing) {
            if (m.competitorBarcode == competitorBarcode) await api.deleteCompetitorMapping(m.id);
          }
        } else {
          await api.saveCompetitorMapping(
            ownBarcode: ownBarcode,
            competitorBarcode: competitorBarcode,
            chain: chain,
            kind: kind,
            competitorSkuName: competitorName,
            competitorBrand: competitorBrand,
          );
        }
        _invalidate();
      });

  @override
  Future<Result<List<SkuPackOverride>>> listOverrides({bool forceRefresh = false}) {
    final k = CacheStore.key(api.tenantId, feature, [..._who, 'overrides']);
    if (forceRefresh) cache.invalidate(k);
    return Result.guard(() => cache.getOrLoad<List<SkuPackOverride>>(k, api.listSkuPackOverrides));
  }

  @override
  Future<Result<SkuPackOverride>> saveOverride(SkuPackOverride o) => Result.guard(() async {
        final saved = await api.saveSkuPackOverride(o);
        _invalidate();
        return saved;
      });

  @override
  Future<Result<void>> deleteOverride(String id) => Result.guard(() async {
        await api.deleteSkuPackOverride(id);
        _invalidate();
      });
}
