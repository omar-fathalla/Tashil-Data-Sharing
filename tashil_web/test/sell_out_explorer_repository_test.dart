import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tashil_web/core/data/app_cache.dart';
import 'package:tashil_web/core/network/api_client.dart';
import 'package:tashil_web/features/sell_out_analytics/data/sell_out_explorer_repository.dart';

void main() {
  setUp(AppCache.clear);

  MockClient server(List<Uri> log, {bool fail = false}) => MockClient((req) async {
        log.add(req.url);
        if (fail) throw http.ClientException('down');
        final body = req.url.path.contains('store') ? <Object>[] : {'records': [], 'total_count': 0};
        return http.Response.bytes(utf8.encode(jsonEncode(body)), 200, headers: {'content-type': 'application/json'});
      });

  ApiClient api() => ApiClient(tenantId: 'tenant-zz-empty', allowMockFallback: false);

  test('caches per filter combo; invalidateAll and forceRefresh refetch', () async {
    final log = <Uri>[];
    await http.runWithClient(() async {
      final repo = SellOutExplorerRepository(api());
      const q = SellOutExplorerQuery(year: 2026, matrixYear: 2026, compYear: 2025);
      final r = await repo.load(q);
      expect(r.isSuccess, isTrue, reason: '${r.errorOrNull}');
      final n = log.length;
      expect(n, greaterThan(0));
      await repo.load(q);
      expect(log.length, n, reason: 'same combo served from cache');
      await repo.load(const SellOutExplorerQuery(year: 2026, month: 3, matrixYear: 2026, compYear: 2025));
      expect(log.length, greaterThan(n), reason: 'different combo');
      final afterMonth = log.length;
      await repo.load(const SellOutExplorerQuery(
        year: 2026,
        matrixYear: 2026,
        compYear: 2025,
        matrixBrand: 'ديفا (Diva)',
      ));
      expect(log.length, greaterThan(afterMonth), reason: 'brand must be part of cache key');
      expect(
        log.where((u) => u.queryParameters['brand'] == 'ديفا (Diva)').isNotEmpty,
        isTrue,
        reason: 'store-matrix requests must send brand',
      );
      final m = log.length;
      repo.invalidateAll();
      await repo.load(q);
      expect(log.length, greaterThan(m));
      final o = log.length;
      await repo.load(q, forceRefresh: true);
      expect(log.length, greaterThan(o));
    }, () => server(log));
  });

  test('selectedYearMonths comes from the current-year matrix period (no extra request)', () async {
    final log = <Uri>[];
    final client = MockClient((req) async {
      log.add(req.url);
      final p = req.url.path;
      final q = req.url.queryParameters;
      Object body = {'records': [], 'total_count': 0};
      if (p.endsWith('/store-matrix/matched-months')) {
        body = {'year': 2026, 'comp_year': 2025, 'months': [1, 2, 3, 4]};
      } else if (p.endsWith('/store-matrix')) {
        body = {
          'stores': <Object>[],
          'period': {
            'year': int.parse(q['year'] ?? '0'),
            'months': [
              for (var m = 1; m <= 11; m++) '${q['year']}-${m.toString().padLeft(2, '0')}',
            ],
          },
        };
      } else if (p.contains('store')) {
        body = <Object>[];
      }
      return http.Response.bytes(utf8.encode(jsonEncode(body)), 200, headers: {'content-type': 'application/json'});
    });
    await http.runWithClient(() async {
      final repo = SellOutExplorerRepository(api());
      final r = await repo.load(const SellOutExplorerQuery(year: 2026, matrixYear: 2026, compYear: 2025));
      final data = r.valueOrNull!;
      expect(data.matchedMonths, [1, 2, 3, 4]);
      expect(data.selectedYearMonths, [for (var m = 1; m <= 11; m++) m]);
      expect(log.where((u) => u.path.endsWith('/store-matrix/matched-months')), hasLength(1));

      // A pinned month has no like-for-like window and no month count.
      final pinned = await repo.load(const SellOutExplorerQuery(year: 2026, month: 3, matrixYear: 2026, compYear: 2025));
      expect(pinned.valueOrNull!.matchedMonths, isEmpty);
      expect(pinned.valueOrNull!.selectedYearMonths, isEmpty);
    }, () => client);
  });

  test('monthsOfYearFromPeriod keeps only the year\'s valid months, sorted', () {
    expect(monthsOfYearFromPeriod(['2026-03', '2025-12', '2026-01', '2026-03', '2026-13', 'x'], 2026), [1, 3]);
    expect(monthsOfYearFromPeriod(const [], 2026), isEmpty);
  });

  test('network failure yields Failure', () async {
    await http.runWithClient(() async {
      final r = await SellOutExplorerRepository(api())
          .load(const SellOutExplorerQuery(year: 2026, matrixYear: 2026, compYear: 2025));
      expect(r.isFailure, isTrue);
    }, () => server([], fail: true));
  });
}
