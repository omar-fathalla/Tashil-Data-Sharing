import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/core/data/app_cache.dart';
import 'package:tashil_web/core/network/api_client.dart';
import 'package:tashil_web/core/theme/app_theme.dart';
import 'package:tashil_web/core/widgets/m3_button.dart';
import 'package:tashil_web/core/widgets/m3_summary_kpi_card.dart';
import 'package:tashil_web/features/navigation/app_page_route.dart';
import 'package:tashil_web/features/navigation/nav_catalog.dart';
import 'package:tashil_web/features/navigation/presentation/app_shell.dart';
import 'package:tashil_web/features/oos_chat/presentation/oos_chat_workspace.dart';
import 'package:tashil_web/features/oos_chat/presentation/widgets/oos_chat_composer.dart';
import 'package:tashil_web/features/oos_monitor/presentation/screens/oos_dashboard_screen.dart';

import 'oos_chat/oos_chat_fixtures.dart';
import 'oos_m3_support.dart';

const _title = 'اسأل بياناتك';
const _subtitle = 'اسأل أي سؤال عن بيانات النواقص والفروع والمنتجات';

/// Records any call to the alert / KPI endpoints the page no longer uses.
class _TrackingApiClient extends ApiClient {
  _TrackingApiClient()
      : super(tenantId: 'tenant-adeco', allowMockFallback: false);

  final List<String> dashboardCalls = [];

  @override
  Future<OOSMonitorResponseModel> getOOSMonitorReport() async {
    dashboardCalls.add('oos-monitor');
    throw StateError('The page must not load the alert report');
  }

  @override
  Future<ExecutiveKPIsModel> getExecutiveKPIs({
    String period = 'MTD',
    String? startDate,
    String? endDate,
    String? chain,
  }) async {
    dashboardCalls.add('executive-kpis');
    throw StateError('The page must not load executive KPIs');
  }
}

Future<void> _pumpShell(
  WidgetTester tester, {
  required double width,
  required double height,
}) async {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.light(),
    locale: const Locale('ar'),
    supportedLocales: const [Locale('ar'), Locale('en')],
    localizationsDelegates: const [
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    home: AppShell(
      apiClient: ApiClient(tenantId: 'tenant-adeco'),
      activeTenant: 'adeco',
      onTenantChanged: (_) {},
      initialPageIndex: AppPageRoute.askDataIndex,
    ),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 600));
}

