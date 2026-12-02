import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tashil_web/core/network/api_client.dart';
import 'package:tashil_web/core/network/api_endpoints.dart';
import 'package:tashil_web/core/network/backend_http.dart';
import 'package:tashil_web/features/super_admin/data/ai_usage_repository.dart';

void main() {
  setUp(() {
    BackendHttp.cache.clear();
    BackendHttp.onResponseStatus = null;
    ApiClient.onSessionExpired = null;
  });

  Future<T> withBackend<T>(
    Future<T> Function(AiUsageRepository repo) body,
    Future<http.Response> Function(http.Request req) handler,
  ) {
    return http.runWithClient(
      () => body(HttpAiUsageRepository(
        ApiClient(
          tenantId: 'system',
          authToken: 'super-token',
          allowMockFallback: false,
        ),
      )),
      () => MockClient(handler),
    );
  }

  test('endpoint carries the month and the recent limit', () {
    final url = ApiEndpoints.adminAiUsage(month: '2026-12');
    expect(Uri.parse(url).path, '/api/v1/admin/ai-usage');
    expect(
        Uri.parse(url).queryParameters, {'recent': '50', 'month': '2026-12'});
    expect(Uri.parse(ApiEndpoints.adminAiUsage()).queryParameters,
        {'recent': '50'});
  });

  test('loads and parses the summary with the caller token', () async {
    http.Request? seen;
    final summary =
        await withBackend((repo) => repo.load(month: '2026-11'), (req) async {
      seen = req;
      return http.Response(
        jsonEncode({
          'month': '2026-11',
          'spend': {'month_spend_usd': 1.5, 'monthly_credit_usd': 200},
          'questions': {'month': 3},
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    });
    expect(seen!.url.path, '/api/v1/admin/ai-usage');
    expect(seen!.url.queryParameters['month'], '2026-11');
    expect(seen!.headers['Authorization'], 'Bearer super-token');
    expect(summary.month, '2026-11');
    expect(summary.spend.monthSpendUsd, 1.5);
    expect(summary.questions.month, 3);
    expect(summary.byTenant, isEmpty);
  });

  test('403 from a non super admin is reported as forbidden', () async {
    await expectLater(
      withBackend((repo) => repo.load(),
          (_) async => http.Response('{"error":"forbidden"}', 403)),
      throwsA(isA<AiUsageException>()
          .having((e) => e.kind, 'kind', AiUsageFailureKind.forbidden)),
    );
  });

  test('5xx and unreadable bodies are server errors, offline is network',
      () async {
    await expectLater(
      withBackend(
          (repo) => repo.load(), (_) async => http.Response('boom', 500)),
      throwsA(isA<AiUsageException>()
          .having((e) => e.kind, 'kind', AiUsageFailureKind.server)),
    );
    await expectLater(
      withBackend(
          (repo) => repo.load(), (_) async => http.Response('not json', 200)),
      throwsA(isA<AiUsageException>()
          .having((e) => e.kind, 'kind', AiUsageFailureKind.server)),
    );
    await expectLater(
      withBackend((repo) => repo.load(),
          (_) async => throw http.ClientException('offline')),
      throwsA(isA<AiUsageException>()
          .having((e) => e.kind, 'kind', AiUsageFailureKind.network)),
    );
  });
}
