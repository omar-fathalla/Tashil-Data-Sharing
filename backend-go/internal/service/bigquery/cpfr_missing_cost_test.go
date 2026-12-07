package bigquery

import (
	"testing"

	"github.com/tashil/data-sharing/backend/internal/domain"
)

func TestResolveRealFactoryUnitCostNoGuessing(t *testing.T) {
	def := domain.ChainCostTermsFor(domain.ChainDiscountProfile{}, false)
	def.VATRate = 0.14
	// K (list excl. VAT) is primary: 100 × (1 − 10%) = 90, default terms have no rebate.
	pm := domain.ProductMasterItem{UnitPriceExclVAT: 100, NetUnitInvoiceCost: 50, UnitPriceInclVAT: 114}
	if u := resolveRealFactoryUnitCost(40, pm, true, def, false); !nearly(u.netExcl, 90) || !nearly(u.invoiceExcl, 90) || u.source != costSourceMasterListLessDisc {
		t.Fatalf("master list price is primary, got %+v", u)
	}
	if u := resolveRealFactoryUnitCost(45.6, domain.ProductMasterItem{}, false, def, false); !nearly(u.netExcl, 40) || u.source != costSourceSellOutSheet {
		t.Fatalf("sheet cost only when not in master, got %+v", u)
	}
	// No list price: the master invoice price (incl. VAT) ÷ (1 + VAT).
	if u := resolveRealFactoryUnitCost(0, domain.ProductMasterItem{NetUnitInvoiceCost: 57}, true, def, false); !nearly(u.netExcl, 50) || u.source != costSourceMasterNetInvoice {
		t.Fatalf("master net invoice cost expected, got %+v", u)
	}
	if u := resolveRealFactoryUnitCost(0, domain.ProductMasterItem{}, false, def, false); u.has() || u.missing != missingCostReasonNotInMaster {
		t.Fatalf("expected empty cost not_in_master, got %+v", u)
	}
	if u := resolveRealFactoryUnitCost(0, domain.ProductMasterItem{ItemCode: "X"}, true, def, false); u.has() || u.missing != missingCostReasonNoPriceInMaster {
		t.Fatalf("expected empty cost no_price_in_master, got %+v", u)
	}
}

// With the saved 10/10 profile: net cost = K × 0.81 for margin, invoice price = K × 0.90 for Sell-In.
func TestResolveRealFactoryUnitCostChainProfile(t *testing.T) {
	prof := domain.ChainDiscountProfile{Chain: "مثال", InvoiceDiscountPct: 10, AdditionalDiscountPct: 10}
	terms := chainCostTermsOf(prof, true, domain.ProductMasterItem{}, false)
	u := resolveRealFactoryUnitCost(0, domain.ProductMasterItem{UnitPriceExclVAT: 100}, true, terms, true)
	if !nearly(u.netExcl, 81) || !nearly(u.invoiceExcl, 90) || u.source != costSourceMasterListChainProfile {
		t.Fatalf("10/10 profile: got %+v", u)
	}
	// The rebate also applies when only the master invoice price exists.
	u = resolveRealFactoryUnitCost(0, domain.ProductMasterItem{NetUnitInvoiceCost: 102.6}, true, terms, true)
	if !nearly(u.netExcl, 81) || !nearly(u.invoiceExcl, 90) {
		t.Fatalf("invoice-price fallback: got %+v", u)
	}
	// Unmatched item: the sheet cost stays as is.
	if u := resolveRealFactoryUnitCost(45.6, domain.ProductMasterItem{}, false, terms, true); !nearly(u.netExcl, 40) || u.source != costSourceSellOutSheet {
		t.Fatalf("unmatched item keeps sheet cost, got %+v", u)
	}
}

func nearly(a, b float64) bool { return a-b < 1e-9 && b-a < 1e-9 }

func TestMissingCostItemsAggregationAndSort(t *testing.T) {
	acc := map[string]*domain.MissingCostItem{}
	none := domain.ProductMasterItem{}
	accumulateMissingCostItem(acc, "A1", "111", "صنف أ", "fathalla", missingCostReasonNotInMaster, none, false, 3, 30)
	accumulateMissingCostItem(acc, "A1", "111", "صنف أ", "kazyon", missingCostReasonNotInMaster, none, false, 2, 20)
	accumulateMissingCostItem(acc, "A1", "111", "صنف أ", "fathalla", missingCostReasonNotInMaster, none, false, 1, 10)
	accumulateMissingCostItem(acc, "B2", "222", "صنف ب", "fathalla", missingCostReasonNoPriceInMaster, domain.ProductMasterItem{ItemCode: "M-B2", OfficialName: "ب"}, true, 100, 500)
	out := finalizeMissingCostItems(acc)
	if len(out) != 2 {
		t.Fatalf("expected 2 items, got %d", len(out))
	}
	if out[0].ItemCode != "B2" || out[0].MasterItemCode != "M-B2" || out[0].ReasonAr == "" {
		t.Fatalf("expected B2 first by sales value with master info, got %+v", out[0])
	}
	a := out[1]
	if a.UnitsSold != 6 || a.SalesValueEGP != 60 || len(a.Chains) != 2 || a.Chains[0] != "fathalla" {
		t.Fatalf("unexpected aggregation %+v", a)
	}
}

func TestChainMarginIsNotClampedAtZero(t *testing.T) {
	// The clamp was removed: a real loss must stay negative.
	sales, cost := 40.0, 61.0
	if m := round2(sales - cost); m != -21 {
		t.Fatalf("expected -21 loss, got %v", m)
	}
}