void main() {
  ignoreGoogleFontLoadErrors();
  setUpAll(loadOosFonts);
  setUp(AppCache.clear);

  test('ApiClient.getOOSMonitorReport still returns the full mock report',
      () async {
    final report =
        await ApiClient(tenantId: 'tenant-adeco').getOOSMonitorReport();
    expect(report.totalIncidents, greaterThan(0));
  });

  for (final width in [1280.0, 1024.0, 390.0]) {
    testWidgets('the chat is the full-page hero at ${width.toInt()}',
        (tester) async {
      final api = _TrackingApiClient();
      final repo = FakeOosChatRepository(examples: [
        'ما أكثر العلامات نقصًا هذا الشهر؟',
        'كم صنف منعدم في كل فرع؟',
      ]);
      await pumpOos(
        tester,
        OOSDashboardScreen(apiClient: api, chatRepository: repo),
        width: width,
        height: 900,
      );

      // Old naming is gone; the new title and subtitle are the only copy.
      expect(find.text('OOS Monitor'), findsNothing);
      expect(find.text('مراقب النواقص'), findsNothing);
      expect(find.byType(M3PageHeader), findsNothing);
      expect(find.text(_title), findsOneWidget);
      expect(find.text(_subtitle), findsOneWidget);
      expect(find.text('ماذا تريد أن تعرف اليوم؟'), findsOneWidget);
      expect(find.byIcon(Icons.auto_awesome_rounded), findsWidgets);

      // M3 suggestion chips.
      expect(find.byType(ActionChip), findsNWidgets(2));
      expect(find.byKey(const ValueKey('oos_hero')), findsOneWidget);

      // Full page: the workspace fills the page and the hero is centred.
      final workspace =
          tester.getRect(find.byKey(const ValueKey('oos_chat_workspace')));
      expect(workspace.height, greaterThan(700), reason: 'fills page height');
      expect(workspace.width, greaterThan(width - 64), reason: 'full width');
      final hero = tester.getCenter(find.byKey(const ValueKey('oos_hero')));
      final composer = tester.getCenter(find.byType(OosChatComposer));
      expect((hero.dx - composer.dx).abs(), lessThan(2),
          reason: 'hero and composer share one centred column');
      expect(hero.dx, greaterThan(workspace.left));
      expect(hero.dx, lessThan(workspace.right));

      // RTL.
      expect(
        Directionality.of(tester.element(find.byType(OosChatWorkspace))),
        TextDirection.rtl,
      );

      expect(find.byType(OosChatWorkspace), findsOneWidget);
      expect(repo.calls, contains('quota'));

      // Nothing from the old monitor page is left.
      expect(find.text('تحديث البيانات'), findsNothing);
      expect(find.byKey(const ValueKey('oos_kpi_grid')), findsNothing);
      expect(find.byType(M3SummaryKpiCard), findsNothing);
      expect(find.byType(DropdownMenu<String>), findsNothing);
      expect(find.byType(FilterChip), findsNothing);
      expect(find.byType(DataTable), findsNothing);
      expect(api.dashboardCalls, isEmpty);
    });
  }

  testWidgets('tapping a suggestion chip asks that question', (tester) async {
    final repo = FakeOosChatRepository(examples: ['كم صنف منعدم اليوم؟']);
    await pumpOos(
      tester,
      OOSDashboardScreen(apiClient: _TrackingApiClient(), chatRepository: repo),
      height: 900,
    );

    await tester
        .tap(find.byKey(const ValueKey('oos_suggestion_كم صنف منعدم اليوم؟')));
    await tester.pumpAndSettle();

    expect(repo.calls, contains('ask:كم صنف منعدم اليوم؟'));
    expect(find.byKey(const ValueKey('oos_hero')), findsNothing);
    expect(find.text('العلامات الأكثر نقصًا هذا الشهر'), findsOneWidget);
  });

  testWidgets('the embedded chat answers a typed question', (tester) async {
    final repo = FakeOosChatRepository();
    await pumpOos(
      tester,
      OOSDashboardScreen(apiClient: _TrackingApiClient(), chatRepository: repo),
      height: 900,
    );

    await tester.enterText(find.byKey(const ValueKey('oos_chat_input')),
        'ما هي أحدث بيانات متوفرة في النظام؟');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('oos_chat_send')));
    await tester.pumpAndSettle();

    expect(repo.calls, contains('ask:ما هي أحدث بيانات متوفرة في النظام؟'));
    expect(find.text('العلامات الأكثر نقصًا هذا الشهر'), findsOneWidget);
  });

  group('navigation and routes', () {
    test('nav item is renamed and uses an AI icon without a count badge', () {
      final item = AppNavCatalog.byRoute(AppPageRoute.askDataIndex);
      expect(item.sidebarLabel, _title);
      expect(item.labelEn, _title);
      expect(item.labelAr, _title);
      expect(item.shortLabel, _title);
      expect(item.icon, Icons.auto_awesome_rounded);
      expect(item.selectedIcon, Icons.auto_awesome_rounded);
      expect(item.badgeCount, isNull);
      for (final i in AppNavCatalog.items) {
        for (final text in [
          i.sidebarLabel,
          i.labelEn,
          i.labelAr,
          i.shortLabel
        ]) {
          expect(text, isNot(contains('OOS')), reason: 'route ${i.routeIndex}');
          expect(text, isNot(contains('مراقب النواقص')));
        }
      }
    });

    test('/ask-data is the page URL and /oos keeps working', () {
      expect(AppPageRoute.slugForIndex(AppPageRoute.askDataIndex), 'ask-data');
      expect(AppPageRoute.pathFor('adeco', 'ask-data'), '/adeco/ask-data');

      expect(AppPageRoute.pageSlugFromPath('/adeco/ask-data'), 'ask-data');
      expect(AppPageRoute.indexForSlug('ask-data'), AppPageRoute.askDataIndex);

      // Old bookmarks resolve to the same page and to the new slug, so the
      // shell rewrites the address bar and a refresh stays on /ask-data.
      expect(AppPageRoute.pageSlugFromPath('/adeco/oos'), 'ask-data');
      expect(AppPageRoute.pageSlugFromPath('/portal/ADECO/OOS/'), 'ask-data');
      expect(AppPageRoute.indexForSlug('oos'), AppPageRoute.askDataIndex);
      expect(AppPageRoute.slugToPreserveFromPath('/adeco/oos'), 'ask-data');
      expect(AppPageRoute.unknownPageSlugFromPath('/adeco/oos'), isNull);
      expect(AppPageRoute.unknownPageSlugFromPath('/adeco/ask-data'), isNull);
      expect(AppPageRoute.unknownPageSlugFromPath('/adeco/nope'), 'nope');
    });

    testWidgets('desktop sidebar shows the new label and icon', (tester) async {
      await _pumpShell(tester, width: 1280, height: 800);
      expect(find.byType(OOSDashboardScreen), findsOneWidget);
      final nav = find.byKey(const ValueKey('sidebar_nav_$_title'));
      expect(nav, findsOneWidget);
      expect(find.descendant(of: nav, matching: find.text(_title)),
          findsOneWidget);
      expect(
          find.descendant(
              of: nav, matching: find.byIcon(Icons.auto_awesome_rounded)),
          findsOneWidget);
      expect(find.text('OOS Monitor'), findsNothing);
      expect(find.text('مراقب النواقص'), findsNothing);
    });

    testWidgets('compact bottom bar shows the new label', (tester) async {
      await _pumpShell(tester, width: 390, height: 800);
      expect(find.byType(OOSDashboardScreen), findsOneWidget);
      final dest = find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text(_title),
      );
      expect(dest, findsOneWidget);
      expect(find.text('OOS'), findsNothing);
    });

    testWidgets('browser tab title follows the page', (tester) async {
      final titles = <String>[];
      tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'SystemChrome.setApplicationSwitcherDescription') {
          titles.add((call.arguments as Map)['label'] as String);
        }
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null));

      await _pumpShell(tester, width: 1280, height: 800);
      expect(titles, isNotEmpty);
      expect(titles.last, '$_title | Tashil Data Sharing');

      await tester.tap(find.byKey(const ValueKey('sidebar_nav_Dashboard')));
      await tester.pump(const Duration(milliseconds: 600));
      expect(titles.last, 'Tashil Data Sharing');
    });
  });
}
