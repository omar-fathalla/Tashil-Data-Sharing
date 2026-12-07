package handlers

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/tashil/data-sharing/backend/internal/domain"
	"github.com/tashil/data-sharing/backend/internal/service/bigquery"
	"github.com/tashil/data-sharing/backend/internal/service/bqsink"
)

type fakeSellInQuerier struct {
	res  *bqsink.SellInTotalsResult
	err  error
	got  bqsink.SellInTotalsQuery
	hits int
}

func (f *fakeSellInQuerier) QuerySellInTotals(_ context.Context, q bqsink.SellInTotalsQuery) (*bqsink.SellInTotalsResult, error) {
	f.hits++
	f.got = q
	return f.res, f.err
}

func TestSellInRecordsBigQueryPathAndFallback(t *testing.T) {
	repo := bigquery.NewClient("tashil-test", "retail", true)
	_ = repo.ClearTenantData(context.Background(), "all")
	repo.ReplaceSellInRecords("tenant-adeco", []domain.SellInRecord{
		{RecordID: "m1", RetailerChain: "fathalla", Year: 2026, MonthNum: 3, NetValueEGP: 1000, NetQtyCases: 2},
	})
	fake := &fakeSellInQuerier{res: &bqsink.SellInTotalsResult{
		Totals: bqsink.SellInTotals{Count: 3, NetValue: 900, ListExcl: 1000, NetWithList: 800},
		Groups: []bqsink.SellInGroupRow{{Year: 2026, Month: 3, Chain: "gomla", Brand: "فيبا", NetValue: 900, Count: 3}},
		Page:   []domain.SellInRecord{{RecordID: "b1", RetailerChain: "", Year: 2026, MonthNum: 3, NetValueEGP: 900}},
	}}
	h := NewAnalyticsHandler(repo).WithSellInTotalsQuerier(fake)

	w := httptest.NewRecorder()
	h.HandleSellInRecords(w, authenticatedRequest(http.MethodGet, "/api/v1/analytics/sell-in-records?year=2026&limit=25", "tenant-adeco"))
	if got := w.Header().Get("X-Records-Source"); got != "bigquery" {
		t.Fatalf("source %q: %s", got, w.Body.String())
	}
	var resp PaginatedSellInRecordsResponse
	_ = json.Unmarshal(w.Body.Bytes(), &resp)
	if resp.TotalCount != 3 || resp.TotalValueEGP != 900 || resp.EffectiveDiscountPct != 20 || len(resp.Records) != 1 ||
		resp.Records[0].RetailerChain != "fathalla" || len(resp.ByChain) != 1 || resp.ByChain[0].Key != "gomla" {
		t.Fatalf("unexpected BigQuery response: %+v", resp)
	}
	if fake.got.Year != 2026 || fake.got.Limit != 25 || len(fake.got.Rules) == 0 {
		t.Fatalf("query not forwarded: %+v", fake.got)
	}

	// Search text stays in memory; a BigQuery error falls back to memory too.
	for _, url := range []string{"/api/v1/analytics/sell-in-records?year=2026&q=x", "/api/v1/analytics/sell-in-records?year=2026"} {
		fake.err = errors.New("boom")
		w = httptest.NewRecorder()
		h.HandleSellInRecords(w, authenticatedRequest(http.MethodGet, url, "tenant-adeco"))
		if got := w.Header().Get("X-Records-Source"); got != "memory" {
			t.Fatalf("%s: source %q", url, got)
		}
	}

	fake.err = nil
	w = httptest.NewRecorder()
	h.HandleSellInMonthly(w, authenticatedRequest(http.MethodGet, "/api/v1/analytics/sell-in-monthly?year=2026", "tenant-adeco"))
	var monthly SellInMonthlyResponse
	_ = json.Unmarshal(w.Body.Bytes(), &monthly)
	if w.Header().Get("X-Records-Source") != "bigquery" || len(monthly.Points) != 1 || monthly.Points[0].RetailerChain != "gomla" || monthly.Points[0].NetValueEGP != 900 {
		t.Fatalf("monthly: %s %+v", w.Header().Get("X-Records-Source"), monthly)
	}
}

