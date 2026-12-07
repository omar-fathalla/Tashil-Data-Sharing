import 'dart:async';

import 'package:tashil_web/core/data/result.dart';
import 'package:tashil_web/features/competitor_comparison/data/unit_index_repository.dart';
import 'package:tashil_web/features/competitor_comparison/domain/unit_index_models.dart';

/// Synthetic Compare payloads in the backend's JSON shape (no business data).
Map<String, dynamic> compareSkuJson({
  required String barcode,
  required String name,
  String category = 'صابون سائل اطباق',
  String size = '4 كجم',
  double qty = 4,
  String unit = 'kg',
  String kind = 'single',
  String status = 'matched',
  double units = 100,
  double revenue = 17128,
  double? unitPrice = 42.82,
  double? refWavg = 45.1,
  double? refMedian = 44,
  double? refLeader = 47,
  double? index = 94.9,
  String position = 'cheaper',
  int nPeers = 4,
  bool lowCoverage = false,
  bool chainFallback = false,
  String refSource = 'branch',
}) =>
    {
      'barcode': barcode,
      'name': name,
      'category': category,
      'brand': 'أدكو',
      'size': size,
      'qty': qty,
      'unit': unit,
      'form': 'gel',
      'kind': kind,
      'confidence': 'high',
      'size_rule': 'kg',
      'units': units,
      'revenue': revenue,
      'volume': units * qty,
      'pack_price': unitPrice == null ? null : unitPrice * qty,
      'unit_price': unitPrice,
      'ref_wavg': refWavg,
      'ref_median': refMedian,
      'ref_leader': refLeader,
      'index': index,
      'index_median': index == null ? null : index + 3,
      'index_leader': index == null ? null : index - 6,
      'position': index == null ? '' : position,
      'n_peers': nPeers,
      'low_coverage': lowCoverage,
      'ref_source': refSource,
      'chain_fallback': chainFallback,
      'status': status,
      'stores': 3,
      'peers': null,
    };

