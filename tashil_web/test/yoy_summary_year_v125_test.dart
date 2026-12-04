// Trade Marketing years come from AvailableYears (years that have data),
// never a hard-coded 2025/2026 list, and default to the latest data year.
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/core/data/app_cache.dart';
import 'package:tashil_web/core/data/available_years.dart';
import 'package:tashil_web/core/design/components/tashil_button_group.dart';
import 'package:tashil_web/core/network/api_client.dart';
import 'package:tashil_web/core/theme/app_theme.dart';
import 'package:tashil_web/features/trade_marketing/presentation/screens/trade_marketing_roi_screen.dart';

import 'trade_marketing_roi_test.dart' show FakeTradeMarketingRepository;

void main() {
  setUp(AppCache.clear);
  tearDown(() => AvailableYears.notifier.value = YearOptions.fallback());

  testWidgets('Trade Marketing year filter lists the data years', (tester) async {
    AvailableYears.notifier.value = const YearOptions(years: [2026, 2025, 2024], defaultYear: 2026);
    tester.view.physicalSize = const Size(1280, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light(),
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: TradeMarketingRoiScreen(apiClient: ApiClient(), repository: FakeTradeMarketingRepository()),
    ));
    await tester.pumpAndSettle();

    final group = tester.widget<TashilConnectedButtonGroup<int>>(
        find.byKey(const ValueKey('tm_filter_year')));
    expect(group.segments.map((s) => s.value), [0, 2026, 2025, 2024]);
    expect(group.segments.first.label, 'كل السنوات');
    expect(group.selected, 2026);
  });
}