func TestSellInTotalsFromRecordsNoDefaultDiscount(t *testing.T) {
	tot := sellInTotalsFromRecords([]domain.SellInRecord{
		{NetValueEGP: 900, OfficialListValueExclEGP: 1000, ItemCode: "A", ItemName: "a"},
		{NetValueEGP: 500}, // no list price: contributes nothing to list / discount
	})
	if tot.ListExcl != 1000 || tot.NetWithList != 900 || sellInEffectiveDiscountPct(tot) != 10 || tot.MatchedSKUs != 1 {
		t.Fatalf("%+v", tot)
	}
	if sellInEffectiveDiscountPct(sellInTotalsFromRecords([]domain.SellInRecord{{NetValueEGP: 5}})) != 0 {
		t.Fatal("no list price must give 0%, not a default 10%")
	}
}

func TestSellInTotalsSQLStageB(t *testing.T) {
	totals, groups, page, params := bqsink.SellInTotalsSQL("`p.d.sell_in_records`", bqsink.SellInTotalsQuery{
		TenantID: "tenant-adeco", Chain: "gomla", Year: 2026, Month: 3,
		Rules: []bqsink.SellInChainRule{{Needle: "كيه اتش", Chain: "gomla"}, {Needle: "بيت الجمله", Chain: "beet-elgomla"}},
	})
	for _, want := range []string{"ARRAY_AGG(batch_id ORDER BY ingested_at DESC", "TRANSLATE(", "@cn0", "@cn1", "LN(ABS(net0 / q0) / unit_px)", "chain_r = LOWER(TRIM(@chain))", "year = @year", "month_num = @month"} {
		if !strings.Contains(totals, want) {
			t.Fatalf("totals SQL missing %q", want)
		}
	}
	if strings.Contains(totals, "0.9") || !strings.Contains(groups, "GROUP BY 1, 2, 3, 4") || !strings.Contains(page, "LIMIT @limit OFFSET @offset") {
		t.Fatal("unexpected SQL shape")
	}
	if len(params) != 9 || params[5].Name != "price_list_from_ym" || params[1].Name != "cn0" || params[1].Value != "كيه اتش" {
		t.Fatalf("params %+v", params)
	}
}

// The waterfall: expected invoice = list − invoice discount; the chain's extra discount is an
// off-invoice rebate shown apart (never in the execution gap); VAT follows each row's (chain) rate.
func TestSellInTotalsWaterfallSplitsExtraChainDiscount(t *testing.T) {
	// List 1000, invoice 10% (=100) → expected invoice 900; extra 20% of 900 (=180) is the rebate; billed net 700.
	tot := sellInTotalsFromRecords([]domain.SellInRecord{{
		ItemCode: "A", ItemName: "a", NetValueEGP: 700, OfficialListValueExclEGP: 1000, DiscountGrantedEGP: 300,
		InvoiceDiscountPct: 10, ExtraDiscountPct: 20, VATRate: 0.05, GrossValueInclVATEGP: 735, VATAmountEGP: 35,
	}})
	resp := buildSellInRecordsResponse(tot, nil, 1, 10, 0)
	if resp.TotalInvoiceDiscountEGP != 100 || resp.TotalExpectedNetEGP != 900 || resp.TotalExtraChainDiscountEGP != 180 ||
		resp.TotalOffInvoiceRebateEGP != 180 || resp.TotalOtherDifferenceEGP != 200 || resp.TotalNetAfterRebateEGP != 520 {
		t.Fatalf("waterfall split: inv=%v extra=%v other=%v", resp.TotalInvoiceDiscountEGP, resp.TotalExtraChainDiscountEGP, resp.TotalOtherDifferenceEGP)
	}
	if resp.TotalDiscountGrantedEGP != 300 || resp.TotalVAT14EGP != 35 || resp.VATRatePct != 5 {
		t.Fatalf("totals: disc=%v vat=%v vat%%=%v", resp.TotalDiscountGrantedEGP, resp.TotalVAT14EGP, resp.VATRatePct)
	}
	// Enrichment always stores whole percents, so a saved 1% extra discount means 1%, not 100%.
	one := sellInTotalsFromRecords([]domain.SellInRecord{{ItemCode: "A", NetValueEGP: 900, OfficialListValueExclEGP: 1000, InvoiceDiscountPct: 10, ExtraDiscountPct: 1}})
	if one.InvDisc != 100 || one.ExtraDisc != 9 || one.ExpectedNet != 900 {
		t.Fatalf("1%% extra: %+v", one)
	}
}

