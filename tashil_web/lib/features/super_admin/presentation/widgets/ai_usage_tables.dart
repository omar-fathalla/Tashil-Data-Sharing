import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/design/components/tashil_button_group.dart';
import '../../../../core/design/components/tashil_card.dart';
import '../../../../core/design/components/tashil_data_table.dart';
import '../../../../core/design/components/tashil_sheets.dart';
import '../../../../core/design/components/tashil_status_tag.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/design/typography.dart';
import '../../data/ai_usage_models.dart';
import 'ai_usage_format.dart';

typedef AiUsageNameOf = String Function(String tenantKey);

/// Sort state of one table: column index and direction.
class _Sort {
  const _Sort(this.column, this.ascending);
  final int column;
  final bool ascending;
}

int _cmpNum(num a, num b) => a.compareTo(b);

TextStyle? _muted(BuildContext context) => Theme.of(context)
    .textTheme
    .bodySmall
    ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);

/// Section title used above the compact (card) lists.
class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title, {this.subtitle, this.trailing});

  final String title;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title,
            style: TashilType.emphasized(
                theme.textTheme, TashilTextRole.titleMedium)),
        if (subtitle != null) ...[
          TashilGap.xs,
          Text(subtitle!, style: _muted(context)),
        ],
        if (trailing != null) ...[TashilGap.sm, trailing!],
      ],
    );
  }
}

/// A label / value line in a compact card, the value in tabular digits.
class _Figure extends StatelessWidget {
  const _Figure(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text.rich(
      TextSpan(children: [
        TextSpan(text: '$label: ', style: _muted(context)),
        TextSpan(
          text: AiUsageFormat.ltr(value),
          style: TashilType.tabular(
              theme.textTheme.bodyMedium ?? const TextStyle()),
        ),
      ]),
    );
  }
}

// ---------------------------------------------------------------------------
// By company
// ---------------------------------------------------------------------------

/// «الاستهلاك حسب الشركة»: questions, calls, input and output tokens, cost and
/// share of the logged spend, with a «الإجمالي» row. Tapping a company filters
/// the page to it.
class AiUsageTenantTable extends StatefulWidget {
  const AiUsageTenantTable({
    super.key,
    required this.rows,
    required this.shareBase,
    required this.nameOf,
    required this.selected,
    required this.onSelect,
    required this.compact,
    this.emptyState,
    this.isLoading = false,
  });

  final List<AiUsageBucket> rows;

  /// Cost the share column divides by (all companies of the month).
  final double shareBase;
  final AiUsageNameOf nameOf;
  final String? selected;
  final ValueChanged<String> onSelect;
  final bool compact;
  final Widget? emptyState;
  final bool isLoading;

  static const title = 'الاستهلاك حسب الشركة';

  @override
  State<AiUsageTenantTable> createState() => _AiUsageTenantTableState();
}

class _AiUsageTenantTableState extends State<AiUsageTenantTable> {
  _Sort _sort = const _Sort(5, false);

  double _share(double cost) =>
      widget.shareBase <= 0 ? 0 : cost / widget.shareBase * 100;

  List<AiUsageBucket> get _sorted {
    final list = [...widget.rows];
    int key(AiUsageBucket a, AiUsageBucket b) => switch (_sort.column) {
          0 => widget.nameOf(a.key).compareTo(widget.nameOf(b.key)),
          1 => _cmpNum(a.questions, b.questions),
          2 => _cmpNum(a.aiCalls, b.aiCalls),
          3 => _cmpNum(a.inputTokens, b.inputTokens),
          4 => _cmpNum(a.outputTokens, b.outputTokens),
          _ => _cmpNum(a.costUsd, b.costUsd),
        };
    list.sort((a, b) => _sort.ascending ? key(a, b) : key(b, a));
    return list;
  }

  void _onSort(int i, bool asc) => setState(() => _sort = _Sort(i, asc));

