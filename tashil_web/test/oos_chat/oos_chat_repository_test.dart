import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tashil_web/core/network/api_client.dart';
import 'package:tashil_web/features/oos_chat/data/oos_chat_models.dart';
import 'package:tashil_web/features/oos_chat/data/oos_chat_repository.dart';

import 'oos_chat_fixtures.dart';

http.Response _json(int code, Object body) => http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      code,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

Future<T> _with<T>(
  Future<http.Response> Function(http.Request) handler,
  Future<T> Function(HttpOosChatRepository repo) body,
) {
  final repo = HttpOosChatRepository(ApiClient(tenantId: 'adeco'));
  return http.runWithClient(
    () => body(repo),
    () => MockClient(handler),
  );
}

void main() {
  group('models', () {
    test('Report parses server strings verbatim and keeps the raw payload', () {
      final r = OosReport.fromJson(reportJson());
      expect(r.status, OosReportStatus.ok);
      expect(r.kpiChips.first.formattedValue, '91.4%');
      expect(r.kpiChips[1].formattedValue, '18,250');
      expect(r.tables.single.rows.first, ['مدينة بدر', '9,100.50 ج.م']);
      expect(r.tables.single.truncated, isTrue);
      expect(r.tables.single.rowCount, 14);
      expect(r.charts, hasLength(5));
      expect(r.charts.first.series.first.formattedValues, ['100', '60', '25']);
      expect(r.findings.first.citations.single.formattedValue, '14');
      expect(r.sources.single.maxPeriod, '2026-11');
    });

    test('status and mode parsing falls back safely', () {
      expect(OosReportStatus.parse('insufficient_data'),
          OosReportStatus.insufficientData);
      expect(OosReportStatus.parse('refused'), OosReportStatus.refused);
      expect(OosReportStatus.parse('anything'), OosReportStatus.ok);
      expect(OosSaveMode.parse('rerun'), OosSaveMode.rerun);
      expect(OosSaveMode.parse(null), OosSaveMode.snapshot);
    });

    test('saved reports sort pinned first then newest', () {
      final a = OosSavedReport.fromJson(
          savedJson(id: 'a', updatedAt: '2026-11-01T00:00:00Z'));
      final b = OosSavedReport.fromJson(
          savedJson(id: 'b', updatedAt: '2026-11-20T00:00:00Z'));
      final c = OosSavedReport.fromJson(
          savedJson(id: 'c', pinned: true, updatedAt: '2026-10-01T00:00:00Z'));
      final sorted = [a, b, c]..sort(OosSavedReport.compare);
      expect(sorted.map((e) => e.id), ['c', 'b', 'a']);
    });
  });

  group('HttpOosChatRepository', () {
    test('ask posts the question with auth and tenant headers', () async {
      late http.Request seen;
      final report = await _with((req) async {
        seen = req;
        return _json(200, reportJson());
      }, (repo) => repo.ask('ما أكثر العلامات نقصًا؟'));
      expect(seen.method, 'POST');
      expect(seen.url.path, '/api/v1/analytics/oos-chat/ask');
      expect(seen.headers['X-Tenant-ID'], isNotEmpty);
      expect(seen.headers['Authorization'], startsWith('Bearer '));
      expect(jsonDecode(seen.body), {'question': 'ما أكثر العلامات نقصًا؟'});
      expect(report.quota!.remaining, 47);
    });

    test('quota reads the quota object', () async {
      final q = await _with(
        (req) async => _json(200, {
          'quota': {'limit': 50, 'used': 50, 'remaining': 0}
        }),
        (repo) => repo.quota(),
      );
      expect(q.exhausted, isTrue);
      expect(q.limit, 50);
    });

    test('429 daily_quota_exceeded maps to quotaExceeded with quota', () async {
      await expectLater(
        _with(
          (req) async => _json(429, {
            'error': 'تم الوصول للحد اليومي',
            'code': 'daily_quota_exceeded',
            'quota': {'limit': 50, 'used': 50, 'remaining': 0},
          }),
          (repo) => repo.ask('س'),
        ),
        throwsA(isA<OosChatException>()
            .having((e) => e.kind, 'kind', OosChatFailureKind.quotaExceeded)
            .having((e) => e.quota?.limit, 'limit', 50)),
      );
    });

    for (final c in [
      (404, 'text', 'disabled'),
      (501, 'json', 'disabled'),
      (503, 'json', 'disabled'),
    ]) {
      test('status ${c.$1} on the chat routes means the service is disabled',
          () async {
        await expectLater(
          _with(
            (req) async => c.$2 == 'text'
                ? http.Response('404 page not found', c.$1)
                : _json(c.$1, {'error': 'x'}),
            (repo) => repo.quota(),
          ),
          throwsA(isA<OosChatException>()
              .having((e) => e.kind, 'kind', OosChatFailureKind.disabled)),
        );
      });
    }

    test('400 "service unavailable" message is treated as disabled', () async {
      await expectLater(
        _with(
          (req) async =>
              _json(400, {'error': 'خدمة محادثة البيانات غير متاحة حاليًا'}),
          (repo) => repo.ask('س'),
        ),
        throwsA(isA<OosChatException>()
            .having((e) => e.kind, 'kind', OosChatFailureKind.disabled)),
      );
    });

    test('other 400s keep the server message', () async {
      await expectLater(
        _with(
          (req) async => _json(400, {'error': 'question مطلوب'}),
          (repo) => repo.ask('س'),
        ),
        throwsA(isA<OosChatException>()
            .having((e) => e.kind, 'kind', OosChatFailureKind.badRequest)
            .having((e) => e.message, 'message', 'question مطلوب')),
      );
    });

    test('missing saved report (JSON 404 on an id route) is notFound',
        () async {
      await expectLater(
        _with(
          (req) async => _json(404, {'error': 'التقرير المحفوظ غير موجود'}),
          (repo) => repo.deleteReport('x'),
        ),
        throwsA(isA<OosChatException>()
            .having((e) => e.kind, 'kind', OosChatFailureKind.notFound)),
      );
    });

    test('413 maps to tooLarge, 401 to unauthorized, 500 to server', () async {
      for (final (code, kind) in [
        (413, OosChatFailureKind.tooLarge),
        (401, OosChatFailureKind.unauthorized),
        (500, OosChatFailureKind.server),
      ]) {
        await expectLater(
          _with((req) async => _json(code, {'error': 'e'}),
              (repo) => repo.listReports()),
          throwsA(isA<OosChatException>().having((e) => e.kind, 'kind', kind)),
        );
      }
    });

    test('a transport failure maps to network', () async {
      await expectLater(
        _with((req) async => throw http.ClientException('offline'),
            (repo) => repo.quota()),
        throwsA(isA<OosChatException>()
            .having((e) => e.kind, 'kind', OosChatFailureKind.network)),
      );
    });

    test('listReports returns pinned first', () async {
      final list = await _with(
        (req) async => _json(200, {
          'reports': [
            savedJson(id: 'a', updatedAt: '2026-11-20T00:00:00Z'),
            savedJson(id: 'b', pinned: true, updatedAt: '2026-11-01T00:00:00Z'),
          ]
        }),
        (repo) => repo.listReports(),
      );
      expect(list.map((e) => e.id), ['b', 'a']);
    });

    test('saveReport sends the report without quota and the chosen mode',
        () async {
      late Map<String, dynamic> sent;
      final saved = await _with((req) async {
        sent = jsonDecode(req.body) as Map<String, dynamic>;
        return _json(201, savedJson(id: 'new', mode: 'rerun'));
      },
          (repo) => repo.saveReport(
                title: 'تقريري',
                report: OosReport.fromJson(reportJson()),
                mode: OosSaveMode.rerun,
              ));
      expect(sent['title_ar'], 'تقريري');
      expect(sent['mode'], 'rerun');
      expect(sent['question'], 'ما أكثر العلامات نقصًا؟');
      expect((sent['report'] as Map).containsKey('quota'), isFalse);
      expect(saved.mode, OosSaveMode.rerun);
    });

    test('update, delete and rerun hit the right routes', () async {
      final seen = <String>[];
      await _with((req) async {
        seen.add('${req.method} ${req.url.path}');
        if (req.method == 'DELETE') return _json(200, {'deleted': true});
        return _json(200, savedJson(id: 'a b'));
      }, (repo) async {
        await repo.updateReport('a b', title: 'جديد', pinned: true);
        await repo.rerunReport('a b');
        await repo.deleteReport('a b');
      });
      expect(seen, [
        'PATCH /api/v1/analytics/oos-chat/reports/a%20b',
        'POST /api/v1/analytics/oos-chat/reports/a%20b/rerun',
        'DELETE /api/v1/analytics/oos-chat/reports/a%20b',
      ]);
    });

    test('exampleQuestions is best effort', () async {
      final ok = await _with(
        (req) async => _json(200, {
          'tools': [
            {
              'examples_ar': ['سؤال أول', 'ثانٍ']
            },
            {'examples_ar': []},
          ]
        }),
        (repo) => repo.exampleQuestions(),
      );
      expect(ok, ['سؤال أول']);
      final none = await _with(
        (req) async => http.Response('nope', 404),
        (repo) => repo.exampleQuestions(),
      );
      expect(none, isEmpty);
    });
  });
}