Map<String, dynamic> compareReportJson({
  String chain = 'fathalla',
  String chainLabel = 'فتح الله',
  String store = '',
  String storeName = '',
  int year = 2026,
  int month = 10,
  bool isDefault = true,
  String category = '',
  String search = '',
  bool competitorChainOnly = false,
  bool competitorBranchLevel = false,
  bool branchOnly = false,
  int chainFallback = 0,
  List<Map<String, dynamic>>? categories,
  List<Map<String, dynamic>>? stores,
}) {
  final cats = categories ??
      [
        {
          'category': 'صابون سائل اطباق',
          'leader_brand': 'بريل',
          'kpis': {'index': 94.9, 'matched': 2, 'sold': 3},
          'ladder': [
            {'barcode': '112', 'name': 'فيبا شرنك 6 كجم', 'line': 'أدكو', 'is_own': true, 'size': '2 × 3 كجم', 'qty': 6, 'unit': 'kg', 'kind': 'multipack', 'unit_price': 37.4, 'revenue': 9000},
            {'barcode': '111', 'name': 'فيبا جل 4 كجم', 'line': 'أدكو', 'is_own': true, 'size': '4 كجم', 'qty': 4, 'unit': 'kg', 'kind': 'single', 'unit_price': 42.82, 'revenue': 17128},
            {'barcode': '901', 'name': 'بريل جل 4 كجم', 'line': 'بريل', 'is_own': false, 'size': '4 كجم', 'qty': 4, 'unit': 'kg', 'kind': 'single', 'unit_price': 45.1, 'revenue': 54120},
            {'barcode': '902', 'name': 'بريل جل 1 كجم', 'line': 'بريل', 'is_own': false, 'size': '1 كجم', 'qty': 1, 'unit': 'kg', 'kind': 'single', 'unit_price': 52, 'revenue': 5200, 'inversion_vs': '901'},
          ],
          'skus': [
            compareSkuJson(barcode: '111', name: 'فيبا جل 4 كجم', chainFallback: chainFallback > 0, refSource: chainFallback > 0 ? 'chain' : 'branch'),
            compareSkuJson(
              barcode: '112',
              name: 'فيبا شرنك 6 كجم',
              size: '2 × 3 كجم',
              qty: 6,
              kind: 'multipack',
              unitPrice: 37.4,
              index: 101,
              position: 'equal',
              revenue: 9000,
            ),
            compareSkuJson(
              barcode: '113',
              name: 'فيبا هدية',
              status: 'no_size',
              size: '',
              unitPrice: null,
              refWavg: null,
              refMedian: null,
              refLeader: null,
              index: null,
              nPeers: 0,
              revenue: 500,
            ),
          ],
        },
        {
          'category': 'مسحوق غسيل',
          'leader_brand': 'برسيل',
          'kpis': {'index': 104, 'matched': 1, 'sold': 1},
          'skus': [
            compareSkuJson(
              barcode: '221',
              name: 'ديفا مسحوق 1 كجم',
              category: 'مسحوق غسيل',
              size: '1 كجم',
              qty: 1,
              unitPrice: 60,
              index: 104,
              position: 'dearer',
              nPeers: 2,
              lowCoverage: true,
            ),
          ],
        },
      ];
  return {
    'scope': {
      'chain': chain,
      'chain_label': chainLabel,
      'store': store,
      'store_name': storeName,
      'year': year,
      'month': month,
      'default_month': '2026-10',
      'is_default': isDefault,
      'category': category,
      'search': search,
      'branch_only': branchOnly,
      'competitor_branch_level': competitorBranchLevel,
      'competitor_chain_only': competitorChainOnly,
      if (competitorChainOnly) 'competitor_note_ar': 'بيانات المنافسين متاحة على مستوى السلسلة فقط',
    },
    'options': {
      'chains': [
        {'key': 'fathalla', 'label': 'فتح الله'},
        {'key': 'kazyon', 'label': 'كازيون'},
      ],
      'periods': [
        {
          'year': 2026,
          'months': [8, 9, 10, 11],
        },
        {
          'year': 2025,
          'months': [11, 12],
        },
      ],
      'stores': stores ??
          [
            {'id': 'fat_rehab_city', 'name': 'مدينة الرحاب', 'own_skus': 209, 'competitor_skus': 900},
            {'id': 'fat_smouha', 'name': 'سموحة', 'own_skus': 150, 'competitor_skus': 600},
          ],
      'categories': ['صابون سائل اطباق', 'مسحوق غسيل'],
    },
    'rules': {
      'band_min': 0.5,
      'band_max': 2,
      'equal_band': 1.5,
      'low_coverage_n': 3,
      'outlier_factor': 6,
      'vat_label': 'شامل الضريبة',
    },
    'result': {
      'months': month == 0 ? ['2026-08', '2026-09', '2026-10'] : ['$year-${month.toString().padLeft(2, '0')}'],
      'kpis': {
        'index': 94.9,
        'index_median': 98.2,
        'index_leader': 88.1,
        'index_prev': 96.1,
        'index_delta': -1.2,
        'prev_month': '2026-09',
        'matched': 3,
        'sold': 4,
        'coverage_revenue_pct': 90.6,
        'own_revenue': 34000,
        'matched_revenue': 33500,
        'cheaper': 1,
        'equal': 1,
        'dearer': 1,
        'low_coverage': 1,
        'chain_fallback': chainFallback,
        'leader_matched': 3,
        'volume_share': 23.6,
        'own_volume': 1000,
        'competitor_volume': 3230,
      },
      'categories': cats,
      'competitors': {
        '901': {'barcode': '901', 'name': 'بريل جل 4 كجم', 'brand': 'بريل', 'size': '4 كجم', 'qty': 4, 'unit': 'kg'},
      },
      'offers': [
        {
          'barcode': '112',
          'name': 'فيبا شرنك 6 كجم',
          'category': 'صابون سائل اطباق',
          'kind': 'multipack',
          'size': '2 × 3 كجم',
          'units': 100,
          'revenue': 9000,
          'pack_price': 224.4,
          'unit_price': 37.4,
          'single_unit_price': 42.82,
          'discount_pct': 12.7,
          'in_index': true,
          'index': 101,
          'status': 'matched',
        },
        {
          'barcode': '114',
          'name': 'فيبا + ديفا هدية',
          'category': 'صابون سائل اطباق',
          'kind': 'bundle',
          'size': '',
          'units': 10,
          'revenue': 900,
          'pack_price': 90,
          'unit_price': null,
          'in_index': false,
          'status': 'bundle',
        },
      ],
      'quality': {
        'own_issues': [
          {
            'barcode': '113',
            'name': 'فيبا هدية',
            'category': 'صابون سائل اطباق',
            'is_own': true,
            'confidence': 'none',
            'rule': '',
            'size': '',
            'revenue': 500,
          },
        ],
        'competitor_issues': [],
        'own_counts': {'high': 300, 'none': 1},
        'competitor_counts': {'high': 2000},
        'exclusions': {
          'rows': 1000,
          'kept': 950,
          'duplicates': 20,
          'unallocated': 10,
          'non_positive': 5,
          'price_mismatch': 15,
          'bad_date': 0,
        },
        'branches': [
          {
            'store_id': 'fat_rehab_city',
            'store_name': 'مدينة الرحاب',
            'own_skus': 209,
            'competitor_skus': 900,
            'own_revenue': 12000,
            'competitor_revenue': 40000,
          },
        ],
        'overrides': 0,
        'outlier_skus': 1,
        'outliers': [
          {
            'barcode': '990',
            'name': 'منافس شاذ 1 كجم',
            'category': 'صابون سائل اطباق',
            'unit': 'kg',
            'unit_price': 410,
            'ref_median': 44,
            'revenue': 4100,
            'rows': 3,
          },
        ],
      },
    },
  };
}

