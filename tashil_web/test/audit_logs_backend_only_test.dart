import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tashil_web/core/network/api_client.dart';
import 'package:tashil_web/core/network/backend_http.dart';
import 'package:tashil_web/core/theme/app_theme.dart';
import 'package:tashil_web/features/super_admin/presentation/widgets/audit_logs_panel.dart';

Map<String, dynamic> _row(String id, String tenant, {String action = 'AUTH_LOGIN'}) => {
      'log_id': id,
      'tenant_id': tenant,
      'user_email': 'user@$tenant.example',
      'user_role': 'vendor_admin',
      'action': action,
      'resource': '/res/$id',
      'details': 'backend row $id',
      'status': 'SUCCESS',
      'created_at': '2026-12-04T10:00:00Z',
    };

ApiClient _super({required bool demo}) {
  final c = ApiClient(tenantId: 'system', allowMockFallback: demo);
  c.currentUser = TenantUserModel(
    userId: 'u-super',
    tenantId: 'system',
    email: 'super@tashil.example',
    fullName: 'Super Admin',
    role: 'super_admin',
  );
  return c;
}

Future<T> _withBackend<T>(
  Future<http.Response> Function(http.Request req) handler,
  Future<T> Function() body,
) =>
    http.runWithClient(body, () => MockClient(handler));

http.Response _json(Object body, [int status = 200]) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => BackendHttp.cache.invalidateAll());

  group('a backend answer is never mixed with demo entries', () {
    for (final demo in [true, false]) {
      test('rows: only the backend rows come back (demo mode: $demo)', () async {
        final logs = await _withBackend(
          (_) async => _json([_row('srv_1', 'adeco'), _row('srv_2', 'pepsi')]),
          () => _super(demo: demo).getAuditLogs(),
        );
        expect(logs.map((l) => l.logId), ['srv_1', 'srv_2']);
        expect(logs.any((l) => l.logId.startsWith('aud_')), isFalse);
      });

      test('empty list stays empty (demo mode: $demo)', () async {
        final asList = await _withBackend(
          (_) async => _json([]),
          () => _super(demo: demo).getAuditLogs(),
        );
        expect(asList, isEmpty);
        BackendHttp.cache.invalidateAll();
        final asMap = await _withBackend(
          (_) async => _json({'logs': []}),
          () => _super(demo: demo).getAuditLogs(),
        );
        expect(asMap, isEmpty);
      });
    }

    test('entries recorded locally are not appended to a backend answer', () async {
      final client = _super(demo: true);
      await client.recordAuditLog(
        action: 'EXPORT_EXCEL',
        resource: 'local_only.csv',
        details: 'recorded while offline',
      );
      final logs = await _withBackend(
        (_) async => _json([_row('srv_1', 'adeco')]),
        () => client.getAuditLogs(),
      );
      expect(logs.map((l) => l.logId), ['srv_1']);
    });

    test('a tenant admin still sees only their own backend rows', () async {
      final client = ApiClient(tenantId: 'tenant-adeco', allowMockFallback: true);
      client.currentUser = TenantUserModel(
        userId: 'u-adeco',
        tenantId: 'adeco',
        email: 'admin@adeco.example',
        fullName: 'Adeco Admin',
        role: 'vendor_admin',
      );
      final logs = await _withBackend(
        (_) async => _json([_row('srv_1', 'adeco'), _row('srv_2', 'pepsi')]),
        () => client.getAuditLogs(),
      );
      expect(logs.map((l) => l.logId), ['srv_1']);
    });

    test('the action filter is sent to the backend and applied to its rows', () async {
      Uri? seen;
      final logs = await _withBackend(
        (req) async {
          seen = req.url;
          return _json([
            _row('srv_1', 'adeco', action: 'EXPORT_EXCEL'),
            _row('srv_2', 'adeco', action: 'AUTH_LOGIN'),
          ]);
        },
        () => _super(demo: false).getAuditLogs(actionFilter: 'EXPORT'),
      );
      expect(seen?.queryParameters['action'], 'EXPORT');
      expect(logs.map((l) => l.logId), ['srv_1']);
    });
  });

  group('demo entries appear only in the explicit offline/demo mode', () {
    test('demo mode: an unreachable backend falls back to the demo entries', () async {
      final logs = await _withBackend(
        (_) async => throw http.ClientException('offline'),
        () => _super(demo: true).getAuditLogs(),
      );
      expect(logs, isNotEmpty);
      expect(logs.any((l) => l.logId.startsWith('aud_')), isTrue);
    });

    test('demo mode: a server error falls back to the demo entries', () async {
      final logs = await _withBackend(
        (_) async => _json({'error': 'boom'}, 500),
        () => _super(demo: true).getAuditLogs(),
      );
      expect(logs.any((l) => l.logId.startsWith('aud_')), isTrue);
    });

    test('real mode: an unreachable backend throws instead of showing demo rows', () async {
      await expectLater(
        _withBackend(
          (_) async => throw http.ClientException('offline'),
          () => _super(demo: false).getAuditLogs(),
        ),
        throwsA(isA<ServerConnectionException>()),
      );
    });

    test('real mode: a server error throws instead of showing demo rows', () async {
      await expectLater(
        _withBackend(
          (_) async => _json({'error': 'boom'}, 500),
          () => _super(demo: false).getAuditLogs(),
        ),
        throwsA(isA<ServerConnectionException>()),
      );
    });
  });

  group('AuditLogsPanel', () {
    Future<void> pump(WidgetTester tester, ApiClient client,
        Future<http.Response> Function(http.Request) handler) async {
      await tester.binding.setSurfaceSize(const Size(1280, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await http.runWithClient(() async {
        await tester.pumpWidget(MaterialApp(
          theme: AppTheme.light(),
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(body: SingleChildScrollView(child: AuditLogsPanel(apiClient: client))),
          ),
        ));
        await tester.pumpAndSettle();
      }, () => MockClient(handler));
    }

    testWidgets('real mode: a failed load shows an error with retry, not demo rows',
        (tester) async {
      await pump(tester, _super(demo: false), (_) async => _json({'error': 'x'}, 503));
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('audit_logs_error')), findsOneWidget);
      expect(find.text('تعذّر تحميل سجلات التدقيق'), findsOneWidget);
      expect(find.byKey(const ValueKey('audit_logs_retry')), findsOneWidget);
      expect(find.byKey(const ValueKey('audit_logs_table')), findsNothing);
    });

    testWidgets('an empty backend list shows the empty state, not demo rows',
        (tester) async {
      await pump(tester, _super(demo: true), (_) async => _json([]));
      expect(find.byKey(const ValueKey('audit_logs_error')), findsNothing);
      expect(find.text('لا توجد سجلات مطابقة للفلتر المحدد'), findsOneWidget);
      expect(find.byKey(const ValueKey('audit_logs_table')), findsNothing);
    });
  });
}
