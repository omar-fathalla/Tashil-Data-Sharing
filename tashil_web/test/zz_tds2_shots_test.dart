// Writes TDS-2 PNGs when TASHIL_SHOTS_DIR is set. Made-up fixture data only.
import 'dart:io';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:tashil_web/core/network/api_client.dart';
import 'package:tashil_web/core/theme/app_theme.dart';
import 'package:tashil_web/features/auth/presentation/widgets/security_guard.dart';
import 'package:tashil_web/features/customer_registry/data/customer_registry_repository.dart';
import 'package:tashil_web/features/customer_registry/presentation/pending_customers_screen.dart';
import 'package:tashil_web/features/pricing_compliance/presentation/screens/pricing_compliance_screen.dart';
import 'package:tashil_web/features/sellin_assist/data/sellin_assist_repository.dart';
import 'package:tashil_web/features/sellin_assist/presentation/sellin_assist_screen.dart';

import 'support/product_master_m3_support.dart' show ignoreGoogleFontLoadErrors;

class _AssistStub implements SellInAssistDataSource {
  @override
  Future<List<AssistSuggestion>> list({String status = 'pending'}) async =>
      const [
        AssistSuggestion(
          id: 's1',
          kind: 'customer_chain',
          status: 'pending',
          filename: 'sellin.xlsx',
          customerNeedle: 'فرع فتح الله - سموحة',
          suggestedChain: 'fathalla',
          confidence: 0.94,
          reasonAr: 'تطابق اسم العميل مع سلسلة فتح الله',
        ),
      ];

  @override
  Future<AssistMetrics> metrics() async => const AssistMetrics(
        suggested: 1,
        approved: 0,
        rejected: 0,
        pending: 1,
        approvalRate: 0,
        approvedFragments: [],
      );

  @override
  Future<AssistSuggestion> decide(String action, String id) async =>
      throw UnimplementedError();

  @override
  Future<List<AssistSuggestion>> suggestChains({
    required List<String> customers,
    String uploadChain = '',
  }) async =>
      const [];

  @override
  Future<AssistSuggestion> suggestLayout({
    required String filename,
    List<List<String>> sample = const [],
  }) async =>
      throw UnimplementedError();
}

class _RegistryStub implements CustomerRegistryDataSource {
  @override
  Future<List<RegistryEntry>> list({
    String status = '',
    bool includeSeed = false,
  }) async =>
      const [
        RegistryEntry(
          name: 'فرع سموحة التجريبي',
          status: 'pending',
          chain: 'fathalla',
          uploadChain: 'fathalla',
        ),
      ];

  @override
  Future<RegistryDecisionResult> decide(
    String action,
    String name, {
    String chain = '',
    String aliasOf = '',
    String reason = '',
  }) async =>
      const RegistryDecisionResult(reappliedFiles: []);
}

Future<void> _capture(
  WidgetTester tester,
  String dir,
  String name,
  Size size,
  Widget child,
) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final key = GlobalKey();
  await tester.pumpWidget(
    MaterialApp(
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
        child: RepaintBoundary(
          key: key,
          child: Scaffold(body: child),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final bytes = await tester.runAsync(() async {
    final img = await boundary.toImage(pixelRatio: 1.0);
    final bd = await img.toByteData(format: ImageByteFormat.png);
    img.dispose();
    return bd;
  });
  Directory(dir).createSync(recursive: true);
  File('$dir/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  final dir = Platform.environment['TASHIL_SHOTS_DIR'] ?? '';
  if (dir.isEmpty) {
    test('shots skipped when TASHIL_SHOTS_DIR is unset', () {});
    return;
  }

  setUpAll(() {
    ignoreGoogleFontLoadErrors();
  });

  final guardApi = ApiClient(tenantId: 'tenant-unilever')
    ..currentUser = TenantUserModel.fromJson({
      'id': 'u1',
      'email': 'admin@adeco.com',
      'display_name': 'مدير أدكو',
      'tenant_id': 'tenant-adeco',
      'role': 'owner',
    });

  testWidgets('pricing desktop', (t) async {
    await _capture(t, dir, 'pricing_desktop', const Size(1440, 900),
        PricingComplianceScreen(apiClient: ApiClient()));
  });
  testWidgets('pricing mobile', (t) async {
    await _capture(t, dir, 'pricing_mobile', const Size(390, 844),
        PricingComplianceScreen(apiClient: ApiClient()));
  });
  testWidgets('sellin_assist desktop', (t) async {
    await _capture(t, dir, 'sellin_assist_desktop', const Size(1440, 900),
        SellInAssistScreen(dataSource: _AssistStub()));
  });
  testWidgets('sellin_assist mobile', (t) async {
    await _capture(t, dir, 'sellin_assist_mobile', const Size(390, 844),
        SellInAssistScreen(dataSource: _AssistStub()));
  });
  testWidgets('pending_customers desktop', (t) async {
    await _capture(t, dir, 'pending_customers_desktop', const Size(1440, 900),
        PendingCustomersScreen(dataSource: _RegistryStub()));
  });
  testWidgets('pending_customers mobile', (t) async {
    await _capture(t, dir, 'pending_customers_mobile', const Size(390, 844),
        PendingCustomersScreen(dataSource: _RegistryStub()));
  });
  testWidgets('security_guard desktop', (t) async {
    await _capture(
      t,
      dir,
      'security_guard_desktop',
      const Size(1440, 900),
      TenantSecurityGuard(
        apiClient: guardApi,
        activePortalSlug: 'unilever',
        onRedirectToAuthorizedPortal: (_) {},
        child: const SizedBox.shrink(),
      ),
    );
  });
  testWidgets('security_guard mobile', (t) async {
    await _capture(
      t,
      dir,
      'security_guard_mobile',
      const Size(390, 844),
      TenantSecurityGuard(
        apiClient: guardApi,
        activePortalSlug: 'unilever',
        onRedirectToAuthorizedPortal: (_) {},
        child: const SizedBox.shrink(),
      ),
    );
  });
}
