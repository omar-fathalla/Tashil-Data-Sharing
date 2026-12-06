package dataquality

import (
	"context"
	"fmt"
	"log"
	"math"
	"sort"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/tashil/data-sharing/backend/internal/domain"
	"github.com/tashil/data-sharing/backend/internal/service/bigquery"
)

// Store persists issues + statuses per tenant (Firestore).
type Store interface {
	GetDataQualityState(ctx context.Context, tenantID string) (*domain.DataQualityState, error)
	SaveDataQualityState(ctx context.Context, d *domain.DataQualityState) error
}

// SalesSource gives Sell-Out / Sell-In records used to size an issue's impact.
type SalesSource interface {
	GetSellOutRecords(ctx context.Context, tenantID string, filter bigquery.RecordFilter) ([]domain.SellOutFact, int, error)
	GetSellInRecords(ctx context.Context, tenantID string, filter bigquery.SellInRecordFilter) ([]domain.SellInRecord, int, error)
}

// MasterSource is the live product master (after in-app edits).
type MasterSource interface {
	GetProductMasterItems(tenantID string) []domain.ProductMasterItem
}

type sourceFile struct {
	name string
	raw  []byte
}

// Service runs checks, reconciles them with persisted statuses and serves reads.
type Service struct {
	store  Store
	sales  SalesSource
	master MasterSource
	mu     sync.Mutex // serializes read-modify-write of a tenant's state
	now    func() time.Time

	filesMu sync.Mutex
	pmFiles map[string]sourceFile // tenant -> latest uploaded Product Master
	tenants map[string]bool       // tenants with checks to refresh on a source change
	timer   *time.Timer

	commitTimers map[string]*time.Timer // per-tenant debounce of RunAfterCommit
	freshAt      map[string]time.Time   // last reconcile with current data, per tenant
}

// RerunDelay debounces bursts of source changes before checks re-run.
var RerunDelay = 2 * time.Second

func NewService(store Store, sales SalesSource) *Service {
	return &Service{store: store, sales: sales, now: func() time.Time { return time.Now().UTC() },
		pmFiles: map[string]sourceFile{}, tenants: map[string]bool{}}
}

// WithMaster lets re-checks see in-app master edits.
func (s *Service) WithMaster(m MasterSource) *Service { s.master = m; return s }

// SetProductMasterFile remembers the tenant's latest Product Master (re-checked on every change).
func (s *Service) SetProductMasterFile(tenantID, filename string, raw []byte) {
	s.filesMu.Lock()
	s.pmFiles[tenantID] = sourceFile{name: filename, raw: append([]byte(nil), raw...)}
	s.tenants[tenantID] = true
	s.filesMu.Unlock()
}

// OnSourceChanged is called on any source change (master upload/edit, sell-in/out, chain
// discounts, ...). Checks re-run after RerunDelay so bursts collapse into one run.
func (s *Service) OnSourceChanged() {
	s.filesMu.Lock()
	defer s.filesMu.Unlock()
	if s.timer != nil {
		s.timer.Stop()
	}
	s.timer = time.AfterFunc(RerunDelay, func() { s.RerunAll(context.Background()) })
}

// RerunAll re-checks every known tenant: its Product Master file and its open unknown items.
func (s *Service) RerunAll(ctx context.Context) {
	s.filesMu.Lock()
	tenants := make([]string, 0, len(s.tenants))
	for t := range s.tenants {
		tenants = append(tenants, t)
	}
	s.filesMu.Unlock()
	sort.Strings(tenants)
	for _, t := range tenants {
		s.runTenant(ctx, t)
	}
}

type salesTotals struct{ sellOut, sellIn map[string]float64 }

