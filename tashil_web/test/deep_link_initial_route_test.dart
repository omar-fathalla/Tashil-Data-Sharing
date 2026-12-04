// A deep link such as /adeco/sell-in used to be split by Flutter into the
// routes `/`, `/adeco` and `/adeco/sell-in`. Restoring a stored session then
// mounted one AppShell per segment (each loading the page's data), and
// logging in popped the extra routes, which reported `/` to the browser and
// dropped the requested page. The app must build exactly one route.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tashil_web/core/network/api_client.dart';
import 'package:tashil_web/core/network/backend_http.dart';
import 'package:tashil_web/core/storage/session_storage.dart';
import 'package:tashil_web/features/auth/presentation/screens/tenant_login_screen.dart';
import 'package:tashil_web/features/executive_dashboard/presentation/screens/executive_screen.dart';
import 'package:tashil_web/features/navigation/presentation/app_shell.dart';
import 'package:tashil_web/features/super_admin/presentation/screens/super_admin_screen.dart';
import 'package:tashil_web/main.dart';

const _token = 'header.payload.signature';

TenantUserModel _vendor() => TenantUserModel(
      userId: 'user-adeco-admin-01',
      tenantId: 'adeco',
      email: 'admin@adeco-retail.com',
      fullName: 'Adeco Admin',
      role: 'vendor_admin',
    );

void _storeVendorSession() {
  SessionStorage.saveSession(
    SavedSessionState(
      activeTenant: 'adeco',
      authToken: _token,
      currentUserJson: _vendor().toJson(),
      showSuperAdmin: false,
      isLoginMode: false,
    ),
  );
}

MockClient _backend() => MockClient((req) async {
      if (req.url.path.endsWith('/api/v1/auth/login')) {
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'token': _token,
            'user': _vendor().toJson(),
            'tenant': {'tenant_id': 'adeco', 'display_name': 'Adeco', 'slug': 'adeco'},
          })),
          200,
          headers: const {'content-type': 'application/json; charset=utf-8'},
        );
      }
      if (req.url.path.endsWith('/api/v1/me')) {
        return http.Response('{"user_id":"user-adeco-admin-01","tenant_id":"adeco"}', 200);
      }
      return http.Response('{}', 200);
    });

Future<void> _pumpApp(WidgetTester tester, String initialRoute) async {
  tester.view.physicalSize = const Size(1440, 1024);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  tester.binding.platformDispatcher.defaultRouteNameTestValue = initialRoute;
  addTearDown(tester.binding.platformDispatcher.clearDefaultRouteNameTestValue);
  await tester.pumpWidget(const TashilDataSharingApp());
  await tester.pumpAndSettle();
}

NavigatorState _rootNavigator(WidgetTester tester) =>
    tester.state<NavigatorState>(find.byType(Navigator).first);

int _mounted(Type type) => find.byType(type, skipOffstage: false).evaluate().length;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  setUp(() {
    SessionStorage.clearAll();
    BackendHttp.cache.clear();
    BackendHttp.onResponseStatus = null;
    ApiClient.onSessionExpired = null;
    appLocaleNotifier.value = const Locale('en');
  });

  tearDown(() {
    SessionStorage.clearAll();
    BackendHttp.cache.clear();
    BackendHttp.onResponseStatus = null;
    ApiClient.onSessionExpired = null;
  });

  for (final route in ['/adeco', '/adeco/sell-in', '/adeco/sell-in?v=20261203']) {
    testWidgets('restored session at $route mounts exactly one AppShell', (tester) async {
      _storeVendorSession();
      await http.runWithClient(() => _pumpApp(tester, route), _backend);

      expect(_mounted(AppShell), 1);
      expect(_mounted(ExecutiveScreen), 1);
      expect(find.byType(AppShell), findsOneWidget, reason: 'the one shell is on screen');
      expect(_rootNavigator(tester).canPop(), isFalse);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('login from a deep link keeps a single route (nothing to pop)', (tester) async {
    await http.runWithClient(() async {
      await _pumpApp(tester, '/adeco/sell-in');
      expect(_mounted(TenantLoginScreen), 1);
      expect(_rootNavigator(tester).canPop(), isFalse);

      await tester.enterText(find.byType(TextFormField).at(0), 'admin@adeco-retail.com');
      await tester.enterText(find.byType(TextFormField).at(1), 'secret-pass');
      await tester.ensureVisible(find.byType(FilledButton));
      await tester.tap(find.byType(FilledButton));
      await tester.pumpAndSettle();
    }, _backend);

    expect(find.byType(TenantLoginScreen), findsNothing);
    expect(_mounted(AppShell), 1);
    expect(_rootNavigator(tester).canPop(), isFalse);
  });

  testWidgets('stored Super Admin session at /admin follows the app state', (tester) async {
    SessionStorage.saveSession(
      SavedSessionState(
        activeTenant: 'adeco',
        authToken: _token,
        currentUserJson: TenantUserModel(
          userId: 'user-super-admin',
          tenantId: 'system',
          email: 'support@sw-point.com',
          fullName: 'Super Admin',
          role: 'super_admin',
        ).toJson(),
        showSuperAdmin: true,
        isLoginMode: false,
      ),
    );
    await http.runWithClient(() => _pumpApp(tester, '/admin'), _backend);

    expect(find.byType(SuperAdminScreen), findsOneWidget);
    expect(_rootNavigator(tester).canPop(), isFalse);
  });
}
