// v183 visual consistency: centered name columns, KPI even fill, مسحوب
// chip no-wrap, Pricing short title, PM→Store Matrix nav, cleanliness
// contract (open warnings alone do not lower the gauge — backend critical-only).
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/core/network/api_client.dart';
import 'package:tashil_web/core/theme/app_theme.dart';
import 'package:tashil_web/core/design/components/tashil_status_tag.dart';
import 'package:tashil_web/core/widgets/m3_equal_height_grid.dart';
import 'package:tashil_web/core/design/components/tashil_kpi_card.dart';
import 'package:tashil_web/core/widgets/m3_table_text.dart';
import 'package:tashil_web/core/widgets/m3_wrap_text.dart';
import 'package:tashil_web/features/data_quality/data/data_quality_repository.dart';
import 'package:tashil_web/features/data_quality/presentation/screens/data_quality_screen.dart';
import 'package:tashil_web/features/navigation/presentation/app_shell.dart';
import 'package:tashil_web/features/pricing_compliance/presentation/screens/pricing_compliance_screen.dart';
import 'package:tashil_web/features/product_master/presentation/screens/product_master_screen.dart';
import 'package:tashil_web/features/store_benchmark/presentation/screens/store_matrix_screen.dart';

import 'errors_m3_support.dart' as errors_support;
import 'pricing_m3_support.dart' as pricing_support;
import 'support/product_master_m3_support.dart';
import 'support/real_fonts.dart';

void main() {
  ignoreGoogleFontLoadErrors();
  setUpAll(() async {
    await loadRealCairoFont();
    await loadProductMasterFonts();
    await pricing_support.loadPricingFonts();
    await errors_support.loadErrorsFonts();
  });

  group('M3KpiGridColumns.forWidthAndCount', () {
    test('3 cards fill one row at ≥960; 5 cards use 3+2 not 4+1', () {
      expect(M3KpiGridColumns.forWidthAndCount(1030, 3), 3);
      expect(M3KpiGridColumns.forWidthAndCount(1030, 4), 4);
      expect(M3KpiGridColumns.forWidthAndCount(1030, 5), 3);
      expect(M3KpiGridColumns.forWidthAndCount(700, 5), 2);
      expect(M3KpiGridColumns.forWidthAndCount(400, 5), 1);
    });
  });

  group('M3TableText / M3WrapText defaults', () {
    testWidgets('shared table text defaults to center + maxLines 3',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                M3TableText('اسم صنف طويل للتحقق'),
                M3WrapText('فرع طويل للتحقق'),
              ],
            ),
          ),
        ),
      );
      final table = tester.widget<M3TableText>(find.byType(M3TableText));
      expect(table.textAlign, TextAlign.center);
      expect(table.maxLines, 3);
      expect(M3TableText.headingAlignment, MainAxisAlignment.center);

      final wrap = tester.widget<M3WrapText>(find.byType(M3WrapText).last);
      expect(wrap.textAlign, TextAlign.center);
      expect(wrap.maxLines, 3);
    });
  });

  testWidgets('Pricing page title is short one-line «Pricing & Promos»',
      (tester) async {
    await pricing_support.pumpPricing(
      tester,
      PricingComplianceScreen(apiClient: pricing_support.PricingShotApiClient()),
      width: 1280,
    );
    expect(find.text('الأسعار والعروض'), findsOneWidget);
    expect(find.textContaining('Pricing & Promo Compliance'), findsNothing);
  });

  testWidgets('Product Master type chip and «مسحوب» caption stay one line (no مسحو/ب clip)',
      (tester) async {
    final errors = await pumpProductMaster(
      tester,
      width: 1280,
      height: 2400,
      withSidebar: true,
    );
    expect(errors, isEmpty);

    // Type chip («عادي» / «عرض») and the «مسحوب» caption under it stay one line.
    final chip = find.byKey(const ValueKey('pm_row_type_chip_FGCL-0550-0001'));
    expect(tester.widget(chip), isA<TashilStatusTag>());
    for (final f in [
      find.descendant(of: chip, matching: find.text('عادي')),
      find.byKey(const ValueKey('pm_row_pull_FGCL-0550-0001')),
    ]) {
      final text = tester.widget<Text>(f);
      expect(text.maxLines, 1);
      final para = tester.renderObject<RenderParagraph>(
          find.descendant(of: f, matching: find.byType(RichText)));
      expect(para.didExceedMaxLines, isFalse);
      expect(para.size.height, lessThan(28));
    }
    expect(find.text('مسحوب'), findsWidgets);
  });

  testWidgets('cleanliness counts every open issue row (warnings too)',
      (tester) async {
    // Live: 75 open unknown_item warnings showed 100.0% because the gauge
    // only subtracted critical rows. It now uses issue_rows.
    await errors_support.pumpErrors(
      tester,
      DataQualityScreen(
        dataSource: errors_support.ErrorsShotSource(
          sum: const DataQualitySummary(
            types: [],
            totalRows: 1974,
            criticalRows: 0,
            issueRows: 75,
            cleanlinessPct: 96.2,
            open: 75,
            resolved: 0,
            ignored: 0,
          ),
          list: const [],
        ),
        pollInterval: const Duration(hours: 1),
      ),
      width: 1280,
    );
    expect(find.text('96.2%'), findsOneWidget);
    expect(find.text('100.0%'), findsNothing);
    expect(find.text('75 صف بأخطاء مفتوحة'), findsOneWidget);
    final card = tester.widget<TashilKpiCard>(
      find.byKey(const ValueKey('dq_cleanliness_card')),
    );
    expect(card.tooltip, contains('كل الأخطاء المفتوحة'));
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('dq_value_open'))).data,
      '75',
    );
  });

  testWidgets('summary without issue_rows never shows 100% beside open issues',
      (tester) async {
    await errors_support.pumpErrors(
      tester,
      DataQualityScreen(
        dataSource: errors_support.ErrorsShotSource(
          sum: const DataQualitySummary(
            types: [],
            totalRows: 1974,
            criticalRows: 0,
            cleanlinessPct: 100,
            open: 80,
          ),
          list: const [],
        ),
        pollInterval: const Duration(hours: 1),
      ),
      width: 1280,
    );
    expect(find.text('100.0%'), findsNothing);
    expect(find.text('محتاجة فحص جديد — 80 مفتوحة'), findsOneWidget);
  });

  testWidgets(
      'AppShell: Product Master → Store Matrix sidebar tap switches page',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 1024);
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
        apiClient: ApiClient(),
        activeTenant: 'adeco',
        onTenantChanged: (_) {},
      ),
    ));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('كارتة الأصناف'));
    await tester.tap(find.text('كارتة الأصناف'));
    await tester.pumpAndSettle();
    expect(find.byType(ProductMasterScreen), findsOneWidget);

    // Direct jump to Store Matrix (the failure path: previously needed
    // visiting another page first when PM overflow stole sidebar hits).
    await tester.ensureVisible(find.text('مصفوفة الفروع'));
    await tester.tap(find.text('مصفوفة الفروع'));
    await tester.pumpAndSettle();
    expect(find.byType(StoreMatrixScreen), findsOneWidget);
    expect(
      find.descendant(of: find.byType(StoreMatrixScreen), matching: find.text('مصفوفة الفروع')),
      findsOneWidget,
    );
  });
}
