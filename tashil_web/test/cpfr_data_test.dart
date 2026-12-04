import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tashil_web/core/network/api_client.dart';
import 'package:tashil_web/core/utils/excel_export_service.dart';
import 'package:tashil_web/core/utils/export_columns.dart';
import 'package:tashil_web/features/cpfr_replenishment/domain/cpfr_export.dart';
import 'package:tashil_web/features/cpfr_replenishment/domain/cpfr_models.dart';

import 'support/cpfr_fixtures.dart';

void main() {
  group('CPFR models', () {
    test('an empty payload has no fabricated numbers', () {
      final m = CPFRDashboardModel.fromJson(const {});
      expect(m.jan2026SellInEgp, 0);
      expect(m.jan2026SellOutEgp, 0);
      expect(m.jan2026SellThroughPct, 0);
      expect(m.salesManagerName, isEmpty);
      expect(m.sourceFilename, isEmpty);
      expect(m.summary.sellOutEgp, isNull);
      expect(m.summary.sellThroughPct, isNull);
      expect(m.promoAndReturns.overallReturnPct, isNull);
      expect(m.inventoryAndPoItems, isEmpty);
      expect(m.estimateNotes, isEmpty);
    });

    test('undefined rates stay null instead of 0', () {
      final m = CPFRDashboardModel.fromJson(cpfrPayloadJson());
      expect(m.brandForecasts.first.achievementRatePct, isNull);
      expect(m.brandForecasts.last.achievementRatePct, 80.0);
      expect(m.promoAndReturns.topReturnItems.single.returnRatePct, isNull);
      expect(m.summary.yoySellOutPct, isNull);
      expect(m.summary.sellThroughPct, 62.5);
    });

    test('chain breakdown, unmatched cashier and sections parse', () {
      final m = CPFRDashboardModel.fromJson(cpfrPayloadJson(
        section: 'stock',
        unmatchedSellOut: 90000,
        unmatchedChains: const ['بيت الجملة'],
        chainBreakdown: [
          cpfrChainJson('fathalla', 'أسواق فتح الله', sellIn: 500000, share: 100, sellOut: 400000, matched: 4, st: 62.5, selected: true),
          cpfrChainJson('beet-elgomla', 'بيت الجملة', sellOut: 90000),
        ],
      ));
      expect(m.summary.unmatchedSellOutEgp, 90000);
      expect(m.summary.unmatchedSellOutChains, ['بيت الجملة']);
      expect(m.chainBreakdown.first.selected, isTrue);
      expect(m.chainBreakdown.first.sellThroughPct, 62.5);
      expect(m.chainBreakdown.last.sellInSharePct, isNull);
      expect(m.chainBreakdown.last.sellThroughPct, isNull);
      expect(m.sections, ['stock']);
      expect(m.hasSection('stock'), isTrue);
      expect(m.hasSection('forecast'), isFalse);
      expect(m.brandForecasts, isEmpty);
      final all = CPFRDashboardModel.fromJson(cpfrPayloadJson());
      expect(all.hasSection('forecast'), isTrue, reason: 'no sections = every list');
      expect(all.summary.unmatchedSellOutEgp, isNull);
    });

    test('period, options, scope, counts and estimate flags parse', () {
      final m = CPFRDashboardModel.fromJson(cpfrPayloadJson(chainLocked: true, showFinancials: false, rejected: 7));
      expect(m.year, 2026);
      expect(m.month, 5);
      expect(m.availableMonths, [1, 2, 3, 4, 5]);
      expect(m.chainOptions.map((o) => o.value), ['fathalla', 'beet-elgomla']);
      expect(m.regionOptions.firstWhere((o) => o.value == 'BRG').label, 'برج العرب');
      expect(m.scope.chainLocked, isTrue);
      expect(m.scope.showFinancials, isFalse);
      expect(m.stockCounts.urgentSkus, 1);
      expect(m.stockCounts.distinctSkus, 3);
      expect(m.poTotalItems, 3);
      expect(m.isEstimated, isTrue);
      expect(m.rejectedSellOutRows, 7);
      expect(m.pendingSellOutMonths, [5]);
      final may = m.monthlyReconciliation.last;
      expect(may.closingKnown, isFalse);
      expect(may.sellThroughDefined, isFalse);
      final item = m.inventoryAndPoItems.first;
      expect(item.regionLabel, 'الإسكندرية');
      expect(item.doiDefined, isTrue);
      expect(item.estimated, isTrue);
    });
  });

  group('CPFR search folding', () {
    test('folds hamza, taa marbuta, alef maqsura, tatweel and case', () {
      expect(cpfrFold('إسفنـجة  مطبخ'), 'اسفنجه مطبخ');
      expect(cpfrFold('مصطفى'), 'مصطفي');
      expect(cpfrFold('FEBA'), 'feba');
      expect(cpfrFold('عبوة ٥٠٠ جم'), 'عبوه 500 جم');
      expect(cpfrFold('۱۲'), '12');
    });

    test('matches code, name, brand and rep; every word must match', () {
      final m = CPFRDashboardModel.fromJson(cpfrPayloadJson());
      final items = m.inventoryAndPoItems;
      List<String> hits(String q) => items.where((i) => cpfrItemMatches(i, q)).map((i) => i.itemCode).toList();
      expect(hits('اسفنجه'), ['FG002']);
      expect(hits('fg001'), ['FG001']);
      expect(hits('ديفا'), ['FG002']);
      expect(hits('أحمد'), ['FG002']);
      expect(hits('سائل ليمون'), ['FG001']);
      expect(hits('سائل ديفا'), isEmpty);
      expect(hits(''), hasLength(3));
    });
  });

  group('CPFR CSV', () {
    test('formula-like text cells are neutralised; numbers stay numbers', () {
      expect(cpfrCsvCell('=SUM(A1)'), "'=SUM(A1)");
      expect(cpfrCsvCell('+20'), "'+20");
      expect(cpfrCsvCell('-x'), "'-x");
      expect(cpfrCsvCell('@cmd'), "'@cmd");
      expect(cpfrCsvCell(-12.5), -12.5);
      expect(cpfrCsvCell('سائل'), 'سائل');
      expect(cpfrCsvCell(null), '');
    });

    test('filename carries the section, period and export date', () {
      final now = DateTime(2026, 12, 3);
      expect(cpfrCsvFilename('أمر_الشراء', 2026, 5, now), 'cpfr_أمر_الشراء_2026_05_2026-12-03.csv');
      expect(cpfrCsvFilename('العلامات', 2026, 0, now), 'cpfr_العلامات_2026_2026-12-03.csv');
      expect(cpfrCsvFilename('a/b c', 0, 0, now), 'cpfr_a_b_c_all_2026-12-03.csv');
    });

    test('monthly rows leave unknown numbers empty and keep one value per column', () {
      final m = CPFRDashboardModel.fromJson(cpfrPayloadJson());
      final rows = cpfrMonthlyCsvRows(m.monthlyReconciliation, showFinancials: true);
      expect(rows, hasLength(5));
      expect(rows.first, hasLength(ExportColumns.cpfrMonthly.length));
      final may = rows.last;
      expect(may[1], 'مايو');
      expect(may[2], 100005.0);
      expect(may[4], '');
      expect(may[6], '');
      expect(may[7], '');
      expect(may[11], 'بانتظار مبيعات الكاشير');
    });

    test('PO rows hide money-at-cost and reps for roles without financials', () {
      final m = CPFRDashboardModel.fromJson(cpfrPayloadJson());
      final open = cpfrPoCsvRows(m.inventoryAndPoItems, showFinancials: true);
      final hidden = cpfrPoCsvRows(m.inventoryAndPoItems, showFinancials: false);
      expect(open.first, hasLength(ExportColumns.cpfrReplenishment.length));
      expect(open.first[5], 'مندوب تجريبي');
      expect(hidden.first[5], '');
      expect(hidden.first[9], '');
      expect(open.first[13], 30);
      expect(open.first[15], 'تقديري');
    });

    test('return rows guard a formula item name and leave an undefined rate empty', () {
      final m = CPFRDashboardModel.fromJson(cpfrPayloadJson());
      final rows = cpfrReturnCsvRows(m.promoAndReturns.topReturnItems);
      expect(rows.single.first, "'=HYPERLINK(\"x\")");
      expect(rows.single.last, '');
      final csv = ExcelExportService.generateCsv(headers: ExportColumns.cpfrReturns, rows: rows);
      expect(csv, contains('"\'=HYPERLINK(""x"")"'));
    });
  });

  group('ApiClient.fetchCPFRDashboard', () {
    test('sends the latest period, all PO rows and the filters', () async {
      Uri? seen;
      final client = MockClient((req) async {
        seen = req.url;
        return http.Response(jsonEncode(cpfrPayloadJson()), 200,
            headers: {'content-type': 'application/json; charset=utf-8'});
      });
      final m = await http.runWithClient(
        () => ApiClient(tenantId: 'tenant-adeco').fetchCPFRDashboard(
          chain: 'fathalla',
          region: 'BRG',
          stockStatus: 'no_sales',
          latestPeriod: true,
          poLimit: -1,
          leadTimeDays: 7,
          safetyStockDays: 3,
        ),
        () => client,
      );
      expect(m.year, 2026);
      final q = seen!.queryParameters;
      expect(seen!.path, endsWith('/api/v1/analytics/cpfr'));
      expect(q['year'], 'latest');
      expect(q['month'], 'latest');
      expect(q['po_limit'], 'all');
      expect(q['chain'], 'fathalla');
      expect(q['region'], 'BRG');
      expect(q['stock_status'], 'no_sales');
      expect(q['lead_time_days'], '7');
      expect(q['safety_stock_days'], '3');
      expect(q.containsKey('sector'), isFalse);
      expect(q.containsKey('sections'), isFalse, reason: 'no section = every list');
    });

    test('a section asks the server for that section only', () async {
      Uri? seen;
      final client = MockClient((req) async {
        seen = req.url;
        return http.Response(jsonEncode(cpfrPayloadJson(section: 'stock')), 200,
            headers: {'content-type': 'application/json; charset=utf-8'});
      });
      final m = await http.runWithClient(
        () => ApiClient(tenantId: 'tenant-adeco').fetchCPFRDashboard(chain: 'fathalla', sections: 'stock'),
        () => client,
      );
      expect(seen!.queryParameters['sections'], 'stock');
      expect(seen!.queryParameters['chain'], 'fathalla');
      expect(m.hasSection('stock'), isTrue);
    });

    test('an explicit year with month 0 asks for the whole year', () async {
      Uri? seen;
      final client = MockClient((req) async {
        seen = req.url;
        return http.Response(jsonEncode(cpfrPayloadJson(month: 0)), 200,
            headers: {'content-type': 'application/json; charset=utf-8'});
      });
      await http.runWithClient(
        () => ApiClient(tenantId: 'tenant-adeco').fetchCPFRDashboard(year: 2025, month: 0, latestPeriod: true),
        () => client,
      );
      expect(seen!.queryParameters['year'], '2025');
      expect(seen!.queryParameters['month'], '0');
    });

    test('a server error surfaces its Arabic message; there is no local fallback', () async {
      final client = MockClient((req) async => http.Response(
            jsonEncode({'error': 'السنة لازم تكون رقم بين 2000 و2100 أو latest'}),
            400,
            headers: {'content-type': 'application/json; charset=utf-8'},
          ));
      await expectLater(
        http.runWithClient(() => ApiClient(tenantId: 'tenant-adeco').fetchCPFRDashboard(), () => client),
        throwsA(isA<ServerConnectionException>()
            .having((e) => e.message, 'message', 'السنة لازم تكون رقم بين 2000 و2100 أو latest')),
      );
    });

    test('a network failure throws instead of returning fabricated data', () async {
      final client = MockClient((req) async => throw http.ClientException('offline'));
      await expectLater(
        http.runWithClient(() => ApiClient(tenantId: 'tenant-adeco').fetchCPFRDashboard(), () => client),
        throwsA(isA<ServerConnectionException>()),
      );
    });
  });

  group('return rate display', () {
    test('normal, capped, tiny supply and no supply', () {
      expect(cpfrReturnRate(9.09, grossEgp: 100000, returnsEgp: 9090).text, '9.1%');
      expect(cpfrReturnRate(9.09, grossEgp: 100000, returnsEgp: 9090).tooltip, isNull);
      final capped = cpfrReturnRate(633, grossEgp: 5000, returnsEgp: 31650);
      expect(capped.text, 'أكتر من 100%');
      expect(capped.value, 633, reason: 'sorts by the true rate');
      expect(capped.tooltip, contains('31,650'));
      expect(cpfrReturnRate(100, grossEgp: 5000, returnsEgp: 5000).text, '100.0%', reason: 'exactly 100% is not capped');
      expect(cpfrReturnRate(50, grossEgp: 999, returnsEgp: 500).text, '—', reason: 'under 1,000 EGP of supply');
      expect(cpfrReturnRate(50, grossEgp: 1000, returnsEgp: 500).text, '50.0%');
      expect(cpfrReturnRate(null, grossEgp: 0, returnsEgp: 10).withheld, isTrue);
      expect(cpfrReturnRate(12, grossEgp: 0, returnsEgp: 10).withheld, isTrue, reason: 'zero supply never has a rate');
    });
  });

  group('rep data', () {
    test('the chain-files team label and «غير محدد» are not reps', () {
      for (final n in ['', '  ', 'فريق مبيعات السلاسل', ' فريق مبيعات السلاسل ', 'غير محدد']) {
        expect(cpfrIsRealRep(n), isFalse, reason: n);
      }
      expect(cpfrIsRealRep('أحمد سمير'), isTrue);
    });

    test('an old payload without the flag derives it from the real reps', () {
      final json = cpfrPayloadJson();
      json.remove('rep_data_available');
      expect(CPFRDashboardModel.fromJson(json).repDataAvailable, isTrue);
      json['sales_rep_scorecards'] = [
        {'sales_rep': 'فريق مبيعات السلاسل', 'region_code': 'ALX'},
      ];
      final m = CPFRDashboardModel.fromJson(json);
      expect(m.salesRepScorecards, isEmpty);
      expect(m.repDataAvailable, isFalse);
    });
  });
}
