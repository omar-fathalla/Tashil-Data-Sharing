package dataquality

import (
	"context"
	"testing"
	"time"

	"github.com/tashil/data-sharing/backend/internal/domain"
	"github.com/tashil/data-sharing/backend/internal/service/bigquery"
)

type fakeFileSales struct {
	files  []bigquery.SellInFileItems
	plan   []string
	loaded bool
	calls  int
}

func (f *fakeFileSales) GetSellOutRecords(context.Context, string, bigquery.RecordFilter) ([]domain.SellOutFact, int, error) {
	return nil, 0, nil
}
func (f *fakeFileSales) GetSellInRecords(context.Context, string, bigquery.SellInRecordFilter) ([]domain.SellInRecord, int, error) {
	return nil, 0, nil
}
func (f *fakeFileSales) SellInUnknownItemsByFile(string) ([]bigquery.SellInFileItems, []string, bool) {
	f.calls++
	return f.files, f.plan, f.loaded
}

func issueByID(st *domain.DataQualityState) map[string]domain.DataQualityIssue {
	out := map[string]domain.DataQualityIssue{}
	for _, iss := range st.Issues {
		out[iss.ID] = iss
	}
	return out
}

func TestReconcileSellInUnknownItemsWithCurrentData(t *testing.T) {
	ctx := context.Background()
	store := &memStore{}
	svc := NewService(store, nil)
	// Upload-time state: in.xlsx had A and B unknown; old.xlsx (since deleted) had C; a legacy run
	// counted only the unknown rows as the file's total (the 0% cleanliness bug).
	if err := svc.RecordSellInUnknownItems(ctx, "adeco", "in.xlsx", []UnknownItem{
		{ItemCode: "A-1", ItemName: "صنف أ", Rows: 30, Value: 300},
		{ItemCode: "B-1", ItemName: "صنف ب", Rows: 20, Value: 200},
	}, 0); err != nil {
		t.Fatal(err)
	}
	if err := svc.RecordSellInUnknownItems(ctx, "adeco", "old.xlsx", []UnknownItem{{ItemCode: "C-1", Rows: 5, Value: 50}}, 0); err != nil {
		t.Fatal(err)
	}
	if err := svc.RecordSellInUnknownItems(ctx, "adeco", "plan_2026.xlsx", []UnknownItem{{ItemCode: "P-1", Rows: 2, Value: 20}}, 0); err != nil {
		t.Fatal(err)
	}
	before, _ := svc.Summary(ctx, "adeco")
	if before.CleanlinessPc != 0 {
		t.Fatalf("precondition: legacy runs give 0%%, got %.2f", before.CleanlinessPc)
	}

	sales := &fakeFileSales{loaded: true, plan: []string{"plan_2026.xlsx"}, files: []bigquery.SellInFileItems{
		// B is now in the Product Master; A is still unknown; in.xlsx has 1,000 rows.
		{File: "IN.xlsx", Rows: 1000, Unknown: []bigquery.SellInUnknownItem{{ItemCode: "A-1", ItemName: "صنف أ", Rows: 30, Value: 300}}},
		// A file never recorded before, with an unknown item.
		{File: "new.xlsx", Rows: 500, Unknown: []bigquery.SellInUnknownItem{{ItemCode: "D-1", Rows: 10, Value: 10}}},
		{File: "clean.xlsx", Rows: 400},
	}}
	svc.sales = sales
	ran, err := svc.ReconcileSellInUnknownItems(ctx, "adeco")
	if err != nil || !ran {
		t.Fatalf("ran=%v err=%v", ran, err)
	}
	st := mustState(t, store, "adeco")
	got := issueByID(st)
	srcIn := DQSourceSellInUploadPrefix + "in.xlsx"
	want := map[string]string{
		issueID(srcIn, DQTypeUnknownItem, "A-1", "", "صنف أ"):                                  domain.DQStatusOpen,
		issueID(srcIn, DQTypeUnknownItem, "B-1", "", "صنف ب"):                                  domain.DQStatusResolved,
		issueID(DQSourceSellInUploadPrefix+"old.xlsx", DQTypeUnknownItem, "C-1", "", ""):       domain.DQStatusResolved,
		issueID(DQSourceSellInUploadPrefix+"new.xlsx", DQTypeUnknownItem, "D-1", "", ""):       domain.DQStatusOpen,
		issueID(DQSourceSellInUploadPrefix+"plan_2026.xlsx", DQTypeUnknownItem, "P-1", "", ""): domain.DQStatusOpen,
	}
	for id, status := range want {
		if got[id].Status != status {
			t.Errorf("%s status=%q, want %q", id, got[id].Status, status)
		}
	}
	runs := map[string]int{}
	for _, r := range st.Runs {
		runs[r.Source] = r.TotalRows
	}
	if runs[srcIn] != 1000 || runs[DQSourceSellInUploadPrefix+"new.xlsx"] != 500 {
		t.Fatalf("runs must carry the files' current rows: %+v", runs)
	}
	if _, ok := runs[DQSourceSellInUploadPrefix+"old.xlsx"]; ok {
		t.Fatalf("a deleted file's run must go: %+v", runs)
	}
	if _, ok := runs[DQSourceSellInUploadPrefix+"clean.xlsx"]; ok {
		t.Fatalf("a clean file with no issues needs no source: %+v", runs)
	}
	sum, _ := svc.Summary(ctx, "adeco")
	// in.xlsx 30/1000 + new.xlsx 10/500 + plan 2/2 → 42 of 1,502 rows affected.
	if sum.Open != 3 || sum.IssueRows != 42 || sum.TotalRows != 1502 || sum.CleanlinessPc != 97.2 {
		t.Fatalf("open=%d issue_rows=%d total=%d cleanliness=%.2f", sum.Open, sum.IssueRows, sum.TotalRows, sum.CleanlinessPc)
	}
}

