package bqsink

import (
	"context"
	"fmt"
	"strconv"
	"strings"
	"sync"
	"time"

	"cloud.google.com/go/bigquery"
	"github.com/tashil/data-sharing/backend/internal/domain"
	"google.golang.org/api/iterator"
)

// SellInChainRule maps a normalized customer-name needle to a chain key (Stage B resolver).
type SellInChainRule struct {
	Needle string
	Chain  string
}

// SellInTotalsQuery filters the Sell-In serving view (latest batch per chain/month).
type SellInTotalsQuery struct {
	TenantID string
	Chain    string
	Year     int
	Month    int
	// Limit > 0 also returns that page of raw rows (ordered like GetSellInRecords) for Go-side enrichment.
	Limit  int
	Offset int
	// Rules are the active customer->chain rules, env rules first (same order as the Go resolver).
	Rules []SellInChainRule
	// Profiles are the saved per-chain terms; they override the stored per-row VAT and discount rates.
	Profiles []SellInChainProfile
	// PriceListFromYM is the first month (YYYY-MM) the tenant's price list covers; "" = every month is
	// covered. The official → expected → execution bridge only sums covered months; the net of earlier
	// months goes to BeforeListNet. Net, VAT, gross, cases and units always sum every row.
	PriceListFromYM string
}

// SellInCovered is the Go twin of the SQL `cov` flag (SellInCoveredSQL) and of
// domain.PriceListAppliesTo(effectiveFrom, "YYYY-MM") at month granularity: a row is covered when its
// month is >= the list's month. A row with an unknown month (year or month outside 1..12 / 1..) is
// uncovered once the tenant has an effective date; with no date every row is covered.
func SellInCovered(fromYM string, year, month int) bool {
	if fromYM == "" {
		return true
	}
	if year <= 0 || month < 1 || month > 12 {
		return false
	}
	return fmt.Sprintf("%04d-%02d", year, month) >= fromYM
}

// SellInCoveredSQL is the per-row coverage predicate over the serving view's year / month_num columns.
// Parameter @price_list_from_ym is "" when every month is covered (see SellInCovered).
const SellInCoveredSQL = "(@price_list_from_ym = '' OR (IFNULL(year, 0) > 0 AND IFNULL(month_num, 0) BETWEEN 1 AND 12" +
	" AND FORMAT('%04d-%02d', year, month_num) >= @price_list_from_ym))"

// PriceListFromYM turns a price list effective date (YYYY-MM-DD) into the first covered month
// (YYYY-MM); "" (undated, or too short to carry a month) means every month is covered, exactly like
// domain.PriceListAppliesTo.
func PriceListFromYM(effectiveFrom string) string {
	effectiveFrom = strings.TrimSpace(effectiveFrom)
	if len(effectiveFrom) < 7 {
		return ""
	}
	return effectiveFrom[:7]
}

// SellInChainProfile is one chain's saved terms (Product Master → chain discounts).
type SellInChainProfile struct {
	Chain              string
	InvoiceDiscountPct float64  // percent, 10 = 10%
	ExtraDiscountPct   float64  // percent
	VATRate            *float64 // fraction (0.14); nil = not set on the profile
}

// SellInTotals are the Sell-In KPI/waterfall sums, before the handler's rounding.
type SellInTotals struct {
	Count    int64   `bigquery:"cnt"`
	NetValue float64 `bigquery:"net"`
	Cases    float64 `bigquery:"cases"`
	Units    int64   `bigquery:"units"`
	Tons     float64 `bigquery:"tons"`
	// Expected, ListExcl, ListIncl, NetWithList, Discount, InvDisc, ExtraDisc, ExpectedNet and UnpricedNet
	// are sums over the months the price list covers; BeforeListNet is the net of the other months.
	Expected    float64 `bigquery:"expected"`
	ListExcl    float64 `bigquery:"list_excl"`
	ListIncl    float64 `bigquery:"list_incl"`
	NetWithList float64 `bigquery:"net_with_list"`
	Discount    float64 `bigquery:"disc"`
	InvDisc     float64 `bigquery:"inv_disc"`
	ExtraDisc   float64 `bigquery:"extra_disc"`   // off-invoice rebate: expected invoice × extra%
	ExpectedNet float64 `bigquery:"expected_net"` // expected invoice: official × (1 − invoice%)
	UnpricedNet float64 `bigquery:"unpriced_net"` // file net of rows with no official price
	// BeforeListNet is the net of rows whose month is before the price list (not in the bridge).
	BeforeListNet float64 `bigquery:"before_list_net"`
	VAT           float64 `bigquery:"vat"`
	Gross         float64 `bigquery:"gross"`
	MatchedSKUs   int64   `bigquery:"matched_skus"`
}