  @override
  Widget build(BuildContext context) {
    final rows = _sorted;
    final q = rows.fold<int>(0, (s, r) => s + r.questions);
    final calls = rows.fold<int>(0, (s, r) => s + r.aiCalls);
    final input = rows.fold<int>(0, (s, r) => s + r.inputTokens);
    final output = rows.fold<int>(0, (s, r) => s + r.outputTokens);
    final cost = rows.fold<double>(0, (s, r) => s + r.costUsd);
    const subtitle = 'اضغط على شركة لعرض أسئلتها فقط في السجل';

    if (widget.compact) {
      return Column(
        key: const ValueKey('ai_usage_tenant_table'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _SectionTitle(AiUsageTenantTable.title, subtitle: subtitle),
          TashilGap.md,
          if (rows.isEmpty && widget.emptyState != null)
            TashilCard(child: widget.emptyState!)
          else ...[
            for (final r in rows) ...[
              _TenantCard(
                bucket: r,
                name: widget.nameOf(r.key),
                share: _share(r.costUsd),
                selected: widget.selected == r.key,
                onTap: () => widget.onSelect(r.key),
              ),
              TashilGap.sm,
            ],
            _TotalsCard(
              key: const ValueKey('ai_usage_tenant_totals'),
              cost: cost,
              lines: [
                '${AiUsageFormat.count(q)} سؤال · ${AiUsageFormat.count(calls)} استدعاء · الحصة ${AiUsageFormat.ltr(AiUsageFormat.percent(_share(cost)))}',
                'إدخال: ${AiUsageFormat.ltr(AiUsageFormat.count(input))} · إخراج: ${AiUsageFormat.ltr(AiUsageFormat.count(output))}',
              ],
            ),
          ],
        ],
      );
    }

    final muted = _muted(context);
    return TashilDataTable(
      key: const ValueKey('ai_usage_tenant_table'),
      title: AiUsageTenantTable.title,
      subtitle: subtitle,
      density: TashilTableDensity.report,
      semanticsLabel: AiUsageTenantTable.title,
      isLoading: widget.isLoading,
      emptyState: widget.emptyState,
      sortColumnIndex: _sort.column,
      sortAscending: _sort.ascending,
      columns: [
        TashilTableCells.column('الشركة',
            alignment: MainAxisAlignment.start,
            width: 220,
            fill: true,
            onSort: _onSort),
        for (final (label, width) in const [
          ('الأسئلة', 80.0),
          ('الاستدعاءات', 96.0),
          ('رموز الإدخال', 112.0),
          ('رموز الإخراج', 112.0),
          ('التكلفة', 96.0),
        ])
          TashilTableCells.column(label,
              numeric: true,
              alignment: MainAxisAlignment.end,
              width: width,
              onSort: _onSort),
        TashilTableCells.column('الحصة %',
            numeric: true,
            alignment: MainAxisAlignment.end,
            width: 80,
            onSort: _onSort),
      ],
      rows: [
        for (final r in rows)
          DataRow(
            key: ValueKey('ai_usage_tenant_${r.key}'),
            selected: widget.selected == r.key,
            onSelectChanged: (_) => widget.onSelect(r.key),
            cells: [
              TashilTableCells.text(
                widget.nameOf(r.key),
                align: TextAlign.start,
                maxLines: 1,
                below: widget.nameOf(r.key) == r.key
                    ? null
                    : Text(r.key,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textDirection: TextDirection.ltr,
                        style: muted),
              ),
              TashilTableCells.number(AiUsageFormat.count(r.questions),
                  align: TextAlign.end),
              TashilTableCells.number(AiUsageFormat.count(r.aiCalls),
                  align: TextAlign.end),
              TashilTableCells.number(AiUsageFormat.count(r.inputTokens),
                  align: TextAlign.end),
              TashilTableCells.number(AiUsageFormat.count(r.outputTokens),
                  align: TextAlign.end),
              TashilTableCells.number(AiUsageFormat.usd(r.costUsd),
                  align: TextAlign.end),
              TashilTableCells.number(AiUsageFormat.percent(_share(r.costUsd)),
                  align: TextAlign.end),
            ],
          ),
      ],
      totalsRow: rows.isEmpty
          ? null
          : [
              TashilTableCells.text('الإجمالي',
                  align: TextAlign.start, strong: true, maxLines: 1),
              TashilTableCells.number(AiUsageFormat.count(q),
                  align: TextAlign.end, strong: true),
              TashilTableCells.number(AiUsageFormat.count(calls),
                  align: TextAlign.end, strong: true),
              TashilTableCells.number(AiUsageFormat.count(input),
                  align: TextAlign.end, strong: true),
              TashilTableCells.number(AiUsageFormat.count(output),
                  align: TextAlign.end, strong: true),
              TashilTableCells.number(AiUsageFormat.usd(cost),
                  align: TextAlign.end,
                  strong: true,
                  key: const ValueKey('ai_usage_tenant_total_cost')),
              TashilTableCells.number(AiUsageFormat.percent(_share(cost)),
                  align: TextAlign.end, strong: true),
            ],
    );
  }
}

