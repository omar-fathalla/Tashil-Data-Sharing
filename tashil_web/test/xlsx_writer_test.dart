import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/core/utils/xlsx_writer.dart';

import 'support/xlsx_reader.dart';

void main() {
  test('writes a valid stored zip with the Office parts and CRC-checked entries', () {
    final bytes = XlsxWriter.build(sheetName: 'الفروع', headers: ['أ', 'ب'], rows: [
      ['x', 1],
    ]);
    expect(bytes.take(4).toList(), [0x50, 0x4B, 0x03, 0x04]);
    final x = XlsxFile.parse(bytes);
    expect(x.entries.keys.toSet(), {
      '[Content_Types].xml',
      '_rels/.rels',
      'xl/workbook.xml',
      'xl/_rels/workbook.xml.rels',
      'xl/styles.xml',
      'xl/worksheets/sheet1.xml',
    });
    expect(x.text('xl/workbook.xml'), contains('name="الفروع"'));
    expect(x.rows, [
      ['أ', 'ب'],
      ['x', 1],
    ]);
  });

  test('numbers stay numbers, text never becomes a formula, markup and control characters are escaped', () {
    final x = XlsxFile.parse(XlsxWriter.build(sheetName: 's', headers: ['h'], rows: [
      [12.5],
      [-3],
      ['=SUM(A1)'],
      ['+1 & <b>"q"</b>'],
      ['bell\u0007here'],
      [null],
      [double.nan],
    ]));
    expect(x.rows.map((r) => r.isEmpty ? null : r.first).toList(),
        ['h', 12.5, -3, '=SUM(A1)', '+1 & <b>"q"</b>', 'bellhere', null, 'NaN']);
    expect(x.text('xl/worksheets/sheet1.xml'), isNot(contains('<f>')));
  });

  test('columns past Z get double letters; the header row is frozen and bold', () {
    final headers = [for (var i = 0; i < 30; i++) 'h$i'];
    final x = XlsxFile.parse(XlsxWriter.build(sheetName: 's', headers: headers, rows: [
      [for (var i = 0; i < 30; i++) i],
    ]));
    final sheet = x.text('xl/worksheets/sheet1.xml');
    expect(sheet, contains('r="Z1"'));
    expect(sheet, contains('r="AA1"'));
    expect(sheet, contains('r="AD2"'));
    expect(sheet, contains('state="frozen"'));
    expect(sheet, contains('s="1"'));
  });

  test('sheet names are cut to 31 characters and lose characters Excel rejects', () {
    expect(XlsxWriter.safeSheetName('a/b:c*d?e[f]g\\h'), 'a b c d e f g h');
    expect(XlsxWriter.safeSheetName('x' * 40), hasLength(31));
    expect(XlsxWriter.safeSheetName('   '), 'Sheet1');
  });

  test('crc32 matches the standard check value', () {
    expect(XlsxWriter.crc32('123456789'.codeUnits), 0xCBF43926);
  });
}
