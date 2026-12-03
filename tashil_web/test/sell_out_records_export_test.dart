import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tashil_web/core/network/api_client.dart';

void main() {
  test('exportSellOutRecordsCsv downloads every filtered row from the server',
      () async {
    Uri? seen;
    await http.runWithClient(() async {
      final api = ApiClient(tenantId: 'tenant-adeco', allowMockFallback: false);
      final export = await api.exportSellOutRecordsCsv(
          chain: 'fathalla', category: 'عناية', year: 2026, month: 3);
      expect(seen!.path, '/api/v1/analytics/records/export');
      expect(seen!.queryParameters['chain'], 'fathalla');
      expect(seen!.queryParameters['category'], 'عناية');
      expect(seen!.queryParameters['start_date'], '2026-03-01');
      expect(seen!.queryParameters['end_date'], '2026-03-31');
      expect(seen!.queryParameters.containsKey('limit'), isFalse);
      expect(export.filename, 'sell_out_2026-03-01_2026-03-31.csv');
      expect(export.rowCount, 1200);
      expect(export.csv, startsWith('\uFEFF'));
      expect(export.csv, contains('صنف'));
    }, () => MockClient((req) async {
          seen = req.url;
          return http.Response.bytes(
            utf8.encode('\uFEFFالتاريخ,الصنف\n2026-03-01,صنف\n'),
            200,
            headers: {
              'content-type': 'text/csv; charset=utf-8',
              'content-disposition':
                  'attachment; filename="sell_out_2026-03-01_2026-03-31.csv"',
              'x-total-count': '1200',
            },
          );
        }));
  });

  test('exportSellOutRecordsCsv surfaces server errors', () async {
    await http.runWithClient(() async {
      final api = ApiClient(tenantId: 'tenant-adeco', allowMockFallback: false);
      await expectLater(api.exportSellOutRecordsCsv(year: 2026), throwsException);
    }, () => MockClient((_) async => http.Response('nope', 500)));
  });

  test('records summary keeps the cost date and reports missing cost', () {
    final s = SellOutRecordsSummaryModel.fromJson({
      'total_net_revenue': 1000,
      'total_factory_cost': 0,
      'cost_available_from': '2026-08-01',
    });
    expect(s.hasCost, isFalse);
    expect(s.costAvailableFrom, '2026-08-01');
    expect(
        SellOutRecordsSummaryModel.fromJson({'total_factory_cost': 10}).hasCost,
        isTrue);
  });
}