// SellInGroupRow is one (year, month, chain, brand) bucket of the same sums.
type SellInGroupRow struct {
	Year        int64   `bigquery:"year"`
	Month       int64   `bigquery:"month_num"`
	Chain       string  `bigquery:"chain"`
	Brand       string  `bigquery:"brand"`
	Count       int64   `bigquery:"cnt"`
	NetValue    float64 `bigquery:"net"`
	Cases       float64 `bigquery:"cases"`
	Units       int64   `bigquery:"units"`
	ListExcl    float64 `bigquery:"list_excl"`
	Discount    float64 `bigquery:"disc"`
	InvDisc     float64 `bigquery:"inv_disc"`
	ExtraDisc   float64 `bigquery:"extra_disc"`
	ExpectedNet float64 `bigquery:"expected_net"`
	UnpricedNet float64 `bigquery:"unpriced_net"`
	// BeforeListNet: net of the bucket's rows before the price list (the bridge sums skip them).
	BeforeListNet float64 `bigquery:"before_list_net"`
}

// SellInTotalsResult carries the totals, the grouped breakdown and the per-job stats.
type SellInTotalsResult struct {
	Totals   SellInTotals
	Groups   []SellInGroupRow
	Page     []domain.SellInRecord
	Duration time.Duration
	Jobs     []SellInJobStat
}

// SellInJobStat records BigQuery-side timing for one query.
type SellInJobStat struct {
	Name      string
	JobID     string
	CacheHit  bool
	ElapsedMS int64 // job end - job creation, from job statistics
	BytesProc int64
}

// sellInChainSQL resolves the chain like resolveSellInChainFromCustomer: only rows whose chain is
// empty or fathalla are remapped, by the first rule whose needle occurs in the normalized name.
func sellInChainSQL(rules []SellInChainRule) (string, []bigquery.QueryParameter) {
	norm := "REGEXP_REPLACE(TRIM(TRANSLATE(IFNULL(customer_name, ''), 'أإآةى', 'اااهي')), r'\\s+', ' ')"
	cur := "LOWER(TRIM(IFNULL(retailer_chain, '')))"
	var b strings.Builder
	var params []bigquery.QueryParameter
	b.WriteString("CASE WHEN " + cur + " IN ('', 'fathalla') THEN CASE")
	n := 0
	for _, r := range rules {
		if strings.TrimSpace(r.Needle) == "" || strings.TrimSpace(r.Chain) == "" {
			continue
		}
		nn, cn := "cn"+strconv.Itoa(n), "cc"+strconv.Itoa(n)
		b.WriteString(" WHEN STRPOS(" + norm + ", @" + nn + ") > 0 THEN @" + cn)
		params = append(params, bigquery.QueryParameter{Name: nn, Value: r.Needle},
			bigquery.QueryParameter{Name: cn, Value: strings.ToLower(strings.TrimSpace(r.Chain))})
		n++
	}
	b.WriteString(" ELSE NULLIF(" + cur + ", '') END ELSE " + cur + " END")
	return "IFNULL(" + b.String() + ", 'fathalla')", params
}

// SellInIsReturnSQL is domain.IsSellInReturn over a sell_in_records row.
const SellInIsReturnSQL = "(IFNULL(net_qty_cases, 0) < 0 OR IFNULL(net_value_egp, 0) < 0" +
	" OR STRPOS(IFNULL(transaction_type, ''), 'مرتجع') > 0 OR LOWER(TRIM(IFNULL(transaction_type, ''))) = 'return')"

// SignedSellInSQL is domain.SignedSellInAmount: −|expr| on a return row, expr otherwise (NULL → 0).
func SignedSellInSQL(expr string) string {
	return "IF(" + SellInIsReturnSQL + ", -ABS(IFNULL(" + expr + ", 0)), IFNULL(" + expr + ", 0))"
}

