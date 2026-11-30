import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/core/data/available_years.dart';
import 'package:tashil_web/core/data/result.dart';
import 'package:tashil_web/core/network/api_client.dart';
import 'package:tashil_web/core/theme/app_theme.dart';
import 'package:tashil_web/features/sell_in_returns/data/sell_in_returns_repository.dart';
import 'package:tashil_web/features/sell_in_returns/domain/sell_in_returns_models.dart';
import 'package:tashil_web/features/sell_in_returns/presentation/screens/sell_in_returns_screen.dart';

class _ReversalsRepo implements SellInReturnsRepository {
  _ReversalsRepo(this.reversalsValueEgp);

  final double reversalsValueEgp;

  @override
  Future<Result<SellInReturnsReport>> load(SellInReturnsQuery q,
      {bool forceRefresh = false}) async {
    final cell = SellInReturnsCell(
      grossValueEgp: 100000,
      returnsValueEgp: 7132.7,
      returnsQty: 7,
      netValueEgp: 92867.3,
      returnPctOfGross: 7.1,
      reversalsValueEgp: reversalsValueEgp,
    );
    return Success(
      SellInReturnsReport(
        year: 2026,
        months: const [6],
        kpis: SellInReturnsKpis(
          returnsValueEgp: 7132.7,
          returnsQty: 7,
          grossValueEgp: 100000,
          netValueEgp: 92867.3,
          returnPctOfGross: 7.1,
          reversalsValueEgp: reversalsValueEgp,
          focusMonth: 6,
        ),
        monthly: const [
          SellInReturnsMonthPoint(
              monthNum: 6, monthAr: 'يونيو', monthEn: 'Jun'),
        ],
        branches: [
          SellInReturnsBranchRow(
            branchKey: 'b1',
            branchName: 'فرع QA تجريبي',
            byMonth: {6: cell},
            total: cell,
          ),
        ],
        columnTotals: {6: cell},
        grandTotal: cell,
        filterOptions: const SellInReturnsFilterOptions(years: [2026]),
      ),
    );
  }
}

Future<void> _pump(WidgetTester tester, double reversals) async {
  tester.view.physicalSize = const Size(1440, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  AvailableYears.setForTest(
      const YearOptions(years: [2026], defaultYear: 2026));
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(
        body: SellInReturnsScreen(
          apiClient: ApiClient(),
          repository: _ReversalsRepo(reversals),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  const subtitleKey = ValueKey('returns_kpi_subtitle_قيمة المرتجعات');

  testWidgets(
      'shows إلغاء فواتير note under the returns KPI when reversals exist',
      (tester) async {
    await _pump(tester, 1561033.2);
    final text = tester.widget<Text>(find.byKey(subtitleKey)).data ?? '';
    expect(text, contains('مجموع قيم المرتجع'));
    expect(text, contains('إلغاء فواتير'));
    expect(text, contains('غير محتسبة'));
  });

  testWidgets('hides the إلغاء فواتير note when there are no reversals',
      (tester) async {
    await _pump(tester, 0);
    final text = tester.widget<Text>(find.byKey(subtitleKey)).data ?? '';
    expect(text, 'مجموع قيم المرتجع (موجب للعرض)');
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
    expect(withField.kpis.reversalsValueEgp, 12.5);
    expect(withField.grandTotal.reversalsValueEgp, 3);
    expect(withField.monthly.single.reversalsValueEgp, 4.5);
    expect(withField.columnTotals[6]!.reversalsValueEgp, 1.5);

    final legacy = SellInReturnsReport.fromJson({
      'kpis': {'returns_value_egp': 5},
    });
    expect(legacy.kpis.reversalsValueEgp, 0);
    expect(legacy.grandTotal.reversalsValueEgp, 0);
  });
}
