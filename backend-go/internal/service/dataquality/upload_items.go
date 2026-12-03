package dataquality

import (
	"context"
	"fmt"
	"log"
	"strings"
	"time"

	"github.com/tashil/data-sharing/backend/internal/domain"
	"github.com/tashil/data-sharing/backend/internal/service/bigquery"
)

// Sell-In upload findings shown on the data-quality page.
const (
	DQSourceSellInUploadPrefix = "sellin_upload:"
	DQTypeUnknownItem          = "unknown_item"
)

// UnknownItem is a Sell-In item without a Product Master match (the rows are kept and counted).
type UnknownItem struct {
	ItemCode, Barcode, ItemName string
	Rows                        int
	Value                       float64
}

// RecordSellInUnknownItems replaces the unknown-item issues of one uploaded file. Issues of other
// sources and other files are untouched; items of this file that are now known auto-close.
// fileRows is the number of rows in the file (the cleanliness denominator); 0 = unknown, then
// only the unknown items' rows are counted.
func (s *Service) RecordSellInUnknownItems(ctx context.Context, tenantID, filename string, items []UnknownItem, fileRows int) error {
	source := DQSourceSellInUploadPrefix + strings.TrimSpace(filename)
	found, totalRows := unknownItemIssues(source, filename, items)
	if fileRows < totalRows {
		fileRows = totalRows
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	st, err := s.store.GetDataQualityState(ctx, tenantID)
	if err != nil {
		return err
	}
	Reconcile(st, source, found, s.now())
	setRun(st, domain.DataQualityRun{Source: source, SourceFile: filename, Sheet: filename, TotalRows: fileRows, RanAt: s.now()})
	st.TenantID = tenantID
	if err := s.store.SaveDataQualityState(ctx, st); err != nil {
		return err
	}
	s.rememberTenant(tenantID)
	log.Printf("[data-quality] tenant=%s sell-in %s: %d items not in the Product Master (%d of %d rows)", tenantID, filename, len(items), totalRows, fileRows)
	return nil
}

// unknownItemIssues builds one file's unknown-item issues and the rows they cover.
func unknownItemIssues(source, filename string, items []UnknownItem) ([]domain.DataQualityIssue, int) {
	found := make([]domain.DataQualityIssue, 0, len(items))
	totalRows := 0
	for _, it := range items {
		v := it.Value
		rows := it.Rows
		if rows <= 0 {
			rows = 1
		}
		totalRows += rows
		found = append(found, domain.DataQualityIssue{
			ID:            issueID(source, DQTypeUnknownItem, it.ItemCode, it.Barcode, it.ItemName),
			Source:        source,
			Type:          DQTypeUnknownItem,
			TypeLabel:     "صنف مش موجود في كارتة الأصناف",
			Severity:      domain.DQSeverityWarning,
			Sheet:         filename,
			Column:        "كود الصنف / الباركود",
			ItemCode:      it.ItemCode,
			Barcode:       it.Barcode,
			SKUName:       it.ItemName,
			AffectedRows:  rows,
			FoundValue:    fmt.Sprintf("%d صف", it.Rows),
			ExpectedValue: "الصنف يتضاف لكارتة الأصناف",
			ImpactEGP:     &v,
			ImpactBasis:   "قيمة صفوف الصنف في الملف (الصفوف محفوظة ومن غير سعر رسمي)",
			SourceFile:    filename,
		})
	}
	return found, totalRows
}

// setRun replaces the run of run.Source (or adds it).
func setRun(st *domain.DataQualityState, run domain.DataQualityRun) {
	for i := range st.Runs {
		if st.Runs[i].Source == run.Source {
			st.Runs[i] = run
			return
		}
	}
	st.Runs = append(st.Runs, run)
}

// dropRun removes the run of a source.
func dropRun(st *domain.DataQualityState, source string) {
	out := st.Runs[:0]
	for _, r := range st.Runs {
		if r.Source != source {
			out = append(out, r)
		}
	}
	st.Runs = out
}

// SellInFileSource is the current, Product-Master-enriched Sell-In data grouped by source file.
type SellInFileSource interface {
	SellInUnknownItemsByFile(tenantID string) (files []bigquery.SellInFileItems, planFiles []string, loaded bool)
}

// ReconcileSellInUnknownItems re-checks the unknown-item issues against the Sell-In rows counted
// now, so the page matches current data even without a new upload:
//   - a file still in the data: its unknown items are re-derived (new ones open, fixed ones
//     auto-close) and its run's row count becomes the file's current rows;
//   - a file no longer in the data (deleted / replaced): its open issues auto-close, its run goes;
//   - rows without file names (older loads): issues whose item is no longer unknown anywhere close.
//
// Plan files are left alone. ran is false when no Sell-In data is loaded (nothing is touched).
func (s *Service) ReconcileSellInUnknownItems(ctx context.Context, tenantID string) (ran bool, err error) {
	src, ok := s.sales.(SellInFileSource)
	if !ok {
		return false, nil
	}
	files, planFiles, loaded := src.SellInUnknownItemsByFile(tenantID)
	if !loaded {
		return false, nil
	}
	byFile := map[string]bigquery.SellInFileItems{}
	unknownAnywhere := map[string]bool{}
	named := false
	for _, f := range files {
		k := strings.ToLower(strings.TrimSpace(f.File))
		if k != "" {
			named = true
			byFile[k] = f
		}
		for _, u := range f.Unknown {
			unknownAnywhere[unknownItemKey(u.ItemCode, u.Barcode, u.ItemName)] = true
		}
	}
	plan := map[string]bool{}
	for _, p := range planFiles {
		plan[strings.ToLower(strings.TrimSpace(p))] = true
	}

	s.mu.Lock()
	defer s.mu.Unlock()
	st, err := s.store.GetDataQualityState(ctx, tenantID)
	if err != nil {
		return false, err
	}
	now := s.now()
	sources := map[string]bool{}
	for _, iss := range st.Issues {
		if strings.HasPrefix(iss.Source, DQSourceSellInUploadPrefix) {
			sources[iss.Source] = true
		}
	}
	for _, r := range st.Runs {
		if strings.HasPrefix(r.Source, DQSourceSellInUploadPrefix) {
			sources[r.Source] = true
		}
	}
	known := map[string]bool{}
	for source := range sources {
		known[strings.ToLower(strings.TrimSpace(strings.TrimPrefix(source, DQSourceSellInUploadPrefix)))] = true
	}
	for _, f := range files {
		name := strings.TrimSpace(f.File)
		if name != "" && len(f.Unknown) > 0 && !known[strings.ToLower(name)] {
			sources[DQSourceSellInUploadPrefix+name] = true
		}
	}
	openBefore := countOpenUnknown(st)
	for source := range sources {
		name := strings.TrimSpace(strings.TrimPrefix(source, DQSourceSellInUploadPrefix))
		key := strings.ToLower(name)
		if plan[key] {
			continue
		}
		if f, ok := byFile[key]; ok {
			items := make([]UnknownItem, 0, len(f.Unknown))
			for _, u := range f.Unknown {
				items = append(items, UnknownItem{ItemCode: u.ItemCode, Barcode: u.Barcode, ItemName: u.ItemName, Rows: u.Rows, Value: u.Value})
			}
			found, _ := unknownItemIssues(source, name, items)
			Reconcile(st, source, found, now)
			setRun(st, domain.DataQualityRun{Source: source, SourceFile: name, Sheet: name, TotalRows: f.Rows, RanAt: now})
			continue
		}
		if named {
			Reconcile(st, source, nil, now)
			dropRun(st, source)
			continue
		}
		for i := range st.Issues {
			iss := &st.Issues[i]
			if iss.Source != source || iss.Type != DQTypeUnknownItem || iss.Status != domain.DQStatusOpen {
				continue
			}
			if unknownAnywhere[unknownItemKey(iss.ItemCode, iss.Barcode, iss.SKUName)] {
				continue
			}
			t := now
			iss.Status, iss.StatusReason, iss.StatusBy, iss.AutoClosed, iss.UpdatedAt, iss.ResolvedAt =
				domain.DQStatusResolved, "لم تعد موجودة في آخر فحص", "system", true, now, &t
		}
	}
	st.TenantID = tenantID
	if err := s.store.SaveDataQualityState(ctx, st); err != nil {
		return false, err
	}
	s.rememberTenant(tenantID)
	log.Printf("[data-quality] tenant=%s sell-in unknown items reconciled with current data: open %d -> %d", tenantID, openBefore, countOpenUnknown(st))
	return true, nil
}

func unknownItemKey(code, barcode, name string) string {
	return strings.ToLower(strings.TrimSpace(code)) + "|" + strings.TrimSpace(barcode) + "|" + strings.TrimSpace(name)
}

func countOpenUnknown(st *domain.DataQualityState) int {
	n := 0
	for _, iss := range st.Issues {
		if iss.Type == DQTypeUnknownItem && iss.Status == domain.DQStatusOpen {
			n++
		}
	}
	return n
}

// FreshInterval rate-limits the page-load refresh (EnsureFresh) per tenant.
var FreshInterval = 10 * time.Minute

// EnsureFresh reconciles the tenant's issues with current data at most once per FreshInterval
// (the Errors page calls it on load). Until data is loaded it does nothing and retries next call.
func (s *Service) EnsureFresh(ctx context.Context, tenantID string) {
	key := tenantKey(tenantID)
	if key == "" {
		return
	}
	s.filesMu.Lock()
	if s.freshAt == nil {
		s.freshAt = map[string]time.Time{}
	}
	if last, ok := s.freshAt[key]; ok && s.now().Sub(last) < FreshInterval {
		s.filesMu.Unlock()
		return
	}
	s.freshAt[key] = s.now()
	s.filesMu.Unlock()
	ran, err := s.ReconcileSellInUnknownItems(ctx, tenantID)
	if err != nil {
		log.Printf("ERROR [data-quality] tenant=%s refresh failed: %v", tenantID, err)
	}
	if !ran || err != nil {
		s.filesMu.Lock()
		delete(s.freshAt, key)
		s.filesMu.Unlock()
	}
}

// Refresh re-runs every check of a tenant now (startup, after data is loaded).
func (s *Service) Refresh(ctx context.Context, tenantID string) {
	if tenantKey(tenantID) == "" {
		return
	}
	s.rememberTenant(tenantID)
	s.runTenant(ctx, tenantID)
}

func tenantKey(tenantID string) string {
	return strings.TrimPrefix(strings.ToLower(strings.TrimSpace(tenantID)), "tenant-")
}

// CloseKnownUnknownItems auto-closes open unknown_item issues whose item code or barcode is now in
// the live Product Master. It returns how many issues it closed.
func (s *Service) CloseKnownUnknownItems(ctx context.Context, tenantID string) (int, error) {
	if s.master == nil {
		return 0, nil
	}
	items := s.master.GetProductMasterItems(tenantID)
	if len(items) == 0 {
		return 0, nil
	}
	codes := make(map[string]bool, len(items))
	barcodes := make(map[string]bool, len(items))
	for _, it := range items {
		if c := domain.NormalizeItemCode(it.ItemCode); c != "" {
			codes[c] = true
		}
		if b := domain.CleanBarcode(it.Barcode); b != "" {
			barcodes[b] = true
		}
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	st, err := s.store.GetDataQualityState(ctx, tenantID)
	if err != nil {
		return 0, err
	}
	now := s.now()
	closed := 0
	for i := range st.Issues {
		iss := &st.Issues[i]
		if iss.Type != DQTypeUnknownItem || iss.Status != domain.DQStatusOpen {
			continue
		}
		code, bc := domain.NormalizeItemCode(iss.ItemCode), domain.CleanBarcode(iss.Barcode)
		if !(code != "" && codes[code]) && !(bc != "" && barcodes[bc]) {
			continue
		}
		t := now
		iss.Status, iss.StatusReason, iss.StatusBy, iss.AutoClosed, iss.UpdatedAt, iss.ResolvedAt =
			domain.DQStatusResolved, "الصنف بقى موجود في كارتة الأصناف", "system", true, now, &t
		closed++
	}
	if closed == 0 {
		return 0, nil
	}
	st.TenantID = tenantID
	if err := s.store.SaveDataQualityState(ctx, st); err != nil {
		return 0, err
	}
	log.Printf("[data-quality] tenant=%s auto-closed %d unknown item(s) now in the Product Master", tenantID, closed)
	return closed, nil
}

// RunAfterCommit re-runs the checks of one tenant after a committed upload: the Product Master
// check (when its file is known) and the unknown-item auto-close. Runs in the background after
// RerunDelay, so a burst of commits (e.g. the startup archive replay) collapses into one run.
func (s *Service) RunAfterCommit(tenantID string) {
	if strings.TrimSpace(tenantID) == "" {
		return
	}
	s.filesMu.Lock()
	defer s.filesMu.Unlock()
	s.tenants[tenantID] = true
	if s.commitTimers == nil {
		s.commitTimers = map[string]*time.Timer{}
	}
	if t := s.commitTimers[tenantID]; t != nil {
		t.Stop()
	}
	s.commitTimers[tenantID] = time.AfterFunc(RerunDelay, func() {
		ctx, cancel := context.WithTimeout(context.Background(), 2*time.Minute)
		defer cancel()
		s.runTenant(ctx, tenantID)
	})
}

func (s *Service) runTenant(ctx context.Context, tenantID string) {
	s.filesMu.Lock()
	f, ok := s.pmFiles[tenantID]
	s.filesMu.Unlock()
	if ok {
		if _, err := s.RunProductMaster(ctx, tenantID, f.name, f.raw); err != nil {
			log.Printf("ERROR [data-quality] tenant=%s re-check failed: %v", tenantID, err)
		}
	}
	if _, err := s.CloseKnownUnknownItems(ctx, tenantID); err != nil {
		log.Printf("ERROR [data-quality] tenant=%s unknown-item re-check failed: %v", tenantID, err)
	}
	ran, err := s.ReconcileSellInUnknownItems(ctx, tenantID)
	if err != nil {
		log.Printf("ERROR [data-quality] tenant=%s unknown-item reconcile failed: %v", tenantID, err)
	}
	if ran {
		s.filesMu.Lock()
		if s.freshAt == nil {
			s.freshAt = map[string]time.Time{}
		}
		s.freshAt[tenantKey(tenantID)] = s.now()
		s.filesMu.Unlock()
	}
}

func (s *Service) rememberTenant(tenantID string) {
	if strings.TrimSpace(tenantID) == "" {
		return
	}
	s.filesMu.Lock()
	s.tenants[tenantID] = true
	s.filesMu.Unlock()
}