class _TenantCard extends StatelessWidget {
  const _TenantCard({
    required this.bucket,
    required this.name,
    required this.share,
    required this.selected,
    required this.onTap,
  });

  final AiUsageBucket bucket;
  final String name;
  final double share;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final card = TashilCard(
      key: ValueKey('ai_usage_tenant_card_${bucket.key}'),
      variant: selected ? TashilCardVariant.filled : TashilCardVariant.outlined,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TashilType.emphasized(
                        theme.textTheme, TashilTextRole.titleSmall)),
              ),
              TashilGap.hSm,
              Text(AiUsageFormat.usd(bucket.costUsd),
                  style: TashilType.tabular(TashilType.emphasized(
                      theme.textTheme, TashilTextRole.titleMedium))),
            ],
          ),
          TashilGap.xs,
          Text(
            '${AiUsageFormat.count(bucket.questions)} سؤال · ${AiUsageFormat.count(bucket.aiCalls)} استدعاء · الحصة ${AiUsageFormat.ltr(AiUsageFormat.percent(share))}',
            style: TashilType.tabular(
                theme.textTheme.bodyMedium ?? const TextStyle()),
          ),
          TashilGap.xs,
          Wrap(
            spacing: TashilSpacing.lg,
            runSpacing: TashilSpacing.xs,
            children: [
              _Figure('إدخال', AiUsageFormat.count(bucket.inputTokens)),
              _Figure('إخراج', AiUsageFormat.count(bucket.outputTokens)),
            ],
          ),
        ],
      ),
    );
    return Semantics(selected: selected, child: card);
  }
}

class _TotalsCard extends StatelessWidget {
  const _TotalsCard({super.key, required this.cost, required this.lines});

