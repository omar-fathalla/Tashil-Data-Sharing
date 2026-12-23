import 'package:flutter/material.dart';

import '../../widgets/m3_table_text.dart';
import '../../widgets/table_scroll_container.dart';
import '../tokens.dart';
import '../typography.dart';
import 'tashil_money_text.dart';
import 'tashil_states.dart';
import 'tashil_status_tag.dart';

/// Row rhythm of a [TashilDataTable].
enum TashilTableDensity {
  /// 48dp rows (the default).
  comfortable,

  /// 36-40dp rows for dense analytics pages.
  compact,

  /// Report grid: 56dp rows, a 48dp heading row on its own background and
  /// 16dp of padding on both sides of every cell. Pair it with fixed column
  /// widths ([TashilTableCells.column] `width`) so headings sit over their
  /// values.
  report,
}

/// Report table (guide C-24): a themed [DataTable] in an outlined 12dp
/// surface with horizontal scrolling. Use it for reports only; day-to-day
/// lists are cards or list tiles.
///
/// Rows are at least 48dp (36dp when [density] is compact, which the dense
/// analytics pages opt into). Pass [emptyState] to replace an empty table
/// with a real empty state, and [isLoading] to show a loading state, so a
/// page never shows a header over nothing. Both are opt-in: without them an
/// empty table renders its header row as before.
///
/// [totalsRow] adds a highlighted last row (for «الإجمالي»); it is not part
/// of [rows], so sorting the rows never moves it.
class TashilDataTable extends StatelessWidget {
  const TashilDataTable({
    super.key,
    required this.columns,
    required this.rows,
    this.tableKey,
    this.scrollKey,
    this.controller,
    this.columnFlex,
    this.showSwipeHint = true,
    this.pinnedStart,
    this.pinnedEnd,
    this.title,
    this.subtitle,
    this.trailing,
    this.sortColumnIndex,
    this.sortAscending = true,
    this.showCheckboxColumn = false,
    this.density = TashilTableDensity.comfortable,
    this.isLoading = false,
    this.emptyState,
    this.semanticsLabel,
    this.backgroundColor,
    this.columnSpacing,
    this.horizontalMargin,
    this.rowMinHeight,
    this.rowMaxHeight,
    this.headingRowHeight,
    this.headingRowColor,
    this.headingTextStyle,
    this.dataTextStyle,
    this.showBorder = true,
    this.totalsRow,
  });

  final Key? tableKey;
  final Key? scrollKey;
  final ScrollController? controller;
  final List<double>? columnFlex;
  final bool showSwipeHint;
  final Widget? pinnedStart;
  final Widget? pinnedEnd;
  final List<DataColumn> columns;
  final List<DataRow> rows;
  final String? title;
  final String? subtitle;
  final Widget? trailing;
  final int? sortColumnIndex;
  final bool sortAscending;
  final bool showCheckboxColumn;
  final TashilTableDensity density;
  final bool isLoading;
  final Widget? emptyState;
  final String? semanticsLabel;
  final Color? backgroundColor;

  /// Gap between columns; null keeps the Material default. Dense tables that
  /// must fit a 1030dp content width pass a smaller one.
  final double? columnSpacing;

  /// Shortest a row may be; null keeps the density's default.
  final double? rowMinHeight;

  /// Tallest a row may grow; null keeps the density's default. Rows with stacked
  /// content (a name with tags under it) raise it, other rows stay compact.
  final double? rowMaxHeight;

  final double? horizontalMargin;
  final double? headingRowHeight;
  final WidgetStateProperty<Color?>? headingRowColor;
  final TextStyle? headingTextStyle;
  final TextStyle? dataTextStyle;
  final bool showBorder;

  /// Cells of a highlighted totals row drawn after [rows].
  final List<DataCell>? totalsRow;

  static const double comfortableRowHeight = 48;
  static const double compactMinRowHeight = 36;
  static const double compactMaxRowHeight = 40;
  static const double compactHeadingHeight = 40;

  /// [TashilTableDensity.report] metrics.
  static const double reportRowHeight = 56;
  static const double reportHeadingHeight = 48;
  static const double reportCellPadding = TashilSpacing.lg;

  static const LocalKey totalsRowKey = ValueKey('tashil_table_totals_row');

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final compact = density == TashilTableDensity.compact;
    final report = density == TashilTableDensity.report;

    final decoration = BoxDecoration(
      color: backgroundColor ?? cs.surface,
      borderRadius: TashilRadius.mediumBorder,
      border: Border.all(color: cs.outlineVariant),
    );
    final hasHeader = title != null || subtitle != null || trailing != null;

