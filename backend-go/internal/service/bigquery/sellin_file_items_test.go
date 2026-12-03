package bigquery

import (
	"context"
	"testing"

	"github.com/tashil/data-sharing/backend/internal/domain"
)

func TestSellInUnknownItemsByFile(t *testing.T) {
	c := newCPFRTestClient(t, nil, nil)
	if _, _, loaded := c.SellInUnknownItemsByFile(cpfrTestTenant); loaded {
		t.Fatal("no Sell-In rows yet: loaded must be false so nothing gets closed")
	}
	a := cpfrSellIn("a1", "fathalla", 2026, 8, "ALX", "صنف مجهول", 2, 100)
	a.ItemCode, a.SourceFilename = "UNK-1", "aug.xlsx"
	b := a
	b.RecordID, b.NetValueEGP = "a2", 50
	if err := c.SetSellInRecords(context.Background(), cpfrTestTenant, "aug.xlsx", []domain.SellInRecord{a, b}); err != nil {
		t.Fatal(err)
	}
	files, _, loaded := c.SellInUnknownItemsByFile(cpfrTestTenant)
	if !loaded || len(files) != 1 {
		t.Fatalf("loaded=%v files=%+v", loaded, files)
	}
	f := files[0]
	if f.File != "aug.xlsx" || f.Rows != 2 || len(f.Unknown) != 1 {
		t.Fatalf("file: %+v", f)
	}
	if u := f.Unknown[0]; u.ItemCode != "UNK-1" || u.Rows != 2 || u.Value != 150 {
		t.Fatalf("unknown item: %+v", u)
	}
}