  final double cost;
  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strong =
        TashilType.emphasized(theme.textTheme, TashilTextRole.titleSmall);
    return TashilCard.filled(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text('الإجمالي', style: strong)),
              Text(AiUsageFormat.usd(cost), style: TashilType.tabular(strong)),
            ],
          ),
          for (final l in lines) ...[
            TashilGap.xs,
            Text(l,
                style: TashilType.tabular(
                    theme.textTheme.bodyMedium ?? const TextStyle())),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// By model
// ---------------------------------------------------------------------------

/// «الاستهلاك حسب النموذج وحالة التنفيذ», with the provider as a tag under
/// each model, a «الإجمالي» row and the outcome counts in the header.
class AiUsageModelTable extends StatefulWidget {
  const AiUsageModelTable({
    super.key,
    required this.rows,
    required this.outcomes,
    required this.compact,
    this.emptyState,
    this.isLoading = false,
  });

  final List<AiUsageBucket> rows;
  final Map<String, int> outcomes;
  final bool compact;
  final Widget? emptyState;
  final bool isLoading;

  static const title = 'الاستهلاك حسب النموذج وحالة التنفيذ';

  @override
  State<AiUsageModelTable> createState() => _AiUsageModelTableState();
}

class _AiUsageModelTableState extends State<AiUsageModelTable> {
  _Sort _sort = const _Sort(5, false);

  List<AiUsageBucket> get _sorted {
    final list = [...widget.rows];
    int key(AiUsageBucket a, AiUsageBucket b) => switch (_sort.column) {
          0 => AiUsageFormat.modelName(a.provider, a.model)
              .compareTo(AiUsageFormat.modelName(b.provider, b.model)),
          1 => _cmpNum(a.questions, b.questions),
          2 => _cmpNum(a.aiCalls, b.aiCalls),
          3 => _cmpNum(a.inputTokens, b.inputTokens),
          4 => _cmpNum(a.outputTokens, b.outputTokens),
          _ => _cmpNum(a.costUsd, b.costUsd) != 0
              ? _cmpNum(a.costUsd, b.costUsd)
              : _cmpNum(a.questions, b.questions),
        };
    list.sort((a, b) => _sort.ascending ? key(a, b) : key(b, a));
    return list;
  }

  void _onSort(int i, bool asc) => setState(() => _sort = _Sort(i, asc));

  static bool _unpriced(AiUsageBucket b) =>
      b.costUsd == 0 && AiUsageFormat.providerKey(b.provider) != 'anthropic';

  Widget _outcomes() {
    final ok = widget.outcomes['ok'] ?? 0;
    final fb = widget.outcomes['fallback'] ?? 0;
    final err = widget.outcomes['error'] ?? 0;
    return Wrap(
      key: const ValueKey('ai_usage_outcomes'),
      spacing: TashilSpacing.sm,
      runSpacing: TashilSpacing.xs,
      children: [
        for (final (k, n) in [('ok', ok), ('fallback', fb), ('error', err)])
          Builder(builder: (context) {
            final (label, tone, icon) = AiUsageFormat.outcome(k);
            return TashilStatusTag(
                label: '$label: ${AiUsageFormat.count(n)}',
                tone: tone,
                icon: icon);
          }),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final rows = _sorted;
    final q = rows.fold<int>(0, (s, r) => s + r.questions);
    final calls = rows.fold<int>(0, (s, r) => s + r.aiCalls);
    final input = rows.fold<int>(0, (s, r) => s + r.inputTokens);
    final output = rows.fold<int>(0, (s, r) => s + r.outputTokens);
    final cost = rows.fold<double>(0, (s, r) => s + r.costUsd);
    const subtitle = 'توزيع الأسئلة والتكلفة على النماذج المستخدمة في الشهر';

    if (widget.compact) {
      return Column(
        key: const ValueKey('ai_usage_model_table'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SectionTitle(AiUsageModelTable.title,
              subtitle: subtitle, trailing: _outcomes()),
          TashilGap.md,
          if (rows.isEmpty && widget.emptyState != null)
            TashilCard(child: widget.emptyState!)
          else ...[
            for (final r in rows) ...[
              _ModelCard(bucket: r, unpriced: _unpriced(r)),
              TashilGap.sm,
            ],
            _TotalsCard(
              key: const ValueKey('ai_usage_model_totals'),
              cost: cost,
              lines: [
                '${AiUsageFormat.count(q)} سؤال · ${AiUsageFormat.count(calls)} استدعاء',
                'إدخال: ${AiUsageFormat.ltr(AiUsageFormat.count(input))} · إخراج: ${AiUsageFormat.ltr(AiUsageFormat.count(output))}',
              ],
            ),
          ],
        ],
      );
    }

    return TashilDataTable(
      key: const ValueKey('ai_usage_model_table'),
      title: AiUsageModelTable.title,
      subtitle: subtitle,
      trailing: _outcomes(),
      density: TashilTableDensity.report,
      semanticsLabel: AiUsageModelTable.title,
      isLoading: widget.isLoading,
      emptyState: widget.emptyState,
      sortColumnIndex: _sort.column,
      sortAscending: _sort.ascending,
      columns: [
        TashilTableCells.column('النموذج',
            alignment: MainAxisAlignment.start,
            width: 220,
            fill: true,
            onSort: _onSort),
        for (final (label, width) in const [
          ('الأسئلة', 80.0),
          ('الاستدعاءات', 96.0),
          ('رموز الإدخال', 112.0),
          ('رموز الإخراج', 112.0),
          ('التكلفة التقديرية', 120.0),
        ])
          TashilTableCells.column(label,
              numeric: true,
              alignment: MainAxisAlignment.end,
              width: width,
              onSort: _onSort),
      ],
      rows: [
        for (final r in rows)
          DataRow(
            key: ValueKey('ai_usage_model_${r.key}'),
            cells: [
              TashilTableCells.text(
                AiUsageFormat.modelName(r.provider, r.model),
                align: TextAlign.start,
                maxLines: 1,
                below: Builder(builder: (context) {
                  final (label, tone) = AiUsageFormat.providerTag(r.provider);
                  return TashilStatusTag(label: label, tone: tone);
                }),
              ),
              TashilTableCells.number(AiUsageFormat.count(r.questions),
                  align: TextAlign.end),
              TashilTableCells.number(AiUsageFormat.count(r.aiCalls),
                  align: TextAlign.end),
              TashilTableCells.number(AiUsageFormat.count(r.inputTokens),
                  align: TextAlign.end),
              TashilTableCells.number(AiUsageFormat.count(r.outputTokens),
                  align: TextAlign.end),
              _unpriced(r)
                  ? TashilTableCells.text('غير مسعّر',
                      align: TextAlign.end, maxLines: 1, style: _muted(context))
                  : TashilTableCells.number(AiUsageFormat.usd(r.costUsd),
                      align: TextAlign.end),
            ],
          ),
      ],
      totalsRow: rows.isEmpty
          ? null
          : [
              TashilTableCells.text('الإجمالي',
                  align: TextAlign.start, strong: true, maxLines: 1),
              TashilTableCells.number(AiUsageFormat.count(q),
                  align: TextAlign.end, strong: true),
              TashilTableCells.number(AiUsageFormat.count(calls),
                  align: TextAlign.end, strong: true),
              TashilTableCells.number(AiUsageFormat.count(input),
                  align: TextAlign.end, strong: true),
              TashilTableCells.number(AiUsageFormat.count(output),
                  align: TextAlign.end, strong: true),
              TashilTableCells.number(AiUsageFormat.usd(cost),
                  align: TextAlign.end, strong: true),
            ],
    );
  }
}

class _ModelCard extends StatelessWidget {
  const _ModelCard({required this.bucket, required this.unpriced});

  final AiUsageBucket bucket;
  final bool unpriced;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (tag, tone) = AiUsageFormat.providerTag(bucket.provider);
    return TashilCard(
      key: ValueKey('ai_usage_model_card_${bucket.key}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                    AiUsageFormat.modelName(bucket.provider, bucket.model),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TashilType.emphasized(
                        theme.textTheme, TashilTextRole.titleSmall)),
              ),
              TashilGap.hSm,
              Text(unpriced ? 'غير مسعّر' : AiUsageFormat.usd(bucket.costUsd),
                  style: TashilType.tabular(TashilType.emphasized(
                      theme.textTheme, TashilTextRole.titleMedium))),
            ],
          ),
          TashilGap.xs,
          TashilStatusTag(label: tag, tone: tone),
          TashilGap.xs,
          Text(
            '${AiUsageFormat.count(bucket.questions)} سؤال · ${AiUsageFormat.count(bucket.aiCalls)} استدعاء',
            style: TashilType.tabular(
                theme.textTheme.bodyMedium ?? const TextStyle()),
          ),
          TashilGap.xs,
          Wrap(
            spacing: TashilSpacing.lg,
            runSpacing: TashilSpacing.xs,
            children: [
              _Figure('إدخال', AiUsageFormat.count(bucket.inputTokens)),
              _Figure('إخراج', AiUsageFormat.count(bucket.outputTokens)),
            ],
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Recent questions
// ---------------------------------------------------------------------------

/// «سجل الأسئلة الأخيرة»: one row per question, paginated 15 / 25 / 50;
/// tapping a row opens «تفاصيل السؤال».
class AiUsageRecentTable extends StatefulWidget {
  const AiUsageRecentTable({
    super.key,
    required this.rows,
    required this.total,
    required this.nameOf,
    required this.compact,
    required this.filterSignature,
    this.emptyState,
    this.isLoading = false,
  });

  final List<AiUsageRecent> rows;

  /// Questions returned for the month before filtering.
  final int total;
  final AiUsageNameOf nameOf;
  final bool compact;

  /// Changes whenever a filter changes, which sends the table back to page 1.
  final String filterSignature;
  final Widget? emptyState;
  final bool isLoading;

  static const title = 'سجل الأسئلة الأخيرة';
  static const pageSizes = [15, 25, 50];

  @override
  State<AiUsageRecentTable> createState() => _AiUsageRecentTableState();
}

class _AiUsageRecentTableState extends State<AiUsageRecentTable> {
  _Sort _sort = const _Sort(0, false);
  int _pageSize = 15;
  int _page = 0;

  @override
  void didUpdateWidget(AiUsageRecentTable old) {
    super.didUpdateWidget(old);
    if (old.filterSignature != widget.filterSignature) _page = 0;
  }

  List<AiUsageRecent> get _sorted {
    final list = [...widget.rows];
    int key(AiUsageRecent a, AiUsageRecent b) => switch (_sort.column) {
          1 => widget.nameOf(a.tenantId).compareTo(widget.nameOf(b.tenantId)),
          3 => AiUsageFormat.modelName(a.provider, a.model)
              .compareTo(AiUsageFormat.modelName(b.provider, b.model)),
          4 => _cmpNum(a.aiCalls, b.aiCalls),
          5 => _cmpNum(a.inputTokens, b.inputTokens),
          6 => _cmpNum(a.outputTokens, b.outputTokens),
          7 => _cmpNum(a.durationMs, b.durationMs),
          8 => _cmpNum(a.costUsd, b.costUsd),
          9 => a.outcome.compareTo(b.outcome),
          _ => a.createdAt.compareTo(b.createdAt),
        };
    list.sort((a, b) => _sort.ascending ? key(a, b) : key(b, a));
    return list;
  }

  void _onSort(int i, bool asc) => setState(() {
        _sort = _Sort(i, asc);
        _page = 0;
      });

  void _open(AiUsageRecent r) =>
      showAiUsageQuestionDetails(context, r, widget.nameOf(r.tenantId));

  @override
  Widget build(BuildContext context) {
    final sorted = _sorted;
    final pages = (sorted.length / _pageSize).ceil().clamp(1, 1 << 20);
    final page = _page.clamp(0, pages - 1);
    final start = page * _pageSize;
    final visible = sorted.skip(start).take(_pageSize).toList();
    final end = start + visible.length;
    final countText = sorted.isEmpty
        ? 'لا توجد أسئلة ظاهرة'
        : 'ظاهر ${AiUsageFormat.ltr('${start + 1}–$end')} من ${AiUsageFormat.count(sorted.length)}'
            '${sorted.length == widget.total ? '' : ' (من أصل ${AiUsageFormat.count(widget.total)})'}';
    const subtitle = 'الوقت بتوقيت القاهرة · اضغط على سؤال لعرض تفاصيله';

    final toolbar = Wrap(
      spacing: TashilSpacing.md,
      runSpacing: TashilSpacing.sm,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(countText,
            key: const ValueKey('ai_usage_recent_count'),
            style: TashilType.tabular(
                Theme.of(context).textTheme.bodyMedium ?? const TextStyle())),
        TashilConnectedButtonGroup<int>(
          shape: TashilConnectedShape.pill,
          minSegmentWidth: 40,
          segments: [
            for (final s in AiUsageRecentTable.pageSizes)
              TashilSegment(
                  value: s, label: '$s', tooltip: '$s سؤال في الصفحة'),
          ],
          selected: _pageSize,
          onChanged: (s) => setState(() {
            _pageSize = s;
            _page = 0;
          }),
        ),
      ],
    );

    final pager = sorted.length <= _pageSize
        ? null
        : _Pager(
            page: page,
            pages: pages,
            onPrev: page == 0 ? null : () => setState(() => _page = page - 1),
            onNext: page >= pages - 1
                ? null
                : () => setState(() => _page = page + 1),
          );

    if (widget.compact) {
      return Column(
        key: const ValueKey('ai_usage_recent_table'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SectionTitle(AiUsageRecentTable.title,
              subtitle: subtitle, trailing: toolbar),
          TashilGap.md,
          if (sorted.isEmpty && widget.emptyState != null)
            TashilCard(child: widget.emptyState!)
          else
            for (final r in visible) ...[
              _RecentCard(
                  row: r,
                  company: widget.nameOf(r.tenantId),
                  onTap: () => _open(r)),
              TashilGap.sm,
            ],
          if (pager != null) pager,
        ],
      );
    }

    final muted = _muted(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TashilDataTable(
          key: const ValueKey('ai_usage_recent_table'),
          title: AiUsageRecentTable.title,
          subtitle: subtitle,
          trailing: toolbar,
          density: TashilTableDensity.report,
          semanticsLabel: AiUsageRecentTable.title,
          isLoading: widget.isLoading,
          emptyState: widget.emptyState,
          sortColumnIndex: _sort.column,
          sortAscending: _sort.ascending,
          columns: [
            // Content widths total 900dp, so with the 16dp cell padding all ten
            // columns fit the 1232dp admin content width without scrolling.
            // Sortable number columns include the 18dp sort-arrow gutter.
            TashilTableCells.column('الوقت (القاهرة)',
                alignment: MainAxisAlignment.center,
                width: 102,
                onSort: _onSort),
            TashilTableCells.column('الشركة والمستخدم',
                alignment: MainAxisAlignment.start,
                width: 116,
                onSort: _onSort),
            TashilTableCells.column('السؤال',
                alignment: MainAxisAlignment.start, width: 126, fill: true),
            TashilTableCells.column('النموذج',
                alignment: MainAxisAlignment.center,
                width: 88,
                onSort: _onSort),
            for (final (label, width) in const [
              ('الاستدعاءات', 92.0),
              ('رموز الإدخال', 68.0),
              ('رموز الإخراج', 68.0),
              ('المدة', 64.0),
              ('التكلفة', 76.0),
            ])
              TashilTableCells.column(label,
                  numeric: true,
                  alignment: MainAxisAlignment.end,
                  width: width,
                  onSort: _onSort),
            TashilTableCells.column('النتيجة',
                alignment: MainAxisAlignment.center,
                width: 100,
                onSort: _onSort),
          ],
          rows: [
            for (final r in visible)
              () {
                final (date, time) = AiUsageFormat.cairo(r.createdAt);
                final (oLabel, oTone, oIcon) = AiUsageFormat.outcome(r.outcome);
                final (pLabel, pTone) = (
                  AiUsageFormat.providerName(r.provider),
                  AiUsageFormat.providerTag(r.provider).$2
                );
                return DataRow(
                  key: ValueKey(
                      'ai_usage_recent_${r.reportId}_${r.createdAt.millisecondsSinceEpoch}'),
                  onSelectChanged: (_) => _open(r),
                  cells: [
                    TashilTableCells.text(
                      date,
                      maxLines: 1,
                      style: TashilType.tabular(
                          Theme.of(context).textTheme.bodyMedium ??
                              const TextStyle()),
                      below: Text(time,
                          style:
                              TashilType.tabular(muted ?? const TextStyle())),
                    ),
                    TashilTableCells.text(
                      widget.nameOf(r.tenantId),
                      align: TextAlign.start,
                      maxLines: 1,
                      below: Text(r.userId,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textDirection: TextDirection.ltr,
                          style: muted),
                    ),
                    TashilTableCells.text(
                      r.questionPreview.trim().isEmpty
                          ? '— (بدون نص مسجّل)'
                          : r.questionPreview.trim(),
                      align: TextAlign.start,
                      maxLines: 2,
                    ),
                    TashilTableCells.status(pLabel, tone: pTone),
                    TashilTableCells.number(AiUsageFormat.count(r.aiCalls),
                        align: TextAlign.end),
                    TashilTableCells.number(AiUsageFormat.count(r.inputTokens),
                        align: TextAlign.end),
                    TashilTableCells.number(AiUsageFormat.count(r.outputTokens),
                        align: TextAlign.end),
                    TashilTableCells.number(AiUsageFormat.seconds(r.durationMs),
                        align: TextAlign.end),
                    TashilTableCells.number(
                        AiUsageFormat.usd(r.costUsd, digits: 4),
                        align: TextAlign.end),
                    TashilTableCells.status(oLabel, tone: oTone, icon: oIcon),
                  ],
                );
              }(),
          ],
        ),
        if (pager != null) ...[TashilGap.sm, pager],
      ],
    );
  }
}

