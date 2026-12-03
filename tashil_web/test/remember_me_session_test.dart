// "Remember Me" / "تذكرني" on the company login page:
// - the ticked box is sent to the backend as `remember_me` (30-day token),
// - the email (never the password) is remembered and prefilled, and kept
//   across logout; unticking forgets it,
// - a stored session is resumed on restart instead of showing the login form,
//   including a Super Admin session opened at the site root (not only /admin).
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tashil_web/core/network/api_client.dart';
import 'package:tashil_web/core/network/backend_http.dart';
import 'package:tashil_web/core/storage/session_storage.dart';
import 'package:tashil_web/core/theme/app_theme.dart';
import 'package:tashil_web/features/auth/presentation/screens/tenant_login_screen.dart';
import 'package:tashil_web/features/navigation/presentation/app_shell.dart';
import 'package:tashil_web/features/super_admin/presentation/screens/super_admin_screen.dart';
import 'package:tashil_web/main.dart';

const _vendorEmail = 'admin@adeco-retail.com';
const _jwtShapedToken = 'header.payload.signature';

String _loginResponseBody() => jsonEncode({
      'token': _jwtShapedToken,
      'user': {
        'user_id': 'user-adeco-admin-01',
        'tenant_id': 'adeco',
        'email': _vendorEmail,
        'full_name': 'Adeco Admin',
        'role': 'vendor_admin',
      },
      'tenant': {
        'tenant_id': 'adeco',
        'display_name': 'Adeco',
        'slug': 'adeco',
      },
    });

/// Backend stub: records login bodies, accepts the session probe.
MockClient _backend(List<Map<String, dynamic>> loginBodies) {
  return MockClient((req) async {
    if (req.url.path.endsWith('/api/v1/auth/login')) {
      loginBodies.add(jsonDecode(req.body) as Map<String, dynamic>);
      return http.Response(_loginResponseBody(), 200);
    }
    if (req.url.path.endsWith('/api/v1/me')) {
      return http.Response(
          '{"user_id":"user-adeco-admin-01","tenant_id":"adeco"}', 200);
    }
    return http.Response('{}', 200);
  });
}

Widget _loginScreen(ValueChanged<LoginResultModel> onSuccess) {
  return MaterialApp(
    theme: AppTheme.light(),
    home: TenantLoginScreen(
      apiClient: ApiClient(tenantId: 'tenant-adeco'),
      tenantSlug: 'adeco',
      onLoginSuccess: onSuccess,
    ),
  );
}

Finder get _emailField => find.byType(TextFormField).at(0);
Finder get _passwordField => find.byType(TextFormField).at(1);

String _emailText(WidgetTester tester) =>
    tester.widget<TextFormField>(_emailField).controller!.text;

bool _rememberTicked(WidgetTester tester) =>
    tester.widget<Checkbox>(find.byType(Checkbox)).value ?? false;

