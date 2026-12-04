import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../tokens.dart';
import '../typography.dart';
import 'tashil_button_group.dart';
import 'tashil_card.dart';
import 'tashil_data_table.dart';

/// Colour role of a [TashilChartSeries]. Roles map to `ColorScheme` roles, so a
/// theme change recolours every chart; each series also gets its own marker
/// shape, so colour never carries the meaning on its own.
enum TashilChartTone {
  /// The subject of the chart (drawn heavier).
  emphasis,

  /// A reference such as an average (usually dashed).
  reference,
  a,
  b,
  c,
  d,
  e,
  f,
}

/// One value of a series: [value] is null for a category with no data, which
/// breaks the line (a gap, never a zero). [details] are extra tooltip lines.
class TashilChartPoint {
  const TashilChartPoint(this.value, {this.details = const []});

  static const TashilChartPoint gap = TashilChartPoint(null);

  final double? value;
  final List<String> details;
}

/// A line on a [TashilLineChart]; [points] align one-to-one with the chart's
/// categories.
class TashilChartSeries {
  const TashilChartSeries({
    required this.id,
    required this.label,
    required this.points,
    this.tone = TashilChartTone.a,
    this.emphasized = false,
    this.dashed = false,
  });

  final String id;
  final String label;
  final List<TashilChartPoint> points;
  final TashilChartTone tone;
  final bool emphasized;
  final bool dashed;
}

enum _Marker { circle, square, diamond, triangle, cross, ring, plus }

/// Line chart (design-system chart component): one line per series over
/// ordered categories (months), built on a [CustomPainter] like the repo's other
/// charts.
///
/// - Colours, text and spacing come from the theme and tokens only.
/// - RTL aware: categories read right to left under an RTL [Directionality]
///   (the first category on the right, the value axis on the right).
/// - Gaps: null points break the line; they are never drawn as zero.
/// - Accessible: the chart has a [semanticsLabel] with a spoken summary of every
///   series, and a «عرض كجدول» toggle shows the same data as a [TashilDataTable].
/// - Hover or tap a category for a tooltip (category, each series' value and its
///   [TashilChartPoint.details]).
class TashilLineChart extends StatefulWidget {
  const TashilLineChart({
    super.key,
    required this.categories,
    required this.series,
    required this.semanticsLabel,
    required this.valueLabel,
    this.axisCaption,
    this.height = 280.0,
    this.showTableToggle = true,
    this.emptyMessage = 'مفيش بيانات للرسم',
  });

  /// Category labels in chronological order (for example month names).
  final List<String> categories;
  final List<TashilChartSeries> series;

  /// Spoken name of the chart; the data is appended automatically.
  final String semanticsLabel;

  /// Formats a value for the axis, the tooltip and the table.
  final String Function(double value) valueLabel;

  /// Unit caption above the value axis (for example «ج.م لكل كجم / لتر»).
  final String? axisCaption;
  final double height;
  final bool showTableToggle;
  final String emptyMessage;

  @override
  State<TashilLineChart> createState() => _TashilLineChartState();
}

class _TashilLineChartState extends State<TashilLineChart> {
  int? _hover;
  bool _table = false;

  static const double _axisWidth = 56.0;
  static const double _axisBottom = 28.0;
  static const double _axisTop = TashilSpacing.md;
  static const double _edge = TashilSpacing.md;

  Color _color(ColorScheme s, TashilChartTone t) => switch (t) {
        TashilChartTone.emphasis => s.primary,
        TashilChartTone.reference => s.onSurfaceVariant,
        TashilChartTone.a => s.tertiary,
        TashilChartTone.b => s.error,
        TashilChartTone.c => s.secondary,
        TashilChartTone.d => s.onSurface,
        TashilChartTone.e => s.outline,
        TashilChartTone.f => s.onTertiaryContainer,
      };

  bool get _hasData => widget.series.any((s) => s.points.any((p) => p.value != null));

