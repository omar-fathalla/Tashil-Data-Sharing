// TDS-9: single-target-per-year rule in ApiClient and TargetManagementPanel.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tashil_web/core/network/api_client.dart';
import 'package:tashil_web/core/network/password_reset.dart';
import 'package:tashil_web/core/theme/app_theme.dart';
import 'package:tashil_web/features/sell_out_analytics/data/target_repository.dart';
import 'package:tashil_web/features/sell_out_analytics/presentation/widgets/target_management_panel.dart';

Map<String, dynamic> _summaryJson(List<Map<String, dynamic>> items) => {
      'tenant_id': 'tenant-adeco',
      'target_type': 'sell_out',
      'total_target_revenue_egp': items.fold<double>(
          0, (s, i) => s + ((i['target_revenue_egp'] as num?)?.toDouble() ?? 0)),
      'total_actual_revenue_egp': 142550000.0,
      'total_variance_egp': 0.0,
      'overall_achievement_pct': 71.3,
      'total_target_units': 0.0,
      'total_actual_units': 0.0,
      'total_target_weight_tons': 0.0,
      'total_actual_weight_tons': 0.0,
      'items': items,
    };

Map<String, dynamic> _targetItemJson({
  required String id,
  required String chain,
  required int year,
  required double rev,
}) =>
    {
      'id': id,
      'tenant_id': 'tenant-adeco',
      'target_type': 'sell_out',
      'retailer_chain': chain,
      'year': year,
      'month': 0,
      'branch_name': 'كل الفروع',
      'category': 'كل الفئات',
      'target_revenue_egp': rev,
      'actual_revenue_egp': 142550000.0,
      'variance_egp': 142550000.0 - rev,
      'achievement_pct': 71.3,
      'target_units': 0.0,
      'actual_units': 0.0,
    };

class _FakeTargetApi extends ApiClient {
  _FakeTargetApi(this.items) : super(tenantId: 'tenant-adeco');

  final List<Map<String, dynamic>> items;
  int upsertCalls = 0;

  @override
  Future<List<RetailChainModel>> getRetailChainsWithReferenced({
    String? targetTenant,
  }) async =>
      [
        RetailChainModel(
          chainId: 'fathalla',
          displayName: 'فتح الله',
          code: 'fathalla',
        ),
        RetailChainModel(
          chainId: 'carrefour',
          displayName: 'كارفور',
          code: 'carrefour',
        ),
      ];

  @override
  Future<TargetsSummaryModel> getTargetsSummary({
    required String targetType,
    String? chain,
    int? year,
  }) async =>
      TargetsSummaryModel.fromJson(_summaryJson(items));

  @override
  Future<TargetsSummaryModel> upsertTarget({
    String? id,
    required String targetType,
    required String retailerChain,
    required int year,
    required int month,
    String branchName = 'كل الفروع',
    String category = 'كل الفئات',
    required double targetRevenueEgp,
    required double targetUnits,
    String notes = '',
  }) async {
    upsertCalls++;
    return TargetsSummaryModel.fromJson(_summaryJson(items));
  }
}

void main() {
  group('ApiClient 409 TargetYearConflictException', () {
    test('upsertTarget throws TargetYearConflictException with server error on 409',
        () async {
      final client = ApiClient(tenantId: 'tenant-adeco');
      const serverMsg =
          'يوجد مستهدف مسجّل بالفعل لهذه السنة. احذف المستهدف الحالي أولاً قبل إنشاء مستهدف جديد.';
      await http.runWithClient(() async {
        await expectLater(
          client.upsertTarget(
            targetType: 'sell_out',
            retailerChain: 'fathalla',
            year: 2026,
            month: 0,
            targetRevenueEgp: 235098977.57,
            targetUnits: 0,
          ),
          throwsA(isA<TargetYearConflictException>()
              .having((e) => e.message, 'message', serverMsg)),
        );
      }, () => MockClient((_) async => http.Response.bytes(
            utf8.encode(
                jsonEncode({'error': serverMsg, 'code': 'target_year_exists'})),
            409,
            headers: {'content-type': 'application/json'},
          )));
    });

    test('saveShareTarget throws TargetYearConflictException on 409', () async {
      final client = ApiClient(tenantId: 'tenant-adeco');
      const serverMsg =
          'يوجد مستهدف مسجّل بالفعل لهذه السنة. احذف المستهدف الحالي أولاً قبل إنشاء مستهدف جديد.';
      await http.runWithClient(() async {
        await expectLater(
          client.saveShareTarget(
            retailerChain: 'fathalla',
            year: 2026,
            marketGrowthPct: 10,
            monthsWithData: 11,
            annualize: true,
            branchKeys: const [],
            categories: const [(category: 'زيوت', desiredSharePct: 20.0)],
          ),
          throwsA(isA<TargetYearConflictException>()
              .having((e) => e.message, 'message', serverMsg)),
        );
      }, () => MockClient((_) async => http.Response.bytes(
            utf8.encode(
                jsonEncode({'error': serverMsg, 'code': 'target_year_exists'})),
            409,
            headers: {'content-type': 'application/json'},
          )));
    });
  });

  group('TargetManagementPanel single-target-per-year UI guard', () {
    testWidgets('blocks creating duplicate (fathalla, 2026) target and allows 2027',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final api = _FakeTargetApi([
        _targetItemJson(
          id: 't-2026',
          chain: 'fathalla',
          year: 2026,
          rev: 200000000,
        ),
      ]);
      final repo = TargetRepository(api);

      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light(),
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: SingleChildScrollView(
              child: TargetManagementPanel(
                apiClient: api,
                targetType: 'sell_out',
                repository: repo,
              ),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      // Open "إضافة مستهدف" -> choose "مستهدف بالقيمة" to open the form dialog.
      await tester.tap(find.text('إضافة مستهدف').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('مستهدف بالقيمة'));
      await tester.pumpAndSettle();

      // Default chain=fathalla, year=2026 already has a target -> conflict banner visible.
      expect(
        find.byKey(const ValueKey('target_dialog_year_conflict')),
        findsOneWidget,
      );
      expect(
        find.text(TargetYearConflictException.defaultMessage),
        findsOneWidget,
      );

      // Enter a target amount and try submitting -> blocked without calling upsertTarget.
      final revField = find.byType(TextFormField).first;
      await tester.enterText(revField, '235000000');
      await tester.pumpAndSettle();
      await tester.tap(find.text('حفظ'));
      await tester.pumpAndSettle();

      expect(api.upsertCalls, 0);
      expect(
        find.byKey(const ValueKey('target_dialog_year_conflict')),
        findsOneWidget,
      );

      // Switch year in dialog to 2027 -> conflict banner disappears and save succeeds.
      final yr2027 = find.descendant(
        of: find.byKey(const ValueKey('target_dialog_year_dropdown')),
        matching: find.text('2027'),
      );
      await tester.tap(yr2027);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('target_dialog_year_conflict')),
        findsNothing,
      );

      await tester.tap(find.text('حفظ'));
      await tester.pumpAndSettle();
      expect(api.upsertCalls, 1);
    });
  });
}
