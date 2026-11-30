import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../core/design/semantic_colors.dart';
import '../../../../core/design/tokens.dart';
import '../../data/oos_chat_models.dart';
import '../oos_chat_strings.dart';

/// Series colours from theme roles only (no hex), in a fixed order so a series
/// keeps its colour across charts.
List<Color> oosChartPalette(BuildContext context) {
  final cs = Theme.of(context).colorScheme;
  final sem = TashilSemanticColors.of(context);
  return [
    cs.primary,
    cs.tertiary,
    sem.info.color,
    sem.warning.color,
    sem.success.color,
    cs.secondary,
    cs.error,
  ];
}

/// Renders a server chart spec. Bar heights, line points and pie angles come
/// from the raw series values; every label is the server `formatted_values`
/// string, so no figure is ever computed or re-formatted on the client.
class OosChartView extends StatelessWidget {
  const OosChartView({super.key, required this.chart});

  final OosChart chart;

  static const double _plotHeight = 160.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final t = OosChatStrings.of(context);
    final palette = oosChartPalette(context);
    final hasData = chart.categories.isNotEmpty &&
        chart.series.isNotEmpty &&
        chart.series.any((s) => s.values.isNotEmpty);

    final Widget body = !hasData
        ? Padding(
            padding: TashilSpacing.allLg,
            child: Text(t.chartNoData, style: theme.textTheme.bodyMedium),
          )
        : switch (chart.type) {
            'horizontal_bar' => _HorizontalBars(chart: chart, palette: palette),
            'line' => _LineChart(chart: chart, palette: palette),
            'stacked_bar' => _VerticalBars(
                chart: chart,
                palette: palette,
                stacked: true,
              ),
            'pie' => _PieChart(chart: chart, palette: palette),
            _ => _VerticalBars(chart: chart, palette: palette, stacked: false),
          };

    final summary = StringBuffer(t.chartSemantics(chart.title));
    for (var i = 0; i < chart.categories.length; i++) {
      summary.write(i == 0 ? ': ' : '، ');
      summary.write(chart.categories[i]);
      for (final s in chart.series) {
        if (i < s.formattedValues.length) {
          summary.write(' ${s.formattedValues[i]}');
        }
      }
    }

    final showLegend = hasData && (chart.series.length > 1);

    return Semantics(
      container: true,
      label: summary.toString(),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: cs.surface,
          borderRadius: TashilRadius.mediumBorder,
          border: Border.all(color: cs.outlineVariant),
        ),
        child: Padding(
          padding: TashilSpacing.allLg,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ExcludeSemantics(
                child: Text(chart.title, style: theme.textTheme.titleSmall),
              ),
              if (chart.subtitle.isNotEmpty)
                ExcludeSemantics(
                  child: Padding(
                    padding:
                        const EdgeInsetsDirectional.only(top: TashilSpacing.xs),
                    child: Text(
                      chart.subtitle,
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: cs.onSurfaceVariant),
                    ),
                  ),
                ),
              if (chart.unit.isNotEmpty)
                ExcludeSemantics(
                  child: Padding(
                    padding:
                        const EdgeInsetsDirectional.only(top: TashilSpacing.xs),
                    child: Text(
                      chart.unit,
                      style: theme.textTheme.labelMedium
                          ?.copyWith(color: cs.onSurfaceVariant),
                    ),
                  ),
                ),
              if (showLegend) ...[
                const SizedBox(height: TashilSpacing.md),
                ExcludeSemantics(
                  child: Wrap(
                    spacing: TashilSpacing.lg,
                    runSpacing: TashilSpacing.xs,
                    children: [
                      for (var i = 0; i < chart.series.length; i++)
                        _LegendDot(
                          color: palette[i % palette.length],
                          label: chart.series[i].name,
                        ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: TashilSpacing.lg),
              ExcludeSemantics(child: body),
            ],
          ),
        ),
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          child: const SizedBox.square(dimension: 10),
        ),
        const SizedBox(width: TashilSpacing.sm),
        Flexible(
          child: Text(label, style: Theme.of(context).textTheme.labelMedium),
        ),
      ],
    );
  }
}

double _maxOf(Iterable<double> values) {
  var m = 0.0;
  for (final v in values) {
    if (v > m) m = v;
  }
  return m;
}

