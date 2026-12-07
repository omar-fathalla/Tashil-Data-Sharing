// Compare unit-price index: JSON parsing, query params, formatting, CSV, sort and the
// ApiClient calls (URL, params, Arabic server errors, pin/exclude/override bodies).
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tashil_web/core/data/app_cache.dart';
import 'package:tashil_web/core/data/result.dart';
import 'package:tashil_web/core/network/api_client.dart';
import 'package:tashil_web/features/competitor_comparison/data/unit_index_repository.dart';
import 'package:tashil_web/features/competitor_comparison/domain/unit_index_models.dart';
import 'package:tashil_web/features/competitor_comparison/presentation/screens/competitor_comparison_screen.dart';
import 'package:tashil_web/features/competitor_comparison/presentation/widgets/compare_index_tables.dart';
import 'package:tashil_web/features/competitor_comparison/presentation/widgets/compare_quality_panel.dart';
import 'package:tashil_web/features/competitor_comparison/domain/compare_panel_logic.dart';

import 'support/compare_unit_index_fixture.dart';

http.Response _json(Object body, [int status = 200]) => http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

void main() {
  setUp(AppCache.clear);

  group('UnitIndexReport.fromJson', () {
    test('parses scope, options, rules, KPIs, categories, offers and quality', () {
      final r = UnitIndexReport.fromJson(compareReportJson());
      expect(r.scope.chain, 'fathalla');
      expect(r.scope.isDefault, isTrue);
      expect(r.scope.periodLabel, 'أكتوبر 2026');
      expect(r.options.monthsOf(2026), [8, 9, 10, 11]);
      expect(r.options.stores.first.id, 'fat_rehab_city');
      expect(r.rules.vatLabel, 'شامل الضريبة');
      expect(r.rules.bandMin, 0.5);
      expect(r.rules.bandMax, 2);
      final k = r.result.kpis;
      expect(k.index, 94.9);
      expect(k.indexDelta, -1.2);
      expect(k.matched, 3);
      expect(k.volumeShare, 23.6);
      expect(r.result.categories, hasLength(2));
      final feba = r.result.categories.first.skus.first;
      expect(feba.unitPrice, 42.82);
      expect(feba.position, ComparePosition.cheaper);
      expect(feba.matched, isTrue);
      expect(feba.peers, isEmpty, reason: 'peers are only in the SKU detail');
      final gift = r.result.categories.first.skus.last;
      expect(gift.matched, isFalse);
      expect(gift.unitPrice, isNull);
      expect(r.result.offers.first.inIndex, isTrue);
      expect(r.result.offers.last.kind, 'bundle');
      expect(r.result.quality.exclusions.priceMismatch, 15);
      expect(r.result.quality.ownIssues.single.barcode, '113');
      expect(r.isEmpty, isFalse);
    });

    test('empty / missing fields fall back to safe defaults', () {
      final r = UnitIndexReport.fromJson(const {});
      expect(r.isEmpty, isTrue);
      expect(r.result.categories, isEmpty);
      expect(r.rules.lowCoverageN, 3);
      expect(r.rules.vatLabel, 'شامل الضريبة');
      expect(r.scope.periodLabel, '');
    });

    test('detail parses candidates, trend, branches and competitors', () {
      final d = UnitIndexDetail.fromJson(compareDetailJson(pinned: true));
      expect(d.sku.barcode, '111');
      expect(d.candidates, hasLength(2));
      expect(d.candidates.first.pinned, isTrue);
      expect(d.candidates.last.outOfBand, isTrue);
      expect(d.candidates.last.counted, isFalse);
      expect(d.trend.last.index, 94.9);
      expect(d.branches.single.storeName, 'مدينة الرحاب');
      expect(d.competitors['901']!.brand, 'بريل');
    });
  });

  group('UnitIndexQuery.params', () {
    test('defaults send nothing so the server picks chain and the latest complete month', () {
      expect(const UnitIndexQuery().params, isEmpty);
    });

    test('a year always carries its month; 0 = «كل الشهور»', () {
      expect(const UnitIndexQuery(year: 2026, month: 10).params, {'year': '2026', 'month': '10'});
      expect(const UnitIndexQuery(year: 2026, month: 0).params, {'year': '2026', 'month': '0'});
      expect(const UnitIndexQuery(year: 2026).params, {'year': '2026', 'month': '0'});
    });

    test('branch_only is off by default; search is trimmed', () {
      expect(
        const UnitIndexQuery(chain: 'fathalla', store: 'fat_rehab_city', search: '  فيبا ').params,
        {'chain': 'fathalla', 'store': 'fat_rehab_city', 'search': 'فيبا'},
      );
    });

    test('the scope reads the chain-level competitor note', () {
      final s = UnitIndexScope.fromJson({
        'store': 'fat_rehab_city',
        'competitor_chain_only': true,
        'competitor_note_ar': compareCompetitorChainOnlyNote,
      });
      expect(s.competitorChainOnly, isTrue);
      expect(s.competitorNoteAr, 'بيانات المنافسين متاحة على مستوى السلسلة فقط');
      expect(UnitIndexScope.fromJson(const {}).competitorChainOnly, isFalse);
    });

    test('the scope reads the branch-level capability and branch_only', () {
      final s = UnitIndexScope.fromJson({
        'store': 'fat_rehab_city',
        'competitor_branch_level': true,
        'branch_only': true,
        'competitor_chain_only': false,
      });
      expect(s.competitorBranchLevel, isTrue);
      expect(s.branchOnly, isTrue);
      expect(s.competitorChainOnly, isFalse);
      final legacy = UnitIndexScope.fromJson(const {});
      expect(legacy.competitorBranchLevel, isFalse);
      expect(legacy.branchOnly, isFalse);
    });

    test('branch_only is sent only with a selected branch', () {
      expect(
        const UnitIndexQuery(chain: 'fathalla', store: 'fat_rehab_city', branchOnly: true).params,
        {'chain': 'fathalla', 'store': 'fat_rehab_city', 'branch_only': 'true'},
      );
      expect(const UnitIndexQuery(chain: 'fathalla', branchOnly: true).params, {'chain': 'fathalla'});
      expect(const UnitIndexQuery(store: 'a', branchOnly: true).parts, isNot(const UnitIndexQuery(store: 'a').parts));
    });

    test('store options and branch coverage read the per-branch competitor counts', () {
      final o = UnitIndexOptions.fromJson({
        'stores': [
          {'id': 'fat_a', 'name': 'فرع مثال', 'own_skus': 5, 'competitor_skus': 7},
          {'id': 'fat_b', 'name': 'فرع مثال 2', 'own_skus': 2},
        ],
      });
      expect(o.stores.first.competitorSkus, 7);
      expect(o.stores.last.competitorSkus, 0);
      final b = UnitIndexBranchCoverage.fromJson({'store_id': 'fat_a', 'own_skus': 5, 'competitor_skus': 7, 'competitor_revenue': 120});
      expect(b.competitorSkus, 7);
      expect(b.competitorRevenue, 120);
    });

    test('cache parts differ per scope', () {
      expect(const UnitIndexQuery(store: 'a').parts, isNot(const UnitIndexQuery(store: 'b').parts));
      expect(const UnitIndexQuery(year: 2026, month: 0).parts, isNot(const UnitIndexQuery().parts));
    });
  });

  group('formatting', () {
    test('unit price, index, delta, units and positions', () {
      expect(compareUnitPriceText(42.82, 'kg'), '42.82 ج.م/كجم');
      expect(compareUnitPriceText(5, 'L'), '5.00 ج.م/لتر');
      expect(compareUnitPriceText(null, 'kg'), '—');
      expect(compareIndexText(94.94), '94.9');
      expect(compareDeltaText(-1.2), '\u22121.2');
      expect(compareDeltaText(0.4), '+0.4');
      expect(compareUnitLabel('wash'), 'غسلة');
      expect(compareUnitLabel('pc'), 'قطعة');
      expect(compareMonthKeyLabel('2026-09'), 'سبتمبر 2026');
      expect(comparePositionForIndex(98.4, 1.5), ComparePosition.cheaper);
      expect(comparePositionForIndex(98.5, 1.5), ComparePosition.equal);
      expect(comparePositionForIndex(101.5, 1.5), ComparePosition.equal);
      expect(comparePositionForIndex(101.6, 1.5), ComparePosition.dearer);
      expect(comparePositionForIndex(null, 1.5), ComparePosition.none);
    });

    test('pack override size label and validation mirror the server', () {
      const o = SkuPackOverride(barcode: '1', qty: 3, unit: 'kg', multiplier: 2);
      expect(o.sizeLabel, '2 × 3 كجم');
      expect(validatePackOverride(qty: 4, unit: 'kg', multiplier: 1, note: ''), isNull);
      expect(validatePackOverride(qty: 31, unit: 'kg', multiplier: 1, note: ''), isNotNull);
      expect(validatePackOverride(qty: 120, unit: 'wash', multiplier: 1, note: ''), isNull);
      expect(validatePackOverride(qty: 0, unit: 'L', multiplier: 1, note: ''), isNotNull);
      expect(validatePackOverride(qty: 1, unit: 'L', multiplier: 49, note: ''), isNotNull);
      expect(validatePackOverride(qty: 1, unit: 'g', multiplier: 1, note: ''), isNotNull);
    });
  });

  test('CSV rows: one per Adeco SKU with prices per unit and the reference source', () {
    final rows = buildCompareCsvRows(UnitIndexReport.fromJson(compareReportJson()));
    expect(rows, hasLength(4));
    expect(rows.first.length, 18);
    expect(rows.first[1], '111');
    expect(rows.first[8], '42.82');
    expect(rows.first[11], '94.9');
    expect(rows.first[14], 'أرخص');
    expect(rows.first[16], 'الفرع');
    expect(rows[2][14], '', reason: 'unmatched SKUs have no position');
    expect(rows[2][17], 'الحجم مش واضح');
  });

  test('sorting keeps revenue order by default and sorts by any column', () {
    final skus = UnitIndexReport.fromJson(compareReportJson()).result.categories.first.skus;
    expect(compareSortSkus(skus, null, false).map((s) => s.barcode), ['111', '112', '113']);
    final byIndex = compareSortSkus(skus, CompareColumn.indexValue.index, false);
    expect(byIndex.map((s) => s.barcode), ['112', '111', '113']);
    final byName = compareSortSkus(skus, CompareColumn.name.index, true);
    expect(byName.first.name, 'فيبا جل 4 كجم');
  });

  test('candidates: counted first by volume, out-of-band, outliers and excluded last', () {
    const peers = [
      UnitIndexPeer(barcode: 'x', excluded: true, volume: 999),
      UnitIndexPeer(barcode: 'o', outlier: true, volume: 500),
      UnitIndexPeer(barcode: 'b', outOfBand: true, volume: 800),
      UnitIndexPeer(barcode: 'p', outOfBand: true, pinned: true, volume: 10),
      UnitIndexPeer(barcode: 'a', volume: 100),
    ];
    expect(compareOrderCandidates(peers).map((p) => p.barcode), ['a', 'p', 'b', 'o', 'x']);
  });

  group('ApiClient', () {
    test('getCompetitiveUnitIndex calls the endpoint with the query params', () async {
      Uri? seen;
      await http.runWithClient(() async {
        final api = ApiClient(tenantId: 'tenant-adeco', allowMockFallback: false);
        final r = await api.getCompetitiveUnitIndex(
            const UnitIndexQuery(chain: 'fathalla', store: 'fat_rehab_city', year: 2026, month: 10).params);
        expect(r.result.kpis.index, 94.9);
      }, () => MockClient((req) async {
            seen = req.url;
            return _json(compareReportJson());
          }));
      expect(seen!.path, '/api/v1/analytics/competitive-unit-index');
      expect(seen!.queryParameters, {'chain': 'fathalla', 'store': 'fat_rehab_city', 'year': '2026', 'month': '10'});
    });

    test('server errors surface the Arabic message through the repository', () async {
      await http.runWithClient(() async {
        final api = ApiClient(tenantId: 'tenant-adeco', allowMockFallback: false);
        final repo = ApiUnitIndexRepository(api);
        final r = await repo.load(const UnitIndexQuery(store: 'nope'));
        expect(r.isFailure, isTrue);
        expect(r.errorOrNull!.message, 'الفرع غير موجود في السلسلة المختارة');
        expect(r.errorOrNull!.kind, AppErrorKind.validation);
        final d = await repo.loadSku(const UnitIndexQuery(), '000');
        expect(d.errorOrNull!.kind, AppErrorKind.validation);
      }, () => MockClient((req) async => _json({'error': 'الفرع غير موجود في السلسلة المختارة'}, 400)));
    });

    test('SKU detail hits /sku/{barcode}', () async {
      Uri? seen;
      await http.runWithClient(() async {
        final api = ApiClient(tenantId: 'tenant-adeco', allowMockFallback: false);
        final d = await api.getCompetitiveUnitIndexSku('6223 1', const UnitIndexQuery(year: 2026, month: 0).params);
        expect(d.candidates, hasLength(2));
      }, () => MockClient((req) async {
            seen = req.url;
            return _json(compareDetailJson());
          }));
      expect(seen!.path, '/api/v1/analytics/competitive-unit-index/sku/6223%201');
      expect(seen!.queryParameters['month'], '0');
    });

    test('pin / exclude post the kind; clearing deletes the matching mapping', () async {
      final requests = <http.Request>[];
      await http.runWithClient(() async {
        final api = ApiClient(tenantId: 'tenant-adeco', allowMockFallback: false);
        final repo = ApiUnitIndexRepository(api);
        expect((await repo.setCompetitorChoice(
                chain: 'fathalla', ownBarcode: '111', competitorBarcode: '901', kind: 'exclude'))
            .isSuccess, isTrue);
        expect((await repo.setCompetitorChoice(chain: 'fathalla', ownBarcode: '111', competitorBarcode: '901', kind: null))
            .isSuccess, isTrue);
      }, () => MockClient((req) async {
            requests.add(req);
            if (req.method == 'GET') {
              return _json({
                'mappings': [
                  {'id': 'cmap_a', 'own_barcode': '111', 'competitor_barcode': '901', 'retailer_chain': 'fathalla', 'kind': 'exclude'},
                  {'id': 'cmap_b', 'own_barcode': '111', 'competitor_barcode': '999', 'retailer_chain': 'fathalla'},
                ],
              });
            }
            return _json({'ok': true});
          }));
      expect(requests[0].method, 'POST');
      expect(requests[0].url.path, '/api/v1/competitors/mappings');
      final body = jsonDecode(requests[0].body) as Map<String, dynamic>;
      expect(body['kind'], 'exclude');
      expect(body['retailer_chain'], 'fathalla');
      expect(requests[1].method, 'GET');
      expect(requests[1].url.queryParameters, {'chain': 'fathalla', 'own_barcode': '111'});
      expect(requests.where((r) => r.method == 'DELETE').map((r) => r.url.path), ['/api/v1/competitors/mappings/cmap_a']);
    });

    test('pack overrides: list, save body and delete', () async {
      final requests = <http.Request>[];
      await http.runWithClient(() async {
        final api = ApiClient(tenantId: 'tenant-adeco', allowMockFallback: false);
        final list = await api.listSkuPackOverrides();
        expect(list.single.sizeLabel, '4 كجم');
        final saved = await api.saveSkuPackOverride(
            const SkuPackOverride(barcode: '113', qty: 0.5, unit: 'L', multiplier: 12, kind: 'multipack', note: 'كرتونة'));
        expect(saved.id, 'spo_1');
        await api.deleteSkuPackOverride('spo_1');
      }, () => MockClient((req) async {
            requests.add(req);
            if (req.method == 'GET') {
              return _json({
                'overrides': [
                  {'id': 'spo_0', 'barcode': '1', 'qty': 4, 'unit': 'kg', 'multiplier': 1},
                ],
              });
            }
            if (req.method == 'POST') {
              return _json({
                'override': {'id': 'spo_1', 'barcode': '113', 'qty': 0.5, 'unit': 'L', 'multiplier': 12},
              });
            }
            return _json({'deleted': 'spo_1'});
          }));
      final body = jsonDecode(requests[1].body) as Map<String, dynamic>;
      expect(body, {
        'barcode': '113',
        'sku_name': '',
        'qty': 0.5,
        'unit': 'L',
        'multiplier': 12,
        'kind': 'multipack',
        'note': 'كرتونة',
      });
      expect(requests[2].url.path, '/api/v1/competitors/pack-overrides/spo_1');
    });
  });
}
