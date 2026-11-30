import 'package:flutter/material.dart';

import '../../../../core/design/semantic_colors.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/design/typography.dart';
import '../../data/oos_chat_models.dart';
import '../oos_chat_strings.dart';
import 'oos_charts.dart';
import 'oos_chat_common.dart';

/// Renders a structured server [OosReport]: title, summary, KPI chips, tables,
/// charts, findings, recommendations and sources.
///
/// The report body is Arabic data from the server, so it always lays out RTL
/// even when the surrounding chrome is English.
class OosReportView extends StatelessWidget {
  const OosReportView({
    super.key,
    required this.report,
    this.actions = const [],
    this.badge,
  });

  final OosReport report;

  /// Header actions (save, re-run) supplied by the host.
  final List<Widget> actions;

  /// Optional label above the title (e.g. "Saved report").
  final Widget? badge;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final t = OosChatStrings.of(context);

    return Directionality(
      textDirection: TextDirection.rtl,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: cs.surfaceContainerLow,
          borderRadius: TashilRadius.largeBorder,
          border: Border.all(color: cs.outlineVariant),
        ),
        child: Padding(
          padding: TashilSpacing.allLg,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Header(report: report, actions: actions, badge: badge, t: t),
              if (report.status == OosReportStatus.insufficientData)
                Padding(
                  padding:
                      const EdgeInsetsDirectional.only(top: TashilSpacing.md),
                  child: OosBanner(
                    bannerKey: const ValueKey('oos_status_insufficient'),
                    tone: TashilTone.warning,
                    icon: Icons.search_off_rounded,
                    title: t.insufficientTitle,
                    body: report.summary.isNotEmpty
                        ? report.summary
                        : t.insufficientBody,
                  ),
                )
              else if (report.status == OosReportStatus.refused)
                Padding(
                  padding:
                      const EdgeInsetsDirectional.only(top: TashilSpacing.md),
                  child: OosBanner(
                    bannerKey: const ValueKey('oos_status_refused'),
                    tone: TashilTone.info,
                    icon: Icons.shield_rounded,
                    title: t.refusedTitle,
                    body: report.refusalReason.isNotEmpty
                        ? report.refusalReason
                        : (report.summary.isNotEmpty
                            ? report.summary
                            : t.refusedBody),
                  ),
                )
              else if (report.summary.isNotEmpty) ...[
                const SizedBox(height: TashilSpacing.md),
                SelectableText(
                  report.summary,
                  style: theme.textTheme.bodyLarge,
                ),
              ],
              if (report.kpiChips.isNotEmpty) ...[
                const SizedBox(height: TashilSpacing.lg),
                _KpiStrip(chips: report.kpiChips),
              ],
              if (report.charts.isNotEmpty) ...[
                OosSectionTitle(t.charts, icon: Icons.bar_chart_rounded),
                _ChartGrid(charts: report.charts),
              ],
              if (report.tables.isNotEmpty) ...[
                OosSectionTitle(t.tables, icon: Icons.table_chart_rounded),
                for (final tb in report.tables)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(
                        bottom: TashilSpacing.lg),
                    child: _TableCard(table: tb, t: t),
                  ),
              ],
              if (report.findings.isNotEmpty) ...[
                OosSectionTitle(t.findings, icon: Icons.insights_rounded),
                for (final f in report.findings)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(
                        bottom: TashilSpacing.md),
                    child: _FindingCard(finding: f, t: t),
                  ),
              ],
              if (report.recommendations.isNotEmpty) ...[
                OosSectionTitle(t.recommendations,
                    icon: Icons.task_alt_rounded),
                for (final r in report.recommendations)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(
                        bottom: TashilSpacing.md),
                    child: _RecommendationCard(rec: r, t: t),
                  ),
              ],
              if (report.sources.isNotEmpty) ...[
                const SizedBox(height: TashilSpacing.md),
                _SourcesTile(sources: report.sources, t: t),
              ],
              const SizedBox(height: TashilSpacing.md),
              _Footer(report: report, t: t),
            ],
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.report,
    required this.actions,
    required this.badge,
    required this.t,
  });

  final OosReport report;
  final List<Widget> actions;
  final Widget? badge;
  final OosChatStrings t;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final title = report.title.isNotEmpty ? report.title : report.question;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (badge != null)
          Padding(
            padding: const EdgeInsetsDirectional.only(bottom: TashilSpacing.sm),
            child: Align(
                alignment: AlignmentDirectional.centerStart, child: badge),
          ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text(title, style: theme.textTheme.titleLarge),
              ),
            ),
            if (actions.isNotEmpty) ...[
              const SizedBox(width: TashilSpacing.md),
              Wrap(
                spacing: TashilSpacing.sm,
                runSpacing: TashilSpacing.sm,
                alignment: WrapAlignment.end,
                children: actions,
              ),
            ],
          ],
        ),
      ],
    );
  }
}