String _fmt(OosChartSeries s, int i) =>
    i < s.formattedValues.length ? s.formattedValues[i] : '';

double _val(OosChartSeries s, int i) =>
    i < s.values.length && s.values[i] > 0 ? s.values[i] : 0.0;

class _HorizontalBars extends StatelessWidget {
  const _HorizontalBars({required this.chart, required this.palette});

  final OosChart chart;
  final List<Color> palette;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final max = _maxOf([
      for (final s in chart.series)
        for (var i = 0; i < chart.categories.length; i++) _val(s, i),
    ]);
    return LayoutBuilder(builder: (context, c) {
      final labelWidth = c.maxWidth < 360 ? 88.0 : 128.0;
      return Column(
        children: [
          for (var i = 0; i < chart.categories.length; i++)
            Padding(
              padding:
                  const EdgeInsetsDirectional.only(bottom: TashilSpacing.md),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  SizedBox(
                    width: labelWidth,
                    child: Text(
                      chart.categories[i],
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                  const SizedBox(width: TashilSpacing.sm),
                  Expanded(
                    child: Column(
                      children: [
                        for (var si = 0; si < chart.series.length; si++)
                          Padding(
                            padding: EdgeInsetsDirectional.only(
                              bottom: si == chart.series.length - 1
                                  ? 0
                                  : TashilSpacing.xs,
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Align(
                                    alignment: AlignmentDirectional.centerStart,
                                    child: FractionallySizedBox(
                                      widthFactor: max <= 0
                                          ? 0
                                          : (_val(chart.series[si], i) / max)
                                              .clamp(0.0, 1.0),
                                      child: DecoratedBox(
                                        decoration: BoxDecoration(
                                          color: palette[si % palette.length],
                                          borderRadius:
                                              TashilRadius.extraSmallBorder,
                                        ),
                                        child: const SizedBox(height: 14),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: TashilSpacing.sm),
                                SizedBox(
                                  width: 84,
                                  child: Text(
                                    _fmt(chart.series[si], i),
                                    textDirection: TextDirection.ltr,
                                    textAlign: TextAlign.end,
                                    style: theme.textTheme.labelMedium
                                        ?.copyWith(color: cs.onSurface),
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      );
    });
  }
}

class _VerticalBars extends StatelessWidget {
  const _VerticalBars({
    required this.chart,
    required this.palette,
    required this.stacked,
  });

  final OosChart chart;
  final List<Color> palette;
  final bool stacked;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final n = chart.categories.length;
    final seriesCount = chart.series.length;
    final stackTotals = [
      for (var i = 0; i < n; i++)
        chart.series.fold<double>(0, (a, s) => a + _val(s, i)),
    ];
    final max = stacked
        ? _maxOf(stackTotals)
        : _maxOf([
            for (final s in chart.series)
              for (var i = 0; i < n; i++) _val(s, i),
          ]);
    const labelRoom = 22.0;
    const plot = OosChartView._plotHeight;

    Widget column(int i, double colWidth) {
      final bars = <Widget>[];
      if (stacked) {
        final h = max <= 0 ? 0.0 : plot * stackTotals[i] / max;
        bars.add(
          SizedBox(
            width: math.min(colWidth - TashilSpacing.md, 40),
            height: h,
            child: Column(
              children: [
                for (var si = seriesCount - 1; si >= 0; si--)
                  if (_val(chart.series[si], i) > 0)
                    Expanded(
                      flex: math.max(
                        1,
                        (_val(chart.series[si], i) /
                                (stackTotals[i] == 0 ? 1 : stackTotals[i]) *
                                1000)
                            .round(),
                      ),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: palette[si % palette.length],
                          border: Border(
                            top: BorderSide(color: cs.surface, width: 1),
                          ),
                        ),
                        child: const SizedBox.expand(),
                      ),
                    ),
              ],
            ),
          ),
        );
      } else {
        for (var si = 0; si < seriesCount; si++) {
          final v = _val(chart.series[si], i);
          final h = max <= 0 ? 0.0 : plot * v / max;
          bars.add(
            Flexible(
              child: Padding(
                padding: const EdgeInsetsDirectional.symmetric(horizontal: 2),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    SizedBox(
                      height: labelRoom,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.bottomCenter,
                        child: Text(
                          _fmt(chart.series[si], i),
                          textDirection: TextDirection.ltr,
                          style: theme.textTheme.labelSmall,
                        ),
                      ),
                    ),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: palette[si % palette.length],
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(TashilRadius.extraSmall),
                        ),
                      ),
                      child: SizedBox(height: h, width: double.infinity),
                    ),
                  ],
                ),
              ),
            ),
          );
        }
      }
      return Column(
        children: [
          SizedBox(
            height: plot + labelRoom,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisAlignment: MainAxisAlignment.center,
              children: bars,
            ),
          ),
          const SizedBox(height: TashilSpacing.xs),
          DecoratedBox(
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: cs.outlineVariant)),
            ),
            child: Padding(
              padding: const EdgeInsetsDirectional.only(top: TashilSpacing.xs),
              child: Text(
                chart.categories[i],
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: theme.textTheme.labelSmall,
              ),
            ),
          ),
        ],
      );
    }

