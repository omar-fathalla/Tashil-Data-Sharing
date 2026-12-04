import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tashil_web/core/data/available_years.dart';
import 'package:tashil_web/core/network/api_client.dart';
import 'package:tashil_web/core/network/backend_http.dart';
import 'package:tashil_web/core/theme/app_theme.dart';
import 'package:tashil_web/features/executive_dashboard/presentation/screens/executive_screen.dart';

/// A slow /sell-in/years answer (cold backend) must not hold the Executive
/// Dashboard on a bare progress bar until its 12 s timeout: the KPIs load
/// after [ExecutiveScreen.yearsWait], and reload once if the data's default
/// year differs from the fallback.
void main() {
  testWidgets('slow years list: KPIs load after yearsWait, then follow the data default year',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    BackendHttp.cache.clear();
    AvailableYears.resetForTest();

    final fallbackYear = AvailableYears.current.defaultYear;
    final dataYear = fallbackYear - 1;
    final kpiYears = <String>[];

    await http.runWithClient(() async {
      final api = ApiClient(tenantId: 'tenant-years-wait', authToken: 't', allowMockFallback: false);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(body: ExecutiveScreen(apiClient: api)),
      ));

      await tester.pump(ExecutiveScreen.yearsWait - const Duration(milliseconds: 500));
      expect(kpiYears, isEmpty, reason: 'a fast years answer is still waited for');

      await tester.pump(const Duration(seconds: 1));
      expect(kpiYears, isNotEmpty, reason: 'KPIs must not wait for the full years timeout');
      expect(kpiYears.first, startsWith('$fallbackYear-'));

      await tester.pump(const Duration(seconds: 8));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async {
          final path = req.url.path;
          if (path.endsWith('/api/v1/sell-in/years')) {
            await Future<void>.delayed(const Duration(seconds: 6));
            return http.Response('{"years":[$dataYear],"default_year":$dataYear}', 200);
          }
          if (path.endsWith('/api/v1/analytics/executive-summary')) {
            kpiYears.add(req.url.queryParameters['start_date'] ?? '');
          }
          return http.Response('{}', 200);
        }));

    expect(AvailableYears.current.defaultYear, dataYear);
    expect(kpiYears.last, startsWith('$dataYear-'),
        reason: 'the dashboard follows the data default year once it arrives');
  });
}
