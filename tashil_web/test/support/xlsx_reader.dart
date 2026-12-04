import 'dart:convert';
import 'dart:typed_data';

import 'package:tashil_web/core/utils/xlsx_writer.dart';

/// Reads back what [XlsxWriter] wrote: the stored zip entries (CRC checked) and the cells of sheet 1.
class XlsxFile {
  XlsxFile._(this.entries);

  final Map<String, Uint8List> entries;

  String text(String name) => utf8.decode(entries[name]!);

  factory XlsxFile.parse(Uint8List bytes) {
    final data = ByteData.sublistView(bytes);
    int u16(int o) => data.getUint16(o, Endian.little);
    int u32(int o) => data.getUint32(o, Endian.little);

    var eocd = bytes.length - 22;
    while (eocd >= 0 && u32(eocd) != 0x06054b50) {
      eocd--;
    }
    if (eocd < 0) throw const FormatException('no end of central directory');
    final count = u16(eocd + 10);
    var p = u32(eocd + 16);
    final out = <String, Uint8List>{};
    for (var i = 0; i < count; i++) {
      if (u32(p) != 0x02014b50) throw const FormatException('bad central directory entry');
      final method = u16(p + 10);
      final crc = u32(p + 16);
      final size = u32(p + 24);
      final nameLen = u16(p + 28);
      final extraLen = u16(p + 30);
      final commentLen = u16(p + 32);
      final localOffset = u32(p + 42);
      final name = utf8.decode(bytes.sublist(p + 46, p + 46 + nameLen));
      if (method != 0) throw FormatException('$name is compressed');
      if (u32(localOffset) != 0x04034b50) throw const FormatException('bad local header');
      final start = localOffset + 30 + u16(localOffset + 26) + u16(localOffset + 28);
      final body = Uint8List.sublistView(bytes, start, start + size);
      if (XlsxWriter.crc32(body) != crc) throw FormatException('CRC mismatch in $name');
      out[name] = body;
      p += 46 + nameLen + extraLen + commentLen;
    }
    return XlsxFile._(out);
  }

  /// Rows of the first sheet; numbers come back as [num], text as [String].
  List<List<Object?>> get rows {
    final xml = text('xl/worksheets/sheet1.xml');
    final out = <List<Object?>>[];
    for (final row in RegExp(r'<row [^>]*>(.*?)</row>', dotAll: true).allMatches(xml)) {
      final cells = <Object?>[];
      for (final c in RegExp(r'<c ([^>]*?)(?:/>|>(.*?)</c>)', dotAll: true).allMatches(row.group(1)!)) {
        final attrs = c.group(1)!;
        final body = c.group(2) ?? '';
        if (attrs.contains('t="inlineStr"')) {
          final t = RegExp(r'<t[^>]*>(.*?)</t>', dotAll: true).firstMatch(body)!.group(1)!;
          cells.add(t.replaceAll('&lt;', '<').replaceAll('&gt;', '>').replaceAll('&quot;', '"').replaceAll('&amp;', '&'));
        } else {
          cells.add(num.parse(RegExp(r'<v>(.*?)</v>').firstMatch(body)!.group(1)!));
        }
      }
      out.add(cells);
    }
    return out;
  }
}
