import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../core/design/components/tashil_button_group.dart';
import '../../../../core/design/components/tashil_data_table.dart';
import '../../../../core/design/components/tashil_line_chart.dart'
    show TashilChartCard;
import '../../../../core/design/components/tashil_states.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/design/typography.dart';
import 'ai_usage_format.dart';

/// One day of the daily chart (`day` is `YYYY-MM-DD`, UTC).
class AiUsageDay {
  const AiUsageDay(this.day, {this.costUsd = 0, this.questions = 0});

  final String day;
  final double costUsd;
  final int questions;
}

enum AiUsageChartMetric { cost, questions }

/// Daily spend / questions as bars over the selected days, with a value axis,
/// grid lines, a dashed daily average, the peak and average in the header, a
/// tap / hover readout and a «عرض كجدول» toggle. Days read right to left in
/// RTL (day 1 on the right).
class AiUsageDailyChart extends StatefulWidget {
  const AiUsageDailyChart({
    super.key,
    required this.days,
    this.isLoading = false,
  });

  final List<AiUsageDay> days;
  final bool isLoading;

  static const double plotHeight = 200.0;

  @override
  State<AiUsageDailyChart> createState() => _AiUsageDailyChartState();
}

class _AiUsageDailyChartState extends State<AiUsageDailyChart> {
  AiUsageChartMetric _metric = AiUsageChartMetric.cost;
  bool _table = false;
  String? _selected;

  static const double _axisWidth = 48.0;

  double _value(AiUsageDay d) => _metric == AiUsageChartMetric.cost
      ? d.costUsd
      : d.questions.toDouble();

  String _label(double v) => _metric == AiUsageChartMetric.cost
      ? AiUsageFormat.usd(v, digits: 2)
      : AiUsageFormat.count(v.round());

  /// A round axis top and its step, four steps high.
  static (double top, double step) _axis(double max) {
    if (max <= 0) return (4, 1);
    final raw = max / 4;
    final mag = math.pow(10, (math.log(raw) / math.ln10).floor()).toDouble();
    final norm = raw / mag;
    final nice = norm <= 1
        ? 1.0
        : norm <= 2
            ? 2.0
            : norm <= 2.5
                ? 2.5
                : norm <= 5
                    ? 5.0
                    : 10.0;
    final step = nice * mag;
    return (step * 4, step);
  }

  @override
  void didUpdateWidget(AiUsageDailyChart old) {
    super.didUpdateWidget(old);
    if (_selected != null && !widget.days.any((d) => d.day == _selected)) {
      _selected = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final muted =
        theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant);
    final days = widget.days;
    final hasData = days.any((d) => d.costUsd > 0 || d.questions > 0);

    AiUsageDay? peak;
    for (final d in days) {
      if (peak == null || _value(d) > _value(peak)) peak = d;
    }
    final total = days.fold<double>(0, (s, d) => s + _value(d));
    final avg = days.isEmpty ? 0.0 : total / days.length;
    final selected = _selected == null
        ? null
        : days.where((d) => d.day == _selected).firstOrNull;

    final controls = Wrap(
      spacing: TashilSpacing.sm,
      runSpacing: TashilSpacing.sm,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        TashilConnectedButtonGroup<AiUsageChartMetric>(
          shape: TashilConnectedShape.pill,
          segments: const [
            TashilSegment(
                value: AiUsageChartMetric.cost, label: r'التكلفة ($)'),
            TashilSegment(
                value: AiUsageChartMetric.questions, label: 'الأسئلة'),
          ],
          selected: _metric,
          onChanged: (m) => setState(() => _metric = m),
        ),
        TashilButtonGroup(items: [
          TashilButtonItem(
            key: const ValueKey('ai_usage_chart_table_toggle'),
            label: _table ? 'عرض كرسم' : 'عرض كجدول',
            icon: _table ? Icons.bar_chart_rounded : Icons.table_rows_rounded,
            kind: TashilButtonKind.outlined,
            onPressed: () => setState(() => _table = !_table),
          ),
        ]),
      ],
    );

