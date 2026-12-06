package bqsink

import (
	"strings"
	"testing"
	"time"

	"cloud.google.com/go/bigquery"

	"github.com/tashil/data-sharing/backend/internal/domain"
)

// A row written by PlanSellIn and read back by DecodeSellInRow must round-trip every field.
func TestSellInRowRoundTrip(t *testing.T) {
	now := time.Date(2026, 10, 25, 12, 0, 0, 0, time.UTC)
	in := domain.SellInRecord{
		RecordID: "sellin_tenant-adeco_7", BatchID: "b1", SourceFilename: "plan.xlsx", TenantID: "tenant-adeco",
		RetailerChain: "fathalla", Year: 2026, MonthNum: 4, MonthAR: "أبريل", ItemCode: "FGCL-0550-0001",
		Barcode: "6223000236024", UnitsPerCarton: 12, ItemName: "كلوريل 500 جم", NetQtyCases: 10.5,
		NetValueEGP: 2540.34, OfficialListValueExclEGP: 2822.6, InvoiceDiscountPct: 10, VATRate: 0.14,
		PricingWaveStatus: "current_list", IngestedAt: now,
	}
	plan := PlanSellIn(Meta{TenantID: "adeco", BatchID: "b1", ArchiveID: "a1", SourceFile: "plan.xlsx"}, []domain.SellInRecord{in}, now)
	// Simulate what BigQuery returns: typed values for the same columns.
	row := map[string]bigquery.Value{}
	for k, v := range plan.Rows[0] {
		row[k] = v
	}
	row[ColIngestedAt] = now
	out, err := DecodeSellInRow(row)
	if err != nil {
		t.Fatal(err)
	}
	if out.RecordID != in.RecordID || out.TenantID != "tenant-adeco" || out.BatchID != "b1" || out.ItemName != in.ItemName ||
		out.NetValueEGP != in.NetValueEGP || out.NetQtyCases != in.NetQtyCases || out.UnitsPerCarton != 12 ||
		out.MonthNum != 4 || out.Barcode != in.Barcode || out.SourceFilename != "plan.xlsx" || !out.IngestedAt.Equal(now) ||
		out.OfficialListValueExclEGP != in.OfficialListValueExclEGP || out.PricingWaveStatus != "current_list" {
		t.Fatalf("round trip mismatch:\n in=%+v\nout=%+v", in, out)
	}
}

func TestSellInReadSQLFiltersTenantAndKeepsUploadOrder(t *testing.T) {
	sql := SellInReadSQL("`p.d.sell_in_records`")
	for _, want := range []string{"FROM `p.d.sell_in_records`", "tenant_id = @tenant_id", "ORDER BY ingested_at", "REGEXP_EXTRACT(record_id"} {
		if !strings.Contains(sql, want) {
			t.Fatalf("sql missing %q: %s", want, sql)
		}
	}
	if strings.Contains(sql, "``") {
		t.Fatalf("double back-quotes: %s", sql)
	}
}

func TestSellOutRowRoundTrip(t *testing.T) {
	now := time.Date(2026, 10, 25, 12, 0, 0, 0, time.UTC)
	in := domain.SellOutFact{RecordID: "fact_x", TenantID: "tenant-adeco", RetailerChain: "fathalla", StoreID: "s1", StoreName: "فرع 1",
		ItemCode: "FGCL-0550-0001", Barcode: "6223000236024", SKUName: "كلوريل", IsOwnBrand: true, UnitsPerCarton: 12,
		QuantitySold: 7, CartonsSold: 0.58, NetRevenue: 110.6, UnitPrice: 15.8, TransactionDate: "2026-03-14",
		IngestionBatchID: "batch_1", IngestedAt: now}
	plan := PlanSellOut(Meta{TenantID: "adeco", BatchID: "b9", SourceFile: "2026 out.xlsx"}, []domain.SellOutFact{in}, ModeReplacePeriods, now)
	row := map[string]bigquery.Value{}
	for k, v := range plan.Rows[0] {
		row[k] = v
	}
	row[ColIngestedAt] = now
	out, err := DecodeSellOutRow(row)
	if err != nil {
		t.Fatal(err)
	}
	if out.SourceFilename != "2026 out.xlsx" {
		t.Fatalf("source file from meta: %q", out.SourceFilename)
	}
	in.SourceFilename = "2026 out.xlsx"
	if out != in {
		t.Fatalf("round trip mismatch:\n in=%+v\nout=%+v", in, out)
	}
}

