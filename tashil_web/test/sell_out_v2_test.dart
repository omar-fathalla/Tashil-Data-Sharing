// Sell-Out M3 follow-up (v2): leftovers from the live review of v113.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/core/widgets/m3_toolbar_button.dart';
import 'package:tashil_web/core/network/api_client.dart';
import 'package:tashil_web/core/theme/app_theme.dart';
import 'package:tashil_web/core/widgets/archive_actions_group.dart';
import 'package:tashil_web/core/design/components/tashil_card.dart';
import 'package:tashil_web/core/design/components/tashil_data_table.dart';
import 'package:tashil_web/core/design/components/tashil_status_tag.dart';
import 'package:tashil_web/core/design/tokens.dart';
import 'package:tashil_web/core/widgets/m3_table_text.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:tashil_web/features/sell_out_analytics/presentation/screens/sell_out_explorer_screen.dart';

import 'support/real_fonts.dart';

const _tabs = [
  'بيانات المبيعات',
  'أداء الفروع',
  'المستهدفات',
  'الملفات المرفوعة'
];

Future<void> _pump(WidgetTester tester, {double width = 1440}) async {
  tester.view.physicalSize = Size(width, 4000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.light(),
    home: Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(body: SellOutExplorerScreen(apiClient: ApiClient())),
    ),
  ));
  await tester.pumpAndSettle();
}

Future<void> _openTab(WidgetTester tester, int i) async {
  final f = find.textContaining(RegExp('^${_tabs[i]}'));
  await tester.tap(f.first);
  await tester.pumpAndSettle();
}

ColorScheme _cs(WidgetTester t) =>
    Theme.of(t.element(find.byType(SellOutExplorerScreen))).colorScheme;

BoxDecoration _deco(WidgetTester t, String key) =>
    (t.widget<Container>(find.byKey(ValueKey(key))).decoration
        as BoxDecoration);

Finder _keyPrefix(String p) => find.byWidgetPredicate((w) =>
    w.key is ValueKey<String> &&
    (w.key as ValueKey<String>).value.startsWith(p));

const _screenSrc =
    'lib/features/sell_out_analytics/presentation/screens/sell_out_explorer_screen.dart';