Future<void> _submitLogin(
  WidgetTester tester, {
  required bool tickRememberMe,
}) async {
  await tester.enterText(_emailField, _vendorEmail);
  await tester.enterText(_passwordField, 'secret-pass');
  if (tickRememberMe != _rememberTicked(tester)) {
    await tester.tap(find.byType(Checkbox));
    await tester.pump();
  }
  await tester.ensureVisible(find.byType(FilledButton));
  await tester.tap(find.byType(FilledButton));
  await tester.pumpAndSettle();
}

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

  group('SessionStorage remembered email', () {
    test('round-trips and survives clearSession (logout)', () {
      SessionStorage.saveRememberedEmail('  $_vendorEmail ');
      expect(SessionStorage.loadRememberedEmail(), _vendorEmail);

      SessionStorage.clearSession();
      expect(SessionStorage.loadRememberedEmail(), _vendorEmail);

      SessionStorage.clearRememberedEmail();
      expect(SessionStorage.loadRememberedEmail(), isNull);
    });

    test('blank email is not remembered', () {
      SessionStorage.saveRememberedEmail(_vendorEmail);
      SessionStorage.saveRememberedEmail('   ');
      expect(SessionStorage.loadRememberedEmail(), isNull);
    });
  });

  group('TenantLoginScreen Remember Me', () {
    testWidgets('starts empty and unticked when nothing is remembered',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_loginScreen((_) {}));
      await tester.pumpAndSettle();

      expect(_emailText(tester), isEmpty);
      expect(_rememberTicked(tester), isFalse);
    });

    testWidgets('prefills the remembered email with the box ticked',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      SessionStorage.saveRememberedEmail(_vendorEmail);

      await tester.pumpWidget(_loginScreen((_) {}));
      await tester.pumpAndSettle();

      expect(_emailText(tester), _vendorEmail);
      expect(_rememberTicked(tester), isTrue);
      expect(
        tester.widget<TextFormField>(_passwordField).controller!.text,
        isEmpty,
      );
    });

    testWidgets('ticked box sends remember_me=true and remembers the email',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final loginBodies = <Map<String, dynamic>>[];
      LoginResultModel? result;

      await http.runWithClient(() async {
        await tester.pumpWidget(_loginScreen((res) => result = res));
        await tester.pumpAndSettle();
        await _submitLogin(tester, tickRememberMe: true);
      }, () => _backend(loginBodies));

      expect(result, isNotNull);
      expect(loginBodies, hasLength(1));
      expect(loginBodies.single['remember_me'], isTrue);
      expect(loginBodies.single.containsKey('password'), isTrue);
      expect(SessionStorage.loadRememberedEmail(), _vendorEmail);
    });

    testWidgets('unticked box sends remember_me=false and forgets the email',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      SessionStorage.saveRememberedEmail(_vendorEmail);
      final loginBodies = <Map<String, dynamic>>[];

      await http.runWithClient(() async {
        await tester.pumpWidget(_loginScreen((_) {}));
        await tester.pumpAndSettle();
        await _submitLogin(tester, tickRememberMe: false);
      }, () => _backend(loginBodies));

      expect(loginBodies.single['remember_me'], isFalse);
      expect(SessionStorage.loadRememberedEmail(), isNull);
    });
  });

  group('App restart resumes the stored session', () {
    testWidgets(
        'login with Remember Me, then a fresh app start opens the shell '
        '(not the login form)', (tester) async {
      tester.view.physicalSize = const Size(1440, 1024);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final loginBodies = <Map<String, dynamic>>[];

      await http.runWithClient(() async {
        await tester.pumpWidget(const TashilDataSharingApp());
        await tester.pumpAndSettle();
        expect(find.byType(TenantLoginScreen), findsOneWidget);

        await _submitLogin(tester, tickRememberMe: true);
        expect(find.byType(AppShell), findsWidgets);

        // Simulate closing the tab / restarting the browser: a brand-new app
        // state that only has what was persisted.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        await tester.pumpWidget(const TashilDataSharingApp());
        await tester.pumpAndSettle();
      }, () => _backend(loginBodies));

      expect(loginBodies.single['remember_me'], isTrue);
      expect(find.byType(TenantLoginScreen), findsNothing);
      expect(find.byType(AppShell), findsWidgets);
      expect(SessionStorage.loadSession()?.authToken, _jwtShapedToken);
    });

    testWidgets(
        'stored Super Admin session opened at the site root resumes the '
        'admin portal instead of the login form', (tester) async {
      tester.view.physicalSize = const Size(1440, 1024);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      SessionStorage.saveSession(
        SavedSessionState(
          activeTenant: 'adeco',
          authToken: _jwtShapedToken,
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

      await http.runWithClient(() async {
        // Non-web tests see an empty Uri.base.path — the bare `/` branch.
        await tester.pumpWidget(const TashilDataSharingApp());
        await tester.pumpAndSettle();
      }, () => _backend(<Map<String, dynamic>>[]));

      expect(find.byType(SuperAdminScreen), findsWidgets);
      expect(find.byType(TenantLoginScreen), findsNothing);
      expect(SessionStorage.loadSession()?.authToken, _jwtShapedToken);
    });

    testWidgets(
        'a rejected token (401 on the boot probe) still shows the login form '
        'with the remembered email prefilled', (tester) async {
      tester.view.physicalSize = const Size(1440, 1024);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      SessionStorage.saveRememberedEmail(_vendorEmail);
      SessionStorage.saveSession(
        SavedSessionState(
          activeTenant: 'adeco',
          authToken: 'expired.jwt.token',
          currentUserJson: TenantUserModel(
            userId: 'user-adeco-admin-01',
            tenantId: 'adeco',
            email: _vendorEmail,
            fullName: 'Adeco Admin',
            role: 'vendor_admin',
          ).toJson(),
          showSuperAdmin: false,
          isLoginMode: false,
        ),
      );

      await http.runWithClient(() async {
        await tester.pumpWidget(const TashilDataSharingApp());
        await tester.pumpAndSettle();
      }, () => MockClient((req) async {
            if (req.url.path.endsWith('/api/v1/me')) {
              return http.Response('{"error":"unauthorized"}', 401);
            }
            return http.Response('{}', 200);
          }));

      expect(find.byType(TenantLoginScreen), findsOneWidget);
      expect(SessionStorage.loadSession()?.authToken ?? '', isEmpty);
      expect(_emailText(tester), _vendorEmail);
      expect(_rememberTicked(tester), isTrue);
    });
  });
}
