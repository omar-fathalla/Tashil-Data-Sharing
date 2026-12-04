// Pure logic behind the inline SKU panel: brand roll-ups, gap bands, month-on-month,
// closest-size defaults, size-band ladder and inferred promo words.
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/features/competitor_comparison/domain/compare_panel_logic.dart';
import 'package:tashil_web/features/competitor_comparison/domain/unit_index_models.dart';

UnitIndexPeer _peer(String bc, double price, double volume,
        {bool leader = false, bool outOfBand = false, bool excluded = false, bool outlier = false, double pack = 0}) =>
    UnitIndexPeer.fromJson({
      'barcode': bc,
      'unit_price': price,
      'pack_price': pack == 0 ? price : pack,
      'units': volume,
      'volume': volume,
      'leader': leader,
      if (outOfBand) 'out_of_band': true,
      if (excluded) 'excluded': true,
      if (outlier) 'outlier': true,
    });

UnitIndexCompetitor _info(String name, String brand, double qty) => UnitIndexCompetitor.fromJson(
    {'barcode': name, 'name': name, 'brand': brand, 'size': '$qty', 'qty': qty, 'unit': 'L'});

void main() {
  final info = {
    'a1': _info('a1', 'ألف', 1),
    'a2': _info('a2', 'ألف', 4),
    'b1': _info('b1', 'باء', 1),
    'c1': _info('c1', 'جيم', 2),
    'x1': _info('x1', '', 1),
  };
  final peers = [
    _peer('a1', 60, 10, leader: true),
    _peer('a2', 50, 5, leader: true),
    _peer('b1', 30, 100),
    _peer('c1', 20, 20, outOfBand: true),
    _peer('x1', 10, 1),
  ];

  test('groups by brand: leader first, then the cheapest brand, then volume; no-brand last', () {
    final g = compareGroupByBrand(peers, info);
    expect(g.map((e) => e.brand), ['ألف', 'باء', 'جيم', compareNoBrand]);
    expect(g.first.leader, isTrue);
    expect(g[1].cheapest, isTrue, reason: 'جيم is cheaper but none of its SKUs is in the comparison');
    expect(g.first.peers.map((p) => p.barcode), ['a2', 'a1'], reason: 'cheapest SKU first inside a brand');
  });

  test('brand roll-up is volume weighted over the SKUs in the comparison and keeps the cheapest pack', () {
    final a = compareGroupByBrand(peers, info).first;
    expect(a.skuCount, 2);
    expect(a.weightedPrice, closeTo((60 * 10 + 50 * 5) / 15, 1e-9));
    expect(a.cheapestPack, 50);
    final c = compareGroupByBrand(peers, info).firstWhere((e) => e.brand == 'جيم');
    expect(c.weightedPrice, 20, reason: 'with nothing in the comparison, all SKUs are the basis');
  });

  test('compareMatchesSearch folds Arabic spelling and understands synonyms', () {
    const shower = 'ديفا سائل الاستحمام 1 لتر Diva Shower Gel 6221234567890';
    expect(compareMatchesSearch('دوش', shower), isTrue);
    expect(compareMatchesSearch('شاور', shower), isTrue);
    expect(compareMatchesSearch('الدوش', shower), isTrue);
    expect(compareMatchesSearch('اســتحمام', shower), isTrue);
    expect(compareMatchesSearch('ديفا 1 لتر', shower), isTrue);
    expect(compareMatchesSearch('6221234', shower), isTrue);
    expect(compareMatchesSearch('أطباق', 'صابون سائل اطباق'), isTrue);
    expect(compareMatchesSearch('ليموني', 'ليمونى'), isTrue);
    expect(compareMatchesSearch('دوش فيبا', shower), isFalse);
    expect(compareMatchesSearch('جل', 'مسحوق غسيل'), isFalse);
    expect(compareMatchesSearch('', shower), isTrue);
  });

  test('search keeps matching SKUs but each brand keeps its full roll-up', () {
    final g = compareGroupByBrand(peers, info, search: 'a2');
    expect(g, hasLength(1));
    expect(g.single.peers.map((p) => p.barcode), ['a2']);
    expect(g.single.skuCount, 2);
  });

  test('gap position uses the ±1.5% band and never reads a missing price as zero', () {
    expect(compareGapPosition(100, 100, 1.5), ComparePosition.equal);
    expect(compareGapPosition(101, 100, 1.5), ComparePosition.equal);
    expect(compareGapPosition(103, 100, 1.5), ComparePosition.dearer);
    expect(compareGapPosition(90, 100, 1.5), ComparePosition.cheaper);
    expect(compareGapPosition(null, 100, 1.5), ComparePosition.none);
    expect(compareGapPosition(100, 0, 1.5), ComparePosition.none);
    expect(compareGapPct(110, 100), closeTo(10, 1e-9));
    expect(compareGapPct(90, 100), closeTo(-10, 1e-9));
  });

  test('month-on-month change needs both months to have a sale', () {
    final series = [
      const UnitIndexCompetitorMonth(month: '2026-09', unitPrice: 20, units: 1),
      const UnitIndexCompetitorMonth(month: '2026-10', unitPrice: 22, units: 1),
      const UnitIndexCompetitorMonth(month: '2026-12', unitPrice: 30, units: 1),
    ];
    expect(compareMonthOverMonth(series, '2026-10'), closeTo(10, 1e-9));
    expect(compareMonthOverMonth(series, '2026-11'), isNull);
    expect(compareMonthOverMonth(series, '2026-12'), isNull, reason: 'November has no sale: a gap, not zero');
    expect(compareMonthOverMonth(series, ''), isNull, reason: '«كل الشهور» has no previous month');
    expect(comparePreviousMonthKey('2026-01'), '2025-12');
  });

  test('closest size and the default chart lines (leader + cheapest brand)', () {
    expect(compareClosestSize(peers, info, 1), 'a1'.compareTo('b1') < 0 ? 'a1' : 'b1', reason: 'ties break by barcode');
    expect(compareClosestSize(peers, info, 3.5), 'a2');
    final groups = compareGroupByBrand(peers, info);
    expect(compareDefaultChartLines(groups, info, 1), ['a1', 'b1']);
    expect(compareDefaultChartLines(groups, info, 4), ['a2', 'b1']);
  });

  test('size-band ladder skips excluded and outlier peers, marks Adeco\'s band and counts offers', () {
    final withKinds = {
      ...info,
      'p1': UnitIndexCompetitor.fromJson(
          {'barcode': 'p1', 'name': 'p1', 'brand': 'دال', 'qty': 1.0, 'unit': 'L', 'kind': 'multipack'}),
    };
    final bands = compareLadder(
      peers: [..._peers(), _peer('p1', 12, 5), _peer('o1', 1, 5, excluded: true), _peer('o2', 99, 5, outlier: true)],
      info: {...withKinds, 'o1': _info('o1', 'هاء', 1), 'o2': _info('o2', 'واو', 1)},
      ownQty: 1,
      ownUnitPrice: 40,
    );
    final own = bands.singleWhere((b) => b.own != null);
    expect(own.label, '1 – 2');
    expect(own.competitors, 3, reason: 'b1, x1 and p1 (1 L); the excluded and the outlier are out');
    expect(own.cheapest, 10);
    expect(own.offers, 1);
  });

  test('promo words are inferred from the name, spelling folded', () {
    expect(compareInferPromos('ديتول 3 لتر شنطه + شرنك'), ['شرنك', 'شنطة']);
    expect(compareInferPromos('جل عرض خاص خصم 10%'), ['عرض', 'خصم']);
    expect(compareInferPromos('ريفولي جل 1 لتر'), isEmpty);
  });
}

List<UnitIndexPeer> _peers() => [
      _peer('b1', 30, 100),
      _peer('x1', 10, 1),
    ];
