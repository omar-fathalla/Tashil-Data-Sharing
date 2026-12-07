package bigquery

import (
	"context"
	"testing"

	"github.com/tashil/data-sharing/backend/internal/domain"
)

const pcTenant = "tenant-perchain"

// newPerChainFixture: one SKU with K = 100 excl. VAT (12 per carton), sold and supplied in Jan 2026 by
// three chains: fathalla (saved 10/10), kazyon (saved 20/5) and gomla (no saved profile). Each sells
// 100 pieces for 12000 and receives 10 cartons. Synthetic numbers only.
func newPerChainFixture(t *testing.T) *Client {
	t.Helper()
	t.Setenv("TASHIL_PRODUCT_MASTER_DIR", t.TempDir())
	c := NewClient("test-project", "test-dataset", true)
	ctx := context.Background()
	if _, err := c.SetProductMaster(ctx, pcTenant, &domain.ProductMasterSummaryResponse{
		TenantID: pcTenant, DefaultDiscountPct: 0.10, DefaultVATRate: 0.14,
		Items: []domain.ProductMasterItem{{
			SerialNo: 1, ItemCode: "FGCL-0550-0001", OfficialName: "مثال", UnitsPerCarton: 12, VATRate: 0.14,
			UnitPriceExclVAT: 100, UnitPriceInclVAT: 114, InvoiceDiscountPct: 0.10,
		}},
	}); err != nil {
		t.Fatal(err)
	}
	c.SetChainDiscountProfiles(pcTenant, []domain.ChainDiscountProfile{
		{Chain: "Fathalla", InvoiceDiscountPct: 10, AdditionalDiscountPct: 10},
		{Chain: "kazyon", InvoiceDiscountPct: 20, AdditionalDiscountPct: 5},
	})
	var facts []domain.SellOutFact
	var sellIn []domain.SellInRecord
	for _, ch := range []string{"fathalla", "kazyon", "gomla"} {
		facts = append(facts, domain.SellOutFact{
			RecordID: "so-" + ch, TenantID: pcTenant, RetailerChain: ch, StoreID: ch + "-1", StoreName: "فرع مثال",
			ItemCode: "FGCL-0550-0001", SKUName: "مثال", IsOwnBrand: true, QuantitySold: 100, NetRevenue: 12000,
			TransactionDate: "2026-01-10", IngestionBatchID: "batch_real_1",
		})
		sellIn = append(sellIn, domain.SellInRecord{
			RecordID: "si-" + ch, TenantID: pcTenant, RetailerChain: ch, Year: 2026, MonthNum: 1,
			CustomerName: ch, ItemCode: "FGCL-0550-0001", ItemName: "مثال", UnitsPerCarton: 12,
			NetQtyCases: 10, NetValueEGP: 10800, TransactionType: "مسحوبات بيع (Sale)",
		})
	}
	if err := c.InsertSellOutFacts(ctx, facts); err != nil {
		t.Fatal(err)
	}
	if err := c.SetSellInRecords(ctx, pcTenant, "pc.xlsx", sellIn); err != nil {
		t.Fatal(err)
	}
	return c
}

func perChainDash(t *testing.T, c *Client, chain string) *domain.CPFRDashboardPayload {
	t.Helper()
	p, err := c.GetCPFRDashboard(context.Background(), pcTenant, CPFRFilter{RetailerChain: chain, Year: 2026})
	if err != nil {
		t.Fatal(err)
	}
	return p
}

// Every chain's cost uses that chain's own saved terms; a chain with no profile uses the defaults and
// is named so the page can say so.
func TestCPFRCostUsesEachChainsOwnProfile(t *testing.T) {
	c := newPerChainFixture(t)
	want := map[string]struct {
		costExcl float64
		noProf   bool
	}{
		"fathalla": {100 * 81, false}, // 100 × 0.90 × 0.90
		"kazyon":   {100 * 76, false}, // 100 × 0.80 × 0.95
		"gomla":    {100 * 90, true},  // defaults: 100 × 0.90
	}
	for ch, w := range want {
		p := perChainDash(t, c, ch)
		if len(p.MonthlyReconciliation) != 1 || !near(p.MonthlyReconciliation[0].SellOutFactoryCostExclVATEGP, w.costExcl) {
			t.Errorf("%s: cost excl %+v, want %v", ch, p.MonthlyReconciliation, w.costExcl)
		}
		if got := len(p.ChainsWithoutDiscountProfile) == 1 && p.ChainsWithoutDiscountProfile[0] == ch; got != w.noProf {
			t.Errorf("%s: chains without profile %v", ch, p.ChainsWithoutDiscountProfile)
		}
	}
	// All chains: the sum of each chain at its own terms, never one tenant-wide rate.
	all := perChainDash(t, c, "")
	if len(all.MonthlyReconciliation) != 1 || !near(all.MonthlyReconciliation[0].SellOutFactoryCostExclVATEGP, 8100+7600+9000) {
		t.Fatalf("all chains cost: %+v", all.MonthlyReconciliation)
	}
	if got := all.ChainsWithoutDiscountProfile; len(got) != 1 || got[0] != "gomla" {
		t.Fatalf("all chains: chains without profile %v, want [gomla]", got)
	}
}

