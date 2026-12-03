import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/core/data/result.dart';
import 'package:tashil_web/core/network/api_client.dart';
import 'package:tashil_web/core/theme/app_theme.dart';
import 'package:tashil_web/features/sell_out_analytics/data/target_repository.dart';
import 'package:tashil_web/features/sell_out_analytics/presentation/widgets/target_management_panel.dart';

const _overlapMessage =
    'فيه 2 تارجت سنوي متداخلين لـ أسواق فتح الله سنة 2026 — الإجمالي بيحسب نفس المبيعات أكتر من مرة';

class _FakeRepo extends TargetRepository {
  _FakeRepo(this.json)
      : super(ApiClient(tenantId: 'tenant-overlap', allowMockFallback: false));

  final Map<String, dynamic> json;

  @override
  Future<Result<TargetsSummaryModel>> loadSummary({
    required String targetType,
    String? chain,
    int? year,
    bool forceRefresh = false,
  }) async =>
      Success(TargetsSummaryModel.fromJson({'target_type': targetType, ...json}));

  @override
  Future<Result<List<RetailChainModel>>> loadChains(
          {bool forceRefresh = false}) async =>
      const Success(<RetailChainModel>[]);
}

Future<void> _pump(WidgetTester tester, Map<String, dynamic> json) async {
  tester.view.physicalSize = const Size(1440, 1200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.light(),
    builder: (context, child) =>
        Directionality(textDirection: TextDirection.rtl, child: child!),
    home: Scaffold(
      body: TargetManagementPanel(
        apiClient: ApiClient(tenantId: 'tenant-overlap', allowMockFallback: false),
        targetType: 'sell_out',
        repository: _FakeRepo(json),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  test('overlap_warnings parse into messages', () {
    final s = TargetsSummaryModel.fromJson({
      'items': const [],
      'overlap_warnings': [
        {
          'retailer_chain': 'fathalla',
          'year': 2026,
          'target_ids': ['a', 'b'],
          'message': _overlapMessage,
        },
      ],
    });
    expect(s.overlapWarnings, [_overlapMessage]);
    expect(TargetsSummaryModel.fromJson({'items': const []}).overlapWarnings,
        isEmpty);
  });

  testWidgets('Sell-Out targets show a warning for overlapping yearly targets',
      (tester) async {
    await _pump(tester, {
      'items': const [],
      'overlap_warnings': [
        {'message': _overlapMessage},
      ],
    });
    final banner = find.byKey(const ValueKey('targets_overlap_warning'));
    expect(banner, findsOneWidget);
    expect(find.descendant(of: banner, matching: find.text(_overlapMessage)),
        findsOneWidget);
  });

  testWidgets('no banner without overlap', (tester) async {
    await _pump(tester, {'items': const []});
    expect(find.byKey(const ValueKey('targets_overlap_warning')), findsNothing);
  });
}
