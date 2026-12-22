package bigquery

import (
	"bytes"
	"context"
	"encoding/json"
	"strings"
	"testing"

	"github.com/tashil/data-sharing/backend/internal/domain"
)

func TestStreamAndAdoptSnapshotClearsCachesAndInternsStrings(t *testing.T) {
	ctx := context.Background()
	src := NewClient("proj", "ds", true)
	_ = src.ClearTenantData(ctx, "all")

	storeA := strings.Clone("فتح الله سموحة")
	storeB := strings.Clone("فتح الله سموحة")
	facts := []domain.SellOutFact{
		{
			RecordID: "f1", TenantID: "tenant-adeco", RetailerChain: "fathalla",
			StoreID: "fat_smouha", StoreName: storeA, Barcode: "6221111111111",
			SKUName: "Product A", Category: "Beverages", Supplier: "Adeco",
			IsOwnBrand: true, QuantitySold: 5, NetRevenue: 100, TransactionDate: "2026-01-31",
		},
		{
			RecordID: "f2", TenantID: "tenant-adeco", RetailerChain: "fathalla",
			StoreID: "fat_smouha", StoreName: storeB, Barcode: "6222222222222",
			SKUName: "Product B", Category: "Beverages", Supplier: "Adeco",
			IsOwnBrand: true, QuantitySold: 3, NetRevenue: 60, TransactionDate: "2026-01-31",
		},
	}
	if err := src.InsertSellOutFacts(ctx, facts); err != nil {
		t.Fatal(err)
	}

	// Stream snapshot -> decode via ImportSnapshotFromDecoder.
	var buf bytes.Buffer
	if err := src.StreamSnapshot(&buf); err != nil {
		t.Fatalf("StreamSnapshot: %v", err)
	}
	viaStream := NewClient("proj", "ds", true)
	if err := viaStream.ImportSnapshotFromDecoder(json.NewDecoder(&buf)); err != nil {
		t.Fatalf("ImportSnapshotFromDecoder: %v", err)
	}
	gotStream, totalStream, err := viaStream.GetSellOutRecords(ctx, "tenant-adeco", RecordFilter{Limit: 10})
	if err != nil || totalStream != 2 || len(gotStream) != 2 {
		t.Fatalf("expected 2 records after streamed import, got total=%d err=%v", totalStream, err)
	}

	// Seed a stale cache entry on dst before AdoptSnapshotFrom.
	dst := NewClient("proj", "ds", true)
	_ = dst.ClearTenantData(ctx, "all")
	_ = dst.InsertSellOutFacts(ctx, []domain.SellOutFact{
		{RecordID: "stale", TenantID: "tenant-adeco", RetailerChain: "fathalla", StoreID: "s0", Barcode: "6220000000000", SKUName: "Old", Category: "Old", IsOwnBrand: true, QuantitySold: 1, NetRevenue: 10, TransactionDate: "2026-01-31"},
	})
	_ = dst.CompetitorScopeIndex("tenant-adeco")
	_, _ = dst.GetExecutiveKPIs(ctx, "tenant-adeco", "ALL")

	if err := dst.AdoptSnapshotFrom(src); err != nil {
		t.Fatalf("AdoptSnapshotFrom: %v", err)
	}
	// Source slices should be released immediately after adoption.
	if len(src.records) != 0 {
		t.Fatalf("expected src.records to be cleared after AdoptSnapshotFrom, got %d", len(src.records))
	}
	gotAdopt, totalAdopt, err := dst.GetSellOutRecords(ctx, "tenant-adeco", RecordFilter{Limit: 10})
	if err != nil || totalAdopt != 2 || len(gotAdopt) != 2 {
		t.Fatalf("expected 2 records after AdoptSnapshotFrom, got total=%d err=%v", totalAdopt, err)
	}
	kpis, err := dst.GetExecutiveKPIs(ctx, "tenant-adeco", "ALL")
	if err != nil || kpis.TotalRevenue != 160 {
		t.Fatalf("expected stale KPI cache invalidated after AdoptSnapshotFrom, got %+v err=%v", kpis, err)
	}
}
