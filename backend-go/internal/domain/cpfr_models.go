package domain

import (
	"strings"
	"time"
)

// SellInSourceKindPlan marks rows read from a Plan workbook.
const SellInSourceKindPlan = "plan"

// sellInPlanMarker is the token a Plan workbook carries in its file name or first sheet name
// (Adco_Fathalla_Sell_In_Plan_2026_Clean.xlsx, sheet «Sell_In_Plan_2026»).
const sellInPlanMarker = "sell_in_plan"

func normalizePlanMarkerName(name string) string {
	n := strings.ToLower(strings.TrimSpace(name))
	if i := strings.LastIndexAny(n, `/\`); i >= 0 {
		n = n[i+1:]
	}
	return strings.NewReplacer(" ", "_", "-", "_").Replace(n)
}

// IsSellInPlanName reports whether a file or sheet name carries the Plan marker «Sell_In_Plan».
// Exact token match on the name only; row values are never inspected.
func IsSellInPlanName(name string) bool {
	return strings.Contains(normalizePlanMarkerName(name), sellInPlanMarker)
}

// IsSellInPlan reports whether the record comes from a Plan workbook: stamped by the parser
// (Plan sheet) or loaded with a Plan source file name (older stored rows).
func (r SellInRecord) IsSellInPlan() bool {
	return r.SourceKind == SellInSourceKindPlan || IsSellInPlanName(r.SourceFilename)
}

// SellInRecord represents an atomic row from a Supplier Sell-In & Forecasting Plan workbook
// (such as Adco_Fathalla_Sell_In_Plan_2026_Clean.xlsx or plan 10 aswak.xlsx).
type SellInRecord struct {
	RecordID           string    `json:"record_id"`
	BatchID            string    `json:"batch_id,omitempty"`
	SourceFilename     string    `json:"source_filename,omitempty"`
	// SourceKind is "plan" for rows read from a Plan workbook (see IsSellInPlan). Plan rows are not Sell-In
	// actuals: they never enter the Sell-In store, totals or achievement.
	SourceKind         string    `json:"source_kind,omitempty"`
	TenantID           string    `json:"tenant_id"`
	RetailerChain      string    `json:"retailer_chain"`       // e.g. fathalla
	Year               int       `json:"year"`                 // e.g. 2026
	MonthNum           int       `json:"month_num"`            // 1..12
	MonthEN            string    `json:"month_en"`             // Jan..Dec
	MonthAR            string    `json:"month_ar"`             // يناير..ديسمبر
	PeriodWeek         string    `json:"period_week"`          // Full Month, W1, W2
	RegionCode         string    `json:"region_code"`          // ALX, CIR, TNT, BHR, MNS
	Governorate        string    `json:"governorate"`          // الاسكندرية, القاهرة, الغربية, البحيرة, المنصورة, مطروح
	Sector             string    `json:"sector"`               // MT (المنظفات), CC (العناية بالسيارات - رابيدو)
	SubSector          string    `json:"sub_sector"`           // KA, CC-KA
	Division           string    `json:"division"`             // Detergents, Special market CC
	ParentAccountCode  string    `json:"parent_account_code"`  // ALX-08940, ALX-08959
	ParentCustomer     string    `json:"parent_customer"`      // الحساب الأب
	CustomerName       string    `json:"customer_name"`        // عائله فتح الله ماركت...
	CustomerBranchCode string    `json:"customer_branch_code"` // كود فرع العميل أو مجمع الإقليم
	Brand              string    `json:"brand"`                // فيبا, ديفا, فلفيتا, كلوريل, ماكسيل ماجيك, رابيدو, جلاسي, سبيد...
	ProductFamily      string    `json:"product_family"`       // عائلة المنتج
	SubCategory        string    `json:"sub_category"`         // الفئة الفرعية
	ItemGroup          string    `json:"item_group"`           // مجموعة الصنف
	ItemCode           string    `json:"item_code,omitempty"`  // كود الصنف المعتمد (e.g. FGCL-0550-0001)
	Barcode            string    `json:"barcode,omitempty"`    // الباركود الدولي EAN-13
	UnitsPerCarton     int       `json:"units_per_carton,omitempty"`
	ItemName           string    `json:"item_name"`            // اسم الصنف
	PromotionType      string    `json:"promotion_type"`       // عادي | عرض
	SalesManager       string    `json:"sales_manager"`        // مدير القطاع (officer mgr)
	KAOfficer          string    `json:"ka_officer"`           // مسؤول الحسابات (officer)
	SalesRep           string    `json:"sales_rep"`            // مندوب المبيعات (عمود 10)
	NetQtyCases        float64   `json:"net_qty_cases"`        // صافي الكمية الفعلية بالكرتونة
	NetValueEGP        float64   `json:"net_value_egp"`        // صافي القيمة الفعلية بالجنيه (بدون ضريبة القيمة المضافة)
	TurnoverEGP        float64   `json:"turnover_egp"`         // إجمالي المسحوبات (t.o)
	WeightTons         float64   `json:"weight_tons"`          // الوزن بالطن
	ExpectedQtyCases   float64   `json:"expected_qty_cases"`   // الكمية المتوقعة بنهاية الشهر (Q EXP.)
	ExpectedValueEGP   float64   `json:"expected_value_egp"`   // القيمة المتوقعة بنهاية الشهر (V EXP.)
	TransactionType    string    `json:"transaction_type"`     // مسحوبات بيع (Sale) | مرتجع (Return) | صفري (Zero)
	IngestedAt         time.Time `json:"ingested_at"`

	// SOPNumber / LocationCode come from the GP SOP export (SOP Number, Location Code). Nullable in
	// BigQuery and empty on rows ingested before these columns existed; used to classify invoice
	// reversals (Location Code "*-SHIP DT") apart from real returns ("*-DMG" / "*-FG").
	SOPNumber    string `json:"sop_number,omitempty"`
	LocationCode string `json:"location_code,omitempty"`

	// Canonical Product Master & Tax/Discount Enrichment (3-Way Linkage)
	TotalUnitsSupplied       int     `json:"total_units_supplied"`         // NetQtyCases * UnitsPerCarton (الكمية بالقطعة)
	OfficialUnitExclVATEGP   float64 `json:"official_unit_excl_vat_egp"`   // سعر القطعة الرسمي غير شامل الضريبة
	OfficialUnitInclVATEGP   float64 `json:"official_unit_incl_vat_egp"`   // سعر القطعة الرسمي شامل 14% ضريبة
	OfficialCartonExclVATEGP float64 `json:"official_carton_excl_vat_egp"` // سعر الكرتونة الرسمي غير شامل الضريبة
	OfficialCartonInclVATEGP float64 `json:"official_carton_incl_vat_egp"` // سعر الكرتونة الرسمي شامل 14% ضريبة
	NetCartonInvoiceCostEGP  float64 `json:"net_carton_invoice_cost_egp"`  // صافي تكلفة الكرتونة بعد الخصم وشامل الضريبة
	InvoiceDiscountPct       float64 `json:"invoice_discount_pct"`         // نسبة خصم الفاتورة الرسمي (e.g. 10%)
	ExtraDiscountPct         float64 `json:"extra_discount_pct"`           // نسبة الخصم الإضافي/التعاقدي
	VATRate                  float64 `json:"vat_rate"`                     // 0.14 (14% ضريبة القيمة المضافة)
	GrossValueInclVATEGP     float64 `json:"gross_value_incl_vat_egp"`     // NetValueEGP * 1.14 (الإجمالي شامل الضريبة)
	VATAmountEGP             float64 `json:"vat_amount_egp"`               // GrossValueInclVATEGP - NetValueEGP (قيمة الضريبة 14%)
	OfficialListValueExclEGP float64 `json:"official_list_value_excl_egp"` // NetQtyCases * OfficialCartonExclVATEGP (القيمة بالسعر الرسمي قبل الخصم)
	DiscountGrantedEGP       float64 `json:"discount_granted_egp"`         // OfficialListValueExclEGP - NetValueEGP (قيمة الخصم الممنوح)
	EffectiveDiscountPct     float64 `json:"effective_discount_pct"`       // نسبة الخصم الفعلي المحققة %
	ActualCasePriceExclEGP   float64 `json:"actual_case_price_excl_egp"`   // NetValueEGP / NetQtyCases (سعر الكرتونة الفعلي بالبيان)
	PriceVariancePct         float64 `json:"price_variance_pct"`           // نسبة انحراف السعر الفعلي عن الكارتة %
	PricingWaveStatus        string  `json:"pricing_wave_status"`          // "current_list" | "historical_pre_aug" | "promo_discounted" | "unmatched"
	DepartmentAr             string  `json:"department_ar,omitempty"`      // القسم الإنتاجي (منظفات سائلة / بودر / معطر / رابيدو)
	CanonicalFamilyKey       string  `json:"canonical_family_key,omitempty"`

	// Derived at enrichment time (never stored; bq:"-" keeps them out of the BigQuery schema).
	// ItemMatchStatus: "exact" = the row's own code (or barcode / identical name) is a Product Master item;
	// "suggested" = only a fuzzy/mismatching candidate exists, the raw code is kept and the row is not priced
	// from it; "unmatched" = no Product Master candidate. SuggestedItem* carry the unconfirmed candidate and
	// OfficialItemName the Product Master name of a confirmed match.
	ItemMatchStatus   string `json:"item_match_status,omitempty" bq:"-"`
	SuggestedItemCode string `json:"suggested_item_code,omitempty" bq:"-"`
	SuggestedItemName string `json:"suggested_item_name,omitempty" bq:"-"`
	OfficialItemName  string `json:"official_item_name,omitempty" bq:"-"`

	// SOPQtyConverted / SOPNeedsPackFallback are ingest-only flags (not stored in BigQuery).
	// After official CRT + Each/U of M2 conversion, enrich must not run the pieces heuristic again.
	SOPQtyConverted      bool `json:"-"`
	SOPNeedsPackFallback bool `json:"-"`
	SOPUsedPackFallback  bool `json:"-"`
}

// ReconciliationMonthItem compares Supplier Sell-In vs Retailer Cashier Sell-Out for a given month.
type ReconciliationMonthItem struct {
	Year                 int     `json:"year"`
	MonthNum             int     `json:"month_num"`
	MonthEN              string  `json:"month_en"`
	MonthAR              string  `json:"month_ar"`
	PeriodStatus         string  `json:"period_status"`           // مغلق (Full Month) | قيد الإغلاق (W1+W2 Run-Rate)
	HasActualSellOut     bool    `json:"has_actual_sell_out"`     // true فقط للأشهر التي يتوفر لها شيت كاشير فعلي (Jan..Aug)
	ActiveSKUsCount      int     `json:"active_skus_count"`
	OpeningStockCases    float64 `json:"opening_stock_cases"`     // رصيد أول المدة بالكرتونة
	OpeningStockValueEGP float64 `json:"opening_stock_value_egp"` // رصيد أول المدة بالجنيه
	SellInCases          float64 `json:"sell_in_cases"`           // التوريد بالكرتونة
	SellInUnits          int     `json:"sell_in_units"`           // التوريد بالقطعة
	SellInValueEGP       float64 `json:"sell_in_value_egp"`       // قيمة التوريد الفعلي صافي بدون ضريبة (Sell-In Excl. VAT)
	SellInGrossInclVATEGP float64 `json:"sell_in_gross_incl_vat_egp"` // قيمة التوريد الفعلي شامل 14% ضريبة
	SellInVATAmountEGP   float64 `json:"sell_in_vat_amount_egp"`  // ضريبة القيمة المضافة على التوريد (14%)
	SellOutUnits         int     `json:"sell_out_units"`          // مبيعات الكاشير بالقطعة
	SellOutEstCases      float64 `json:"sell_out_est_cases"`      // مبيعات الكاشير المعادلة بالكرتونة (باستخدام شد الكارتة الفعلي)
	SellOutValueEGP      float64 `json:"sell_out_value_egp"`      // مبيعات الكاشير بسعر المستهلك بالجنيه (POS Sell-Out)
	SellOutFactoryCostExclVATEGP float64 `json:"sell_out_factory_cost_excl_vat_egp"` // تكلفة مبيعات الكاشير بسعر المصنع صافي بدون ضريبة
	SellOutFactoryCostInclVATEGP float64 `json:"sell_out_factory_cost_incl_vat_egp"` // تكلفة مبيعات الكاشير بسعر المصنع شامل الضريبة والخصم
	ChainGrossMarginEGP  float64 `json:"chain_gross_margin_egp"`  // ربح السلسلة المحقق (SellOutValueEGP - SellOutFactoryCostInclVATEGP)
	ChainGrossMarginPct  float64 `json:"chain_gross_margin_pct"`  // هامش ربح السلسلة %
	SellOutValueWithCostEGP    float64 `json:"sell_out_value_with_cost_egp"`     // مبيعات الكاشير التي لها تكلفة مصنع حقيقية (أساس حساب الربح)
	SellOutMissingCostValueEGP float64 `json:"sell_out_missing_cost_value_egp"`  // مبيعات بدون تكلفة حقيقية (مستبعدة من الربح)
	SellOutMissingCostUnits    int     `json:"sell_out_missing_cost_units"`      // قطع مباعة بدون تكلفة حقيقية
	// CostAvailable is false when none of the month's Sell-Out has a cost (e.g. the month predates the
	// price list); cost and margin then show «—» instead of 0.
	CostAvailable bool `json:"cost_available"`
	MonthlyNetCases      float64 `json:"monthly_net_cases"`       // صافي حركة الشهر بالكرتونة (Sell-In - Sell-Out)
	MonthlyNetValueEGP   float64 `json:"monthly_net_value_egp"`   // صافي حركة الشهر بالجنيه (Sell-In - Sell-Out)
	ClosingStockCases    float64 `json:"closing_stock_cases"`     // الرصيد المتبقي التراكمي آخر الشهر بالكرتونة
	ClosingStockValueEGP float64 `json:"closing_stock_value_egp"` // الرصيد المتبقي التراكمي آخر الشهر بالجنيه
	InventoryGapEGP      float64 `json:"inventory_gap_egp"`       // الفجوة المخزنية (Sell-In - Sell-Out)
	SellThroughRatePct   float64 `json:"sell_through_rate_pct"`   // معدل تصريف المخزون بالكرتونة (Sell-Out Cases / Sell-In Cases %)
	WeightTons           float64 `json:"weight_tons"`             // الوزن بالطن
	ExpectedCases        float64 `json:"expected_cases"`          // الكمية المتوقعة بنهاية الشهر (EXP)
	ExpectedValueEGP     float64 `json:"expected_value_egp"`      // القيمة المتوقعة بنهاية الشهر (EXP)
	PrevYearSellOutUnits int     `json:"prev_year_sell_out_units"`// مبيعات الكاشير لنفس الشهر من العام السابق 2025 (قطعة)
	PrevYearSellOutValueEGP float64 `json:"prev_year_sell_out_value_egp"` // مبيعات الكاشير لنفس الشهر من العام السابق 2025 (ج.م)
	YoYSellOutGrowthPct  float64 `json:"yoy_sell_out_growth_pct"` // نسبة النمو السنوي في السحب الفعلي (2026 مقابل 2025)
	StockHealthStatus    string  `json:"stock_health_status"`     // accumulation | balanced | drawdown | awaiting_sell_out | awaiting_sell_in
	StockHealthLabelAr   string  `json:"stock_health_label_ar"`   // توصية الشهر بالعربية

	// SellThroughDefined is false when either side of the month is 0 (the UI shows «—»).
	SellThroughDefined bool `json:"sell_through_defined"`
	// ClosingKnown is false for months without both Sell-In and Sell-Out: the running balance
	// is only advanced by matched months, so an unmatched month has no closing figure.
	ClosingKnown bool `json:"closing_known"`
	YoYDefined   bool `json:"yoy_defined"`
	Partial      bool `json:"partial"`
	Estimated    bool `json:"estimated"`
	SellInGrossEGP   float64 `json:"sell_in_gross_egp"`   // مسحوبات البيع قبل المرتجعات
	SellInReturnsEGP float64 `json:"sell_in_returns_egp"` // قيمة المرتجعات (نفس تعريف صفحة المرتجعات)
}

// SKUBranchInventoryItem represents the estimated stock balance and smart replenishment PO per SKU/Brand/Region.
type SKUBranchInventoryItem struct {
	ItemCode               string  `json:"item_code,omitempty"`
	Barcode                string  `json:"barcode,omitempty"`
	UnitsPerCarton         int     `json:"units_per_carton,omitempty"`
	ItemType               string  `json:"item_type,omitempty"`
	DepartmentAr           string  `json:"department_ar,omitempty"`
	FactoryCartonCost      float64 `json:"factory_carton_cost,omitempty"`
	OfficialCartonExclVATEGP float64 `json:"official_carton_excl_vat_egp,omitempty"`
	OfficialCartonInclVATEGP float64 `json:"official_carton_incl_vat_egp,omitempty"`
	OfficialUnitInclVATEGP float64 `json:"official_unit_incl_vat_egp,omitempty"`
	AvgRetailPOSPriceEGP   float64 `json:"avg_retail_pos_price_egp,omitempty"`
	RetailerMarginPct      float64 `json:"retailer_margin_pct,omitempty"`
	SKUName                string  `json:"sku_name"`
	Brand                  string  `json:"brand"`
	Sector                 string  `json:"sector"`      // MT | CC
	SubCategory            string  `json:"sub_category"`
	RegionCode             string  `json:"region_code"` // ALX, CIR, TNT, BHR, MNS
	Governorate            string  `json:"governorate"`
	SalesRep               string  `json:"sales_rep"`
	SellInCases            float64 `json:"sell_in_cases"`             // إجمالي التوريد بالكرتونة (Full YTD)
	SellInUnits            int     `json:"sell_in_units"`             // إجمالي التوريد بالقطعة
	SellInValueEGP         float64 `json:"sell_in_value_egp"`         // إجمالي قيمة التوريد (صافي بدون ضريبة)
	SellInGrossInclVATEGP  float64 `json:"sell_in_gross_incl_vat_egp"`// إجمالي قيمة التوريد شامل 14% ضريبة
	MatchedSellInCases     float64 `json:"matched_sell_in_cases"`     // التوريد خلال الفترة المتطابقة (يناير-أغسطس) بالكرتونة
	MatchedSellInValueEGP  float64 `json:"matched_sell_in_value_egp"` // قيمة التوريد خلال الفترة المتطابقة (يناير-أغسطس)
	PendingSellInCases     float64 `json:"pending_sell_in_cases"`     // توريد بانتظار شيتات الكاشير (سبتمبر-أكتوبر) بالكرتونة
	PendingSellInValueEGP  float64 `json:"pending_sell_in_value_egp"` // قيمة توريد بانتظار شيتات الكاشير (سبتمبر-أكتوبر)
	SellOutUnits           int     `json:"sell_out_units"`            // المبيعات الفعلية للكاشير بالقطعة
	SellOutEstCases        float64 `json:"sell_out_est_cases"`        // المبيعات الفعلية المعادلة بالكرتونة (SellOutUnits / UnitsPerCarton)
	SellOutValueEGP        float64 `json:"sell_out_value_egp"`        // قيمة المبيعات الفعلية للكاشير بسعر المستهلك
	SellOutFactoryCostEGP  float64 `json:"sell_out_factory_cost_egp"` // تكلفة المبيعات الفعلية بسعر المصنع
	ChainGrossMarginEGP    float64 `json:"chain_gross_margin_egp"`    // ربح السلسلة على الصنف بالجنيه
	FactoryCostMissing     bool    `json:"factory_cost_missing"`      // لا توجد تكلفة مصنع حقيقية: التكلفة والربح فارغان
	SellOutMissingCostValueEGP float64 `json:"sell_out_missing_cost_value_egp"` // جزء المبيعات بدون تكلفة حقيقية
	ReturnCases            float64 `json:"return_cases"`              // المرتجعات بالكرتونة
	ReturnValueEGP         float64 `json:"return_value_egp"`          // قيمة المرتجعات
	EstimatedStockCases    float64 `json:"estimated_stock_cases"`     // الرصيد الدفتري الحقيقي بالكرتونة
	EstimatedStockUnits    int     `json:"estimated_stock_units"`     // الرصيد الدفتري الحقيقي بالقطعة
	EstimatedStockValueEGP float64 `json:"estimated_stock_value_egp"` // قيمة الرصيد الدفتري الحقيقي بالجنيه (بسعر كارتة الأصناف)
	MatchedRemainingCases  float64 `json:"matched_remaining_cases"`   // الرصيد الدفتري بنهاية الفترة المتطابقة (أغسطس) بالكرتونة
	MatchedRemainingValueEGP float64 `json:"matched_remaining_value_egp"` // قيمة الرصيد بنهاية الفترة المتطابقة (أغسطس)
	SellThroughPct         float64 `json:"sell_through_pct"`          // نسبة التصريف الحقيقية للصنف %
	DailyRunRateCases      float64 `json:"daily_run_rate_cases"`      // معدل السحب اليومي الحقيقي بالكرتونة (ADR)
	DaysOfInventory        float64 `json:"days_of_inventory"`         // أيام تغطية المخزون (DOI)
	StockStatus            string  `json:"stock_status"`              // urgent_replenishment | optimal | overstock
	StockStatusAr          string  `json:"stock_status_ar"`           // خطر نفاد عاجل | رصيد آمن | تكدس مخزني
	CasePriceEGP           float64 `json:"case_price_egp"`            // سعر الكرتونة المعتمد لحساب أوامر التوريد
	WeightTons             float64 `json:"weight_tons"`
	SuggestedPOCases       int     `json:"suggested_po_cases"`        // أمر التوريد المقترح (مقرب لكرتونة كاملة)
	SuggestedPOValueEGP    float64 `json:"suggested_po_value_egp"`    // قيمة أمر التوريد المقترح بالجنيه (صافي الفاتورة)
	SuggestedPOGrossInclVATEGP float64 `json:"suggested_po_gross_incl_vat_egp"` // قيمة أمر التوريد المقترح شامل 14% ضريبة
	SuggestedPOTons        float64 `json:"suggested_po_tons"`         // وزن أمر التوريد المقترح بالطن

	ProductKey         string `json:"product_key"`
	RegionLabel        string `json:"region_label"`
	SectorLabel        string `json:"sector_label"`
	SellThroughDefined bool   `json:"sell_through_defined"`
	// DOIDefined is false when the row has no Sell-Out (no daily rate), so cover days are «—».
	DOIDefined bool `json:"doi_defined"`
	Oversold   bool `json:"oversold"` // allocated Sell-Out exceeds the matched Sell-In
	Estimated  bool `json:"estimated"`
	EstimateReason string `json:"estimate_reason,omitempty"`
}

// BrandForecastItem summarizes actual vs projected month-end (EXP) performance per Brand & Sector.
type BrandForecastItem struct {
	Sector             string  `json:"sector"`      // MT | CC
	SectorNameAr       string  `json:"sector_name_ar"`
	Brand              string  `json:"brand"`
	ActiveSKUsCount    int     `json:"active_skus_count"`
	ActualCases        float64 `json:"actual_cases"`
	ActualValueEGP     float64 `json:"actual_value_egp"`
	ExpectedCases      float64 `json:"expected_cases"`
	ExpectedValueEGP   float64 `json:"expected_value_egp"`
	ForecastUpliftEGP  float64 `json:"forecast_uplift_egp"`
	AchievementRatePct *float64 `json:"achievement_rate_pct"` // nil when there is no expected value
	WeightTons         float64 `json:"weight_tons"`
	ShareOfTotalPct    float64 `json:"share_of_total_pct"`
}

// RegionPerformanceItem summarizes Sell-In, Expected, and Tonnage across Egyptian governorates/regions.
type RegionPerformanceItem struct {
	RegionCode       string  `json:"region_code"`
	Governorate      string  `json:"governorate"`
	RecordsCount     int     `json:"records_count"`
	ActualCases      float64 `json:"actual_cases"`
	ActualValueEGP   float64 `json:"actual_value_egp"`
	ExpectedCases    float64 `json:"expected_cases"`
	ExpectedValueEGP float64 `json:"expected_value_egp"`
	WeightTons       float64 `json:"weight_tons"`
	SharePct         float64 `json:"share_pct"`
	RegionLabel      string  `json:"region_label"`
	AchievementPct   *float64 `json:"achievement_pct"`
}

// SalesRepScorecard tracks field sales rep & KA officer performance across assigned branches.
type SalesRepScorecard struct {
	SalesRep            string  `json:"sales_rep"`
	KAOfficer           string  `json:"ka_officer"`
	SalesManager        string  `json:"sales_manager"`
	RegionCode          string  `json:"region_code"`
	Governorate         string  `json:"governorate"`
	ServedBranchesCount int     `json:"served_branches_count"`
	ActiveSKUsCount     int     `json:"active_skus_count"`
	RecordsCount        int     `json:"records_count"`
	ActualCases         float64 `json:"actual_cases"`
	ActualValueEGP      float64 `json:"actual_value_egp"`
	ExpectedCases       float64 `json:"expected_cases"`
	ExpectedValueEGP    float64 `json:"expected_value_egp"`
	AchievementPct      *float64 `json:"achievement_pct"` // nil when there is no expected value
	WeightTons          float64 `json:"weight_tons"`
	PromoValueEGP       float64 `json:"promo_value_egp"`
	PromoSharePct       float64 `json:"promo_share_pct"`
	ReturnCases         float64 `json:"return_cases"`
	ReturnValueEGP      float64 `json:"return_value_egp"`
	ReturnRatePct       *float64 `json:"return_rate_pct"` // returns ÷ gross, nil when gross is 0
	MTValueEGP          float64 `json:"mt_value_egp"` // قطاع المنظفات
	CCValueEGP          float64 `json:"cc_value_egp"` // قطاع العناية بالسيارات - رابيدو
	RegionLabel         string  `json:"region_label"`
	GrossValueEGP       float64 `json:"gross_value_egp"`
}

// ReturnItemSummary highlights top returned items or brands for quality/expiry action.
type ReturnItemSummary struct {
	ItemName       string  `json:"item_name"`
	Brand          string  `json:"brand"`
	Sector         string  `json:"sector"`
	RegionCode     string  `json:"region_code"`
	Governorate    string  `json:"governorate"`
	SalesRep       string  `json:"sales_rep"`
	ReturnCases    float64 `json:"return_cases"`
	ReturnValueEGP float64 `json:"return_value_egp"`
	ReturnRatePct  *float64 `json:"return_rate_pct"` // returns ÷ gross, nil when gross is 0
	GrossValueEGP  float64 `json:"gross_value_egp"`
	RegionLabel    string  `json:"region_label"`
	ProductKey     string  `json:"product_key"`
}

// PromoAndReturnSummary aggregates promotion effectiveness (عادي vs عرض) and negative return records.
type PromoAndReturnSummary struct {
	RegularRecordsCount int                 `json:"regular_records_count"`
	RegularCases        float64             `json:"regular_cases"`
	RegularValueEGP     float64             `json:"regular_value_egp"`
	RegularTons         float64             `json:"regular_tons"`
	PromoRecordsCount   int                 `json:"promo_records_count"`
	PromoCases          float64             `json:"promo_cases"`
	PromoValueEGP       float64             `json:"promo_value_egp"`
	PromoTons           float64             `json:"promo_tons"`
	PromoValueSharePct  float64             `json:"promo_value_share_pct"`
	PromoVolumeSharePct float64             `json:"promo_volume_share_pct"`
	AvgPromoCaseTons    float64             `json:"avg_promo_case_tons"`
	ReturnRecordsCount  int                 `json:"return_records_count"`
	TotalReturnCases    float64             `json:"total_return_cases"`
	TotalReturnValueEGP float64             `json:"total_return_value_egp"`
	OverallReturnPct    *float64            `json:"overall_return_pct"` // returns ÷ gross, nil when gross is 0
	TopReturnItems      []ReturnItemSummary `json:"top_return_items"`
	GrossSalesValueEGP  float64             `json:"gross_sales_value_egp"`
}

// CPFROption is one filter choice: Value is sent back as the query parameter, Label is Arabic.
type CPFROption struct {
	Value string `json:"value"`
	Label string `json:"label"`
}

// CPFRPeriodSummary is the selected period (one month, or the whole year when month is 0).
// Pointer fields are nil when the figure is undefined (the UI shows «—»).
type CPFRPeriodSummary struct {
	SellInNetEGP       float64  `json:"sell_in_net_egp"`
	SellInGrossEGP     float64  `json:"sell_in_gross_egp"`
	SellInReturnsEGP   float64  `json:"sell_in_returns_egp"`
	SellInCases        float64  `json:"sell_in_cases"`
	SellOutEGP         *float64 `json:"sell_out_egp"`
	SellOutCases       *float64 `json:"sell_out_cases"`
	SellThroughPct     *float64 `json:"sell_through_pct"`
	ClosingStockCases  *float64 `json:"closing_stock_cases"`
	ClosingStockEGP    *float64 `json:"closing_stock_egp"`
	ClosingMonth       int      `json:"closing_month"` // month the closing balance belongs to
	ChainMarginEGP     *float64 `json:"chain_margin_egp"`
	ChainMarginPct     *float64 `json:"chain_margin_pct"`
	// ChainMarginFrom/To (YYYY-MM) are the first and last matched months whose Sell-Out has a cost:
	// the margin covers only those months (e.g. Aug–Oct when the price list starts in August).
	ChainMarginFrom   string `json:"chain_margin_from,omitempty"`
	ChainMarginTo     string `json:"chain_margin_to,omitempty"`
	ChainMarginMonths int    `json:"chain_margin_months,omitempty"`
	ReturnRatePct      *float64 `json:"return_rate_pct"`
	YoYSellOutPct      *float64 `json:"yoy_sell_out_pct"`
	MatchedMonths      int      `json:"matched_months"`
	PendingMonths      int      `json:"pending_months"`
	PendingSellInEGP   float64  `json:"pending_sell_in_egp"`
	ActiveSKUs         int      `json:"active_skus"`
	MTNetEGP           float64  `json:"mt_net_egp"`
	CCNetEGP           float64  `json:"cc_net_egp"`
	Estimated          bool     `json:"estimated"`
	// UnmatchedSellOutEGP is Cashier Sell-Out in the period from chain-months with no Sell-In
	// (kept out of sell-through, margin and the balance); nil when there is none.
	UnmatchedSellOutEGP    *float64 `json:"unmatched_sell_out_egp"`
	UnmatchedSellOutChains []string `json:"unmatched_sell_out_chains"`
}

// CPFRChainBreakdownItem is one chain's share of the period under every filter except the
// chain pick (the role scope still applies), so the page can show where the supply is recorded.
type CPFRChainBreakdownItem struct {
	Chain           string   `json:"chain"`
	Label           string   `json:"label"`
	SellInNetEGP    float64  `json:"sell_in_net_egp"`
	SellInSharePct  *float64 `json:"sell_in_share_pct"`
	SellOutEGP      *float64 `json:"sell_out_egp"` // nil when a region is picked (Cashier rows carry no region)
	SellOutSharePct *float64 `json:"sell_out_share_pct"`
	MatchedMonths   int      `json:"matched_months"`
	SellThroughPct  *float64 `json:"sell_through_pct"`
	Selected        bool     `json:"selected"`
}

// CPFRForecast is the month-end projection for one month (the selected month, or the latest
// month with Sell-In when the whole year is selected).
type CPFRForecast struct {
	Year           int     `json:"year"`
	Month          int     `json:"month"`
	PeriodLabel    string  `json:"period_label"`
	Partial        bool    `json:"partial"` // W1/W2 rows, or the month has not ended
	Basis          string  `json:"basis"`   // exp | run_rate | actual | none
	BasisLabel     string  `json:"basis_label"`
	ActualEGP      float64 `json:"actual_egp"`
	ActualCases    float64 `json:"actual_cases"`
	ProjectedEGP   float64 `json:"projected_egp"`
	ProjectedCases float64 `json:"projected_cases"`
}

// CPFRStockCounts counts SKU × region rows by stock status over every row in scope; the status
// filter only narrows the item list, never these counts.
type CPFRStockCounts struct {
	Rows             int `json:"rows"`
	Urgent           int `json:"urgent"`
	Optimal          int `json:"optimal"`
	Overstock        int `json:"overstock"`
	NoSales          int `json:"no_sales"`
	UrgentSKUs       int `json:"urgent_skus"`
	DistinctSKUs     int `json:"distinct_skus"`
	OverstockDOIDays int `json:"overstock_doi_days"`
}

// CPFRScope tells the UI which filters the backend pinned for the caller's role.
type CPFRScope struct {
	ChainLocked    bool   `json:"chain_locked"`
	RegionLocked   bool   `json:"region_locked"`
	Chain          string `json:"chain,omitempty"`
	Region         string `json:"region,omitempty"`
	ShowFinancials bool   `json:"show_financials"`
}

// CPFRAppliedFilters echoes the filters actually used (after defaults and role scope).
type CPFRAppliedFilters struct {
	Chain           string `json:"chain"`
	Sector          string `json:"sector"`
	Region          string `json:"region"`
	StockStatus     string `json:"stock_status"`
	Year            int    `json:"year"`
	Month           int    `json:"month"`
	LeadTimeDays    int    `json:"lead_time_days"`
	SafetyStockDays int    `json:"safety_stock_days"`
}

// CPFRDashboardPayload is the comprehensive response served by GET /api/v1/analytics/cpfr.
type CPFRDashboardPayload struct {
	TenantID      string `json:"tenant_id"`
	RetailerChain string `json:"retailer_chain"`
	// ChainsWithoutDiscountProfile are the chain keys in view with no saved discount profile: their
	// cost uses the default terms and the page says so.
	ChainsWithoutDiscountProfile []string `json:"chains_without_discount_profile,omitempty"`
	SourceFilename           string                    `json:"source_filename"`
	TotalRecords             int                       `json:"total_records"`
	ActiveSKUsCount          int                       `json:"active_skus_count"`
	ActiveRepsCount          int                       `json:"active_reps_count"`
	SalesManagerName         string                    `json:"sales_manager_name"`
	KAOfficerName            string                    `json:"ka_officer_name"`
	Jan2026SellInEGP         float64                   `json:"jan_2026_sell_in_egp"`
	Jan2026SellOutEGP        float64                   `json:"jan_2026_sell_out_egp"`
	Jan2026GapEGP            float64                   `json:"jan_2026_gap_egp"`
	Jan2026SellThroughPct    float64                   `json:"jan_2026_sell_through_pct"`
	YTD2026SellInEGP         float64                   `json:"ytd_2026_sell_in_egp"`
	YTD2026SellInCases       float64                   `json:"ytd_2026_sell_in_cases"`
	YTD2026WeightTons        float64                   `json:"ytd_2026_weight_tons"`
	YTD2026ExpectedEGP       float64                   `json:"ytd_2026_expected_egp"`
	OctW1W2ActualEGP         float64                   `json:"oct_w1w2_actual_egp"`
	OctW1W2ActualCases       float64                   `json:"oct_w1w2_actual_cases"`
	OctProjectedMonthEndEGP  float64                   `json:"oct_projected_month_end_egp"`
	OctProjectedCases        float64                   `json:"oct_projected_cases"`
	MTRevenueEGP             float64                   `json:"mt_revenue_egp"`
	MTSharePct               float64                   `json:"mt_share_pct"`
	CCRevenueEGP             float64                   `json:"cc_revenue_egp"`
	CCSharePct               float64                   `json:"cc_share_pct"`
	TotalEstimatedStockCases float64                   `json:"total_estimated_stock_cases"`
	TotalEstimatedStockEGP   float64                   `json:"total_estimated_stock_egp"`
	TotalSuggestedPOCases    int                       `json:"total_suggested_po_cases"`
	TotalSuggestedPOEGP      float64                   `json:"total_suggested_po_egp"`
	TotalSuggestedPOTons     float64                   `json:"total_suggested_po_tons"`
	UrgentReplenishmentCount int                       `json:"urgent_replenishment_count"`
	OverstockAlertCount      int                       `json:"overstock_alert_count"`
	LeadTimeDays             int                       `json:"lead_time_days"`
	SafetyStockDays          int                       `json:"safety_stock_days"`

	// Dynamic Matched Period (Sell-In × Sell-Out × Product Master) KPIs
	MatchedMonthsCount              int     `json:"matched_months_count"`                 // عدد الأشهر المتطابقة فعلياً (e.g. 8: Jan-Aug)
	MatchedPeriodLabel              string  `json:"matched_period_label"`                 // "يناير - أغسطس 2026 (8 أشهر متطابقة)"
	MatchedSellInCases              float64 `json:"matched_sell_in_cases"`                // إجمالي التوريد في الأشهر المتطابقة بالكرتونة
	MatchedSellInValueExclVATEGP    float64 `json:"matched_sell_in_value_excl_vat_egp"`   // إجمالي التوريد صافي بدون ضريبة في الأشهر المتطابقة
	MatchedSellInGrossInclVATEGP    float64 `json:"matched_sell_in_gross_incl_vat_egp"`   // إجمالي التوريد شامل الضريبة 14% في الأشهر المتطابقة
	MatchedSellOutUnits             int     `json:"matched_sell_out_units"`               // إجمالي مبيعات الكاشير بالقطعة في الأشهر المتطابقة
	MatchedSellOutCases             float64 `json:"matched_sell_out_cases"`               // إجمالي مبيعات الكاشير بالكرتونة (بشد الكارتة الحقيقي)
	MatchedSellOutPOSValueEGP       float64 `json:"matched_sell_out_pos_value_egp"`       // إجمالي مبيعات الكاشير بسعر المستهلك بالجنيه
	MatchedSellOutFactoryCostEGP    float64 `json:"matched_sell_out_factory_cost_egp"`    // تكلفة مبيعات الكاشير بسعر فاتورة المصنع (شامل الضريبة)
	MatchedSellOutFactoryCostExclVATEGP float64 `json:"matched_sell_out_factory_cost_excl_vat_egp"` // نفس التكلفة بدون ضريبة السلسلة (أساس هامش السلسلة)
	MatchedRemainingCases           float64 `json:"matched_remaining_cases"`              // الرصيد الدفتري الفعلي المتبقي بنهاية الفترة المتطابقة (كرتونة)
	MatchedRemainingFactoryValueEGP float64 `json:"matched_remaining_factory_value_egp"`  // قيمة الرصيد الدفتري المتبقي بسعر المصنع (ج.م)
	MatchedSellThroughPct           float64 `json:"matched_sell_through_pct"`             // نسبة التصريف الحقيقية بالكرتونة %
	MatchedChainGrossMarginEGP      float64 `json:"matched_chain_gross_margin_egp"`       // إجمالي ربح السلسلة المحقق (POS - Factory Cost)
	MatchedChainGrossMarginPct      float64 `json:"matched_chain_gross_margin_pct"`       // متوسط هامش ربح السلسلة المحقق %
	MatchedSellOutValueWithCostEGP  float64 `json:"matched_sell_out_value_with_cost_egp"` // مبيعات الكاشير التي لها تكلفة حقيقية (أساس الربح)
	MatchedMissingCostSellOutEGP    float64 `json:"matched_missing_cost_sell_out_egp"`    // مبيعات مستبعدة من الربح لعدم وجود تكلفة حقيقية
	MatchedMissingCostSellOutUnits  int     `json:"matched_missing_cost_sell_out_units"`
	MissingCostItems                []MissingCostItem `json:"missing_cost_items"`    // أصناف بدون سعر/تكلفة حقيقية مطلوبة من ادكو
	MatchedYoYUnitsGrowthPct        float64 `json:"matched_yoy_units_growth_pct"`         // نمو مبيعات القطع 2026 مقابل 2025 لنفس الأشهر %
	MatchedYoYValueGrowthPct        float64 `json:"matched_yoy_value_growth_pct"`         // نمو مبيعات القيمة 2026 مقابل 2025 لنفس الأشهر %
	MatchedYoYAvailable             bool    `json:"matched_yoy_available"`                // false = no matched month has last-year Sell-Out (show "—")
	PendingSellOutMonthsCount       int     `json:"pending_sell_out_months_count"`        // عدد أشهر التوريد بانتظار شيت الكاشير (e.g. 2: Sep-Oct)
	PendingSellOutPeriodLabel       string  `json:"pending_sell_out_period_label"`        // "سبتمبر - أكتوبر 2026"
	PendingSellOutCases             float64 `json:"pending_sell_out_cases"`               // كراتين موردة في سبتمبر وأكتوبر بانتظار شيت الكاشير
	PendingSellOutValueEGP          float64 `json:"pending_sell_out_value_egp"`            // قيمة التوريد في سبتمبر وأكتوبر بانتظار شيت الكاشير
	YTD2026GrossInclVATEGP          float64 `json:"ytd_2026_gross_incl_vat_egp"`          // إجمالي التوريد السنوي شامل الضريبة 14%
	YTD2026VATAmountEGP             float64 `json:"ytd_2026_vat_amount_egp"`              // إجمالي ضريبة القيمة المضافة 14% السنوية
	YTD2026TotalUnits               int     `json:"ytd_2026_total_units"`                 // إجمالي الوحدات (القطع) الموردة سنوياً

	MonthlyReconciliation    []ReconciliationMonthItem `json:"monthly_reconciliation"`
	InventoryAndPOItems      []SKUBranchInventoryItem  `json:"inventory_and_po_items"`
	BrandForecasts           []BrandForecastItem       `json:"brand_forecasts"`
	RegionPerformances       []RegionPerformanceItem   `json:"region_performances"`
	SalesRepScorecards       []SalesRepScorecard       `json:"sales_rep_scorecards"`
	PromoAndReturns          PromoAndReturnSummary     `json:"promo_and_returns"`

	// DataReady is false when the tenant has no Sell-In and no Sell-Out rows (answered with 200).
	DataReady       bool               `json:"data_ready"`
	Year            int                `json:"year"`
	Month           int                `json:"month"` // 0 = whole year
	PeriodLabel     string             `json:"period_label"`
	AvailableYears  []int              `json:"available_years"`
	AvailableMonths []int              `json:"available_months"`
	ChainOptions    []CPFROption       `json:"chain_options"`
	RegionOptions   []CPFROption       `json:"region_options"`
	SectorOptions   []CPFROption       `json:"sector_options"`
	Applied         CPFRAppliedFilters `json:"applied_filters"`
	Scope           CPFRScope          `json:"scope"`
	Summary         CPFRPeriodSummary  `json:"summary"`
	Forecast        CPFRForecast       `json:"forecast"`
	StockCounts     CPFRStockCounts    `json:"stock_counts"`
	// POTotalItems is the number of SKU × region rows matching the filters before po_limit.
	POTotalItems            int      `json:"po_total_items"`
	SellThroughThresholdPct float64  `json:"sell_through_threshold_pct"`
	IsEstimated             bool     `json:"is_estimated"`
	EstimateNotes           []string `json:"estimate_notes"`
	RejectedSellOutRows     int                      `json:"rejected_sell_out_rows"`
	// RepDataAvailable is false when no uploaded Sell-In row names a real sales rep (chain files
	// carry only a team placeholder), so the page explains it instead of listing a fake rep.
	RepDataAvailable        bool                     `json:"rep_data_available"`
	PendingSellOutMonths    []int                    `json:"pending_sell_out_months"`
	ChainBreakdown          []CPFRChainBreakdownItem `json:"chain_breakdown"`
	// Sections lists the page sections whose heavy lists are included (reconciliation, stock,
	// forecast, breakdown); empty means every list is included.
	Sections []string `json:"sections"`
}

// TargetSKUBreakdown represents the SKU-level target allocation inside a specific branch or rolled up across an entire chain.
type TargetSKUBreakdown struct {
	ItemCode                 string  `json:"item_code,omitempty"`
	Barcode                  string  `json:"barcode,omitempty"`
	UnitsPerCarton           int     `json:"units_per_carton,omitempty"`
	DepartmentAr             string  `json:"department_ar,omitempty"`
	OfficialCartonExclVATEGP float64 `json:"official_carton_excl_vat_egp,omitempty"`
	OfficialCartonInclVATEGP float64 `json:"official_carton_incl_vat_egp,omitempty"`
	TargetPieces             int     `json:"target_pieces,omitempty"`
	ActualPieces             int     `json:"actual_pieces,omitempty"`
	SKUName                  string  `json:"sku_name"`
	Brand                    string  `json:"brand"`
	Sector                   string  `json:"sector"` // "MT" | "CC"
	SubCategory              string  `json:"sub_category"`
	SharePct                 float64 `json:"share_pct"`
	CasePriceEGP             float64 `json:"case_price_egp"`
	TargetRevenueEGP         float64 `json:"target_revenue_egp"`
	TargetUnits              float64 `json:"target_units"` // Cases for Sell-In
	TargetWeightTons         float64 `json:"target_weight_tons"`
	ActualRevenueEGP         float64 `json:"actual_revenue_egp"`
	ActualUnits              float64 `json:"actual_units"`
	ActualWeightTons         float64 `json:"actual_weight_tons"`
	ExpectedRevenueEGP       float64 `json:"expected_revenue_egp"`
	ExpectedUnits            float64 `json:"expected_units"`
	VarianceRevenueEGP       float64 `json:"variance_revenue_egp"`
	VarianceUnits            float64 `json:"variance_units"`
	AchievementPct           float64 `json:"achievement_pct"`
	RemainingStockCases      float64 `json:"remaining_stock_cases"`
	StockStatus              string  `json:"stock_status"`    // "urgent_replenishment" | "optimal" | "overstock"
	StockStatusAr            string  `json:"stock_status_ar"` // "سحب عالي / أولوية توريد" | "رصيد آمن ومتوازن" | "تكدس مخزني - تهدئة توريد"
	PromoSharePct            float64 `json:"promo_share_pct"`
	// Derived Sell-In targets only (TargetUnits/ActualUnits are then PIECES, the primary metric).
	// TargetCases/ActualCases are nil when the pack size is missing in the Product Master.
	TargetCases     *float64 `json:"target_cases,omitempty"`
	ActualCases     *float64 `json:"actual_cases,omitempty"`
	UnitCostEGP     float64  `json:"unit_cost_egp,omitempty"`
	CostMissing     bool     `json:"cost_missing,omitempty"`
	PackSizeMissing bool     `json:"pack_size_missing,omitempty"`
}

// TargetBranchBreakdown represents the Branch-level target allocation inside a chain, along with all SKUs allocated to that branch.
type TargetBranchBreakdown struct {
	BranchCode          string               `json:"branch_code"`
	BranchName          string               `json:"branch_name"`
	RegionCode          string               `json:"region_code"`
	Governorate         string               `json:"governorate"`
	SalesRep            string               `json:"sales_rep"`
	KAOfficer           string               `json:"ka_officer"`
	ShareOfChainPct     float64              `json:"share_of_chain_pct"`
	ActiveSKUsCount     int                  `json:"active_skus_count"`
	TargetRevenueEGP    float64              `json:"target_revenue_egp"`
	TargetUnits         float64              `json:"target_units"`
	TargetWeightTons    float64              `json:"target_weight_tons"`
	GrossTargetUnits    float64              `json:"gross_target_units"`
	ActualRevenueEGP    float64              `json:"actual_revenue_egp"`
	ActualUnits         float64              `json:"actual_units"`
	ActualWeightTons    float64              `json:"actual_weight_tons"`
	ExpectedRevenueEGP  float64              `json:"expected_revenue_egp"`
	ExpectedUnits       float64              `json:"expected_units"`
	VarianceRevenueEGP  float64              `json:"variance_revenue_egp"`
	VarianceUnits       float64              `json:"variance_units"`
	AchievementRevPct   float64              `json:"achievement_rev_pct"`
	AchievementUnitsPct float64              `json:"achievement_units_pct"`
	Status              string               `json:"status"`
	StatusAr            string               `json:"status_ar"`
	SKUs                []TargetSKUBreakdown `json:"skus"`
	// Derived Sell-In targets only: TargetUnits/ActualUnits are pieces; cases are nil without a pack size.
	TargetCases *float64 `json:"target_cases,omitempty"`
	ActualCases *float64 `json:"actual_cases,omitempty"`
	// Derived Sell-In targets only: the «غير محدد الفرع» line — Sell-In rows that name no branch (or a
	// branch that is not a known store). Never distributed over the branches; not in BranchesCount.
	Unassigned bool `json:"unassigned,omitempty"`
}

// TargetBrandBreakdown summarizes the chain target allocation by Brand & Sector (MT vs CC).
type TargetBrandBreakdown struct {
	Brand              string  `json:"brand"`
	Sector             string  `json:"sector"`
	SectorNameAr       string  `json:"sector_name_ar"`
	SharePct           float64 `json:"share_pct"`
	ActiveSKUsCount    int     `json:"active_skus_count"`
	TargetRevenueEGP   float64 `json:"target_revenue_egp"`
	TargetUnits        float64 `json:"target_units"`
	TargetWeightTons   float64 `json:"target_weight_tons"`
	ActualRevenueEGP   float64 `json:"actual_revenue_egp"`
	ActualUnits        float64 `json:"actual_units"`
	ExpectedRevenueEGP float64 `json:"expected_revenue_egp"`
	VarianceRevenueEGP float64 `json:"variance_revenue_egp"`
	VarianceUnits      float64 `json:"variance_units"`
	AchievementPct     float64 `json:"achievement_pct"`
}

// TargetSalesRepQuota summarizes the automatic target quota assigned to each Field Sales Rep & KA Officer based on their branches/SKUs.
type TargetSalesRepQuota struct {
	SalesRep           string  `json:"sales_rep"`
	KAOfficer          string  `json:"ka_officer"`
	SalesManager       string  `json:"sales_manager"`
	RegionCode         string  `json:"region_code"`
	Governorate        string  `json:"governorate"`
	BranchesCount      int     `json:"branches_count"`
	ActiveSKUsCount    int     `json:"active_skus_count"`
	SharePct           float64 `json:"share_pct"`
	TargetRevenueEGP   float64 `json:"target_revenue_egp"`
	TargetUnits        float64 `json:"target_units"`
	TargetWeightTons   float64 `json:"target_weight_tons"`
	ActualRevenueEGP   float64 `json:"actual_revenue_egp"`
	ActualUnits        float64 `json:"actual_units"`
	ExpectedRevenueEGP float64 `json:"expected_revenue_egp"`
	VarianceRevenueEGP float64 `json:"variance_revenue_egp"`
	AchievementPct     float64 `json:"achievement_pct"`
	MTTargetRevenueEGP float64 `json:"mt_target_revenue_egp"`
	CCTargetRevenueEGP float64 `json:"cc_target_revenue_egp"`
}

// TargetMonthBreakdown breaks down an annual or multi-month target across individual calendar months using historical seasonality.
type TargetMonthBreakdown struct {
	Year                int     `json:"year"`
	Month               int     `json:"month"`
	MonthLabelAr        string  `json:"month_label_ar"`
	MonthLabelEn        string  `json:"month_label_en"`
	SeasonalitySharePct float64 `json:"seasonality_share_pct"`
	TargetRevenueEGP    float64 `json:"target_revenue_egp"`
	TargetUnits         float64 `json:"target_units"`
	TargetWeightTons    float64 `json:"target_weight_tons"`
	ActualRevenueEGP    float64 `json:"actual_revenue_egp"`
	ActualUnits         float64 `json:"actual_units"`
	ExpectedRevenueEGP  float64 `json:"expected_revenue_egp"`
	VarianceRevenueEGP  float64 `json:"variance_revenue_egp"`
	AchievementPct      float64 `json:"achievement_pct"`
	// HasActuals is true when the month has at least one in-scope Sell-Out row (even if revenue is 0).
	HasActuals bool `json:"has_actuals"`
}

// TargetRecord represents a saved Sell-Out or Sell-In target for a tenant, chain, period (year/month), and optional branch/category.
type TargetRecord struct {
	ID               string  `json:"id"`
	TenantID         string  `json:"tenant_id"`
	TargetType       string  `json:"target_type"` // "sell_out" | "sell_in"
	RetailerChain    string  `json:"retailer_chain"`
	ChainDisplayName string  `json:"chain_display_name"`
	Year             int     `json:"year"`
	Month            int     `json:"month"` // 0 = Full Year, 1..12 = specific month
	MonthLabel       string  `json:"month_label"`
	BranchName       string  `json:"branch_name"`
	Category         string  `json:"category"`
	TargetRevenueEGP float64 `json:"target_revenue_egp"`
	TargetUnits      float64 `json:"target_units"` // Units for Sell-Out, Cases for Sell-In
	Notes            string  `json:"notes"`
	UpdatedAt        string  `json:"updated_at"`
	// Origin is "market_share" for share-wizard targets, empty/value for classic entry.
	Origin string `json:"origin,omitempty"`
	// ShareMeta is set when Origin is market_share; detail page still uses revenue/units.
	ShareMeta *ShareTargetMeta `json:"share_meta,omitempty"`
	// ExplicitUnitPriceEGP optionally overrides the Product Master cost price per piece when a Sell-Out
	// target is valued for its derived Sell-In target. Zero (default) = use the Product Master cost.
	ExplicitUnitPriceEGP float64 `json:"explicit_unit_price_egp,omitempty"`

	// Materialized derived Sell-In target (TargetType "sell_in", ID derived_si_from_{SourceTargetID}),
	// written by the server whenever its Sell-Out target is saved. Only quantities are stored: value
	// (pieces x cost) and cases (pieces / pack) are computed on read from the current Product Master.
	Derived         bool                `json:"derived,omitempty"`
	SourceTargetID  string              `json:"source_target_id,omitempty"`
	SourceUpdatedAt string              `json:"source_updated_at,omitempty"`
	DerivedVersion  int                 `json:"derived_version,omitempty"`
	DerivedLines    []DerivedSellInLine `json:"derived_lines,omitempty"`
}

// DerivedSellInLine is the target quantity (pieces) of one branch x SKU of a materialized Sell-In target.
type DerivedSellInLine struct {
	BranchKey  string `json:"branch_key,omitempty"`
	BranchName string `json:"branch_name,omitempty"`
	SKUKey     string `json:"sku_key,omitempty"`
	SKUName    string `json:"sku_name,omitempty"`
	// ItemCode is the Product Master item matched when the line was materialized ("" = unmatched).
	ItemCode    string `json:"item_code,omitempty"`
	Category    string `json:"category,omitempty"`
	Pieces      int64  `json:"pieces"`
	Unallocated bool   `json:"unallocated,omitempty"`
}

// TargetComparisonItem combines a saved TargetRecord with real-time Actual performance and comprehensive hierarchical drill-down (Chain -> Branch -> SKU).
type TargetComparisonItem struct {
	ID                      string                  `json:"id"`
	TenantID                string                  `json:"tenant_id"`
	TargetType              string                  `json:"target_type"`
	RetailerChain           string                  `json:"retailer_chain"`
	ChainDisplayName        string                  `json:"chain_display_name"`
	Year                    int                     `json:"year"`
	Month                   int                     `json:"month"`
	MonthLabel              string                  `json:"month_label"`
	BranchName              string                  `json:"branch_name"`
	Category                string                  `json:"category"`
	TargetRevenueEGP        float64                 `json:"target_revenue_egp"`
	ActualRevenueEGP        float64                 `json:"actual_revenue_egp"`
	VarianceRevenueEGP      float64                 `json:"variance_revenue_egp"`
	AchievementRevPct       float64                 `json:"achievement_rev_pct"`
	TargetUnits             float64                 `json:"target_units"`
	ActualUnits             float64                 `json:"actual_units"`
	VarianceUnits           float64                 `json:"variance_units"`
	AchievementUnitsPct     float64                 `json:"achievement_units_pct"`
	TargetWeightTons        float64                 `json:"target_weight_tons"`
	ActualWeightTons        float64                 `json:"actual_weight_tons"`
	ExpectedRevenueEGP      float64                 `json:"expected_revenue_egp"`
	ExpectedUnits           float64                 `json:"expected_units"`
	ExpectedAchievementPct  float64                 `json:"expected_achievement_pct"`
	AvgCasePriceEGP         float64                 `json:"avg_case_price_egp"`
	HistoricalReturnRatePct float64                 `json:"historical_return_rate_pct"`
	GrossTargetRevenueEGP   float64                 `json:"gross_target_revenue_egp"`
	GrossTargetUnits        float64                 `json:"gross_target_units"`
	PromoSharePct           float64                 `json:"promo_share_pct"`
	PromoTargetRevenueEGP   float64                 `json:"promo_target_revenue_egp"`
	RegularTargetRevenueEGP float64                 `json:"regular_target_revenue_egp"`
	MTTargetRevenueEGP      float64                 `json:"mt_target_revenue_egp"`
	CCTargetRevenueEGP      float64                 `json:"cc_target_revenue_egp"`
	BranchesCount           int                     `json:"branches_count"`
	ActiveSKUsCount         int                     `json:"active_skus_count"`
	// HasActuals is false when the target period has no actual rows in scope (e.g. a future year).
	// Such a target is not comparable: achieved / achievement / gap must read "—", never 0.
	HasActuals              bool                    `json:"has_actuals"`
	Status                  string                  `json:"status"`    // "exceeded" | "on_track" | "at_risk" | "no_data"
	StatusAr                string                  `json:"status_ar"` // "تجاوز المستهدف" | "قيد التحقيق" | "أقل من المستهدف"
	Notes                   string                  `json:"notes"`
	UpdatedAt               string                  `json:"updated_at"`
	Origin                  string                  `json:"origin,omitempty"`
	ShareMeta               *ShareTargetMeta        `json:"share_meta,omitempty"`
	// Derived Sell-In targets (target_type sell_in): computed on read from a Sell-Out target.
	// TargetUnits/ActualUnits are then PIECES (1:1 with the Sell-Out target); cases = pieces / pack size.
	Derived                bool     `json:"derived,omitempty"`
	SourceTargetID         string   `json:"source_target_id,omitempty"`
	TargetCases            *float64 `json:"target_cases,omitempty"`
	ActualCases            *float64 `json:"actual_cases,omitempty"`
	PackSizeMissingSKUs    int      `json:"pack_size_missing_skus,omitempty"`
	CostMissingSKUs        int      `json:"cost_missing_skus,omitempty"`
	ExcludedFromTotals     bool     `json:"excluded_from_totals,omitempty"`
	ExcludedReason         string   `json:"excluded_reason,omitempty"`
	Branches                []TargetBranchBreakdown `json:"branches"`
	ChainSKUTotals          []TargetSKUBreakdown    `json:"chain_sku_totals"`
	Brands                  []TargetBrandBreakdown  `json:"brands"`
	SalesRepQuotas          []TargetSalesRepQuota   `json:"sales_rep_quotas"`
	MonthlyPhasing          []TargetMonthBreakdown  `json:"monthly_phasing"`
}

// TargetsSummaryResponse returns the list of target comparisons along with rolled-up totals.
type TargetsSummaryResponse struct {
	TenantID                  string                 `json:"tenant_id"`
	TargetType                string                 `json:"target_type"`
	TotalTargetRevenueEGP     float64                `json:"total_target_revenue_egp"`
	TotalActualRevenueEGP     float64                `json:"total_actual_revenue_egp"`
	TotalVarianceEGP          float64                `json:"total_variance_egp"`
	OverallAchievementPct     float64                `json:"overall_achievement_pct"`
	TotalTargetUnits          float64                `json:"total_target_units"`
	TotalActualUnits          float64                `json:"total_actual_units"`
	TotalTargetWeightTons     float64                `json:"total_target_weight_tons"`
	TotalActualWeightTons     float64                `json:"total_actual_weight_tons"`
	TotalExpectedRevenueEGP   float64                `json:"total_expected_revenue_egp"`
	TotalExpectedUnits        float64                `json:"total_expected_units"`
	TotalGrossTargetRevenueEGP float64               `json:"total_gross_target_revenue_egp"`
	TotalGrossTargetUnits     float64                `json:"total_gross_target_units"`
	AvgCasePriceEGP           float64                `json:"avg_case_price_egp"`
	TotalBranchesCovered      int                    `json:"total_branches_covered"`
	TotalSKUsCovered          int                    `json:"total_skus_covered"`
	// Comparable* cover only targets whose period has actual data. Total*Revenue/Units above keep every
	// target (a future-year target counts in TotalTarget*), while achievement and variance are computed
	// on the comparable subset so a future year cannot drag them down.
	ComparableTargetRevenueEGP float64 `json:"comparable_target_revenue_egp"`
	ComparableActualRevenueEGP float64 `json:"comparable_actual_revenue_egp"`
	ComparableTargetsCount     int     `json:"comparable_targets_count"`
	NoDataTargetsCount         int     `json:"no_data_targets_count"`
	NoDataTargetRevenueEGP     float64 `json:"no_data_target_revenue_egp"`
	NoDataTargetUnits          float64 `json:"no_data_target_units"`
	// Derived Sell-In summary (target_type sell_in): quantity (pieces) first, value (EGP) second.
	Derived                   bool     `json:"derived,omitempty"`
	QuantityUnit              string   `json:"quantity_unit,omitempty"` // "pieces"
	TotalTargetCases          *float64 `json:"total_target_cases,omitempty"`
	TotalActualCases          *float64 `json:"total_actual_cases,omitempty"`
	TotalVarianceUnits        float64  `json:"total_variance_units,omitempty"`
	ComparableTargetUnits     float64  `json:"comparable_target_units,omitempty"`
	ComparableActualUnits     float64  `json:"comparable_actual_units,omitempty"`
	OverallAchievementRevPct  float64  `json:"overall_achievement_rev_pct,omitempty"`
	AvailableBrands           []string `json:"available_brands,omitempty"`
	AppliedBrands             []string `json:"applied_brands,omitempty"`
	SellOutTargetsCount       int      `json:"sell_out_targets_count,omitempty"`
	PackSizeMissingSKUsCount  int      `json:"pack_size_missing_skus_count,omitempty"`
	CostMissingSKUsCount      int      `json:"cost_missing_skus_count,omitempty"`
	ExcludedFromTotalsCount   int      `json:"excluded_from_totals_count,omitempty"`
	OverlapWarnings           []TargetOverlapWarning `json:"overlap_warnings,omitempty"`
	Items                     []TargetComparisonItem `json:"items"`
}

// NormalizeBrandKey lowercases and folds Arabic letter variants so
// "فلفيتا" and "فلڤيتا" compare equal.
func NormalizeBrandKey(s string) string {
	s = strings.ToLower(strings.TrimSpace(s))
	s = strings.ReplaceAll(s, "ڤ", "ف")
	s = strings.ReplaceAll(s, "ى", "ي")
	s = strings.ReplaceAll(s, "ة", "ه")
	return s
}

// BrandLabelParts splits "عربي (English)" into Arabic / English / full keys.
func BrandLabelParts(label string) (ar, en, full string) {
	full = NormalizeBrandKey(label)
	if full == "" {
		return "", "", ""
	}
	open := strings.LastIndex(label, "(")
	close := strings.LastIndex(label, ")")
	if open >= 0 && close > open {
		ar = NormalizeBrandKey(label[:open])
		en = NormalizeBrandKey(label[open+1 : close])
		return ar, en, full
	}
	return full, "", full
}

// BrandLabelMatches reports whether an inferred catalog brand matches a UI/API
// brand filter. Accepts full labels ("ديفا (Diva)"), Arabic-only ("ديفا" /
// "فلفيتا"), or English-only ("Diva" / "Velveta"), with ڤ/ف folding.
func BrandLabelMatches(inferred, filter string) bool {
	filter = strings.TrimSpace(filter)
	if filter == "" || filter == "all" || filter == "الكل" || filter == "كل العلامات التجارية" {
		return true
	}
	aAr, aEn, aFull := BrandLabelParts(inferred)
	bAr, bEn, bFull := BrandLabelParts(filter)
	if aFull == "" || bFull == "" {
		return false
	}
	if aFull == bFull {
		return true
	}
	candidates := func(ar, en, full string) []string {
		out := []string{full}
		if ar != "" {
			out = append(out, ar)
		}
		if en != "" {
			out = append(out, en)
		}
		return out
	}
	for _, a := range candidates(aAr, aEn, aFull) {
		for _, b := range candidates(bAr, bEn, bFull) {
			if a == b {
				return true
			}
		}
	}
	return false
}

// InferBrandFromItemName uses AI-grade heuristic brand extraction across Arabic & English FMCG and retail goods.
// It recognizes established brands and dynamically extracts novel brand tokens for any company.
func InferBrandFromItemName(itemName, subCategory string) string {
	s := strings.ToLower(itemName + " " + subCategory)
	switch {
	case strings.Contains(s, "ماكسيل") || strings.Contains(s, "maxel"):
		return "ماكسيل (Maxell)"
	// Divatol is an Adeco Diva-line SKU; match the longer token before "ديفا".
	case strings.Contains(s, "ديفاتول") || strings.Contains(s, "divatol"):
		return "ديفا (Diva)"
	case strings.Contains(s, "ديفا") || strings.Contains(s, "diva"):
		return "ديفا (Diva)"
	case strings.Contains(s, "فلفيتا") || strings.Contains(s, "فلڤيتا") || strings.Contains(s, "velveta"):
		return "فلڤيتا (Velveta)"
	case strings.Contains(s, "فيبا") || strings.Contains(s, "feba"):
		return "فيبا (Feba)"
	case strings.Contains(s, "فيفا") || strings.Contains(s, "viva"):
		return "فيفا (Viva)"
	case strings.Contains(s, "نيفيا") || strings.Contains(s, "nivea"):
		return "نيفيا (Nivea)"
	case strings.Contains(s, "دوف") || strings.Contains(s, "dove"):
		return "دوف (Dove)"
	case strings.Contains(s, "جلاسي") || strings.Contains(s, "جلاسى") || strings.Contains(s, "glassy"):
		return "جلاسي (Glassy)"
	case strings.Contains(s, "سبيد") || strings.Contains(s, "speed"):
		return "سبيد (Speed)"
	case strings.Contains(s, "رابيدو") || strings.Contains(s, "rapido"):
		return "رابيدو (Rapido)"
	case strings.Contains(s, "فما") || strings.Contains(s, "فيما") || strings.Contains(s, "fema"):
		return "فيما (Fema)"
	case strings.Contains(s, "كلوريل") || strings.Contains(s, "clorel"):
		return "كلوريل (Clorel)"
	case strings.Contains(s, "جنرال") || strings.Contains(s, "general"):
		return "جنرال (General)"
	case strings.Contains(s, "أريال") || strings.Contains(s, "اريال") || strings.Contains(s, "ariel"):
		return "أريال (Ariel)"
	case strings.Contains(s, "برسيل") || strings.Contains(s, "persil"):
		return "برسيل (Persil)"
	case strings.Contains(s, "أوكسى") || strings.Contains(s, "اوكسى") ||
		strings.Contains(s, "أوكسي") || strings.Contains(s, "اوكسي") ||
		strings.Contains(s, "oxi"):
		return "أوكسي (Oxi)"
	case strings.Contains(s, "كلوركس") || strings.Contains(s, "clorox"):
		return "كلوركس (Clorox)"
	case strings.Contains(s, "ديتول") || strings.Contains(s, "dettol"):
		return "ديتول (Dettol)"
	case strings.Contains(s, "فاين") || strings.Contains(s, "fine"):
		return "فاين (Fine)"
	case strings.Contains(s, "زينة") || strings.Contains(s, "zeina"):
		return "زينة (Zeina)"
	case strings.Contains(s, "بامبرز") || strings.Contains(s, "pampers"):
		return "بامبرز (Pampers)"
	case strings.Contains(s, "مولفيكس") || strings.Contains(s, "molfix"):
		return "مولفيكس (Molfix)"
	case strings.Contains(s, "جهينة") || strings.Contains(s, "juhayna"):
		return "جهينة (Juhayna)"
	case strings.Contains(s, "المراعي") || strings.Contains(s, "almarai"):
		return "المراعي (Almarai)"
	case strings.Contains(s, "ليبتون") || strings.Contains(s, "lipton"):
		return "ليبتون (Lipton)"
	case strings.Contains(s, "نسكافيه") || strings.Contains(s, "nescafe"):
		return "نسكافيه (Nescafe)"
	case strings.Contains(s, "بيبسي") || strings.Contains(s, "pepsi"):
		return "بيبسي (Pepsi)"
	case strings.Contains(s, "كوكاكولا") || strings.Contains(s, "coca"):
		return "كوكاكولا (Coca-Cola)"
	default:
		clean := strings.TrimSpace(strings.TrimLeft(itemName, "* "))
		if clean == "" {
			if subCategory != "" {
				return subCategory
			}
			return "أصناف عامة"
		}
		parts := strings.Fields(clean)
		if len(parts) > 0 && parts[0] == "عرض" && len(parts) > 1 {
			parts = parts[1:]
		}
		// Skip generic placeholders that are not real brand tokens.
		for len(parts) > 0 && (parts[0] == "منافس" || parts[0] == "المنافس") {
			parts = parts[1:]
		}
		if len(parts) > 0 {
			first := parts[0]
			if len([]rune(first)) >= 2 {
				if len(parts) > 1 && (parts[1] == "ماجيك" || parts[1] == "جولد" || parts[1] == "بلس" || strings.EqualFold(parts[1], "Magic") || strings.EqualFold(parts[1], "Gold") || strings.EqualFold(parts[1], "Plus")) {
					return first + " " + parts[1]
				}
				return first
			}
		}
		return "أصناف عامة"
	}
}




// MissingCostItem is a Sell-Out item with no real factory cost (not in the Sell-Out sheet
// and not resolvable from the product master). Its cost and margin are left empty.
type MissingCostItem struct {
	ItemCode        string   `json:"item_code"`
	Barcode         string   `json:"barcode"`
	SKUName         string   `json:"sku_name"`
	Chains          []string `json:"chains"`
	UnitsSold       int      `json:"units_sold"`
	SalesValueEGP   float64  `json:"sales_value_egp"`
	Reason          string   `json:"reason"`    // not_in_master | no_price_in_master
	ReasonAr        string   `json:"reason_ar"`
	MasterItemCode  string   `json:"master_item_code,omitempty"`
	MasterName      string   `json:"master_name,omitempty"`
}
