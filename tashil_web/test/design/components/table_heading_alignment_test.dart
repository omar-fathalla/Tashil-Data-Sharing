import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/core/design/components/tashil_data_table.dart';
import 'package:tashil_web/core/widgets/table_scroll_container.dart';

import 'component_harness.dart';

/// Regression: inside [TableScrollContainer] a numeric heading was aligned to
/// the inline end (left in RTL) while Flutter's DataTable pins numeric cells
/// to the physical right, so in Arabic tables every figure sat under the
/// neighbouring column's heading. Heading and values must share one edge.
void main() {
  Rect rectOf(WidgetTester tester, String text) =>
      tester.getRect(find.text(text));

  Widget legacyTable() => SizedBox(
        width: 760,
        child: TashilDataTable(
          title: 'حسب الشركة',
          columns: const [
            DataColumn(label: Text('الشركة')),
            DataColumn(label: Text('الأسئلة'), numeric: true),
            DataColumn(label: Text('التكلفة'), numeric: true),
          ],
          rows: const [
            DataRow(cells: [
              DataCell(Text('شركة الأفق')),
              DataCell(Text('84')),
              DataCell(Text(r'$11.45')),
            ]),
          ],
        ),
      );

  for (final direction in TextDirection.values) {
    final rtl = direction == TextDirection.rtl;
    testWidgets('plain numeric DataColumn: heading over its cells ($direction)',
        (tester) async {
      await pumpComponent(tester, legacyTable(),
          width: 800, direction: direction);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      for (final (heading, value) in [('الأسئلة', '84'), ('التكلفة', r'$11.45')]) {
        final h = rectOf(tester, heading);
        final v = rectOf(tester, value);
        // Numbers are end-aligned: left edge in RTL, right edge in LTR.
        if (rtl) {
          expect(h.left, moreOrLessEquals(v.left, epsilon: 1.0),
              reason: '$heading vs $value');
        } else {
          expect(h.right, moreOrLessEquals(v.right, epsilon: 1.0),
              reason: '$heading vs $value');
        }
      }
      // The text column stays start-aligned.
      final h = rectOf(tester, 'الشركة');
      final v = rectOf(tester, 'شركة الأفق');
      if (rtl) {
        expect(h.right, moreOrLessEquals(v.right, epsilon: 1.0));
      } else {
        expect(h.left, moreOrLessEquals(v.left, epsilon: 1.0));
      }
    });
  }

  testWidgets(
      'report density: fixed widths, start / end / centre axes and a sortable '
      'numeric column all line up in RTL', (tester) async {
    await pumpComponent(
      tester,
      SizedBox(
        width: 900,
        child: TashilDataTable(
          density: TashilTableDensity.report,
          sortColumnIndex: 2,
          sortAscending: false,
          columns: [
            TashilTableCells.column('الشركة',
                alignment: MainAxisAlignment.start, width: 200, fill: true),
            TashilTableCells.column('الأسئلة',
                numeric: true, alignment: MainAxisAlignment.end, width: 96),
            TashilTableCells.column('التكلفة',
                numeric: true,
                alignment: MainAxisAlignment.end,
                width: 110,
                onSort: (_, __) {}),
            TashilTableCells.column('النتيجة',
                alignment: MainAxisAlignment.center, width: 120),
          ],
          rows: [
            DataRow(cells: [
              TashilTableCells.text('شركة الأفق', align: TextAlign.start),
              TashilTableCells.number('84', align: TextAlign.end),
              TashilTableCells.number(r'$11.45', align: TextAlign.end),
              TashilTableCells.text('ناجح'),
            ]),
          ],
          totalsRow: [
            TashilTableCells.text('الإجمالي', align: TextAlign.start, strong: true),
            TashilTableCells.number('142', align: TextAlign.end, strong: true),
            TashilTableCells.number(r'$18.42', align: TextAlign.end, strong: true),
            TashilTableCells.text('—'),
          ],
        ),
      ),
      width: 960,
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    final q = rectOf(tester, 'الأسئلة');
    expect(rectOf(tester, '84').left, moreOrLessEquals(q.left, epsilon: 1.0));
    expect(rectOf(tester, '142').left, moreOrLessEquals(q.left, epsilon: 1.0));

    // Sort arrow sits in a gutter at the end; the label and figures share
    // the edge just inside it.
    final c = rectOf(tester, 'التكلفة');
    expect(rectOf(tester, r'$11.45').left,
        moreOrLessEquals(c.left, epsilon: 1.0));
    expect(rectOf(tester, r'$18.42').left,
        moreOrLessEquals(c.left, epsilon: 1.0));

    final n = rectOf(tester, 'الشركة');
    expect(rectOf(tester, 'شركة الأفق').right,
        moreOrLessEquals(n.right, epsilon: 1.0));

    final s = rectOf(tester, 'النتيجة');
    expect(rectOf(tester, 'ناجح').center.dx,
        moreOrLessEquals(s.center.dx, epsilon: 1.0));

    // Fixed widths: 96dp of content + 16dp padding on both sides.
    final table = tester.widget<DataTable>(find.byType(DataTable));
    expect((table.columns[1].columnWidth! as FixedColumnWidth).value, 128);
    expect(table.dataRowMinHeight, TashilDataTable.reportRowHeight);
    expect(table.headingRowHeight, TashilDataTable.reportHeadingHeight);
    expect(table.headingRowColor, isNotNull);
    expect(table.horizontalMargin, TashilDataTable.reportCellPadding);
    expect(table.rows.last.color, isNotNull);
  });

  test('tableColumnAxis: numbers end, explicit axes win', () {
    expect(tableColumnAxis(const DataColumn(label: Text('a'))),
        TableColumnAxis.start);
    expect(tableColumnAxis(const DataColumn(label: Text('a'), numeric: true)),
        TableColumnAxis.end);
    expect(
        tableColumnAxis(const DataColumn(
            label: Text('a'),
            numeric: true,
            headingRowAlignment: MainAxisAlignment.center)),
        TableColumnAxis.center);
  });
}
