/// Wire models of the OOS data chat (`/api/v1/analytics/oos-chat/*`).
///
/// Every number the UI shows is a server-formatted string (`formatted_value`,
/// `display`, `formatted_values`, `delta_formatted`). The raw numeric fields are
/// parsed only to size chart geometry; nothing here computes a displayed figure.
library;

enum OosReportStatus {
  ok,
  insufficientData,
  refused;

  static OosReportStatus parse(Object? raw) => switch ('$raw') {
        'insufficient_data' => OosReportStatus.insufficientData,
        'refused' => OosReportStatus.refused,
        _ => OosReportStatus.ok,
      };

  String get wire => switch (this) {
        OosReportStatus.ok => 'ok',
        OosReportStatus.insufficientData => 'insufficient_data',
        OosReportStatus.refused => 'refused',
      };
}

enum OosSaveMode {
  snapshot,
  rerun;

  static OosSaveMode parse(Object? raw) =>
      '$raw' == 'rerun' ? OosSaveMode.rerun : OosSaveMode.snapshot;

  String get wire => name;
}

String _s(Object? v) => v == null ? '' : '$v';

List<Map<String, dynamic>> _maps(Object? v) => [
      for (final e in (v is List ? v : const []))
        if (e is Map) Map<String, dynamic>.from(e),
    ];

List<String> _strings(Object? v) => [
      for (final e in (v is List ? v : const [])) _s(e),
    ];

class OosQuota {
  const OosQuota({
    required this.limit,
    required this.used,
    required this.remaining,
    this.dayUtc = '',
    this.resetAt = '',
  });

  final int limit;
  final int used;
  final int remaining;
  final String dayUtc;
  final String resetAt;

  bool get exhausted => remaining <= 0;

  factory OosQuota.fromJson(Map<String, dynamic> j) => OosQuota(
        limit: (j['limit'] as num?)?.toInt() ?? 0,
        used: (j['used'] as num?)?.toInt() ?? 0,
        remaining: (j['remaining'] as num?)?.toInt() ?? 0,
        dayUtc: _s(j['day_utc']),
        resetAt: _s(j['reset_at']),
      );
}

class OosKpiChip {
  const OosKpiChip({
    required this.id,
    required this.label,
    required this.formattedValue,
    this.unit = '',
    this.deltaFormatted = '',
    this.tone = 'neutral',
  });

  final String id;
  final String label;
  final String formattedValue;
  final String unit;
  final String deltaFormatted;

  /// neutral | positive | warning | critical
  final String tone;

  factory OosKpiChip.fromJson(Map<String, dynamic> j) => OosKpiChip(
        id: _s(j['id']),
        label: _s(j['label_ar']),
        formattedValue: _s(j['formatted_value']),
        unit: _s(j['unit']),
        deltaFormatted: _s(j['delta_formatted']),
        tone: _s(j['tone']).isEmpty ? 'neutral' : _s(j['tone']),
      );
}

class OosTableColumn {
  const OosTableColumn({
    required this.key,
    required this.label,
    this.type = 'string',
    this.align = 'right',
  });

  final String key;
  final String label;

  /// string | currency | percent | integer | number
  final String type;

  /// right | left (server hint, physical).
  final String align;

  bool get isNumeric => type != 'string';

  factory OosTableColumn.fromJson(Map<String, dynamic> j) => OosTableColumn(
        key: _s(j['key']),
        label: _s(j['label_ar']),
        type: _s(j['type']).isEmpty ? 'string' : _s(j['type']),
        align: _s(j['align']).isEmpty ? 'right' : _s(j['align']),
      );
}

class OosTable {
  const OosTable({
    required this.id,
    required this.title,
    required this.columns,
    required this.rows,
    this.rowCount = 0,
    this.truncated = false,
  });

  final String id;
  final String title;
  final List<OosTableColumn> columns;

  /// Server `display` strings, one list per row, aligned with [columns].
  final List<List<String>> rows;
  final int rowCount;
  final bool truncated;

