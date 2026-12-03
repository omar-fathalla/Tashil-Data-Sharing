package bigquery

import (
	"context"
	"testing"

	"github.com/tashil/data-sharing/backend/internal/domain"
)

func TestQATestChainsAndItemsHiddenForAdeco(t *testing.T) {
	ctx := context.Background()
	c := NewClient("p", "d", true)
	fact := func(id, tenant, chain, sku string) domain.SellOutFact {
		return domain.SellOutFact{RecordID: id, TenantID: tenant, RetailerChain: chain, StoreID: "s1", SKUName: sku,
			QuantitySold: 1, NetRevenue: 100, TransactionDate: "2026-10-31", IsOwnBrand: true}
	}
	if err := c.ReplaceTenantFacts(ctx, "tenant-adeco", []domain.SellOutFact{
		fact("a", "tenant-adeco", "fathalla", "فيبا 1 لتر"),
		fact("b", "tenant-adeco", "qa_test", "فيبا 1 لتر"),
		fact("c", "tenant-adeco", "fathalla", "QA Test صنف"),
	}); err != nil {
		t.Fatal(err)
	}
	if err := c.InsertSellOutFacts(ctx, []domain.SellOutFact{fact("d", "tenant-other", "QA Test", "QA item")}); err != nil {
		t.Fatal(err)
	}
	if got := c.SellOutFactsSnapshot("tenant-adeco"); len(got) != 1 || got[0].RecordID != "a" {
		t.Fatalf("adeco Sell-Out must hide QA chain/item rows: %+v", got)
	}
	if got := c.SellOutFactsSnapshot("tenant-other"); len(got) != 1 {
		t.Fatalf("other tenants keep their rows: %+v", got)
	}

	if err := c.SetSellInRecords(ctx, "tenant-adeco", "si.xlsx", []domain.SellInRecord{
		{RecordID: "1", TenantID: "tenant-adeco", RetailerChain: "fathalla", Year: 2026, MonthNum: 1, ItemName: "فيبا", NetValueEGP: 100, NetQtyCases: 1},
		{RecordID: "2", TenantID: "tenant-adeco", RetailerChain: "QA Test Chain", Year: 2026, MonthNum: 1, ItemName: "فيبا", NetValueEGP: 100, NetQtyCases: 1},
		{RecordID: "3", TenantID: "tenant-adeco", RetailerChain: "fathalla", Year: 2026, MonthNum: 1, ItemName: "QA صنف تجريبي", NetValueEGP: 100, NetQtyCases: 1},
	}); err != nil {
		t.Fatal(err)
	}
	if got := c.SellInRecordsSnapshot("tenant-adeco"); len(got) != 1 || got[0].RecordID != "1" {
		t.Fatalf("adeco Sell-In must hide QA chain/item rows: %+v", got)
	}
	for _, kc := range c.collectKnownChainsLockedForTest("tenant-adeco") {
		if domain.IsQATestName(kc) {
			t.Fatalf("QA chain listed: %q", kc)
		}
	}
}

func (c *Client) collectKnownChainsLockedForTest(tenant string) []string {
	c.mu.RLock()
	defer c.mu.RUnlock()
	var out []string
	for k := range c.collectKnownChainsLocked(normalizeTenantKey(tenant)) {
		out = append(out, k)
	}
	return out
}