    Widget body;
    if (widget.isLoading) {
      body = const SizedBox(
        height: AiUsageDailyChart.plotHeight,
        child: TashilSkeleton(height: AiUsageDailyChart.plotHeight),
      );
    } else if (!hasData) {
      body = const TashilEmptyState(
        key: ValueKey('ai_usage_daily_empty'),
        icon: Icons.bar_chart_rounded,
        title: 'لا يوجد مصروف في هذه الفترة',
        message: 'ستظهر الأعمدة اليومية عند تسجيل أسئلة جديدة.',
      );
    } else if (_table) {
      body = TashilDataTable(
        key: const ValueKey('ai_usage_daily_table'),
        density: TashilTableDensity.report,
        semanticsLabel: 'جدول التكلفة والأسئلة اليومية',
        columns: [
          TashilTableCells.column('اليوم',
              alignment: MainAxisAlignment.start, width: 120, fill: true),
          TashilTableCells.column('الأسئلة',
              numeric: true, alignment: MainAxisAlignment.end, width: 96),
          TashilTableCells.column('التكلفة',
              numeric: true, alignment: MainAxisAlignment.end, width: 104),
        ],
        rows: [
          for (final d in days)
            DataRow(cells: [
              TashilTableCells.text(AiUsageFormat.dayLabel(d.day),
                  align: TextAlign.start, maxLines: 1),
              TashilTableCells.number(AiUsageFormat.count(d.questions),
                  align: TextAlign.end),
              TashilTableCells.number(AiUsageFormat.usd(d.costUsd, digits: 2),
                  align: TextAlign.end),
            ]),
        ],
      );
    } else {
      body = _plot(context, days, peak, avg);
    }

    final summary = [
      for (final d in days)
        '${AiUsageFormat.dayLabel(d.day)} ${_label(_value(d))}',
    ].join('، ');