// SellInTotalsSQL builds the derived-row CTE (Stage B per-row math) plus the totals and grouped queries.
// Return rows are signed like domain.SignedSellInAmount before any sum, so a return stored with a
// positive value or quantity still lowers net value and cases.
func SellInTotalsSQL(tableRef string, q SellInTotalsQuery) (totals, groups, page string, params []bigquery.QueryParameter) {
	s := SellInReadSQL(tableRef)
	view := s[:strings.LastIndex(s, " ORDER BY ")]
	chainExpr, params := sellInChainSQL(q.Rules)
	params = append([]bigquery.QueryParameter{{Name: "tenant_id", Value: NormalizeTenant(q.TenantID)}}, params...)
	vatSQL, ipctSQL, epctSQL, profParams := sellInProfileSQL(q.Profiles)
	params = append(params, profParams...)
	params = append(params, bigquery.QueryParameter{Name: "price_list_from_ym", Value: q.PriceListFromYM})

	// Mirrors enrichSellInRecordLocked over the stored (write-time enriched) prices.
	base := "WITH v AS (" + view + ")," +
		" a AS (SELECT *, " + chainExpr + " AS chain_r," +
		" IF(IFNULL(units_per_carton, 0) > 0, units_per_carton, 12) AS upc," +
		" (IFNULL(item_code, '') != '' AND IFNULL(pricing_wave_status, '') != 'unmatched') AS matched," +
		" " + SellInCoveredSQL + " AS cov," +
		" " + SignedSellInSQL("net_qty_cases") + " AS q0, " + SignedSellInSQL("net_value_egp") + " AS net0," +
		" " + SignedSellInSQL("official_list_value_excl_egp") + " AS list0, " + SignedSellInSQL("weight_tons") + " AS tons0," +
		" " + SignedSellInSQL("expected_value_egp") + " AS exp0," +
		" IFNULL(official_unit_excl_vat_egp, 0) AS unit_px, IFNULL(official_carton_excl_vat_egp, 0) AS carton_px FROM v)," +
		" b AS (SELECT *, (matched AND upc > 1 AND unit_px > 0 AND carton_px > 0 AND ABS(q0) >= 0.001 AND ABS(net0) >= 0.01" +
		" AND ABS(LN(ABS(net0 / q0) / unit_px)) < ABS(LN(ABS(net0 / q0) / carton_px))) AS pcs," +
		" " + vatSQL + " AS vr, " + ipctSQL + " AS ipct, " + epctSQL + " AS epct FROM a)," +
		" c AS (SELECT *, IF(pcs, ROUND(q0 / upc, 4), q0) AS q FROM b)," +
		" d AS (SELECT *, CAST(ROUND(q * upc) AS INT64) AS units_r," +
		" ROUND(net0 * (1 + vr), 2) AS gross_r," +
		" IF(carton_px > 0 AND ABS(q) > 0.001, ROUND(q * carton_px, 2), list0) AS list_r," +
		// Not clamped at 0: a row invoiced above the list price has a negative discount.
		" IF(carton_px > 0 AND ABS(q) > 0.001, ROUND(ROUND(q * carton_px, 2) - net0, 2)," +
		" IF(" + SellInIsReturnSQL + ", ROUND(list0 - net0, 2), IFNULL(discount_granted_egp, 0))) AS disc_r FROM c)," +
		// Handler-level fallback (no default 10%): discount = list - net when missing.
		" e AS (SELECT *, IF(disc_r = 0 AND list_r > net0 AND net0 > 0, list_r - net0, disc_r) AS disc_f FROM d" +
		" WHERE " + sellInWhere(q, &params) + ")"
	// IFNULL(SUM(..), 0): an empty filter (no rows) returns zeros, not NULLs that fail the scan.
	// Expected net = the expected invoice, official × (1 − invoice%): invoices carry the invoice discount
	// only. extra_disc is the off-invoice rebate on it, (official − invoice) × extra%, reported apart and
	// never part of the execution difference. Rows without an official price (list_r = 0) add their file
	// net to unpriced_net.
	// The price-list dependent sums only see covered rows (cov); net, cases, units, VAT and gross see all.
	sums := "COUNT(*) AS cnt, IFNULL(SUM(net0), 0) AS net, IFNULL(SUM(q), 0) AS cases, IFNULL(SUM(units_r), 0) AS units," +
		" IFNULL(SUM(IF(cov, list_r, 0)), 0) AS list_excl, IFNULL(SUM(IF(cov, disc_f, 0)), 0) AS disc," +
		" IFNULL(SUM(IF(cov, list_r * ipct / 100, 0)), 0) AS inv_disc," +
		" IFNULL(SUM(IF(cov, (list_r - list_r * ipct / 100) * epct / 100, 0)), 0) AS extra_disc," +
		" IFNULL(SUM(IF(cov, list_r - list_r * ipct / 100, 0)), 0) AS expected_net," +
		" IFNULL(SUM(IF(cov AND list_r = 0, net0, 0)), 0) AS unpriced_net," +
		" IFNULL(SUM(IF(cov, 0, net0)), 0) AS before_list_net"
	totals = base + " SELECT " + sums + ", IFNULL(SUM(tons0), 0) AS tons, IFNULL(SUM(IF(cov, exp0, 0)), 0) AS expected," +
		" IFNULL(SUM(IF(cov, list_r * (1 + vr), 0)), 0) AS list_incl, IFNULL(SUM(IF(cov AND list_r > 0, net0, 0)), 0) AS net_with_list," +
		" IFNULL(SUM(ROUND(gross_r - net0, 2)), 0) AS vat, IFNULL(SUM(gross_r), 0) AS gross," +
		" COUNT(DISTINCT IF(IFNULL(item_code, '') != '', IFNULL(item_name, ''), NULL)) AS matched_skus FROM e"
	groups = base + " SELECT IFNULL(year, 0) AS year, IFNULL(month_num, 0) AS month_num, chain_r AS chain, IFNULL(brand, '') AS brand, " +
		sums + " FROM e GROUP BY 1, 2, 3, 4 ORDER BY 1, 2, 3, 4"
	page = base + " SELECT * EXCEPT(chain_r, upc, matched, cov, q0, net0, list0, tons0, exp0, unit_px, carton_px, pcs, vr, ipct, epct, q, units_r, gross_r, list_r, disc_r, disc_f)" +
		" FROM e ORDER BY year DESC, month_num DESC, net_value_egp DESC, record_id LIMIT @limit OFFSET @offset"
	return totals, groups, page, params
}

