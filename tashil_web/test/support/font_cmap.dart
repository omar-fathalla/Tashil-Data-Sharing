import 'dart:typed_data';

/// Code points that have a glyph in a TrueType font's `cmap` (formats 4 and 12).
Set<int> cmapCodepoints(Uint8List bytes) {
  final bd = ByteData.sublistView(bytes);
  final numTables = bd.getUint16(4);
  var cmapOffset = -1;
  for (var i = 0; i < numTables; i++) {
    final rec = 12 + i * 16;
    final tag = String.fromCharCodes(bytes.sublist(rec, rec + 4));
    if (tag == 'cmap') {
      cmapOffset = bd.getUint32(rec + 8);
      break;
    }
  }
  if (cmapOffset < 0) {
    throw StateError('no cmap table');
  }
  final numSub = bd.getUint16(cmapOffset + 2);
  final cps = <int>{};
  for (var i = 0; i < numSub; i++) {
    final rec = cmapOffset + 4 + i * 8;
    final sub = cmapOffset + bd.getUint32(rec + 4);
    final format = bd.getUint16(sub);
    if (format == 4) {
      final segCount = bd.getUint16(sub + 6) ~/ 2;
      final endBase = sub + 14;
      final startBase = endBase + 2 * segCount + 2;
      final deltaBase = startBase + 2 * segCount;
      final rangeBase = deltaBase + 2 * segCount;
      for (var s = 0; s < segCount; s++) {
        final start = bd.getUint16(startBase + 2 * s);
        final end = bd.getUint16(endBase + 2 * s);
        final idDelta = bd.getInt16(deltaBase + 2 * s);
        final idRangeOffset = bd.getUint16(rangeBase + 2 * s);
        for (var cp = start; cp <= end; cp++) {
          int glyph;
          if (idRangeOffset == 0) {
            glyph = (cp + idDelta) & 0xFFFF;
          } else {
            final offset = rangeBase + 2 * s + idRangeOffset + 2 * (cp - start);
            final id = bd.getUint16(offset);
            glyph = id == 0 ? 0 : (id + idDelta) & 0xFFFF;
          }
          if (glyph != 0) cps.add(cp);
        }
      }
    } else if (format == 12) {
      final nGroups = bd.getUint32(sub + 12);
      var g = sub + 16;
      for (var i = 0; i < nGroups; i++) {
        final start = bd.getUint32(g);
        final end = bd.getUint32(g + 4);
        final startGlyph = bd.getUint32(g + 8);
        g += 12;
        for (var cp = start; cp <= end; cp++) {
          if (startGlyph + (cp - start) != 0) cps.add(cp);
        }
      }
    }
  }
  return cps;
}

/// `OS/2.usWeightClass` of a TrueType font.
int usWeightClass(Uint8List bytes) {
  final bd = ByteData.sublistView(bytes);
  final numTables = bd.getUint16(4);
  for (var i = 0; i < numTables; i++) {
    final rec = 12 + i * 16;
    if (String.fromCharCodes(bytes.sublist(rec, rec + 4)) == 'OS/2') {
      return bd.getUint16(bd.getUint32(rec + 8) + 4);
    }
  }
  throw StateError('no OS/2 table');
}
