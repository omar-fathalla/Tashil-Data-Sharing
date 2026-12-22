package ingestion

import (
	"bytes"
	"context"
	"fmt"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"github.com/tashil/data-sharing/backend/internal/domain"
	"github.com/tashil/data-sharing/backend/internal/service/bigquery"
	"github.com/tashil/data-sharing/backend/internal/service/firestore"
)

func TestNonArchiveSnapshotInputMtimeBumpKeepsSnapshotValid(t *testing.T) {
	dir := t.TempDir()
	extraDir := t.TempDir()
	pmFile := filepath.Join(extraDir, "tenant-adeco.json")
	if err := os.WriteFile(pmFile, []byte(`{"items":[]}`), 0o644); err != nil {
		t.Fatal(err)
	}
	writeArchiveFile(t, dir, "sales.xlsx", "workbook-bytes")

	p, bq, fsr := newSnapshotTestProcessor(t, dir)
	p.WithSnapshotInputs([]string{extraDir}, nil)
	seedSnapshotData(t, bq, fsr)
	if err := p.WriteSnapshot(); err != nil {
		t.Fatalf("WriteSnapshot: %v", err)
	}

	// Simulate a container image rebuild where COPY updates mtime without changing file contents.
	future := time.Now().Add(2 * time.Hour)
	if err := os.Chtimes(pmFile, future, future); err != nil {
		t.Fatal(err)
	}
	p2, _, _ := newSnapshotTestProcessor(t, dir)
	p2.WithSnapshotInputs([]string{extraDir}, nil)
	added, err := p2.loadSnapshotIncremental()
	if err != nil || len(added) != 0 {
		t.Fatalf("expected valid snapshot when only extra input mtime changed, got added=%v err=%v", added, err)
	}

	// Changing the extra file's contents must still invalidate the snapshot.
	if err := os.WriteFile(pmFile, []byte(`{"items":[{"sku":"changed"}]}`), 0o644); err != nil {
		t.Fatal(err)
	}
	p3, _, _ := newSnapshotTestProcessor(t, dir)
	p3.WithSnapshotInputs([]string{extraDir}, nil)
	if _, err := p3.loadSnapshotIncremental(); err == nil || !strings.Contains(err.Error(), "stale") {
		t.Fatalf("expected stale error when extra input content changed, got %v", err)
	}
}

func TestBackgroundRebuildWaitsForGateAdoptsDirectlyAndWritesStreamedSnapshot(t *testing.T) {
	dir := t.TempDir()
	writeArchiveFile(t, dir, "sales.xlsx", "workbook-bytes")

	p, bq, fsr := newSnapshotTestProcessor(t, dir)
	seedSnapshotData(t, bq, fsr)
	if err := p.WriteSnapshot(); err != nil {
		t.Fatal(err)
	}

	// Simulate a new server build so the existing snapshot is stale and triggers background rebuild.
	gate := make(chan struct{})
	var rebuildStarted atomic.Bool
	var rebuiltCalled atomic.Bool

	p2, bq2, _ := newSnapshotTestProcessor(t, dir)
	p2.snap.buildID = "new-build"
	p2.WithBackgroundRebuildStores(func(ctx context.Context) (SnapshotStore, SnapshotStore, error) {
		rebuildStarted.Store(true)
		tbq := bigquery.NewClient("test-proj", "test-dataset", true)
		tfs := firestore.NewClient("test-db", true)
		_ = tbq.ClearTenantData(ctx, "all")
		_ = tfs.ClearTenantData(ctx, "all")
		if err := tbq.InsertSellOutFacts(ctx, []domain.SellOutFact{
			{RecordID: "rebuilt-1", TenantID: "tenant-a", RetailerChain: "fathalla", StoreID: "s1", Barcode: "111", SKUName: "Rebuilt Tea", Category: "Beverages", IsOwnBrand: true, TransactionDate: "2026-01-31", QuantitySold: 5, NetRevenue: 100},
		}); err != nil {
			return nil, nil, err
		}
		if err := tfs.SaveIngestionBatch(ctx, &domain.IngestionBatch{BatchID: "b-rebuilt", TenantID: "tenant-a", Filename: "sales.xlsx", TotalRows: 1}); err != nil {
			return nil, nil, err
		}
		return tbq, tfs, nil
	}).WithBackgroundRebuildAfter(gate).OnRebuilt(func() {
		rebuiltCalled.Store(true)
	})

	mode, err := p2.RestoreOrReplay(context.Background())
	if err != nil || mode != "stale-snapshot+background-rebuild" {
		t.Fatalf("expected stale-snapshot+background-rebuild, got mode=%s err=%v", mode, err)
	}

	// Before gate closes, background rebuild must not run concurrently with startup loadData.
	time.Sleep(25 * time.Millisecond)
	if rebuildStarted.Load() {
		t.Fatal("background rebuild started before dataReady gate closed")
	}
	// Previous snapshot data should already be live while waiting.
	recs, _, err := bq2.GetSellOutRecords(context.Background(), "tenant-a", bigquery.RecordFilter{})
	if err != nil || len(recs) != 1 || recs[0].RecordID != "r1" {
		t.Fatalf("expected old snapshot records while rebuild waits, got %+v err=%v", recs, err)
	}

	close(gate)

	deadline := time.Now().Add(5 * time.Second)
	for time.Now().Before(deadline) {
		if rebuiltCalled.Load() {
			break
		}
		time.Sleep(10 * time.Millisecond)
	}
	if !rebuiltCalled.Load() {
		t.Fatal("OnRebuilt was not called after background rebuild finished")
	}

	// Live store must hold the rebuilt state.
	recs, _, err = bq2.GetSellOutRecords(context.Background(), "tenant-a", bigquery.RecordFilter{})
	if err != nil || len(recs) != 1 || recs[0].RecordID != "rebuilt-1" {
		t.Fatalf("expected rebuilt records after swap, got %+v err=%v", recs, err)
	}

	// Fresh snapshot on disk must now match new-build and restore cleanly without rebuild.
	p3, bq3, _ := newSnapshotTestProcessor(t, dir)
	p3.snap.buildID = "new-build"
	mode3, err := p3.RestoreOrReplay(context.Background())
	if err != nil || mode3 != "snapshot" {
		t.Fatalf("expected clean snapshot restore after rebuild, got mode=%s err=%v", mode3, err)
	}
	recs3, _, err := bq3.GetSellOutRecords(context.Background(), "tenant-a", bigquery.RecordFilter{})
	if err != nil || len(recs3) != 1 || recs3[0].RecordID != "rebuilt-1" {
		t.Fatalf("expected restored rebuilt record, got %+v err=%v", recs3, err)
	}
}

