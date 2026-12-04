import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/core/design/tokens.dart';
import 'package:tashil_web/core/network/api_client.dart';
import 'package:tashil_web/core/theme/app_theme.dart';
import 'package:tashil_web/features/navigation/presentation/app_shell.dart';
import 'package:tashil_web/features/oos_chat/presentation/oos_chat_workspace.dart';
import 'package:tashil_web/features/navigation/presentation/desktop_sidebar.dart';
import 'package:tashil_web/features/navigation/presentation/narrow_sidebar.dart';

import 'support/product_master_m3_support.dart' show ignoreGoogleFontLoadErrors;

Future<void> _pumpShell(WidgetTester tester, double width) async {
  tester.view.physicalSize = Size(width, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: AppShell(
        apiClient: ApiClient(),
        activeTenant: 'adeco',
        onTenantChanged: (_) {},
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  setUpAll(ignoreGoogleFontLoadErrors);

  test('rail widths are the guide tokens', () {
    expect(NarrowSidebar.width, TashilSizes.navRailCollapsed);
    expect(NarrowSidebar.width, 96.0);
    expect(DesktopSidebar.width, TashilSizes.navRailExtended);
    expect(DesktopSidebar.width, 240.0);
  });

  testWidgets('under 600dp: bottom bar, no rail', (tester) async {
    await _pumpShell(tester, 599);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NarrowSidebar), findsNothing);
    expect(find.byType(DesktopSidebar), findsNothing);
  });

  for (final width in const [600.0, 700.0, 839.0]) {
    testWidgets('$width dp: collapsed 96dp rail on the right', (tester) async {
      await _pumpShell(tester, width);
      expect(find.byType(NavigationBar), findsNothing);
      expect(find.byType(DesktopSidebar), findsNothing);
      final rail = tester.getRect(find.byType(NarrowSidebar));
      expect(rail.width, 96.0);
      expect(rail.right, width);
      expect(rail.height, 800.0);
    });
  }

  for (final width in const [840.0, 1024.0, 1199.0, 1200.0, 1280.0, 1600.0]) {
    testWidgets('$width dp: extended 240dp rail on the right', (tester) async {
      await _pumpShell(tester, width);
      expect(find.byType(NarrowSidebar), findsNothing);
      final rail = tester.getRect(find.byType(DesktopSidebar));
      expect(rail.width, 240.0);
      expect(rail.right, width);
    });
  }

  testWidgets('crossing 840dp swaps the rail without losing the page',
      (tester) async {
    await _pumpShell(tester, 800);
    expect(find.byType(NarrowSidebar), findsOneWidget);
    tester.view.physicalSize = const Size(900, 800);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(DesktopSidebar), findsOneWidget);
    expect(find.byType(NarrowSidebar), findsNothing);
  });

  testWidgets('leaving Ask data removes its page at once, no lingering header',
      (tester) async {
    await _pumpShell(tester, 1280);
    await tester.tap(find.byKey(const ValueKey('sidebar_nav_اسأل بياناتك')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(OosChatWorkspace), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('sidebar_nav_Sell-Out')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(find.byType(OosChatWorkspace), findsNothing,
        reason: 'the outgoing page must not cross-fade over the new one');
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(OosChatWorkspace), findsNothing);
  });
}