  String _summary() {
    final b = StringBuffer();
    for (final s in widget.series) {
      final parts = <String>[];
      for (var i = 0; i < widget.categories.length && i < s.points.length; i++) {
        final v = s.points[i].value;
        parts.add('${widget.categories[i]} ${v == null ? 'مفيش بيانات' : widget.valueLabel(v)}');
      }
      b.write('${s.label}: ${parts.join('، ')}. ');
    }
    return b.toString();
  }

  void _setHover(Offset local, double width, bool rtl) {
    final n = widget.categories.length;
    if (n == 0) return;
    final plot = _plot(width, rtl);
    final t = ((local.dx - plot.left) / plot.width).clamp(0.0, 1.0);
    final frac = rtl ? 1 - t : t;
    final i = n == 1 ? 0 : (frac * (n - 1)).round();
    if (i != _hover) setState(() => _hover = i);
  }

  Rect _plot(double width, bool rtl) {
    final left = rtl ? _edge : _axisWidth;
    final right = width - (rtl ? _axisWidth : _edge);
    return Rect.fromLTRB(left, _axisTop, right, widget.height - _axisBottom);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final label = theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant) ?? const TextStyle();

    if (!_hasData || widget.categories.isEmpty) {
      return Padding(
        padding: TashilInsets.allLg,
        child: Center(child: Text(widget.emptyMessage, style: theme.textTheme.bodyMedium)),
      );
    }

    var lo = double.infinity, hi = -double.infinity;
    for (final s in widget.series) {
      for (final p in s.points) {
        final v = p.value;
        if (v == null) continue;
        lo = math.min(lo, v);
        hi = math.max(hi, v);
      }
    }
    final ticks = _niceTicks(lo, hi);

