import 'dart:convert';
import 'dart:typed_data';

/// Writes a one-sheet .xlsx (Office Open XML in a stored zip) with no dependency.
///
/// Numbers stay numbers, text is written as inline strings (so a cell that starts with `=` is
/// never a formula), the header row is bold and frozen, and the sheet reads right-to-left.
abstract final class XlsxWriter {
  static const mimeType = 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';

  /// Excel allows 31 characters and none of `[ ] : * ? / \`.
  static String safeSheetName(String name) {
    final cleaned = name.replaceAll(RegExp(r'[\[\]:*?/\\]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    if (cleaned.isEmpty) return 'Sheet1';
    return cleaned.length > 31 ? cleaned.substring(0, 31).trim() : cleaned;
  }

  static Uint8List build({
    required String sheetName,
    required List<String> headers,
    required List<List<Object?>> rows,
    bool rightToLeft = true,
  }) {
    final files = <String, String>{
      '[Content_Types].xml': _contentTypes,
      '_rels/.rels': _rootRels,
      'xl/workbook.xml': _workbook(safeSheetName(sheetName)),
      'xl/_rels/workbook.xml.rels': _workbookRels,
      'xl/styles.xml': _styles,
      'xl/worksheets/sheet1.xml': _sheet(headers, rows, rightToLeft),
    };
    return _zip({for (final e in files.entries) e.key: utf8.encode(e.value)});
  }

  // ---------------------------------------------------------------- parts

  static const _xmlHead = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n';

  static const _contentTypes = '$_xmlHead'
      '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
      '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
      '<Default Extension="xml" ContentType="application/xml"/>'
      '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
      '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
      '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
      '</Types>';

  static const _rootRels = '$_xmlHead'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
      '</Relationships>';

  static const _workbookRels = '$_xmlHead'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>'
      '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>'
      '</Relationships>';

  static String _workbook(String name) => '$_xmlHead'
      '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
      'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
      '<bookViews><workbookView/></bookViews>'
      '<sheets><sheet name="${_esc(name)}" sheetId="1" r:id="rId1"/></sheets>'
      '</workbook>';

  /// Style 0 = default, style 1 = bold header.
  static const _styles = '$_xmlHead'
      '<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
      '<fonts count="2"><font><sz val="11"/><name val="Calibri"/></font>'
      '<font><b/><sz val="11"/><name val="Calibri"/></font></fonts>'
      '<fills count="2"><fill><patternFill patternType="none"/></fill>'
      '<fill><patternFill patternType="gray125"/></fill></fills>'
      '<borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>'
      '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
      '<cellXfs count="2"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
      '<xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/></cellXfs>'
      '<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>'
      '</styleSheet>';

  static String _sheet(List<String> headers, List<List<Object?>> rows, bool rtl) {
    final b = StringBuffer(_xmlHead)
      ..write('<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">')
      ..write('<sheetViews><sheetView${rtl ? ' rightToLeft="1"' : ''} workbookViewId="0">')
      ..write('<pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/>')
      ..write('</sheetView></sheetViews>');
    if (headers.isNotEmpty) {
      b.write('<cols>');
      for (var i = 0; i < headers.length; i++) {
        b.write('<col min="${i + 1}" max="${i + 1}" width="${_width(headers[i], rows, i)}" customWidth="1"/>');
      }
      b.write('</cols>');
    }
    b.write('<sheetData>');
    _row(b, 1, headers, style: 1);
    for (var r = 0; r < rows.length; r++) {
      _row(b, r + 2, rows[r]);
    }
    b.write('</sheetData></worksheet>');
    return b.toString();
  }

  static int _width(String header, List<List<Object?>> rows, int col) {
    var longest = header.length;
    for (final row in rows.take(200)) {
      if (col < row.length) {
        final len = (row[col]?.toString() ?? '').length;
        if (len > longest) longest = len;
      }
    }
    return (longest + 3).clamp(8, 60);
  }

  static void _row(StringBuffer b, int index, List<Object?> cells, {int style = 0}) {
    b.write('<row r="$index">');
    for (var c = 0; c < cells.length; c++) {
      final ref = '${_column(c)}$index';
      final v = cells[c];
      final s = style == 0 ? '' : ' s="$style"';
      if (v == null) {
        continue;
      } else if (v is num && v.isFinite) {
        b.write('<c r="$ref"$s><v>$v</v></c>');
      } else {
        b.write('<c r="$ref"$s t="inlineStr"><is><t xml:space="preserve">${_esc(v.toString())}</t></is></c>');
      }
    }
    b.write('</row>');
  }

  /// 0 → A, 25 → Z, 26 → AA.
  static String _column(int index) {
    var n = index + 1;
    final out = StringBuffer();
    final letters = <int>[];
    while (n > 0) {
      final rem = (n - 1) % 26;
      letters.add(0x41 + rem);
      n = (n - 1) ~/ 26;
    }
    for (final l in letters.reversed) {
      out.writeCharCode(l);
    }
    return out.toString();
  }

  static String _esc(String s) => s
      .replaceAll(RegExp('[\u0000-\u0008\u000B\u000C\u000E-\u001F]'), '')
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');

  // ---------------------------------------------------------------- zip (stored, no compression)

  static final List<int> _crcTable = () {
    final t = List<int>.filled(256, 0);
    for (var n = 0; n < 256; n++) {
      var c = n;
      for (var k = 0; k < 8; k++) {
        c = (c & 1) != 0 ? (0xEDB88320 ^ (c >> 1)) : (c >> 1);
      }
      t[n] = c;
    }
    return t;
  }();

  static int crc32(List<int> data) {
    var c = 0xFFFFFFFF;
    for (final b in data) {
      c = _crcTable[(c ^ b) & 0xFF] ^ (c >> 8);
    }
    return (c ^ 0xFFFFFFFF) & 0xFFFFFFFF;
  }

  static Uint8List _zip(Map<String, List<int>> files) {
    final out = BytesBuilder();
    final central = BytesBuilder();
    var count = 0;
    void u16(BytesBuilder b, int v) => b.add([v & 0xFF, (v >> 8) & 0xFF]);
    void u32(BytesBuilder b, int v) => b.add([v & 0xFF, (v >> 8) & 0xFF, (v >> 16) & 0xFF, (v >> 24) & 0xFF]);

    // 1980-01-01 00:00:00 in DOS date/time.
    const dosTime = 0;
    const dosDate = (0 << 9) | (1 << 5) | 1;
    files.forEach((name, data) {
      final nameBytes = utf8.encode(name);
      final crc = crc32(data);
      final offset = out.length;
      u32(out, 0x04034b50);
      u16(out, 20);
      u16(out, 0x0800);
      u16(out, 0);
      u16(out, dosTime);
      u16(out, dosDate);
      u32(out, crc);
      u32(out, data.length);
      u32(out, data.length);
      u16(out, nameBytes.length);
      u16(out, 0);
      out
        ..add(nameBytes)
        ..add(data);

      u32(central, 0x02014b50);
      u16(central, 20);
      u16(central, 20);
      u16(central, 0x0800);
      u16(central, 0);
      u16(central, dosTime);
      u16(central, dosDate);
      u32(central, crc);
      u32(central, data.length);
      u32(central, data.length);
      u16(central, nameBytes.length);
      u16(central, 0);
      u16(central, 0);
      u16(central, 0);
      u16(central, 0);
      u32(central, 0);
      u32(central, offset);
      central.add(nameBytes);
      count++;
    });
    final centralOffset = out.length;
    final centralBytes = central.toBytes();
    out.add(centralBytes);
    u32(out, 0x06054b50);
    u16(out, 0);
    u16(out, 0);
    u16(out, count);
    u16(out, count);
    u32(out, centralBytes.length);
    u32(out, centralOffset);
    u16(out, 0);
    return out.toBytes();
  }
}