func TestSaveArchivedFileDoesNotPinDiskWorkbooksInMemory(t *testing.T) {
	dir := t.TempDir()
	p, _, _ := newSnapshotTestProcessor(t, dir)

	payload := bytes.Repeat([]byte("workbook-data-"), 1024)
	saved := p.SaveArchivedFile("tenant-adeco", "batch_1", "big_2026.xlsx", payload, "fathalla", "2026", "01", 10, 2, 500)
	if saved == nil || saved.StoragePath == "" {
		t.Fatalf("expected disk archive entry, got %+v", saved)
	}

	p.archiveMu.RLock()
	_, pinned := p.archivedBytes[saved.ID]
	p.archiveMu.RUnlock()
	if pinned {
		t.Fatalf("disk-backed archived workbook %s must not remain pinned in p.archivedBytes", saved.ID)
	}

	// Lazy disk read must still return identical bytes.
	_, got, err := p.GetArchivedFile(context.Background(), "tenant-adeco", saved.ID)
	if err != nil || !bytes.Equal(got, payload) {
		t.Fatalf("GetArchivedFile failed after unpinning: err=%v len=%d", err, len(got))
	}
}

func TestArchiveRebuildLeaseAdoptsPeerSnapshot(t *testing.T) {
	dir := t.TempDir()
	writeArchiveFile(t, dir, "sales.xlsx", "workbook-bytes")

	leases := firestore.NewClient("db", true)
	if ok, _ := leases.TryAcquireLease(context.Background(), snapshotRebuildLease, "peer-instance", time.Hour); !ok {
		t.Fatal("setup: failed to acquire peer lease")
	}

	// Peer writes a fresh snapshot for new-build while holding the lease.
	peer, pbq, pfs := newSnapshotTestProcessor(t, dir)
	peer.snap.buildID = "new-build"
	if err := pbq.InsertSellOutFacts(context.Background(), []domain.SellOutFact{
		{RecordID: "peer-row", TenantID: "tenant-a", RetailerChain: "fathalla", StoreID: "s1", Barcode: "111", SKUName: "Peer Tea", Category: "Beverages", IsOwnBrand: true},
	}); err != nil {
		t.Fatal(err)
	}
	_ = pfs.SaveIngestionBatch(context.Background(), &domain.IngestionBatch{BatchID: "b-peer", TenantID: "tenant-a", Filename: "sales.xlsx"})
	if err := peer.WriteSnapshot(); err != nil {
		t.Fatal(err)
	}

	origPoll := rebuildFollowerPoll
	rebuildFollowerPoll = 5 * time.Millisecond
	defer func() { rebuildFollowerPoll = origPoll }()

	follower, fbq, _ := newSnapshotTestProcessor(t, dir)
	follower.snap.buildID = "new-build"
	follower.WithSyncLease(leases)
	var rebuiltLocally atomic.Bool
	follower.WithBackgroundRebuildStores(func(ctx context.Context) (SnapshotStore, SnapshotStore, error) {
		rebuiltLocally.Store(true)
		return nil, nil, nil
	})

	follower.runBackgroundRebuild(context.Background())
	if rebuiltLocally.Load() {
		t.Fatal("follower must adopt peer's valid snapshot instead of running a duplicate rebuild")
	}
	recs, _, err := fbq.GetSellOutRecords(context.Background(), "tenant-a", bigquery.RecordFilter{})
	if err != nil || len(recs) != 1 || recs[0].RecordID != "peer-row" {
		t.Fatalf("expected peer snapshot rows after adoption, got %+v err=%v", recs, err)
	}
}