    final Widget? replacement = isLoading
        ? const TashilLoadingState()
        : (rows.isEmpty ? emptyState : null);

    final Widget surface;
    if (replacement != null) {
      surface = DecoratedBox(
        decoration: decoration,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (title != null)
              Padding(
                padding: const EdgeInsets.all(TashilSpacing.lg),
                child: Text(title!,
                    style: Theme.of(context).textTheme.titleMedium),
              ),
            Padding(
              padding: const EdgeInsets.all(TashilSpacing.lg),
              child: replacement,
            ),
          ],
        ),
      );
    } else if (showBorder) {
      // Clipped so the heading and totals fills follow the rounded corners;
      // the border is painted on top so those fills cannot cover it.
      surface = DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: TashilRadius.mediumBorder,
          border: Border.all(color: cs.outlineVariant),
        ),
        child: ClipRRect(
          borderRadius: TashilRadius.mediumBorder,
          child: _scrollContainer(context, hasHeader, report, compact),
        ),
      );
    } else {
      surface = _scrollContainer(context, hasHeader, report, compact);
    }
    if (semanticsLabel == null) return surface;
    return Semantics(
      label: semanticsLabel,
      container: true,
      explicitChildNodes: true,
      child: surface,
    );
  }

  Widget _scrollContainer(
      BuildContext context, bool hasHeader, bool report, bool compact) {
    final cs = Theme.of(context).colorScheme;
    return TableScrollContainer(
        key: scrollKey,
        controller: controller,
        columnFlex: columnFlex,
        showSwipeHint: showSwipeHint,
        pinnedStart: pinnedStart,
        pinnedEnd: pinnedEnd,
        title: title,
        subtitle: subtitle,
        trailing: trailing,
        decoration: showBorder
            ? BoxDecoration(color: backgroundColor ?? cs.surface)
            : null,
        headerPadding: hasHeader
            ? const EdgeInsetsDirectional.fromSTEB(TashilSpacing.lg,
                TashilSpacing.lg, TashilSpacing.lg, TashilSpacing.md)
            : const EdgeInsetsDirectional.all(TashilSpacing.sm),
        child: DataTable(
          key: tableKey,
          columns: columns,
          rows: [
            ...rows,
            if (totalsRow != null)
              DataRow(
                key: totalsRowKey,
                color: WidgetStatePropertyAll(cs.secondaryContainer),
                cells: totalsRow!,
              ),
          ],
          sortColumnIndex: sortColumnIndex,
          sortAscending: sortAscending,
          showCheckboxColumn: showCheckboxColumn,
          dataRowMinHeight: rowMinHeight ??
              (report
                  ? reportRowHeight
                  : (compact ? compactMinRowHeight : null)),
          dataRowMaxHeight: rowMaxHeight ??
              (report
                  ? reportRowHeight
                  : (compact ? compactMaxRowHeight : null)),
          headingRowHeight: headingRowHeight ??
              (report
                  ? reportHeadingHeight
                  : (compact ? compactHeadingHeight : null)),
          headingRowColor: headingRowColor ??
              (report ? WidgetStatePropertyAll(cs.surfaceContainerHigh) : null),
          headingTextStyle: headingTextStyle ??
              (report
                  ? TashilType.emphasized(
                          Theme.of(context).textTheme, TashilTextRole.titleSmall)
                      .copyWith(color: cs.onSurface)
                  : null),
          dataTextStyle: dataTextStyle,
          columnSpacing:
              columnSpacing ?? (report ? reportCellPadding * 2 : null),
          horizontalMargin:
              horizontalMargin ?? (report ? reportCellPadding : null),
        ),
      );
  }
}

