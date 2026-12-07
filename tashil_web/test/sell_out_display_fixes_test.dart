// TDS-14 / TDS-15 / TDS-16 on the Sell-Out explorer: the YoY window and the
// partial prior-year tag, one branch count (no «غير موزع على فرع» pseudo-branch),
// and KPI skeletons — not zeros — while a filter reload is in flight.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tashil_web/core/data/result.dart';
import 'package:tashil_web/core/design/components/tashil_states.dart';
import 'package:tashil_web/core/design/components/tashil_status_tag.dart';
import 'package:tashil_web/core/network/api_client.dart';
import 'package:tashil_web/core/theme/app_theme.dart';
import 'package:tashil_web/core/utils/currency_formatter.dart';
import 'package:tashil_web/features/sell_out_analytics/data/sell_out_explorer_repository.dart';
import 'package:tashil_web/features/sell_out_analytics/presentation/screens/sell_out_explorer_screen.dart';

final _year = DateTime.now().year;

// Jan–Apr like-for-like totals: +26.1%.
const _prevLikeForLike = 32178645.58;
const _curLikeForLike = 40580000.0;
final _yoyPctText = CurrencyFormatter.formatSignedPct((_curLikeForLike - _prevLikeForLike) / _prevLikeForLike * 100);

StoreBenchmarkItem _branch(String id, String name, double rev, int rank) => StoreBenchmarkItem(
      storeId: id,
      storeName: name,
      retailerChain: 'fathalla',
      region: 'القاهرة الكبرى',
      tier: 'Tier A',
      totalRevenue: rev,
      totalUnits: 10,
      velocityUnitsPerDay: 1,
      rank: rank,
    );

/// 35 real branches (revenue 100,000 + 1,000·i, so the lowest is «01 فرع») plus
/// the pseudo-branch with the SMALLEST revenue, so counting it would make it
/// «أقل فرع». Names start with a distinct number: no shared-prefix stripping.
List<StoreBenchmarkItem> _matrix({double unallocatedRevenue = 500}) => [
      for (var i = 0; i < 35; i++)
        _branch('fat_s$i', '${(i + 1).toString().padLeft(2, '0')} فرع', 100000.0 + 1000 * i, 35 - i),
      _branch('fat_unallocated', 'غير موزع على فرع', unallocatedRevenue, 36),
    ];

SellOutExplorerData _data({
  List<StoreBenchmarkItem>? matrix,
  List<int> matchedMonths = const [1, 2, 3, 4],
  List<int> selectedYearMonths = const [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11],
  int activeStores = 35,
}) {
  final m = matrix ?? _matrix();
  final total = m.fold<double>(0, (a, b) => a + b.totalRevenue);
  return SellOutExplorerData(
    records: const [],
    summary: SellOutRecordsSummaryModel(
      totalCount: 100,
      totalNetRevenue: total,
      totalUnitsSold: 4321,
      activeStoresCount: activeStores,
      activeSkusCount: 28,
    ),
    stores: const [],
    currentBranchMatrix: m,
    prevBranchMatrix: [_branch('prev', 'السنة السابقة', _prevLikeForLike, 1)],
    yoyCurrentBranchMatrix: [_branch('cur', 'السنة الحالية', _curLikeForLike, 1)],
    matchedMonths: matchedMonths,
    selectedYearMonths: selectedYearMonths,
  );
}

/// Serves [responses] in order; a [Completer] response stays pending until completed.
class _GatedRepo extends SellOutExplorerRepository {
  _GatedRepo(this._responses) : super(ApiClient(tenantId: 'tenant-adeco', allowMockFallback: false));

  final List<FutureOr<Result<SellOutExplorerData>>> _responses;
  int calls = 0;

  @override
  Future<Result<SellOutExplorerData>> load(SellOutExplorerQuery q, {bool forceRefresh = false}) async {
    final i = calls++;
    return _responses[i < _responses.length ? i : _responses.length - 1];
  }
}

