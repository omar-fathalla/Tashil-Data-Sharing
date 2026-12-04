// مقارنة المنافسين, Figma 52:2473: the chain + year row, the branch chips + «الفرع فقط» line, the
// two-row summary tiles, the fixed competitor grid with the ⋮ actions menu, and the uniform
// size-band ladder, on desktop (1280) and mobile (390).
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/core/data/app_cache.dart';
import 'package:tashil_web/core/design/components/tashil_card.dart';
import 'package:tashil_web/core/network/api_client.dart';
import 'package:tashil_web/features/competitor_comparison/domain/compare_panel_logic.dart';
import 'package:tashil_web/features/competitor_comparison/presentation/widgets/compare_grid_table.dart';
import 'package:tashil_web/features/navigation/presentation/app_shell.dart';

import 'support/compare_screen_harness.dart';
import 'support/compare_unit_index_fixture.dart';

Finder _key(String k) => find.byKey(ValueKey(k));

Rect _rect(WidgetTester tester, Finder f) => tester.getRect(f);

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _openMenu(WidgetTester tester, String barcode) => _tap(tester, _key('compare_peer_menu_$barcode'));

Future<FakeUnitIndexRepository> _openPanel(
  WidgetTester tester, {
  Size size = const Size(1280, 6000),
  FakeUnitIndexRepository? repo,
  ApiClient? api,
}) async {
  final r = repo ?? (FakeUnitIndexRepository()..detailBuild = (bc) => compareManyBrandsDetailJson(barcode: bc));
  await pumpCompareScreen(tester, repo: r, size: size, api: api);
  await _tap(tester, find.text('فيبا جل 4 كجم').first);
  expect(_key('compare_panel_111'), findsOneWidget);
  return r;
}