    final chart = LayoutBuilder(builder: (context, box) {
      final width = box.maxWidth;
      final plot = _plot(width, rtl);
      final hover = _hover;
      final painter = _LinePainter(
        categories: widget.categories,
        series: widget.series,
        colors: [for (final s in widget.series) _color(scheme, s.tone)],
        ticks: ticks,
        rtl: rtl,
        plot: plot,
        hover: hover,
        labelStyle: label,
        gridColor: scheme.outlineVariant,
        surface: scheme.surface,
        valueLabel: widget.valueLabel,
        axisWidth: _axisWidth,
      );
      return MouseRegion(
        onHover: (e) => _setHover(e.localPosition, width, rtl),
        onExit: (_) => setState(() => _hover = null),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => _setHover(d.localPosition, width, rtl),
          child: SizedBox(
            width: width,
            height: widget.height,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(child: CustomPaint(painter: painter)),
                if (hover != null) _tooltip(context, plot, hover, width, rtl, scheme, theme),
              ],
            ),
          ),
        ),
      );
    });

    final legend = Wrap(
      spacing: TashilSpacing.lg,
      runSpacing: TashilSpacing.sm,
      children: [
        for (var i = 0; i < widget.series.length; i++)
          _LegendItem(
            key: ValueKey('tashil_chart_legend_${widget.series[i].id}'),
            series: widget.series[i],
            color: _color(scheme, widget.series[i].tone),
            marker: _Marker.values[i % _Marker.values.length],
          ),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.axisCaption != null) ...[
          Text(widget.axisCaption!, style: label),
          TashilGap.sm,
        ],
        Semantics(
          container: true,
          label: widget.semanticsLabel,
          value: _summary(),
          child: ExcludeSemantics(child: chart),
        ),
        TashilGap.md,
        legend,
        if (widget.showTableToggle) ...[
          TashilGap.md,
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TashilButtonGroup(items: [
              TashilButtonItem(
                key: const ValueKey('tashil_chart_table_toggle'),
                label: _table ? 'إخفاء الجدول' : 'عرض كجدول',
                icon: _table ? Icons.expand_less_rounded : Icons.table_rows_rounded,
                kind: TashilButtonKind.text,
                onPressed: () => setState(() => _table = !_table),
              ),
            ]),
          ),
        ],
        if (_table) ...[
          TashilGap.sm,
          _dataTable(),
        ],
      ],
    );
  }

  Widget _dataTable() {
    return TashilDataTable(
      key: const ValueKey('tashil_chart_table'),
      density: TashilTableDensity.compact,
      columnSpacing: TashilSpacing.md,
      horizontalMargin: TashilSpacing.md,
      semanticsLabel: 'جدول بيانات ${widget.semanticsLabel}',
      columns: [
        TashilTableCells.column('الشهر'),
        for (final s in widget.series) TashilTableCells.column(s.label, numeric: true),
      ],
      rows: [
        for (var i = 0; i < widget.categories.length; i++)
          DataRow(cells: [
            TashilTableCells.text(widget.categories[i]),
            for (final s in widget.series)
              TashilTableCells.number(
                  i < s.points.length && s.points[i].value != null ? widget.valueLabel(s.points[i].value!) : '—'),
          ]),
      ],
    );
  }

  Widget _tooltip(BuildContext context, Rect plot, int index, double width, bool rtl, ColorScheme scheme, ThemeData theme) {
    final n = widget.categories.length;
    final t = n == 1 ? 0.5 : index / (n - 1);
    final x = rtl ? plot.right - t * plot.width : plot.left + t * plot.width;
    final entries = <Widget>[];
    for (var i = 0; i < widget.series.length; i++) {
      final s = widget.series[i];
      if (index >= s.points.length) continue;
      final p = s.points[index];
      if (p.value == null) continue;
      entries.add(Padding(
        padding: const EdgeInsets.only(top: TashilSpacing.xs),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('${s.label}: ${widget.valueLabel(p.value!)}',
                style: TashilType.tabular(TashilType.emphasized(theme.textTheme, TashilTextRole.labelMedium))
                    .copyWith(color: scheme.onInverseSurface)),
            for (final d in p.details)
              Text(d,
                  style: TashilType.tabular(theme.textTheme.labelSmall ?? const TextStyle())
                      .copyWith(color: scheme.onInverseSurface)),
          ],
        ),
      ));
    }
    const maxWidth = 220.0;
    final onRight = x < width / 2;
    return Positioned(
      key: const ValueKey('tashil_chart_tooltip'),
      top: _axisTop,
      left: onRight ? x + TashilSpacing.md : null,
      right: onRight ? null : width - x + TashilSpacing.md,
      child: IgnorePointer(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: maxWidth),
          child: DecoratedBox(
            decoration: BoxDecoration(color: scheme.inverseSurface, borderRadius: TashilRadius.smallBorder),
            child: Padding(
              padding: TashilInsets.allMd,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(widget.categories[index],
                      style: TashilType.emphasized(theme.textTheme, TashilTextRole.labelLarge)
                          .copyWith(color: scheme.onInverseSurface)),
                  if (entries.isEmpty)
                    Text('مفيش بيانات في الشهر ده',
                        style: (theme.textTheme.labelSmall ?? const TextStyle()).copyWith(color: scheme.onInverseSurface)),
                  ...entries,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

List<double> _niceTicks(double lo, double hi) {
  if (!lo.isFinite || !hi.isFinite) return const [0, 1];
  if (hi - lo < 1e-9) {
    final pad = math.max(hi.abs() * 0.1, 1.0);
    lo -= pad;
    hi += pad;
  }
  final span = hi - lo;
  final raw = span / 4;
  final mag = math.pow(10, (math.log(raw) / math.ln10).floor()).toDouble();
  final norm = raw / mag;
  final step = (norm <= 1 ? 1 : norm <= 2 ? 2 : norm <= 5 ? 5 : 10) * mag;
  final start = (lo / step).floor() * step;
  final end = (hi / step).ceil() * step;
  return [for (var v = start; v <= end + step / 2; v += step) double.parse(v.toStringAsFixed(6))];
}

class _LegendItem extends StatelessWidget {
  const _LegendItem({super.key, required this.series, required this.color, required this.marker});

  final TashilChartSeries series;
  final Color color;
  final _Marker marker;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 32,
          height: 16,
          child: CustomPaint(painter: _LegendPainter(series: series, color: color, marker: marker)),
        ),
        TashilGap.hSm,
        Flexible(
          child: Text(
            series.label,
            style: series.emphasized
                ? TashilType.emphasized(theme.textTheme, TashilTextRole.labelMedium)
                : theme.textTheme.labelMedium,
          ),
        ),
      ],
    );
  }
}

