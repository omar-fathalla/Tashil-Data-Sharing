import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../../core/network/api_client.dart';
import '../../../core/network/api_endpoints.dart';
import '../../../core/network/backend_http.dart';
import 'oos_chat_models.dart';

enum OosChatFailureKind {
  /// Backend chat is not enabled (404 / 501 / 503 on `/oos-chat/*`).
  disabled,

  /// 429 `daily_quota_exceeded`.
  quotaExceeded,

  /// A saved report that does not exist (or belongs to someone else).
  notFound,

  /// 413: the saved report is over the document size limit.
  tooLarge,

  /// Any other 4xx with a server message.
  badRequest,

  /// 401 / 403.
  unauthorized,

  /// No response: offline, DNS, timeout.
  network,

  /// Unexpected 5xx or an unreadable body.
  server,
}

class OosChatException implements Exception {
  const OosChatException(
    this.kind, {
    this.message = '',
    this.statusCode,
    this.quota,
  });

  final OosChatFailureKind kind;

  /// Server-provided text (Arabic). Empty when none.
  final String message;
  final int? statusCode;
  final OosQuota? quota;

  @override
  String toString() => 'OosChatException($kind, $statusCode, $message)';
}

abstract class OosChatRepository {
  Future<OosQuota> quota();

  /// Best-effort example questions from the tool catalog. Empty on failure.
  Future<List<String>> exampleQuestions();

  Future<OosReport> ask(String question);

  Future<List<OosSavedReport>> listReports();

  Future<OosSavedReport> saveReport({
    required String title,
    required OosReport report,
    required OosSaveMode mode,
    bool pinned = false,
  });

  Future<OosSavedReport> updateReport(
    String id, {
    String? title,
    bool? pinned,
    OosSaveMode? mode,
  });

  Future<void> deleteReport(String id);

  Future<OosSavedReport> rerunReport(String id);
}

class HttpOosChatRepository implements OosChatRepository {
  HttpOosChatRepository(this.api);

  final ApiClient api;

  static const _askTimeout = Duration(seconds: 120);
  static const _readTimeout = Duration(seconds: 25);

  Map<String, String> get _headers => {
        ...api.requestHeaders,
        'Content-Type': 'application/json',
      };

  /// Goes through [BackendHttp.send] so a 401 still ends the session, but skips
  /// the GET stale-while-revalidate cache (quota and reports must be live) and
  /// never bumps the global data revision (chat writes do not change
  /// warehouse-backed screens).
  Future<http.Response> _send(
    String method,
    String url, {
    Object? body,
    Duration timeout = _readTimeout,
    bool resourceById = false,
  }) async {
    try {
      final req = http.Request(method, Uri.parse(url))
        ..headers.addAll(_headers);
      if (body != null) req.body = jsonEncode(body);
      final streamed =
          await BackendHttp.send(req, invalidateCache: false).timeout(timeout);
      final res = await http.Response.fromStream(streamed);
      if (res.statusCode >= 200 && res.statusCode < 300) return res;
      throw _failure(res, resourceById: resourceById);
    } on OosChatException {
      rethrow;
    } on TimeoutException {
      throw const OosChatException(OosChatFailureKind.network);
    } on http.ClientException {
      throw const OosChatException(OosChatFailureKind.network);
    }
  }

  static Map<String, dynamic>? _json(http.Response res) {
    try {
      final d = jsonDecode(utf8.decode(res.bodyBytes));
      return d is Map ? Map<String, dynamic>.from(d) : null;
    } catch (_) {
      return null;
    }
  }