func TestDecodeSellOutRowMapsBatchIDWhenStructFieldEmpty(t *testing.T) {
	now := time.Date(2026, 10, 25, 12, 0, 0, 0, time.UTC)
	row := map[string]bigquery.Value{
		"record_id": "fact_x", "tenant_id": "tenant-adeco", "retailer_chain": "fathalla",
		"store_id": "s1", "store_name": "فرع 1", "barcode": "1", "sku_name": "x",
		"quantity_sold": 1, "net_revenue": 10.0, "unit_price": 10.0,
		"transaction_date": "2026-03-14", "ingested_at": now,
		ColBatchID: "batch_from_meta", ColSourceFile: "out26.xlsx",
	}
	out, err := DecodeSellOutRow(row)
	if err != nil {
		t.Fatal(err)
	}
	if out.IngestionBatchID != "batch_from_meta" || out.SourceFilename != "out26.xlsx" {
		t.Fatalf("meta mapping: batch=%q file=%q", out.IngestionBatchID, out.SourceFilename)
	}
}

func TestDeleteTenantIsAlwaysTenantScoped(t *testing.T) {
	sql := DeleteTenantSQL("`p.d.sell_out_facts`")
	if sql != "DELETE FROM `p.d.sell_out_facts` WHERE tenant_id = @tenant_id" {
		t.Fatalf("unexpected sql: %s", sql)
	}
	s := &BigQuerySink{}
	for _, tenant := range []string{"", "all", "*", " ALL "} {
		if res := s.DeleteTenant(nil, KindSellOut, tenant); res.Status != StatusSkipped {
			t.Fatalf("tenant %q must be refused, got %+v", tenant, res)
		}
	}
	if res := (Noop{}).DeleteTenant(nil, KindSellIn, "tenant-adeco"); res.Status != StatusDisabled {
		t.Fatalf("noop: %+v", res)
	}
}

// An empty filter must scan as zeros: every SUM in the totals/groups SQL is wrapped in IFNULL(.., 0).
func TestSellInTotalsSQLSumsAreNullSafe(t *testing.T) {
	totals, groups, _, _ := SellInTotalsSQL("p.d.t", SellInTotalsQuery{TenantID: "tenant-adeco", Year: 2031})
	for name, sql := range map[string]string{"totals": totals, "groups": groups} {
		sel := sql[strings.LastIndex(sql, " SELECT "):]
		for i := 0; ; {
			j := strings.Index(sel[i:], "SUM(")
			if j < 0 {
				break
			}
			j += i
			if !strings.HasSuffix(sel[:j], "IFNULL(") {
				t.Fatalf("%s: bare SUM at %q", name, sel[max(0, j-20):min(len(sel), j+30)])
			}
			i = j + 4
		}
	}
}

// Rows stored before sop_number / location_code existed (columns absent or NULL) still decode.
func TestSellInRowReadsLegacyRowsWithoutSOPColumns(t *testing.T) {
	now := time.Date(2026, 10, 25, 12, 0, 0, 0, time.UTC)
	legacy := map[string]bigquery.Value{
		"record_id": "sellin_tenant-adeco_1", "tenant_id": "tenant-adeco", "net_value_egp": 10.0,
		"sop_number": nil, "location_code": nil, ColIngestedAt: now,
	}
	out, err := DecodeSellInRow(legacy)
	if err != nil || out.SOPNumber != "" || out.LocationCode != "" || out.NetValueEGP != 10 {
		t.Fatalf("legacy row: %+v err=%v", out, err)
	}
	delete(legacy, "sop_number")
	delete(legacy, "location_code")
	if out, err = DecodeSellInRow(legacy); err != nil || out.SOPNumber != "" {
		t.Fatalf("absent columns: %+v err=%v", out, err)
	}
}

func TestSellInSchemaAddsNullableSOPColumnsToExistingTable(t *testing.T) {
	spec := SellInSpec()
	have := bigquery.Schema{}
	for _, f := range spec.Schema {
		if f.Name != "sop_number" && f.Name != "location_code" {
			have = append(have, f)
		}
	}
	missing := MissingColumns(have, spec.Schema)
	got := map[string]bool{}
	for _, f := range missing {
		got[f.Name] = true
		if f.Required || f.Type != bigquery.StringFieldType {
			t.Fatalf("%s must be a nullable STRING: %+v", f.Name, f)
		}
	}
	if len(missing) != 2 || !got["sop_number"] || !got["location_code"] {
		t.Fatalf("missing columns: %+v", missing)
	}
}

func TestSellInReadSQLNeverServesPlanRows(t *testing.T) {
	sql := SellInReadSQL("`p.d.sell_in_records`")
	where := "WHERE tenant_id = @tenant_id AND NOT " + SellInPlanRowSQL
	if !strings.Contains(sql, where) {
		t.Fatalf("plan rows must be filtered before the latest-batch-per-period pick, otherwise a plan file ingested after in26 replaces the actuals: %s", sql)
	}
	for _, want := range []string{"source_kind", "source_filename", "sell_in_plan"} {
		if !strings.Contains(SellInPlanRowSQL, want) {
			t.Fatalf("plan predicate missing %q: %s", want, SellInPlanRowSQL)
		}
	}
	if !strings.Contains(sql, "t.batch_id = win.wb") {
		t.Fatalf("latest batch per chain/month still applies to actuals: %s", sql)
	}
}
