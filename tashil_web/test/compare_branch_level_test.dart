// TDS-10: «مقارنة المنافسين» with competitor data stored per branch. The «الفرع فقط» toggle, the
// «سعر السلسلة» fallback banner and per-branch competitor coverage exist only when the backend reports
// scope.competitor_branch_level; legacy periods keep the chain-only banner and no toggle.
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/core/data/app_cache.dart';
import 'package:tashil_web/core/network/api_client.dart';
import 'package:tashil_web/core/theme/app_theme.dart';
import 'package:tashil_web/features/competitor_comparison/presentation/screens/competitor_comparison_screen.dart';

import 'support/compare_unit_index_fixture.dart';

ApiClient _owner() => ApiClient(tenantId: 'tenant-adeco')
  ..currentUser = TenantUserModel(
    userId: 'u1',
    tenantId: 'adeco',
    email: 'owner@adeco.test',
    fullName: 'Owner',
    role: 'vendor_admin',
  );

Widget _app(FakeUnitIndexRepository repo) => MaterialApp(
      theme: AppTheme.light(),
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(body: CompetitorComparisonScreen(apiClient: _owner(), repository: repo)),
      ),
    );

/// A backend where every month is branch-level: three of a branch's SKUs fall back to the chain until «الفرع فقط».
FakeUnitIndexRepository _branchLevelRepo({bool legacyFrom2026Month9 = false}) => FakeUnitIndexRepository(
      build: (q) {
        final legacy = legacyFrom2026Month9 && q.month == 9;
        final store = q.store ?? '';
        final branchOnly = !legacy && q.branchOnly && store.isNotEmpty;
        return compareReportJson(
          store: store,
          storeName: store == 'fat_rehab_city' ? 'مدينة الرحاب' : '',
          year: q.year ?? 2026,
          month: q.year == null && q.month == null ? 10 : (q.month ?? 0),
          isDefault: q.year == null && q.month == null,
          competitorBranchLevel: !legacy,
          competitorChainOnly: legacy && store.isNotEmpty,
          branchOnly: branchOnly,
          chainFallback: !legacy && store.isNotEmpty && !branchOnly ? 2 : 0,
        );
      },
    );