    return LayoutBuilder(builder: (context, c) {
      final perSeries = stacked ? 1 : seriesCount;
      final minCol = math.max(56.0, perSeries * 36.0);
      final fits = n * minCol <= c.maxWidth;
      final colWidth = fits ? c.maxWidth / n : minCol;
      final row = Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < n; i++)
            SizedBox(width: colWidth, child: column(i, colWidth)),
        ],
      );
      if (fits) return row;
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: row,
      );
    });
  }
}

class _LineChart extends StatelessWidget {
  const _LineChart({required this.chart, required this.palette});

  final OosChart chart;
  final List<Color> palette;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final n = chart.categories.length;
    final all = [
      for (final s in chart.series)
        for (var i = 0; i < n && i < s.values.length; i++) s.values[i],
    ];
    var minV = 0.0;
    var maxV = 0.0;
    for (final v in all) {
      if (v < minV) minV = v;
      if (v > maxV) maxV = v;
    }
    final span = (maxV - minV) == 0 ? 1.0 : (maxV - minV);
    const topPad = 26.0;
    const plot = OosChartView._plotHeight;
    final labelAll = chart.series.length == 1 && n <= 12;

    double yOf(double v) => topPad + plot * (1 - (v - minV) / span);

    return Column(
      children: [
        LayoutBuilder(builder: (context, c) {
          final w = c.maxWidth;
          double xOf(int i) {
            final x = (i + 0.5) / n * w;
            return rtl ? w - x : x;
          }

          final labels = <Widget>[];
          for (var si = 0; si < chart.series.length; si++) {
            final s = chart.series[si];
            for (var i = 0; i < n && i < s.values.length; i++) {
              if (!labelAll && i != n - 1) continue;
              labels.add(
                Positioned(
                  left: xOf(i) - 32,
                  top: yOf(s.values[i]) - 22,
                  width: 64,
                  height: 18,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      _fmt(s, i),
                      textDirection: TextDirection.ltr,
                      style: theme.textTheme.labelSmall
                          ?.copyWith(color: palette[si % palette.length]),
                    ),
                  ),
                ),
              );
            }
          }
          return SizedBox(
            height: topPad + plot + 8,
            width: w,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: CustomPaint(
                    painter: _LinePainter(
                      series: [
                        for (final s in chart.series)
                          [
                            for (var i = 0; i < n && i < s.values.length; i++)
                              s.values[i]
                          ],
                      ],
                      colors: [
                        for (var i = 0; i < chart.series.length; i++)
                          palette[i % palette.length],
                      ],
                      grid: cs.outlineVariant,
                      surface: cs.surface,
                      count: n,
                      rtl: rtl,
                      yOf: yOf,
                      baseline: yOf(minV < 0 ? 0 : minV),
                    ),
                  ),
                ),
                ...labels,
              ],
            ),
          );
        }),
        const SizedBox(height: TashilSpacing.xs),
        Row(
          children: [
            for (var i = 0; i < n; i++)
              Expanded(
                child: Text(
                  chart.categories[i],
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.labelSmall,
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _LinePainter extends CustomPainter {
  _LinePainter({
    required this.series,
    required this.colors,
    required this.grid,
    required this.surface,
    required this.count,
    required this.rtl,
    required this.yOf,
    required this.baseline,
  });

  final List<List<double>> series;
  final List<Color> colors;
  final Color grid;
  final Color surface;
  final int count;
  final bool rtl;
  final double Function(double) yOf;
  final double baseline;

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    canvas.drawLine(
      Offset(0, baseline),
      Offset(size.width, baseline),
      gridPaint,
    );
    for (var si = 0; si < series.length; si++) {
      final vals = series[si];
      final path = Path();
      final points = <Offset>[];
      for (var i = 0; i < vals.length; i++) {
        final x0 = (i + 0.5) / count * size.width;
        final p = Offset(rtl ? size.width - x0 : x0, yOf(vals[i]));
        points.add(p);
        if (i == 0) {
          path.moveTo(p.dx, p.dy);
        } else {
          path.lineTo(p.dx, p.dy);
        }
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = colors[si]
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round,
      );
      for (final p in points) {
        canvas.drawCircle(p, 5, Paint()..color = surface);
        canvas.drawCircle(p, 3.5, Paint()..color = colors[si]);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _LinePainter old) =>
      old.series != series ||
      old.colors != colors ||
      old.rtl != rtl ||
      old.grid != grid ||
      old.baseline != baseline;
}

class _PieChart extends StatelessWidget {
  const _PieChart({required this.chart, required this.palette});

  final OosChart chart;
  final List<Color> palette;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = chart.series.first;
    final n = chart.categories.length;
    final values = [for (var i = 0; i < n; i++) _val(s, i)];
    final pie = SizedBox.square(
      dimension: 160,
      child: CustomPaint(
        painter: _PiePainter(
          values: values,
          colors: [for (var i = 0; i < n; i++) palette[i % palette.length]],
          gap: theme.colorScheme.surface,
        ),
      ),
    );
    final legend = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < n; i++)
          Padding(
            padding: const EdgeInsetsDirectional.only(bottom: TashilSpacing.sm),
            child: Row(
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: palette[i % palette.length],
                    shape: BoxShape.circle,
                  ),
                  child: const SizedBox.square(dimension: 10),
                ),
                const SizedBox(width: TashilSpacing.sm),
                Expanded(
                  child: Text(
                    chart.categories[i],
                    style: theme.textTheme.bodySmall,
                  ),
                ),
                const SizedBox(width: TashilSpacing.sm),
                Text(
                  _fmt(s, i),
                  textDirection: TextDirection.ltr,
                  style: theme.textTheme.labelMedium,
                ),
              ],
            ),
          ),
      ],
    );
    return LayoutBuilder(builder: (context, c) {
      if (c.maxWidth < 420) {
        return Column(
          children: [
            pie,
            const SizedBox(height: TashilSpacing.lg),
            legend,
          ],
        );
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          pie,
          const SizedBox(width: TashilSpacing.xl),
          Expanded(child: legend),
        ],
      );
    });
  }
}

