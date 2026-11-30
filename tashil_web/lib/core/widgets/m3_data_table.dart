import 'package:flutter/material.dart';

import '../design/components/tashil_data_table.dart';

/// Shared M3 data table. Kept for existing callers; renders a
/// [TashilDataTable] with the same container, scrolling and row heights.
class M3DataTable extends StatelessWidget {
  const M3DataTable({
    super.key,
    required this.columns,
    required this.rows,
    this.title,
    this.subtitle,
    this.trailing,
    this.sortColumnIndex,
    this.sortAscending = true,
    this.showCheckboxColumn = false,
    this.compact = false,
  });

  final List<DataColumn> columns;
  final List<DataRow> rows;
  final String? title;
  final String? subtitle;
  final Widget? trailing;
  final int? sortColumnIndex;
  final bool sortAscending;
  final bool showCheckboxColumn;
  final bool compact;

  @override
  Widget build(BuildContext context) => TashilDataTable(
        columns: columns,
        rows: rows,
        title: title,
        subtitle: subtitle,
        trailing: trailing,
        sortColumnIndex: sortColumnIndex,
        sortAscending: sortAscending,
        showCheckboxColumn: showCheckboxColumn,
        density: compact
            ? TashilTableDensity.compact
            : TashilTableDensity.comfortable,
      );
}