Map<String, dynamic> compareDetailJson({String barcode = '111', bool pinned = false, bool excluded = false}) => {
      'scope': compareReportJson()['scope'],
      'rules': compareReportJson()['rules'],
      'detail': {
        'sku': compareSkuJson(barcode: barcode, name: 'فيبا جل 4 كجم'),
        'candidates': [
          {
            'barcode': '901',
            'unit_price': 45.1,
            'pack_price': 180.4,
            'units': 300,
            'revenue': 54120,
            'volume': 1200,
            'leader': true,
            'pinned': pinned,
            'excluded': excluded,
          },
          {
            'barcode': '902',
            'unit_price': 20,
            'pack_price': 200,
            'units': 5,
            'revenue': 1000,
            'volume': 50,
            'out_of_band': true,
          },
        ],
        'trend': [
          {'month': '2026-09', 'units': 90, 'unit_price': 43, 'ref_wavg': 44, 'index': 97.7, 'n_peers': 4, 'ref_source': 'branch'},
          {'month': '2026-10', 'units': 100, 'unit_price': 42.82, 'ref_wavg': 45.1, 'index': 94.9, 'n_peers': 4, 'ref_source': 'branch'},
        ],
        'branches': [
          {
            'store_id': 'fat_rehab_city',
            'store_name': 'مدينة الرحاب',
            'units': 40,
            'revenue': 6800,
            'unit_price': 42.5,
            'ref_wavg': 45,
            'index': 94.3,
            'n_peers': 4,
            'ref_source': 'branch',
          },
        ],
        'competitors': {
          '901': {'barcode': '901', 'name': 'بريل جل 4 كجم', 'brand': 'بريل', 'size': '4 كجم', 'qty': 4, 'unit': 'kg'},
          '902': {'barcode': '902', 'name': 'منافس 10 كجم', 'brand': 'وفير', 'size': '10 كجم', 'qty': 10, 'unit': 'kg'},
        },
        'competitor_trend': {
          '901': [
            {'month': '2026-09', 'unit_price': 44, 'units': 280},
            {'month': '2026-10', 'unit_price': 45.1, 'units': 300},
          ],
          '902': [
            {'month': '2026-10', 'unit_price': 20, 'units': 5},
          ],
        },
      },
    };