class _LegendPainter extends CustomPainter {
  _LegendPainter({required this.series, required this.color, required this.marker});

  final TashilChartSeries series;
  final Color color;
  final _Marker marker;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = series.emphasized ? 3 : 2;
    _strokeLine(canvas, Offset(0, y), Offset(size.width, y), paint, series.dashed);
    _drawMarker(canvas, marker, Offset(size.width / 2, y), color, Colors.transparent, 4);
  }

  @override
  bool shouldRepaint(covariant _LegendPainter old) =>
      old.color != color || old.marker != marker || old.series != series;
}

void _strokeLine(Canvas canvas, Offset a, Offset b, Paint paint, bool dashed) {
  if (!dashed) {
    canvas.drawLine(a, b, paint);
    return;
  }
  final path = Path()
    ..moveTo(a.dx, a.dy)
    ..lineTo(b.dx, b.dy);
  _drawDashed(canvas, path, paint);
}

void _drawDashed(Canvas canvas, Path path, Paint paint) {
  const dash = 6.0, gap = 4.0;
  for (final m in path.computeMetrics()) {
    var d = 0.0;
    while (d < m.length) {
      canvas.drawPath(m.extractPath(d, math.min(d + dash, m.length)), paint);
      d += dash + gap;
    }
  }
}

void _drawMarker(Canvas canvas, _Marker m, Offset c, Color color, Color surface, double r) {
  final fill = Paint()
    ..color = color
    ..style = PaintingStyle.fill;
  final stroke = Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2;
  switch (m) {
    case _Marker.circle:
      canvas.drawCircle(c, r, fill);
    case _Marker.ring:
      canvas.drawCircle(c, r, Paint()..color = surface);
      canvas.drawCircle(c, r, stroke);
    case _Marker.square:
      canvas.drawRect(Rect.fromCenter(center: c, width: r * 1.8, height: r * 1.8), fill);
    case _Marker.diamond:
      canvas.drawPath(
          Path()
            ..moveTo(c.dx, c.dy - r * 1.2)
            ..lineTo(c.dx + r * 1.2, c.dy)
            ..lineTo(c.dx, c.dy + r * 1.2)
            ..lineTo(c.dx - r * 1.2, c.dy)
            ..close(),
          fill);
    case _Marker.triangle:
      canvas.drawPath(
          Path()
            ..moveTo(c.dx, c.dy - r * 1.2)
            ..lineTo(c.dx + r * 1.1, c.dy + r)
            ..lineTo(c.dx - r * 1.1, c.dy + r)
            ..close(),
          fill);
    case _Marker.cross:
      canvas.drawLine(c + Offset(-r, -r), c + Offset(r, r), stroke);
      canvas.drawLine(c + Offset(-r, r), c + Offset(r, -r), stroke);
    case _Marker.plus:
      canvas.drawLine(c + Offset(-r * 1.2, 0), c + Offset(r * 1.2, 0), stroke);
      canvas.drawLine(c + Offset(0, -r * 1.2), c + Offset(0, r * 1.2), stroke);
  }
}

class _LinePainter extends CustomPainter {
  _LinePainter({
    required this.categories,
    required this.series,
    required this.colors,
    required this.ticks,
    required this.rtl,
    required this.plot,
    required this.hover,
    required this.labelStyle,
    required this.gridColor,
    required this.surface,
    required this.valueLabel,
    required this.axisWidth,
  });