class _KpiStrip extends StatelessWidget {
  const _KpiStrip({required this.chips});

  final List<OosKpiChip> chips;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      const gap = TashilSpacing.md;
      final cols = c.maxWidth >= 720
          ? 4
          : c.maxWidth >= 480
              ? 3
              : 2;
      final w = (c.maxWidth - gap * (cols - 1)) / cols;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (final chip in chips)
            SizedBox(width: w, child: _KpiCard(chip: chip)),
        ],
      );
    });
  }
}

class _KpiCard extends StatelessWidget {
  const _KpiCard({required this.chip});

  final OosKpiChip chip;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = OosToneColors.forKpi(context, chip.tone);
    final value = chip.unit.isEmpty
        ? chip.formattedValue
        : chip.formattedValue.contains(chip.unit)
            ? chip.formattedValue
            : '${chip.formattedValue} ${chip.unit}';
    return Semantics(
      container: true,
      label: '${chip.label}: $value'
          '${chip.deltaFormatted.isEmpty ? '' : ' ${chip.deltaFormatted}'}',
      child: ExcludeSemantics(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: c.container,
            borderRadius: TashilRadius.mediumBorder,
          ),
          child: Padding(
            padding: TashilSpacing.allMd,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  chip.label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium
                      ?.copyWith(color: c.onContainer),
                ),
                const SizedBox(height: TashilSpacing.xs),
                Text(
                  value,
                  textDirection: TextDirection.ltr,
                  style: TashilType.tabular(
                    theme.textTheme.headlineSmall!
                        .copyWith(color: c.onContainer),
                  ),
                ),
                if (chip.deltaFormatted.isNotEmpty) ...[
                  const SizedBox(height: TashilSpacing.xs),
                  Text(
                    chip.deltaFormatted,
                    textDirection: TextDirection.ltr,
                    style: theme.textTheme.labelMedium
                        ?.copyWith(color: c.onContainer),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ChartGrid extends StatelessWidget {
  const _ChartGrid({required this.charts});

  final List<OosChart> charts;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      const gap = TashilSpacing.lg;
      final two = c.maxWidth >= 760 && charts.length > 1;
      final w = two ? (c.maxWidth - gap) / 2 : c.maxWidth;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (final chart in charts)
            SizedBox(width: w, child: OosChartView(chart: chart)),
        ],
      );
    });
  }
}

class _TableCard extends StatefulWidget {
  const _TableCard({required this.table, required this.t});

  final OosTable table;
  final OosChatStrings t;

  @override
  State<_TableCard> createState() => _TableCardState();
}

class _TableCardState extends State<_TableCard> {
  final ScrollController scroll = ScrollController();

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final table = widget.table;
    final t = widget.t;
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final cols = table.columns;

