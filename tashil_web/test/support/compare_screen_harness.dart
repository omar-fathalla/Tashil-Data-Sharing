import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/core/network/api_client.dart';
import 'package:tashil_web/core/theme/app_theme.dart';
import 'package:tashil_web/features/competitor_comparison/presentation/screens/competitor_comparison_screen.dart';
import 'package:tashil_web/features/navigation/presentation/app_shell.dart';

import 'compare_unit_index_fixture.dart';

/// Shared setup for the مقارنة المنافسين widget tests and screenshots: an RTL Arabic app
/// around [CompetitorComparisonScreen] fed by a [FakeUnitIndexRepository].
ApiClient compareOwnerClient() => ApiClient(tenantId: 'tenant-adeco')
  ..currentUser = TenantUserModel(
    userId: 'u1',
    tenantId: 'adeco',
    email: 'owner@adeco.test',
    fullName: 'Owner',
    role: 'vendor_admin',
  );

ApiClient compareViewerClient() => ApiClient(tenantId: 'tenant-adeco')
  ..currentUser = TenantUserModel(
    userId: 'v',
    tenantId: 'adeco',
    email: 'v@adeco.test',
    fullName: 'Viewer',
    role: 'field_supervisor',
  );

ApiClient compareKamClient() => ApiClient(tenantId: 'tenant-adeco')
  ..currentUser = TenantUserModel(
    userId: 'k',
    tenantId: 'adeco',
    email: 'kam@adeco.test',
    fullName: 'KAM',
    role: 'chain_kam',
    assignedChain: 'fathalla',
  );

Widget compareApp(ApiClient client, FakeUnitIndexRepository repo, {Key? rootKey}) => RepaintBoundary(
      key: rootKey,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(body: CompetitorComparisonScreen(apiClient: client, repository: repo)),
        ),
      ),
    );

Future<FakeUnitIndexRepository> pumpCompareScreen(
  WidgetTester tester, {
  FakeUnitIndexRepository? repo,
  ApiClient? api,
  Size size = const Size(1280, 4000),
  double pixelRatio = 1.0,
  Key? rootKey,
}) async {
  tester.view.physicalSize = size * pixelRatio;
  tester.view.devicePixelRatio = pixelRatio;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final r = repo ?? FakeUnitIndexRepository();
  await tester.pumpWidget(compareApp(api ?? compareOwnerClient(), r, rootKey: rootKey));
  await tester.pumpAndSettle();
  return r;
}

/// The same screen inside the real [AppShell] (240dp extended sidebar at >= 840dp) on the
/// competitor comparison route, so the content width matches the product.
Widget compareShellApp(ApiClient client, FakeUnitIndexRepository repo, {Key? rootKey}) => RepaintBoundary(
      key: rootKey,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: AppShell(
          apiClient: client,
          activeTenant: 'adeco',
          onTenantChanged: (_) {},
          initialPageIndex: 7,
          compareRepository: repo,
        ),
      ),
    );

Future<FakeUnitIndexRepository> pumpCompareShell(
  WidgetTester tester, {
  FakeUnitIndexRepository? repo,
  ApiClient? api,
  Size size = const Size(1280, 900),
  double pixelRatio = 1.0,
  Key? rootKey,
}) async {
  tester.view.physicalSize = size * pixelRatio;
  tester.view.devicePixelRatio = pixelRatio;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final r = repo ?? FakeUnitIndexRepository();
  await tester.pumpWidget(compareShellApp(api ?? compareOwnerClient(), r, rootKey: rootKey));
  await tester.pumpAndSettle();
  return r;
}
