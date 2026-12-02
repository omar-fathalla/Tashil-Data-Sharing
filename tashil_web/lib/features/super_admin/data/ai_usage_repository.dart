import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../../core/network/api_client.dart';
import '../../../core/network/api_endpoints.dart';
import '../../../core/network/backend_http.dart';
import 'ai_usage_models.dart';

enum AiUsageFailureKind { forbidden, network, server }

class AiUsageException implements Exception {
  const AiUsageException(this.kind, {this.statusCode, this.message = ''});

  final AiUsageFailureKind kind;
  final int? statusCode;
  final String message;

  @override
  String toString() => 'AiUsageException($kind, $statusCode, $message)';
}

abstract class AiUsageRepository {
  /// [month] is `YYYY-MM` (UTC); null asks for the current month.
  Future<AiUsageSummary> load({String? month});
}

class HttpAiUsageRepository implements AiUsageRepository {
  HttpAiUsageRepository(this.api);

  final ApiClient api;

  @override
  Future<AiUsageSummary> load({String? month}) async {
    try {
      final req = http.Request(
        'GET',
        Uri.parse(ApiEndpoints.adminAiUsage(month: month)),
      )..headers.addAll(api.requestHeaders);
      // Live numbers: bypass the GET stale-while-revalidate cache.
      final streamed = await BackendHttp.send(req, invalidateCache: false)
          .timeout(const Duration(seconds: 30));
      final res = await http.Response.fromStream(streamed);
      if (res.statusCode == 401 || res.statusCode == 403) {
        throw AiUsageException(AiUsageFailureKind.forbidden,
            statusCode: res.statusCode);
      }
      if (res.statusCode != 200) {
        throw AiUsageException(AiUsageFailureKind.server,
            statusCode: res.statusCode);
      }
      final body = jsonDecode(utf8.decode(res.bodyBytes));
      if (body is! Map) {
        throw const AiUsageException(AiUsageFailureKind.server);
      }
      return AiUsageSummary.fromJson(Map<String, dynamic>.from(body));
    } on AiUsageException {
      rethrow;
    } on TimeoutException {
      throw const AiUsageException(AiUsageFailureKind.network);
    } on http.ClientException {
      throw const AiUsageException(AiUsageFailureKind.network);
    } on FormatException {
      throw const AiUsageException(AiUsageFailureKind.server);
    }
  }
}
