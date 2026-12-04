import 'package:flutter/material.dart';

import '../../../../core/design/tokens.dart';
import '../../../../core/widgets/table_scroll_container.dart';

/// One column of a [CompareGridTable]: a fixed [width] or a flexible share of what is
/// left (never narrower than [minWidth]). Cells sit in [align] inside the column.
class CompareGridColumn {
  const CompareGridColumn(
    this.label, {
    this.width,
    this.flex = 1,
    this.minWidth = 0,
    this.align = AlignmentDirectional.centerStart,
    this.tooltip,
    this.cellPadding = TashilSpacing.sm,
  });

  final String label;
  final double? width;
  final int flex;
  final double minWidth;
  final AlignmentDirectional align;
  final String? tooltip;

  /// Horizontal padding inside the column (the column [width] includes it).
  final double cellPadding;

  bool get isFixed => width != null;

  double get minimum => width ?? minWidth;
}

/// One body row of a [CompareGridTable].
class CompareGridRow {
  const CompareGridRow({
    required this.cells,
    this.rowKey,
    this.color,
    this.onTap,
    this.minHeight = CompareGridTable.rowMinHeight,
  });

  final List<Widget> cells;
  final Key? rowKey;
  final Color? color;
  final VoidCallback? onTap;
  final double minHeight;
}

/// Report grid with a fixed, aligned column layout (Figma 52:2473 «compare_peer_table» and
/// the size-band ladder): a bordered 12dp surface, a 40dp `surfaceContainer` header, rows
/// that are at least 72dp with their content centred vertically, and a 1dp divider under
/// every row. Rows are 16dp inset with 12dp between columns. When the columns need more
/// than the available width the grid keeps its widths and scrolls horizontally.
class CompareGridTable extends StatelessWidget {
  const CompareGridTable({
    super.key,
    required this.columns,
    required this.rows,
    this.title,
    this.subtitle,
    this.semanticsLabel,
    this.emptyState,
    this.headerHeight = headerMinHeight,
  });

  static const double headerMinHeight = 40;
  static const double rowMinHeight = 72;
  static const double ladderRowMinHeight = 41;
  static const double rowInset = TashilSpacing.lg;
  static const double columnGap = TashilSpacing.md;

  final List<CompareGridColumn> columns;
  final List<CompareGridRow> rows;
  final String? title;
  final String? subtitle;
  final String? semanticsLabel;

  /// Shown instead of a header over nothing when there are no rows.
  final Widget? emptyState;
  final double headerHeight;

  /// Width the columns need before the grid has to scroll.
  double get minContentWidth =>
      2 * rowInset + columnGap * (columns.length - 1) + columns.fold<double>(0, (sum, c) => sum + c.minimum);

  Widget _rowLine(BuildContext context, List<Widget> cells, {required double minHeight, Color? color, VoidCallback? onTap, Key? key, bool header = false}) {
    final scheme = Theme.of(context).colorScheme;
    final line = Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        for (var i = 0; i < columns.length; i++) ...[
          if (i > 0) const SizedBox(width: columnGap),
          _slot(columns[i], cells[i]),
        ],
      ],
    );
    final body = DecoratedBox(
      decoration: BoxDecoration(
        color: color ?? scheme.surface,
        border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: minHeight),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: rowInset, vertical: header ? 0 : TashilSpacing.sm),
          child: line,
        ),
      ),
    );
    if (onTap == null) return KeyedSubtree(key: key, child: body);
    return KeyedSubtree(
      key: key,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(onTap: onTap, child: body),
      ),
    );
  }

  Widget _slot(CompareGridColumn c, Widget cell) {
    final padded = Padding(
      padding: EdgeInsets.symmetric(horizontal: c.cellPadding),
      child: Align(alignment: c.align, child: cell),
    );
    if (c.isFixed) return SizedBox(width: c.width, child: padded);
    return Expanded(flex: c.flex, child: padded);
  }

  Widget _header(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return _rowLine(
      context,
      [
        for (final c in columns)
          Builder(builder: (context) {
            final text = Text(
              c.label,
              maxLines: 2,
              softWrap: true,
              overflow: TextOverflow.ellipsis,
              textAlign: c.align == AlignmentDirectional.centerEnd
                  ? TextAlign.end
                  : (c.align == AlignmentDirectional.center ? TextAlign.center : TextAlign.start),
              style: theme.textTheme.labelLarge?.copyWith(color: scheme.onSurface),
            );
            return c.tooltip == null ? text : Tooltip(message: c.tooltip!, child: text);
          }),
      ],
      minHeight: headerHeight,
      color: scheme.surfaceContainer,
      header: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final grid = LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth.isFinite ? box.maxWidth : minContentWidth;
        final total = width < minContentWidth ? minContentWidth : width;
        return TableScrollContainer(
          showControls: false,
          showSwipeHint: false,
          child: SizedBox(
            width: total,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _header(context),
                for (final r in rows)
                  _rowLine(context, r.cells, minHeight: r.minHeight, color: r.color, onTap: r.onTap, key: r.rowKey),
              ],
            ),
          ),
        );
      },
    );
    final surface = DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: TashilRadius.mediumBorder,
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: ClipRRect(
        borderRadius: TashilRadius.mediumBorder,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (title != null)
              Padding(
                padding: TashilInsets.allLg,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title!, style: theme.textTheme.titleMedium),
                    if (subtitle != null) ...[
                      TashilGap.xs,
                      Text(subtitle!, style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
                    ],
                  ],
                ),
              ),
            if (rows.isEmpty && emptyState != null)
              Padding(padding: TashilInsets.allLg, child: emptyState)
            else
              grid,
          ],
        ),
      ),
    );
    if (semanticsLabel == null) return surface;
    return Semantics(label: semanticsLabel, container: true, explicitChildNodes: true, child: surface);
  }
}