Future<void> _pump(WidgetTester tester, SellOutExplorerRepository repo, {Size size = const Size(1280, 2400)}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.light(),
    home: Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        body: SellOutExplorerScreen(
          apiClient: ApiClient(tenantId: 'tenant-adeco', allowMockFallback: false),
          repository: repo,
        ),
      ),
    ),
  ));
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pumpAndSettle(const Duration(seconds: 1));
}

Future<T> _withHttp<T>(Future<T> Function() body) => http.runWithClient(
      body,
      () => MockClient((req) async => http.Response.bytes(
            utf8.encode(jsonEncode(req.url.path.contains('archive') || req.url.path.contains('upload')
                ? <Object>[]
                : {'records': [], 'total_count': 0})),
            200,
            headers: {'content-type': 'application/json'},
          )),
    );

Future<void> _expandRanking(WidgetTester tester) async {
  final header = find.byKey(const ValueKey('branch_chart_header'));
  await tester.ensureVisible(header);
  await tester.tap(header);
  await tester.pumpAndSettle();
}

Finder _kpi(String titleEn) => find.byKey(ValueKey('kpi_card_$titleEn'));
String _textOf(WidgetTester tester, Finder f) => tester.widget<Text>(f).data ?? '';

void main() {
  group('TDS-14: YoY names its window and flags a partial prior year', () {
    testWidgets('matched Jan–Apr of 11 selected months: window in KPI + header, partial tag shown', (tester) async {
      await _withHttp(() async {
        await _pump(tester, _GatedRepo([Success(_data())]));
        await _settle(tester);

        final netCard = _kpi('Net Sales (EGP)');
        final pct = _yoyPctText;
        expect(pct, contains('+26.1%'));
        expect(
          find.descendant(
              of: netCard,
              matching: find.textContaining('$pct (يناير–أبريل $_year مقابل يناير–أبريل ${_year - 1})')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: netCard, matching: find.textContaining('مقارنة بالعام السابق')),
          findsNothing,
        );

        final tag = find.byKey(const ValueKey('yoy_partial_prior_year_tag'));
        expect(tag, findsOneWidget);
        expect(tester.widget<TashilStatusTag>(tag).tone, TashilStatusTone.warning);
        expect(find.descendant(of: netCard, matching: find.text('السنة السابقة جزئية: 4 من 11 شهر')),
            findsOneWidget);

        final header = _textOf(tester, find.byKey(const ValueKey('branch_chart_header_subtitle')));
        expect(header, contains('($pct عن ${_year - 1}، يناير–أبريل)'));
        expect(header, contains('إجمالي السلسلة'));
      });
    });

    testWidgets('matched equals selected months: window named, no partial tag', (tester) async {
      await _withHttp(() async {
        await _pump(
          tester,
          _GatedRepo([
            Success(_data(matchedMonths: const [1, 2, 3, 4], selectedYearMonths: const [1, 2, 3, 4])),
          ]),
        );
        await _settle(tester);
        expect(find.descendant(of: _kpi('Net Sales (EGP)'), matching: find.textContaining('يناير–أبريل')),
            findsOneWidget);
        expect(find.byKey(const ValueKey('yoy_partial_prior_year_tag')), findsNothing);
      });
    });

    testWidgets('no matched window (month pinned): old wording, no tag', (tester) async {
      await _withHttp(() async {
        await _pump(tester, _GatedRepo([Success(_data(matchedMonths: const [], selectedYearMonths: const []))]));
        await _settle(tester);
        final netCard = _kpi('Net Sales (EGP)');
        expect(find.descendant(of: netCard, matching: find.textContaining('مقارنة بالعام السابق')),
            findsOneWidget);
        expect(find.descendant(of: netCard, matching: find.textContaining('يناير–أبريل')), findsNothing);
        expect(find.byKey(const ValueKey('yoy_partial_prior_year_tag')), findsNothing);
        final header = _textOf(tester, find.byKey(const ValueKey('branch_chart_header_subtitle')));
        expect(header, isNot(contains('يناير')));
        expect(header, contains('عن ${_year - 1})'));
      });
    });

    testWidgets('no prior-year data keeps «لا توجد بيانات للعام السابق»', (tester) async {
      await _withHttp(() async {
        final d = _data();
        final noPrev = SellOutExplorerData(
          records: d.records,
          summary: d.summary,
          stores: d.stores,
          currentBranchMatrix: d.currentBranchMatrix,
          prevBranchMatrix: const [],
          yoyCurrentBranchMatrix: const [],
        );
        await _pump(tester, _GatedRepo([Success(noPrev)]));
        await _settle(tester);
        expect(find.descendant(of: _kpi('Net Sales (EGP)'), matching: find.textContaining('لا توجد بيانات للعام السابق')),
            findsOneWidget);
        expect(find.byKey(const ValueKey('yoy_partial_prior_year_tag')), findsNothing);
      });
    });
  });

  group('TDS-15: one branch count, pseudo-branch excluded', () {
    testWidgets('35 real + fat_unallocated: KPI, header and average badge say 35; total keeps unallocated',
        (tester) async {
      await _withHttp(() async {
        final matrix = _matrix(unallocatedRevenue: 500);
        await _pump(tester, _GatedRepo([Success(_data(matrix: matrix))]));
        await _settle(tester);

        expect(_textOf(tester, find.byKey(const ValueKey('kpi_value_Active Stores'))), '35 فرع');
        final header = _textOf(tester, find.byKey(const ValueKey('branch_chart_header_subtitle')));
        expect(header, contains('35 فرع'));
        expect(header, isNot(contains('36')));
        await _expandRanking(tester);
        final chart = find.byKey(const ValueKey('full_width_branch_sales_chart'));
        expect(find.descendant(of: chart, matching: find.text('35 فرع نشط')), findsOneWidget);

        final total = matrix.fold<double>(0, (a, b) => a + b.totalRevenue);
        final realOnly = total - 500;
        expect(header, contains('إجمالي السلسلة: ${CurrencyFormatter.formatCompactEGP(total)}'));
        expect(CurrencyFormatter.formatCompactEGP(total),
            isNot(CurrencyFormatter.formatCompactEGP(realOnly - 100000)));

        // Average = chain total / 35 real branches (same basis as the KPI card).
        expect(find.descendant(of: chart, matching: find.text(CurrencyFormatter.formatCompactEGP(total / 35))),
            findsOneWidget);
      });
    });

    testWidgets('the pseudo-branch is never ranked or the lowest branch; a note shows its revenue',
        (tester) async {
      await _withHttp(() async {
        await _pump(tester, _GatedRepo([Success(_data())]));
        await _settle(tester);
        await _expandRanking(tester);
        final chart = find.byKey(const ValueKey('full_width_branch_sales_chart'));

        final lowestLabel = find.descendant(of: chart, matching: find.text('الأقل مبيعًا'));
        expect(lowestLabel, findsOneWidget);
        final badge = find.ancestor(of: lowestLabel, matching: find.byType(Column)).first;
        expect(find.descendant(of: badge, matching: find.text('01 فرع')), findsOneWidget);
        expect(find.descendant(of: badge, matching: find.text('غير موزع على فرع')), findsNothing);
        expect(find.descendant(of: chart, matching: find.text('غير موزع على فرع')), findsNothing);

        final note = find.byKey(const ValueKey('sell_out_unallocated_note'));
        expect(note, findsOneWidget);
        expect(find.descendant(of: note, matching: find.textContaining('منها ${CurrencyFormatter.formatCompactEGP(500)} غير موزع على فرع')),
            findsOneWidget);
      });
    });

    testWidgets('no unallocated revenue: no note, still 35', (tester) async {
      await _withHttp(() async {
        await _pump(tester, _GatedRepo([Success(_data(matrix: _matrix().sublist(0, 35)))]));
        await _settle(tester);
        expect(find.byKey(const ValueKey('sell_out_unallocated_note')), findsNothing);
        expect(_textOf(tester, find.byKey(const ValueKey('kpi_value_Active Stores'))), '35 فرع');
      });
    });

    testWidgets('client fallback (no backend active_stores_count) excludes the pseudo-branch', (tester) async {
      await _withHttp(() async {
        await _pump(tester, _GatedRepo([Success(_data(activeStores: 0))]));
        await _settle(tester);
        expect(_textOf(tester, find.byKey(const ValueKey('kpi_value_Active Stores'))), '35 فرع');
      });
    });

    testWidgets('performance section: subtitle, average card and table count only real branches', (tester) async {
      await _withHttp(() async {
        await _pump(tester, _GatedRepo([Success(_data())]), size: const Size(1440, 4000));
        await _settle(tester);
        await tester.tap(find.textContaining(RegExp('^أداء الفروع')).first);
        await tester.pumpAndSettle();

        final avgCard = _kpi('Avg. Sales per Store');
        expect(find.descendant(of: avgCard, matching: find.textContaining('35 فرع نشط')), findsOneWidget);
        final table = find.byKey(const ValueKey('branch_velocity_section'));
        expect(find.descendant(of: table, matching: find.textContaining('35 فرع نشط')), findsOneWidget);
        expect(find.descendant(of: table, matching: find.textContaining('منها')), findsOneWidget);
        expect(find.descendant(of: table, matching: find.text('غير موزع على فرع')), findsNothing);
      });
    });
  });

  group('TDS-16: skeletons, not zeros, while data loads', () {
    testWidgets('a pending reload after a year change shows the four skeletons and no «0 فرع»', (tester) async {
      await _withHttp(() async {
        final slow = Completer<Result<SellOutExplorerData>>();
        final repo = _GatedRepo([Success(_data()), slow.future]);
        await _pump(tester, repo);
        await _settle(tester);
        await _expandRanking(tester);
        expect(find.byKey(const ValueKey('sellout_kpi_skeleton_stores')), findsNothing);

        await tester.tap(find.descendant(
            of: find.byKey(const ValueKey('branch_chart_year_dropdown')), matching: find.text('${_year - 1}')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(repo.calls, 2);

        for (final k in const ['net_sales', 'units', 'skus', 'stores']) {
          expect(find.byKey(ValueKey('sellout_kpi_skeleton_$k')), findsOneWidget, reason: k);
        }
        expect(find.byType(TashilSkeleton), findsWidgets);
        expect(find.textContaining('0 فرع'), findsNothing);
        expect(find.textContaining('0 صنف نشط'), findsNothing);
        expect(find.textContaining('إجمالي السلسلة: 0'), findsNothing);
        expect(find.byKey(const ValueKey('kpi_value_Active Stores')), findsNothing);
        expect(find.byKey(const ValueKey('branch_chart_loading_skeleton')), findsOneWidget);
        expect(_textOf(tester, find.byKey(const ValueKey('branch_chart_header_subtitle'))), contains('جارٍ التحميل'));

        slow.complete(Success(_data(
          matrix: _matrix().sublist(0, 33)..add(_branch('fat_unallocated', 'غير موزع على فرع', 500, 34)),
          activeStores: 33,
        )));
        await _settle(tester);

        for (final k in const ['net_sales', 'units', 'skus', 'stores']) {
          expect(find.byKey(ValueKey('sellout_kpi_skeleton_$k')), findsNothing, reason: k);
        }
        expect(_textOf(tester, find.byKey(const ValueKey('kpi_value_Active Stores'))), '33 فرع');
        expect(_textOf(tester, find.byKey(const ValueKey('kpi_value_Active SKUs'))), '28 صنف نشط');
        expect(_textOf(tester, find.byKey(const ValueKey('branch_chart_header_subtitle'))), contains('33 فرع'));
      });
    });
  });
}
