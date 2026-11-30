// Sell-In rows show the Product Master (official) name as the primary text; the file's own name is
// secondary (tooltip). Rows without a confirmed match keep the file name.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tashil_web/core/network/api_client.dart';
import 'package:tashil_web/core/theme/app_theme.dart';
import 'package:tashil_web/features/product_master/presentation/screens/product_master_screen.dart';
import 'package:tashil_web/features/sell_out_analytics/presentation/screens/sell_in_explorer_screen.dart';

import 'support/real_fonts.dart';

const _official = 'عرض شرنك فيبا بلس + 3 كجم - 3 مجموعة';
const _fileName = 'شرنك فيبا بلس 3 كجم × 3';

Map<String, dynamic> _row(String id, Map<String, dynamic> extra) => {
      'record_id': id,
      'batch_id': 'b',
      'source_filename': 'in26.xlsx',
      'tenant_id': 'tenant-adeco',
      'retailer_chain': 'fathalla',
      'year': 2026,
      'month_num': 3,
      'month_ar': 'مارس',
      'governorate': 'الاسكندرية',
      'item_code': 'PRHC-0003-0009',
      'barcode': '6223000239438',
      'brand': 'فيبا',
      'sub_category': 'منظفات',
      'item_name': _fileName,
      'units_per_carton': 3,
      'net_qty_cases': 2.0,
      'net_value_egp': 1040.58,
      'gross_value_incl_vat_egp': 1186.26,
      'vat_amount_egp': 145.68,
      'pricing_wave_status': 'current_list',
      ...extra,
    };

MockClient _client() => MockClient((req) async {
      Object? body;
      if (req.url.path.endsWith('/api/v1/analytics/sell-in-records')) {
        final records = [
          _row('r0',
              {'official_item_name': _official, 'item_match_status': 'exact'}),
          _row('r1', {
            'item_code': 'PRPC-0500-0099',
            'item_name': 'صنف غير موجود في القائمة',
            'item_match_status': 'suggested',
            'suggested_item_code': 'PRHC-0700-0011',
            'suggested_item_name': 'اسم مقترح',
            'pricing_wave_status': 'unmatched',
          }),
        ];
        body = {
          'records': records,
          'total_count': records.length,
          'total_value_egp': 1.0,
          'total_cases': 1.0,
          'total_weight_tons': 1.0,
          'total_expected_egp': 0.0,
        };
      } else if (req.url.path.endsWith('/api/v1/analytics/cpfr')) {
        body = {'monthly_reconciliation': [], 'inventory_and_po_items': []};
      } else if (req.url.path.endsWith('/api/v1/ingest/archive')) {
        body = {'tenant_id': 'tenant-adeco', 'total_count': 0, 'files': []};
      }
      if (body == null) return http.Response('not found', 404);
      return http.Response.bytes(utf8.encode(jsonEncode(body)), 200,
          headers: {'content-type': 'application/json; charset=utf-8'});
    });

void main() {
  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    await loadRealCairoFont();
  });

  group('SellInRecordItem naming', () {
    test('official name is primary and the file name is kept as secondary', () {
      final r = SellInRecordItem.fromJson(_row('a',
          {'official_item_name': _official, 'item_match_status': 'exact'}));
      expect(r.displayItemName, _official);
      expect(r.hasDistinctFileItemName, isTrue);
      expect(r.itemNameTooltip, contains(_official));
      expect(r.itemNameTooltip, contains('الاسم في الملف: $_fileName'));
    });

    test('same name (ignoring spacing) shows no secondary text', () {
      final r = SellInRecordItem.fromJson(_row('a', {
        'official_item_name': '  $_fileName ',
        'item_match_status': 'exact',
      }));
      expect(r.hasDistinctFileItemName, isFalse);
      expect(r.itemNameTooltip, _fileName);
    });

    test('no official name falls back to the file name; older backends parse',
        () {
      final r = SellInRecordItem.fromJson(_row('a', {}));
      expect(r.displayItemName, _fileName);
      expect(r.hasDistinctFileItemName, isFalse);
      expect(r.itemMatchStatus, '');
    });

    test('an unconfirmed candidate is labelled and never shown as the name',
        () {
      final r = SellInRecordItem.fromJson(_row('a', {
        'item_match_status': 'suggested',
        'suggested_item_code': 'PRHC-0700-0011',
        'suggested_item_name': 'اسم مقترح',
      }));
      expect(r.displayItemName, _fileName);
      expect(r.itemNameTooltip,
          contains('مطابقة مقترحة غير مؤكدة: PRHC-0700-0011 - اسم مقترح'));
    });
  });

  testWidgets(
      'Sell-In table shows the official name with the file name in the tooltip',
      (tester) async {
    await http.runWithClient(() async {
      tester.view.physicalSize = const Size(1030, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light(),
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
              body: SellInExplorerScreen(
                  apiClient: ApiClient(tenantId: 'tenant-adeco'))),
        ),
      ));
      await tester.pumpAndSettle();

      final names = find.byKey(const ValueKey('sellin_record_item_name'));
      expect(names, findsNWidgets(2));
      expect(tester.widget<Text>(names.at(0)).data, _official);
      expect(find.text(_fileName), findsNothing);
      final tip = tester.widget<Tooltip>(
          find.ancestor(of: names.at(0), matching: find.byType(Tooltip)).first);
      expect(tip.message, contains('الاسم في الملف: $_fileName'));

      expect(tester.widget<Text>(names.at(1)).data, 'صنف غير موجود في القائمة');
      final tip2 = tester.widget<Tooltip>(
          find.ancestor(of: names.at(1), matching: find.byType(Tooltip)).first);
      expect(tip2.message, contains('مطابقة مقترحة غير مؤكدة'));
      expect(tester.takeException(), isNull);
    }, _client);
  });

  Future<void> openCard(WidgetTester tester, {String? fileItemName}) async {
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const item = ProductMasterItemModel(
      serialNo: 1,
      itemCode: 'PRHC-0003-0009',
      itemCodePrefix: 'PRHC',
      erpPrefix: 'PRHC',
      departmentAr: 'قسم',
      officialName: _official,
      barcode: '6223000239438',
      category: 'منظفات',
      brand: 'فيبا',
      packagingType: 'شرينك',
      unitsPerCarton: 3,
      unitPriceExclVat: 100,
      vatRate: 0.14,
      unitPriceInclVat: 114,
      cartonPriceExclVat: 300,
      cartonPriceInclVat: 342,
      invoiceDiscountPct: 10.0,
      extraDiscountPct: 0.0,
      netUnitInvoiceCost: 100,
      netCartonInvoiceCost: 300,
      priceChangeDirection: 'same',
      itemType: 'عرض',
      isActiveInChains: false,
    );
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light(),
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => ProductMasterScreen.showProductIdCardModal(
                context,
                apiClient: ApiClient(tenantId: 'tenant-adeco'),
                item: item,
                fileItemName: fileItemName,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets(
      'item card shows the official name and the file name as secondary text',
      (tester) async {
    await openCard(tester, fileItemName: _fileName);
    expect(find.text('الاسم الرسمي للصنف'), findsOneWidget);
    expect(find.byKey(const ValueKey('product_id_card_file_name')),
        findsOneWidget);
    expect(find.text('الاسم في ملف الـ Sell-In: $_fileName'), findsOneWidget);
  });

  testWidgets('item card has no file-name line when the names match',
      (tester) async {
    await openCard(tester);
    expect(
        find.byKey(const ValueKey('product_id_card_file_name')), findsNothing);
  });
}
