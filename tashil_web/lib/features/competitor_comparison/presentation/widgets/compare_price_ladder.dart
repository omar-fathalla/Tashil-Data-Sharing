import 'package:flutter/material.dart';

import '../../../../core/design/components/tashil_data_table.dart';
import '../../../../core/design/components/tashil_states.dart';
import '../../../../core/design/components/tashil_status_tag.dart';
import '../../../../core/design/tokens.dart';
import '../../domain/unit_index_models.dart';
import 'compare_index_tables.dart';

/// «سلّم الأسعار» tab: per category, Adeco's SKUs and the best-selling competitors
/// ordered by price per kg / L (cheapest first). A bigger single pack that costs
/// more per unit than a smaller pack of the same line is flagged «سعر معكوس».
class ComparePriceLadder extends StatelessWidget {
  const ComparePriceLadder({super.key, required this.report, required this.isLoading, this.emptyAction});

  final UnitIndexReport report;
  final bool isLoading;
  final Widget? emptyAction;

  @override
  Widget build(BuildContext context) {
    final cats = report.result.categories.where((c) => c.ladder.isNotEmpty).toList();
    if (isLoading && cats.isEmpty) return _table(const UnitIndexCategory(category: ''), loading: true);
    if (cats.isEmpty) {
      return TashilDataTable(
        key: const ValueKey('compare_ladder_empty_table'),
        title: 'سلّم الأسعار',
        density: TashilTableDensity.compact,
        columns: _columns(),
        rows: const [],
        emptyState: TashilEmptyState(
          key: const ValueKey('compare_ladder_empty'),
          icon: Icons.stacked_bar_chart_rounded,
          title: 'مفيش سلّم أسعار',
          message: 'مفيش أصناف بسعر كجم أو لتر في الفترة دي',
          action: emptyAction,
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < cats.length; i++) ...[
          if (i > 0) TashilGap.xl,
          _table(cats[i]),
        ],
      ],
    );
  }

  List<DataColumn> _columns() => [
        TashilTableCells.column('الماركة'),
        TashilTableCells.column('الصنف'),
        TashilTableCells.column('الحجم'),
        TashilTableCells.column('سعر الوحدة', numeric: true, tooltip: 'ج.م لكل كجم أو لتر'),
      ];

  Widget _table(UnitIndexCategory c, {bool loading = false}) {
    final own = c.ladder.where((r) => r.isOwn).length;
    final inversions = c.ladder.where((r) => r.inverted).length;
    final subtitle = loading
        ? 'جارٍ التحميل'
        : [
            '$own صنف أدكو',
            '${c.ladder.length - own} منافس',
            'من الأرخص للأغلى',
            if (inversions > 0) '$inversions سعر معكوس',
          ].join(' · ');
    return TashilDataTable(
      key: ValueKey('compare_ladder_${c.category}'),
      title: loading ? 'سلّم الأسعار' : 'سلّم أسعار ${c.category}',
      subtitle: subtitle,
      semanticsLabel: 'سلّم أسعار ${c.category}',
      isLoading: loading,
      density: TashilTableDensity.compact,
      columnSpacing: compareTableColumnSpacing,
      horizontalMargin: compareTableMargin,
      rowMaxHeight: compareRowMaxHeight,
      columns: _columns(),
      rows: [for (final r in c.ladder) _row(r)],
    );
  }

  DataRow _row(UnitIndexLadderRow r) {
    final tags = <Widget>[
      if (r.isOwn) const TashilStatusTag(label: 'أدكو', tone: TashilStatusTone.info, dense: true),
      if (r.inverted) const TashilStatusTag(label: 'سعر معكوس', tone: TashilStatusTone.warning, dense: true),
    ];
    return DataRow(
      key: ValueKey('compare_ladder_row_${r.barcode}'),
      cells: [
        TashilTableCells.text(r.line.isEmpty ? compareNoValue : r.line, maxWidth: 140),
        TashilTableCells.text(
          r.name.isEmpty ? r.barcode : r.name,
          maxWidth: compareNameMaxWidth,
          below: tags.isEmpty
              ? null
              : Wrap(spacing: TashilSpacing.xs, runSpacing: TashilSpacing.xs, alignment: WrapAlignment.center, children: tags),
        ),
        TashilTableCells.text(r.size.isEmpty ? compareNoValue : r.size, maxWidth: 120),
        TashilTableCells.number(compareUnitPriceText(r.unitPrice, r.unit)),
      ],
    );
  }
}
