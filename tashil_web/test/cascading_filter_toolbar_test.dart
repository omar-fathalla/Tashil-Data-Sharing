import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/core/design/components/tashil_filter_chip_group.dart';
import 'package:tashil_web/core/theme/app_theme.dart';
import 'package:tashil_web/features/sell_out_analytics/presentation/widgets/cascading_filter_toolbar.dart';

void main() {
  group('CascadingFilterToolbar Widget & Layout Tests', () {
    testWidgets('renders all filter controls, search field, date range, and export buttons', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      bool excelExported = false;
      bool pdfExported = false;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: SingleChildScrollView(
              child: CascadingFilterToolbar(
                selectedChain: null,
                selectedStoreId: null,
                selectedCategory: null,
                selectedDateRange: null,
                searchQuery: '',
                onChainChanged: (_) {},
                onStoreChanged: (_) {},
                onCategoryChanged: (_) {},
                onDateRangeChanged: (_) {},
                onSearchChanged: (_) {},
                onExportExcel: () => excelExported = true,
                onExportPdf: () => pdfExported = true,
              ),
            ),
          ),
        ),
      );

      // Verify controls exist
      expect(find.byKey(const ValueKey('sellout_date_range_chip')), findsOneWidget);
      expect(find.byKey(const ValueKey('export_excel_button')), findsOneWidget);
      expect(find.byKey(const ValueKey('export_pdf_button')), findsOneWidget);
      expect(find.text('ابحث بالصنف أو الباركود'), findsOneWidget);
      // DropdownMenu also lays out its entries offstage for sizing.
      expect(find.text('كل السلاسل'), findsWidgets);

      // Tap export buttons to ensure callbacks fire
      await tester.tap(find.byKey(const ValueKey('export_excel_button')));
      await tester.pump();
      expect(excelExported, isTrue);

      await tester.tap(find.byKey(const ValueKey('export_pdf_button')));
      await tester.pump();
      expect(pdfExported, isTrue);
    });

    testWidgets('verifies Date Range and Export buttons are on the same vertical row in wide view', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: SingleChildScrollView(
              child: CascadingFilterToolbar(
                selectedChain: null,
                selectedStoreId: null,
                selectedCategory: null,
                selectedDateRange: null,
                searchQuery: '',
                onChainChanged: (_) {},
                onStoreChanged: (_) {},
                onCategoryChanged: (_) {},
                onDateRangeChanged: (_) {},
                onSearchChanged: (_) {},
                onExportExcel: () {},
                onExportPdf: () {},
              ),
            ),
          ),
        ),
      );

      final dateRangeTop = tester.getTopLeft(find.byKey(const ValueKey('sellout_date_range_chip'))).dy;
      final excelButtonTop = tester.getTopLeft(find.byKey(const ValueKey('export_excel_button'))).dy;
      final pdfButtonTop = tester.getTopLeft(find.byKey(const ValueKey('export_pdf_button'))).dy;

      // Both Date Range and Export buttons must be on the exact same row (same vertical dy offset)
      expect((dateRangeTop - excelButtonTop).abs(), lessThanOrEqualTo(1.0));
      expect((excelButtonTop - pdfButtonTop).abs(), lessThanOrEqualTo(1.0));
    });

    testWidgets('toolbar uses chip groups and choice buttons instead of dropdowns', (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: SingleChildScrollView(
              child: CascadingFilterToolbar(
                selectedChain: null,
                selectedStoreId: null,
                selectedCategory: null,
                selectedDateRange: null,
                searchQuery: '',
                onChainChanged: (_) {},
                onStoreChanged: (_) {},
                onCategoryChanged: (_) {},
                onDateRangeChanged: (_) {},
                onSearchChanged: (_) {},
                onExportExcel: () {},
                onExportPdf: () {},
              ),
            ),
          ),
        ),
      );

      // No dropdowns: chain = chip group, branch/category = choice buttons.
      expect(find.byType(DropdownButton<String?>), findsNothing);
      expect(find.byType(DropdownMenu<String?>), findsNothing);
      expect(find.byType(MenuAnchor), findsNothing);
      expect(find.byType(TashilFilterChipGroup<String>), findsOneWidget);
      expect(find.byKey(const ValueKey('sellout_store_dropdown')), findsOneWidget);
      expect(
          find.byKey(const ValueKey('sellout_category_dropdown')), findsOneWidget);
    });

    testWidgets('chain chips are Arabic-only (Beet El-Gomla and Institutions)', (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: SingleChildScrollView(
              child: CascadingFilterToolbar(
                selectedChain: null,
                selectedStoreId: null,
                selectedCategory: null,
                selectedDateRange: null,
                searchQuery: '',
                onChainChanged: (_) {},
                onStoreChanged: (_) {},
                onCategoryChanged: (_) {},
                onDateRangeChanged: (_) {},
                onSearchChanged: (_) {},
                onExportExcel: () {},
                onExportPdf: () {},
              ),
            ),
          ),
        ),
      );

      // Verify single-language (Arabic) names without parentheses
      expect(find.text('بيت الجملة'), findsWidgets);
      expect(find.text('المؤسسات'), findsWidgets);
      expect(find.text('Beet El-Gomla (بيت الجملة)'), findsNothing);
      expect(find.text('Institutions (قطاع المؤسسات)'), findsNothing);
    });

    testWidgets('tapping barcode camera scanner button opens BarcodeScannerDialog and detects barcode', (WidgetTester tester) async {
      String searchedBarcode = '';

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: SingleChildScrollView(
              child: CascadingFilterToolbar(
                selectedChain: null,
                selectedStoreId: null,
                selectedCategory: null,
                selectedDateRange: null,
                searchQuery: '',
                onChainChanged: (_) {},
                onStoreChanged: (_) {},
                onCategoryChanged: (_) {},
                onDateRangeChanged: (_) {},
                onSearchChanged: (val) => searchedBarcode = val,
                onExportExcel: () {},
                onExportPdf: () {},
              ),
            ),
          ),
        ),
      );

      // Scanner button should be present in the search field
      final scannerButton = find.byKey(const ValueKey('barcode_camera_scanner_button'));
      expect(scannerButton, findsOneWidget);

      // Tap scanner button to open dialog
      await tester.tap(scannerButton);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Barcode dialog should be displayed with manual barcode entry (no demo barcodes)
      expect(find.text('امسح الباركود'), findsOneWidget);
      expect(find.byKey(const ValueKey('scanner_simulate_capture_button')), findsNothing);
      expect(find.text('Quick Scan Catalog Barcodes:'), findsNothing);

      await tester.enterText(find.byKey(const ValueKey('scanner_manual_barcode_field')), '99069570');
      await tester.tap(find.byKey(const ValueKey('scanner_manual_submit_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();

      // Verify barcode was populated into search
      expect(searchedBarcode, equals('99069570'));
    });
  });

  group('TDS-19 branch picker counts real branches only', () {
    const unallocated = {'id': 'fat_unallocated', 'name': 'غير موزع على فرع'};

    List<Map<String, String>> realBranches(int n) => [
          for (var i = 1; i <= n; i++)
            {'id': 'syn_branch_$i', 'name': 'فرع اختبار رقم $i'},
        ];

    Future<void> pump(
      WidgetTester tester,
      List<Map<String, String>> stores, {
      String chain = 'fathalla',
    }) async {
      tester.view.physicalSize = const Size(1280, 4000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: SingleChildScrollView(
              child: CascadingFilterToolbar(
                selectedChain: chain,
                selectedStoreId: null,
                selectedCategory: null,
                selectedDateRange: null,
                searchQuery: '',
                chainStoresOverride: {chain: stores},
                onChainChanged: (_) {},
                onStoreChanged: (_) {},
                onCategoryChanged: (_) {},
                onDateRangeChanged: (_) {},
                onSearchChanged: (_) {},
                onExportExcel: () {},
                onExportPdf: () {},
              ),
            ),
          ),
        ),
      );
    }

    Future<void> openDialog(WidgetTester tester) async {
      await tester.tap(find.byKey(const ValueKey('sellout_store_dropdown')));
      await tester.pumpAndSettle();
    }

    testWidgets('35 real branches + fat_unallocated: label and dialog say 35, '
        'pseudo-branch stays selectable and sorts last', (tester) async {
      // Pseudo-branch deliberately first in the input to prove the sort.
      await pump(tester, [unallocated, ...realBranches(35)]);

      expect(find.text('كل الفروع (35)'), findsOneWidget);
      expect(find.text('كل الفروع (36)'), findsNothing);

      await openDialog(tester);
      expect(find.text('كل الفروع (35)'), findsNWidgets(2),
          reason: 'button label + dialog «all» row');
      expect(find.text('كل الفروع (36)'), findsNothing);

      final pseudo =
          find.byKey(const ValueKey('tashil_choice_fat_unallocated'));
      expect(pseudo, findsOneWidget, reason: 'row stays in the list');
      expect(find.text('غير موزع على فرع'), findsOneWidget);
      final pseudoY = tester.getTopLeft(pseudo).dy;
      for (var i = 1; i <= 35; i++) {
        final row = find.byKey(ValueKey('tashil_choice_syn_branch_$i'));
        expect(row, findsOneWidget);
        expect(tester.getTopLeft(row).dy, lessThan(pseudoY),
            reason: 'real branch $i sits above the pseudo-branch');
      }
    });

    testWidgets('selecting the pseudo-branch still reports its id',
        (tester) async {
      String? picked;
      tester.view.physicalSize = const Size(1280, 4000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: SingleChildScrollView(
              child: CascadingFilterToolbar(
                selectedChain: 'fathalla',
                selectedStoreId: null,
                selectedCategory: null,
                selectedDateRange: null,
                searchQuery: '',
                chainStoresOverride: {
                  'fathalla': [...realBranches(35), unallocated],
                },
                onChainChanged: (_) {},
                onStoreChanged: (id) => picked = id,
                onCategoryChanged: (_) {},
                onDateRangeChanged: (_) {},
                onSearchChanged: (_) {},
                onExportExcel: () {},
                onExportPdf: () {},
              ),
            ),
          ),
        ),
      );
      await openDialog(tester);
      await tester
          .tap(find.byKey(const ValueKey('tashil_choice_fat_unallocated')));
      await tester.pumpAndSettle();
      expect(picked, 'fat_unallocated');
    });

    testWidgets('no pseudo-branch: count is unchanged (35)', (tester) async {
      await pump(tester, realBranches(35));
      expect(find.text('كل الفروع (35)'), findsOneWidget);
      await openDialog(tester);
      expect(find.text('كل الفروع (35)'), findsNWidgets(2));
      expect(find.byKey(const ValueKey('tashil_choice_fat_unallocated')),
          findsNothing);
    });

    testWidgets('only the pseudo-branch: count 0, no crash', (tester) async {
      // Another chain than fathalla: that one falls back to the 34 built-in
      // branches when the override has fewer than 10 stores.
      await pump(tester, [unallocated], chain: 'carrefour');
      expect(tester.takeException(), isNull);
      expect(find.text('كل الفروع (0)'), findsOneWidget);
      await openDialog(tester);
      expect(tester.takeException(), isNull);
      expect(find.text('كل الفروع (0)'), findsNWidgets(2));
      expect(find.byKey(const ValueKey('tashil_choice_fat_unallocated')),
          findsOneWidget);
    });
  });
}
