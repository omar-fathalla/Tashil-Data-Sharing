import 'dart:math' as math;

import 'unit_index_models.dart';

/// Candidates in the order the old list used: counted peers first (by volume), then
/// pinned / out-of-band, outliers and excluded last.
List<UnitIndexPeer> compareOrderCandidates(List<UnitIndexPeer> peers) {
  int rank(UnitIndexPeer p) {
    if (p.excluded) return 3;
    if (p.outlier) return 2;
    if (p.outOfBand && !p.pinned) return 1;
    return 0;
  }

  final out = [...peers];
  out.sort((a, b) {
    final r = rank(a).compareTo(rank(b));
    if (r != 0) return r;
    final v = b.volume.compareTo(a.volume);
    return v != 0 ? v : a.barcode.compareTo(b.barcode);
  });
  return out;
}

const String compareNoBrand = 'بدون ماركة';

/// Competitors of one brand rolled up for the panel: SKU count, cheapest pack and the
/// volume-weighted price per kg / L over the SKUs that enter the comparison (all of
/// them when none does).
class CompareBrandGroup {
  final String brand;
  final List<UnitIndexPeer> peers;
  final double volume;
  final double units;
  final double? weightedPrice;
  final double? cheapestPack;
  final bool leader;
  final bool cheapest;

  /// SKU count of the brand before any search narrows [peers].
  final int skuCount;
  final int countedCount;

  const CompareBrandGroup({
    required this.brand,
    required this.peers,
    required this.volume,
    required this.units,
    required this.weightedPrice,
    required this.cheapestPack,
    required this.leader,
    required this.cheapest,
    required this.skuCount,
    required this.countedCount,
  });
}

/// Groups candidates by brand. The brand behind the «المنافس الأول» line comes first,
/// then the cheapest brand per kg / L, then the rest by competitor volume; the
/// no-brand group is last. Inside a brand SKUs are cheapest per unit first. A non-empty
/// [search] keeps only SKUs whose name, brand or barcode contains it (Arabic spelling
/// variants folded); each brand keeps its full-list roll-up.
List<CompareBrandGroup> compareGroupByBrand(
  List<UnitIndexPeer> peers,
  Map<String, UnitIndexCompetitor> competitors, {
  String search = '',
}) {
  String brandOf(UnitIndexPeer p) {
    final b = (competitors[p.barcode]?.brand ?? '').trim();
    return b.isEmpty ? compareNoBrand : b;
  }

  final byBrand = <String, List<UnitIndexPeer>>{};
  for (final p in peers) {
    byBrand.putIfAbsent(brandOf(p), () => []).add(p);
  }

  final stats = <String, ({double volume, double units, double? price, double? pack, int counted})>{};
  for (final e in byBrand.entries) {
    final counted = e.value.where((p) => p.counted).toList();
    final basis = counted.isNotEmpty ? counted : e.value;
    var weighted = 0.0, priced = 0.0, pack = double.infinity;
    for (final p in basis) {
      if (p.unitPrice > 0 && p.volume > 0) {
        weighted += p.unitPrice * p.volume;
        priced += p.volume;
      }
      if (p.packPrice > 0) pack = math.min(pack, p.packPrice);
    }
    stats[e.key] = (
      volume: e.value.fold(0.0, (a, p) => a + p.volume),
      units: e.value.fold(0.0, (a, p) => a + p.units),
      price: priced > 0 ? weighted / priced : null,
      pack: pack.isFinite ? pack : null,
      counted: counted.length,
    );
  }

  String? cheapestBrand;
  for (final e in stats.entries) {
    if (e.key == compareNoBrand || e.value.price == null || e.value.counted == 0) continue;
    if (cheapestBrand == null || e.value.price! < stats[cheapestBrand]!.price!) cheapestBrand = e.key;
  }

  final groups = <CompareBrandGroup>[];
  for (final e in byBrand.entries) {
    final shown = [
      for (final p in e.value)
        if (compareMatchesSearch(search, '${competitors[p.barcode]?.name ?? ''} ${e.key} ${p.barcode}')) p,
    ];
    if (shown.isEmpty) continue;
    shown.sort((a, b) {
      final r = a.unitPrice.compareTo(b.unitPrice);
      return r != 0 ? r : a.barcode.compareTo(b.barcode);
    });
    final st = stats[e.key]!;
    groups.add(CompareBrandGroup(
      brand: e.key,
      peers: shown,
      volume: st.volume,
      units: st.units,
      weightedPrice: st.price,
      cheapestPack: st.pack,
      leader: e.value.any((p) => p.leader),
      cheapest: e.key == cheapestBrand,
      skuCount: e.value.length,
      countedCount: st.counted,
    ));
  }
  int rank(CompareBrandGroup g) => g.leader ? 0 : (g.cheapest ? 1 : (g.brand == compareNoBrand ? 3 : 2));
  groups.sort((a, b) {
    final r = rank(a).compareTo(rank(b));
    if (r != 0) return r;
    final v = b.volume.compareTo(a.volume);
    return v != 0 ? v : a.brand.compareTo(b.brand);
  });
  return groups;
}