class _Pager extends StatelessWidget {
  const _Pager({
    required this.page,
    required this.pages,
    required this.onPrev,
    required this.onNext,
  });

  final int page;
  final int pages;
  final VoidCallback? onPrev;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        IconButton(
          key: const ValueKey('ai_usage_page_prev'),
          tooltip: 'الصفحة السابقة',
          icon: const Icon(Icons.chevron_right_rounded),
          onPressed: onPrev,
        ),
        TashilGap.hSm,
        Text(
          'الصفحة ${page + 1} من $pages',
          key: const ValueKey('ai_usage_page_label'),
          style: TashilType.tabular(
              Theme.of(context).textTheme.bodyMedium ?? const TextStyle()),
        ),
        TashilGap.hSm,
        IconButton(
          key: const ValueKey('ai_usage_page_next'),
          tooltip: 'الصفحة التالية',
          icon: const Icon(Icons.chevron_left_rounded),
          onPressed: onNext,
        ),
      ],
    );
  }
}

class _RecentCard extends StatelessWidget {
  const _RecentCard({
    required this.row,
    required this.company,
    required this.onTap,
  });

  final AiUsageRecent row;
  final String company;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (label, tone, icon) = AiUsageFormat.outcome(row.outcome);
    final (date, time) = AiUsageFormat.cairo(row.createdAt);
    final q = row.questionPreview.trim();
    return TashilCard(
      key: ValueKey('ai_usage_recent_card_${row.reportId}'),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              TashilStatusTag(label: label, tone: tone, icon: icon),
              const Spacer(),
              Text(AiUsageFormat.usd(row.costUsd, digits: 4),
                  style: TashilType.tabular(TashilType.emphasized(
                      theme.textTheme, TashilTextRole.titleSmall))),
            ],
          ),
          TashilGap.sm,
          Text(q.isEmpty ? '— (بدون نص مسجّل)' : q,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyLarge),
          TashilGap.xs,
          Text(
            '$company · ${AiUsageFormat.ltr(date)} ${AiUsageFormat.ltr(time)} · ${AiUsageFormat.providerName(row.provider)}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TashilType.tabular(_muted(context) ?? const TextStyle()),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Question details
// ---------------------------------------------------------------------------

/// Opens «تفاصيل السؤال» (a side sheet; a bottom sheet on phones).
Future<void> showAiUsageQuestionDetails(
    BuildContext context, AiUsageRecent row, String company) {
  return showTashilSideSheet<void>(
    context: context,
    title: 'تفاصيل السؤال',
    width: TashilSizes.paneFixedLarge,
    builder: (_) => AiUsageQuestionDetails(row: row, company: company),
  );
}

class AiUsageQuestionDetails extends StatelessWidget {
  const AiUsageQuestionDetails({
    super.key,
    required this.row,
    required this.company,
  });

  final AiUsageRecent row;
  final String company;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (oLabel, oTone, oIcon) = AiUsageFormat.outcome(row.outcome);
    final (date, time) = AiUsageFormat.cairo(row.createdAt);
    final q = row.questionPreview.trim();
    final tabular =
        TashilType.tabular(theme.textTheme.bodyMedium ?? const TextStyle());

    Widget field(String label, Widget value) => Padding(
          padding: const EdgeInsets.symmetric(vertical: TashilSpacing.sm),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 128,
                child: Text(label, style: _muted(context)),
              ),
              TashilGap.hMd,
              Expanded(child: value),
            ],
          ),
        );
    Widget ltrText(String v) => Align(
          alignment: AlignmentDirectional.centerStart,
          child: Text(v, textDirection: TextDirection.ltr, style: tabular),
        );

    return Column(
      key: const ValueKey('ai_usage_details'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        TashilCard.filled(
          child: SelectableText(
            q.isEmpty ? '— (بدون نص مسجّل)' : q,
            key: const ValueKey('ai_usage_details_question'),
            style: theme.textTheme.bodyLarge,
          ),
        ),
        TashilGap.lg,
        field(
            'النتيجة',
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TashilStatusTag(label: oLabel, tone: oTone, icon: oIcon),
            )),
        field('حالة التنفيذ', Text(AiUsageFormat.status(row.status))),
        field('الشركة', Text(company)),
        field('المستخدم', ltrText(row.userId.isEmpty ? '—' : row.userId)),
        field('الوقت (القاهرة)', ltrText('$date  $time')),
        field('الوقت (UTC)', ltrText(AiUsageFormat.utc(row.createdAt))),
        field(
            'المزوّد والنموذج',
            Text(
                '${AiUsageFormat.providerName(row.provider)} · ${AiUsageFormat.ltr(AiUsageFormat.modelName(row.provider, row.model))}')),
        field('الاستدعاءات',
            Text(AiUsageFormat.count(row.aiCalls), style: tabular)),
        field('رموز الإدخال',
            Text(AiUsageFormat.count(row.inputTokens), style: tabular)),
        field('رموز الإخراج',
            Text(AiUsageFormat.count(row.outputTokens), style: tabular)),
        field(
            'المدة',
            Text(
                '${AiUsageFormat.ltr(AiUsageFormat.count(row.durationMs))} مللي ثانية (${AiUsageFormat.seconds(row.durationMs)})',
                style: tabular)),
        field('التكلفة التقديرية',
            ltrText(AiUsageFormat.usd(row.costUsd, digits: 4))),
        field(
          'معرّف التقرير',
          row.reportId.isEmpty
              ? const Text('—')
              : Row(
                  children: [
                    Flexible(
                      child: SelectableText(row.reportId,
                          textDirection: TextDirection.ltr, style: tabular),
                    ),
                    IconButton(
                      key: const ValueKey('ai_usage_details_copy'),
                      tooltip: 'نسخ معرّف التقرير',
                      icon: const Icon(Icons.copy_rounded),
                      onPressed: () =>
                          Clipboard.setData(ClipboardData(text: row.reportId)),
                    ),
                  ],
                ),
        ),
      ],
    );
  }
}
