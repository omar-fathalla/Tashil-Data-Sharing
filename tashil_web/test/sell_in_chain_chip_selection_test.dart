import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/core/data/app_cache.dart';
import 'package:tashil_web/core/network/api_client.dart';
import 'package:tashil_web/core/theme/app_theme.dart';
import 'package:tashil_web/features/sell_out_analytics/presentation/screens/sell_in_explorer_screen.dart';

import 'support/sell_in_waterfall_fixture.dart';

/// Answers like the backend: the chain filter decides which chains' terms come back.
class _ChainFilteringApi extends ApiClient {
  _ChainFilteringApi({super.tenantId = 'tenant-adeco', this.chains});

  final List<RetailChainModel>? chains;
  final requestedChains = <String?>[];

  @override
  Future<List<RetailChainModel>> getRetailChainsWithReferenced({String? targetTenant}) async {
    if (chains != null) return chains!;
    return super.getRetailChainsWithReferenced(targetTenant: targetTenant);
  }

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
  }) async {
    requestedChains.add(chain);
    const all = [
      DemoChain('fathalla', 1000, saved: true),
      DemoChain('carrefour', 500),
    ];
    return demoWaterfallResponse(
      chain == null ? all : all.where((c) => c.chain == chain).toList(),
    );
  }
}

Set<String> _selectedChips(WidgetTester tester) {
  final group = find.byKey(const ValueKey('sellin_chain_chips'));
  return {
    for (final chip in tester.widgetList<FilterChip>(
        find.descendant(of: group, matching: find.byType(FilterChip))))
      if (chip.selected) (chip.label as Text).data!,
  };
}

void main() {
  setUp(AppCache.clear);

  testWidgets('TDS-23: the chain chip stays on the clicked chain, matching the card scope tag',
      (tester) async {
    tester.view.physicalSize = const Size(1600, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = _ChainFilteringApi();
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light(),
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(body: SellInExplorerScreen(apiClient: api)),
      ),
    ));
    await tester.pumpAndSettle();
    expect(_selectedChips(tester), {'كل السلاسل'});

    final fathallaChip = find.descendant(
      of: find.byKey(const ValueKey('sellin_chain_chips')),
      matching: find.text('فتح الله'),
    );
    await tester.ensureVisible(fathallaChip);
    await tester.tap(fathallaChip);
    await tester.pumpAndSettle();

    expect(api.requestedChains.last, 'fathalla');
    expect(find.textContaining('فتح الله • إعدادات محفوظة'), findsOneWidget);
    expect(_selectedChips(tester), {'فتح الله'});
  });

  testWidgets('TDS-23: rebuilding with a new ApiClient for the same tenant preserves chain chip',
      (tester) async {
    tester.view.physicalSize = const Size(1600, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final api1 = _ChainFilteringApi(tenantId: 'tenant-adeco');
    Widget buildWith(ApiClient api) => MaterialApp(
          theme: AppTheme.light(),
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(body: SellInExplorerScreen(apiClient: api)),
          ),
        );

    await tester.pumpWidget(buildWith(api1));
    await tester.pumpAndSettle();

    final fathallaChip = find.descendant(
      of: find.byKey(const ValueKey('sellin_chain_chips')),
      matching: find.text('فتح الله'),
    );
    await tester.ensureVisible(fathallaChip);
    await tester.tap(fathallaChip);
    await tester.pumpAndSettle();
    expect(_selectedChips(tester), {'فتح الله'});

    // Same tenant (new ApiClient instance + alternate slug spelling) must NOT reset the chip.
    final api2 = _ChainFilteringApi(tenantId: 'adeco');
    await tester.pumpWidget(buildWith(api2));
    await tester.pumpAndSettle();

    expect(_selectedChips(tester), {'فتح الله'});
    expect(api2.requestedChains.last, 'fathalla');

    // Switching to a genuinely different tenant DOES reset back to «كل السلاسل».
    final apiOther = _ChainFilteringApi(tenantId: 'tenant-pepsi');
    await tester.pumpWidget(buildWith(apiOther));
    await tester.pumpAndSettle();

    expect(_selectedChips(tester), {'كل السلاسل'});
    expect(apiOther.requestedChains.last, isNull);
  });

  testWidgets('TDS-23: mixed-case and duplicate chain codes normalize and stay selected',
      (tester) async {
    tester.view.physicalSize = const Size(1600, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final api = _ChainFilteringApi(
      chains: [
        RetailChainModel(chainId: 'c1', code: 'Fathalla ', displayName: 'فتح الله', registered: true),
        RetailChainModel(chainId: 'c2', code: 'fathalla', displayName: 'فتح الله', registered: false),
        RetailChainModel(chainId: 'c3', code: 'Carrefour', displayName: 'كارفور', registered: true),
      ],
    );
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light(),
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(body: SellInExplorerScreen(apiClient: api)),
      ),
    ));
    await tester.pumpAndSettle();

    final fathallaChip = find.descendant(
      of: find.byKey(const ValueKey('sellin_chain_chips')),
      matching: find.text('فتح الله'),
    );
    expect(fathallaChip, findsOneWidget);
    await tester.ensureVisible(fathallaChip);
    await tester.tap(fathallaChip);
    await tester.pumpAndSettle();

    expect(_selectedChips(tester), {'فتح الله'});
    expect(api.requestedChains.last, 'fathalla');
  });
}