  static OosChatException _failure(http.Response res,
      {required bool resourceById}) {
    final code = res.statusCode;
    final j = _json(res);
    final msg = '${j?['error'] ?? ''}';
    final apiCode = '${j?['code'] ?? ''}';
    if (code == 429) {
      return OosChatException(
        OosChatFailureKind.quotaExceeded,
        message: msg,
        statusCode: code,
        quota: j?['quota'] is Map
            ? OosQuota.fromJson(Map<String, dynamic>.from(j!['quota'] as Map))
            : null,
      );
    }
    if (code == 401 || code == 403) {
      return OosChatException(OosChatFailureKind.unauthorized,
          message: msg, statusCode: code);
    }
    if (code == 413) {
      return OosChatException(OosChatFailureKind.tooLarge,
          message: msg, statusCode: code);
    }
    if (code == 404) {
      // A JSON body means a handler answered (missing saved report); a bare
      // router 404 means the chat routes are not deployed.
      if (resourceById && j != null && msg.isNotEmpty) {
        return OosChatException(OosChatFailureKind.notFound,
            message: msg, statusCode: code);
      }
      return OosChatException(OosChatFailureKind.disabled,
          message: msg, statusCode: code);
    }
    if (code == 501 || code == 503 || _isDisabledSignal(apiCode, msg)) {
      return OosChatException(OosChatFailureKind.disabled,
          message: msg, statusCode: code);
    }
    if (code >= 500) {
      return OosChatException(OosChatFailureKind.server,
          message: msg, statusCode: code);
    }
    return OosChatException(OosChatFailureKind.badRequest,
        message: msg, statusCode: code);
  }

  static bool _isDisabledSignal(String apiCode, String msg) =>
      apiCode == 'chat_disabled' ||
      apiCode == 'feature_disabled' ||
      msg.contains('غير متاحة حاليًا');

  static Map<String, dynamic> _object(http.Response res) {
    final j = _json(res);
    if (j == null) throw const OosChatException(OosChatFailureKind.server);
    return j;
  }

  @override
  Future<OosQuota> quota() async {
    final j = _object(await _send('GET', ApiEndpoints.oosChatQuota));
    final q = j['quota'];
    if (q is! Map) throw const OosChatException(OosChatFailureKind.server);
    return OosQuota.fromJson(Map<String, dynamic>.from(q));
  }

  @override
  Future<List<String>> exampleQuestions() async {
    try {
      final j = _object(await _send('GET', ApiEndpoints.oosChatTools));
      final out = <String>[];
      for (final t in (j['tools'] is List ? j['tools'] as List : const [])) {
        if (t is! Map) continue;
        final ex = t['examples_ar'];
        if (ex is List && ex.isNotEmpty && '${ex.first}'.trim().isNotEmpty) {
          out.add('${ex.first}'.trim());
        }
      }
      return out;
    } on OosChatException {
      return const [];
    }
  }

  @override
  Future<OosReport> ask(String question) async {
    final res = await _send(
      'POST',
      ApiEndpoints.oosChatAsk,
      body: {'question': question},
      timeout: _askTimeout,
    );
    return OosReport.fromJson(_object(res));
  }

  @override
  Future<List<OosSavedReport>> listReports() async {
    final j = _object(await _send('GET', ApiEndpoints.oosChatReports));
    final items = j['reports'];
    return [
      for (final e in (items is List ? items : const []))
        if (e is Map) OosSavedReport.fromJson(Map<String, dynamic>.from(e)),
    ]..sort(OosSavedReport.compare);
  }

  @override
  Future<OosSavedReport> saveReport({
    required String title,
    required OosReport report,
    required OosSaveMode mode,
    bool pinned = false,
  }) async {
    final payload = Map<String, dynamic>.from(report.raw)..remove('quota');
    final res = await _send('POST', ApiEndpoints.oosChatReports, body: {
      'title_ar': title,
      'question': report.question,
      'mode': mode.wire,
      'pinned': pinned,
      'report': payload,
    });
    return OosSavedReport.fromJson(_object(res));
  }

  @override
  Future<OosSavedReport> updateReport(
    String id, {
    String? title,
    bool? pinned,
    OosSaveMode? mode,
  }) async {
    final res = await _send(
      'PATCH',
      ApiEndpoints.oosChatReport(id),
      body: {
        if (title != null) 'title_ar': title,
        if (pinned != null) 'pinned': pinned,
        if (mode != null) 'mode': mode.wire,
      },
      resourceById: true,
    );
    return OosSavedReport.fromJson(_object(res));
  }

  @override
  Future<void> deleteReport(String id) async {
    await _send('DELETE', ApiEndpoints.oosChatReport(id), resourceById: true);
  }

  @override
  Future<OosSavedReport> rerunReport(String id) async {
    final res = await _send(
      'POST',
      ApiEndpoints.oosChatReportRerun(id),
      timeout: _askTimeout,
      resourceById: true,
    );
    return OosSavedReport.fromJson(_object(res));
  }
}