func (s *Service) loadSales(ctx context.Context, tenant string) salesTotals {
	t := salesTotals{sellOut: map[string]float64{}, sellIn: map[string]float64{}}
	if s.sales == nil {
		return t
	}
	if recs, _, err := s.sales.GetSellOutRecords(ctx, tenant, bigquery.RecordFilter{Limit: math.MaxInt32}); err == nil {
		for _, r := range recs {
			if c := domain.NormalizeItemCode(r.ItemCode); c != "" {
				t.sellOut["c:"+c] += r.NetRevenue
			}
			if b := domain.CleanBarcode(r.Barcode); b != "" {
				t.sellOut["b:"+b] += r.NetRevenue
			}
		}
	}
	if recs, _, err := s.sales.GetSellInRecords(ctx, tenant, bigquery.SellInRecordFilter{Limit: math.MaxInt32}); err == nil {
		for _, r := range recs {
			if c := domain.NormalizeItemCode(r.ItemCode); c != "" {
				t.sellIn["c:"+c] += r.NetValueEGP
			}
			if b := domain.CleanBarcode(r.Barcode); b != "" {
				t.sellIn["b:"+b] += r.NetValueEGP
			}
		}
	}
	return t
}

// impact = Sell-Out sales of the SKU (by code, else barcode); else its Sell-In value; else unknown.
// For a duplicated barcode the barcode total is shared by several SKUs, so only the code is used.
func (t salesTotals) impact(iss domain.DataQualityIssue) (*float64, string) {
	keys := []string{}
	if iss.ItemCode != "" {
		keys = append(keys, "c:"+iss.ItemCode)
	}
	if iss.Barcode != "" && iss.Type != domain.DQTypeDuplicateBarcode {
		keys = append(keys, "b:"+domain.CleanBarcode(iss.Barcode))
	}
	for _, src := range []struct {
		m     map[string]float64
		basis string
	}{{t.sellOut, "مبيعات Sell-Out للصنف"}, {t.sellIn, "قيمة Sell-In للصنف"}} {
		for _, k := range keys {
			if v, ok := src.m[k]; ok && v != 0 {
				r := math.Round(v*100) / 100
				return &r, src.basis
			}
		}
	}
	return nil, ""
}

// RunProductMaster checks an uploaded Product Master and merges results into the tenant's issues.
func (s *Service) RunProductMaster(ctx context.Context, tenantID, filename string, raw []byte) (*domain.DataQualityRun, error) {
	var current []domain.ProductMasterItem
	if s.master != nil {
		current = s.master.GetProductMasterItems(tenantID)
	}
	res, err := CheckProductMaster(filename, raw, current...)
	if err != nil {
		return nil, err
	}
	sales := s.loadSales(ctx, tenantID)
	for i := range res.Issues {
		res.Issues[i].ImpactEGP, res.Issues[i].ImpactBasis = sales.impact(res.Issues[i])
	}
	run := domain.DataQualityRun{Source: domain.DQSourceProductMaster, SourceFile: filename, Sheet: res.Sheet,
		TotalRows: res.TotalRows, CriticalRows: res.CriticalRows, RanAt: s.now()}
	s.mu.Lock()
	defer s.mu.Unlock()
	st, err := s.store.GetDataQualityState(ctx, tenantID)
	if err != nil {
		return nil, err
	}
	Reconcile(st, domain.DQSourceProductMaster, res.Issues, s.now())
	replaced := false
	for i := range st.Runs {
		if st.Runs[i].Source == run.Source {
			st.Runs[i] = run
			replaced = true
		}
	}
	if !replaced {
		st.Runs = append(st.Runs, run)
	}
	st.TenantID = tenantID
	if err := s.store.SaveDataQualityState(ctx, st); err != nil {
		return nil, err
	}
	log.Printf("[data-quality] tenant=%s product_master %s: %d rows, %d issues, %d rows with critical issues",
		tenantID, filename, res.TotalRows, len(res.Issues), res.CriticalRows)
	return &run, nil
}

