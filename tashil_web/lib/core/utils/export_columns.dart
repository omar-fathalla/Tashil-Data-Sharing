/// Excel/CSV export column orders, kept in one place so UI table changes
/// (M3 migration, RTL, re-ordering visible columns) can never silently
/// reorder exported files. `test/export_columns_test.dart` pins these.
class ExportColumns {
  ExportColumns._();

  /// CPFR «الرصيد وأمر الشراء»: one row per SKU × region.
  static const List<String> cpfrReplenishment = [
    'كود الصنف',
    'اسم الصنف',
    'العلامة التجارية',
    'القطاع',
    'المنطقة',
    'المندوب',
    'التوريد (كرتونة)',
    'مبيعات الكاشير (كرتونة)',
    'الرصيد التقديري (كرتونة)',
    'قيمة الرصيد (ج.م)',
    'السحب اليومي (كرتونة)',
    'أيام التغطية',
    'حالة الرصيد',
    'أمر الشراء المقترح (كرتونة)',
    'قيمة أمر الشراء (ج.م)',
    'دقة الرقم',
  ];

  /// CPFR «التوريد مقابل الكاشير»: one row per month.
  static const List<String> cpfrMonthly = [
    'السنة',
    'الشهر',
    'صافي التوريد (ج.م)',
    'صافي التوريد (كرتونة)',
    'مبيعات الكاشير (ج.م)',
    'مبيعات الكاشير (كرتونة)',
    'نسبة التصريف %',
    'الرصيد آخر الشهر (كرتونة)',
    'قيمة الرصيد (ج.م)',
    'هامش السلسلة (ج.م)',
    'النمو عن السنة اللي فاتت %',
    'حالة الشهر',
    'دقة الرقم',
  ];

  /// CPFR «التوقع والعلامات»: one row per brand.
  static const List<String> cpfrBrands = [
    'العلامة التجارية',
    'القطاع',
    'عدد الأصناف',
    'صافي التوريد (ج.م)',
    'صافي التوريد (كرتونة)',
    'المستهدف (ج.م)',
    'نسبة التحقيق %',
    'النصيب من الإجمالي %',
  ];

  /// CPFR «المناطق»: one row per region.
  static const List<String> cpfrRegions = [
    'كود المنطقة',
    'المنطقة',
    'صافي التوريد (ج.م)',
    'صافي التوريد (كرتونة)',
    'المستهدف (ج.م)',
    'نسبة التحقيق %',
    'النصيب %',
  ];

  /// CPFR «المندوبين»: one row per sales rep.
  static const List<String> cpfrReps = [
    'المندوب',
    'المنطقة',
    'عدد الفروع',
    'عدد الأصناف',
    'صافي التوريد (ج.م)',
    'المستهدف (ج.م)',
    'نسبة التحقيق %',
    'قيمة المرتجعات (ج.م)',
    'نسبة المرتجع %',
  ];

  /// CPFR «المرتجعات»: top returned SKU × region rows.
  static const List<String> cpfrReturns = [
    'الصنف',
    'العلامة التجارية',
    'المنطقة',
    'قيمة المرتجعات (ج.م)',
    'المرتجعات (كرتونة)',
    'إجمالي التوريد (ج.م)',
    'نسبة المرتجع %',
  ];

  /// Used by sell_in_explorer_screen.dart.
  static const List<String> sellInReconciliation = [
    'السنة (Year)',
    'الشهر (Month)',
    'حالة الفترة',
    'رصيد أول الشهر بالكرتونة (Opening Cases)',
    'رصيد أول الشهر بالجنيه (Opening EGP)',
    'التوريد الشهري بالكرتونة (Sell-In Cases)',
    'قيمة التوريد الشهري (Sell-In EGP)',
    'المبيعات الفعلية بالكرتونة التقديرية (Sell-Out Cases)',
    'قيمة المبيعات الفعلية (Sell-Out EGP)',
    'صافي حركة الشهر بالكرتونة (Monthly Net Cases)',
    'صافي حركة الشهر بالجنيه (Monthly Net EGP)',
    'الرصيد المتبقي آخر الشهر بالكرتونة (Closing Stock Cases)',
    'الرصيد المتبقي آخر الشهر بالجنيه (Closing Stock EGP)',
    'نسبة التصريف (Sell-Through %)',
    'تشخيص حالة الرصيد (Stock Health)',
  ];