void main() {
  setUp(AppCache.clear);

  group('filters', () {
    testWidgets('desktop: «السلسلة» and «السنة» share one row, chain at the start, year at the end, equal columns',
        (tester) async {
      await pumpCompareScreen(tester);
      final chain = _rect(tester, _key('compare_filter_chain'));
      final year = _rect(tester, _key('compare_filter_year'));
      expect(chain.top, closeTo(year.top, 0.5), reason: 'one row');
      expect(chain.left, greaterThan(year.left), reason: 'RTL: the chain column is on the right');
      expect(chain.width, closeTo(year.width, 0.5), reason: 'flex 1 : 1');
      expect(chain.left - year.right, closeTo(16, 0.5), reason: '16dp gap');

      final order = [
        for (final k in [
          'compare_filter_chain',
          'compare_filter_branch',
          'compare_filter_month',
          'compare_filter_category',
          'compare_filter_search',
        ])
          _rect(tester, _key(k)).top,
      ];
      expect(order, orderedEquals([...order]..sort()), reason: 'السلسلة والسنة, الفرع, الشهر, التصنيف, الصنف');
      expect(_rect(tester, _key('compare_filter_branch')).top, greaterThan(chain.bottom));

      final segments = find.descendant(of: _key('compare_filter_year'), matching: find.byKey(const ValueKey('tashil_segment_2026')));
      expect(_rect(tester, segments).right, closeTo(year.right, 0.5), reason: 'segments sit at the column start');
    });

    testWidgets('mobile: chain and year stack', (tester) async {
      await pumpCompareScreen(tester, size: const Size(390, 6000));
      final chain = _rect(tester, _key('compare_filter_chain'));
      final year = _rect(tester, _key('compare_filter_year'));
      expect(year.top, greaterThanOrEqualTo(chain.bottom));
      expect(year.right, closeTo(chain.right, 0.5));
      expect(tester.takeException(), isNull);
    });

    testWidgets('KAM users have no chain filter: «السنة» takes the first row alone', (tester) async {
      await pumpCompareScreen(tester, api: compareKamClient());
      expect(_key('compare_filter_chain'), findsNothing);
      final year = _rect(tester, _key('compare_filter_year'));
      final card = _rect(tester, _key('compare_filters'));
      expect(year.width, closeTo(card.width - 32, 0.5), reason: 'full inner width');
      expect(year.top, lessThan(_rect(tester, _key('compare_filter_branch')).top));
    });

    testWidgets('desktop: branch chips and the price-scope toggle share a line, the helper sits below', (tester) async {
      await pumpCompareScreen(tester);
      expect(_key('compare_branch_only'), findsNothing, reason: 'the toggle belongs to a selected branch');
      await _tap(tester, find.byKey(const ValueKey('tashil_chip_fat_rehab_city')));
      final toggle = _rect(tester, _key('compare_branch_only'));
      final all = _rect(tester, find.descendant(of: _key('compare_filter_branch'), matching: find.byKey(const ValueKey('tashil_chip_\u0000all'))));
      final lastChip = _rect(tester, find.byKey(const ValueKey('tashil_chip_fat_smouha')));
      expect(toggle.center.dy, closeTo(all.center.dy, 4), reason: 'vertically centred with the chips');
      expect(toggle.right, lessThanOrEqualTo(lastChip.left), reason: 'toggle at the end (left in RTL)');
      final helper = _rect(tester, find.text('الصنف اللي منافسينه في الفرع أقل من 3 بيتقارن بسعر السلسلة'));
      expect(helper.top, greaterThanOrEqualTo(toggle.bottom - 1));
    });

    testWidgets('mobile: the toggle wraps under the chips', (tester) async {
      await pumpCompareScreen(tester, size: const Size(390, 6000));
      await _tap(tester, find.byKey(const ValueKey('tashil_chip_fat_rehab_city')));
      final toggle = _rect(tester, _key('compare_branch_only'));
      final chips = _rect(tester, _key('compare_branch_list'));
      expect(toggle.top, greaterThanOrEqualTo(chips.bottom));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a long branch list keeps the 152dp scroll box and the toggle stays on the first line', (tester) async {
      final repo = FakeUnitIndexRepository(
        build: (q) => compareReportJson(
          store: q.store ?? '',
          storeName: q.store == null || q.store!.isEmpty ? '' : 'فرع تجريبي 3',
          chainFallback: (q.store ?? '').isNotEmpty ? 1 : 0,
          stores: [
            for (var i = 0; i < 40; i++)
              {'id': 'b$i', 'name': 'فرع تجريبي $i', 'own_skus': 10, 'competitor_skus': 5 + i},
          ],
        ),
      );
      await pumpCompareScreen(tester, repo: repo);
      await _tap(tester, find.byKey(const ValueKey('tashil_chip_b3')));
      final box = _rect(tester, _key('compare_branch_list'));
      expect(box.height, lessThanOrEqualTo(152.5));
      final toggle = _rect(tester, _key('compare_branch_only'));
      expect(toggle.top, lessThan(box.top + 56), reason: 'pinned to the first line, not centred on the scroll box');
    });
  });

  group('summary tiles', () {
    List<Rect> tiles(WidgetTester tester) => [
          for (final e in find.descendant(of: _key('compare_summary_tiles'), matching: find.byType(TashilCard)).evaluate())
            tester.getRect(find.byElementPredicate((x) => x == e)),
        ];

    Map<double, List<Rect>> rowsOf(List<Rect> rects) {
      final rows = <double, List<Rect>>{};
      for (final r in rects) {
        rows.putIfAbsent(rows.keys.firstWhere((k) => (k - r.top).abs() < 1, orElse: () => r.top), () => []).add(r);
      }
      return rows;
    }

    testWidgets('desktop: two rows of five, every tile as tall as the tallest in its row', (tester) async {
      await _openPanel(tester);
      final rows = rowsOf(tiles(tester));
      expect(rows.values.map((r) => r.length), [5, 5]);
      for (final row in rows.values) {
        expect(row.map((r) => r.height.round()).toSet(), hasLength(1), reason: 'equal heights in a row');
        expect(row.first.height, greaterThanOrEqualTo(64));
        final sorted = [...row]..sort((a, b) => a.left.compareTo(b.left));
        for (var i = 1; i < sorted.length; i++) {
          expect(sorted[i].left - sorted[i - 1].right, closeTo(12, 0.5), reason: '12dp between tiles');
        }
      }
      final tops = rows.keys.toList()..sort();
      expect(tops[1] - (tops[0] + rows[tops[0]]!.first.height), closeTo(12, 0.5), reason: '12dp between rows');
    });

    testWidgets('medium width: 3 per row; mobile: 2 per row', (tester) async {
      await _openPanel(tester, size: const Size(760, 6000));
      expect(rowsOf(tiles(tester)).values.map((r) => r.length).first, 3);
    });

    testWidgets('mobile: 2 per row', (tester) async {
      await _openPanel(tester, size: const Size(390, 9000));
      final rows = rowsOf(tiles(tester));
      expect(rows.values.map((r) => r.length).toSet(), {2});
      expect(rows.length, 5);
    });
  });

  group('competitor grid', () {
    testWidgets('rows are at least 72dp, brand rows grey, and columns line up between brand and product rows',
        (tester) async {
      await _openPanel(tester);
      final brand = _rect(tester, _key('compare_brand_row_ريفولي'));
      final peer = _rect(tester, _key('compare_peer_row_r1'));
      expect(brand.height, greaterThanOrEqualTo(72));
      expect(peer.height, greaterThanOrEqualTo(72));
      expect(peer.height, lessThan(110), reason: 'no more stacked text buttons growing the rows');

      final scheme = Theme.of(tester.element(_key('compare_peer_table'))).colorScheme;
      Color? fill(Finder row) => tester
          .widgetList<DecoratedBox>(find.descendant(of: row, matching: find.byType(DecoratedBox)))
          .map((d) => (d.decoration as BoxDecoration).color)
          .firstWhere((c) => c != null, orElse: () => null);
      expect(fill(_key('compare_brand_row_ريفولي')), scheme.surfaceContainerHighest);
      expect(fill(_key('compare_peer_row_r1')), scheme.surface);

      // The size column is end-aligned in both rows, the name column start-aligned (no indent).
      final brandSize = tester.getTopLeft(find.descendant(of: _key('compare_brand_row_ريفولي'), matching: find.text('2 منتج'))).dx;
      final peerSize = tester.getTopLeft(find.descendant(of: _key('compare_peer_row_r1'), matching: find.text('1 لتر'))).dx;
      expect(brandSize, closeTo(peerSize, 0.5));
      expect(_rect(tester, _key('compare_brand_ريفولي')).right, closeTo(_rect(tester, _key('compare_peer_r1')).right, 0.5),
          reason: 'product names are not indented under their brand');
    });

    testWidgets('the actions column is a 48dp ⋮ button (more_vert_rounded), brand rows leave it empty', (tester) async {
      await _openPanel(tester);
      final menu = _key('compare_peer_menu_r1');
      expect(tester.getSize(menu), const Size(48, 48));
      expect(find.descendant(of: menu, matching: find.byIcon(Icons.more_vert_rounded)), findsOneWidget);
      expect(find.byIcon(Icons.more_vert_rounded), findsWidgets);
      final r2 = _rect(tester, _key('compare_peer_menu_r2'));
      expect(r2.center.dx, closeTo(_rect(tester, menu).center.dx, 0.5), reason: 'one aligned column');
      expect(
        find.descendant(of: _key('compare_brand_row_ريفولي'), matching: find.byType(IconButton)),
        findsNothing,
      );
      for (final inline in ['رسم', 'ثبّت', 'استبعد', 'إلغاء التثبيت', 'إلغاء الاستبعاد']) {
        expect(find.descendant(of: _key('compare_peer_table'), matching: find.text(inline)), findsNothing, reason: inline);
      }
    });

    testWidgets('the ⋮ menu: chart, pin, exclude (destructive, red), each with a rounded icon', (tester) async {
      await _openPanel(tester);
      await _openMenu(tester, 'r2');
      expect(find.text('إضافة للرسم'), findsOneWidget);
      expect(find.text('تثبيت'), findsOneWidget);
      expect(find.text('استبعاد'), findsOneWidget);
      expect(find.byIcon(Icons.show_chart_rounded), findsOneWidget);
      expect(find.byIcon(Icons.push_pin_rounded), findsOneWidget);
      expect(find.byIcon(Icons.block_rounded), findsOneWidget);
      final scheme = Theme.of(tester.element(_key('compare_peer_table'))).colorScheme;
      final exclude = tester.widget<MenuItemButton>(_key('compare_peer_exclude_r2'));
      expect(exclude.style!.foregroundColor!.resolve({}), scheme.error);
      expect(tester.widget<MenuItemButton>(_key('compare_peer_pin_r2')).style?.foregroundColor, isNull);
    });

    testWidgets('a pinned competitor offers «إلغاء التثبيت», an excluded one «إلغاء الاستبعاد» and no pin', (tester) async {
      final repo = FakeUnitIndexRepository()
        ..detailBuild = (bc) {
          final j = compareManyBrandsDetailJson(barcode: bc);
          for (final p in (j['detail']['candidates'] as List).cast<Map<String, dynamic>>()) {
            if (p['barcode'] == 'r1') p['pinned'] = true;
            if (p['barcode'] == 'r2') p['excluded'] = true;
          }
          return j;
        };
      await _openPanel(tester, repo: repo);
      await _openMenu(tester, 'r1');
      expect(find.text('إلغاء التثبيت'), findsOneWidget);
      expect(find.text('تثبيت'), findsNothing);
      await tester.tapAt(const Offset(2, 2));
      await tester.pumpAndSettle();
      await _openMenu(tester, 'r2');
      expect(find.text('إلغاء الاستبعاد'), findsOneWidget);
      expect(find.text('استبعاد'), findsNothing);
      expect(find.text('تثبيت'), findsNothing, reason: 'an excluded competitor cannot be pinned');
    });

    testWidgets('«في الرسم» badge and a check on the menu item follow the chart; the chart item toggles it', (tester) async {
      await _openPanel(tester);
      expect(_key('compare_peer_in_chart_r1'), findsOneWidget, reason: 'the leader is drawn by default');
      expect(find.descendant(of: _key('compare_peer_row_r1'), matching: find.text('في الرسم')), findsOneWidget);
      expect(_key('compare_peer_in_chart_r2'), findsNothing);

      await _openMenu(tester, 'r1');
      expect(find.text('إزالة من الرسم'), findsOneWidget);
      expect(find.descendant(of: _key('compare_peer_chart_r1'), matching: find.byIcon(Icons.check_rounded)), findsOneWidget);
      await tester.tap(_key('compare_peer_chart_r1'));
      await tester.pumpAndSettle();
      expect(_key('compare_peer_in_chart_r1'), findsNothing);

      await _openMenu(tester, 'r1');
      expect(find.text('إضافة للرسم'), findsOneWidget);
      expect(find.descendant(of: _key('compare_peer_chart_r1'), matching: find.byIcon(Icons.check_rounded)), findsNothing);
      await tester.tap(_key('compare_peer_chart_r1'));
      await tester.pumpAndSettle();
      expect(_key('compare_peer_in_chart_r1'), findsOneWidget);
    });

    testWidgets('a full chart disables «إضافة للرسم» and says why', (tester) async {
      await _openPanel(tester);
      await _tap(tester, _key('compare_brands_show_all'));
      for (final b in ['دوش', 'بريل', 'فيري', 'لوكس', 'ديتول']) {
        await _tap(tester, _key('compare_brand_$b'));
      }
      for (final bc in ['b1', 'd1', 'f1', 'l1']) {
        await _openMenu(tester, bc);
        await tester.tap(_key('compare_peer_chart_$bc'));
        await tester.pumpAndSettle();
      }
      await _openMenu(tester, 't1');
      expect(tester.widget<MenuItemButton>(_key('compare_peer_chart_t1')).onPressed, isNull);
      expect(find.text('الحد الأقصى $compareMaxChartLines منافسين في الرسم'), findsOneWidget);
      expect(tester.widget<MenuItemButton>(_key('compare_peer_pin_t1')).onPressed, isNotNull, reason: 'pin and exclude stay available');
    });

    testWidgets('while pin / exclude saves, a small spinner replaces ⋮; the confirm dialog still comes first', (tester) async {
      final repo = await _openPanel(tester);
      final gate = Completer<void>();
      repo.choiceGate = gate;
      await _openMenu(tester, 'r2');
      await tester.tap(_key('compare_peer_pin_r2'));
      await tester.pumpAndSettle();
      expect(repo.choices, isEmpty, reason: 'confirmation first');
      expect(find.textContaining('لكل اللي بيستخدموا الصفحة دي'), findsOneWidget);
      await tester.tap(_key('compare_peer_confirm'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(_key('compare_peer_busy_r2'), findsOneWidget);
      expect(_key('compare_peer_menu_r2'), findsNothing);
      expect(tester.getSize(_key('compare_peer_busy_r2')), const Size(48, 48), reason: 'same 48dp cell');
      expect(find.descendant(of: _key('compare_peer_busy_r2'), matching: find.byType(CircularProgressIndicator)), findsOneWidget);
      expect(tester.getSize(_key('compare_peer_busy_spinner')), const Size(20, 20));
      expect(_key('compare_peer_menu_r1'), findsOneWidget, reason: 'other rows keep their button');

      gate.complete();
      await tester.pumpAndSettle();
      expect(repo.choices.single.kind, 'pin');
      expect(_key('compare_peer_busy_r2'), findsNothing);
      expect(_key('compare_peer_menu_r2'), findsOneWidget);
    });

    testWidgets('status tags: pinned above counted, out-of-band alone, promo tags under the name', (tester) async {
      final repo = FakeUnitIndexRepository()
        ..detailBuild = (bc) {
          final j = compareManyBrandsDetailJson(barcode: bc);
          for (final p in (j['detail']['candidates'] as List).cast<Map<String, dynamic>>()) {
            if (p['barcode'] == 'r1') p['pinned'] = true;
          }
          (j['detail']['competitors'] as Map)['r1']['name'] = 'ريفولي جل 1 لتر شرنك';
          return j;
        };
      await _openPanel(tester, repo: repo);
      final row = _key('compare_peer_row_r1');
      final pinned = tester.getTopLeft(find.descendant(of: row, matching: find.text('مثبّت'))).dy;
      final counted = tester.getTopLeft(find.descendant(of: row, matching: find.text('في المقارنة'))).dy;
      expect(pinned, lessThan(counted));
      expect(
        tester.getTopLeft(find.descendant(of: row, matching: find.text('مثبّت'))).dx,
        closeTo(tester.getTopLeft(find.descendant(of: row, matching: find.text('في المقارنة'))).dx, 40),
        reason: 'stacked and centred in one cell',
      );
      final name = _rect(tester, find.descendant(of: row, matching: find.text('ريفولي جل 1 لتر شرنك')));
      final promo = _rect(tester, find.descendant(of: row, matching: find.text('شرنك')).last);
      expect(promo.top, greaterThanOrEqualTo(name.bottom));
      expect(find.text('مستنتج من الاسم'), findsOneWidget);
      expect(find.text('الحجم خارج النطاق'), findsOneWidget);
    });

    testWidgets('viewers get no action column: the name column takes the space', (tester) async {
      await _openPanel(tester);
      final ownerStatus = _rect(tester, find.descendant(of: _key('compare_peer_row_r1'), matching: find.text('في المقارنة'))).center.dx;
      expect(find.descendant(of: _key('compare_peer_table'), matching: find.text('إجراء')), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await pumpCompareScreen(
        tester,
        api: compareViewerClient(),
        size: const Size(1280, 6000),
        repo: FakeUnitIndexRepository()..detailBuild = (bc) => compareManyBrandsDetailJson(barcode: bc),
      );
      await _tap(tester, find.text('فيبا جل 4 كجم').first);
      expect(find.descendant(of: _key('compare_peer_table'), matching: find.text('إجراء')), findsNothing);
      expect(find.byIcon(Icons.more_vert_rounded), findsNothing);
      final viewerStatus = _rect(tester, find.descendant(of: _key('compare_peer_row_r1'), matching: find.text('في المقارنة'))).center.dx;
      expect(ownerStatus - viewerStatus, closeTo(48 + 12, 1), reason: 'the 48dp column and its 12dp gap go to the name column');
    });

    testWidgets('mobile: the grid keeps its columns and scrolls horizontally; ⋮ is reachable', (tester) async {
      await _openPanel(tester, size: const Size(390, 9000));
      final table = _key('compare_peer_table');
      final scrollable = tester.state<ScrollableState>(
        find.descendant(of: table, matching: find.byType(Scrollable)).first,
      );
      expect(scrollable.position.axis, Axis.horizontal);
      // 16 + 160 + 6 x 104 + 48 + 7 x 12 + 16 = 948 at the minimum widths, against a ~300dp viewport.
      expect(scrollable.position.maxScrollExtent, greaterThan(600));
      expect(_rect(tester, _key('compare_peer_row_r1')).width, closeTo(948, 0.5));
      await _openMenu(tester, 'r1');
      expect(find.text('إزالة من الرسم'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('size-band ladder', () {
    testWidgets('highlighted band row uses secondaryContainer; the six columns are laid out uniformly', (tester) async {
      await _openPanel(tester);
      final ladder = _key('compare_ladder_table');
      expect(find.descendant(of: ladder, matching: find.text('شريحة الحجم')), findsOneWidget);
      final scheme = Theme.of(tester.element(ladder)).colorScheme;
      final highlighted = find.ancestor(of: find.descendant(of: ladder, matching: find.textContaining('شريحة أدكو')), matching: find.byType(DecoratedBox));
      expect(
        tester.widgetList<DecoratedBox>(highlighted).any((d) => (d.decoration as BoxDecoration).color == scheme.secondaryContainer),
        isTrue,
      );
      final heads = [
        for (final h in ['المنافسين', 'الأرخص', 'المتوسط المرجّح', 'عروض', 'أدكو'])
          _rect(tester, find.descendant(of: ladder, matching: find.text(h))).left,
      ];
      final steps = [for (var i = 1; i < heads.length; i++) heads[i - 1] - heads[i]];
      for (final s in steps) {
        expect(s, closeTo(steps.first, 0.5), reason: 'five equal figure columns');
      }
    });
  });

  group('1280 window with the 240dp sidebar (real AppShell)', () {
    Future<FakeUnitIndexRepository> openInShell(WidgetTester tester, {Size size = const Size(1280, 900), ApiClient? api}) async {
      final r = FakeUnitIndexRepository()..detailBuild = (bc) => compareManyBrandsDetailJson(barcode: bc);
      await pumpCompareShell(tester, repo: r, size: size, api: api);
      await _tap(tester, find.text('فيبا جل 4 كجم').first);
      expect(_key('compare_panel_111'), findsOneWidget);
      return r;
    }

    double scrollExtent(WidgetTester tester, String key) => tester
        .state<ScrollableState>(find.descendant(of: _key(key), matching: find.byType(Scrollable)).first)
        .position
        .maxScrollExtent;

    testWidgets('the competitor grid fits the content width: no horizontal scroll, no overflow', (tester) async {
      await openInShell(tester);
      expect(_rect(tester, find.byType(AppShell)).width, 1280);
      final table = _rect(tester, _key('compare_peer_table'));
      expect(table.right, lessThanOrEqualTo(1280 - 240), reason: 'inside the content area, left of the sidebar');
      expect(scrollExtent(tester, 'compare_peer_table'), 0, reason: 'fits without horizontal scroll');
      final row = _rect(tester, _key('compare_peer_row_r1'));
      expect(row.width, closeTo(table.width, 1), reason: 'rows are exactly as wide as the card');
      expect(row.width, greaterThanOrEqualTo(948 - 0.5));
      expect(scrollExtent(tester, 'compare_ladder_table'), 0);
      expect(tester.takeException(), isNull, reason: 'no RenderFlex overflow');
    });

    testWidgets('data columns shrink together (104 to 128) and the action column stays 48', (tester) async {
      await openInShell(tester);
      final menu = _rect(tester, _key('compare_peer_menu_r1'));
      expect(menu.size, const Size(48, 48));
      final size = _rect(tester, find.descendant(of: _key('compare_peer_row_r1'), matching: find.text('1 لتر')));
      final sold = _rect(tester, find.descendant(of: _key('compare_peer_row_r1'), matching: find.text('50')));
      final step = size.left - sold.left;
      expect(step, inInclusiveRange(104 + 12 - 1, 128 + 12 + 1), reason: 'column width + 12 gap');
      final name = _rect(tester, find.descendant(of: _key('compare_peer_row_r1'), matching: find.text('ريفولي جل 1 لتر')));
      expect(name.width, greaterThan(0));
    });

    testWidgets('a viewer (no action column) fits too', (tester) async {
      await openInShell(tester, api: compareViewerClient());
      expect(scrollExtent(tester, 'compare_peer_table'), 0);
      expect(tester.takeException(), isNull);
    });

    testWidgets('below 1280 the grid keeps its minimum widths and scrolls', (tester) async {
      await openInShell(tester, size: const Size(1100, 900));
      expect(scrollExtent(tester, 'compare_peer_table'), greaterThan(0));
      expect(_rect(tester, _key('compare_peer_row_r1')).width, closeTo(948, 0.5));
      expect(tester.takeException(), isNull);
    });
  });

  group('CompareGridTable', () {
    Widget host(double width, {bool withAction = true}) => MaterialApp(
          locale: const Locale('ar'),
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: Align(
                alignment: Alignment.topCenter,
                child: SizedBox(
                  width: width,
                  child: CompareGridTable(
                    key: const ValueKey('grid'),
                    columns: [
                      const CompareGridColumn('الاسم', minWidth: 184),
                      for (var i = 0; i < 6; i++) CompareGridColumn('عمود $i', width: 128, align: AlignmentDirectional.centerEnd),
                      if (withAction) const CompareGridColumn('إجراء', width: 48, align: AlignmentDirectional.center, cellPadding: 0),
                    ],
                    rows: [
                      CompareGridRow(
                        rowKey: const ValueKey('row'),
                        cells: [
                          const SizedBox(key: ValueKey('c0'), width: 10, height: 10),
                          for (var i = 1; i < 7; i++) SizedBox(key: ValueKey('c$i'), width: 10, height: 10),
                          if (withAction) const SizedBox(key: ValueKey('c7'), width: 48, height: 48),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );

    testWidgets('wide: fixed 128 / 48 columns, 12dp gaps, the name column takes the rest, 40 / 72 row heights',
        (tester) async {
      tester.view.physicalSize = const Size(1400, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(host(1200));
      await tester.pumpAndSettle();
      expect(_rect(tester, _key('row')).height, 72);
      // Size of the header row: the table's first rows are the header, then ours.
      final grid = _rect(tester, _key('grid'));
      expect(_rect(tester, _key('row')).top - grid.top, closeTo(40, 1.5), reason: '40dp header');
      // End-aligned 10dp cells: left edge = column left + 8, columns 128 apart + 12 gap.
      final lefts = [for (var i = 1; i < 7; i++) _rect(tester, _key('c$i')).left];
      for (var i = 1; i < lefts.length; i++) {
        expect(lefts[i - 1] - lefts[i], closeTo(128 + 12, 0.5));
      }
      expect(_rect(tester, _key('c7')).width, 48);
      expect(_rect(tester, _key('c7')).right, closeTo(grid.left + 16 + 48, 1.5), reason: 'row inset 16 at the end');
      final scrollable = tester.state<ScrollableState>(find.byType(Scrollable).first);
      expect(scrollable.position.maxScrollExtent, 0, reason: 'fits: no scrolling');
    });

    testWidgets('narrow: keeps the grid and scrolls; without edit rights the 48dp column is gone', (tester) async {
      tester.view.physicalSize = const Size(700, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(host(600));
      await tester.pumpAndSettle();
      final scrollable = tester.state<ScrollableState>(find.byType(Scrollable).first);
      expect(scrollable.position.maxScrollExtent, closeTo(1116 - 600, 20), reason: 'scrolls by what does not fit');

      await tester.pumpWidget(host(1200, withAction: false));
      await tester.pumpAndSettle();
      expect(_key('c7'), findsNothing);
      expect(find.text('إجراء'), findsNothing);
    });
  });
}
