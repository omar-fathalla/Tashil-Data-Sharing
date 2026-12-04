import 'package:flutter/material.dart';

import '../../../../core/design/components/tashil_data_table.dart';
import '../../../../core/design/components/tashil_states.dart';
import '../../../../core/design/components/tashil_status_tag.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/testing/test_semantics.dart';
import '../../domain/unit_index_models.dart';
import '../screens/competitor_comparison_screen.dart';

/// Spacing shared by the Compare tables so each one fits the 1030dp content
/// width of a 1280dp window without a horizontal scrollbar.
const double compareTableColumnSpacing = 12;
const double compareTableMargin = 12;

/// Rows may grow to hold a name over its tags (or a three-line price).
const double compareRowMaxHeight = 76;

/// Longest a SKU name column grows before the name wraps.
const double compareNameMaxWidth = 230;

/// Columns of a category table, in order; [sortValue] backs the shared sort.
enum CompareColumn { name, size, units, unitPrice, refWavg, refMedian, indexValue, peers }

Comparable<Object> _sortValue(UnitIndexSku s, CompareColumn c) => switch (c) {
      CompareColumn.name => s.name,
      CompareColumn.size => s.qty,
      CompareColumn.units => s.units,
      CompareColumn.unitPrice => s.unitPrice ?? -1,
      CompareColumn.refWavg => s.refWavg ?? -1,
      CompareColumn.refMedian => s.refMedian ?? -1,
      CompareColumn.indexValue => s.index ?? -1,
      CompareColumn.peers => s.nPeers,
    } as Comparable<Object>;

/// Sorts [skus] by [column] (null keeps the server order: revenue, highest first).
List<UnitIndexSku> compareSortSkus(List<UnitIndexSku> skus, int? column, bool ascending) {
  if (column == null || column < 0 || column >= CompareColumn.values.length) return skus;
  final c = CompareColumn.values[column];
  final out = [...skus];
  out.sort((a, b) {
    final r = _sortValue(a, c).compareTo(_sortValue(b, c));
    if (r != 0) return ascending ? r : -r;
    return a.barcode.compareTo(b.barcode);
  });
  return out;
}

/// «المقارنة» tab: one table per category with every Adeco SKU sold in scope.
class CompareIndexTables extends StatelessWidget {
  const CompareIndexTables({
    super.key,
    required this.report,
    required this.isLoading,
    required this.hasFilters,
    required this.sortColumn,
    required this.sortAscending,
    required this.onSort,
    required this.onOpen,
    this.emptyAction,
  });

  final UnitIndexReport report;
  final bool isLoading;
  final bool hasFilters;
  final int? sortColumn;
  final bool sortAscending;
  final void Function(int column, bool ascending) onSort;
  final ValueChanged<UnitIndexSku> onOpen;
  final Widget? emptyAction;

  @override
  Widget build(BuildContext context) {
    if (isLoading && report.result.categories.isEmpty) {
      return _table(context, const UnitIndexCategory(category: ''), loading: true);
    }
    final cats = report.result.categories;
    if (cats.isEmpty) {
      return TashilDataTable(
        key: const ValueKey('compare_index_empty_table'),
        title: 'أصناف أدكو',
        density: TashilTableDensity.compact,
        columnSpacing: compareTableColumnSpacing,
        horizontalMargin: compareTableMargin,
      rowMaxHeight: compareRowMaxHeight,
        columns: _columns(),
        rows: const [],
        emptyState: TashilEmptyState(
          key: const ValueKey('compare_index_empty'),
          icon: Icons.balance_rounded,
          title: 'مفيش أصناف أدكو مباعة',
          message: hasFilters ? 'مفيش بيانات مطابقة للفلاتر الحالية' : 'مفيش مبيعات أدكو في الفترة دي',
          action: emptyAction,
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < cats.length; i++) ...[
          if (i > 0) TashilGap.xl,
          _table(context, cats[i]),
        ],
      ],
    );
  }

