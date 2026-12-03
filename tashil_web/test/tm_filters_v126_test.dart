// Trade Marketing playground rules: no dropdowns or menus as filters, on the
// page or in the Add Expense / ROI Simulator dialogs; filters are chips and
// connected buttons, all in Arabic.
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/core/data/app_cache.dart';
import 'package:tashil_web/core/design/components/tashil_button_group.dart';
import 'package:tashil_web/core/design/components/tashil_filter_chip_group.dart';
import 'package:tashil_web/core/network/api_client.dart';
import 'package:tashil_web/core/theme/app_theme.dart';
import 'package:tashil_web/features/trade_marketing/presentation/screens/trade_marketing_roi_screen.dart';

import 'trade_marketing_roi_test.dart' show FakeTradeMarketingRepository;

void _expectNoMenus(String where) {
  expect(find.byWidgetPredicate((w) => w is DropdownMenu), findsNothing, reason: where);
  expect(find.byWidgetPredicate((w) => w is DropdownButton), findsNothing, reason: where);
  expect(find.byType(MenuAnchor), findsNothing, reason: where);
  expect(find.byWidgetPredicate((w) => w is PopupMenuButton), findsNothing, reason: where);
}

void main() {
  setUp(AppCache.clear);

  testWidgets('Trade Marketing filters and dialogs use chips, not menus', (tester) async {
    tester.view.physicalSize = const Size(1280, 1600);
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
    expect(tester.takeException(), isNull);

    _expectNoMenus('page');
    expect(find.byKey(const ValueKey('tm_filter_year')), findsOneWidget);
    expect(tester.widget(find.byKey(const ValueKey('tm_filter_year'))), isA<TashilConnectedButtonGroup<int>>());
    expect(tester.widget(find.byKey(const ValueKey('tm_filter_month'))), isA<TashilFilterChipGroup<int>>());
    expect(tester.widget(find.byKey(const ValueKey('tm_filter_chain'))), isA<TashilFilterChipGroup<String>>());
    expect(tester.widget(find.byKey(const ValueKey('tm_filter_category'))), isA<TashilFilterChipGroup<String>>());

    for (final button in ['btn_add_marketing_expense', 'btn_roi_simulator']) {
      await tester.ensureVisible(find.byKey(ValueKey(button)));
      await tester.tap(find.byKey(ValueKey(button)));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget, reason: button);
      _expectNoMenus(button);
      Navigator.of(tester.element(find.byType(AlertDialog))).pop();
      await tester.pumpAndSettle();
    }
  });
}
