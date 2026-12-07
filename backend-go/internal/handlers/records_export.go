package handlers

import (
	"encoding/csv"
	"fmt"
	"net/http"
	"strconv"
	"strings"

	"github.com/tashil/data-sharing/backend/internal/domain"
	"github.com/tashil/data-sharing/backend/internal/middleware"
)

var recordsExportHeader = []string{
	"التاريخ", "السلسلة", "كود الفرع", "الفرع", "كود الصنف", "الباركود", "اسم الصنف", "الفئة", "المورد",
	"الكمية (قطعة)", "الكراتين", "صافي المبيعات (غير شامل الضريبة)", "سعر البيع", "السعر الاسترشادي",
	"تكلفة القطعة على السلسلة (غير شامل الضريبة)", "إجمالي التكلفة", "مجمل ربح السلسلة", "هامش السلسلة %",
}

// HandleRecordsExport serves GET /api/v1/analytics/records/export: every Sell-Out row matching the
// explorer filter (no page limit) as UTF-8 CSV with a BOM so Excel opens Arabic correctly. Cost
// columns are blank when the price list does not cover the row's month, and for roles without cost access.
func (h *AnalyticsHandler) HandleRecordsExport(w http.ResponseWriter, r *http.Request) {
	tenantID, err := middleware.EnforceTenantRLS(r)
	if err != nil {
		http.Error(w, `{"error":"unauthorized tenant context"}`, http.StatusUnauthorized)
		return
	}
	scopeChain, scopeRegion, ok := readScope(w, r)
	if !ok {
		return
	}
	showCost := requestCanSeeCost(r)
	filter := h.recordsFilterFromRequest(r, tenantID, scopeChain)
	rows, _, err := h.bqRepo.GetSellOutRecords(r.Context(), tenantID, filter)
	if err != nil {
		http.Error(w, `{"error":"failed to query sell out records"}`, http.StatusInternalServerError)
		return
	}
	if scopeRegion != "" {
		rows = filterSellOutByRegion(rows, scopeRegion)
	}

	w.Header().Set("Content-Type", "text/csv; charset=utf-8")
	w.Header().Set("Content-Disposition", fmt.Sprintf(`attachment; filename="%s"`, recordsExportFilename(filter.StartDate, filter.EndDate)))
	w.Header().Set("X-Total-Count", strconv.Itoa(len(rows)))
	_, _ = w.Write([]byte("\uFEFF"))
	cw := csv.NewWriter(w)
	_ = cw.Write(recordsExportHeader)
	num := func(v float64, decimals int) string { return strconv.FormatFloat(v, 'f', decimals, 64) }
	for _, rec := range rows {
		unitCost, totalCost, gp, margin := "", "", "", ""
		if showCost && rec.FactoryUnitCost > 0 && rec.TotalFactoryCost > 0 {
			unitCost, totalCost, gp, margin = num(rec.FactoryUnitCost, 3), num(rec.TotalFactoryCost, 2), num(rec.RetailerGrossProfit, 2), num(rec.RetailerMarginPct, 1)
		}
		_ = cw.Write([]string{
			rec.TransactionDate, rec.RetailerChain, rec.StoreID, rec.StoreName, rec.ItemCode, rec.Barcode, rec.SKUName,
			domain.NormalizeProductCategory(rec.Category), rec.Supplier,
			strconv.Itoa(rec.QuantitySold), num(rec.CartonsSold, 2), num(rec.NetRevenue, 2), num(rec.UnitPrice, 2), num(rec.RecommendedPrice, 2),
			unitCost, totalCost, gp, margin,
		})
	}
	cw.Flush()
}

func recordsExportFilename(start, end string) string {
	name := "sell_out"
	for _, d := range []string{start, end} {
		if d = strings.TrimSpace(d); d != "" {
			name += "_" + strings.Map(func(r rune) rune {
				if (r >= '0' && r <= '9') || r == '-' {
					return r
				}
				return -1
			}, d)
		}
	}
	return name + ".csv"
}