/// Folds Arabic spelling variants for searching.
String compareFold(String q) => q
    .replaceAll(RegExp('[\u064B-\u065F\u0670]'), '')
    .replaceAll('\u0640', '')
    .replaceAll(RegExp('[أإآٱ]'), 'ا')
    .replaceAll('ة', 'ه')
    .replaceAll('ى', 'ي')
    .toLowerCase()
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

const _compareSynonyms = <List<String>>[
  ['دوش', 'شاور', 'استحمام', 'shower'],
  ['سايل', 'ليكويد', 'liquid'],
  ['جل', 'gel'],
  ['صحون', 'اطباق'],
  ['مسحوق', 'بودره', 'powder'],
  ['شامبو', 'shampoo'],
  ['صابون', 'soap'],
];

/// [compareFold] plus hamza-on-yeh/waw and the «ال» article per word; the same folding the
/// server uses for the SKU search.
String _compareSearchFold(String q) => compareFold(q)
    .replaceAll('ئ', 'ي')
    .replaceAll('ؤ', 'و')
    .replaceAll('ء', '')
    .split(' ')
    .where((w) => w.isNotEmpty)
    .map((w) => w.startsWith('ال') && w.length > 4 ? w.substring(2) : w)
    .join(' ');

/// Whether every word of [query] is in [haystack] (name, brand, barcode), also through the
/// synonym groups (دوش/شاور/استحمام …). Mirrors the backend's `MatchesSearch`.
bool compareMatchesSearch(String query, String haystack) {
  final q = _compareSearchFold(query);
  if (q.isEmpty) return true;
  final hay = _compareSearchFold(haystack);
  if (hay.replaceAll(' ', '').contains(q.replaceAll(' ', ''))) return true;
  return q.split(' ').every((w) {
    if (hay.contains(w)) return true;
    for (final g in _compareSynonyms) {
      if (g.contains(w) && g.any(hay.contains)) return true;
    }
    return false;
  });
}

/// Where Adeco's price stands against [ref] (a competitor or a brand average), using
/// the same ±[equalBand] rule as every index in the page. «أرخص» means Adeco is cheaper.
ComparePosition compareGapPosition(double? own, double? ref, double equalBand) {
  if (own == null || ref == null || own <= 0 || ref <= 0) return ComparePosition.none;
  return comparePositionForIndex(own / ref * 100, equalBand);
}

/// Adeco's price difference to [ref] in percent of [ref] (negative = Adeco cheaper).
double? compareGapPct(double? own, double? ref) {
  if (own == null || ref == null || own <= 0 || ref <= 0) return null;
  return (own / ref - 1) * 100;
}

/// «2026-10» → «2026-09» (the previous calendar month).
String comparePreviousMonthKey(String key) {
  final y = int.tryParse(key.substring(0, 4)) ?? 0;
  final m = int.tryParse(key.substring(5)) ?? 0;
  if (y == 0 || m < 1 || m > 12) return '';
  return m == 1 ? '${y - 1}-12' : '$y-${(m - 1).toString().padLeft(2, '0')}';
}

/// Month-on-month price change (percent) of a competitor in [monthKey], or null when
/// either month has no sale (a gap is never read as zero).
double? compareMonthOverMonth(List<UnitIndexCompetitorMonth>? series, String monthKey) {
  if (series == null || monthKey.length != 7) return null;
  final cur = series.where((m) => m.month == monthKey).firstOrNull;
  final prev = series.where((m) => m.month == comparePreviousMonthKey(monthKey)).firstOrNull;
  if (cur == null || prev == null || prev.unitPrice <= 0) return null;
  return (cur.unitPrice / prev.unitPrice - 1) * 100;
}

