import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/core/utils/cost_coverage.dart';
import 'package:tashil_web/features/cpfr_replenishment/domain/cpfr_models.dart';

void main() {
  test('cost coverage label names the months the margin covers', () {
    expect(costCoverageLabel('2026-08', '2026-10'), 'يغطي أغسطس–أكتوبر 2026');
    expect(costCoverageLabel('2026-08', '2026-08'), 'يغطي أغسطس 2026');
    expect(costCoverageLabel('2025-12', '2026-02'), 'يغطي ديسمبر 2025–فبراير 2026');
    expect(costCoverageLabel('', ''), '');
  });

  test('CPFR months without costed Sell-Out show no margin', () {
    final jan = ReconciliationMonthModel.fromJson({
      'year': 2026,
      'month_num': 1,
      'has_actual_sell_out': true,
      'sell_in_cases': 10,
      'sell_in_value_egp': 1000,
      'chain_gross_margin_egp': -2460000,
      'cost_available': false,
    });
    expect(jan.marginKnown, isFalse);
    final legacy = ReconciliationMonthModel.fromJson({
      'year': 2026,
      'month_num': 8,
      'has_actual_sell_out': true,
      'sell_in_cases': 10,
      'sell_in_value_egp': 1000,
      'sell_out_value_with_cost_egp': 500,
    });
    expect(legacy.marginKnown, isTrue);
    final s = CPFRPeriodSummaryModel.fromJson({'chain_margin_from': '2026-08', 'chain_margin_to': '2026-10'});
    expect(s.chainMarginFrom, '2026-08');
    expect(s.chainMarginTo, '2026-10');
  });
}