void main() {
  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    await loadRealCairoFont();
  });

  testWidgets('1. archive actions: Arabic, full-round (F1), 18dp icons',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: ArchiveActionsGroup(
                onEdit: () {}, onDownload: () {}, onDelete: () {}))));
    for (final l in ['تعديل', 'تحميل', 'حذف']) {
      expect(find.text(l), findsOneWidget);
    }
    for (final l in ['Edit', 'Download', 'Delete']) {
      expect(find.text(l), findsNothing);
    }
    final clip = tester.widget<ClipRRect>(find.descendant(
        of: find.byType(ArchiveActionsGroup),
        matching: find.byType(ClipRRect)));
    expect(clip.borderRadius, M3ToolbarButton.radius);
    for (final i in tester.widgetList<Icon>(find.descendant(
        of: find.byType(ArchiveActionsGroup), matching: find.byType(Icon)))) {
      expect(i.size, 18.0);
    }
  });

  testWidgets('1. uploaded-files actions are on screen at 1280 (no scroll)',
      (tester) async {
    // 1280dp window minus the 250dp desktop sidebar.
    const w = 1280.0 - 250.0;
    await _pump(tester, width: w);
    await _openTab(tester, 3);
    final groups = find.byType(ArchiveActionsGroup);
    expect(groups, findsWidgets);
    for (final e in groups.evaluate()) {
      final r = tester.getRect(find.byWidget(e.widget));
      expect(r.left, greaterThanOrEqualTo(0.0), reason: '$r');
      expect(r.right, lessThanOrEqualTo(w), reason: '$r');
    }
    // The pinned column lines up with the table rows.
    final table =
        tester.getRect(find.byKey(const ValueKey('uploaded_files_table')));
    final n = groups.evaluate().length;
    // Rows are 72dp so the upload date/time (and last import) can wrap.
    expect(table.height, closeTo(48.0 + 72.0 * n, 1.0));
    var i = 0;
    for (final e in groups.evaluate()) {
      final c = tester.getRect(find.byWidget(e.widget)).center.dy;
      expect(c, closeTo(table.top + 48.0 + 72.0 * i + 36.0, 1.5));
      i++;
    }
  });

  testWidgets('2. growth strip + new-branch chip use neutral roles',
      (tester) async {
    await _pump(tester);
    await _openTab(tester, 1);
    final badges = _keyPrefix('insight_badge_');
    expect(badges, findsWidgets);
    for (final e in badges.evaluate()) {
      final card = find.descendant(
          of: find.byWidget(e.widget), matching: find.byType(TashilCard));
      expect(card, findsOneWidget);
      final variant = tester.widget<TashilCard>(card).variant;
      expect(
          [TashilCardVariant.outlined, TashilCardVariant.filled],
          contains(variant));
    }
    final newBranchTags = tester.widgetList<TashilStatusTag>(find.descendant(
        of: find.byKey(const ValueKey('branch_growth_matrix_section')),
        matching: find.byType(TashilStatusTag)));
    for (final t in newBranchTags.where((t) => t.label == 'فرع جديد')) {
      expect(t.tone, TashilStatusTone.neutral);
    }
    final src = File(_screenSrc).readAsStringSync();
    expect(src.contains('withOpacity('), isFalse);
  });

  testWidgets('3/9. Targets tab: Arabic only, proper empty state',
      (tester) async {
    await _pump(tester);
    await _openTab(tester, 2);
    for (final s in const [
      'Variance',
      'Overall Achievement',
      'Actual Sell-Out',
      'Sell-Out Target',
      'Above target',
      'Below target',
      'Near target',
      'Actual Units',
      'Target Units',
    ]) {
      expect(find.textContaining(s), findsNothing, reason: s);
    }
    expect(find.text('فوق المستهدف'), findsNothing);
    expect(find.text('أقل من المستهدف'), findsNothing);
    expect(find.textContaining('لا توجد مستهدفات بعد'), findsWidgets);
  });

  testWidgets('4. text KPI values: top SKU is one line + tooltip, equal card heights',
      (tester) async {
    await _pump(tester, width: 1280);
    await _openTab(tester, 1);
    final values = _keyPrefix('kpi_value_');
    expect(values, findsWidgets);
    for (final e in values.evaluate()) {
      final t = e.widget as Text;
      final isTopSku =
          t.key == const ValueKey('kpi_value_Top SKU');
      // The top item name is one line (ellipsis). The top store stays on the
      // shared 2-line value role; its short name still paints as one line.
      expect(t.maxLines, isTopSku ? 1 : 2);
      expect(t.overflow, TextOverflow.ellipsis);
      final tip =
          find.ancestor(of: find.byWidget(t), matching: find.byType(Tooltip));
      expect(tip, findsWidgets);
      expect(tester.widget<Tooltip>(tip.first).message, t.data);
      if (isTopSku) {
        // One line box, not the wrapped two-line height (~56).
        expect(tester.getSize(find.byWidget(t)).height, lessThan(40));
        expect(t.softWrap, isFalse);
      }
    }
    final hs = _keyPrefix('kpi_card_')
        .evaluate()
        .map((e) => tester.getSize(find.byWidget(e.widget)).height)
        .toSet();
    expect(hs.length, 1, reason: '$hs');
    expect(find.text('تصدير'), findsOneWidget);
    expect(find.text('تصدير CSV'), findsNothing);
    expect(find.byTooltip('تصدير بصيغة CSV'), findsOneWidget,
        reason: 'the CSV format is in the tooltip, the label stays Arabic');
    expect(find.text('Sell-Out'), findsNothing,
        reason: 'the page header has no English subtitle');
    expect(find.text('مبيعات السلاسل'), findsWidgets);
    expect(find.byKey(const ValueKey('perf_search_field')), findsOneWidget);
    expect(find.text('ابحث بالفرع أو المنطقة أو الصنف'), findsWidgets);
  });

  testWidgets('5. Targets year = سنة البيانات, perf filter bar is a TashilCard',
      (tester) async {
    await _pump(tester);
    await _openTab(tester, 1);
    final perf = find.byKey(const ValueKey('perf_filter_bar'));
    expect(tester.widget(perf), isA<TashilCard>());
    expect(tester.widget<TashilCard>(perf).padding,
        const EdgeInsets.all(TashilSpacing.lg));
    await _openTab(tester, 2);
    expect(find.text('سنة البيانات'), findsWidgets);
    expect(find.text('السنة'), findsNothing);
    expect(find.byKey(const ValueKey('targets_filter_bar')), findsOneWidget);
  });

  for (final w in [1440.0, 900.0]) {
    testWidgets('6. Targets KPI cards equal height at ${w.toInt()}',
        (tester) async {
      await _pump(tester, width: w);
      await _openTab(tester, 2);
      final cards = _keyPrefix('targets_kpi_card_');
      expect(cards.evaluate().length, 4);
      final hs = cards
          .evaluate()
          .map((e) => tester.getSize(find.byWidget(e.widget)).height)
          .toSet();
      expect(hs.length, 1, reason: '$hs');
    });
  }

  testWidgets('7. every table surface is a Tashil table or card',
      (tester) async {
    await _pump(tester);
    final want = _cs(tester).surfaceContainerLow;
    await _openTab(tester, 1);
    expect(tester.widget(find.byKey(const ValueKey('branch_velocity_section'))),
        isA<TashilDataTable>());
    expect(
        find.descendant(
            of: find.byKey(const ValueKey('branch_growth_matrix_section')),
            matching: find.byType(TashilDataTable)),
        findsOneWidget);
    await _openTab(tester, 2);
    expect(_deco(tester, 'targets_chain_table_section').color, want);
    await _openTab(tester, 3);
    expect(find.byKey(const ValueKey('uploaded_files_section')),
        findsOneWidget);
    expect(
        find.descendant(
            of: find.byKey(const ValueKey('uploaded_files_section')),
            matching: find.byKey(const ValueKey('uploaded_files_table'))),
        findsOneWidget);
    final src = File(_screenSrc).readAsStringSync();
    expect(
        src.contains(
            "TashilCard(\n      key: const ValueKey('price_matrix_section'),"),
        isTrue);
    final tgt = File(
            'lib/features/sell_out_analytics/presentation/widgets/target_management_panel.dart')
        .readAsStringSync();
    expect(tgt.contains('surfaceContainerLowest'), isFalse);
  });

  testWidgets('8. rank badges are 8dp tags, not circles', (tester) async {
    await _pump(tester);
    await _openTab(tester, 1);
    final badges = find.byKey(const ValueKey('branch_rank_badge'));
    expect(badges, findsWidgets);
    expect(
        find.descendant(
            of: find.byKey(const ValueKey('branch_velocity_section')),
            matching: find.byType(CircleAvatar)),
        findsNothing);
    for (final e in badges.evaluate()) {
      expect(e.widget, isA<TashilStatusTag>());
    }
  });

  testWidgets('9. branch table: every column centred, table fills the width',
      (tester) async {
    await _pump(tester, width: 1280);
    await _openTab(tester, 1);
    final section = find.byKey(const ValueKey('branch_velocity_section'));
    final table =
        find.descendant(of: section, matching: find.byType(DataTable));
    expect(table, findsOneWidget);
    final dt = tester.widget<DataTable>(table);
    expect(dt.rows, isNotEmpty);
    String? colLabel(DataColumn c) {
      Widget w = c.label;
      while (true) {
        if (w is Text) return w.data;
        if (w is M3TableText) return w.text;
        if (w is ConstrainedBox && w.child != null) {
          w = w.child!;
          continue;
        }
        if (w is Align && w.child != null) {
          w = w.child!;
          continue;
        }
        return null;
      }
    }

    for (final (i, c) in dt.columns.indexed) {
      expect(c.headingRowAlignment, MainAxisAlignment.center,
          reason: colLabel(c));
      final label = colLabel(c)!;
      final head = find.descendant(of: table, matching: find.text(label));
      expect(head, findsOneWidget, reason: label);
      final cellScope = find.byWidget(dt.rows.first.cells[i].child);
      if (label.contains('حصة')) {
        final row =
            find.descendant(of: cellScope, matching: find.byType(Row));
        expect(row, findsOneWidget, reason: label);
        expect(_centerX(tester, row),
            closeTo(_centerX(tester, head), 2.0),
            reason: label);
      } else {
        final cellText =
            find.descendant(of: cellScope, matching: find.byType(Text));
        expect(cellText, findsWidgets, reason: label);
        expect(_glyphCenterX(tester, cellText.first),
            closeTo(_glyphCenterX(tester, head.first), 2.0),
            reason: label);
      }
    }
    final scroller = find.descendant(
        of: section, matching: find.byType(SingleChildScrollView));
    expect(scroller, findsOneWidget);
    expect(tester.getSize(table).width,
        greaterThanOrEqualTo(tester.getSize(scroller).width - 1));
  });
}

double _centerX(WidgetTester tester, Finder finder) {
  final box = tester.getRect(finder);
  return (box.left + box.right) / 2;
}

double _glyphCenterX(WidgetTester tester, Finder finder) {
  final p = tester.renderObject<RenderParagraph>(finder);
  final len = p.text.toPlainText().length;
  final boxes =
      p.getBoxesForSelection(TextSelection(baseOffset: 0, extentOffset: len));
  final l = boxes.map((b) => b.left).reduce((a, b) => a < b ? a : b);
  final r = boxes.map((b) => b.right).reduce((a, b) => a > b ? a : b);
  return p.localToGlobal(Offset((l + r) / 2, 0)).dx;
}
