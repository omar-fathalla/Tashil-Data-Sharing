// TDS-14 (YoY window copy + partial prior-year label) and TDS-15 (one branch
// rule: the «غير موزع على فرع» pseudo-branch is never a branch). Pure helpers.
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/core/network/api_client.dart';
import 'package:tashil_web/core/utils/currency_formatter.dart';
import 'package:tashil_web/features/sell_out_analytics/domain/branch_growth.dart';

StoreBenchmarkItem _item(String id, String name, double rev, {int rank = 1}) => StoreBenchmarkItem(
      storeId: id,
      storeName: name,
      retailerChain: 'fathalla',
      region: '',
      tier: 'Tier A',
      totalRevenue: rev,
      totalUnits: 1,
      velocityUnitsPerDay: 0,
      rank: rank,
    );

void main() {
  final pct = CurrencyFormatter.formatSignedPct(26.1);
  const jan4 = [1, 2, 3, 4];
  const all11 = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11];

  group('TDS-14: YoY window copy', () {
    test('matched [1..4] of 11 selected months: window named + partial label', () {
      final kpi = yoyKpiSubtitleSuffixAr(pctText: pct, year: 2026, matchedMonths: jan4);
      expect(kpi, ' • نمو $pct (يناير–أبريل 2026 مقابل يناير–أبريل 2025)');
      final header = yoyRankingHeaderSuffixAr(pctText: pct, compYear: 2025, matchedMonths: jan4);
      expect(header, ' ($pct عن 2025، يناير–أبريل)');
      expect(
        partialPriorYearLabelAr(matchedMonths: jan4, selectedYearMonthCount: all11.length),
        'السنة السابقة جزئية: 4 من 11 شهر',
      );
    });

    test('matched equals selected: window named, no partial label', () {
      expect(
        yoyKpiSubtitleSuffixAr(pctText: pct, year: 2026, matchedMonths: all11),
        contains('يناير–نوفمبر 2026 مقابل يناير–نوفمبر 2025'),
      );
      expect(partialPriorYearLabelAr(matchedMonths: all11, selectedYearMonthCount: 11), isNull);
    });

    test('empty (a month or range is pinned): the old wording, no partial label', () {
      expect(
        yoyKpiSubtitleSuffixAr(pctText: pct, year: 2026, matchedMonths: const []),
        ' • نمو $pct مقارنة بالعام السابق',
      );
      expect(
        yoyRankingHeaderSuffixAr(pctText: pct, compYear: 2025, matchedMonths: const []),
        ' ($pct عن 2025)',
      );
      expect(partialPriorYearLabelAr(matchedMonths: const [], selectedYearMonthCount: 11), isNull);
    });

    test('unknown selected-year month count never flags a partial year', () {
      expect(partialPriorYearLabelAr(matchedMonths: jan4, selectedYearMonthCount: 0), isNull);
    });

    test('a non-contiguous window lists the months (same label as the growth table)', () {
      expect(
        yoyRankingHeaderSuffixAr(pctText: pct, compYear: 2025, matchedMonths: const [1, 3]),
        ' ($pct عن 2025، ${matchedMonthsLabelAr(const [1, 3])})',
      );
    });
  });

  group('TDS-15: one branch rule', () {
    final real = [for (var i = 0; i < 35; i++) _item('fat_s$i', 'فرع $i', 1000.0 + i, rank: i + 1)];
    final unallocated = _item('fat_unallocated', 'غير موزع على فرع', 1000000, rank: 36);

    test('35 real branches + fat_unallocated count as 35', () {
      expect(realBranchCount([...real, unallocated]), 35);
      expect(realBranchCount(real), 35);
      expect(realBranchCount([unallocated]), 0);
      expect(realBranchCount(const []), 0);
    });

    test('recognises the pseudo-branch by id or by (Arabic-folded) name', () {
      expect(isRealBranch('fat_unallocated', 'أي اسم'), isFalse);
      expect(isRealBranch('unallocated', ''), isFalse);
      expect(isRealBranch('x1', 'غير موزع على فرع'), isFalse);
      expect(isRealBranch('x1', 'غير   موزع  على فرع'), isFalse);
      expect(isRealBranch('fat_s1', 'مدينة الرحاب'), isTrue);
    });

    test('its revenue is reported separately, not dropped', () {
      expect(unallocatedBranchRevenue([...real, unallocated]), 1000000);
      expect(unallocatedBranchRevenue(real), 0);
    });
  });
}