    Alignment alignFor(OosTableColumn c) => c.align == 'left'
        ? Alignment.centerLeft
        : c.align == 'right'
            ? Alignment.centerRight
            : AlignmentDirectional.centerStart.resolve(TextDirection.rtl);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: TashilRadius.mediumBorder,
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: TashilSpacing.allLg,
            child: Text(table.title, style: theme.textTheme.titleSmall),
          ),
          Scrollbar(
            controller: scroll,
            child: SingleChildScrollView(
              controller: scroll,
              scrollDirection: Axis.horizontal,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 320),
                child: Table(
                  defaultColumnWidth: const IntrinsicColumnWidth(),
                  border: TableBorder(
                    horizontalInside: BorderSide(color: cs.outlineVariant),
                    top: BorderSide(color: cs.outlineVariant),
                  ),
                  children: [
                    TableRow(
                      decoration: BoxDecoration(color: cs.surfaceContainerHigh),
                      children: [
                        for (final c in cols)
                          _Cell(
                            align: alignFor(c),
                            child: Text(
                              c.label,
                              style: TashilType.emphasized(
                                theme.textTheme,
                                TashilTextRole.labelLarge,
                              ),
                            ),
                          ),
                      ],
                    ),
                    for (final row in table.rows)
                      TableRow(
                        children: [
                          for (var i = 0; i < cols.length; i++)
                            _Cell(
                              align: alignFor(cols[i]),
                              child: Text(
                                i < row.length ? row[i] : '',
                                textDirection: cols[i].isNumeric
                                    ? TextDirection.ltr
                                    : null,
                                style: cols[i].isNumeric
                                    ? TashilType.tabular(
                                        theme.textTheme.bodyMedium!)
                                    : theme.textTheme.bodyMedium,
                              ),
                            ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ),
          if (table.truncated)
            Padding(
              padding: TashilSpacing.allMd,
              child: Text(
                t.truncated(table.rows.length, table.rowCount),
                style: theme.textTheme.labelMedium
                    ?.copyWith(color: cs.onSurfaceVariant),
              ),
            ),
        ],
      ),
    );
  }
}

class _Cell extends StatelessWidget {
  const _Cell({required this.child, required this.align});

  final Widget child;
  final Alignment align;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: TashilSizes.minPointer),
      child: Padding(
        padding: const EdgeInsetsDirectional.symmetric(
          horizontal: TashilSpacing.md,
          vertical: TashilSpacing.sm,
        ),
        child: Align(alignment: align, widthFactor: 1, child: child),
      ),
    );
  }
}

class _Citations extends StatelessWidget {
  const _Citations({required this.citations, required this.color});

  final List<OosCitation> citations;
  final Color color;

  @override
  Widget build(BuildContext context) {
    if (citations.isEmpty) return const SizedBox.shrink();
    final style = Theme.of(context)
        .textTheme
        .labelMedium
        ?.copyWith(color: color.withValues(alpha: 0.85));
    return Padding(
      padding: const EdgeInsetsDirectional.only(top: TashilSpacing.sm),
      child: Wrap(
        spacing: TashilSpacing.md,
        runSpacing: TashilSpacing.xs,
        children: [
          for (final c in citations)
            Text(
              '${c.metric}${c.entity.isEmpty ? '' : ' (${c.entity})'}: ${c.formattedValue}',
              style: style,
            ),
        ],
      ),
    );
  }
}

class _FindingCard extends StatelessWidget {
  const _FindingCard({required this.finding, required this.t});

  final OosFinding finding;
  final OosChatStrings t;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = OosToneColors.forSeverity(context, finding.severity);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.container,
        borderRadius: TashilRadius.mediumBorder,
      ),
      child: Padding(
        padding: TashilSpacing.allLg,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              label: t.severity(finding.severity),
              child: Icon(
                OosToneColors.severityIcon(finding.severity),
                color: c.accent,
                size: TashilSizes.icon,
              ),
            ),
            const SizedBox(width: TashilSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(finding.title,
                      style: theme.textTheme.titleSmall
                          ?.copyWith(color: c.onContainer)),
                  if (finding.body.isNotEmpty) ...[
                    const SizedBox(height: TashilSpacing.xs),
                    Text(finding.body,
                        style: theme.textTheme.bodyMedium
                            ?.copyWith(color: c.onContainer)),
                  ],
                  _Citations(
                      citations: finding.citations, color: c.onContainer),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RecommendationCard extends StatelessWidget {
  const _RecommendationCard({required this.rec, required this.t});

  final OosRecommendation rec;
  final OosChatStrings t;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final tone = switch (rec.priority) {
      'high' => OosToneColors.forTone(context, TashilTone.error),
      'medium' => OosToneColors.forTone(context, TashilTone.warning),
      _ => OosToneColors.forTone(context, TashilTone.info),
    };
    return DecoratedBox(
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
            Row(
              children: [
                Expanded(
                  child: Text(rec.title, style: theme.textTheme.titleSmall),
                ),
                const SizedBox(width: TashilSpacing.sm),
                OosTag(
                  label: t.priority(rec.priority),
                  icon: Icons.flag_rounded,
                  colors: tone,
                ),
              ],
            ),
            if (rec.action.isNotEmpty) ...[
              const SizedBox(height: TashilSpacing.sm),
              Text(rec.action, style: theme.textTheme.bodyMedium),
            ],
            _Citations(citations: rec.citations, color: cs.onSurfaceVariant),
          ],
        ),
      ),
    );
  }
}