// sellInProfileSQL builds the per-row VAT / invoice-discount / extra-discount expressions. A saved chain
// profile wins; otherwise the flat defaults apply (invoice 10% on matched rows, extra 0%, VAT 14%).
// The stored per-row rates from upload time are never read, so a change of terms applies at once: rows
// stored with extra_discount_pct = 0 (uploaded before the profile was saved) still get the profile's
// rebate here, so Sell-In needs no backfill. Mirrors domain.ChainCostTermsFor / enrichSellInRecordLocked.
func sellInProfileSQL(profiles []SellInChainProfile) (vat, ipct, epct string, params []bigquery.QueryParameter) {
	vat = sqlFloat(domain.DefaultChainVATRatePct / 100)
	ipct = "IF(matched, " + sqlFloat(domain.DefaultChainInvoiceDiscountPct) + ", 0)"
	epct = sqlFloat(domain.DefaultChainAdditionalDiscountPct)
	var vw, iw, ew strings.Builder
	n := 0
	for _, p := range profiles {
		key := strings.ToLower(strings.TrimSpace(p.Chain))
		if key == "" {
			continue
		}
		c, i, e := "pc"+strconv.Itoa(n), "pi"+strconv.Itoa(n), "pe"+strconv.Itoa(n)
		params = append(params, bigquery.QueryParameter{Name: c, Value: key},
			bigquery.QueryParameter{Name: i, Value: p.InvoiceDiscountPct},
			bigquery.QueryParameter{Name: e, Value: p.ExtraDiscountPct})
		iw.WriteString(" WHEN chain_r = @" + c + " THEN @" + i)
		ew.WriteString(" WHEN chain_r = @" + c + " THEN @" + e)
		if p.VATRate != nil {
			v := "pv" + strconv.Itoa(n)
			params = append(params, bigquery.QueryParameter{Name: v, Value: *p.VATRate})
			vw.WriteString(" WHEN chain_r = @" + c + " THEN @" + v)
		}
		n++
	}
	if vw.Len() > 0 {
		vat = "CASE" + vw.String() + " ELSE " + vat + " END"
	}
	if iw.Len() > 0 {
		ipct = "CASE" + iw.String() + " ELSE " + ipct + " END"
		epct = "CASE" + ew.String() + " ELSE " + epct + " END"
	}
	return vat, ipct, epct, params
}