// Reconcile merges a fresh check of one source into the persisted state:
//   - known issues keep id, first_seen and a manual status (an ignored issue stays ignored);
//     a closed issue found again is reopened;
//   - new issues open;
//   - open issues of that source no longer found are auto-closed as fixed.
func Reconcile(st *domain.DataQualityState, source string, found []domain.DataQualityIssue, now time.Time) {
	byID := map[string]int{}
	for i, iss := range st.Issues {
		byID[iss.ID] = i
	}
	seen := map[string]bool{}
	for _, f := range found {
		if seen[f.ID] {
			continue
		}
		seen[f.ID] = true
		f.LastSeen = now
		if i, ok := byID[f.ID]; ok {
			old := st.Issues[i]
			f.FirstSeen = old.FirstSeen
			f.Status, f.StatusReason, f.StatusBy = old.Status, old.StatusReason, old.StatusBy
			f.UpdatedAt = old.UpdatedAt
			f.ResolvedAt = old.ResolvedAt
			if old.Status == domain.DQStatusResolved {
				f.Status, f.StatusReason, f.StatusBy, f.UpdatedAt, f.ResolvedAt = domain.DQStatusOpen, "ظهرت مجددًا في آخر فحص", "system", now, nil
			}
			st.Issues[i] = f
			continue
		}
		f.FirstSeen, f.UpdatedAt, f.Status = now, now, domain.DQStatusOpen
		st.Issues = append(st.Issues, f)
		byID[f.ID] = len(st.Issues) - 1
	}
	for i := range st.Issues {
		iss := &st.Issues[i]
		if iss.Source == source && !seen[iss.ID] && iss.Status == domain.DQStatusOpen {
			t := now
			iss.Status, iss.StatusReason, iss.StatusBy, iss.AutoClosed, iss.UpdatedAt, iss.ResolvedAt = domain.DQStatusResolved, "لم تعد موجودة في آخر فحص", "system", true, now, &t
		}
	}
}

// IssueFilter narrows ListIssues; empty fields match everything.
type IssueFilter struct{ Source, Type, Severity, Status string }

func (s *Service) ListIssues(ctx context.Context, tenantID string, f IssueFilter) ([]domain.DataQualityIssue, error) {
	st, err := s.store.GetDataQualityState(ctx, tenantID)
	if err != nil {
		return nil, err
	}
	out := []domain.DataQualityIssue{}
	hideQA := domain.HidesQATestData(tenantID)
	for _, iss := range st.Issues {
		if hideQA && isQATestIssue(iss) {
			continue
		}
		if (f.Source == "" || iss.Source == f.Source) && (f.Type == "" || iss.Type == f.Type) &&
			(f.Severity == "" || iss.Severity == f.Severity) && (f.Status == "" || iss.Status == f.Status) {
			if isPlanFileIssue(iss) {
				iss.NotFeedingNumbers = true
				iss.NotFeedingNoteAR = NotFeedingNumbersNoteAR
			}
			out = append(out, iss)
		}
	}
	sort.SliceStable(out, func(i, j int) bool {
		if out[i].Source != out[j].Source {
			return out[i].Source < out[j].Source
		}
		if out[i].Severity != out[j].Severity {
			return out[i].Severity == domain.DQSeverityCritical
		}
		return out[i].Row < out[j].Row
	})
	return out, nil
}

// NotFeedingNumbersNoteAR labels issues of a Sell-In Plan workbook: the plan is not Sell-In actuals, so no
// number, total or achievement is built from it any more.
const NotFeedingNumbersNoteAR = "ملف الخطة لا يغذي أي أرقام حاليًا (الخطة ليست مبيعات Sell-In فعلية)"

// isPlanFileIssue: the issue belongs to a Plan workbook (by its file or source name), never by values.
func isPlanFileIssue(iss domain.DataQualityIssue) bool {
	return domain.IsSellInPlanName(iss.SourceFile) || domain.IsSellInPlanName(iss.Sheet) ||
		(strings.HasPrefix(iss.Source, DQSourceSellInUploadPrefix) &&
			domain.IsSellInPlanName(strings.TrimPrefix(iss.Source, DQSourceSellInUploadPrefix)))
}

func isPlanSource(source, file, sheet string) bool {
	return domain.IsSellInPlanName(file) || domain.IsSellInPlanName(sheet) ||
		(strings.HasPrefix(source, DQSourceSellInUploadPrefix) &&
			domain.IsSellInPlanName(strings.TrimPrefix(source, DQSourceSellInUploadPrefix)))
}

