// Invoice reversals (إلغاء فواتير مكررة) are not returns: the returns KPI says so when they
// exist, and older payloads without the field still parse.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/core/data/app_cache.dart';
import 'package:tashil_web/core/design/components/tashil_money_text.dart';
import 'package:tashil_web/core/network/api_client.dart';
import 'package:tashil_web/core/theme/app_theme.dart';
import 'package:tashil_web/features/sell_in_returns/domain/sell_in_returns_models.dart';
import 'package:tashil_web/features/sell_in_returns/presentation/screens/sell_in_returns_screen.dart';

import 'support/returns_fixture.dart';

Future<void> _pump(WidgetTester tester, double reversals) async {
  tester.view.physicalSize = const Size(1440, 3200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  AppCache.clear();
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(
        body: SellInReturnsScreen(
          apiClient: ApiClient(),
          repository: ReturnsFixtureRepo(rows: [
            RetRow(
                year: 2026,
                month: 6,
                branchName: 'فرع تجريبي',
                gross: 100000,
                returns: 7132.7,
                qty: 7,
                reversals: reversals),
          ]),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  const noteKey = ValueKey('returns_kpi_returns_note');

  testWidgets('returns KPI notes reversals that are not counted as returns', (tester) async {
    await _pump(tester, 1561033.2);
    final text = tester.widget<Text>(find.byKey(noteKey)).data ?? '';
    expect(text, contains('إلغاء فواتير مكررة'));
    expect(text, contains(TashilMoneyText.format(1561033.2)));
    expect(text, contains('مش محسوبة كمرتجع'));
    final value = tester.widget<TashilMoneyText>(find.byKey(const ValueKey('returns_kpi_returns_value')));
    expect(value.amount, 7132.7, reason: 'reversals never inflate returns');
  });

  testWidgets('no reversal note when there are none', (tester) async {
    await _pump(tester, 0);
    expect(tester.widget<Text>(find.byKey(noteKey)).data, '7 كرتونة');
    expect(find.textContaining('إلغاء فواتير'), findsNothing);
  });

  test('reversals_value_egp parses and defaults to 0 for older payloads', () {
    final withField = SellInReturnsReport.fromJson({
      'kpis': {'reversals_value_egp': 12.5},
      'grand_total': {'reversals_value_egp': 3},
      'monthly': [
        {'month_num': 6, 'reversals_value_egp': 4.5}
      ],
      'column_totals': {
        '6': {'reversals_value_egp': 1.5}
      },
    });
    expect(withField.kpis.cell.reversalsValueEgp, 12.5);
    expect(withField.grandTotal.reversalsValueEgp, 3);
    expect(withField.monthly.single.cell.reversalsValueEgp, 4.5);
    expect(withField.columnTotals[6]!.reversalsValueEgp, 1.5);

    final legacy = SellInReturnsReport.fromJson({
      'kpis': {'returns_value_egp': 5},
    });
    expect(legacy.kpis.cell.reversalsValueEgp, 0);
    expect(legacy.grandTotal.reversalsValueEgp, 0);
  });

  test('parses the envelope: null rates, options, applied filters, thresholds', () {
    final r = SellInReturnsReport.fromJson({
      'year': 2026,
      'months': [1, 2],
      'kpis': {
        'gross_value_egp': 0,
        'returns_value_egp': 40,
        'return_pct_of_gross': null,
        'mom_change_pct': null,
        'focus_partial': true
      },
      'branches': [
        {
          'branch_key': 'b1',
          'branch_name': 'فرع',
          'by_month': {
            '2': {'gross_value_egp': 10, 'return_pct_of_gross': 5}
          }
        }
      ],
      'available_years': [2025, 2026],
      'available_months': [1, 2],
      'chains': [
        {'key': 'fathalla', 'display_name': 'أسواق فتح الله'}
      ],
      'product_groups': [
        {'key': 'منظفات', 'name': 'منظفات'}
      ],
      'applied_filters': {'month': 2, 'chain': 'fathalla', 'branch': 'b1', 'product': '', 'product_group': ''},
      'thresholds': {'warning_pct': 5, 'error_pct': 10},
      'unallocated': {
        'rows': 3,
        'total': {'returns_value_egp': 7}
      },
    });
    expect(r.kpis.cell.returnPctOfGross, isNull);
    expect(r.kpis.momChangePct, isNull);
    expect(r.kpis.focusPartial, isTrue);
    expect(r.branches.single.byMonth[2]!.returnPctOfGross, 5);
    expect(r.branches.single.byMonth[1], isNull, reason: 'missing month stays missing');
    expect(r.chains.single.name, 'أسواق فتح الله');
    expect(r.applied.month, 2);
    expect(r.applied.branch, 'b1');
    expect(r.errorPct, 10);
    expect(r.unallocated.rows, 3);
    expect(r.isEmpty, isFalse);
  });
}