// The PO table values each chain's cartons with that chain's terms: invoice price K × 12 × (1 − inv%)
// for the PO / stock value, and the net cost after the rebate (incl. VAT) for FactoryCartonCost.
func TestCPFRPOPricesEachChainWithItsOwnTerms(t *testing.T) {
	c := newPerChainFixture(t)
	type price struct{ invoiceExcl, netIncl float64 }
	want := map[string]price{
		"fathalla": {1080, 1080 * 0.90 * 1.14},
		"kazyon":   {960, 960 * 0.95 * 1.14},
		"gomla":    {1080, 1080 * 1.14},
	}
	for ch, w := range want {
		items := perChainDash(t, c, ch).InventoryAndPOItems
		if len(items) != 1 {
			t.Fatalf("%s: PO rows %d", ch, len(items))
		}
		if it := items[0]; !near(it.CasePriceEGP, w.invoiceExcl) || !near(it.FactoryCartonCost, w.netIncl) {
			t.Errorf("%s: case price %v / net carton cost %v, want %v / %v", ch, it.CasePriceEGP, it.FactoryCartonCost, w.invoiceExcl, w.netIncl)
		}
		if it := items[0]; it.SuggestedPOCases > 0 && !near(it.SuggestedPOValueEGP, float64(it.SuggestedPOCases)*w.invoiceExcl) {
			t.Errorf("%s: PO value %v for %d cases", ch, it.SuggestedPOValueEGP, it.SuggestedPOCases)
		}
	}
	// All chains (equal cases): the cases-weighted mean of the three chains' own prices.
	items := perChainDash(t, c, "").InventoryAndPOItems
	if len(items) != 1 {
		t.Fatalf("all chains: PO rows %d", len(items))
	}
	wantExcl := (want["fathalla"].invoiceExcl + want["kazyon"].invoiceExcl + want["gomla"].invoiceExcl) / 3
	wantNet := (want["fathalla"].netIncl + want["kazyon"].netIncl + want["gomla"].netIncl) / 3
	if it := items[0]; !near(it.CasePriceEGP, wantExcl) || !near(it.FactoryCartonCost, wantNet) {
		t.Fatalf("all chains: case price %v / net carton cost %v, want %v / %v", it.CasePriceEGP, it.FactoryCartonCost, wantExcl, wantNet)
	}
}

// Pricing margin is against the chain's net cost excl. VAT (shelf price = K here, synthetic).
func TestPricingMarginUsesChainNetCost(t *testing.T) {
	c := newPerChainFixture(t)
	pm, ok := c.productMasterByCode[normalizeTenantKey(pcTenant)][domain.NormalizeItemCode("FGCL-0550-0001")]
	if !ok {
		t.Fatal("fixture item not in the price list")
	}
	for ch, margin := range map[string]float64{"fathalla": 19, "kazyon": 24, "gomla": 10} {
		it := domain.PricingComplianceItem{RetailerChain: ch, ActualPrice: 100}
		applyPricingCost(&it, c.sellOutUnitCost(normalizeTenantKey(pcTenant), ch, pm))
		if it.RetailerMarginPct != margin {
			t.Errorf("%s: margin %v, want %v (cost %v)", ch, it.RetailerMarginPct, margin, it.FactoryUnitCost)
		}
	}
}

// The Sell-Out explorer rows and Pricing use the row's chain: two profiles, one chain without one.
func TestSellOutRowsUseEachChainsOwnProfile(t *testing.T) {
	c := newPerChainFixture(t)
	recs, _, err := c.GetSellOutRecords(context.Background(), pcTenant, RecordFilter{})
	if err != nil {
		t.Fatal(err)
	}
	want := map[string]float64{"fathalla": 81, "kazyon": 76, "gomla": 90}
	for _, r := range recs {
		if r.FactoryUnitCost != want[r.RetailerChain] {
			t.Errorf("%s: unit cost %v, want %v", r.RetailerChain, r.FactoryUnitCost, want[r.RetailerChain])
		}
	}
	if got := c.ChainsWithoutDiscountProfile(pcTenant, []string{"fathalla", "kazyon", "gomla", "Gomla ", "all", ""}); len(got) != 1 || got[0] != "gomla" {
		t.Fatalf("chains without profile: %v, want [gomla]", got)
	}
	// "" is the tenant's own chain (fathalla), which has a profile.
	if got := c.ChainsWithoutDiscountProfile(pcTenant, []string{""}); len(got) != 0 {
		t.Fatalf("own chain has a profile: %v", got)
	}
}
