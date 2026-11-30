import 'package:tashil_web/features/oos_chat/data/oos_chat_models.dart';
import 'package:tashil_web/features/oos_chat/data/oos_chat_repository.dart';

Map<String, dynamic> cell(Object raw, String display) =>
    {'raw': raw, 'display': display};

Map<String, dynamic> reportJson({
  String id = 'rep_1',
  String question = 'ما أكثر العلامات نقصًا؟',
  String status = 'ok',
  String title = 'العلامات الأكثر نقصًا هذا الشهر',
  String summary = 'فيبا الأعلى نقصًا بنسبة 12.5% من الفروع.',
  Map<String, dynamic>? quota = const {
    'limit': 50,
    'used': 3,
    'remaining': 47,
    'day_utc': '2026-11-30',
    'reset_at': '2026-12-01T00:00:00Z',
  },
  bool full = true,
}) =>
    {
      'report_id': id,
      'tenant_id': 'adeco',
      'question': question,
      'status': status,
      'title_ar': title,
      'summary_ar': summary,
      'kpi_chips': full
          ? [
              {
                'id': 'osa',
                'label_ar': 'نسبة التوافر',
                'value': 91.4,
                'formatted_value': '91.4%',
                'unit': '',
                'delta_formatted': '-1.2 نقطة',
                'tone': 'warning',
                'source_tool': 'osa_summary',
              },
              {
                'id': 'loss',
                'label_ar': 'الفاقد اليومي',
                'value': 18250,
                'formatted_value': '18,250',
                'unit': 'ج.م',
                'tone': 'critical',
                'source_tool': 'loss',
              },
              {
                'id': 'branches',
                'label_ar': 'فروع متأثرة',
                'value': 14,
                'formatted_value': '14',
                'unit': '',
                'tone': 'neutral',
                'source_tool': 'branches',
              },
              {
                'id': 'ok',
                'label_ar': 'أصناف متوفرة',
                'value': 220,
                'formatted_value': '220',
                'unit': '',
                'tone': 'positive',
                'source_tool': 'ok',
              },
            ]
          : [],
      'tables': full
          ? [
              {
                'id': 't1',
                'title_ar': 'أعلى الفروع نقصًا',
                'columns': [
                  {
                    'key': 'branch',
                    'label_ar': 'الفرع',
                    'type': 'string',
                    'align': 'right'
                  },
                  {
                    'key': 'loss',
                    'label_ar': 'الفاقد',
                    'type': 'currency',
                    'align': 'left'
                  },
                ],
                'rows': [
                  [
                    cell('مدينة بدر', 'مدينة بدر'),
                    cell(9100.5, '9,100.50 ج.م')
                  ],
                  [cell('الشروق', 'الشروق'), cell(4200, '4,200.00 ج.م')],
                ],
                'row_count': 14,
                'truncated': true,
                'source_tool': 'branches',
              },
            ]
          : [],
      'charts': full
          ? [
              _chart('c_h', 'horizontal_bar', 'الفاقد حسب العلامة'),
              _chart('c_v', 'bar', 'النقص الشهري'),
              _chart('c_l', 'line', 'اتجاه التوافر'),
              _chart('c_s', 'stacked_bar', 'النقص حسب الفئة'),
              _chart('c_p', 'pie', 'حصة العلامات'),
            ]
          : [],
      'findings': full
          ? [
              {
                'severity': 'critical',
                'title_ar': 'نقص حرج في فيبا',
                'body_ar': 'انعدم الصنف في 14 فرعًا.',
                'citations': [
                  {
                    'fact_id': 'f1',
                    'metric': 'فروع منعدمة',
                    'entity': 'فيبا',
                    'value': 14,
                    'formatted_value': '14',
                    'source_tool': 'branches',
                  }
                ],
              },
              {
                'severity': 'positive',
                'title_ar': 'تحسن في نيفيا',
                'body_ar': 'ارتفع التوافر.'
              },
            ]
          : [],
      'recommendations': full
          ? [
              {
                'priority': 'high',
                'title_ar': 'أعد التوريد لفيبا',
                'action_ar': 'ارفع حد إعادة الطلب للفروع المتأثرة.',
              },
            ]
          : [],
      'sources': full
          ? [
              {
                'tool_name': 'branch_oos',
                'title_ar': 'نواقص الفروع',
                'tables': ['oos_daily'],
                'params': {},
                'row_count': 14,
                'bytes_processed': 1000,
                'cache_hit': true,
                'duration_ms': 20,
                'freshness': {
                  'min_period': '2026-10',
                  'max_period': '2026-11',
                  'last_ingested_at': '2026-11-29T22:00:00Z',
                  'queried_at': '2026-11-30T10:00:00Z',
                },
              },
            ]
          : [],
      'model_used': 'gemini-3.8-flash',
      'mapping_source': 'ai',
      'generated_at': '2026-11-30T10:00:00Z',
      'read_only': true,
      if (quota != null) 'quota': quota,
    };

