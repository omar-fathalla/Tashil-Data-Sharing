package bigquery

import (
	"context"
	"fmt"
	"math"
	"strings"

	"github.com/tashil/data-sharing/backend/internal/domain"
)

// SetSellInRecords stores parsed Supplier Sell-In & Forecasting Plan rows for a tenant,
// merging cumulatively by (RetailerChain, Year, MonthNum) and SourceFilename so uploading a Sell-In file
// month-by-month (e.g. Jan, then Feb, then Mar) preserves all previously uploaded months and chains.
func (c *Client) SetSellInRecords(ctx context.Context, tenantID, filename string, records []domain.SellInRecord) error {
	// A record without a real (year, month) is never stored: there is no default year or month.
	bad := 0
	for i := range records {
		if records[i].Year <= 0 || records[i].MonthNum < 1 || records[i].MonthNum > 12 {
			bad++
		}
	}
	if bad > 0 {
		return &SellInMissingPeriodError{Filename: filename, Rows: bad}
	}
	c.mu.Lock()
	defer c.mu.Unlock()
	c.bumpSourceVersion()

	if c.sellInRecords == nil {
		c.sellInRecords = make(map[string][]domain.SellInRecord)
	}
	if c.sellInFilename == nil {
		c.sellInFilename = make(map[string]string)
	}

	normTenant := normalizeTenantKey(tenantID)
	normFile := strings.TrimSpace(filename)
	// Plan workbook rows are not Sell-In: they go to the Plan store and take no part in the merge below.
	records, planRecords := splitSellInPlan(normFile, records)
	c.putSellInPlanLocked(normTenant, planRecords)
	records = domain.WithoutQATestSellIn(normTenant, records)
	if len(records) == 0 && len(planRecords) > 0 {
		return nil
	}
	type chainYearMonth struct {
		chain string
		year  int
		month int
	}
	incomingPeriods := make(map[chainYearMonth]bool)
	incomingChains := make(map[string]bool)
	memo := sellInMatchMemo{}
	for i := range records {
		if records[i].TenantID == "" {
			records[i].TenantID = normTenant
		}
		c.enrichSellInRecordMemoLocked(&records[i], memo)
		ch := strings.ToLower(strings.TrimSpace(records[i].RetailerChain))
		if ch == "" {
			ch = "fathalla"
			records[i].RetailerChain = ch
		}
		if strings.TrimSpace(records[i].SourceFilename) == "" {
			records[i].SourceFilename = normFile
		}
		yr, mn := records[i].Year, records[i].MonthNum
		incomingChains[ch] = true
		incomingPeriods[chainYearMonth{chain: ch, year: yr, month: mn}] = true
	}

	existing := c.sellInRecords[normTenant]
	merged := make([]domain.SellInRecord, 0, len(existing)+len(records))
	for _, oldRec := range existing {
		oldChain := strings.ToLower(strings.TrimSpace(oldRec.RetailerChain))
		if oldChain == "" {
			oldChain = "fathalla"
		}
		oldYr, oldMn := oldRec.Year, oldRec.MonthNum
		// Replace if same filename+chain was re-uploaded, OR if same (chain, year, month) is being updated
		if normFile != "" && strings.EqualFold(strings.TrimSpace(oldRec.SourceFilename), normFile) && incomingChains[oldChain] {
			continue
		}
		if incomingPeriods[chainYearMonth{chain: oldChain, year: oldYr, month: oldMn}] {
			continue
		}
		merged = append(merged, oldRec)
	}
	merged = append(merged, records...)

	c.sellInRecords[normTenant] = merged
	c.sellInFilename[normTenant] = filename
	return nil
}

func normalizeTenantKey(tenantID string) string {
	t := strings.ToLower(strings.TrimSpace(tenantID))
	switch t {
	case "", "adeco", "adco", "tenant-adeco", "tenant-adco":
		return "tenant-adeco"
	case "unilever", "tenant-unilever":
		return "tenant-unilever"
	case "pepsi", "pepsico", "tenant-pepsi":
		return "tenant-pepsi"
	default:
		if !strings.HasPrefix(t, "tenant-") {
			return "tenant-" + t
		}
		return t
	}
}

func inferBrandAndSectorFromSKU(skuName, category string) (string, string) {
	b := domain.InferBrandFromItemName(skuName, category)
	sec := "MT"
	if strings.Contains(b, "Rapido") || strings.Contains(b, "رابيدو") {
		sec = "CC"
	}
	return b, sec
}

// extractYearAndMonthFromDate reads a Sell-Out date strictly; (0, 0) when it cannot be parsed.
func extractYearAndMonthFromDate(dateStr string) (int, int) {
	y, m, ok := parseCPFRSellOutDate(dateStr)
	if !ok {
		return 0, 0
	}
	return y, m
}

func round2(v float64) float64 {
	return math.Round(v*100.0) / 100.0
}

// SellInMissingPeriodError rejects a Sell-In write whose records have no real year or month.
type SellInMissingPeriodError struct {
	Filename string
	Rows     int
}

func (e *SellInMissingPeriodError) Error() string {
	return fmt.Sprintf("الملف %s فيه %d صف من غير شهر أو سنة واضحة، ومفيش حاجة اتحفظت", e.Filename, e.Rows)
}
