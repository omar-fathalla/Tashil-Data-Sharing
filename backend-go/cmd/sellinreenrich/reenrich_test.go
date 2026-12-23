package main

import (
	"math"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func sampleRows() []ReenrichRow {
	return []ReenrichRow{
		// 1. 2025 Fathalla normal sale
		{
			TenantID: "tenant-adeco", SourceFilename: "in25.xlsx", RetailerChain: "fathalla",
			Year: 2025, MonthNum: 5, TransactionType: "فاتورة",
			NetQtyCases: 100, NetValueEGP: 10000, OfficialCartonExclVATEGP: 120,
			OfficialListValueExclEGP: 12000, WeightTons: 1.5, ExpectedValueEGP: 10800,
			InvoiceDiscountPct: 10, VATRate: 0.14, BatchID: "b25", RecordID: "r1",
		},
		// 2. 2025 Fathalla return stored with POSITIVE values (must become negative)
		{
			TenantID: "tenant-adeco", SourceFilename: "in25.xlsx", RetailerChain: "fathalla",
			Year: 2025, MonthNum: 6, TransactionType: "مرتجع",
			NetQtyCases: 10, NetValueEGP: 1000, OfficialCartonExclVATEGP: 120,
			OfficialListValueExclEGP: 1200, WeightTons: 0.15, ExpectedValueEGP: 1080,
			InvoiceDiscountPct: 10, VATRate: 0.14, BatchID: "b25", RecordID: "r2",
		},
		// 3. 2025 Beet El Gomla row (must stay beet-elgomla, never merged into fathalla, no extra discount)
		{
			TenantID: "tenant-adeco", SourceFilename: "in25.xlsx", RetailerChain: "beet-elgomla",
			Year: 2025, MonthNum: 7, TransactionType: "فاتورة",
			NetQtyCases: 50, NetValueEGP: 5000, OfficialCartonExclVATEGP: 110,
			InvoiceDiscountPct: 10, ExtraDiscountPct: 0, VATRate: 0.14, BatchID: "b25", RecordID: "r3",
		},
		// 4. Aug 2026 Fathalla row with extra_discount_pct = 0 (must become 10.0)
		{
			TenantID: "tenant-adeco", SourceFilename: "in26.xlsx", RetailerChain: "fathalla",
			Year: 2026, MonthNum: 8, TransactionType: "فاتورة",
			NetQtyCases: 40, NetValueEGP: 4000, OfficialCartonExclVATEGP: 130,
			InvoiceDiscountPct: 10, ExtraDiscountPct: 0, VATRate: 0.14, BatchID: "b26", RecordID: "r4",
		},
		// 5. Mar 2026 Fathalla row (outside Aug-Oct 2026 -> extra_discount_pct stays 0, source_kind -> actual)
		{
			TenantID: "tenant-adeco", SourceFilename: "in26.xlsx", RetailerChain: "fathalla",
			Year: 2026, MonthNum: 3, TransactionType: "فاتورة",
			NetQtyCases: 20, NetValueEGP: 2000, OfficialCartonExclVATEGP: 130,
			InvoiceDiscountPct: 10, ExtraDiscountPct: 0, VATRate: 0.14, BatchID: "b26", RecordID: "r5",
		},
		// 6. Plan row (must NEVER be touched)
		{
			TenantID: "tenant-adeco", SourceFilename: "Sell_In_Plan_2026.xlsx", RetailerChain: "fathalla",
			Year: 2026, MonthNum: 8, SourceKind: "plan",
			NetQtyCases: 999, NetValueEGP: 99999, BatchID: "bplan", RecordID: "r6",
		},
		// 7. Other tenant / other file (must NEVER be touched)
		{
			TenantID: "tenant-other", SourceFilename: "in26.xlsx", RetailerChain: "fathalla",
			Year: 2026, MonthNum: 8, TransactionType: "فاتورة",
			NetQtyCases: 10, NetValueEGP: 1000, ExtraDiscountPct: 0, BatchID: "bo", RecordID: "r7",
		},
		{
			TenantID: "tenant-adeco", SourceFilename: "other.xlsx", RetailerChain: "fathalla",
			Year: 2025, MonthNum: 6, TransactionType: "مرتجع",
			NetQtyCases: 5, NetValueEGP: 500, ExtraDiscountPct: 0, BatchID: "bo2", RecordID: "r8",
		},
	}
}

func TestDryRunMakesNoWrites(t *testing.T) {
	rows := sampleRows()
	orig := append([]ReenrichRow(nil), rows...)

	res := ApplyReenrichInMemory(rows, ReenrichConfig{
		TenantID:           "tenant-adeco",
		SourceFiles:        []string{"in25.xlsx", "in26.xlsx"},
		ChainExtraDiscount: map[string]float64{"fathalla": 10},
		Apply:              false,
	})
	if res.Applied {
		t.Fatal("dry-run must report Applied=false")
	}
	for i := range rows {
		if rows[i] != orig[i] {
			t.Fatalf("dry-run mutated row %d: got %+v want %+v", i, rows[i], orig[i])
		}
	}
	if len(res.Before) < 2 || res.Before[1].Chain != "fathalla" || res.Before[1].PositiveReturnRows != 1 {
		t.Fatalf("expected preview counts for 2025 fathalla positive return, got %+v", res.Before)
	}
}

func TestApplyScopedReenrichPreservesSignedSumAndOfficialPrices(t *testing.T) {
	rows := sampleRows()
	res := ApplyReenrichInMemory(rows, ReenrichConfig{
		TenantID:           "tenant-adeco",
		SourceFiles:        []string{"in25.xlsx", "in26.xlsx"},
		ChainExtraDiscount: map[string]float64{"fathalla": 10},
		Apply:              true,
	})
	if !res.Applied {
		t.Fatal("expected Applied=true")
	}
	if res.UpdatedReturnRows != 1 || res.UpdatedExtraRows != 1 || res.UpdatedSourceKinds != 5 {
		t.Fatalf("unexpected update counts: %+v", res)
	}

	// 2025 return row signed negative, official prices & VAT untouched.
	if rows[1].NetValueEGP != -1000 || rows[1].NetQtyCases != -10 || rows[1].ExpectedValueEGP != -1080 {
		t.Fatalf("2025 return not signed negative: %+v", rows[1])
	}
	if rows[1].OfficialCartonExclVATEGP != 120 || rows[1].VATRate != 0.14 || rows[1].InvoiceDiscountPct != 10 {
		t.Fatalf("official prices/VAT/invoice discount wiped: %+v", rows[1])
	}

	// Signed SUM for 2025 fathalla (index 1) must be identical BEFORE and AFTER (10000 - 1000 = 9000).
	if res.Before[1].SignedNetValueEGP != 9000 || res.After[1].SignedNetValueEGP != 9000 {
		t.Fatalf("signed sum changed: before=%v after=%v", res.Before[1].SignedNetValueEGP, res.After[1].SignedNetValueEGP)
	}
	if math.Abs(res.After[1].RawNetValueEGP-9000) > 0.01 {
		t.Fatalf("raw net after return signing should equal 9000, got %v", res.After[1].RawNetValueEGP)
	}

	// Beet El Gomla stays beet-elgomla with extra_discount_pct = 0.
	if rows[2].RetailerChain != "beet-elgomla" || rows[2].ExtraDiscountPct != 0 {
		t.Fatalf("beet-elgomla altered: %+v", rows[2])
	}

	// Aug 2026 fathalla gets 10%; Mar 2026 stays 0%; all scoped rows get source_kind="actual".
	if rows[3].ExtraDiscountPct != 10 || rows[3].SourceKind != SourceKindActual {
		t.Fatalf("Aug 2026 fathalla not updated: %+v", rows[3])
	}
	if rows[4].ExtraDiscountPct != 0 || rows[4].SourceKind != SourceKindActual {
		t.Fatalf("Mar 2026 fathalla unexpected: %+v", rows[4])
	}

	// Plan, other tenant, and other file rows remain untouched.
	if rows[5].SourceKind != "plan" || rows[5].ExtraDiscountPct != 0 {
		t.Fatalf("plan row touched: %+v", rows[5])
	}
	if rows[6].SourceKind != "" || rows[6].ExtraDiscountPct != 0 {
		t.Fatalf("other tenant row touched: %+v", rows[6])
	}
	if rows[7].NetValueEGP != 500 || rows[7].SourceKind != "" {
		t.Fatalf("other file row touched: %+v", rows[7])
	}
}

func TestBuildReenrichPlanAndLoadProfiles(t *testing.T) {
	dir := t.TempDir()
	profFile := filepath.Join(dir, "profiles.json")
	if err := os.WriteFile(profFile, []byte(`{"profiles":[{"chain":"Fathalla","invoice_discount_pct":10,"additional_discount_pct":10},{"chain":"beet-elgomla","invoice_discount_pct":10,"additional_discount_pct":0}]}`), 0o600); err != nil {
		t.Fatal(err)
	}
	discounts, err := LoadChainExtraDiscounts(profFile)
	if err != nil {
		t.Fatal(err)
	}
	if discounts["fathalla"] != 10 {
		t.Fatalf("expected fathalla=10, got %+v", discounts)
	}
	if _, ok := discounts["beet-elgomla"]; ok {
		t.Fatalf("beet-elgomla with 0%% extra must not be included: %+v", discounts)
	}

	plan, err := BuildReenrichPlan(ReenrichConfig{
		TenantID:           "tenant-adeco",
		TableRef:           "`p.d.sell_in_records`",
		BackupTableRef:     "`p.d.sell_in_records_backup_tds7`",
		SourceFiles:        []string{"in25.xlsx", "in26.xlsx"},
		ChainExtraDiscount: discounts,
		Apply:              false,
	})
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(plan.BackupSQL.SQL, "CREATE TABLE `p.d.sell_in_records_backup_tds7`") {
		t.Fatalf("unexpected backup SQL: %s", plan.BackupSQL.SQL)
	}
	if len(plan.Updates) != 3 {
		t.Fatalf("expected 3 updates (fathalla extra, 2025 returns, source_kind), got %d", len(plan.Updates))
	}
	if len(plan.RollbackSQL) != 1 || !strings.Contains(plan.RollbackSQL[0].SQL, "BEGIN TRANSACTION;") || !strings.Contains(plan.RollbackSQL[0].SQL, "INSERT INTO `p.d.sell_in_records` SELECT * FROM `p.d.sell_in_records_backup_tds7`") {
		t.Fatalf("unexpected rollback SQL: %+v", plan.RollbackSQL)
	}

	// Empty {"profiles": []} must parse without error.
	emptyProf := filepath.Join(dir, "empty_profiles.json")
	if err := os.WriteFile(emptyProf, []byte(`{"profiles":[]}`), 0o600); err != nil {
		t.Fatal(err)
	}
	if emptyMap, err := LoadChainExtraDiscounts(emptyProf); err != nil || len(emptyMap) != 0 {
		t.Fatalf("expected empty map with nil err for {\"profiles\":[]}, got %+v err=%v", emptyMap, err)
	}

	// VerifyBeforeAfter passes on valid apply and fails on mismatch.
	rows := sampleRows()
	res := ApplyReenrichInMemory(rows, ReenrichConfig{
		TenantID:           "tenant-adeco",
		SourceFiles:        []string{"in25.xlsx", "in26.xlsx"},
		ChainExtraDiscount: discounts,
		Apply:              true,
	})
	if err := VerifyBeforeAfter(res.Before, res.After, map[string]float64{"2025|fathalla": 9000.00, "2026|fathalla": 6000.00}); err != nil {
		t.Fatalf("VerifyBeforeAfter unexpected error: %v", err)
	}
	if err := VerifyBeforeAfter(res.Before, res.After, ReferenceSheetTotals); err == nil {
		t.Fatal("expected VerifyBeforeAfter to fail when signed net differs from ReferenceSheetTotals")
	}
	badAfter := append([]GroupSummary(nil), res.After...)
	badAfter[0].PositiveReturnRows = 1
	if err := VerifyBeforeAfter(res.Before, badAfter, nil); err == nil {
		t.Fatal("expected VerifyBeforeAfter to fail when positive_return_rows > 0")
	}
}