/// Builders for the cells and headings a [TashilDataTable] needs, so every
/// column agrees on alignment, digits and wrapping.
abstract final class TashilTableCells {
  /// A column heading. Numeric columns align with their figures.
  ///
  /// [width] fixes the column's content width (the cell padding is added on
  /// top); with [fill] the column is at least [width] and takes the table's
  /// spare width. [alignment] is where the heading and its cells line up:
  /// `start` for text, `end` for numbers, `center` for statuses.
  static DataColumn column(
    String label, {
    bool numeric = false,
    String? tooltip,
    void Function(int columnIndex, bool ascending)? onSort,
    MainAxisAlignment? alignment,
    double? width,
    bool fill = false,
    double cellPadding = TashilDataTable.reportCellPadding * 2,
  }) {
    final axis = alignment ?? M3TableText.headingAlignment;
    final TableColumnWidth? columnWidth = width == null
        ? null
        : fill
            ? MaxColumnWidth(
                FixedColumnWidth(width + cellPadding), const FlexColumnWidth())
            : FixedColumnWidth(width + cellPadding);
    Widget heading = M3TableText(
      label,
      maxLines: 2,
      textAlign: switch (axis) {
        MainAxisAlignment.start => TextAlign.start,
        MainAxisAlignment.end => TextAlign.end,
        _ => TextAlign.center,
      },
    );
    if (width != null) {
      // The heading row lays labels out unbounded; cap it to the column so a
      // long label wraps instead of overflowing.
      final arrow = onSort == null
          ? 0.0
          : axis == MainAxisAlignment.center
              ? kTableSortArrowGutter * 2
              : kTableSortArrowGutter;
      heading = ConstrainedBox(
        constraints: BoxConstraints(
            maxWidth: (width - arrow).clamp(0.0, double.infinity)),
        child: heading,
      );
    }
    return DataColumn(
      label: heading,
      numeric: numeric,
      tooltip: tooltip,
      onSort: onSort,
      headingRowAlignment: axis,
      columnWidth: columnWidth,
    );
  }

  /// Plain text, wrapping to three lines with a tooltip when clipped.
  ///
  /// [maxWidth] caps the column so a long name wraps instead of widening the
  /// table; [below] adds content (usually status tags) under the text, and
  /// [semanticsIdentifier] exposes the cell to tests (as a button when [onTap]
  /// is set). [strong] sets the text in the heaviest allowed weight (totals).
  /// [textDirection] sets Latin values (e-mails, timestamps, IPs) left to
  /// right without moving them out of the column's alignment.
  static DataCell text(
    String value, {
    TextAlign align = TextAlign.center,
    TextStyle? style,
    TextDirection? textDirection,
    VoidCallback? onTap,
    double? maxWidth,
    Widget? below,
    String? semanticsIdentifier,
    int maxLines = 3,
    bool strong = false,
  }) {
    Widget textWidget = Builder(
      builder: (context) => M3TableText(
        value,
        textAlign: align,
        maxLines: maxLines,
        style: strong
            ? (style ?? DefaultTextStyle.of(context).style)
                .copyWith(fontWeight: TashilType.maxWeight)
            : style,
      ),
    );
    if (textDirection != null) {
      textWidget = Directionality(textDirection: textDirection, child: textWidget);
    }
    Widget child = below == null
        ? textWidget
        : Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: switch (align) {
              TextAlign.center => CrossAxisAlignment.center,
              TextAlign.end || TextAlign.right => CrossAxisAlignment.end,
              _ => CrossAxisAlignment.start,
            },
            children: [textWidget, const SizedBox(height: TashilSpacing.xs), below],
          );
    if (maxWidth != null) {
      child = ConstrainedBox(constraints: BoxConstraints(maxWidth: maxWidth), child: child);
    }
    if (semanticsIdentifier != null) {
      child = Semantics(identifier: semanticsIdentifier, button: onTap != null, child: child);
    }
    return DataCell(child, onTap: onTap);
  }

  /// A count or measure with equal-width digits that never wraps.
  static DataCell number(
    String value, {
    TextAlign align = TextAlign.center,
    TextStyle? style,
    bool strong = false,
    VoidCallback? onTap,
    Key? key,
  }) =>
      DataCell(
        Builder(
          builder: (context) {
            final base = TashilType.tabular(
                style ?? DefaultTextStyle.of(context).style);
            return Text(
              value,
              key: key,
              maxLines: 1,
              softWrap: false,
              textAlign: align,
              style: strong
                  ? base.copyWith(fontWeight: TashilType.maxWeight)
                  : base,
            );
          },
        ),
        onTap: onTap,
      );

  /// An EGP amount; [negativeIsError] tints losses.
  static DataCell money(
    double amount, {
    TashilMoneyStyle display = TashilMoneyStyle.exact,
    bool showDecimals = false,
    bool negativeIsError = false,
    TextAlign align = TextAlign.center,
  }) =>
      DataCell(
        Center(
          child: TashilMoneyText(
            amount,
            display: display,
            showDecimals: showDecimals,
            negativeIsError: negativeIsError,
            textAlign: align,
          ),
        ),
      );

  /// A status pill (display only). In a fixed-width column that is too narrow
  /// the pill scales down rather than overflowing.
  static DataCell status(
    String label, {
    TashilStatusTone tone = TashilStatusTone.neutral,
    IconData? icon,
    VoidCallback? onTap,
  }) =>
      DataCell(
        Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: TashilStatusTag(
                label: label, tone: tone, icon: icon, dense: true),
          ),
        ),
        onTap: onTap,
      );
}