  factory OosTable.fromJson(Map<String, dynamic> j) {
    final rows = <List<String>>[];
    for (final r in (j['rows'] is List ? j['rows'] as List : const [])) {
      if (r is! List) continue;
      rows.add([
        for (final c in r) c is Map ? _s(c['display']) : _s(c),
      ]);
    }
    final cols = _maps(j['columns']).map(OosTableColumn.fromJson).toList();
    return OosTable(
      id: _s(j['id']),
      title: _s(j['title_ar']),
      columns: cols,
      rows: rows,
      rowCount: (j['row_count'] as num?)?.toInt() ?? rows.length,
      truncated: j['truncated'] == true,
    );
  }
}

class OosChartSeries {
  const OosChartSeries({
    required this.name,
    required this.values,
    required this.formattedValues,
  });

  final String name;

  /// Geometry only. Never rendered as text.
  final List<double> values;
  final List<String> formattedValues;

  factory OosChartSeries.fromJson(Map<String, dynamic> j) => OosChartSeries(
        name: _s(j['name_ar']),
        values: [
          for (final v
              in (j['values'] is List ? j['values'] as List : const []))
            (v is num) ? v.toDouble() : 0.0,
        ],
        formattedValues: _strings(j['formatted_values']),
      );
}

class OosChart {
  const OosChart({
    required this.id,
    required this.type,
    required this.title,
    required this.categories,
    required this.series,
    this.subtitle = '',
    this.unit = '',
  });

  final String id;

  /// bar | horizontal_bar | line | stacked_bar | pie
  final String type;
  final String title;
  final String subtitle;
  final String unit;
  final List<String> categories;
  final List<OosChartSeries> series;

  factory OosChart.fromJson(Map<String, dynamic> j) => OosChart(
        id: _s(j['id']),
        type: _s(j['type']),
        title: _s(j['title_ar']),
        subtitle: _s(j['subtitle_ar']),
        unit: _s(j['unit']),
        categories: _strings(j['categories']),
        series: _maps(j['series']).map(OosChartSeries.fromJson).toList(),
      );
}

class OosCitation {
  const OosCitation({
    required this.metric,
    required this.formattedValue,
    this.entity = '',
  });

  final String metric;
  final String entity;
  final String formattedValue;

  factory OosCitation.fromJson(Map<String, dynamic> j) => OosCitation(
        metric: _s(j['metric']),
        entity: _s(j['entity']),
        formattedValue: _s(j['formatted_value']),
      );
}

class OosFinding {
  const OosFinding({
    required this.severity,
    required this.title,
    required this.body,
    this.citations = const [],
  });

  /// critical | warning | info | positive
  final String severity;
  final String title;
  final String body;
  final List<OosCitation> citations;

  factory OosFinding.fromJson(Map<String, dynamic> j) => OosFinding(
        severity: _s(j['severity']),
        title: _s(j['title_ar']),
        body: _s(j['body_ar']),
        citations: _maps(j['citations']).map(OosCitation.fromJson).toList(),
      );
}

class OosRecommendation {
  const OosRecommendation({
    required this.priority,
    required this.title,
    required this.action,
    this.citations = const [],
  });

  /// high | medium | low
  final String priority;
  final String title;
  final String action;
  final List<OosCitation> citations;

  factory OosRecommendation.fromJson(Map<String, dynamic> j) =>
      OosRecommendation(
        priority: _s(j['priority']),
        title: _s(j['title_ar']),
        action: _s(j['action_ar']),
        citations: _maps(j['citations']).map(OosCitation.fromJson).toList(),
      );
}

class OosSource {
  const OosSource({
    required this.toolName,
    required this.title,
    this.tables = const [],
    this.rowCount = 0,
    this.cacheHit = false,
    this.lastIngestedAt = '',
    this.minPeriod = '',
    this.maxPeriod = '',
    this.queriedAt = '',
  });

  final String toolName;
  final String title;
  final List<String> tables;
  final int rowCount;
  final bool cacheHit;
  final String lastIngestedAt;
  final String minPeriod;
  final String maxPeriod;
  final String queriedAt;

  factory OosSource.fromJson(Map<String, dynamic> j) {
    final f = j['freshness'] is Map
        ? Map<String, dynamic>.from(j['freshness'] as Map)
        : const <String, dynamic>{};
    return OosSource(
      toolName: _s(j['tool_name']),
      title: _s(j['title_ar']),
      tables: _strings(j['tables']),
      rowCount: (j['row_count'] as num?)?.toInt() ?? 0,
      cacheHit: j['cache_hit'] == true,
      lastIngestedAt: _s(f['last_ingested_at']),
      minPeriod: _s(f['min_period']),
      maxPeriod: _s(f['max_period']),
      queriedAt: _s(f['queried_at']),
    );
  }
}