  /// Used by sell_in_explorer_screen.dart.
  static const List<String> sellInRecords = [
    'السنة',
    'الشهر',
    'السلسلة',
    'المحافظة / الإقليم',
    'العميل / الفرع',
    'القطاع',
    'العلامة التجارية',
    'الفئة الفرعية',
    'كود الصنف (Item Code)',
    'الباركود (Barcode)',
    'اسم الصنف',
    'مندوب المبيعات',
    'شد الكرتونة (Units/Carton)',
    'الكمية بالكرتونة (Cases)',
    'إجمالي الكمية بالقطعة (Units)',
    'سعر الكرتونة الرسمي (Official Carton Excl VAT)',
    'سعر الكرتونة الفعلي (Actual Case Price Excl VAT)',
    'نسبة الخصم الفعلي %',
    'صافي قيمة التوريد غير شامل الضريبة (Net EGP)',
    'ضريبة القيمة المضافة 14% (VAT EGP)',
    'إجمالي قيمة الفاتورة شامل الضريبة (Gross Incl VAT EGP)',
    'الوزن بالطن (Tons)',
    'حالة التسعير (Pricing Wave)',
    'الشيت المصدري (Source Sheet)',
  ];

  /// Used by sell_out_explorer_screen.dart.
  static const List<String> sellOutRecords = [
    'الباركود الدولي',
    'اسم الصنف',
    'السلسلة',
    'الفرع',
    'الفئة',
    'الكمية المباعة',
    'سعر الوحدة',
    'صافي المبيعات (ج.م)',
    'تاريخ البيع',
  ];

  /// Used by sell_in_returns_screen.dart (one Arabic-only CSV: a row per branch × month,
  /// then the branch total; months without data stay empty).
  static const List<String> sellInReturns = [
    'الفرع',
    'كود الفرع',
    'السلسلة',
    'المنطقة',
    'الشهر',
    'إجمالي التوريد (ج.م)',
    'قيمة المرتجع (ج.م)',
    'كمية المرتجع (كرتونة)',
    'الصافي بعد المرتجعات (ج.م)',
    'نسبة المرتجع %',
  ];

  /// Used by store_matrix_screen.dart (ranked branches, Arabic-only headers).
  static const List<String> storeMatrix = [
    'الترتيب',
    'الفرع',
    'السلسلة',
    'المنطقة',
    'الفئة',
    'المبيعات (ج.م)',
    'متوسط المبيعات الشهري (ج.م)',
    'الوحدات',
    'متوسط البيع اليومي (وحدة)',
    'عدد الشهور',
    'عدد الأيام',
  ];

  /// Used by competitor_comparison_screen.dart (one row per Adeco SKU in scope; prices
  /// per kg / L / piece / wash, VAT included).
  static const List<String> compareUnitIndex = [
    'التصنيف',
    'الباركود',
    'الصنف',
    'الحجم',
    'الوحدة',
    'الكمية المباعة',
    'المبيعات (ج.م)',
    'سعر العبوة (ج.م)',
    'سعر أدكو للوحدة (ج.م)',
    'متوسط المنافسين للوحدة (ج.م)',
    'وسيط المنافسين للوحدة (ج.م)',
    'المؤشر',
    'المؤشر مقابل الوسيط',
    'المؤشر مقابل المنافس الأول',
    'الموقف',
    'عدد المنافسين',
    'مصدر سعر المنافسين',
    'الحالة',
  ];
}
