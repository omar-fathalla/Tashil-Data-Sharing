// TDS-30: password change / admin reset never report a fake success.
import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tashil_web/core/network/api_client.dart';
import 'package:tashil_web/core/network/password_reset.dart';

ApiClient _client({required bool superAdmin, bool demo = true}) {
  final c = ApiClient(
      tenantId: superAdmin ? 'system' : 'adeco', allowMockFallback: demo);
  c.authToken = 'tok-old';
  c.currentUser = TenantUserModel(
    userId: 'u1',
    tenantId: superAdmin ? 'system' : 'adeco',
    email: superAdmin ? 'super@tashil.example' : 'admin@adeco.example',
    fullName: 'User',
    role: superAdmin ? 'super_admin' : 'vendor_admin',
  );
  return c;
}

Future<T> _with<T>(
  Future<http.Response> Function(http.Request req) handler,
  Future<T> Function() body,
) =>
    http.runWithClient(body, () => MockClient(handler));

http.Response _json(Object body, [int status = 200]) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

typedef _Call = Future<String> Function(ApiClient c);

void main() {
  final calls = <String, (_Call, bool)>{
    'changePassword': (
      (c) => c.changePassword(
          oldPassword: 'OldPass123', newPassword: 'NewPass456'),
      false,
    ),
    'adminResetTenantPassword': (
      (c) => c.adminResetTenantPassword('adeco'),
      true
    ),
  };

  for (final entry in calls.entries) {
    final name = entry.key;
    final (call, superAdmin) = entry.value;

    group(name, () {
      for (final demo in [true, false]) {
        test(
            'network error -> PasswordWriteException, no fallback (demo: $demo)',
            () async {
          final c = _client(superAdmin: superAdmin, demo: demo);
          await expectLater(
            _with((_) async => throw http.ClientException('offline'),
                () => call(c)),
            throwsA(isA<PasswordWriteException>()
                .having((e) => e.statusCode, 'statusCode', isNull)
                .having((e) => e.message, 'message', contains('تعذر الاتصال'))),
          );
        });
      }

      test('timeout -> PasswordWriteException', () async {
        final saved = ApiClient.passwordWriteTimeout;
        ApiClient.passwordWriteTimeout = const Duration(milliseconds: 50);
        addTearDown(() => ApiClient.passwordWriteTimeout = saved);
        final c = _client(superAdmin: superAdmin);
        final never = Completer<http.Response>();
        await expectLater(
          _with((_) => never.future, () => call(c)),
          throwsA(isA<PasswordWriteException>()
              .having((e) => e.statusCode, 'statusCode', isNull)
              .having((e) => e.message, 'message', contains('انتهت مهلة'))),
        );
      });

      test('4xx with empty body -> failure with status, not success', () async {
        final c = _client(superAdmin: superAdmin);
        await expectLater(
          _with((_) async => http.Response('', 403), () => call(c)),
          throwsA(isA<PasswordWriteException>()
              .having((e) => e.statusCode, 'statusCode', 403)
              .having((e) => e.message, 'message', contains('403'))),
        );
      });

      for (final status in [400, 401, 422, 500, 503]) {
        test('$status with error body -> server error shown', () async {
          final c = _client(superAdmin: superAdmin);
          await expectLater(
            _with(
                (_) async => _json({'error': 'server says no $status'}, status),
                () => call(c)),
            throwsA(isA<PasswordWriteException>()
                .having((e) => e.statusCode, 'statusCode', status)
                .having((e) => e.message, 'message', 'server says no $status')),
          );
        });
      }

      test('result never contains the old fixed fallback password', () async {
        final c = _client(superAdmin: superAdmin);
        try {
          await _with((_) async => http.Response('', 500), () => call(c));
          fail('expected a failure');
        } on PasswordWriteException catch (e) {
          expect(e.message, isNot(contains('Tsh!Reset2026')));
        }
      });
    });
  }

  group('real success', () {
    test('changePassword returns server message and stores the fresh token',
        () async {
      final c = _client(superAdmin: false);
      late http.Request seen;
      final msg = await _with((req) async {
        seen = req;
        return _json({'message': 'تم بنجاح من الخادم', 'token': 'tok-new'});
      },
          () => c.changePassword(
              oldPassword: 'OldPass123', newPassword: 'NewPass456'));
      expect(msg, 'تم بنجاح من الخادم');
      expect(c.authToken, 'tok-new');
      expect(seen.url.path, '/api/v1/auth/change-password');
      expect(jsonDecode(seen.body),
          {'old_password': 'OldPass123', 'new_password': 'NewPass456'});
    });

    test('adminResetTenantPassword returns the server temporary password',
        () async {
      final c = _client(superAdmin: true);
      late http.Request seen;
      final pass = await _with((req) async {
        seen = req;
        return _json({'temporary_password': 'Srv!Temp-9x2'});
      }, () => c.adminResetTenantPassword('adeco'));
      expect(pass, 'Srv!Temp-9x2');
      expect(seen.url.path, '/api/v1/admin/tenants/adeco/reset-password');
      expect(seen.headers['X-Tenant-ID'], 'system');
    });

    test('adminResetTenantPassword: 200 without a password is a failure',
        () async {
      final c = _client(superAdmin: true);
      await expectLater(
        _with((_) async => _json({'message': 'ok'}),
            () => c.adminResetTenantPassword('adeco')),
        throwsA(isA<PasswordWriteException>()),
      );
    });
  });
}
