// TDS-18: the ranking header InkWell must be its own semantics container so a
// semantic tap (browser accessibility layer, automation) on a year chip selects
// the year instead of landing on one node that spans the whole header row.
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tashil_web/core/data/app_cache.dart';
import 'package:tashil_web/core/network/api_client.dart';
import 'package:tashil_web/core/theme/app_theme.dart';
import 'package:tashil_web/features/sell_out_analytics/presentation/screens/sell_out_explorer_screen.dart';

import 'support/real_fonts.dart';

const _headerKey = ValueKey('branch_chart_header');
const _chevronKey = ValueKey('branch_chart_expand_chevron');
const _yearGroupKey = ValueKey('branch_chart_year_dropdown');

final String _prevYear = '${DateTime.now().year - 1}';

Map<String, Object> _store(String id, String name, double rev, int rank) => {
      'store_id': id,
      'store_name': name,
      'retailer_chain': 'fathalla',
      'region': 'القاهرة الكبرى',
      'tier': 'Tier A',
      'total_revenue': rev,
      'total_units': 100,
      'velocity_units_per_day': 1.0,
      'rank': rank,
    };

class _Harness {
  _Harness() {
    client = MockClient((req) async {
      requests.add(req.url);
      final p = req.url.path;
      Object body = {'records': [], 'total_count': 0};
      if (p.endsWith('/store-matrix/matched-months')) {
        body = {'year': DateTime.now().year, 'comp_year': 0, 'months': []};
      } else if (p.endsWith('/store-matrix')) {
        body = [
          _store('s1', 'فرع تجريبي ١', 900000, 1),
          _store('s2', 'فرع تجريبي ٢', 400000, 2),
        ];
      }
      return http.Response(jsonEncode(body), 200,
          headers: {'content-type': 'application/json; charset=utf-8'});
    });
  }

  late final MockClient client;
  final List<Uri> requests = [];

  bool requestedYear(String year) =>
      requests.any((u) => u.queryParameters['year'] == year);
}

Future<void> _open(WidgetTester tester, double width) async {
  tester.view.physicalSize = Size(width, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.light(),
    home: Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        body: SellOutExplorerScreen(
            apiClient: ApiClient(tenantId: 'tenant-adeco')),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

Finder _chip(String label) =>
    find.descendant(of: find.byKey(_yearGroupKey), matching: find.text(label));

Rect _globalRect(SemanticsNode node) {
  var transform = Matrix4.identity();
  for (SemanticsNode? n = node; n != null; n = n.parent) {
    if (n.transform != null) transform = n.transform!.multiplied(transform);
  }
  return MatrixUtils.transformRect(transform, node.rect);
}

/// What the browser accessibility layer does: dispatch `tap` to a node by id.
void _semanticTap(WidgetTester tester, Finder finder) {
  final node = tester.getSemantics(finder);
  tester.binding.pipelineOwner.semanticsOwner!
      .performAction(node.id, SemanticsAction.tap);
}

bool _hasTap(SemanticsNode node) =>
    node.getSemanticsData().hasAction(SemanticsAction.tap);

bool _isSelected(WidgetTester tester, String label) =>
    tester
        .getSemantics(_chip(label))
        .getSemanticsData()
        .flagsCollection
        .isSelected ==
    ui.Tristate.isTrue;

IconData _chevron(WidgetTester tester) =>
    tester.widget<Icon>(find.byKey(_chevronKey)).icon!;

void main() {
  setUp(AppCache.clear);

  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    await loadRealCairoFont();
  });

  for (final width in const [1300.0, 1900.0]) {
    testWidgets('ranking header is its own tappable node at $width',
        (tester) async {
      final handle = tester.ensureSemantics();
      final h = _Harness();
      await http.runWithClient(() async {
        await _open(tester, width);

        final header = tester.getSemantics(find.byKey(_headerKey));
        expect(_hasTap(header), isTrue);
        expect(header.getSemanticsData().label,
            contains('ترتيب الفروع حسب المبيعات'));

        final headerRect = _globalRect(header);
        for (final label in [_prevYear, 'كل السنوات']) {
          final chip = tester.getSemantics(_chip(label));
          expect(_hasTap(chip), isTrue, reason: 'chip $label has a tap action');
          expect(chip.id, isNot(header.id),
              reason: 'chip $label is not merged into the header node');
          final chipRect = _globalRect(chip);
          expect(headerRect.overlaps(chipRect), isFalse,
              reason: 'header $headerRect must not overlap chip $label '
                  '$chipRect');
          expect(headerRect.contains(chipRect.center), isFalse);
        }
      }, () => h.client);
      handle.dispose();
    });

    for (final label in [_prevYear, 'كل السنوات']) {
      for (final semantic in const [false, true]) {
        final via = semantic ? 'semantic tap' : 'pointer tap';
        testWidgets(
            '$via on «$label» selects the year and leaves the header alone '
            '(header still toggles) at $width', (tester) async {
          final handle = tester.ensureSemantics();
          final h = _Harness();
          await http.runWithClient(() async {
            await _open(tester, width);
            final expandedIcon = _chevron(tester);
            final yearParam = label == 'كل السنوات' ? '0' : _prevYear;
            expect(_isSelected(tester, label), isFalse);

            h.requests.clear();
            if (semantic) {
              _semanticTap(tester, _chip(label));
            } else {
              await tester.tapAt(tester.getCenter(_chip(label)));
            }
            await tester.pumpAndSettle();

            expect(_isSelected(tester, label), isTrue,
                reason: '$via selected «$label»');
            expect(h.requests, isNotEmpty, reason: 'data was requested');
            if (yearParam != '0') {
              expect(h.requestedYear(yearParam), isTrue,
                  reason: 'year=$yearParam requested');
            }
            expect(_chevron(tester), expandedIcon,
                reason: '$via on a chip must not toggle the header');

            if (semantic) {
              _semanticTap(tester, find.byKey(_headerKey));
            } else {
              await tester.tapAt(tester.getCenter(find.byKey(_headerKey)));
            }
            await tester.pumpAndSettle();
            expect(_chevron(tester), isNot(expandedIcon),
                reason: '$via on the header toggles the expansion');
            expect(_isSelected(tester, label), isTrue);
          }, () => h.client);
          handle.dispose();
        });
      }
    }
  }
}