  final List<String> categories;
  final List<TashilChartSeries> series;
  final List<Color> colors;
  final List<double> ticks;
  final bool rtl;
  final Rect plot;
  final int? hover;
  final TextStyle labelStyle;
  final Color gridColor;
  final Color surface;
  final String Function(double) valueLabel;
  final double axisWidth;

  double _x(int i) {
    final n = categories.length;
    final t = n == 1 ? 0.5 : i / (n - 1);
    return rtl ? plot.right - t * plot.width : plot.left + t * plot.width;
  }

  double _y(double v) {
    final lo = ticks.first, hi = ticks.last;
    return plot.bottom - (v - lo) / (hi - lo) * plot.height;
  }

  void _text(Canvas canvas, String text, Offset anchor, {required Alignment align}) {
    final tp = TextPainter(
      text: TextSpan(text: text, style: labelStyle),
      textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
      maxLines: 1,
    )..layout();
    canvas.save();
    canvas.translate(
      anchor.dx - tp.width * (align.x + 1) / 2,
      anchor.dy - tp.height * (align.y + 1) / 2,
    );
    tp.paint(canvas, Offset.zero);
    canvas.restore();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (final t in ticks) {
      final y = _y(t);
      canvas.drawLine(Offset(plot.left, y), Offset(plot.right, y), grid);
      final axisX = rtl ? plot.right + TashilSpacing.sm : plot.left - TashilSpacing.sm;
      _text(canvas, valueLabel(t), Offset(axisX, y), align: rtl ? Alignment.centerLeft : Alignment.centerRight);
    }

    final n = categories.length;
    final step = n <= 8 ? 1 : (n / 8).ceil();
    for (var i = 0; i < n; i += step) {
      _text(canvas, categories[i], Offset(_x(i), plot.bottom + TashilSpacing.sm), align: Alignment.topCenter);
    }

    if (hover != null) {
      canvas.drawLine(
          Offset(_x(hover!), plot.top),
          Offset(_x(hover!), plot.bottom),
          Paint()
            ..color = gridColor
            ..strokeWidth = 2);
    }

    // Heavier lines last so the emphasized series is never hidden.
    final order = [for (var i = 0; i < series.length; i++) i]
      ..sort((a, b) => (series[a].emphasized ? 1 : 0).compareTo(series[b].emphasized ? 1 : 0));
    for (final si in order) {
      final s = series[si];
      final line = Paint()
        ..color = colors[si]
        ..style = PaintingStyle.stroke
        ..strokeWidth = s.emphasized ? 3.5 : 2
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round;
      final path = Path();
      var open = false;
      for (var i = 0; i < n && i < s.points.length; i++) {
        final v = s.points[i].value;
        if (v == null) {
          open = false;
          continue;
        }
        final p = Offset(_x(i), _y(v));
        if (open) {
          path.lineTo(p.dx, p.dy);
        } else {
          path.moveTo(p.dx, p.dy);
          open = true;
        }
      }
      if (s.dashed) {
        _drawDashed(canvas, path, line);
      } else {
        canvas.drawPath(path, line);
      }
      final marker = _Marker.values[si % _Marker.values.length];
      for (var i = 0; i < n && i < s.points.length; i++) {
        final v = s.points[i].value;
        if (v == null) continue;
        _drawMarker(canvas, marker, Offset(_x(i), _y(v)), colors[si], surface, s.emphasized ? 5 : 4);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _LinePainter old) =>
      old.hover != hover ||
      old.rtl != rtl ||
      old.plot != plot ||
      old.series != series ||
      old.categories != categories ||
      old.ticks != ticks ||
      old.gridColor != gridColor;
}

/// A chart on a titled [TashilCard]: title, optional subtitle, then the chart.
class TashilChartCard extends StatelessWidget {
  const TashilChartCard({super.key, required this.title, this.subtitle, required this.child});

  final String title;
  final String? subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return TashilCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: theme.textTheme.titleMedium),
          if (subtitle != null) ...[
            TashilGap.xs,
            Text(subtitle!, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          ],
          TashilGap.lg,
          child,
        ],
      ),
    );
  }
}
