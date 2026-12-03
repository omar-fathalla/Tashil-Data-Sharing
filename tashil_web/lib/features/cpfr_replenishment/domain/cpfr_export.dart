import 'package:intl/intl.dart';

import '../../../core/utils/export_columns.dart';
import '../../sell_in_returns/domain/sell_in_returns_models.dart' show arabicMonth;
import 'cpfr_models.dart';

/// Placeholder for a value that has no meaning (rate with a zero base, unknown closing stock).
const cpfrNoValue = '—';

final _qtyDisplay = NumberFormat('#,##0.##', 'en_US');
final _intDisplay = NumberFormat('#,##0', 'en_US');

/// Cartons with up to 2 decimals, trailing zeros trimmed.
String cpfrQtyText(double v) => _qtyDisplay.format(v);

String cpfrIntText(int v) => _intDisplay.format(v);

/// «12.5%», or «—» when undefined.
String cpfrPctText(double? pct) => pct == null ? cpfrNoValue : '${pct.toStringAsFixed(1)}%';

/// Folds Arabic spelling variants (hamza forms, taa marbuta, alef maqsura, tatweel, harakat),
/// Arabic-Indic digits and case.
String cpfrFold(String q) => q
    .replaceAllMapped(RegExp('[\u0660-\u0669\u06F0-\u06F9]'), (m) => '${m[0]!.codeUnitAt(0) & 0xF}')
    .replaceAll(RegExp('[\u064B-\u065F\u0670]'), '')
    .replaceAll('\u0640', '')
    .replaceAll(RegExp('[أإآٱ]'), 'ا')
    .replaceAll('ة', 'ه')
    .replaceAll('ى', 'ي')
    .replaceAll('ؤ', 'و')
    .replaceAll('ئ', 'ي')
    .toLowerCase()
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// True when every word of [query] appears in the SKU code, barcode, name, brand or rep.
bool cpfrItemMatches(SKUBranchInventoryModel it, String query) {
  final q = cpfrFold(query);
  if (q.isEmpty) return true;
  final hay = cpfrFold('${it.itemCode} ${it.barcode} ${it.skuName} ${it.brand} ${it.salesRep}');
  return q.split(' ').every(hay.contains);
}

/// Spreadsheet apps run a text cell that starts with = + - @ (or a tab / CR) as a formula;
/// a leading apostrophe keeps it text. Numbers are never touched, so negatives stay numeric.
Object cpfrCsvCell(Object? v) {
  if (v == null) return '';
  if (v is num) return v;
  final s = v.toString();
  if (s.isNotEmpty && const ['=', '+', '-', '@', '\t', '\r'].contains(s[0])) return "'$s";
  return s;
}

num _money(double v) => double.parse(v.toStringAsFixed(2));
num _qty(double v) => double.parse(v.toStringAsFixed(2));
Object _pct(double? v) => v == null ? '' : double.parse(v.toStringAsFixed(2));
List<Object> _guard(List<Object?> row) => row.map(cpfrCsvCell).toList();

/// «cpfr_المخزون_2026_05_2026-12-03.csv»: section, period and export date.
String cpfrCsvFilename(String section, int year, int month, DateTime now) {
  final period = year <= 0 ? 'all' : (month > 0 ? '${year}_${month.toString().padLeft(2, '0')}' : '$year');
  final date = DateFormat('yyyy-MM-dd', 'en_US').format(now);
  final safe = section.replaceAll(RegExp(r'[\\/:*?"<>|\s]+'), '_');
  return 'cpfr_${safe}_${period}_$date.csv';
}