// isQATestIssue: an issue about a QA test item (code or name), hidden like the QA rows themselves.
func isQATestIssue(iss domain.DataQualityIssue) bool {
	return domain.IsQATestName(iss.ItemCode) || domain.IsQATestName(iss.SKUName)
}

var ErrNotFound = fmt.Errorf("issue not found")

// UpdateStatus sets an issue's status. Ignoring requires a reason.
func (s *Service) UpdateStatus(ctx context.Context, tenantID, id, newStatus, reason, by string) (*domain.DataQualityIssue, error) {
	switch newStatus {
	case domain.DQStatusOpen, domain.DQStatusResolved, domain.DQStatusIgnored:
	default:
		return nil, fmt.Errorf("invalid status %q", newStatus)
	}
	reason = strings.TrimSpace(reason)
	if newStatus == domain.DQStatusIgnored && reason == "" {
		return nil, fmt.Errorf("reason is required to ignore an issue")
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	st, err := s.store.GetDataQualityState(ctx, tenantID)
	if err != nil {
		return nil, err
	}
	for i := range st.Issues {
		if st.Issues[i].ID == id {
			iss := &st.Issues[i]
			now := s.now()
			iss.Status, iss.StatusReason, iss.StatusBy, iss.AutoClosed, iss.UpdatedAt = newStatus, reason, by, false, now
			iss.ResolvedAt = nil
			if newStatus == domain.DQStatusResolved {
				iss.ResolvedAt = &now
			}
			if err := s.store.SaveDataQualityState(ctx, st); err != nil {
				return nil, err
			}
			cp := *iss
			return &cp, nil
		}
	}
	return nil, ErrNotFound
}

// TypeSummary is one card on the Errors page.
type TypeSummary struct {
	Source    string  `json:"source"`
	Type      string  `json:"type"`
	TypeLabel string  `json:"type_label"`
	Severity  string  `json:"severity"`
	Open      int     `json:"open"`
	// NotFeedingOpen counts open issues of a file that feeds no number (Plan workbook); not part of Open.
	NotFeedingOpen    int  `json:"not_feeding_open,omitempty"`
	NotFeedingNumbers bool `json:"not_feeding_numbers,omitempty"`
	Resolved  int     `json:"resolved"`
	Ignored   int     `json:"ignored"`
	Total     int     `json:"total"`
	ImpactEGP float64 `json:"impact_egp"` // open issues only; SKUs counted once per type
}

type SourceSummary struct {
	Source        string    `json:"source"`
	SourceFile    string    `json:"source_file"`
	Sheet         string    `json:"sheet"`
	TotalRows     int       `json:"total_rows"`
	CriticalRows  int       `json:"critical_rows"` // rows with an open critical issue
	IssueRows     int       `json:"issue_rows"`    // rows with any open issue (critical or warning)
	CleanlinessPc float64   `json:"cleanliness_pct"`
	Open          int       `json:"open"`
	RanAt         time.Time `json:"ran_at"`
	// NotFeedingNumbers: the source is a Plan workbook that feeds no number; it is listed but its
	// rows and issues are outside the totals, the open count and the cleanliness gauge.
	NotFeedingNumbers bool `json:"not_feeding_numbers,omitempty"`
	NotFeedingOpen    int  `json:"not_feeding_open,omitempty"`
}

type Summary struct {
	Sources       []SourceSummary `json:"sources"`
	Types         []TypeSummary   `json:"types"`
	TotalRows     int             `json:"total_rows"`
	CriticalRows  int             `json:"critical_rows"`
	IssueRows     int             `json:"issue_rows"`
	CleanlinessPc float64         `json:"cleanliness_pct"`
	Open          int             `json:"open"`
	// NotFeedingOpen is the open issues of files that feed no number (Plan workbook), kept out of Open.
	NotFeedingOpen int       `json:"not_feeding_open"`
	NotFeedingNoteAR string  `json:"not_feeding_note_ar,omitempty"`
	Resolved      int             `json:"resolved"`
	Ignored       int             `json:"ignored"`
	UpdatedAt     time.Time       `json:"updated_at"`
}

// Summary: counts per source/type and cleanliness % = rows without any open issue / rows, so every
// open issue (critical or warning, e.g. an unknown item) lowers it.
// Row totals come from persisted Runs when present. Sources that only have Issues (e.g. sell-in
// unknown-item findings, or product_master after a restart before the PM file is re-registered)
// are still counted so the gauge never shows «0 من 0» / 100% while Open > 0.
func (s *Service) Summary(ctx context.Context, tenantID string) (*Summary, error) {
	st, err := s.store.GetDataQualityState(ctx, tenantID)
	if err != nil {
		return nil, err
	}
	sum := &Summary{Sources: []SourceSummary{}, Types: []TypeSummary{}, UpdatedAt: st.UpdatedAt}
	types := map[string]*TypeSummary{}
	impactSeen := map[string]bool{}
	critRows := map[string]map[int]bool{}
	openRows := map[string]map[int]bool{}
	openBySource := map[string]int{}
	rowlessOpen := map[string]int{}
	notFeedingBySource := map[string]int{}
	hideQA := domain.HidesQATestData(tenantID)
	for _, iss := range st.Issues {
		if hideQA && isQATestIssue(iss) {
			continue
		}
		k := iss.Source + "|" + iss.Type
		t := types[k]
		if t == nil {
			t = &TypeSummary{Source: iss.Source, Type: iss.Type, TypeLabel: iss.TypeLabel, Severity: iss.Severity}
			types[k] = t
		}
		if iss.Severity == domain.DQSeverityCritical {
			t.Severity = domain.DQSeverityCritical
		}
		t.Total++
		planIssue := isPlanFileIssue(iss)
		if planIssue {
			t.NotFeedingNumbers = true
		}
		switch iss.Status {
		case domain.DQStatusOpen:
			if planIssue {
				t.NotFeedingOpen++
				sum.NotFeedingOpen++
				notFeedingBySource[iss.Source]++
				continue
			}
			t.Open++
			sum.Open++
			openBySource[iss.Source]++
			if openRows[iss.Source] == nil {
				openRows[iss.Source] = map[int]bool{}
			}
			if iss.Row > 0 {
				openRows[iss.Source][iss.Row] = true
			} else {
				rowlessOpen[iss.Source] += issueAffectedRows(iss)
			}
			if iss.ImpactEGP != nil && !impactSeen[k+"|"+iss.ItemCode+"|"+iss.Barcode] {
				impactSeen[k+"|"+iss.ItemCode+"|"+iss.Barcode] = true
				t.ImpactEGP += *iss.ImpactEGP
			}
			if iss.Severity == domain.DQSeverityCritical {
				if critRows[iss.Source] == nil {
					critRows[iss.Source] = map[int]bool{}
				}
				critRows[iss.Source][iss.Row] = true
			}
		case domain.DQStatusResolved:
			t.Resolved++
			sum.Resolved++
		case domain.DQStatusIgnored:
			t.Ignored++
			sum.Ignored++
		}
	}
	for _, t := range types {
		t.ImpactEGP = math.Round(t.ImpactEGP*100) / 100
		sum.Types = append(sum.Types, *t)
	}
	sort.Slice(sum.Types, func(i, j int) bool {
		if sum.Types[i].Open != sum.Types[j].Open {
			return sum.Types[i].Open > sum.Types[j].Open
		}
		return sum.Types[i].Type < sum.Types[j].Type
	})
	covered := map[string]bool{}
	for _, r := range st.Runs {
		if isPlanSource(r.Source, r.SourceFile, r.Sheet) {
			sum.Sources = append(sum.Sources, SourceSummary{Source: r.Source, SourceFile: r.SourceFile, Sheet: r.Sheet,
				TotalRows: r.TotalRows, CleanlinessPc: 100, RanAt: r.RanAt, NotFeedingNumbers: true, NotFeedingOpen: notFeedingBySource[r.Source]})
			covered[r.Source] = true
			continue
		}
		total := r.TotalRows
		crit := len(critRows[r.Source])
		issueRows := len(openRows[r.Source]) + rowlessOpen[r.Source]
		if total <= 0 {
			total = fallbackSourceRows(r.Source, crit, openBySource[r.Source], openRows[r.Source], s, tenantID)
		}
		if total < issueRows {
			total = issueRows
		}
		ss := SourceSummary{Source: r.Source, SourceFile: r.SourceFile, Sheet: r.Sheet, TotalRows: total,
			CriticalRows: crit, IssueRows: issueRows, Open: openBySource[r.Source], RanAt: r.RanAt}
		ss.CleanlinessPc = cleanliness(ss.TotalRows, ss.IssueRows)
		sum.Sources = append(sum.Sources, ss)
		sum.TotalRows += ss.TotalRows
		sum.CriticalRows += ss.CriticalRows
		sum.IssueRows += ss.IssueRows
		covered[r.Source] = true
	}
	for source, open := range openBySource {
		if covered[source] {
			continue
		}
		crit := len(critRows[source])
		issueRows := len(openRows[source]) + rowlessOpen[source]
		total := fallbackSourceRows(source, crit, open, openRows[source], s, tenantID)
		if total < issueRows {
			total = issueRows
		}
		ss := SourceSummary{Source: source, TotalRows: total, CriticalRows: crit, IssueRows: issueRows, Open: open, RanAt: st.UpdatedAt}
		ss.CleanlinessPc = cleanliness(ss.TotalRows, ss.IssueRows)
		sum.Sources = append(sum.Sources, ss)
		sum.TotalRows += ss.TotalRows
		sum.CriticalRows += ss.CriticalRows
		sum.IssueRows += ss.IssueRows
	}
	for source, n := range notFeedingBySource {
		if covered[source] {
			continue
		}
		sum.Sources = append(sum.Sources, SourceSummary{Source: source, CleanlinessPc: 100, RanAt: st.UpdatedAt,
			NotFeedingNumbers: true, NotFeedingOpen: n})
	}
	if sum.NotFeedingOpen > 0 {
		sum.NotFeedingNoteAR = NotFeedingNumbersNoteAR
	}
	if sum.TotalRows <= 0 && sum.Open > 0 {
		sum.TotalRows = sum.Open
		if sum.CriticalRows <= 0 {
			for _, rows := range critRows {
				sum.CriticalRows += len(rows)
			}
		}
	}
	if sum.TotalRows < sum.IssueRows {
		sum.TotalRows = sum.IssueRows
	}
	sum.CleanlinessPc = cleanliness(sum.TotalRows, sum.IssueRows)
	return sum, nil
}

// issueAffectedRows is the rows an issue without a Row stands for: AffectedRows, else the count in
// FoundValue ("41 صف", written before AffectedRows existed), else 1.
func issueAffectedRows(iss domain.DataQualityIssue) int {
	if iss.AffectedRows > 0 {
		return iss.AffectedRows
	}
	if f := strings.Fields(iss.FoundValue); len(f) > 0 {
		if n, err := strconv.Atoi(f[0]); err == nil && n > 0 {
			return n
		}
	}
	return 1
}

// fallbackSourceRows picks a denominator when a Run is missing or has TotalRows=0.
func fallbackSourceRows(source string, crit, open int, openRowSet map[int]bool, s *Service, tenantID string) int {
	if source == domain.DQSourceProductMaster && s != nil && s.master != nil {
		if n := len(s.master.GetProductMasterItems(tenantID)); n > 0 {
			return n
		}
	}
	if n := len(openRowSet); n > 0 {
		if open > n {
			return open
		}
		if crit > n {
			return crit
		}
		return n
	}
	if open > 0 {
		return open
	}
	if crit > 0 {
		return crit
	}
	return 0
}

func cleanliness(total, affected int) float64 {
	if total <= 0 {
		return 100
	}
	if affected > total {
		affected = total
	}
	return math.Round(float64(total-affected)/float64(total)*10000) / 100
}
