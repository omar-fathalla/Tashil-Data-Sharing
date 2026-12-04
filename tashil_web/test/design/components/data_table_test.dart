import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/core/design/components/tashil_data_table.dart';
import 'package:tashil_web/core/design/components/tashil_money_text.dart';
import 'package:tashil_web/core/design/components/tashil_status_tag.dart';
import 'package:tashil_web/core/design/tokens.dart';
import 'package:tashil_web/core/widgets/m3_data_table.dart';

import 'component_harness.dart';

DataRow _row(String name, double amount) => DataRow(cells: [
      TashilTableCells.text(name),
      TashilTableCells.money(amount),
      TashilTableCells.status('نشط', tone: TashilStatusTone.success),
    ]);

List<DataColumn> get _columns => [
      TashilTableCells.column('الصنف'),
      TashilTableCells.column('الإيراد', numeric: true),
      TashilTableCells.column('الحالة'),
    ];

void main() {
  group('TashilMoneyText', () {
    test('formats exact, compact and negative amounts', () {
      expect(TashilMoneyText.format(14500.5), '14,501 ج.م');
      expect(
          TashilMoneyText.format(14500.5, showDecimals: true), '14,500.50 ج.م');
      expect(TashilMoneyText.format(-250), '\u2066\u2212250 ج.م\u2069');
      expect(TashilMoneyText.format(2500000, display: TashilMoneyStyle.compact),
          contains('2.50'));
    });

    testWidgets('uses tabular figures and never wraps', (tester) async {
      await pumpComponent(
        tester,
        const SizedBox(width: 60, child: TashilMoneyText(1234567)),
      );
      final text = tester.widget<Text>(find.byType(Text));
      expect(text.maxLines, 1);
      expect(text.softWrap, isFalse);
      expect(text.style!.fontFeatures,
          contains(const FontFeature.tabularFigures()));
    });

    testWidgets('fromPiastres converts exactly', (tester) async {
      await pumpComponent(tester, TashilMoneyText.fromPiastres(1234550));
      expect(find.text('12,345.50 ج.م'), findsOneWidget);
    });

    testWidgets('negativeIsError tints only negatives', (tester) async {
      await pumpComponent(
        tester,
        const Column(children: [
          TashilMoneyText(-5, key: ValueKey('n'), negativeIsError: true),
          TashilMoneyText(5, key: ValueKey('p'), negativeIsError: true),
        ]),
      );
      final scheme =
          Theme.of(tester.element(find.byKey(const ValueKey('n')))).colorScheme;
      Color? colorOf(String k) => tester
          .widget<Text>(find.descendant(
              of: find.byKey(ValueKey(k)), matching: find.byType(Text)))
          .style!
          .color;
      expect(colorOf('n'), scheme.error);
      expect(colorOf('p'), isNot(scheme.error));
    });

    testWidgets('semantics label replaces the visual text', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpComponent(
        tester,
        const TashilMoneyText(1500, semanticsLabel: 'ألف وخمسمية جنيه'),
      );
      expect(find.bySemanticsLabel('ألف وخمسمية جنيه'), findsOneWidget);
      handle.dispose();
    });
  });

  group('TashilDataTable', () {
    testWidgets('renders headings and rows in an outlined 12dp surface',
        (tester) async {
      await pumpComponent(
        tester,
        TashilDataTable(
          title: 'مبيعات الشهر',
          columns: _columns,
          rows: [_row('زيت', 1200), _row('سكر', 800)],
        ),
        width: 900,
        height: 500,
      );
      expect(find.text('مبيعات الشهر'), findsOneWidget);
      expect(find.text('زيت'), findsOneWidget);
      expect(find.text('1,200 ج.م'), findsOneWidget);
      expect(find.byType(TashilStatusTag), findsNWidgets(2));
      final frame = tester
          .widgetList<DecoratedBox>(find.byType(DecoratedBox))
          .firstWhere((b) =>
              b.decoration is BoxDecoration &&
              (b.decoration as BoxDecoration).border != null &&
              (b.decoration as BoxDecoration).borderRadius != null);
      expect((frame.decoration as BoxDecoration).borderRadius,
          TashilRadius.mediumBorder);
      // The border sits above the rows and the rows are clipped to the
      // rounded corners, so heading and totals fills never cover the frame.
      expect(frame.position, DecorationPosition.foreground);
      final clip = tester.widget<ClipRRect>(find
          .descendant(of: find.byWidget(frame), matching: find.byType(ClipRRect))
          .first);
      expect(clip.borderRadius, TashilRadius.mediumBorder);
    });

    testWidgets('comfortable rows are at least 48dp, compact 36dp',
        (tester) async {
      Future<double> rowHeight(TashilTableDensity d) async {
        await pumpComponent(
          tester,
          TashilDataTable(
            density: d,
            columns: _columns,
            rows: [_row('زيت', 1)],
          ),
          width: 900,
          height: 500,
        );
        return tester.getSize(find.text('زيت')).height;
      }

      await rowHeight(TashilTableDensity.comfortable);
      final data = tester.widget<DataTable>(find.byType(DataTable));
      expect(data.dataRowMinHeight, isNull);
      await rowHeight(TashilTableDensity.compact);
      final compact = tester.widget<DataTable>(find.byType(DataTable));
      expect(compact.dataRowMinHeight, TashilDataTable.compactMinRowHeight);
      expect(compact.headingRowHeight, TashilDataTable.compactHeadingHeight);
    });

    testWidgets('empty state replaces the table only when provided',
        (tester) async {
      await pumpComponent(
        tester,
        TashilDataTable(columns: _columns, rows: const []),
        width: 900,
        height: 500,
      );
      expect(find.byType(DataTable), findsOneWidget);

      await pumpComponent(
        tester,
        TashilDataTable(
          columns: _columns,
          rows: const [],
          emptyState: const Text('مفيش مبيعات'),
        ),
        width: 900,
        height: 500,
      );
      expect(find.byType(DataTable), findsNothing);
      expect(find.text('مفيش مبيعات'), findsOneWidget);
    });

    testWidgets('loading replaces rows', (tester) async {
      await pumpComponent(
        tester,
        TashilDataTable(
          isLoading: true,
          columns: _columns,
          rows: [_row('زيت', 1)],
        ),
        width: 900,
        height: 500,
        disableAnimations: true,
      );
      expect(find.byType(DataTable), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });

    testWidgets('sorting calls back from a sortable heading', (tester) async {
      int? sorted;
      await pumpComponent(
        tester,
        TashilDataTable(
          sortColumnIndex: 1,
          columns: [
            TashilTableCells.column('الصنف'),
            TashilTableCells.column('الإيراد',
                numeric: true, onSort: (i, _) => sorted = i),
          ],
          rows: [
            DataRow(cells: [
              TashilTableCells.text('زيت'),
              TashilTableCells.number('3'),
            ]),
          ],
        ),
        width: 900,
        height: 500,
      );
      await tester.tap(find.text('الإيراد'));
      expect(sorted, 1);
    });

    testWidgets('number cells pin tabular figures', (tester) async {
      await pumpComponent(
        tester,
        TashilDataTable(
          columns: [TashilTableCells.column('الكمية')],
          rows: [
            DataRow(cells: [TashilTableCells.number('1,250')]),
          ],
        ),
        width: 400,
        height: 300,
      );
      final text = tester.widget<Text>(find.text('1,250'));
      expect(text.style!.fontFeatures,
          contains(const FontFeature.tabularFigures()));
      expect(text.softWrap, isFalse);
    });

    testWidgets('semantics label groups the table', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpComponent(
        tester,
        TashilDataTable(
          semanticsLabel: 'جدول المبيعات',
          columns: _columns,
          rows: [_row('زيت', 1)],
        ),
        width: 900,
        height: 500,
      );
      expect(find.bySemanticsLabel('جدول المبيعات'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('M3DataTable delegates with the same heights', (tester) async {
      await pumpComponent(
        tester,
        M3DataTable(compact: true, columns: _columns, rows: [_row('زيت', 1)]),
        width: 900,
        height: 500,
      );
      expect(find.byType(TashilDataTable), findsOneWidget);
      expect(tester.widget<DataTable>(find.byType(DataTable)).dataRowMinHeight,
          36.0);
    });
  });
}