Map<String, dynamic> _chart(String id, String type, String title) => {
      'id': id,
      'type': type,
      'title_ar': title,
      'unit': 'ج.م',
      'categories': ['فيبا', 'نيفيا', 'ديري'],
      'series': [
        {
          'name_ar': 'الفاقد',
          'field': 'loss',
          'values': [100.0, 60.0, 25.0],
          'formatted_values': ['100', '60', '25'],
        },
        if (type == 'stacked_bar' || type == 'bar')
          {
            'name_ar': 'السنة الماضية',
            'field': 'ly',
            'values': [80.0, 70.0, 10.0],
            'formatted_values': ['80', '70', '10'],
          },
      ],
      'source_tool': 'x',
    };

Map<String, dynamic> savedJson({
  String id = 's1',
  String title = 'تقرير النواقص',
  String mode = 'snapshot',
  bool pinned = false,
  String updatedAt = '2026-11-30T09:00:00Z',
  Map<String, dynamic>? snapshot,
}) =>
    {
      'id': id,
      'tenant_id': 'adeco',
      'user_id': 'u1',
      'title_ar': title,
      'question': 'ما أكثر العلامات نقصًا؟',
      'mode': mode,
      'pinned': pinned,
      'snapshot': snapshot ?? reportJson(id: 'rep_$id', quota: null),
      'created_at': '2026-11-30T09:00:00Z',
      'updated_at': updatedAt,
      'last_run_at': updatedAt,
    };

/// In-memory repository for widget tests. Every call is recorded.
class FakeOosChatRepository implements OosChatRepository {
  FakeOosChatRepository({
    OosQuota? quota,
    List<OosSavedReport>? saved,
    this.examples = const [],
  })  : quotaValue = quota ?? const OosQuota(limit: 50, used: 3, remaining: 47),
        savedValue = [...?saved];

  OosQuota quotaValue;
  List<OosSavedReport> savedValue;
  List<String> examples;
  final List<String> calls = [];

  Object? quotaError;
  Object? Function(String question)? askHandler;
  Object? savedListError;
  Object? mutationError;

  OosReport Function(String question) askResult =
      (q) => OosReport.fromJson(reportJson(question: q));

  Future<void> Function()? askGate;

  @override
  Future<OosQuota> quota() async {
    calls.add('quota');
    final e = quotaError;
    if (e != null) throw e;
    return quotaValue;
  }

  @override
  Future<List<String>> exampleQuestions() async {
    calls.add('examples');
    return examples;
  }

  @override
  Future<OosReport> ask(String question) async {
    calls.add('ask:$question');
    if (askGate != null) await askGate!();
    final e = askHandler?.call(question);
    if (e is Exception) throw e;
    return askResult(question);
  }

  @override
  Future<List<OosSavedReport>> listReports() async {
    calls.add('list');
    final e = savedListError;
    if (e != null) throw e;
    return [...savedValue]..sort(OosSavedReport.compare);
  }

  @override
  Future<OosSavedReport> saveReport({
    required String title,
    required OosReport report,
    required OosSaveMode mode,
    bool pinned = false,
  }) async {
    calls.add('save:$title:${mode.wire}');
    final e = mutationError;
    if (e != null) throw e;
    final s = OosSavedReport(
      id: 'saved_${savedValue.length + 1}',
      title: title,
      question: report.question,
      mode: mode,
      pinned: pinned,
      snapshot: report,
      updatedAt: DateTime.utc(2026, 11, 30, 12),
    );
    savedValue = [s, ...savedValue];
    return s;
  }

  @override
  Future<OosSavedReport> updateReport(
    String id, {
    String? title,
    bool? pinned,
    OosSaveMode? mode,
  }) async {
    calls.add('update:$id:${title ?? ''}:${pinned ?? ''}:${mode?.wire ?? ''}');
    final e = mutationError;
    if (e != null) throw e;
    final cur = savedValue.firstWhere((s) => s.id == id);
    final next = cur.copyWith(title: title, pinned: pinned, mode: mode);
    savedValue = [for (final s in savedValue) s.id == id ? next : s];
    return next;
  }

  @override
  Future<void> deleteReport(String id) async {
    calls.add('delete:$id');
    final e = mutationError;
    if (e != null) throw e;
    savedValue = savedValue.where((s) => s.id != id).toList();
  }

  @override
  Future<OosSavedReport> rerunReport(String id) async {
    calls.add('rerun:$id');
    final e = mutationError;
    if (e != null) throw e;
    final cur = savedValue.firstWhere((s) => s.id == id);
    final fresh = OosReport.fromJson(reportJson(
      id: 'rep_fresh',
      title: 'نتيجة محدّثة',
      quota: {'limit': 50, 'used': 4, 'remaining': 46},
    ));
    final next = OosSavedReport(
      id: cur.id,
      title: cur.title,
      question: cur.question,
      mode: cur.mode,
      pinned: cur.pinned,
      snapshot: fresh,
      updatedAt: DateTime.utc(2026, 11, 30, 13),
    );
    savedValue = [for (final s in savedValue) s.id == id ? next : s];
    return next;
  }
}
