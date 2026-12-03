import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tashil_web/core/data/app_cache.dart';
import 'package:tashil_web/core/data/result.dart';
import 'package:tashil_web/core/network/api_client.dart';
import 'package:tashil_web/features/store_benchmark/data/store_benchmark_repository.dart';

Map<String, dynamic> _envelope() => {
      'stores': [
        {
          'store_id': 's1',
          'store_name': 'فرع 1',
          'retailer_chain': 'beet-elgomla',
          'retailer_chain_name': 'بيت الجملة',
          'region': 'شرق الإسكندرية',
          'tier': 'Tier A',
          'total_revenue': 1200000,
          'total_units': 280,
          'velocity_units_per_day': 10,
          'rank': 1,
          'monthly_avg_revenue': 600000,
          'months_with_data': 2,
          'first_month': '2026-02',
          'days_covered': 28,
        }
      ],
      'unallocated': {
        'total_revenue': 900,
        'total_units': 3,
        'items': [
          {
            'store_id': 'bet_unallocated',
            'store_name': 'غير موزع على فرع',
            'retailer_chain': 'beet-elgomla',
            'region': '',
            'tier': '',
            'total_revenue': 900,
            'total_units': 3,
            'velocity_units_per_day': 0.1,
            'rank': 0,
          }
        ],
      },
      'period': {
        'year': 2026,
        'month': 0,
        'months': ['2026-01', '2026-02'],
        'available_years': [2025, 2026],
        'available_months': [1, 2],
      },
      'total': 1,
      'chains': [
        {'key': 'beet-elgomla', 'display_name': 'بيت الجملة'}
      ],
      'tiers': [
        {'tier': 'Tier A', 'stores': 1, 'total_revenue': 1200000},
        {'tier': 'Tier B', 'stores': 0, 'total_revenue': 0},
        {'tier': 'Tier C', 'stores': 0, 'total_revenue': 0},
      ],
      'tier_rule': {'basis': 'monthly_average_revenue', 'describe_ar': 'الفئة حسب متوسط المبيعات الشهري'},
    };

void main() {
  setUp(AppCache.clear);

  MockClient server(List<Uri> log, {bool fail = false, Object? body, int status = 200}) =>
      MockClient((req) async {
        log.add(req.url);
        if (fail) throw http.ClientException('down');
        return http.Response.bytes(utf8.encode(jsonEncode(body ?? _envelope())), status,
            headers: {'content-type': 'application/json'});
      });

  test('parses the envelope: stores, unallocated, period, chains, tiers, rule', () async {
    await http.runWithClient(() async {
      final repo = StoreBenchmarkRepository(ApiClient(tenantId: 'tenant-adeco', allowMockFallback: false));
      final res = (await repo.loadMatrix(latestYear: true)).valueOrNull!;
      expect(res.stores, hasLength(1));
      expect(res.stores.first.monthlyAvgRevenue, 600000);
      expect(res.stores.first.daysCovered, 28);
      expect(res.stores.first.monthsWithData, 2);
      expect(res.stores.first.firstMonth, '2026-02');
      expect(res.stores.first.retailerChainName, 'بيت الجملة');
      expect(res.unallocated.totalRevenue, 900);
      expect(res.unallocated.items.single.storeId, 'bet_unallocated');
      expect(res.period.year, 2026);
      expect(res.period.availableYears, [2025, 2026]);
      expect(res.period.availableMonths, [1, 2]);
      expect(res.total, 1);
      expect(res.chains.single.key, 'beet-elgomla');
      expect(res.tiers.map((t) => t.stores), [1, 0, 0]);
      expect(res.tierRuleAr, contains('متوسط'));
    }, () => server([]));
  });

  test('still accepts a legacy bare list and keeps unallocated rows out', () async {
    await http.runWithClient(() async {
      final repo = StoreBenchmarkRepository(ApiClient(tenantId: 'tenant-adeco', allowMockFallback: false));
      final res = (await repo.loadMatrix(year: 2026)).valueOrNull!;
      expect(res.stores.map((s) => s.storeId), ['s1']);
      expect(res.unallocated.totalRevenue, 50);
      expect(res.tiers.first.stores, 1);
    }, () => server([], body: [
          {'store_id': 's1', 'store_name': 'فرع 1', 'tier': 'Tier A', 'total_revenue': 100},
          {'store_id': 'fat_unallocated', 'store_name': 'غير موزع علي فرع', 'tier': 'Tier C', 'total_revenue': 50},
        ]));
  });

  test('caches per filter combo; forceRefresh refetches; latest year is sent as year=latest', () async {
    final log = <Uri>[];
    await http.runWithClient(() async {
      final repo = StoreBenchmarkRepository(ApiClient(tenantId: 'tenant-adeco', allowMockFallback: false));
      await repo.loadMatrix(latestYear: true);
      expect(log.single.queryParameters['year'], 'latest');
      await repo.loadMatrix(latestYear: true);
      expect(log, hasLength(1));
      await repo.loadMatrix(year: 2026);
      expect(log, hasLength(2));
      expect(log.last.queryParameters['year'], '2026');
      await repo.loadMatrix(year: 2026, tier: 'Tier A');
      expect(log, hasLength(3));
      expect(log.last.queryParameters['tier'], 'Tier A');
      await repo.loadMatrix(year: 2026, forceRefresh: true);
      expect(log, hasLength(4));
      await repo.loadMatrix();
      expect(log.last.queryParameters.containsKey('year'), isFalse, reason: 'no year = all years');
    }, () => server(log));
  });

  test('network failure yields Failure (no stuck spinner, no mock data)', () async {
    await http.runWithClient(() async {
      // Mock fallback allowed on purpose: the Store Matrix page never shows mock rows.
      final repo = StoreBenchmarkRepository(ApiClient(tenantId: 'tenant-adeco', allowMockFallback: true));
      final r = await repo.loadMatrix(year: 2026);
      expect(r.isFailure, isTrue);
    }, () => server([], fail: true));
  });

  test('HTTP 400 surfaces the backend validation message', () async {
    await http.runWithClient(() async {
      final repo = StoreBenchmarkRepository(ApiClient(tenantId: 'tenant-adeco', allowMockFallback: false));
      final r = await repo.loadMatrix(month: 13);
      expect(r, isA<Failure<StoreMatrixResponse>>());
      expect(r.errorOrNull.toString(), contains('الشهر غير صحيح'));
    }, () => server([], body: {'error': 'الشهر غير صحيح'}, status: 400));
  });

  test('legacy list keeps unallocated buckets after ranked stores and matches chain keys canonically', () async {
    await http.runWithClient(() async {
      final api = ApiClient(tenantId: 'tenant-adeco', allowMockFallback: true);
      final rows = await api.getStoreBenchmarkMatrix(chain: 'beet_elgomla');
      expect(rows.map((s) => s.storeId), ['s1', 'bet_unallocated']);
      expect(rows.last.rank, 2);
      expect(rows.fold<double>(0, (a, s) => a + s.totalRevenue), 1200900);
    }, () => server([]));
  });

  test('legacy list does not invent mock rows when a chain has no data', () async {
    await http.runWithClient(() async {
      final api = ApiClient(tenantId: 'tenant-adeco', allowMockFallback: true);
      final rows = await api.getStoreBenchmarkMatrix(chain: 'fathalla', year: 2026);
      expect(rows, isEmpty);
    }, () => server([], body: {'stores': [], 'total': 0}));
  });
}