class _PiePainter extends CustomPainter {
  _PiePainter({
    required this.values,
    required this.colors,
    required this.gap,
  });

  final List<double> values;
  final List<Color> colors;
  final Color gap;

  @override
  void paint(Canvas canvas, Size size) {
    final total = values.fold<double>(0, (a, b) => a + b);
    final rect = Offset.zero & size;
    if (total <= 0) {
      canvas.drawArc(
        rect.deflate(8),
        0,
        math.pi * 2,
        false,
        Paint()
          ..color = gap
          ..style = PaintingStyle.stroke
          ..strokeWidth = 24,
      );
      return;
    }
    var start = -math.pi / 2;
    final stroke = size.shortestSide * 0.22;
    final arcRect = rect.deflate(stroke / 2);
    for (var i = 0; i < values.length; i++) {
      if (values[i] <= 0) continue;
      final sweep = values[i] / total * math.pi * 2;
      canvas.drawArc(
        arcRect,
        start,
        sweep,
        false,
        Paint()
          ..color = colors[i]
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke,
      );
      canvas.drawArc(
        arcRect,
        start,
        0.012,
        false,
        Paint()
          ..color = gap
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke,
      );
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _PiePainter old) =>
      old.values != values || old.colors != colors || old.gap != gap;
}
