import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/core/data/app_cache.dart';
import 'package:tashil_web/core/network/api_client.dart';
import 'package:tashil_web/core/widgets/m3_summary_kpi_card.dart';
import 'package:tashil_web/features/oos_chat/presentation/oos_chat_workspace.dart';
import 'package:tashil_web/features/oos_monitor/presentation/screens/oos_dashboard_screen.dart';

import 'oos_chat/oos_chat_fixtures.dart';
import 'oos_m3_support.dart';

/// Records any call to the alert / KPI endpoints the page no longer uses.
class _TrackingApiClient extends ApiClient {
  _TrackingApiClient()
      : super(tenantId: 'tenant-adeco', allowMockFallback: false);

  final List<String> dashboardCalls = [];

  @override
  Future<OOSMonitorResponseModel> getOOSMonitorReport() async {
    dashboardCalls.add('oos-monitor');
    throw StateError('OOS Monitor must not load the alert report');
  }

  @override
  Future<ExecutiveKPIsModel> getExecutiveKPIs({
    String period = 'MTD',
    String? startDate,
    String? endDate,
    String? chain,
  }) async {
    dashboardCalls.add('executive-kpis');
    throw StateError('OOS Monitor must not load executive KPIs');
  }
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
    expect(report.alerts, isNotEmpty);
    expect(report.brandSummaries, isNotEmpty);
    expect(report.branchSummaries, isNotEmpty);
  });

  for (final width in [1280.0, 1024.0, 390.0]) {
    testWidgets(
        'OOS Monitor shows only the header and the data chat at '
        '${width.toInt()}', (tester) async {
      final api = _TrackingApiClient();
      final repo = FakeOosChatRepository();
      await pumpOos(
        tester,
        OOSDashboardScreen(apiClient: api, chatRepository: repo),
        width: width,
        height: 1200,
      );

      expect(find.text('مراقب النواقص'), findsOneWidget);
      expect(find.text('OOS Monitor'), findsOneWidget);
      expect(
          find.text(
              'اسأل بياناتك بالعربي واحصل على تقارير مبنية على بيانات النظام'),
          findsOneWidget);
      expect(find.text('اسأل بياناتك بالعربي وتابع تنبيهات النواقص المباشرة'),
          findsNothing);

      expect(find.byType(OosChatWorkspace), findsOneWidget);
      expect(find.byKey(const ValueKey('oos_chat_workspace')), findsOneWidget);
      expect(repo.calls, contains('quota'));

      // Header action and everything that used to sit below the chat.
      expect(find.text('تحديث البيانات'), findsNothing);
      expect(find.byKey(const ValueKey('oos_kpi_grid')), findsNothing);
      expect(find.byKey(const ValueKey('osa_summary_card')), findsNothing);
      expect(find.byType(M3SummaryKpiCard), findsNothing);
      for (final removed in [
        'نسبة التوافر OSA%',
        'الأصناف المنعدمة',
        'الفروع المتأثرة',
        'الخسارة اليومية',
        'الخسارة الشهرية',
        'الماركة (Brand)',
        'الفرع (Branch)',
        'مستوى الخطورة',
        'بطاقات التنبيهات',
        'مصفوفة الفروع والنواقص',
        'لا توجد نواقص مطابقة للفلاتر المحددة',
      ]) {
        expect(find.text(removed), findsNothing, reason: removed);
      }
      expect(find.byType(DropdownMenu<String>), findsNothing);
      expect(find.byType(FilterChip), findsNothing);
      expect(find.byType(DataTable), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsNothing);

      expect(api.dashboardCalls, isEmpty);
    });
  }

  testWidgets('the embedded chat answers a question', (tester) async {
    final repo = FakeOosChatRepository();
    await pumpOos(
      tester,
      OOSDashboardScreen(apiClient: _TrackingApiClient(), chatRepository: repo),
      height: 1200,
    );

    await tester.enterText(find.byKey(const ValueKey('oos_chat_input')),
        'ما هي أحدث بيانات متوفرة في النظام؟');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('oos_chat_send')));
    await tester.pumpAndSettle();

    expect(repo.calls, contains('ask:ما هي أحدث بيانات متوفرة في النظام؟'));
    expect(find.text('العلامات الأكثر نقصًا هذا الشهر'), findsOneWidget);
  });
}
