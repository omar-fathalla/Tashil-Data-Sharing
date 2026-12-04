import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/core/data/app_cache.dart';
import 'package:tashil_web/core/network/api_client.dart';

import 'pricing_m3_support.dart' show ignoreGoogleFontLoadErrors, loadPricingFonts;
import 'support/compare_screen_harness.dart';
import 'support/compare_unit_index_fixture.dart';

/// Writes the مقارنة المنافسين screenshots (Figma 52:2473) when COMPARE_SHOT_DIR is set, with the
/// mocked fixture data and the real Cairo font. Skipped otherwise so the regular suite never
/// writes files.
void main() {
  final dir = Platform.environment['COMPARE_SHOT_DIR'];
  if (dir == null || dir.isEmpty) {
    test('shot capture skipped (no COMPARE_SHOT_DIR)', () {});
    return;
  }

  ignoreGoogleFontLoadErrors();
  setUpAll(() async {
    await loadPricingFonts();
    final icons = File('${Platform.environment['FLUTTER_ROOT'] ?? '/tmp/flutter'}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    await (FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())))).load();
  });
  setUp(AppCache.clear);

  const root = ValueKey('compare_shot_root');

  Future<void> shoot(WidgetTester tester, String name) async {
    await tester.runAsync(() async {
      final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(root));
      final ratio = tester.view.devicePixelRatio;
      final image = await boundary.toImage(pixelRatio: ratio);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final file = File('$dir/$name.png');
      file.parent.createSync(recursive: true);
      file.writeAsBytesSync(bytes!.buffer.asUint8List());
    });
  }

  Future<void> tapVisible(WidgetTester tester, Finder f) async {
    await Scrollable.ensureVisible(tester.element(f), alignment: 0.5);
    await tester.pumpAndSettle();
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  Future<void> reveal(WidgetTester tester, Finder f, {double alignment = 0.0}) async {
    await Scrollable.ensureVisible(tester.element(f), alignment: alignment);
    await tester.pumpAndSettle();
  }

  // 1280 shots are taken inside the real shell (240dp sidebar); 390 shows the bare screen.
  Future<void> pumpCompare(
    WidgetTester tester, {
    FakeUnitIndexRepository? repo,
    ApiClient? api,
    required Size size,
    required double pixelRatio,
    Key? rootKey,
  }) async {
    if (size.width > 1000) {
      await pumpCompareShell(tester, repo: repo, api: api, size: size, pixelRatio: pixelRatio, rootKey: rootKey);
    } else {
      await pumpCompareScreen(tester, repo: repo, api: api, size: size, pixelRatio: pixelRatio, rootKey: rootKey);
    }
  }

  Map<String, dynamic> detail(String barcode) {
    final j = compareManyBrandsDetailJson(barcode: barcode);
    final d = j['detail'] as Map<String, dynamic>;
    for (final p in (d['candidates'] as List).cast<Map<String, dynamic>>()) {
      if (p['barcode'] == 'b1') p['pinned'] = true;
      if (p['barcode'] == 'd1') p['excluded'] = true;
      if (p['barcode'] == 'd2') p['outlier'] = true;
    }
    (d['competitors'] as Map)['f1']['name'] = 'فيري سائل 1 لتر شرنك عرض';
    return j;
  }

  for (final (width, height, ratio) in [
    (1280.0, 900.0, 1.0),
    (390.0, 844.0, 2.0),
  ]) {
    testWidgets('compare shots at ${width.toInt()}', (tester) async {
      final repo = FakeUnitIndexRepository()..detailBuild = detail;
      await pumpCompare(tester, repo: repo, size: Size(width, height), pixelRatio: ratio, rootKey: root);
      final n = width > 1000 ? 0 : 20;
      String nn(int i) => (n + i).toString().padLeft(2, '0');
      final w = width.toInt();

      await shoot(tester, 'compare-${nn(1)}-top-$w');

      await tapVisible(tester, find.byKey(const ValueKey('tashil_chip_fat_rehab_city')));
      await reveal(tester, find.byKey(const ValueKey('compare_filters')));
      await shoot(tester, 'compare-${nn(2)}-filters-branch-selected-$w');

      await tapVisible(tester, find.byKey(const ValueKey('tashil_chip_\u0000all')).first);
      await tapVisible(tester, find.text('فيبا جل 4 كجم').first);
      await tester.pump(const Duration(seconds: 1));

      await reveal(tester, find.byKey(const ValueKey('compare_summary_tiles')), alignment: 0.1);
      await shoot(tester, 'compare-${nn(3)}-summary-tiles-$w');

      for (final b in ['دوش', 'بريل', 'فيري']) {
        await tapVisible(tester, find.descendant(of: find.byKey(ValueKey('compare_brand_$b')), matching: find.text(b)));
      }
      await reveal(tester, find.byKey(const ValueKey('compare_peer_table')), alignment: 0.0);
      await shoot(tester, 'compare-${nn(4)}-peer-table-$w');

      await tapVisible(tester, find.byKey(const ValueKey('compare_peer_menu_r1')));
      await shoot(tester, 'compare-${nn(5)}-peer-menu-open-$w');
      await tester.tap(find.byKey(const ValueKey('compare_peer_chart_r1')));
      await tester.pumpAndSettle();

      await tapVisible(tester, find.byKey(const ValueKey('compare_peer_menu_d1')));
      await shoot(tester, 'compare-${nn(6)}-peer-menu-excluded-$w');
      await tester.tapAt(const Offset(2, 2));
      await tester.pumpAndSettle();

      await reveal(tester, find.byKey(const ValueKey('compare_ladder_table')), alignment: 0.05);
      await shoot(tester, 'compare-${nn(7)}-size-ladder-$w');
    });

    testWidgets('compare edge-state shots at ${width.toInt()}', (tester) async {
      final n = width > 1000 ? 0 : 20;
      String nn(int i) => (n + i).toString().padLeft(2, '0');
      final w = width.toInt();
      final size = Size(width, height);

      await pumpCompare(tester, api: compareKamClient(), size: size, pixelRatio: ratio, rootKey: root);
      await reveal(tester, find.byKey(const ValueKey('compare_filters')));
      await shoot(tester, 'compare-${nn(8)}-kam-filters-year-alone-$w');

      await tester.pumpWidget(const SizedBox());
      final viewerRepo = FakeUnitIndexRepository()..detailBuild = detail;
      await pumpCompare(tester, api: compareViewerClient(), repo: viewerRepo, size: size, pixelRatio: ratio, rootKey: root);
      await tapVisible(tester, find.text('فيبا جل 4 كجم').first);
      await tester.pump(const Duration(seconds: 1));
      await reveal(tester, find.byKey(const ValueKey('compare_peer_table')));
      await shoot(tester, 'compare-${nn(9)}-viewer-no-action-column-$w');

      await tester.pumpWidget(const SizedBox());
      final repo = FakeUnitIndexRepository()..detailBuild = detail;
      await pumpCompare(tester, repo: repo, size: size, pixelRatio: ratio, rootKey: root);
      await tapVisible(tester, find.text('فيبا جل 4 كجم').first);
      await tester.pump(const Duration(seconds: 1));
      await tapVisible(tester, find.byKey(const ValueKey('compare_brands_show_all')));
      for (final b in ['دوش', 'بريل', 'فيري', 'لوكس', 'ديتول']) {
        await tapVisible(tester, find.descendant(of: find.byKey(ValueKey('compare_brand_$b')), matching: find.text(b)));
      }
      for (final bc in ['b1', 'd1', 'f1', 'l1']) {
        await tapVisible(tester, find.byKey(ValueKey('compare_peer_menu_$bc')));
        await tester.tap(find.byKey(ValueKey('compare_peer_chart_$bc')));
        await tester.pumpAndSettle();
      }
      await tapVisible(tester, find.byKey(const ValueKey('compare_peer_menu_t1')));
      await shoot(tester, 'compare-${nn(10)}-peer-menu-chart-full-$w');
      await tester.tapAt(const Offset(2, 2));
      await tester.pumpAndSettle();

      final gate = Completer<void>();
      repo.choiceGate = gate;
      await tapVisible(tester, find.byKey(const ValueKey('compare_peer_menu_t1')));
      await tester.tap(find.byKey(const ValueKey('compare_peer_pin_t1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('compare_peer_confirm')));
      await tester.pump(const Duration(milliseconds: 100));
      await Scrollable.ensureVisible(tester.element(find.byKey(const ValueKey('compare_peer_busy_t1'))), alignment: 0.5);
      await tester.pump(const Duration(milliseconds: 400));
      await shoot(tester, 'compare-${nn(11)}-peer-saving-spinner-$w');
      gate.complete();
      await tester.pumpAndSettle();
    });
  }
}