/// [ExportColumns.cpfrMonthly] rows. Undefined numbers are empty cells, never 0.
List<List<Object>> cpfrMonthlyCsvRows(List<ReconciliationMonthModel> months, {required bool showFinancials}) => [
      for (final m in months)
        _guard([
          m.year,
          arabicMonth(m.monthNum),
          _money(m.sellInValueEgp),
          _qty(m.sellInCases),
          m.hasActualSellOut ? _money(m.sellOutValueEgp) : '',
          m.hasActualSellOut ? _qty(m.sellOutEstCases) : '',
          m.sellThroughDefined ? _pct(m.sellThroughRatePct) : '',
          m.closingKnown ? _qty(m.closingStockCases) : '',
          m.closingKnown && showFinancials ? _money(m.closingStockValueEgp) : '',
          showFinancials && m.hasActualSellOut ? _money(m.chainGrossMarginEgp) : '',
          m.yoyDefined ? _pct(m.yoySellOutGrowthPct) : '',
          m.stockHealthLabelAr,
          m.estimated ? 'تقديري' : 'فعلي',
        ]),
    ];

/// [ExportColumns.cpfrReplenishment] rows: every SKU × region row on screen (search applied).
List<List<Object>> cpfrPoCsvRows(List<SKUBranchInventoryModel> items, {required bool showFinancials}) => [
      for (final it in items)
        _guard([
          it.itemCode,
          it.skuName,
          it.brand,
          it.sectorLabel.isNotEmpty ? it.sectorLabel : it.sector,
          it.regionLabel.isNotEmpty ? it.regionLabel : it.regionCode,
          showFinancials ? it.salesRep : '',
          _qty(it.sellInCases),
          _qty(it.sellOutEstCases),
          _qty(it.estimatedStockCases),
          showFinancials ? _money(it.estimatedStockValueEgp) : '',
          _qty(it.dailyRunRateCases),
          it.doiDefined ? _qty(it.daysOfInventory) : '',
          it.stockStatusAr,
          it.suggestedPoCases,
          _money(it.suggestedPoValueEgp),
          it.estimated ? 'تقديري' : 'فعلي',
        ]),
    ];

/// [ExportColumns.cpfrBrands] rows.
List<List<Object>> cpfrBrandCsvRows(List<BrandForecastModel> brands) => [
      for (final b in brands)
        _guard([
          b.brand,
          b.sectorNameAr.isNotEmpty ? b.sectorNameAr : b.sector,
          b.activeSkusCount,
          _money(b.actualValueEgp),
          _qty(b.actualCases),
          _money(b.expectedValueEgp),
          _pct(b.achievementRatePct),
          _pct(b.shareOfTotalPct),
        ]),
    ];

/// [ExportColumns.cpfrRegions] rows.
List<List<Object>> cpfrRegionCsvRows(List<RegionPerformanceModel> regions) => [
      for (final r in regions)
        _guard([
          r.regionCode,
          r.label,
          _money(r.actualValueEgp),
          _qty(r.actualCases),
          _money(r.expectedValueEgp),
          _pct(r.achievementPct),
          _pct(r.sharePct),
        ]),
    ];

/// [ExportColumns.cpfrReps] rows.
List<List<Object>> cpfrRepCsvRows(List<SalesRepScorecardModel> reps) => [
      for (final r in reps)
        _guard([
          r.salesRep,
          r.regionLabel.isNotEmpty ? r.regionLabel : r.regionCode,
          r.servedBranchesCount,
          r.activeSkusCount,
          _money(r.actualValueEgp),
          _money(r.expectedValueEgp),
          _pct(r.achievementPct),
          _money(r.returnValueEgp),
          _pct(r.returnRatePct),
        ]),
    ];

/// [ExportColumns.cpfrReturns] rows.
List<List<Object>> cpfrReturnCsvRows(List<ReturnItemSummaryModel> items) => [
      for (final r in items)
        _guard([
          r.itemName,
          r.brand,
          r.regionLabel.isNotEmpty ? r.regionLabel : r.regionCode,
          _money(r.returnValueEgp),
          _qty(r.returnCases),
          _money(r.grossValueEgp),
          _pct(r.returnRatePct),
        ]),
    ];