Future<void> _pump(WidgetTester tester, FakeUnitIndexRepository repo) async {
  tester.view.physicalSize = const Size(2400, 4000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(_app(repo));
  await tester.pumpAndSettle();
}

Finder _chip(String group, Object value) =>
    find.descendant(of: find.byKey(ValueKey(group)), matching: find.byKey(ValueKey('tashil_chip_$value')));

Finder _key(String k) => find.byKey(ValueKey(k));

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _selectBranch(WidgetTester tester) => _tap(tester, _chip('compare_filter_branch', 'fat_rehab_city'));

void main() {
  setUp(AppCache.clear);

  testWidgets('branch-level period: toggle, fallback banner and per-branch competitor counts replace the chain-only note', (tester) async {
    final repo = _branchLevelRepo();
    await _pump(tester, repo);

    expect(_key('compare_branch_only'), findsNothing, reason: 'no branch selected yet');
    expect(find.textContaining('900 منافس'), findsOneWidget, reason: 'chips carry the branch competitor SKU count');

    await _selectBranch(tester);
    expect(repo.calls.last.params, {'chain': 'fathalla', 'store': 'fat_rehab_city'});
    expect(_key('compare_competitor_chain_only_banner'), findsNothing);
    expect(find.text('بيانات المنافسين متاحة على مستوى السلسلة فقط'), findsNothing);
    expect(_key('compare_branch_only'), findsOneWidget);
    expect(find.text('الفرع فقط'), findsWidgets);
    expect(find.text('مع سعر السلسلة'), findsOneWidget);
    expect(_key('compare_chain_fallback_banner'), findsOneWidget);
    expect(find.textContaining('2 من أصناف الفرع منافسينها في الفرع أقل من 3'), findsOneWidget);
    expect(find.text('الصنف اللي منافسينه في الفرع أقل من 3 بيتقارن بسعر السلسلة'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('«الفرع فقط» from the toggle and from the banner action sends branch_only and clears the fallback banner', (tester) async {
    final repo = _branchLevelRepo();
    await _pump(tester, repo);
    await _selectBranch(tester);

    await _tap(tester, find.byKey(const ValueKey('tashil_segment_true')));
    expect(repo.calls.last.params, {'chain': 'fathalla', 'store': 'fat_rehab_city', 'branch_only': 'true'});
    expect(_key('compare_chain_fallback_banner'), findsNothing);
    expect(find.text('أسعار منافسين الفرع بس. الصنف اللي منافسينه في الفرع أقل من 3 بيتعلّم «تغطية قليلة»'), findsOneWidget);

    await _tap(tester, find.byKey(const ValueKey('tashil_segment_false')));
    expect(repo.calls.last.params.containsKey('branch_only'), isFalse);
    expect(_key('compare_chain_fallback_banner'), findsOneWidget);

    await tester.ensureVisible(find.descendant(of: _key('compare_chain_fallback_banner'), matching: find.text('الفرع فقط')));
    await tester.tap(find.descendant(of: _key('compare_chain_fallback_banner'), matching: find.text('الفرع فقط')));
    await tester.pumpAndSettle();
    expect(repo.calls.last.params['branch_only'], 'true');
    expect(_key('compare_chain_fallback_banner'), findsNothing);
  });

  testWidgets('going back to all branches resets «الفرع فقط» and hides the toggle', (tester) async {
    final repo = _branchLevelRepo();
    await _pump(tester, repo);
    await _selectBranch(tester);
    await _tap(tester, find.byKey(const ValueKey('tashil_segment_true')));

    await _tap(tester, _chip('compare_filter_branch', '\u0000all'));
    expect(repo.calls.last.params, {'chain': 'fathalla'});
    expect(_key('compare_branch_only'), findsNothing);
    expect(_key('compare_chain_fallback_banner'), findsNothing);
  });

  testWidgets('a legacy period drops the toggle even when «الفرع فقط» was on, and shows the chain-only note again', (tester) async {
    final repo = _branchLevelRepo(legacyFrom2026Month9: true);
    await _pump(tester, repo);
    await _selectBranch(tester);
    await _tap(tester, find.byKey(const ValueKey('tashil_segment_true')));
    expect(repo.calls.last.params['branch_only'], 'true');

    await _tap(tester, _chip('compare_filter_month', 9));
    expect(repo.calls.last.params['month'], '9');
    expect(_key('compare_branch_only'), findsNothing);
    expect(_key('compare_chain_fallback_banner'), findsNothing);
    expect(_key('compare_competitor_chain_only_banner'), findsOneWidget);
    expect(find.text('مبيعات أدكو للفرع. المنافسين والسوق على مستوى السلسلة بس'), findsOneWidget);
    expect(find.textContaining('900 منافس'), findsNothing);
  });

  testWidgets('quality tab lists competitor SKUs per branch only for branch-level periods', (tester) async {
    for (final branchLevel in [true, false]) {
      AppCache.clear();
      final repo = FakeUnitIndexRepository(build: (q) => compareReportJson(competitorBranchLevel: branchLevel));
      await _pump(tester, repo);
      await _tap(tester, find.byKey(ValueKey('tashil_segment_${CompareTab.quality}')));
      final table = find.byKey(const ValueKey('compare_branches_table'));
      await tester.ensureVisible(table);
      await tester.pumpAndSettle();
      expect(find.descendant(of: table, matching: find.text('أصناف المنافسين')), branchLevel ? findsOneWidget : findsNothing);
      expect(find.descendant(of: table, matching: find.textContaining('على مستوى السلسلة بس')), branchLevel ? findsNothing : findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });
}