class _SourcesTile extends StatelessWidget {
  const _SourcesTile({required this.sources, required this.t});

  final List<OosSource> sources;
  final OosChatStrings t;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: TashilRadius.mediumBorder,
        border: Border.all(color: cs.outlineVariant),
      ),
      child: ClipRRect(
        borderRadius: TashilRadius.mediumBorder,
        child: Theme(
          data: theme.copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            key: const ValueKey('oos_sources'),
            leading: Icon(Icons.storage_rounded, color: cs.primary),
            title: Text(t.sources(sources.length),
                style: theme.textTheme.titleSmall),
            childrenPadding: TashilSpacing.allLg,
            expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final s in sources)
                Padding(
                  padding: const EdgeInsetsDirectional.only(
                      bottom: TashilSpacing.lg),
                  child: _SourceRow(source: s, t: t),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SourceRow extends StatelessWidget {
  const _SourceRow({required this.source, required this.t});

  final OosSource source;
  final OosChatStrings t;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final meta =
        theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant);
    final period = [source.minPeriod, source.maxPeriod]
        .where((e) => e.isNotEmpty)
        .join(' - ');
    Widget line(String label, String value) => Padding(
          padding: const EdgeInsetsDirectional.only(top: TashilSpacing.xs),
          child: Text.rich(
            TextSpan(children: [
              TextSpan(text: '$label: '),
              TextSpan(text: value),
            ]),
            style: meta,
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                source.title.isNotEmpty ? source.title : source.toolName,
                style: theme.textTheme.titleSmall,
              ),
            ),
            if (source.cacheHit)
              OosTag(label: t.cached, icon: Icons.bolt_rounded),
          ],
        ),
        if (source.tables.isNotEmpty)
          line(t.tablesUsed, source.tables.join('، ')),
        line(t.rowsLabel, '${source.rowCount}'),
        if (period.isNotEmpty) line(t.period, period),
        if (source.lastIngestedAt.isNotEmpty)
          line(t.lastIngested, source.lastIngestedAt),
        if (source.queriedAt.isNotEmpty) line(t.queriedAt, source.queriedAt),
      ],
    );
  }
}

String _formatStamp(DateTime d) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
}

class _Footer extends StatelessWidget {
  const _Footer({required this.report, required this.t});

  final OosReport report;
  final OosChatStrings t;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final style =
        theme.textTheme.labelMedium?.copyWith(color: cs.onSurfaceVariant);
    final when = report.generatedAt == null
        ? null
        : _formatStamp(report.generatedAt!.toLocal());
    return Wrap(
      spacing: TashilSpacing.lg,
      runSpacing: TashilSpacing.xs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.lock_outline_rounded,
                size: TashilSizes.iconDense, color: cs.onSurfaceVariant),
            const SizedBox(width: TashilSpacing.xs),
            Text(t.readOnly, style: style),
          ],
        ),
        if (report.modelUsed.isNotEmpty)
          Text(
            t.model(report.modelUsed),
            textDirection: TextDirection.ltr,
            style: style,
          ),
        if (when != null) Text(t.generatedAt(when), style: style),
      ],
    );
  }
}
