const _arabicMonths = [
  'يناير',
  'فبراير',
  'مارس',
  'أبريل',
  'مايو',
  'يونيو',
  'يوليو',
  'أغسطس',
  'سبتمبر',
  'أكتوبر',
  'نوفمبر',
  'ديسمبر',
];

({int year, int month})? _parseYM(String ym) {
  if (ym.length < 7) return null;
  final y = int.tryParse(ym.substring(0, 4));
  final m = int.tryParse(ym.substring(5, 7));
  if (y == null || m == null || m < 1 || m > 12) return null;
  return (year: y, month: m);
}

/// Arabic label for the months a cost/margin total covers, from the backend's
/// `*_from` / `*_to` (YYYY-MM), e.g. «يغطي أغسطس–أكتوبر 2026». Empty when
/// the range is unknown.
String costCoverageLabel(String from, String to) {
  final f = _parseYM(from);
  final t = _parseYM(to.isEmpty ? from : to);
  if (f == null || t == null) return '';
  final fName = _arabicMonths[f.month - 1];
  final tName = _arabicMonths[t.month - 1];
  if (f.year == t.year && f.month == t.month) return 'يغطي $fName ${f.year}';
  if (f.year == t.year) return 'يغطي $fName–$tName ${t.year}';
  return 'يغطي $fName ${f.year}–$tName ${t.year}';
}

/// «قائمة الأسعار سارية من أغسطس 2026» from the backend's `price_list_effective_from` (YYYY-MM-DD).
/// Empty when the date is unknown.
/// Month-and-year Arabic label (e.g. `أغسطس 2026`) for an effective-from date.
String priceListMonthYearLabel(String effectiveFrom) {
  final f = _parseYM(effectiveFrom.trim());
  if (f == null) return '';
  return '${_arabicMonths[f.month - 1]} ${f.year}';
}

String priceListFromLabel(String effectiveFrom) {
  final my = priceListMonthYearLabel(effectiveFrom);
  if (my.isEmpty) return '';
  return 'قائمة الأسعار سارية من $my';
}
