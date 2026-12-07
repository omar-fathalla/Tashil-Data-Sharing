import 'package:intl/intl.dart';

/// Payload of `GET /api/v1/analytics/competitive-unit-index`: Adeco's price per kg / L
/// against competitor SKUs of an equivalent size in the same branch and month.

double? _d(Object? v) => v is num ? v.toDouble() : null;
double _d0(Object? v) => v is num ? v.toDouble() : 0;
int _i(Object? v) => v is num ? v.toInt() : 0;
String _s(Object? v) => v is String ? v : '';
bool _b(Object? v) => v == true;
Map<String, dynamic> _m(Object? v) => v is Map<String, dynamic> ? v : const {};
List<Map<String, dynamic>> _l(Object? v) =>
    v is List ? [for (final e in v) if (e is Map<String, dynamic>) e] : const [];
List<String> _ls(Object? v) => v is List ? [for (final e in v) if (e is String) e] : const [];

const compareNoValue = '—';

/// Shown for periods whose competitor data is still stored once per chain (legacy rows).
const compareCompetitorChainOnlyNote = 'بيانات المنافسين متاحة على مستوى السلسلة فقط';

const _monthNames = [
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

String compareMonthName(int m) => m >= 1 && m <= 12 ? _monthNames[m] : '';

/// «2026-10» → «أكتوبر 2026».
String compareMonthKeyLabel(String key) {
  final parts = key.split('-');
  if (parts.length != 2) return key;
  final m = int.tryParse(parts[1]) ?? 0;
  return m == 0 ? key : '${compareMonthName(m)} ${parts[0]}';
}

/// Sizes are compared per kg, per L (liquids and gels only), per piece or per wash.
String compareUnitLabel(String unit) => switch (unit) {
      'kg' => 'كجم',
      'L' => 'لتر',
      'pc' => 'قطعة',
      'wash' => 'غسلة',
      _ => unit,
    };

final _price = NumberFormat('#,##0.00', 'en_US');
final _qty = NumberFormat('#,##0.##', 'en_US');
final _index = NumberFormat('0.0', 'en_US');

/// «42.82 ج.م/كجم», or «—» when there is no price.
String compareUnitPriceText(double? v, String unit) =>
    v == null ? compareNoValue : '${_price.format(v)} ج.م/${compareUnitLabel(unit)}';

String comparePriceText(double? v) => v == null ? compareNoValue : '${_price.format(v)} ج.م';

String compareQtyText(double v) => _qty.format(v);

/// «94.9», or «—».
String compareIndexText(double? v) => v == null ? compareNoValue : _index.format(v);

/// «+1.2» / «−0.8» index points.
String compareDeltaText(double v) {
  final body = _index.format(v.abs());
  if (v > 0) return '+$body';
  if (v < 0) return '\u2212$body';
  return body;
}

String comparePctText(double? v) => v == null ? compareNoValue : '${_index.format(v)}%';

/// Position of an index against the reference (100): cheaper, equal (±band) or dearer.
enum ComparePosition { cheaper, equal, dearer, none }

ComparePosition comparePositionOf(String raw) => switch (raw) {
      'cheaper' => ComparePosition.cheaper,
      'equal' => ComparePosition.equal,
      'dearer' => ComparePosition.dearer,
      _ => ComparePosition.none,
    };

/// Position of a rolled-up index using the same ±[equalBand] rule as the SKU rows.
ComparePosition comparePositionForIndex(double? index, double equalBand) {
  if (index == null) return ComparePosition.none;
  if (index < 100 - equalBand) return ComparePosition.cheaper;
  if (index > 100 + equalBand) return ComparePosition.dearer;
  return ComparePosition.equal;
}

String comparePositionLabel(ComparePosition p) => switch (p) {
      ComparePosition.cheaper => 'أرخص',
      ComparePosition.equal => 'مساوي',
      ComparePosition.dearer => 'أغلى',
      ComparePosition.none => compareNoValue,
    };

/// Why an Adeco SKU has (or has no) index.
String compareStatusLabel(String status) => switch (status) {
      'matched' => 'متقارن',
      'bundle' => 'عرض مجمّع',
      'size_review' => 'الحجم محتاج مراجعة',
      'no_size' => 'الحجم مش واضح',
      'no_peers' => 'مفيش منافس بحجم قريب',
      _ => status,
    };

String compareKindLabel(String kind) => switch (kind) {
      'multipack' => 'عبوة مضاعفة / شرنك',
      'bundle' => 'عرض مجمّع',
      'single' => 'عبوة واحدة',
      _ => kind,
    };

String compareConfidenceLabel(String c) => switch (c) {
      'high' => 'مؤكد',
      'med' => 'متوسط',
      'review' => 'محتاج مراجعة',
      'none' => 'مش مقروء',
      'override' => 'متعدّل يدويًا',
      _ => c,
    };

class UnitIndexChainOption {
  final String key;
  final String label;
  const UnitIndexChainOption(this.key, this.label);
}

class UnitIndexPeriod {
  final int year;
  final List<int> months;
  const UnitIndexPeriod(this.year, this.months);
}

class UnitIndexStoreOption {
  final String id;
  final String name;
  final int ownSkus;

  /// Competitor SKUs sold in the branch; 0 unless the period is branch-level.
  final int competitorSkus;
  const UnitIndexStoreOption({required this.id, required this.name, this.ownSkus = 0, this.competitorSkus = 0});
}

class UnitIndexScope {
  final String chain;
  final String chainLabel;
  final String store;
  final String storeName;
  final int year;

  /// 0 = every month of [year] («كل الشهور»).
  final int month;

  /// The latest complete month («YYYY-MM»), i.e. the page default.
  final String defaultMonth;
  final bool isDefault;
  final String category;
  final String search;
  final bool branchOnly;

  /// Every month of the period holds competitor sales stored per branch: a branch view can use the
  /// branch's own competitor prices («الفرع فقط») and its coverage. False for legacy or mixed periods.
  final bool competitorBranchLevel;

  /// A branch is selected on a legacy period: own sales are that branch's, but competitor and
  /// market numbers exist at chain level only.
  final bool competitorChainOnly;
  final String competitorNoteAr;

  const UnitIndexScope({
    this.chain = '',
    this.chainLabel = '',
    this.store = '',
    this.storeName = '',
    this.year = 0,
    this.month = 0,
    this.defaultMonth = '',
    this.isDefault = false,
    this.category = '',
    this.search = '',
    this.branchOnly = false,
    this.competitorBranchLevel = false,
    this.competitorChainOnly = false,
    this.competitorNoteAr = '',
  });

  factory UnitIndexScope.fromJson(Map<String, dynamic> j) => UnitIndexScope(
        chain: _s(j['chain']),
        chainLabel: _s(j['chain_label']),
        store: _s(j['store']),
        storeName: _s(j['store_name']),
        year: _i(j['year']),
        month: _i(j['month']),
        defaultMonth: _s(j['default_month']),
        isDefault: _b(j['is_default']),
        category: _s(j['category']),
        search: _s(j['search']),
        branchOnly: _b(j['branch_only']),
        competitorBranchLevel: _b(j['competitor_branch_level']),
        competitorChainOnly: _b(j['competitor_chain_only']),
        competitorNoteAr: _s(j['competitor_note_ar']),
      );

  String get periodLabel {
    if (year == 0) return '';
    return month == 0 ? 'كل شهور $year' : '${compareMonthName(month)} $year';
  }
}

class UnitIndexOptions {
  final List<UnitIndexChainOption> chains;
  final List<UnitIndexPeriod> periods;
  final List<UnitIndexStoreOption> stores;
  final List<String> categories;

  const UnitIndexOptions({
    this.chains = const [],
    this.periods = const [],
    this.stores = const [],
    this.categories = const [],
  });

  factory UnitIndexOptions.fromJson(Map<String, dynamic> j) => UnitIndexOptions(
        chains: [for (final c in _l(j['chains'])) UnitIndexChainOption(_s(c['key']), _s(c['label']))],
        periods: [
          for (final p in _l(j['periods']))
            UnitIndexPeriod(_i(p['year']), [
              for (final m in (p['months'] is List ? p['months'] as List : const [])) if (m is num) m.toInt(),
            ]),
        ],
        stores: [
          for (final s in _l(j['stores']))
            UnitIndexStoreOption(
              id: _s(s['id']),
              name: _s(s['name']),
              ownSkus: _i(s['own_skus']),
              competitorSkus: _i(s['competitor_skus']),
            ),
        ],
        categories: _ls(j['categories']),
      );

  List<int> monthsOf(int year) => periods.where((p) => p.year == year).firstOrNull?.months ?? const [];
}

class UnitIndexRules {
  final double bandMin;
  final double bandMax;
  final double equalBand;
  final int lowCoverageN;
  final double outlierFactor;
  final String vatLabel;

  const UnitIndexRules({
    this.bandMin = 0.5,
    this.bandMax = 2,
    this.equalBand = 1.5,
    this.lowCoverageN = 3,
    this.outlierFactor = 6,
    this.vatLabel = 'شامل الضريبة',
  });

  factory UnitIndexRules.fromJson(Map<String, dynamic> j) => UnitIndexRules(
        bandMin: _d(j['band_min']) ?? 0.5,
        bandMax: _d(j['band_max']) ?? 2,
        equalBand: _d(j['equal_band']) ?? 1.5,
        lowCoverageN: j['low_coverage_n'] is num ? _i(j['low_coverage_n']) : 3,
        outlierFactor: _d(j['outlier_factor']) ?? 6,
        vatLabel: _s(j['vat_label']).isEmpty ? 'شامل الضريبة' : _s(j['vat_label']),
      );
}

class UnitIndexKpis {
  final double? index;
  final double? indexMedian;
  final double? indexLeader;
  final double? indexPrev;
  final double? indexDelta;
  final String prevMonth;
  final int matched;
  final int sold;
  final double? coverageRevenuePct;
  final double ownRevenue;
  final double matchedRevenue;
  final int cheaper;
  final int equal;
  final int dearer;
  final int lowCoverage;
  final int chainFallback;
  final int leaderMatched;
  final double? volumeShare;
  final double ownVolume;
  final double competitorVolume;

  const UnitIndexKpis({
    this.index,
    this.indexMedian,
    this.indexLeader,
    this.indexPrev,
    this.indexDelta,
    this.prevMonth = '',
    this.matched = 0,
    this.sold = 0,
    this.coverageRevenuePct,
    this.ownRevenue = 0,
    this.matchedRevenue = 0,
    this.cheaper = 0,
    this.equal = 0,
    this.dearer = 0,
    this.lowCoverage = 0,
    this.chainFallback = 0,
    this.leaderMatched = 0,
    this.volumeShare,
    this.ownVolume = 0,
    this.competitorVolume = 0,
  });

  factory UnitIndexKpis.fromJson(Map<String, dynamic> j) => UnitIndexKpis(
        index: _d(j['index']),
        indexMedian: _d(j['index_median']),
        indexLeader: _d(j['index_leader']),
        indexPrev: _d(j['index_prev']),
        indexDelta: _d(j['index_delta']),
        prevMonth: _s(j['prev_month']),
        matched: _i(j['matched']),
        sold: _i(j['sold']),
        coverageRevenuePct: _d(j['coverage_revenue_pct']),
        ownRevenue: _d0(j['own_revenue']),
        matchedRevenue: _d0(j['matched_revenue']),
        cheaper: _i(j['cheaper']),
        equal: _i(j['equal']),
        dearer: _i(j['dearer']),
        lowCoverage: _i(j['low_coverage']),
        chainFallback: _i(j['chain_fallback']),
        leaderMatched: _i(j['leader_matched']),
        volumeShare: _d(j['volume_share']),
        ownVolume: _d0(j['own_volume']),
        competitorVolume: _d0(j['competitor_volume']),
      );
}

class UnitIndexPeer {
  final String barcode;
  final double unitPrice;
  final double packPrice;
  final double units;
  final double revenue;
  final double volume;
  final bool outlier;
  final bool pinned;
  final bool outOfBand;
  final bool leader;
  final bool excluded;

  const UnitIndexPeer({
    required this.barcode,
    this.unitPrice = 0,
    this.packPrice = 0,
    this.units = 0,
    this.revenue = 0,
    this.volume = 0,
    this.outlier = false,
    this.pinned = false,
    this.outOfBand = false,
    this.leader = false,
    this.excluded = false,
  });

  factory UnitIndexPeer.fromJson(Map<String, dynamic> j) => UnitIndexPeer(
        barcode: _s(j['barcode']),
        unitPrice: _d0(j['unit_price']),
        packPrice: _d0(j['pack_price']),
        units: _d0(j['units']),
        revenue: _d0(j['revenue']),
        volume: _d0(j['volume']),
        outlier: _b(j['outlier']),
        pinned: _b(j['pinned']),
        outOfBand: _b(j['out_of_band']),
        leader: _b(j['leader']),
        excluded: _b(j['excluded']),
      );

  /// Counted in the reference price (inside the size band or pinned, not an outlier).
  bool get counted => !excluded && !outlier && (!outOfBand || pinned);
}

class UnitIndexSku {
  final String barcode;
  final String name;
  final String category;
  final String brand;
  final String size;
  final double qty;
  final String unit;
  final String form;
  final String kind;
  final String confidence;
  final String sizeRule;
  final List<String> sizeNotes;
  final double units;
  final double revenue;
  final double volume;
  final double? packPrice;
  final double? unitPrice;
  final double? refWavg;
  final double? refMedian;
  final double? refLeader;
  final double? index;
  final double? indexMedian;
  final double? indexLeader;
  final ComparePosition position;
  final int nPeers;
  final bool lowCoverage;

  /// `branch` or `chain`: where the competitor prices came from.
  final String refSource;

  /// The branch had too few competitors, so the chain price was used («سعر السلسلة»).
  final bool chainFallback;
  final String status;
  final String cheapestPeer;
  final String inversionVs;
  final int stores;
  final List<UnitIndexPeer> peers;

  const UnitIndexSku({
    required this.barcode,
    this.name = '',
    this.category = '',
    this.brand = '',
    this.size = '',
    this.qty = 0,
    this.unit = '',
    this.form = '',
    this.kind = '',
    this.confidence = '',
    this.sizeRule = '',
    this.sizeNotes = const [],
    this.units = 0,
    this.revenue = 0,
    this.volume = 0,
    this.packPrice,
    this.unitPrice,
    this.refWavg,
    this.refMedian,
    this.refLeader,
    this.index,
    this.indexMedian,
    this.indexLeader,
    this.position = ComparePosition.none,
    this.nPeers = 0,
    this.lowCoverage = false,
    this.refSource = '',
    this.chainFallback = false,
    this.status = '',
    this.cheapestPeer = '',
    this.inversionVs = '',
    this.stores = 0,
    this.peers = const [],
  });

  factory UnitIndexSku.fromJson(Map<String, dynamic> j) => UnitIndexSku(
        barcode: _s(j['barcode']),
        name: _s(j['name']),
        category: _s(j['category']),
        brand: _s(j['brand']),
        size: _s(j['size']),
        qty: _d0(j['qty']),
        unit: _s(j['unit']),
        form: _s(j['form']),
        kind: _s(j['kind']),
        confidence: _s(j['confidence']),
        sizeRule: _s(j['size_rule']),
        sizeNotes: _ls(j['size_notes']),
        units: _d0(j['units']),
        revenue: _d0(j['revenue']),
        volume: _d0(j['volume']),
        packPrice: _d(j['pack_price']),
        unitPrice: _d(j['unit_price']),
        refWavg: _d(j['ref_wavg']),
        refMedian: _d(j['ref_median']),
        refLeader: _d(j['ref_leader']),
        index: _d(j['index']),
        indexMedian: _d(j['index_median']),
        indexLeader: _d(j['index_leader']),
        position: comparePositionOf(_s(j['position'])),
        nPeers: _i(j['n_peers']),
        lowCoverage: _b(j['low_coverage']),
        refSource: _s(j['ref_source']),
        chainFallback: _b(j['chain_fallback']),
        status: _s(j['status']),
        cheapestPeer: _s(j['cheapest_peer']),
        inversionVs: _s(j['inversion_vs']),
        stores: _i(j['stores']),
        peers: [for (final p in _l(j['peers'])) UnitIndexPeer.fromJson(p)],
      );

  bool get matched => status == 'matched' && index != null;
}

/// One SKU on a category's price ladder (price per kg / L, cheapest first).
class UnitIndexLadderRow {
  final String barcode;
  final String name;
  final String line;
  final bool isOwn;
  final String size;
  final double qty;
  final String unit;
  final String kind;
  final double unitPrice;
  final double revenue;
  final String inversionVs;

  const UnitIndexLadderRow({
    required this.barcode,
    this.name = '',
    this.line = '',
    this.isOwn = false,
    this.size = '',
    this.qty = 0,
    this.unit = '',
    this.kind = '',
    this.unitPrice = 0,
    this.revenue = 0,
    this.inversionVs = '',
  });

  factory UnitIndexLadderRow.fromJson(Map<String, dynamic> j) => UnitIndexLadderRow(
        barcode: _s(j['barcode']),
        name: _s(j['name']),
        line: _s(j['line']),
        isOwn: _b(j['is_own']),
        size: _s(j['size']),
        qty: _d0(j['qty']),
        unit: _s(j['unit']),
        kind: _s(j['kind']),
        unitPrice: _d0(j['unit_price']),
        revenue: _d0(j['revenue']),
        inversionVs: _s(j['inversion_vs']),
      );

  /// A bigger pack that costs more per unit than a smaller pack of the same line.
  bool get inverted => inversionVs.isNotEmpty;
}

class UnitIndexCategory {
  final String category;
  final String leaderBrand;
  final UnitIndexKpis kpis;
  final List<UnitIndexSku> skus;
  final List<UnitIndexLadderRow> ladder;

  const UnitIndexCategory({
    required this.category,
    this.leaderBrand = '',
    this.kpis = const UnitIndexKpis(),
    this.skus = const [],
    this.ladder = const [],
  });

  factory UnitIndexCategory.fromJson(Map<String, dynamic> j) => UnitIndexCategory(
        category: _s(j['category']),
        leaderBrand: _s(j['leader_brand']),
        kpis: UnitIndexKpis.fromJson(_m(j['kpis'])),
        skus: [for (final s in _l(j['skus'])) UnitIndexSku.fromJson(s)],
        ladder: [for (final r in _l(j['ladder'])) UnitIndexLadderRow.fromJson(r)],
      );
}

class UnitIndexCompetitor {
  final String barcode;
  final String name;
  final String brand;
  final String category;
  final String size;
  final double qty;
  final String unit;
  final String kind;
  final String confidence;

  const UnitIndexCompetitor({
    required this.barcode,
    this.name = '',
    this.brand = '',
    this.category = '',
    this.size = '',
    this.qty = 0,
    this.unit = '',
    this.kind = '',
    this.confidence = '',
  });

  factory UnitIndexCompetitor.fromJson(Map<String, dynamic> j) => UnitIndexCompetitor(
        barcode: _s(j['barcode']),
        name: _s(j['name']),
        brand: _s(j['brand']),
        category: _s(j['category']),
        size: _s(j['size']),
        qty: _d0(j['qty']),
        unit: _s(j['unit']),
        kind: _s(j['kind']),
        confidence: _s(j['confidence']),
      );
}

Map<String, UnitIndexCompetitor> _competitors(Object? raw) => {
      for (final e in _m(raw).entries)
        if (e.value is Map<String, dynamic>) e.key: UnitIndexCompetitor.fromJson(e.value as Map<String, dynamic>),
    };

class UnitIndexOffer {
  final String barcode;
  final String name;
  final String category;
  final String kind;
  final String size;
  final double units;
  final double revenue;
  final double? packPrice;
  final double? unitPrice;
  final double? singleUnitPrice;
  final double? discountPct;
  final bool inIndex;
  final double? index;
  final String status;

  const UnitIndexOffer({
    required this.barcode,
    this.name = '',
    this.category = '',
    this.kind = '',
    this.size = '',
    this.units = 0,
    this.revenue = 0,
    this.packPrice,
    this.unitPrice,
    this.singleUnitPrice,
    this.discountPct,
    this.inIndex = false,
    this.index,
    this.status = '',
  });

  factory UnitIndexOffer.fromJson(Map<String, dynamic> j) => UnitIndexOffer(
        barcode: _s(j['barcode']),
        name: _s(j['name']),
        category: _s(j['category']),
        kind: _s(j['kind']),
        size: _s(j['size']),
        units: _d0(j['units']),
        revenue: _d0(j['revenue']),
        packPrice: _d(j['pack_price']),
        unitPrice: _d(j['unit_price']),
        singleUnitPrice: _d(j['single_unit_price']),
        discountPct: _d(j['discount_pct']),
        inIndex: _b(j['in_index']),
        index: _d(j['index']),
        status: _s(j['status']),
      );
}

/// Pack size set by hand for one barcode; [qty] is per pack, [multiplier] packs per item.
class SkuPackOverride {
  final String id;
  final String barcode;
  final String skuName;
  final double qty;
  final String unit;
  final int multiplier;
  final String kind;
  final String note;
  final String createdBy;
  final DateTime? updatedAt;

  const SkuPackOverride({
    this.id = '',
    required this.barcode,
    this.skuName = '',
    required this.qty,
    required this.unit,
    this.multiplier = 1,
    this.kind = '',
    this.note = '',
    this.createdBy = '',
    this.updatedAt,
  });

  factory SkuPackOverride.fromJson(Map<String, dynamic> j) => SkuPackOverride(
        id: _s(j['id']),
        barcode: _s(j['barcode']),
        skuName: _s(j['sku_name']),
        qty: _d0(j['qty']),
        unit: _s(j['unit']),
        multiplier: j['multiplier'] is num && _i(j['multiplier']) > 0 ? _i(j['multiplier']) : 1,
        kind: _s(j['kind']),
        note: _s(j['note']),
        createdBy: _s(j['created_by']),
        updatedAt: DateTime.tryParse(_s(j['updated_at'])),
      );

  Map<String, dynamic> toJson() => {
        'barcode': barcode,
        'sku_name': skuName,
        'qty': qty,
        'unit': unit,
        'multiplier': multiplier,
        'kind': kind,
        'note': note,
      };

  /// «4 كجم» or «12 × 0.5 لتر».
  String get sizeLabel {
    final per = '${compareQtyText(qty)} ${compareUnitLabel(unit)}';
    return multiplier > 1 ? '$multiplier × $per' : per;
  }
}

class UnitIndexQualityItem {
  final String barcode;
  final String name;
  final String category;
  final bool isOwn;
  final String confidence;
  final String rule;
  final List<String> notes;
  final String size;
  final double? bareNumber;
  final double revenue;
  final SkuPackOverride? override;

  const UnitIndexQualityItem({
    required this.barcode,
    this.name = '',
    this.category = '',
    this.isOwn = false,
    this.confidence = '',
    this.rule = '',
    this.notes = const [],
    this.size = '',
    this.bareNumber,
    this.revenue = 0,
    this.override,
  });

  factory UnitIndexQualityItem.fromJson(Map<String, dynamic> j) {
    final ov = j['override'];
    return UnitIndexQualityItem(
      barcode: _s(j['barcode']),
      name: _s(j['name']),
      category: _s(j['category']),
      isOwn: _b(j['is_own']),
      confidence: _s(j['confidence']),
      rule: _s(j['rule']),
      notes: _ls(j['notes']),
      size: _s(j['size']),
      bareNumber: _d(j['bare_number']),
      revenue: _d0(j['revenue']),
      override: ov is Map<String, dynamic> ? SkuPackOverride.fromJson(ov) : null,
    );
  }
}

/// A competitor SKU left out of reference prices as an extreme, isolated price.
class UnitIndexOutlier {
  final String barcode;
  final String name;
  final String category;
  final String unit;
  final double unitPrice;
  final double refMedian;
  final double revenue;
  final int rows;

  const UnitIndexOutlier({
    required this.barcode,
    this.name = '',
    this.category = '',
    this.unit = '',
    this.unitPrice = 0,
    this.refMedian = 0,
    this.revenue = 0,
    this.rows = 0,
  });

  factory UnitIndexOutlier.fromJson(Map<String, dynamic> j) => UnitIndexOutlier(
        barcode: _s(j['barcode']),
        name: _s(j['name']),
        category: _s(j['category']),
        unit: _s(j['unit']),
        unitPrice: _d0(j['unit_price']),
        refMedian: _d0(j['ref_median']),
        revenue: _d0(j['revenue']),
        rows: _i(j['rows']),
      );
}

class UnitIndexExclusions {
  final int rows;
  final int kept;
  final int duplicates;
  final int unallocated;
  final int nonPositive;
  final int priceMismatch;
  final int badDate;

  const UnitIndexExclusions({
    this.rows = 0,
    this.kept = 0,
    this.duplicates = 0,
    this.unallocated = 0,
    this.nonPositive = 0,
    this.priceMismatch = 0,
    this.badDate = 0,
  });

  factory UnitIndexExclusions.fromJson(Map<String, dynamic> j) => UnitIndexExclusions(
        rows: _i(j['rows']),
        kept: _i(j['kept']),
        duplicates: _i(j['duplicates']),
        unallocated: _i(j['unallocated']),
        nonPositive: _i(j['non_positive']),
        priceMismatch: _i(j['price_mismatch']),
        badDate: _i(j['bad_date']),
      );
}

class UnitIndexBranchCoverage {
  final String storeId;
  final String storeName;
  final int ownSkus;
  final int competitorSkus;
  final double ownRevenue;
  final double competitorRevenue;

  const UnitIndexBranchCoverage({
    required this.storeId,
    this.storeName = '',
    this.ownSkus = 0,
    this.competitorSkus = 0,
    this.ownRevenue = 0,
    this.competitorRevenue = 0,
  });

  factory UnitIndexBranchCoverage.fromJson(Map<String, dynamic> j) => UnitIndexBranchCoverage(
        storeId: _s(j['store_id']),
        storeName: _s(j['store_name']),
        ownSkus: _i(j['own_skus']),
        competitorSkus: _i(j['competitor_skus']),
        ownRevenue: _d0(j['own_revenue']),
        competitorRevenue: _d0(j['competitor_revenue']),
      );
}

class UnitIndexQuality {
  final List<UnitIndexQualityItem> ownIssues;
  final List<UnitIndexQualityItem> competitorIssues;
  final Map<String, int> ownCounts;
  final Map<String, int> competitorCounts;
  final UnitIndexExclusions exclusions;
  final int outlierSkus;
  final List<UnitIndexOutlier> outliers;
  final List<UnitIndexBranchCoverage> branches;
  final int overrides;

  const UnitIndexQuality({
    this.ownIssues = const [],
    this.competitorIssues = const [],
    this.ownCounts = const {},
    this.competitorCounts = const {},
    this.exclusions = const UnitIndexExclusions(),
    this.outlierSkus = 0,
    this.outliers = const [],
    this.branches = const [],
    this.overrides = 0,
  });

  static Map<String, int> _counts(Object? raw) => {
        for (final e in _m(raw).entries)
          if (e.value is num) e.key: (e.value as num).toInt(),
      };

  factory UnitIndexQuality.fromJson(Map<String, dynamic> j) => UnitIndexQuality(
        ownIssues: [for (final q in _l(j['own_issues'])) UnitIndexQualityItem.fromJson(q)],
        competitorIssues: [for (final q in _l(j['competitor_issues'])) UnitIndexQualityItem.fromJson(q)],
        ownCounts: _counts(j['own_counts']),
        competitorCounts: _counts(j['competitor_counts']),
        exclusions: UnitIndexExclusions.fromJson(_m(j['exclusions'])),
        outlierSkus: _i(j['outlier_skus']),
        outliers: [for (final o in _l(j['outliers'])) UnitIndexOutlier.fromJson(o)],
        branches: [for (final b in _l(j['branches'])) UnitIndexBranchCoverage.fromJson(b)],
        overrides: _i(j['overrides']),
      );
}

class UnitIndexResult {
  final List<String> months;
  final UnitIndexKpis kpis;
  final List<UnitIndexCategory> categories;
  final Map<String, UnitIndexCompetitor> competitors;
  final List<UnitIndexOffer> offers;
  final UnitIndexQuality quality;

  const UnitIndexResult({
    this.months = const [],
    this.kpis = const UnitIndexKpis(),
    this.categories = const [],
    this.competitors = const {},
    this.offers = const [],
    this.quality = const UnitIndexQuality(),
  });

  factory UnitIndexResult.fromJson(Map<String, dynamic> j) => UnitIndexResult(
        months: _ls(j['months']),
        kpis: UnitIndexKpis.fromJson(_m(j['kpis'])),
        categories: [for (final c in _l(j['categories'])) UnitIndexCategory.fromJson(c)],
        competitors: _competitors(j['competitors']),
        offers: [for (final o in _l(j['offers'])) UnitIndexOffer.fromJson(o)],
        quality: UnitIndexQuality.fromJson(_m(j['quality'])),
      );
}

class UnitIndexReport {
  final UnitIndexScope scope;
  final UnitIndexOptions options;
  final UnitIndexRules rules;
  final UnitIndexResult result;

  const UnitIndexReport({
    this.scope = const UnitIndexScope(),
    this.options = const UnitIndexOptions(),
    this.rules = const UnitIndexRules(),
    this.result = const UnitIndexResult(),
  });

  factory UnitIndexReport.fromJson(Map<String, dynamic> j) => UnitIndexReport(
        scope: UnitIndexScope.fromJson(_m(j['scope'])),
        options: UnitIndexOptions.fromJson(_m(j['options'])),
        rules: UnitIndexRules.fromJson(_m(j['rules'])),
        result: UnitIndexResult.fromJson(_m(j['result'])),
      );

  bool get isEmpty => result.kpis.sold == 0;
}

class UnitIndexTrendPoint {
  final String month;
  final double units;
  final double? unitPrice;
  final double? refWavg;
  final double? index;
  final int nPeers;
  final String refSource;

  const UnitIndexTrendPoint({
    required this.month,
    this.units = 0,
    this.unitPrice,
    this.refWavg,
    this.index,
    this.nPeers = 0,
    this.refSource = '',
  });

  factory UnitIndexTrendPoint.fromJson(Map<String, dynamic> j) => UnitIndexTrendPoint(
        month: _s(j['month']),
        units: _d0(j['units']),
        unitPrice: _d(j['unit_price']),
        refWavg: _d(j['ref_wavg']),
        index: _d(j['index']),
        nPeers: _i(j['n_peers']),
        refSource: _s(j['ref_source']),
      );
}

class UnitIndexBranchPoint {
  final String storeId;
  final String storeName;
  final double units;
  final double revenue;
  final double? unitPrice;
  final double? refWavg;
  final double? index;
  final int nPeers;
  final String refSource;

  const UnitIndexBranchPoint({
    required this.storeId,
    this.storeName = '',
    this.units = 0,
    this.revenue = 0,
    this.unitPrice,
    this.refWavg,
    this.index,
    this.nPeers = 0,
    this.refSource = '',
  });

  factory UnitIndexBranchPoint.fromJson(Map<String, dynamic> j) => UnitIndexBranchPoint(
        storeId: _s(j['store_id']),
        storeName: _s(j['store_name']),
        units: _d0(j['units']),
        revenue: _d0(j['revenue']),
        unitPrice: _d(j['unit_price']),
        refWavg: _d(j['ref_wavg']),
        index: _d(j['index']),
        nPeers: _i(j['n_peers']),
        refSource: _s(j['ref_source']),
      );
}

/// One month a competitor SKU sold (months without sales are absent: a gap on charts).
class UnitIndexCompetitorMonth {
  final String month;
  final double unitPrice;
  final double units;

  const UnitIndexCompetitorMonth({required this.month, this.unitPrice = 0, this.units = 0});

  factory UnitIndexCompetitorMonth.fromJson(Map<String, dynamic> j) =>
      UnitIndexCompetitorMonth(month: _s(j['month']), unitPrice: _d0(j['unit_price']), units: _d0(j['units']));
}

/// `GET .../competitive-unit-index/sku/{barcode}`: one SKU with every candidate peer,
/// its monthly trend and per-branch breakdown.
class UnitIndexDetail {
  final UnitIndexScope scope;
  final UnitIndexRules rules;
  final UnitIndexSku sku;
  final List<UnitIndexPeer> candidates;
  final List<UnitIndexTrendPoint> trend;
  final List<UnitIndexBranchPoint> branches;
  final Map<String, UnitIndexCompetitor> competitors;

  /// Each candidate's monthly price per kg / L, by barcode.
  final Map<String, List<UnitIndexCompetitorMonth>> competitorTrend;

  const UnitIndexDetail({
    this.scope = const UnitIndexScope(),
    this.rules = const UnitIndexRules(),
    required this.sku,
    this.candidates = const [],
    this.trend = const [],
    this.branches = const [],
    this.competitors = const {},
    this.competitorTrend = const {},
  });

  factory UnitIndexDetail.fromJson(Map<String, dynamic> j) {
    final d = _m(j['detail']);
    return UnitIndexDetail(
      scope: UnitIndexScope.fromJson(_m(j['scope'])),
      rules: UnitIndexRules.fromJson(_m(j['rules'])),
      sku: UnitIndexSku.fromJson(_m(d['sku'])),
      candidates: [for (final p in _l(d['candidates'])) UnitIndexPeer.fromJson(p)],
      trend: [for (final t in _l(d['trend'])) UnitIndexTrendPoint.fromJson(t)],
      branches: [for (final b in _l(d['branches'])) UnitIndexBranchPoint.fromJson(b)],
      competitors: _competitors(d['competitors']),
      competitorTrend: {
        for (final e in _m(d['competitor_trend']).entries)
          e.key: [for (final m in _l(e.value)) UnitIndexCompetitorMonth.fromJson(m)],
      },
    );
  }
}

/// Owner pin («ثبّت») or exclusion («استبعد») of one competitor for one Adeco SKU in a chain.
class CompetitorMappingRef {
  final String id;
  final String ownBarcode;
  final String competitorBarcode;
  final String retailerChain;
  final String kind;

  const CompetitorMappingRef({
    required this.id,
    required this.ownBarcode,
    required this.competitorBarcode,
    this.retailerChain = '',
    this.kind = 'pin',
  });

  factory CompetitorMappingRef.fromJson(Map<String, dynamic> j) => CompetitorMappingRef(
        id: _s(j['id']),
        ownBarcode: _s(j['own_barcode']),
        competitorBarcode: _s(j['competitor_barcode']),
        retailerChain: _s(j['retailer_chain']),
        kind: _s(j['kind']).isEmpty ? 'pin' : _s(j['kind']),
      );
}
