package dataquality

import (
	"context"
	"fmt"
	"log"
	"strings"
	"time"

	"github.com/tashil/data-sharing/backend/internal/domain"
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
	run := domain.DataQualityRun{
		Source: source, SourceFile: filename, Sheet: filename,
		TotalRows: fileRows, RanAt: s.now(),
	}
	replaced := false
	for i := range st.Runs {
		if st.Runs[i].Source == source {
			st.Runs[i] = run
			replaced = true
			break
		}
	}
	if !replaced {
		st.Runs = append(st.Runs, run)
	}
	st.TenantID = tenantID
	if err := s.store.SaveDataQualityState(ctx, st); err != nil {
		return err
	}
	s.rememberTenant(tenantID)
	log.Printf("[data-quality] tenant=%s sell-in %s: %d items not in the Product Master (%d of %d rows)", tenantID, filename, len(items), totalRows, fileRows)
	return nil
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
}

func (s *Service) rememberTenant(tenantID string) {
	if strings.TrimSpace(tenantID) == "" {
		return
	}
	s.filesMu.Lock()
	s.tenants[tenantID] = true
	s.filesMu.Unlock()
}
