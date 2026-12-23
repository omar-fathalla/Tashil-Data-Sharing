// TDS-17: Pre-August 2026 baseline note on SellInExplorerScreen.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/core/data/cache_store.dart';
import 'package:tashil_web/core/network/api_client.dart';
import 'package:tashil_web/core/theme/app_theme.dart';
import 'package:tashil_web/features/sell_out_analytics/data/sell_in_explorer_repository.dart';
import 'package:tashil_web/features/sell_out_analytics/presentation/screens/sell_in_explorer_screen.dart';

class _PreAugApi extends ApiClient {
  _PreAugApi({this.beforeListNet = 0}) : super(tenantId: 'tenant-adeco');

  final double beforeListNet;

  @override
  Future<SellInExplorerResponse> getSellInRecords({
    String? chain,
    int? year,
    int? month,
    String? region,
    String? sector,
    String? brand,
    String? query,
    int limit = 250,
    int offset = 0,
    bool cacheable = true,
  }) async =>
      SellInExplorerResponse(
        records: const [],
        totalCount: 0,
        totalValueEgp: 0,
        totalCases: 0,
        totalWeightTons: 0,
        totalExpectedEgp: 0,
        priceListPartial: beforeListNet != 0,
        totalBeforePriceListNetEgp: beforeListNet,
      );
}

Future<void> _pumpSellIn(WidgetTester tester, ApiClient api) async {
  tester.view.physicalSize = const Size(1600, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.light(),
    home: Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        body: SellInExplorerScreen(
          apiClient: api,
          repository: SellInExplorerRepository(api, cache: CacheStore()),
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('shows pre-Aug-2026 note for 2026 all months and hides for Aug 2026+',
      (tester) async {
    await _pumpSellIn(tester, _PreAugApi());

    // Default year=2026, month=0 (all months, includes Jan-Jul 2026) -> note visible.
    expect(find.byKey(const ValueKey('sellin_pre_aug_2026_note')), findsOneWidget);
    expect(find.textContaining('1 أغسطس 2026'), findsOneWidget);
    expect(find.byTooltip(
      'Expected price and execution gap for periods before 1 August 2026 are calculated using the 1 August 2026 price list (historical price lists are unavailable), so the gap shown for those periods is not a real execution difference.',
    ), findsOneWidget);

    // Select August (month 8) -> note is hidden.
    await tester.tap(find.text('أغسطس').first);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('sellin_pre_aug_2026_note')), findsNothing);

    // Select March (month 3) -> note reappears.
    await tester.tap(find.text('مارس').first);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('sellin_pre_aug_2026_note')), findsOneWidget);
  });

  testWidgets('shows pre-Aug-2026 note when hasBeforePriceListNet is true even on Aug 2026+',
      (tester) async {
    await _pumpSellIn(tester, _PreAugApi(beforeListNet: 12345.0));

    await tester.tap(find.text('أغسطس').first);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('sellin_pre_aug_2026_note')), findsOneWidget);
  });
}