    return TashilChartCard(
      key: const ValueKey('ai_usage_daily_chart'),
      title: 'التكلفة والأسئلة اليومية',
      subtitle: 'الأيام حسب توقيت UTC كما يجمّعها الخادم',
      child: Semantics(
        container: true,
        label: _metric == AiUsageChartMetric.cost
            ? 'التكلفة اليومية بالدولار'
            : 'عدد الأسئلة اليومية',
        value: summary,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: TashilSpacing.lg,
              runSpacing: TashilSpacing.sm,
              children: [
                if (hasData && peak != null && !widget.isLoading)
                  Text(
                    'الأعلى: ${AiUsageFormat.ltr(_label(_value(peak)))} في ${AiUsageFormat.dayLabel(peak.day)} · المتوسط اليومي: ${AiUsageFormat.ltr(_label(avg))}',
                    key: const ValueKey('ai_usage_daily_max'),
                    style: TashilType.tabular(
                        theme.textTheme.bodyMedium ?? const TextStyle()),
                  ),
                controls,
              ],
            ),
            TashilGap.md,
            if (selected != null && !_table && hasData) ...[
              Text(
                '${AiUsageFormat.dayLabel(selected.day)}: ${AiUsageFormat.ltr(AiUsageFormat.usd(selected.costUsd, digits: 2))} · ${AiUsageFormat.count(selected.questions)} سؤال',
                key: const ValueKey('ai_usage_daily_readout'),
                style: TashilType.tabular(TashilType.emphasized(
                    theme.textTheme, TashilTextRole.labelLarge)),
              ),
              TashilGap.sm,
            ] else if (!_table && hasData) ...[
              Text('مرّر المؤشر أو اضغط على يوم لعرض قيمته.', style: muted),
              TashilGap.sm,
            ],
            body,
          ],
        ),
      ),
    );
  }

  Widget _plot(BuildContext context, List<AiUsageDay> days, AiUsageDay? peak,
      double avg) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final axisStyle = TashilType.tabular(theme.textTheme.labelSmall ??
            const TextStyle())
        .copyWith(color: cs.onSurfaceVariant);
    final max = days.fold<double>(0, (m, d) => math.max(m, _value(d)));
    final (top, step) = _axis(max);
    const h = AiUsageDailyChart.plotHeight;
    final last = days.length;
    bool tick(int i) {
      final n = i + 1;
      return n == 1 || n == last || (last > 10 ? n % 5 == 0 : true);
    }

    String axisLabel(double v) => _metric == AiUsageChartMetric.cost
        ? AiUsageFormat.usd(v, digits: step < 1 ? 2 : 0)
        : AiUsageFormat.count(v.round());

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: h,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: _axisWidth,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    for (var k = 0; k <= 4; k++)
                      PositionedDirectional(
                        top: h - (k * step / top) * h - 8,
                        start: 0,
                        end: TashilSpacing.sm,
                        child: Text(
                          axisLabel(k * step),
                          textAlign: TextAlign.end,
                          maxLines: 1,
                          style: axisStyle,
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: CustomPaint(
                  painter: _GridPainter(
                    lines: 4,
                    grid: cs.outlineVariant,
                    average: avg <= 0 ? null : avg / top,
                    averageColor: cs.onSurfaceVariant,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final d in days)
                        Expanded(
                          child: MouseRegion(
                            onEnter: (_) => setState(() => _selected = d.day),
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => setState(() => _selected =
                                  _selected == d.day ? null : d.day),
                              child: Semantics(
                                button: true,
                                label:
                                    '${AiUsageFormat.dayLabel(d.day)} ${_label(_value(d))}',
                                child: Padding(
                                  padding: EdgeInsets.symmetric(
                                      horizontal: days.length > 20 ? 1.5 : 4),
                                  child: Align(
                                    alignment: Alignment.bottomCenter,
                                    child: Container(
                                      key: ValueKey('ai_usage_bar_${d.day}'),
                                      height: top <= 0
                                          ? 0
                                          : (_value(d) / top).clamp(0.0, 1.0) *
                                              h,
                                      decoration: BoxDecoration(
                                        color: d.day == _selected
                                            ? cs.tertiary
                                            : cs.primary,
                                        borderRadius:
                                            const BorderRadius.vertical(
                                                top: Radius.circular(
                                                    TashilRadius.extraSmall)),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        TashilGap.xs,
        Row(
          children: [
            const SizedBox(width: _axisWidth),
            for (var i = 0; i < days.length; i++)
              Expanded(
                child: Text(
                  tick(i) ? '${i + 1 + _firstDayOffset(days)}' : '',
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.visible,
                  style: axisStyle,
                ),
              ),
          ],
        ),
      ],
    );
  }

  /// Day-of-month of the first bar minus one, so tick labels show real days.
  int _firstDayOffset(List<AiUsageDay> days) {
    if (days.isEmpty) return 0;
    final d = int.tryParse(days.first.day.length >= 10
            ? days.first.day.substring(8, 10)
            : '') ??
        1;
    return d - 1;
  }
}

class _GridPainter extends CustomPainter {
  _GridPainter({
    required this.lines,
    required this.grid,
    required this.average,
    required this.averageColor,
  });

  final int lines;
  final Color grid;
  final double? average;
  final Color averageColor;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (var k = 0; k <= lines; k++) {
      final y = size.height - size.height * k / lines;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), p);
    }
    final a = average;
    if (a != null && a > 0 && a <= 1) {
      final y = size.height - size.height * a;
      final dash = Paint()
        ..color = averageColor
        ..strokeWidth = 1.5;
      const on = 6.0, off = 4.0;
      for (var x = 0.0; x < size.width; x += on + off) {
        canvas.drawLine(
            Offset(x, y), Offset(math.min(x + on, size.width), y), dash);
      }
    }
  }

  @override
  bool shouldRepaint(_GridPainter old) =>
      old.average != average || old.grid != grid || old.lines != lines;
}