/// Promo wording found in a product name. These are guesses from the name, not data.
List<String> compareInferPromos(String name) {
  const words = {'عرض': 'عرض', 'شرنك': 'شرنك', 'شنطة': 'شنطة', 'شنطه': 'شنطة', 'خصم': 'خصم'};
  final folded = compareFold(name);
  final out = <String>[];
  words.forEach((k, v) {
    if (folded.contains(compareFold(k)) && !out.contains(v)) out.add(v);
  });
  return out;
}

/// Barcode of the peer in [peers] whose pack size is closest to [ownQty] (log distance).
String? compareClosestSize(Iterable<UnitIndexPeer> peers, Map<String, UnitIndexCompetitor> info, double ownQty) {
  String? best;
  var bestDist = double.infinity;
  for (final p in peers) {
    final q = info[p.barcode]?.qty ?? 0;
    if (q <= 0 || ownQty <= 0) continue;
    final d = (math.log(q / ownQty)).abs();
    if (d < bestDist - 1e-9 || (d - bestDist).abs() <= 1e-9 && best != null && p.barcode.compareTo(best) < 0) {
      best = p.barcode;
      bestDist = d;
    }
  }
  return best;
}

/// Most competitor lines the chart draws at once.
const int compareMaxChartLines = 6;

/// Default chart lines: the closest-size SKU of the leading brand and of the cheapest brand.
List<String> compareDefaultChartLines(
    List<CompareBrandGroup> groups, Map<String, UnitIndexCompetitor> info, double ownQty) {
  final out = <String>[];
  for (final g in groups.where((g) => g.leader || g.cheapest)) {
    final pool = g.peers.where((p) => p.counted);
    final pick = compareClosestSize(pool.isEmpty ? g.peers : pool, info, ownQty);
    if (pick != null && !out.contains(pick)) out.add(pick);
  }
  return out.take(compareMaxChartLines).toList();
}

/// One size band of the price ladder.
class CompareLadderBand {
  final String label;
  final int competitors;
  final double? cheapest;
  final double? weighted;
  final int offers;
  final double? own;

  const CompareLadderBand({
    required this.label,
    required this.competitors,
    required this.cheapest,
    required this.weighted,
    required this.offers,
    required this.own,
  });
}

/// Pack-size bands (kg / L): competitors that are not excluded or outliers, with
/// Adeco's own pack in its band and multipacks / offers counted per band.
List<CompareLadderBand> compareLadder({
  required List<UnitIndexPeer> peers,
  required Map<String, UnitIndexCompetitor> info,
  required double ownQty,
  required double? ownUnitPrice,
}) {
  const edges = [0.0, 0.5, 1.0, 2.0, 4.0, 8.0, double.infinity];
  String label(int i) {
    final lo = edges[i], hi = edges[i + 1];
    if (hi.isInfinite) return 'أكبر من ${compareQtyText(lo)}';
    if (lo == 0) return 'أقل من ${compareQtyText(hi)}';
    return '${compareQtyText(lo)} – ${compareQtyText(hi)}';
  }

  int bandOf(double q) {
    for (var i = 0; i < edges.length - 1; i++) {
      if (q >= edges[i] && q < edges[i + 1]) return i;
    }
    return edges.length - 2;
  }

  final byBand = <int, List<UnitIndexPeer>>{};
  for (final p in peers) {
    if (p.excluded || p.outlier || p.unitPrice <= 0) continue;
    final q = info[p.barcode]?.qty ?? 0;
    if (q <= 0) continue;
    byBand.putIfAbsent(bandOf(q), () => []).add(p);
  }
  final ownBand = ownQty > 0 && ownUnitPrice != null ? bandOf(ownQty) : null;
  final out = <CompareLadderBand>[];
  for (var i = 0; i < edges.length - 1; i++) {
    final list = byBand[i] ?? const <UnitIndexPeer>[];
    if (list.isEmpty && ownBand != i) continue;
    var w = 0.0, v = 0.0, cheapest = double.infinity;
    for (final p in list) {
      cheapest = math.min(cheapest, p.unitPrice);
      if (p.volume > 0) {
        w += p.unitPrice * p.volume;
        v += p.volume;
      }
    }
    out.add(CompareLadderBand(
      label: label(i),
      competitors: list.length,
      cheapest: cheapest.isFinite ? cheapest : null,
      weighted: v > 0 ? w / v : null,
      offers: list
          .where((p) => (info[p.barcode]?.kind ?? 'single') != 'single' && (info[p.barcode]?.kind ?? '') != '')
          .length,
      own: ownBand == i ? ownUnitPrice : null,
    ));
  }
  return out;
}