/// A sheet payload with several brands: Rivoly leads the category but sells the
/// least here, so only the leader rule (not volume) puts it first.
Map<String, dynamic> compareManyBrandsDetailJson({String barcode = '111'}) {
  final peers = <Map<String, dynamic>>[];
  final competitors = <String, dynamic>{};
  void add(String bc, String brand, String name, double price, double volume, {bool leader = false, bool outOfBand = false}) {
    peers.add({
      'barcode': bc,
      'unit_price': price,
      'pack_price': price,
      'units': volume,
      'revenue': price * volume,
      'volume': volume,
      'leader': leader,
      if (outOfBand) 'out_of_band': true,
    });
    competitors[bc] = {'barcode': bc, 'name': name, 'brand': brand, 'size': '1 لتر', 'qty': 1, 'unit': 'L'};
  }

  add('r1', 'ريفولي', 'ريفولي جل 1 لتر', 81.86, 50, leader: true);
  add('r2', 'ريفولي', 'ريفولي جل 750 مل', 90, 20, leader: true, outOfBand: true);
  add('d1', 'دوش', 'دوش جل استحمام 1 لتر', 30, 600);
  add('d2', 'دوش', 'دوش جل استحمام اقتصادي', 20, 300);
  add('b1', 'بريل', 'بريل سائل 1 لتر', 25, 700);
  add('f1', 'فيري', 'فيري سائل 1 لتر', 28, 600);
  add('l1', 'لوكس', 'لوكس جل 1 لتر', 40, 500);
  add('t1', 'ديتول', 'ديتول جل 1 لتر', 45, 400);
  add('s1', 'سانيتا', 'سانيتا جل 1 لتر', 22, 300);
  return {
    'scope': compareReportJson()['scope'],
    'rules': compareReportJson()['rules'],
    'detail': {
      'sku': compareSkuJson(
        barcode: barcode,
        name: 'ديفا سائل الاستحمام 1 لتر عطر الاسترخاء',
        unit: 'L',
        size: '1 لتر',
        qty: 1,
        unitPrice: 49.18,
        nPeers: 273,
        refSource: 'chain',
        chainFallback: true,
      ),
      'candidates': peers,
      'trend': [
        {'month': '2026-08', 'units': 10, 'unit_price': 48, 'ref_wavg': 40, 'index': 120, 'n_peers': 200, 'ref_source': 'chain'},
        {'month': '2026-09', 'units': 0, 'n_peers': 210, 'ref_source': 'chain'},
        {'month': '2026-10', 'units': 12, 'unit_price': 49.18, 'ref_wavg': 41, 'index': 120, 'n_peers': 273, 'ref_source': 'chain'},
      ],
      'branches': [
        {'store_id': 'fat_rehab_city', 'store_name': 'مدينة الرحاب', 'units': 8, 'revenue': 400, 'unit_price': 50, 'ref_wavg': 41, 'index': 122, 'n_peers': 2, 'ref_source': 'chain'},
        {'store_id': 'fat_smouha', 'store_name': 'سموحة', 'units': 4, 'revenue': 190, 'unit_price': 47.5, 'ref_wavg': 41, 'index': 116, 'n_peers': 9, 'ref_source': 'branch'},
      ],
      'competitors': competitors,
      'competitor_trend': {
        'r1': [
          {'month': '2026-09', 'unit_price': 80, 'units': 40},
          {'month': '2026-10', 'unit_price': 81.86, 'units': 50},
        ],
        's1': [
          {'month': '2026-08', 'unit_price': 21, 'units': 280},
          {'month': '2026-09', 'unit_price': 21.5, 'units': 290},
          {'month': '2026-10', 'unit_price': 22, 'units': 300},
        ],
        'b1': [
          {'month': '2026-10', 'unit_price': 25, 'units': 700},
        ],
      },
    },
  };
}