func TestSellInTotalsSQLCarriesChainProfiles(t *testing.T) {
	vat := 0.05
	totals, _, page, params := bqsink.SellInTotalsSQL("`p.d.sell_in_records`", bqsink.SellInTotalsQuery{
		TenantID: "tenant-adeco", Chain: "fathalla",
		Profiles: []bqsink.SellInChainProfile{
			{Chain: " Fathalla ", InvoiceDiscountPct: 10, ExtraDiscountPct: 20, VATRate: &vat},
			{Chain: "kazyon", InvoiceDiscountPct: 12},
		},
	})
	for _, want := range []string{"WHEN chain_r = @pc0 THEN @pv0", "WHEN chain_r = @pc0 THEN @pi0", "WHEN chain_r = @pc0 THEN @pe0", "WHEN chain_r = @pc1 THEN @pi1", "AS inv_disc", "AS extra_disc"} {
		if !strings.Contains(totals, want) {
			t.Fatalf("totals SQL missing %q", want)
		}
	}
	if strings.Contains(totals, "@pv1") {
		t.Fatal("a profile without VAT must not override the row VAT")
	}
	if !strings.Contains(page, "ipct, epct") {
		t.Fatal("page must not leak the derived discount columns")
	}
	got := map[string]interface{}{}
	for _, p := range params {
		got[p.Name] = p.Value
	}
	if got["pc0"] != "fathalla" || got["pv0"] != 0.05 || got["pi0"] != 10.0 || got["pe0"] != 20.0 || got["pc1"] != "kazyon" {
		t.Fatalf("params %+v", got)
	}
	// Without profiles the flat 14% VAT applies (not the stored upload-time rate).
	plain, _, _, _ := bqsink.SellInTotalsSQL("`p.d.t`", bqsink.SellInTotalsQuery{TenantID: "tenant-adeco"})
	if strings.Contains(plain, "@pc0") || !strings.Contains(plain, " 0.14 AS vr") {
		t.Fatal("no-profile SQL changed")
	}
}

// TDS-20: the SQL `cov` flag (bqsink.SellInCoveredSQL / SellInCovered) and the in-memory rule
// (domain.PriceListAppliesTo at month granularity) must agree for every month, including the unknown ones.
func TestSellInCoverageSQLMatchesDomainRule(t *testing.T) {
	froms := []string{"", "2026-08-01", "2026-08", "2026-12-31", "2025-01-15", "bad", "2026-8-1"}
	months := [][2]int{{2026, 7}, {2026, 8}, {2026, 9}, {2025, 12}, {2026, 12}, {2027, 1}, {2026, 0}, {0, 5}, {0, 0}, {2026, 13}, {-1, 3}}
	for _, from := range froms {
		for _, ym := range months {
			rec := domain.SellInRecord{Year: ym[0], MonthNum: ym[1]}
			want := sellInRowCovered(from, rec)
			if got := bqsink.SellInCovered(bqsink.PriceListFromYM(from), ym[0], ym[1]); got != want {
				t.Errorf("from=%q %04d-%02d: SQL twin %v, domain rule %v", from, ym[0], ym[1], got, want)
			}
		}
	}
	// 2026-08-01 covers 2026-08 onwards; an unknown month is uncovered; an undated tenant covers everything.
	for _, c := range []struct {
		from      string
		year, mon int
		covered   bool
	}{
		{"2026-08-01", 2026, 7, false}, {"2026-08-01", 2026, 8, true}, {"2026-08-01", 2026, 10, true},
		{"2026-08-01", 2026, 0, false}, {"2026-08-01", 0, 0, false}, {"", 2026, 0, true}, {"", 0, 0, true},
	} {
		if got := sellInRowCovered(c.from, domain.SellInRecord{Year: c.year, MonthNum: c.mon}); got != c.covered {
			t.Errorf("%+v: covered=%v", c, got)
		}
	}
	if bqsink.PriceListFromYM("2026-08-01") != "2026-08" || bqsink.PriceListFromYM("") != "" || bqsink.PriceListFromYM("bad") != "" {
		t.Fatal("PriceListFromYM")
	}

	totals, groups, page, params := bqsink.SellInTotalsSQL("`p.d.t`", bqsink.SellInTotalsQuery{TenantID: "tenant-adeco", PriceListFromYM: "2026-08"})
	for _, sql := range []string{totals, groups} {
		for _, want := range []string{bqsink.SellInCoveredSQL + " AS cov", "IF(cov, list_r, 0)", "IF(cov, list_r - list_r * ipct / 100, 0)",
			"IF(cov AND list_r = 0, net0, 0)", "IFNULL(SUM(IF(cov, 0, net0)), 0) AS before_list_net"} {
			if !strings.Contains(sql, want) {
				t.Fatalf("SQL missing %q", want)
			}
		}
		// Net, VAT and gross sums never look at cov.
		for _, keep := range []string{"IFNULL(SUM(net0), 0) AS net", "IFNULL(SUM(units_r), 0) AS units"} {
			if !strings.Contains(sql, keep) {
				t.Fatalf("SQL missing all-rows sum %q", keep)
			}
		}
	}
	if !strings.Contains(totals, "IFNULL(SUM(gross_r), 0) AS gross") || strings.Contains(totals, "IF(cov, gross_r") || strings.Contains(totals, "IF(cov, net0, 0)") {
		t.Fatal("gross / net must stay on every row")
	}
	if !strings.Contains(page, "EXCEPT(chain_r, upc, matched, cov,") {
		t.Fatal("cov must not leak into the page rows")
	}
	got := map[string]interface{}{}
	for _, p := range params {
		got[p.Name] = p.Value
	}
	if got["price_list_from_ym"] != "2026-08" {
		t.Fatalf("params %+v", got)
	}
}

