import 'package:flutter/material.dart';

import '../../widgets/m3_table_text.dart';
import '../../widgets/table_scroll_container.dart';
import '../tokens.dart';
import '../typography.dart';
import 'tashil_money_text.dart';
import 'tashil_states.dart';
import 'tashil_status_tag.dart';

enum TashilTableDensity { comfortable, compact }

/// Report table (guide C-24): a themed [DataTable] in an outlined 12dp
/// surface with horizontal scrolling. Use it for reports only; day-to-day
/// lists are cards or list tiles.
///
/// Rows are at least 48dp (36dp when [density] is compact, which the dense
/// analytics pages opt into). Pass [emptyState] to replace an empty table
/// with a real empty state, and [isLoading] to show a loading state, so a
/// page never shows a header over nothing. Both are opt-in: without them an
/// empty table renders its header row as before.
class TashilDataTable extends StatelessWidget {
  const TashilDataTable({
    super.key,
    required this.columns,
    required this.rows,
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
    this.rowMaxHeight,
  });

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

  /// Tallest a row may grow; null keeps the density's default. Rows with stacked
  /// content (a name with tags under it) raise it, other rows stay compact.
  final double? rowMaxHeight;

  /// Inset before the first and after the last column; null keeps the default.
  final double? horizontalMargin;

  static const double comfortableRowHeight = 48;
  static const double compactMinRowHeight = 36;
  static const double compactMaxRowHeight = 40;
  static const double compactHeadingHeight = 40;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final compact = density == TashilTableDensity.compact;

    final decoration = BoxDecoration(
      color: backgroundColor ?? cs.surface,
      borderRadius: TashilRadius.mediumBorder,
      border: Border.all(color: cs.outlineVariant),
    );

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
    } else {
      surface = TableScrollContainer(
        title: title,
        subtitle: subtitle,
        trailing: trailing,
        decoration: decoration,
        child: DataTable(
          columns: columns,
          rows: rows,
          sortColumnIndex: sortColumnIndex,
          sortAscending: sortAscending,
          showCheckboxColumn: showCheckboxColumn,
          dataRowMinHeight: compact ? compactMinRowHeight : null,
          dataRowMaxHeight: rowMaxHeight ?? (compact ? compactMaxRowHeight : null),
          headingRowHeight: compact ? compactHeadingHeight : null,
          columnSpacing: columnSpacing,
          horizontalMargin: horizontalMargin,
        ),
      );
    }
    if (semanticsLabel == null) return surface;
    return Semantics(
      label: semanticsLabel,
      container: true,
      explicitChildNodes: true,
      child: surface,
    );
  }
}

/// Builders for the cells and headings a [TashilDataTable] needs, so every
/// column agrees on alignment, digits and wrapping.
abstract final class TashilTableCells {
  /// A column heading. Numeric columns align with their figures.
  static DataColumn column(
    String label, {
    bool numeric = false,
    String? tooltip,
    void Function(int columnIndex, bool ascending)? onSort,
    MainAxisAlignment? alignment,
  }) =>
      DataColumn(
        label: M3TableText(label, maxLines: 2),
        numeric: numeric,
        tooltip: tooltip,
        onSort: onSort,
        headingRowAlignment: alignment ?? M3TableText.headingAlignment,
      );

  /// Plain text, wrapping to three lines with a tooltip when clipped.
  ///
  /// [maxWidth] caps the column so a long name wraps instead of widening the
  /// table; [below] adds content (usually status tags) under the text, and
  /// [semanticsIdentifier] exposes the cell to tests (as a button when [onTap]
  /// is set).
  static DataCell text(
    String value, {
    TextAlign align = TextAlign.center,
    TextStyle? style,
    VoidCallback? onTap,
    double? maxWidth,
    Widget? below,
    String? semanticsIdentifier,
  }) {
    final textWidget = M3TableText(value, textAlign: align, style: style);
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
  }) =>
      DataCell(
        Builder(
          builder: (context) => Text(
            value,
            maxLines: 1,
            softWrap: false,
            textAlign: align,
            style:
                TashilType.tabular(style ?? DefaultTextStyle.of(context).style),
          ),
        ),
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

  /// A status pill (display only).
  static DataCell status(
    String label, {
    TashilStatusTone tone = TashilStatusTone.neutral,
    IconData? icon,
  }) =>
      DataCell(
        Center(
          child: TashilStatusTag(
              label: label, tone: tone, icon: icon, dense: true),
        ),
      );
}
