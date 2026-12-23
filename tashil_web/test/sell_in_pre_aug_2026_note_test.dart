// TDS-17: Pre-August 2026 baseline note on SellInExplorerScreen.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/core/data/cache_store.dart';
import 'package:tashil_web/core/network/api_client.dart';
import 'package:tashil_web/core/theme/app_theme.dart';
import 'package:tashil_web/features/sell_out_analytics/data/sell_in_explorer_repository.dart';
import 'package:tashil_web/features/sell_out_analytics/presentation/screens/sell_in_explorer_screen.dart';

class _PreAugApi extends ApiClient {
  _PreAugApi({
    this.beforeListNet = 0,
    this.effectiveFrom = '',
  }) : super(tenantId: 'tenant-adeco');

  final double beforeListNet;
  final String effectiveFrom;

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
        priceListEffectiveFrom: effectiveFrom,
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
  testWidgets('shows fallback pre-Aug-2026 note when hasBeforePriceListNet is false and hides for Aug 2026+',
      (tester) async {
    await _pumpSellIn(tester, _PreAugApi(effectiveFrom: '2026-08-01'));

    // Default year=2026, month=0 (all months, includes Jan-Jul 2026) -> fallback note visible.
    final banner = find.byKey(const ValueKey('sellin_pre_aug_2026_note'));
    expect(banner, findsOneWidget);
    expect(
      find.descendant(
        of: banner,
        matching: find.textContaining('باستخدام قائمة أسعار أغسطس 2026'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: banner, matching: find.textContaining('سارية من')),
      findsNothing,
    );
    expect(find.textContaining('تُستبعد من حساب الفاتورة المتوقعة'), findsNothing);

    // Select August (month 8) -> note is hidden.
    await tester.tap(find.text('أغسطس').first);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('sellin_pre_aug_2026_note')), findsNothing);

    // Select March (month 3) -> note reappears.
    await tester.tap(find.text('مارس').first);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('sellin_pre_aug_2026_note')), findsOneWidget);
  });

  testWidgets('shows TDS-20-consistent note using priceListEffectiveFrom when hasBeforePriceListNet is true',
      (tester) async {
    await _pumpSellIn(
      tester,
      _PreAugApi(beforeListNet: 12345.0, effectiveFrom: '2026-09-01'),
    );

    await tester.tap(find.text('أغسطس').first);
    await tester.pumpAndSettle();
    final banner = find.byKey(const ValueKey('sellin_pre_aug_2026_note'));
    expect(banner, findsOneWidget);
    expect(
      find.descendant(
        of: banner,
        matching: find.textContaining('قبل قائمة أسعار سبتمبر 2026'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: banner,
        matching: find.textContaining('قبل قائمة الأسعار سارية من'),
      ),
      findsNothing,
    );
    expect(
      find.descendant(
        of: banner,
        matching: find.textContaining('تُستبعد من حساب الفاتورة المتوقعة'),
      ),
      findsOneWidget,
    );
  });
}