func sqlFloat(v float64) string { return strconv.FormatFloat(v, 'f', -1, 64) }

func sellInWhere(q SellInTotalsQuery, params *[]bigquery.QueryParameter) string {
	conds := []string{"TRUE"}
	if domain.HidesQATestData(NormalizeTenant(q.TenantID)) {
		conds = append(conds, NotQATestSQL("chain_r", "retailer_chain", "customer_name", "item_name"))
	}
	if !isAllValue(q.Chain) {
		conds = append(conds, "chain_r = LOWER(TRIM(@chain))")
		*params = append(*params, bigquery.QueryParameter{Name: "chain", Value: q.Chain})
	}
	if q.Year > 0 {
		conds = append(conds, "year = @year")
		*params = append(*params, bigquery.QueryParameter{Name: "year", Value: q.Year})
	}
	if q.Month > 0 {
		conds = append(conds, "month_num = @month")
		*params = append(*params, bigquery.QueryParameter{Name: "month", Value: q.Month})
	}
	return strings.Join(conds, " AND ")
}

// QuerySellInTotals runs the totals and grouped queries concurrently (read-only).
func (s *BigQuerySink) QuerySellInTotals(ctx context.Context, q SellInTotalsQuery) (*SellInTotalsResult, error) {
	start := time.Now()
	totalsSQL, groupsSQL, pageSQL, params := SellInTotalsSQL(s.ref(TableSellIn), q)
	res := &SellInTotalsResult{Jobs: make([]SellInJobStat, 3)}
	run := func(i int, name, sql string, each func(it *bigquery.RowIterator) error, extra ...bigquery.QueryParameter) error {
		qq := s.client.Query(sql)
		qq.Parameters = append(append([]bigquery.QueryParameter{}, params...), extra...)
		job, err := qq.Run(ctx)
		if err != nil {
			return err
		}
		it, err := job.Read(ctx)
		if err != nil {
			return err
		}
		if err := each(it); err != nil {
			return err
		}
		st := SellInJobStat{Name: name, JobID: job.ID()}
		if js, err := job.Status(ctx); err == nil && js.Statistics != nil {
			st.ElapsedMS = js.Statistics.EndTime.Sub(js.Statistics.CreationTime).Milliseconds()
			st.BytesProc = js.Statistics.TotalBytesProcessed
			if qs, ok := js.Statistics.Details.(*bigquery.QueryStatistics); ok {
				st.CacheHit = qs.CacheHit
			}
		}
		res.Jobs[i] = st
		return nil
	}
	var wg sync.WaitGroup
	errs := make([]error, 3)
	if q.Limit > 0 {
		wg.Add(1)
		go func() {
			defer wg.Done()
			off := q.Offset
			if off < 0 {
				off = 0
			}
			errs[2] = run(2, "page", pageSQL, func(it *bigquery.RowIterator) error {
				for {
					var row map[string]bigquery.Value
					if err := it.Next(&row); err == iterator.Done {
						return nil
					} else if err != nil {
						return err
					}
					rec, err := DecodeSellInRow(row)
					if err != nil {
						return err
					}
					res.Page = append(res.Page, rec)
				}
			}, bigquery.QueryParameter{Name: "limit", Value: q.Limit}, bigquery.QueryParameter{Name: "offset", Value: off})
		}()
	}
	wg.Add(2)
	go func() {
		defer wg.Done()
		errs[0] = run(0, "totals", totalsSQL, func(it *bigquery.RowIterator) error {
			err := it.Next(&res.Totals)
			if err == iterator.Done {
				return nil
			}
			return err
		})
	}()
	go func() {
		defer wg.Done()
		errs[1] = run(1, "groups", groupsSQL, func(it *bigquery.RowIterator) error {
			for {
				var row SellInGroupRow
				if err := it.Next(&row); err == iterator.Done {
					return nil
				} else if err != nil {
					return err
				}
				res.Groups = append(res.Groups, row)
			}
		})
	}()
	wg.Wait()
	for i, err := range errs {
		if err != nil {
			return nil, fmt.Errorf("sell-in totals query %d: %w", i, err)
		}
	}
	res.Duration = time.Since(start)
	return res, nil
}