func TestStreamingSnapshotAndAdoptBoundedHeapGrowth(t *testing.T) {
	if testing.Short() {
		t.Skip("skipping heap-bound test in -short mode")
	}
	dir := t.TempDir()
	writeArchiveFile(t, dir, "sales.xlsx", "workbook-bytes")

	const rowCount = 15_000
	makeFacts := func(prefix string) []domain.SellOutFact {
		facts := make([]domain.SellOutFact, rowCount)
		for i := range facts {
			facts[i] = domain.SellOutFact{
				RecordID:         fmt.Sprintf("%s_%d", prefix, i),
				TenantID:         "tenant-adeco",
				RetailerChain:    "fathalla",
				StoreID:          fmt.Sprintf("fat_s_%d", i%25),
				StoreName:        fmt.Sprintf("فتح الله فرع %d", i%25),
				Supplier:         fmt.Sprintf("مورد %d", i%20),
				Category:         "منعمات",
				Barcode:          fmt.Sprintf("622300%06d", i%500),
				SKUName:          fmt.Sprintf("صنف تجريبي %d", i%500),
				TransactionDate:  "2026-01-31",
				QuantitySold:     10,
				NetRevenue:       250.5,
				IngestionBatchID: "batch_mem_test",
				SourceFilename:   "40-Adco-2026.xlsx",
				IsOwnBrand:       i%4 == 0,
			}
		}
		return facts
	}

	p, bq, fsr := newSnapshotTestProcessor(t, dir)
	if err := bq.InsertSellOutFacts(context.Background(), makeFacts("old")); err != nil {
		t.Fatal(err)
	}
	_ = fsr.SaveIngestionBatch(context.Background(), &domain.IngestionBatch{BatchID: "b1", TenantID: "tenant-adeco", Filename: "40-Adco-2026.xlsx"})
	if err := p.WriteSnapshot(); err != nil {
		t.Fatal(err)
	}

	runtime.GC()
	var mBase runtime.MemStats
	runtime.ReadMemStats(&mBase)

	// Run background rebuild with AdoptSnapshotFrom + streamed WriteSnapshot (no ExportSnapshot round-trip).
	p.snap.buildID = "new-build"
	p.WithBackgroundRebuildStores(func(ctx context.Context) (SnapshotStore, SnapshotStore, error) {
		tbq := bigquery.NewClient("test-proj", "test-dataset", true)
		tfs := firestore.NewClient("test-db", true)
		_ = tbq.InsertSellOutFacts(ctx, makeFacts("new"))
		_ = tfs.SaveIngestionBatch(ctx, &domain.IngestionBatch{BatchID: "b2", TenantID: "tenant-adeco", Filename: "40-Adco-2026.xlsx"})
		return tbq, tfs, nil
	})
	p.runBackgroundRebuild(context.Background())

	runtime.GC()
	var mAfter runtime.MemStats
	runtime.ReadMemStats(&mAfter)

	// Live heap after swap + snapshot write must stay near the single live dataset (no leaked rebuild copy).
	const maxAllowedRetainedDelta = 15 << 20 // 15 MiB ceiling over baseline for 15k rows
	if mAfter.HeapAlloc > mBase.HeapAlloc+maxAllowedRetainedDelta {
		t.Fatalf("retained heap grew too much after rebuild: before=%d MiB after=%d MiB",
			mBase.HeapAlloc>>20, mAfter.HeapAlloc>>20)
	}

	// Verify the streamed snapshot on disk loads back accurately via StreamImport.
	pCheck, bqCheck, _ := newSnapshotTestProcessor(t, dir)
	pCheck.snap.buildID = "new-build"
	if mode, err := pCheck.RestoreOrReplay(context.Background()); err != nil || mode != "snapshot" {
		t.Fatalf("expected streamed snapshot restore, got mode=%s err=%v", mode, err)
	}
	_, total, err := bqCheck.GetSellOutRecords(context.Background(), "tenant-adeco", bigquery.RecordFilter{Supplier: "all", Limit: 1})
	if err != nil || total != rowCount {
		t.Fatalf("expected %d rows after streamed restore, got total=%d err=%v", rowCount, total, err)
	}
}