// The BigQuery path hands the tenant's price list month to the query and builds the bridge from the
// covered-month sums plus the before-list net.
func TestSellInRecordsBigQueryPathPriceListCoverage(t *testing.T) {
	repo := bigquery.NewClient("tashil-test", "retail", true)
	_ = repo.ClearTenantData(context.Background(), "all")
	fake := &fakeSellInQuerier{res: &bqsink.SellInTotalsResult{
		Totals: bqsink.SellInTotals{Count: 4, NetValue: 575, BeforeListNet: 270, ListExcl: 300, InvDisc: 30, ExpectedNet: 270,
			UnpricedNet: 50, NetWithList: 255, Gross: 655.5, VAT: 80.5},
		Groups: []bqsink.SellInGroupRow{
			{Year: 2026, Month: 5, Chain: "fathalla", Count: 1, NetValue: 270, BeforeListNet: 270},
			{Year: 2026, Month: 9, Chain: "fathalla", Count: 3, NetValue: 305, ListExcl: 300, InvDisc: 30, ExpectedNet: 270, UnpricedNet: 50},
		},
	}}
	h := NewAnalyticsHandler(datedRepo{repo, "2026-08-01"}).WithSellInTotalsQuerier(fake)
	w := httptest.NewRecorder()
	h.HandleSellInRecords(w, authenticatedRequest(http.MethodGet, "/api/v1/analytics/sell-in-records?year=2026&limit=25", "tenant-adeco"))
	if w.Header().Get("X-Records-Source") != "bigquery" {
		t.Fatalf("source %q", w.Header().Get("X-Records-Source"))
	}
	if fake.got.PriceListFromYM != "2026-08" {
		t.Fatalf("price list month not forwarded: %q", fake.got.PriceListFromYM)
	}
	var r PaginatedSellInRecordsResponse
	_ = json.Unmarshal(w.Body.Bytes(), &r)
	// execution = 270 + 50 − (575 − 270) = 15
	if r.TotalBeforePriceListNetEGP != 270 || !r.PriceListPartial || r.PriceListEffectiveFrom != "2026-08-01" || r.TotalExecutionDiffEGP != 15 {
		t.Fatalf("response: %+v", r)
	}
	assertCardReconciles(t, "bigquery + price list", r)
	if len(r.ChainTerms) != 1 || r.ChainTerms[0].BeforePriceListNetEGP != 270 || r.ChainTerms[0].NetExclVATEGP != 575 {
		t.Fatalf("chain terms: %+v", r.ChainTerms)
	}
	if len(r.ByChain) != 1 || r.ByChain[0].BeforePriceListNetEGP != 270 || r.ByChain[0].NetValueEGP != 575 {
		t.Fatalf("by chain: %+v", r.ByChain)
	}

	// An undated tenant asks for every month covered.
	fake.hits = 0
	h = NewAnalyticsHandler(datedRepo{repo, ""}).WithSellInTotalsQuerier(fake)
	w = httptest.NewRecorder()
	h.HandleSellInRecords(w, authenticatedRequest(http.MethodGet, "/api/v1/analytics/sell-in-records?year=2026&limit=25", "tenant-adeco"))
	if fake.got.PriceListFromYM != "" {
		t.Fatalf("undated tenant forwarded %q", fake.got.PriceListFromYM)
	}
}
