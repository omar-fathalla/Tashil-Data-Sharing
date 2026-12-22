// TDS-32: Super Admin identity is enforced only on the server; no client-side
// email salt or SHA-256 digest constants exist in the web client.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tashil_web/core/network/api_client.dart';
import 'package:tashil_web/core/security/zero_trust_digest.dart';
import 'package:tashil_web/core/theme/app_theme.dart';
import 'package:tashil_web/core/theme/m3_color_roles.dart';
import 'package:tashil_web/features/auth/presentation/screens/super_admin_login_screen.dart';

http.Response _loginJson({required String role, required String email}) =>
    http.Response(
      jsonEncode({
        'token': 'hdr.payload.sig',
        'user': {
          'user_id': 'u-1',
          'tenant_id': role == 'super_admin' ? 'system' : 'adeco',
          'email': email,
          'full_name': 'User',
          'role': role,
        },
        'tenant': {
          'tenant_id': role == 'super_admin' ? 'system' : 'adeco',
          'slug': role == 'super_admin' ? 'system' : 'adeco',
          'display_name': 'System',
        },
      }),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

void main() {
  group('ZeroTrustDigest token shape', () {
    test('rejects empty, demo, legacy zt-sa, and malformed tokens', () {
      expect(ZeroTrustDigest.isVerifiedSuperAdminToken(null), isFalse);
      expect(ZeroTrustDigest.isVerifiedSuperAdminToken(''), isFalse);
      expect(ZeroTrustDigest.isVerifiedSuperAdminToken('demo-superadmin-token'), isFalse);
      expect(ZeroTrustDigest.isVerifiedSuperAdminToken('zt-sa-12345-abcdef'), isFalse);
      expect(ZeroTrustDigest.isVerifiedSuperAdminToken('not.a.valid.jwt'), isFalse);
      expect(ZeroTrustDigest.isVerifiedSuperAdminToken('only.two'), isFalse);
      expect(ZeroTrustDigest.isVerifiedSuperAdminToken('a..c'), isFalse);
    });

    test('accepts a 3-part backend JWT', () {
      expect(ZeroTrustDigest.isVerifiedSuperAdminToken('eyJ.eyJ.sig'), isTrue);
    });

    test('zero_trust_digest.dart contains no salt or SHA-256 digest constants', () {
      final src = File('lib/core/security/zero_trust_digest.dart').readAsStringSync();
      expect(src, isNot(contains('TashilZeroTrust')));
      expect(RegExp(r'[0-9a-f]{64}').hasMatch(src), isFalse);
    });
  });

  group('SuperAdminLoginScreen relies on server role only', () {
    testWidgets('accepts any email when server returns role=super_admin', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final client = ApiClient(tenantId: 'system');
      LoginResultModel? result;

      await http.runWithClient(() async {
        await tester.pumpWidget(MaterialApp(
          theme: AppTheme.light(seedColor: TenantBrandSeeds.adminSeed),
          home: SuperAdminLoginScreen(
            apiClient: client,
            onLoginSuccess: (res) => result = res,
            onCancel: () {},
          ),
        ));
        await tester.pumpAndSettle();

        await tester.enterText(
            find.byKey(const ValueKey('super_admin_email_field')), 'ops@example.com');
        await tester.enterText(
            find.byKey(const ValueKey('super_admin_password_field')), 'ValidPass123!');
        await tester.tap(find.byType(FilledButton).first);
        await tester.pumpAndSettle();
      }, () => MockClient((_) async => _loginJson(role: 'super_admin', email: 'ops@example.com')));

      expect(result, isNotNull);
      expect(result!.user.isSuperAdmin, isTrue);
    });

    testWidgets('rejects non-super_admin role returned by server and clears token', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final client = ApiClient(tenantId: 'system');
      LoginResultModel? result;

      await http.runWithClient(() async {
        await tester.pumpWidget(MaterialApp(
          theme: AppTheme.light(seedColor: TenantBrandSeeds.adminSeed),
          home: SuperAdminLoginScreen(
            apiClient: client,
            onLoginSuccess: (res) => result = res,
            onCancel: () {},
          ),
        ));
        await tester.pumpAndSettle();

        await tester.enterText(
            find.byKey(const ValueKey('super_admin_email_field')), 'user@adeco.com');
        await tester.enterText(
            find.byKey(const ValueKey('super_admin_password_field')), 'ValidPass123!');
        await tester.tap(find.byType(FilledButton).first);
        await tester.pumpAndSettle();
      }, () => MockClient((_) async => _loginJson(role: 'vendor_admin', email: 'user@adeco.com')));

      expect(result, isNull);
      expect(client.authToken, isEmpty);
      expect(client.currentUser, isNull);
    });
  });
}