class CompareChoiceCall {
  final String chain;
  final String ownBarcode;
  final String competitorBarcode;
  final String? kind;
  const CompareChoiceCall(this.chain, this.ownBarcode, this.competitorBarcode, this.kind);
}

/// In-memory [UnitIndexRepository]; [build] maps a query to a payload (or throws).
class FakeUnitIndexRepository implements UnitIndexRepository {
  FakeUnitIndexRepository({Map<String, dynamic> Function(UnitIndexQuery q)? build}) : build = build ?? _defaultBuild;

  static Map<String, dynamic> _defaultBuild(UnitIndexQuery q) => compareReportJson(
        chain: q.chain ?? 'fathalla',
        chainLabel: q.chain == 'kazyon' ? 'كازيون' : 'فتح الله',
        store: q.store ?? '',
        storeName: q.store == 'fat_rehab_city' ? 'مدينة الرحاب' : '',
        stores: q.chain == 'kazyon'
            ? [
                {'id': 'kaz_nasr', 'name': 'مدينة نصر', 'own_skus': 80, 'competitor_skus': 300},
              ]
            : null,
        year: q.year ?? 2026,
        month: q.year == null && q.month == null ? 10 : (q.month ?? 0),
        isDefault: q.year == null && q.month == null,
        category: q.category ?? '',
        search: q.search ?? '',
        competitorChainOnly: (q.store ?? '').isNotEmpty,
      );

  Map<String, dynamic> Function(UnitIndexQuery q) build;

  /// Overrides the sheet payload for a barcode (default: [compareDetailJson]).
  Map<String, dynamic> Function(String barcode)? detailBuild;
  final List<UnitIndexQuery> calls = [];
  final List<String> skuCalls = [];
  final List<CompareChoiceCall> choices = [];
  final List<SkuPackOverride> saved = [];
  final List<String> deleted = [];
  List<SkuPackOverride> overrides = [];
  Object? failWith;

  /// When set, [load] waits for it (stale-response tests).
  Completer<void>? gate;

  /// When set, [setCompetitorChoice] waits for it (the «saving» spinner in a competitor row).
  Completer<void>? choiceGate;

  @override
  Future<Result<UnitIndexReport>> load(UnitIndexQuery q, {bool forceRefresh = false}) async {
    calls.add(q);
    final g = gate;
    if (g != null) await g.future;
    if (failWith != null) return Failure(AppError.from(failWith!));
    return Success(UnitIndexReport.fromJson(build(q)));
  }

  @override
  Future<Result<UnitIndexDetail>> loadSku(UnitIndexQuery q, String barcode, {bool forceRefresh = false}) async {
    skuCalls.add(barcode);
    final last = choices.isEmpty ? null : choices.last;
    final custom = detailBuild;
    return Success(UnitIndexDetail.fromJson(custom != null
        ? custom(barcode)
        : compareDetailJson(
            barcode: barcode,
            pinned: last?.kind == 'pin',
            excluded: last?.kind == 'exclude',
          )));
  }

  @override
  Future<Result<void>> setCompetitorChoice({
    required String chain,
    required String ownBarcode,
    required String competitorBarcode,
    required String? kind,
    String competitorName = '',
    String competitorBrand = '',
  }) async {
    choices.add(CompareChoiceCall(chain, ownBarcode, competitorBarcode, kind));
    final g = choiceGate;
    if (g != null) await g.future;
    return const Success(null);
  }

  @override
  Future<Result<List<SkuPackOverride>>> listOverrides({bool forceRefresh = false}) async => Success(overrides);

  @override
  Future<Result<SkuPackOverride>> saveOverride(SkuPackOverride o) async {
    saved.add(o);
    overrides = [...overrides.where((x) => x.barcode != o.barcode), o];
    return Success(o);
  }

  @override
  Future<Result<void>> deleteOverride(String id) async {
    deleted.add(id);
    overrides = overrides.where((o) => o.id != id).toList();
    return const Success(null);
  }
}