class OosReport {
  const OosReport({
    required this.reportId,
    required this.question,
    required this.status,
    required this.title,
    required this.summary,
    this.refusalReason = '',
    this.kpiChips = const [],
    this.tables = const [],
    this.charts = const [],
    this.findings = const [],
    this.recommendations = const [],
    this.sources = const [],
    this.modelUsed = '',
    this.generatedAt,
    this.quota,
    this.raw = const {},
  });

  final String reportId;
  final String question;
  final OosReportStatus status;
  final String refusalReason;
  final String title;
  final String summary;
  final List<OosKpiChip> kpiChips;
  final List<OosTable> tables;
  final List<OosChart> charts;
  final List<OosFinding> findings;
  final List<OosRecommendation> recommendations;
  final List<OosSource> sources;
  final String modelUsed;
  final DateTime? generatedAt;
  final OosQuota? quota;

  /// The untouched server payload, re-sent verbatim when saving a report.
  final Map<String, dynamic> raw;

  bool get hasBody =>
      kpiChips.isNotEmpty ||
      tables.isNotEmpty ||
      charts.isNotEmpty ||
      findings.isNotEmpty ||
      recommendations.isNotEmpty;

  factory OosReport.fromJson(Map<String, dynamic> j) => OosReport(
        reportId: _s(j['report_id']),
        question: _s(j['question']),
        status: OosReportStatus.parse(j['status']),
        refusalReason: _s(j['refusal_reason_ar']),
        title: _s(j['title_ar']),
        summary: _s(j['summary_ar']),
        kpiChips: _maps(j['kpi_chips']).map(OosKpiChip.fromJson).toList(),
        tables: _maps(j['tables']).map(OosTable.fromJson).toList(),
        charts: _maps(j['charts']).map(OosChart.fromJson).toList(),
        findings: _maps(j['findings']).map(OosFinding.fromJson).toList(),
        recommendations: _maps(j['recommendations'])
            .map(OosRecommendation.fromJson)
            .toList(),
        sources: _maps(j['sources']).map(OosSource.fromJson).toList(),
        modelUsed: _s(j['model_used']),
        generatedAt: DateTime.tryParse(_s(j['generated_at']))?.toLocal(),
        quota: j['quota'] is Map
            ? OosQuota.fromJson(Map<String, dynamic>.from(j['quota'] as Map))
            : null,
        raw: j,
      );
}

class OosSavedReport {
  const OosSavedReport({
    required this.id,
    required this.title,
    required this.question,
    required this.mode,
    required this.pinned,
    this.snapshot,
    this.updatedAt,
    this.lastRunAt,
  });

  final String id;
  final String title;
  final String question;
  final OosSaveMode mode;
  final bool pinned;
  final OosReport? snapshot;
  final DateTime? updatedAt;
  final DateTime? lastRunAt;

  factory OosSavedReport.fromJson(Map<String, dynamic> j) => OosSavedReport(
        id: _s(j['id']),
        title: _s(j['title_ar']),
        question: _s(j['question']),
        mode: OosSaveMode.parse(j['mode']),
        pinned: j['pinned'] == true,
        snapshot: j['snapshot'] is Map
            ? OosReport.fromJson(
                Map<String, dynamic>.from(j['snapshot'] as Map))
            : null,
        updatedAt: DateTime.tryParse(_s(j['updated_at']))?.toLocal(),
        lastRunAt: DateTime.tryParse(_s(j['last_run_at']))?.toLocal(),
      );

  OosSavedReport copyWith({
    String? title,
    bool? pinned,
    OosSaveMode? mode,
    OosReport? snapshot,
  }) =>
      OosSavedReport(
        id: id,
        title: title ?? this.title,
        question: question,
        mode: mode ?? this.mode,
        pinned: pinned ?? this.pinned,
        snapshot: snapshot ?? this.snapshot,
        updatedAt: updatedAt,
        lastRunAt: lastRunAt,
      );

  /// Pinned first, then most recently updated first.
  static int compare(OosSavedReport a, OosSavedReport b) {
    if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
    final au = a.updatedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
    final bu = b.updatedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
    return bu.compareTo(au);
  }
}