  List<DataColumn> _columns() {
    return [
      TashilTableCells.column('الصنف', onSort: onSort),
      TashilTableCells.column('الحجم', onSort: onSort),
      TashilTableCells.column('المباع', numeric: true, onSort: onSort, tooltip: 'الكمية المباعة'),
      TashilTableCells.column('سعر أدكو', numeric: true, onSort: onSort, tooltip: 'سعر الوحدة (كجم / لتر) عند أدكو'),
      TashilTableCells.column('المنافسين', numeric: true, onSort: onSort, tooltip: 'متوسط سعر الوحدة عند المنافسين مرجّح بالكمية'),
      TashilTableCells.column('الوسيط', numeric: true, onSort: onSort, tooltip: 'وسيط سعر الوحدة عند المنافسين'),
      TashilTableCells.column('المؤشر', numeric: true, onSort: onSort, tooltip: '100 = نفس متوسط المنافسين'),
      TashilTableCells.column('عددهم', numeric: true, onSort: onSort, tooltip: 'عدد المنافسين في المقارنة'),
    ];
  }

  Widget _table(BuildContext context, UnitIndexCategory c, {bool loading = false}) {
    final k = c.kpis;
    final position = comparePositionForIndex(k.index, report.rules.equalBand);
    final subtitle = loading
        ? 'جارٍ التحميل'
        : [
            'المؤشر ${compareIndexText(k.index)}',
            '${k.matched} من ${k.sold} صنف متقارن',
            if (c.leaderBrand.isNotEmpty) 'المنافس الأول: ${c.leaderBrand}',
          ].join(' · ');
    return TashilDataTable(
      key: ValueKey('compare_category_${c.category}'),
      title: loading ? 'أصناف أدكو' : c.category,
      subtitle: subtitle,
      semanticsLabel: 'جدول مقارنة أسعار ${c.category}',
      isLoading: loading,
      sortColumnIndex: sortColumn,
      sortAscending: sortAscending,
      trailing: loading || k.index == null
          ? null
          : TashilStatusTag(label: comparePositionLabel(position), tone: comparePositionTone(position)),
      density: TashilTableDensity.compact,
      columnSpacing: compareTableColumnSpacing,
      horizontalMargin: compareTableMargin,
      rowMaxHeight: compareRowMaxHeight,
      columns: _columns(),
      rows: [for (final s in compareSortSkus(c.skus, sortColumn, sortAscending)) _row(s)],
    );
  }

  DataRow _row(UnitIndexSku s) {
    final name = s.name.isEmpty ? s.barcode : s.name;
    final tags = <Widget>[
      if (s.chainFallback)
        const TashilStatusTag(label: 'سعر السلسلة', tone: TashilStatusTone.info, dense: true)
      else if (s.lowCoverage && s.unitPrice != null)
        const TashilStatusTag(label: 'تغطية قليلة', tone: TashilStatusTone.warning, dense: true),
    ];
    return DataRow(
      key: ValueKey('compare_sku_${s.barcode}'),
      cells: [
        TashilTableCells.text(
          name,
          maxWidth: compareNameMaxWidth,
          onTap: () => onOpen(s),
          semanticsIdentifier: TestIds.compareSku(s.barcode),
          below: tags.isEmpty
              ? null
              : Wrap(
                  spacing: TashilSpacing.xs,
                  runSpacing: TashilSpacing.xs,
                  alignment: WrapAlignment.center,
                  children: tags,
                ),
        ),
        TashilTableCells.text(s.size.isEmpty ? compareNoValue : s.size),
        TashilTableCells.number(compareQtyText(s.units)),
        TashilTableCells.number(compareUnitPriceText(s.unitPrice, s.unit)),
        TashilTableCells.number(compareUnitPriceText(s.refWavg, s.unit)),
        TashilTableCells.number(compareUnitPriceText(s.refMedian, s.unit)),
        s.matched
            ? TashilTableCells.status(compareIndexText(s.index), tone: comparePositionTone(s.position))
            : TashilTableCells.status(compareStatusLabel(s.status),
                tone: s.status == 'bundle' ? TashilStatusTone.neutral : TashilStatusTone.warning),
        TashilTableCells.number('${s.nPeers}'),
      ],
    );
  }
}