func TestReconcileSkipsWhenNoDataLoaded(t *testing.T) {
	ctx := context.Background()
	store := &memStore{}
	svc := NewService(store, nil)
	_ = svc.RecordSellInUnknownItems(ctx, "adeco", "in.xlsx", []UnknownItem{{ItemCode: "A-1", Rows: 3}}, 10)
	svc.sales = &fakeFileSales{loaded: false}
	if ran, err := svc.ReconcileSellInUnknownItems(ctx, "adeco"); ran || err != nil {
		t.Fatalf("ran=%v err=%v", ran, err)
	}
	if countOpenUnknown(mustState(t, store, "adeco")) != 1 {
		t.Fatal("nothing may close while Sell-In data is not loaded")
	}
}

func TestReconcileWithoutFileNamesClosesOnlyItemsKnownNow(t *testing.T) {
	ctx := context.Background()
	store := &memStore{}
	svc := NewService(store, nil)
	_ = svc.RecordSellInUnknownItems(ctx, "adeco", "in.xlsx", []UnknownItem{{ItemCode: "A-1", Rows: 3}, {ItemCode: "B-1", Rows: 2}}, 10)
	svc.sales = &fakeFileSales{loaded: true, files: []bigquery.SellInFileItems{
		{File: "", Rows: 100, Unknown: []bigquery.SellInUnknownItem{{ItemCode: "a-1", Rows: 3}}},
	}}
	if _, err := svc.ReconcileSellInUnknownItems(ctx, "adeco"); err != nil {
		t.Fatal(err)
	}
	got := issueByID(mustState(t, store, "adeco"))
	src := DQSourceSellInUploadPrefix + "in.xlsx"
	if got[issueID(src, DQTypeUnknownItem, "A-1", "", "")].Status != domain.DQStatusOpen ||
		got[issueID(src, DQTypeUnknownItem, "B-1", "", "")].Status != domain.DQStatusResolved {
		t.Fatalf("without file names only items no longer unknown anywhere close: %+v", got)
	}
}

func TestEnsureFreshIsRateLimited(t *testing.T) {
	ctx := context.Background()
	svc := NewService(&memStore{}, nil)
	now := time.Date(2026, 12, 3, 10, 0, 0, 0, time.UTC)
	svc.now = func() time.Time { return now }
	sales := &fakeFileSales{loaded: false}
	svc.sales = sales
	svc.EnsureFresh(ctx, "adeco")
	svc.EnsureFresh(ctx, "tenant-adeco")
	if sales.calls != 2 {
		t.Fatalf("until data is loaded every call retries, calls=%d", sales.calls)
	}
	sales.loaded = true
	svc.EnsureFresh(ctx, "adeco")
	svc.EnsureFresh(ctx, "tenant-adeco")
	if sales.calls != 3 {
		t.Fatalf("one reconcile per interval, calls=%d", sales.calls)
	}
	now = now.Add(FreshInterval + time.Second)
	svc.EnsureFresh(ctx, "adeco")
	if sales.calls != 4 {
		t.Fatalf("reconcile again after the interval, calls=%d", sales.calls)
	}
}

func TestQATestIssuesAreHiddenForAdeco(t *testing.T) {
	ctx := context.Background()
	store := &memStore{}
	svc := NewService(store, nil)
	_ = svc.RecordSellInUnknownItems(ctx, "adeco", "in.xlsx", []UnknownItem{
		{ItemCode: "QA-NOT-IN-MASTER-999", ItemName: "QA صنف مش موجود", Rows: 1},
		{ItemCode: "X-1", ItemName: "صنف حقيقي", Rows: 4},
	}, 100)
	issues, err := svc.ListIssues(ctx, "adeco", IssueFilter{Status: domain.DQStatusOpen})
	if err != nil {
		t.Fatal(err)
	}
	if len(issues) != 1 || issues[0].ItemCode != "X-1" {
		t.Fatalf("QA issues must be hidden: %+v", issues)
	}
	sum, _ := svc.Summary(ctx, "adeco")
	if sum.Open != 1 || sum.IssueRows != 4 {
		t.Fatalf("QA issues must not count: open=%d issue_rows=%d", sum.Open, sum.IssueRows)
	}
	_ = svc.RecordSellInUnknownItems(ctx, "other", "in.xlsx", []UnknownItem{{ItemCode: "QA-1", Rows: 1}}, 10)
	if other, _ := svc.ListIssues(ctx, "other", IssueFilter{}); len(other) != 1 {
		t.Fatalf("other tenants keep their QA rows: %+v", other)
	}
}
