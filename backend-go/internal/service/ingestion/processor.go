package ingestion

import (
	"errors"

	"context"
	"fmt"
	"github.com/tashil/data-sharing/backend/internal/service/customers"
	"math"
	"os"
	"strconv"
	"strings"
	"sync"
	"sync/atomic"
	"time"

	"github.com/google/uuid"
	"github.com/tashil/data-sharing/backend/internal/domain"
	"github.com/tashil/data-sharing/backend/internal/middleware"
	"github.com/tashil/data-sharing/backend/internal/service/bigquery"
	"github.com/tashil/data-sharing/backend/internal/service/bqsink"
	"github.com/tashil/data-sharing/backend/internal/service/firestore"
	"github.com/tashil/data-sharing/backend/internal/service/gemini"
	"github.com/tashil/data-sharing/backend/internal/service/gemini/guardrails"
)

// sheetOrProductMasterCategory returns the Sell-Out category for an own-brand row.
// sheetCategory wins whenever the uploaded «المجموعة» cell is non-empty (already
// normalized the same way as competitor rows). pmCategory is used only for a blank cell.
func sheetOrProductMasterCategory(sheetCategory, pmCategory string) string {
	if strings.TrimSpace(sheetCategory) != "" {
		return sheetCategory
	}
	if cat := domain.NormalizeProductCategory(pmCategory); cat != "" {
		return cat
	}
	return strings.TrimSpace(pmCategory)
}

// IngestionResult contains the outcome of an ingestion operation returned to caller.
type IngestionResult struct {
	// PreviewFacts and CompetitorLinesMerged are filled only by a preview-only dry run
	// (WithPreviewOnly): the facts a commit would write, with nothing staged or persisted.
	PreviewFacts          []domain.SellOutFact `json:"-"`
	CompetitorLinesMerged int                  `json:"-"`
	UploadWarnings         []UploadIssue                            `json:"upload_warnings,omitempty"`
	QuarantinedCustomers   []customers.QuarantinedCustomer          `json:"quarantined_customers,omitempty"`
	UnknownBarcodes        []UnknownBarcode                         `json:"unknown_barcodes,omitempty"`
	PeriodBreakdown        []MonthSlice                             `json:"period_breakdown,omitempty"`
	ParseLayout            string                                   `json:"parse_layout,omitempty"`
	BatchID                string                                   `json:"batch_id"`
	ArchiveID              string                                   `json:"archive_id,omitempty"`
	ArchivedFile           *ArchivedFile                            `json:"archived_file,omitempty"`
	Filename               string                                   `json:"filename"`
	RetailerDetected       string                                   `json:"retailer_detected"`
	TotalRows              int                                      `json:"total_rows"`
	ValidRows              int                                      `json:"valid_rows"`
	AnomalyRows            int                                      `json:"anomaly_rows"`
	TotalRevenue           float64                                  `json:"total_revenue"`
	TotalQuantity          int                                      `json:"total_quantity"`
	ConfidenceScore        float64                                  `json:"confidence_score"`
	AutoCreatedStoresCount int                                      `json:"auto_created_stores_count"`
	DiscoveredBranches     []domain.Store                           `json:"discovered_branches,omitempty"`
	DiscoveredCategories   []string                                 `json:"discovered_categories,omitempty"`
	CompetitorsDetected    int                                      `json:"competitors_detected"`
	TenantMarketSharePct   float64                                  `json:"tenant_market_share_pct"`
	SheetsProcessed        []string                                 `json:"sheets_processed,omitempty"`
	DetectedSheets         []domain.DiscoveredSheetInfo             `json:"detected_sheets,omitempty"`
	SheetsDetectedCount    int                                      `json:"sheets_detected_count"`
	ColumnMapping          domain.ColumnMapping                     `json:"column_mapping"`
	Anomalies              []domain.IngestionAnomaly                `json:"anomalies"`
	SampleRecords          []domain.NormalizedRecord                `json:"sample_records"`
	Payload                *domain.NormalizedRetailIngestionPayload `json:"payload,omitempty"`
	ProductMasterSummary   *domain.ProductMasterSummaryResponse     `json:"summary,omitempty"`

	// Staging & Review Fields
	IsStaged              bool    `json:"is_staged"`
	IsCommitted           bool    `json:"is_committed"`
	DiscoveredRetailer    string  `json:"discovered_retailer"`
	TargetRetailer        string  `json:"target_retailer"`
	ChainMismatchDetected bool    `json:"chain_mismatch_detected"`
	SuggestedChain        string  `json:"suggested_chain,omitempty"`
	SuggestedChainName    string  `json:"suggested_chain_name,omitempty"`
	AiModelUsed           string  `json:"ai_model_used"`
	AiTierUsed            string  `json:"ai_tier_used"`
	Tier2Escalated        bool    `json:"tier2_escalated"`
	MappingSource         string  `json:"mapping_source,omitempty"` // ai | deterministic | cache | mock
	MappingConfidence     float64 `json:"mapping_confidence,omitempty"`
	// Validation mirrors payload.validation so web clients can read explanation_ar
	// without digging only into the nested payload (still also present on Payload).
	Validation *domain.IngestionValidation `json:"validation,omitempty"`

	// Guardrails (Phase A7): human approval gate + success metrics for Arabic UI.
	RequiresHumanApproval bool                       `json:"requires_human_approval,omitempty"`
	GuardrailReasonsAR    []string                   `json:"guardrail_reasons_ar,omitempty"`
	GuardrailMetrics      *guardrails.SuccessMetrics `json:"guardrail_metrics,omitempty"`

	// BigQuerySync reports the durable BigQuery write for committed uploads (nil for previews / when not attempted).
	BigQuerySync *bqsink.Result `json:"bigquery_sync,omitempty"`
}

// StagedUpload holds parsed in-memory workbook data before user explicitly commits.
type StagedUpload struct {
	BatchID                string
	TenantID               string
	Filename               string
	TargetChain            string
	DiscoveredChain        string
	ValidFacts             []domain.SellOutFact
	ValidNormalizedRecords []domain.NormalizedRecord
	SellInRecords          []domain.SellInRecord
	IsSellInPlan           bool
	ProductMasterSummary   *domain.ProductMasterSummaryResponse
	IsProductMaster        bool
	WBMeta                 bigquery.TenantWorkbookAnalytics
	DiscoveredStores       []domain.Store
	DiscoveredStoreMap     map[string]domain.Store
	OOSAlerts              []domain.OOSAlert
	Result                 *IngestionResult
	IsWideMatrix           bool
	PrevArchivedFile       *ArchivedFile
	PrevArchivedBytes      []byte
	CreatedAt              time.Time
	SheetMonths            []MonthSlice // Sell-Out months read from the workbook itself (period-conflict check at commit)
	PeriodChoice           string       // "form" | "sheet" chosen at dry-run; used when the commit request has none
	// Sell-Out dry-runs are archived only on a successful commit (with the month the choice implies).
	ArchivePending bool
	FileBytes      []byte
	ArchYear       string
	ArchMonth      string
	ArchRows       int
	ArchStores     int
	ArchRevenue    float64
	ArchUnits      float64
	// CorrectedPlan is an optional human column-map correction saved before commit.
	CorrectedPlan *gemini.ColumnMapPlan
}

// Processor coordinates parsing, AI normalization, validation, staging, and multi-tenant persistence.
type Processor struct {
	geminiAgent gemini.Agent
	syncLease   SyncLease // optional: one instance at a time runs the archive sync
	bqRepo      bigquery.Repository
	fsRepo      firestore.Repository
	stagedMu    sync.RWMutex
	staged      map[string]*StagedUpload
	archiveMu   sync.RWMutex
	// lastArchiveDiskSync throttles syncArchiveFromDisk (unix nanos, guarded by archiveMu).
	lastArchiveDiskSync int64
	archiveDir          string
	archivedFiles       map[string]*ArchivedFile
	archivedBytes       map[string][]byte
	sink                bqsink.Sink
	sellIn              *durableSync
	sellOut             *durableSync
	replaying           atomic.Bool
	heavyMu             sync.Mutex // serializes memory-heavy replay, archive-sync writes, and snapshot export
	rebuilding          atomic.Bool
	snap                snapshotConfig
	onRebuilt           func()
	// aggRefresher optionally overrides bqRepo for post-write analytics materialization
	// (tests inject a failing refresher; production leaves this nil and type-asserts bqRepo).
	aggRefresher AggregatesRefresher

	onProductMaster func(tenantID, filename string, raw []byte)

	customers      *customers.Registry
	onUploadIssues func(ctx context.Context, tenantID, filename string, unknown []UnknownBarcode, fileRows int)
	onCommitted    func(tenantID string)

	chainTerms ChainTermsResolver
}

// ChainTermsResolver returns a chain's cost terms for one Product Master item (saved chain profile,
// else defaults). bigquery.Client implements it.
type ChainTermsResolver interface {
	SellOutCostTerms(tenantID, chain string, pm domain.ProductMasterItem) domain.ChainCostTerms
}

// WithChainTerms makes uploaded Sell-Out cost follow the chain's terms, so new uploads store the cost
// the read path computes. nil keeps the default terms.
func (p *Processor) WithChainTerms(r ChainTermsResolver) *Processor {
	p.chainTerms = r
	return p
}

// applySellOutChainCost prices a Sell-Out fact from its Product Master item and its chain's terms.
func (p *Processor) applySellOutChainCost(tenantID string, f *domain.SellOutFact, pm domain.ProductMasterItem) {
	terms := domain.ChainCostTermsFor(domain.ChainDiscountProfile{}, false)
	if p.chainTerms != nil {
		terms = p.chainTerms.SellOutCostTerms(tenantID, f.RetailerChain, pm)
	}
	domain.ApplySellOutCost(f, terms.ChainNetUnitCostExclVAT(pm), p.priceListEffectiveFrom(tenantID))
}

// SetCustomerRegistry enables Sell-In customer quarantine (TOP RULE: exact approved names only).
func (p *Processor) SetCustomerRegistry(r *customers.Registry) {
	if r != nil && r.ChainOf == nil {
		r.ChainOf = storedChain
	}
	p.customers = r
}

// CustomerRegistry returns the registry (nil when disabled).
func (p *Processor) CustomerRegistry() *customers.Registry { return p.customers }

// OnUploadIssues registers a hook that records upload findings (unknown barcodes) on the data-quality page.
// fileRows is the number of rows read from the file.
func (p *Processor) OnUploadIssues(fn func(ctx context.Context, tenantID, filename string, unknown []UnknownBarcode, fileRows int)) {
	p.onUploadIssues = fn
}

// OnCommitted registers a hook run after every committed (non-preview) upload of any kind.
// It must not block.
func (p *Processor) OnCommitted(fn func(tenantID string)) {
	p.onCommitted = fn
}

func (p *Processor) notifyCommitted(tenantID string) {
	if p.onCommitted != nil {
		p.onCommitted(tenantID)
	}
}

// oosPairs counts the distinct own-brand (store, SKU) listings in the upload (tracked: any pair sold
// in any of its periods, plus alerted pairs) and how many have an out-of-stock alert. Their ratio is
// the OOS rate; there is no default. latestDate only gates that the upload has a period at all.
func oosPairs(facts []domain.SellOutFact, alerts []domain.OOSAlert, latestDate string) (alertPairs, trackedPairs int) {
	if latestDate == "" {
		return 0, 0
	}
	key := func(store, itemCode, barcode string) string {
		sku := domain.NormalizeItemCode(itemCode)
		if bc := domain.CleanBarcode(barcode); bc != "" {
			sku = bc
		}
		if store = strings.TrimSpace(store); store == "" || sku == "" {
			return ""
		}
		return store + "|" + sku
	}
	tracked := map[string]bool{}
	for _, f := range facts {
		if !(f.IsOwnBrand || strings.TrimSpace(f.Supplier) == "") {
			continue
		}
		if k := key(f.StoreID, f.ItemCode, f.Barcode); k != "" {
			tracked[k] = true
		}
	}
	alerted := map[string]bool{}
	for _, a := range alerts {
		if k := key(a.StoreID, a.ItemCode, a.Barcode); k != "" {
			alerted[k] = true
			tracked[k] = true
		}
	}
	return len(alerted), len(tracked)
}

func (p *Processor) priceListEffectiveFrom(tenantID string) string {
	if d, ok := p.bqRepo.(interface{ ProductMasterEffectiveFrom(string) string }); ok {
		return d.ProductMasterEffectiveFrom(tenantID)
	}
	return ""
}

// NewProcessor constructs a new ingestion processor.
func NewProcessor(agent gemini.Agent, bqRepo bigquery.Repository, fsRepo firestore.Repository) *Processor {
	archDir := strings.TrimSpace(os.Getenv("TASHIL_ARCHIVE_DIR"))
	p := &Processor{
		geminiAgent:   agent,
		bqRepo:        bqRepo,
		fsRepo:        fsRepo,
		staged:        make(map[string]*StagedUpload),
		archiveDir:    archDir,
		archivedFiles: make(map[string]*ArchivedFile),
		archivedBytes: make(map[string][]byte),
		sink:          bqsink.Noop{},
	}
	if archDir != "" {
		p.archiveMu.Lock()
		p.loadDiskArchiveLocked()
		p.archiveMu.Unlock()
	}
	return p
}

// ClearTenantData wipes all facts, stores, OOS alerts, and batches for a tenant (or "all" tenants).
func (p *Processor) ClearTenantData(ctx context.Context, tenantID string) error {
	if err := p.bqRepo.ClearTenantData(ctx, tenantID); err != nil {
		return fmt.Errorf("failed to clear bigquery data: %w", err)
	}
	if err := p.fsRepo.ClearTenantData(ctx, tenantID); err != nil {
		return fmt.Errorf("failed to clear firestore data: %w", err)
	}
	if strings.TrimSpace(strings.ToLower(tenantID)) != "all" {
		p.ClearTenantArchives(ctx, tenantID)
	}
	normSlug := strings.TrimPrefix(strings.TrimPrefix(strings.ToLower(strings.TrimSpace(tenantID)), "tenant-"), "tenant_")
	auditTenant := tenantID
	if normSlug != "" && normSlug != "system" && normSlug != "all" {
		auditTenant = "tenant-" + normSlug
	}
	_ = p.fsRepo.SaveAuditLog(ctx, &domain.AuditLogEntry{
		LogID:     fmt.Sprintf("audit_clear_%d", time.Now().UnixNano()),
		TenantID:  auditTenant,
		UserID:    "system-clear",
		UserEmail: "admin@adeco-retail.com",
		UserRole:  string(domain.RoleVendorAdmin),
		Action:    "DATA_CLEAR",
		Resource:  "all_fake_and_previous_data",
		Details:   "مسح كافة بيانات الأصناف والفروع والمبيعات غير الحقيقية وتصفير القاعدة استعداداً لرفع شيت الإكسيل الحقيقي",
		IPAddress: "127.0.0.1",
		Status:    "SUCCESS",
		CreatedAt: time.Now(),
	})
	return nil
}

func getChainDisplayName(chainCode string) string {
	switch strings.ToLower(strings.TrimSpace(chainCode)) {
	case "product-master", "product_master":
		return "كارتة الأصناف والأسعار (Product Master)"
	case "fathalla":
		return "أسواق فتح الله (Fathalla Market)"
	case "gomla":
		return "جملة ماركت (Gomla Market)"
	case "beet-elgomla", "beet_elgomla":
		return "بيت الجملة (Beet El-Gomla)"
	case "carrefour":
		return "كارفور مصر (Carrefour Egypt)"
	case "spinneys":
		return "سبينس مصر (Spinneys Egypt)"
	case "metro":
		return "مترو ماركت (Metro Market)"
	case "seoudi":
		return "سعودي ماركت (Seoudi Market)"
	case "kazyon":
		return "كازيون ماركت (Kazyon Market)"
	default:
		if name, ok := domain.GetCustomChainDisplayName(chainCode); ok && name != "" {
			return name
		}
		return chainCode
	}
}

func chainStorePrefix(chainCode string) string {
	switch strings.ToLower(strings.TrimSpace(chainCode)) {
	case "carrefour":
		return "crf_"
	case "fathalla":
		return "fat_"
	case "gomla":
		return "gom_"
	case "beet-elgomla", "beet_elgomla":
		return "bet_"
	case "spinneys":
		return "spi_"
	case "metro":
		return "met_"
	case "seoudi":
		return "seo_"
	case "kazyon":
		return "kaz_"
	default:
		return ""
	}
}

// ProcessUpload handles an uploaded CSV/Excel file stream for the given tenant and optional target retail chain.
func (p *Processor) ProcessUpload(ctx context.Context, tenantID, filename string, fileBytes []byte, targetChains ...string) (*IngestionResult, error) {
	return p.ProcessUploadWithDryRun(ctx, tenantID, filename, fileBytes, false, targetChains...)
}

// ProcessUploadWithDryRun handles an uploaded CSV/Excel file with optional staging dry-run (review mode before DB commit).
func (p *Processor) ProcessUploadWithDryRun(ctx context.Context, tenantID, filename string, fileBytes []byte, dryRun bool, targetChains ...string) (*IngestionResult, error) {
	if len(fileBytes) == 0 {
		return nil, fmt.Errorf("empty file uploaded")
	}
	var directSync *bqsink.Result
	// The durable write runs after the file is archived so its rows carry the archive id.
	var directSinkMode bqsink.SellOutMode

	targetChain := ""
	if len(targetChains) > 0 {
		targetChain = strings.TrimSpace(targetChains[0])
	}

	if err := formulaGuard(ctx, filename, fileBytes); err != nil {
		return nil, err
	}

	// Auto-detect Adeco Product Master & Price List workbook (كارتة الأصناف والأسعار)
	if gemini.IsProductMasterWorkbook(fileBytes) || strings.EqualFold(targetChain, "product-master") || strings.EqualFold(targetChain, "product_master") {
		return p.ProcessProductMaster(ctx, tenantID, filename, fileBytes, dryRun)
	}

	// Auto-detect Supplier Sell-In & Forecasting Plan workbook (plan 10 aswak.xlsx / Adco_Fathalla_Sell_In_Plan_2026_Clean.xlsx)
	if gemini.IsSellInPlanWorkbook(fileBytes) {
		return p.ProcessSellInPlan(ctx, tenantID, filename, fileBytes, dryRun, targetChain)
	}

	// 1. Call Gemini 3.8 Flash AI Agent for structured output normalization
	ctx = gemini.WithMappingPlanTenant(ctx, tenantID)
	payload, err := p.geminiAgent.AnalyzeAndNormalize(ctx, filename, fileBytes)
	if err != nil {
		return nil, fmt.Errorf("gemini agent analysis failed: %w", err)
	}

	discoveredChain := strings.ToLower(strings.TrimSpace(payload.RetailerDetected))
	if discoveredChain == "unknown" {
		discoveredChain = ""
	}

	effectiveChain := strings.ToLower(strings.TrimSpace(targetChain))
	if effectiveChain == "" {
		if discoveredChain != "" {
			effectiveChain = discoveredChain
		} else {
			effectiveChain = "fathalla"
		}
	}

	// Check if there is a genuine retail chain mismatch between what was selected and what was detected
	mismatch := false
	suggestedChain := ""
	suggestedChainName := ""
	lowerFile := strings.ToLower(filename)

	if discoveredChain != "" && targetChain != "" {
		if !strings.EqualFold(effectiveChain, discoveredChain) {
			mismatch = true
			suggestedChain = discoveredChain
			suggestedChainName = getChainDisplayName(suggestedChain)
		}
	} else if discoveredChain == "" && targetChain != "" {
		// File did not have strong chain markers; smoothly adopt targetChain without raising false alarms
		discoveredChain = effectiveChain
		mismatch = false
	}

	// Check for Gomla vs Fathalla collision in filename
	if !mismatch && strings.EqualFold(effectiveChain, "fathalla") && (strings.Contains(lowerFile, "gomla") || (strings.Contains(filename, "جملة") && !strings.Contains(filename, "فتح الله"))) {
		mismatch = true
		suggestedChain = "gomla"
		suggestedChainName = getChainDisplayName("gomla")
	}

	payload.RetailerDetected = effectiveChain

	if g, interactive := uploadGuards(ctx); interactive && targetChain == "" {
		_ = g
		return nil, chainRequiredError(discoveredChain)
	}

	requestedPeriodDate := gemini.GetRequestedPeriodDate(ctx)
	sheetMonths := sellOutSheetMonths(payload.NormalizedRecords)
	periodChoice, perr := sellOutPeriodChoice(ctx, requestedPeriodDate, sheetMonths)
	if perr != nil {
		return nil, perr
	}
	if requestedPeriodDate != "" && periodChoice != "sheet" {
		if len(payload.DetectedSheets) <= 1 || !payload.IsWideMatrixWorkbook || periodChoice == "form" {
			for i := range payload.NormalizedRecords {
				payload.NormalizedRecords[i].TransactionDate = requestedPeriodDate
			}
			for i := range payload.DetectedSheets {
				payload.DetectedSheets[i].PeriodDate = requestedPeriodDate
			}
			for i := range payload.MonthlyTrends {
				payload.MonthlyTrends[i].Date = requestedPeriodDate
			}
		} else if len(requestedPeriodDate) >= 4 {
			// Multi-sheet workbook: if user explicitly picked a specific Year-Month (not just Auto month),
			// or if sheets lacked a year, align single-date records or apply year prefix
			distinctDates := make(map[string]bool)
			for _, r := range payload.NormalizedRecords {
				distinctDates[r.TransactionDate] = true
			}
			if len(distinctDates) <= 1 {
				for i := range payload.NormalizedRecords {
					payload.NormalizedRecords[i].TransactionDate = requestedPeriodDate
				}
				for i := range payload.DetectedSheets {
					payload.DetectedSheets[i].PeriodDate = requestedPeriodDate
				}
				for i := range payload.MonthlyTrends {
					payload.MonthlyTrends[i].Date = requestedPeriodDate
				}
			}
		}
	}

	batchID := fmt.Sprintf("batch_%s_%s", time.Now().Format("20060102150405"), uuid.New().String()[:8])
	now := time.Now()

	var validFacts []domain.SellOutFact
	keepValidNormalized := dryRun || len(payload.NormalizedRecords) <= 120
	var validNormalizedRecords []domain.NormalizedRecord
	factIndexByID := make(map[string]int, len(payload.NormalizedRecords))
	var totalRevenue float64
	var totalQuantity int
	var latestDate string

	discoveredStoreMap := make(map[string]domain.Store)
	var orderedStoreIDs []string
	for _, branchName := range payload.DiscoveredBranches {
		st := gemini.BuildBranchStoreMetadata(payload.RetailerDetected, branchName)
		if _, exists := discoveredStoreMap[st.ID]; !exists {
			discoveredStoreMap[st.ID] = st
			orderedStoreIDs = append(orderedStoreIDs, st.ID)
		}
	}
	discoveredCatSet := make(map[string]bool)
	for _, cat := range payload.DiscoveredCategories {
		if strings.TrimSpace(cat) != "" {
			discoveredCatSet[strings.TrimSpace(cat)] = true
		}
	}

	rawStoreToMeta := make(map[string]domain.Store, 64)
	expectedPrefix := chainStorePrefix(payload.RetailerDetected)

	anomalies := newAnomalyTally(payload.AnomaliesDetected)
	compGroups := competitorBranchGroups(payload.NormalizedRecords)
	for idx, rec := range payload.NormalizedRecords {
		rowNum := idx + 1
		cleanedBarcode := domain.CleanBarcode(rec.Barcode)
		if cleanedBarcode == "" {
			cleanedBarcode = rec.Barcode
		}

		// Anomaly post-validation: flag and exclude anomalous rows from BigQuery persistence.
		// Wide-matrix reconciliation rows under غير موزع على فرع intentionally carry qty=0 with
		// non-zero (signed) NetRevenue so imported totals match الاجمالى — persist those only.
		// Do not loosen this gate for named/normal branches.
		isAnomaly := false
		unallocatedRecon := gemini.IsUnallocatedBranchName(rec.RawStoreName) &&
			rec.QuantitySold == 0 && rec.NetRevenue != 0
		if g := compGroups.of(rec); g != nil {
			// A branch-level competitor row is judged as its product-month: the legacy single row
			// held the sum of its branches, so a return in one branch must not drop that branch
			// while the product-month total is valid (the chain total has to stay exact).
			if math.Round(g.rev*100)/100 < 0 || g.qty <= 0 {
				anomalies.add(&payload.AnomaliesDetected, domain.IngestionAnomaly{
					RowNumber:   g.firstRow + 1,
					IssueType:   "negative_sales",
					Description: fmt.Sprintf("Negative or zero sales value detected in row %d (Qty: %d, Rev: %.2f)", g.firstRow+1, g.qty, g.rev),
				})
				isAnomaly = true
			}
		} else if (rec.NetRevenue < 0 || rec.QuantitySold <= 0) && !unallocatedRecon {
			anomalies.add(&payload.AnomaliesDetected, domain.IngestionAnomaly{
				RowNumber:   rowNum,
				IssueType:   "negative_sales",
				Description: fmt.Sprintf("Negative or zero sales value detected in row %d (Qty: %d, Rev: %.2f)", rowNum, rec.QuantitySold, rec.NetRevenue),
			})
			isAnomaly = true
		}
		if len(cleanedBarcode) < 6 && !payload.IsWideMatrixWorkbook {
			if !isAnomaly {
				anomalies.add(&payload.AnomaliesDetected, domain.IngestionAnomaly{
					RowNumber:   rowNum,
					IssueType:   "invalid_barcode",
					Description: fmt.Sprintf("Short or non-standard barcode '%s' in row %d", cleanedBarcode, rowNum),
				})
			}
			isAnomaly = true
		}

		if isAnomaly {
			continue
		}

		unitPrice := rec.UnitPrice
		if unitPrice <= 0 && rec.QuantitySold > 0 {
			unitPrice = rec.NetRevenue / float64(rec.QuantitySold)
		}
		recommendedPrice := rec.RecommendedPrice
		if recommendedPrice <= 0 {
			recommendedPrice = unitPrice
		}

		// Category comes from the sheet «المجموعة», normalized the same way for
		// own-brand and competitors. A blank cell is still blank here for own-brand
		// wide-matrix rows (the parser leaves it empty so Product Master can fill
		// it). Competitors already carry the shared placeholder.
		sheetCategoryBlank := strings.TrimSpace(rec.Category) == ""
		category := rec.Category
		if sheetCategoryBlank {
			if payload.IsWideMatrixWorkbook {
				category = gemini.BlankWideMatrixCategory
			} else {
				lowerName := strings.ToLower(rec.SKUName)
				if strings.Contains(lowerName, "oil") || strings.Contains(rec.SKUName, "زيت") {
					category = "زيوت طعام"
				} else if strings.Contains(lowerName, "tomato") || strings.Contains(rec.SKUName, "طماطم") || strings.Contains(rec.SKUName, "صلصة") {
					category = "صلصة ومعلبات"
				} else if strings.Contains(lowerName, "bean") || strings.Contains(rec.SKUName, "فول") || strings.Contains(rec.SKUName, "بقوليات") {
					category = "بقوليات ومعلبات"
				} else {
					category = "منتجات تجزئة"
				}
			}
		} else if len(payload.NormalizedRecords) < 1000 {
			category = domain.NormalizeProductCategory(category)
		}
		if rec.IsOwnBrand || strings.TrimSpace(rec.Supplier) == "" {
			discoveredCatSet[category] = true
		}

		cleanRec := rec
		cleanRec.Barcode = cleanedBarcode
		cleanRec.Category = category
		cleanRec.UnitPrice = unitPrice
		cleanRec.RecommendedPrice = recommendedPrice

		if rec.RawStoreName != "" {
			st, cached := rawStoreToMeta[rec.RawStoreName]
			if !cached {
				st = gemini.BuildBranchStoreMetadata(payload.RetailerDetected, rec.RawStoreName)
				// The parser's id is kept only when it carries this chain's prefix. Custom chains have
				// no fixed prefix: use the one BuildBranchStoreMetadata gives them (qa_test -> qat_).
				want := expectedPrefix
				if want == "" {
					if i := strings.Index(st.ID, "_"); i > 0 {
						want = st.ID[:i+1]
					}
				}
				if rec.ResolvedStoreID != "" && (want == "" || strings.HasPrefix(rec.ResolvedStoreID, want)) {
					st.ID = rec.ResolvedStoreID
				}
				rawStoreToMeta[rec.RawStoreName] = st
			}
			rec.ResolvedStoreID = st.ID
			cleanRec.ResolvedStoreID = st.ID
			if _, exists := discoveredStoreMap[st.ID]; !exists {
				discoveredStoreMap[st.ID] = st
				orderedStoreIDs = append(orderedStoreIDs, st.ID)
			}
		}

		if rec.TransactionDate > latestDate {
			latestDate = rec.TransactionDate
		}

		// Deterministic natural key for BigQuery zero-tolerance deduplication
		supplierKey := strings.TrimSpace(rec.Supplier)
		deterministicID := fmt.Sprintf("fact_%s_%s_%s_%s_%s_%s", tenantID, payload.RetailerDetected, rec.ResolvedStoreID, supplierKey, cleanedBarcode, rec.TransactionDate)

		fact := domain.SellOutFact{
			RecordID:         deterministicID,
			TenantID:         tenantID,
			RetailerChain:    payload.RetailerDetected,
			StoreID:          rec.ResolvedStoreID,
			StoreName:        rec.RawStoreName,
			ItemCode:         rec.ItemCode,
			Barcode:          cleanedBarcode,
			SKUName:          rec.SKUName,
			Category:         category,
			Supplier:         rec.Supplier,
			IsOwnBrand:       rec.IsOwnBrand,
			CompetitorScope:  competitorScopeOf(rec),
			QuantitySold:     rec.QuantitySold,
			NetRevenue:       rec.NetRevenue,
			UnitPrice:        unitPrice,
			RecommendedPrice: recommendedPrice,
			TransactionDate:  rec.TransactionDate,
			IngestionBatchID: batchID,
			IngestedAt:       now,
			SourceFilename:   filename,
		}

		if p.bqRepo != nil && (rec.IsOwnBrand || strings.TrimSpace(rec.Supplier) == "") {
			att := p.bqRepo.AttributeProductMaster(tenantID, rec.ItemCode, cleanedBarcode, rec.SKUName)
			switch {
			case att.Applied && att.Fuzzy:
				fact.ItemMatchStatus = "suggested"
			case att.Suggested != nil:
				fact.ItemMatchStatus = "suggested"
				fact.SuggestedItemCode, fact.SuggestedItemName = att.Suggested.ItemCode, att.Suggested.OfficialName
			}
			if pm, ok := att.Item, att.Applied; ok {
				fact.ItemCode = pm.ItemCode
				cleanRec.ItemCode = pm.ItemCode
				if pm.Barcode != "" && cleanedBarcode == "" {
					fact.Barcode = pm.Barcode
					cleanRec.Barcode = pm.Barcode
				}
				if pm.OfficialName != "" {
					if fact.SKUName != "" && fact.SKUName != pm.OfficialName {
						fact.RetailerRawSKUName = fact.SKUName
					}
					fact.SKUName = pm.OfficialName
					cleanRec.SKUName = pm.OfficialName
				}
				// Sheet category wins. Product Master fills a blank «المجموعة» only.
				if sheetCategoryBlank {
					if cat := sheetOrProductMasterCategory("", pm.Category); cat != "" {
						fact.Category = cat
						cleanRec.Category = cat
						discoveredCatSet[cat] = true
					}
				}
				if pm.UnitsPerCarton > 0 {
					fact.UnitsPerCarton = pm.UnitsPerCarton
					if fact.QuantitySold > 0 {
						fact.CartonsSold = math.Round((float64(fact.QuantitySold)/float64(pm.UnitsPerCarton))*100) / 100
					}
				}
				if pm.ItemType != "" {
					fact.ItemType = pm.ItemType
				}
				if pm.CartonPriceInclVAT > 0 {
					fact.CartonPriceInclVAT = math.Round(pm.CartonPriceInclVAT*1000) / 1000
				}
				if pm.NetCartonInvoiceCost > 0 {
					fact.NetCartonInvoiceCost = math.Round(pm.NetCartonInvoiceCost*1000) / 1000
				}
				if pm.InvoiceDiscountPct > 0 {
					fact.InvoiceDiscountPct = math.Round(pm.InvoiceDiscountPct*10000) / 10000
				}
				p.applySellOutChainCost(tenantID, &fact, pm)
				if pm.UnitPriceInclVAT > 0 {
					fact.RecommendedPrice = math.Round(pm.UnitPriceInclVAT*1000) / 1000
					cleanRec.RecommendedPrice = fact.RecommendedPrice
					rrpExcl := pm.UnitPriceExclVAT
					if rrpExcl <= 0 {
						rrpExcl = domain.RecommendedPriceExclVAT(fact.RecommendedPrice, pm.VATRate)
					}
					if fact.UnitPrice > 0 && rrpExcl > 0 {
						fact.PriceDeltaPct = math.Round((((fact.UnitPrice-rrpExcl)/rrpExcl)*100)*100) / 100
					}
				}
			}
		}

		if existingIdx, exists := factIndexByID[deterministicID]; exists {
			prev := validFacts[existingIdx]
			if !payload.IsWideMatrixWorkbook {
				// Within the same tabular upload file, aggregate multiple lines for the same store+SKU+date
				fact.QuantitySold = prev.QuantitySold + rec.QuantitySold
				fact.NetRevenue = math.Round((prev.NetRevenue+rec.NetRevenue)*100) / 100
				if fact.QuantitySold > 0 {
					fact.UnitPrice = math.Round((fact.NetRevenue/float64(fact.QuantitySold))*100) / 100
				}
				if keepValidNormalized {
					cleanRec.QuantitySold = fact.QuantitySold
					cleanRec.NetRevenue = fact.NetRevenue
					cleanRec.UnitPrice = fact.UnitPrice
				}
			}
			validFacts[existingIdx] = fact
			if keepValidNormalized {
				validNormalizedRecords[existingIdx] = cleanRec
			}
		} else {
			factIndexByID[deterministicID] = len(validFacts)
			validFacts = append(validFacts, fact)
			if keepValidNormalized {
				validNormalizedRecords = append(validNormalizedRecords, cleanRec)
			}
		}
		if !payload.IsWideMatrixWorkbook {
			totalRevenue += rec.NetRevenue
			totalQuantity += rec.QuantitySold
		}
	}
	factIndexByID = nil
	if !dryRun {
		// Release the full parsed NormalizedRecords slice before ReplaceTenantFacts / archiving.
		payload.NormalizedRecords = nil
	}

	// Build discovered branches and categories lists
	var discoveredStores []domain.Store
	for _, stID := range orderedStoreIDs {
		discoveredStores = append(discoveredStores, discoveredStoreMap[stID])
	}
	discoveredCategories := payload.DiscoveredCategories
	if len(discoveredCategories) == 0 {
		for cat := range discoveredCatSet {
			discoveredCategories = append(discoveredCategories, cat)
		}
	}

	// Enrich OOS alerts with Product Master identity
	if p.bqRepo != nil {
		for i := range payload.ComputedOOSAlerts {
			a := &payload.ComputedOOSAlerts[i]
			pm, ok := p.bqRepo.LookupProductMaster(tenantID, a.ItemCode, a.Barcode, a.SKUName)
			if ok {
				a.ItemCode = pm.ItemCode
				if pm.Barcode != "" && a.Barcode == "" {
					a.Barcode = pm.Barcode
				}
				if pm.OfficialName != "" {
					a.SKUName = pm.OfficialName
				}
				if pm.UnitsPerCarton > 0 {
					a.UnitsPerCarton = pm.UnitsPerCarton
				}
				if pm.ItemType != "" {
					a.ItemType = pm.ItemType
				}
				if strings.TrimSpace(a.Category) == "" {
					if cat := sheetOrProductMasterCategory("", pm.Category); cat != "" {
						a.Category = cat
					}
				}
			}
			if strings.TrimSpace(a.Category) == "" && payload.IsWideMatrixWorkbook {
				a.Category = gemini.BlankWideMatrixCategory
			}
		}
		for i := range payload.ComputedPricingItems {
			item := &payload.ComputedPricingItems[i]
			if strings.TrimSpace(item.Category) != "" {
				continue
			}
			if att := p.bqRepo.AttributeProductMaster(tenantID, item.ItemCode, item.Barcode, item.SKUName); att.Applied {
				pm := att.Item
				if cat := sheetOrProductMasterCategory("", pm.Category); cat != "" {
					item.Category = cat
					continue
				}
			}
			if payload.IsWideMatrixWorkbook {
				item.Category = gemini.BlankWideMatrixCategory
			}
		}
	}

	anomalyTotal := len(payload.AnomaliesDetected)

	// Auto-create / upsert discovered branches in Firestore
	autoCreatedCount := len(discoveredStores)
	// P1: AI/cache/mock/flagged durable writes require explicit human approval (staged commit).
	// Archive replay is already-approved historical data and skips the gate.
	if !dryRun && !gemini.IsReplay(ctx) {
		valStatus := payload.Validation
		if err := enforceDurableWriteApproval(payload.MappingSource, valStatus, anomalyTotal, mismatch, false); err != nil {
			return nil, err
		}
	}
	if !dryRun && len(discoveredStores) > 0 {
		cnt, err := p.fsRepo.UpsertStoresByTenant(ctx, tenantID, discoveredStores, payload.IsWideMatrixWorkbook)
		if err == nil && cnt > 0 {
			autoCreatedCount = cnt
		}
	}

	var wbMeta bigquery.TenantWorkbookAnalytics
	// Calculate tenant market share & latest period totals for wide-matrix and multi-supplier workbooks
	var tenantMarketSharePct float64
	competitorsDetected := 0
	if payload.IsWideMatrixWorkbook {
		for _, ss := range payload.SupplierShares {
			if ss.IsTenant {
				totalRevenue = ss.TotalRevenue
				totalQuantity = ss.TotalUnits
				tenantMarketSharePct = ss.MarketShare
			} else {
				competitorsDetected++
			}
		}
		if totalRevenue == 0 {
			for _, f := range validFacts {
				if f.IsOwnBrand || f.Supplier == "" {
					totalRevenue += f.NetRevenue
					totalQuantity += f.QuantitySold
				}
			}
		}

		var lostRev float64
		for _, a := range payload.ComputedOOSAlerts {
			lostRev += a.EstimatedLostDailyCost * float64(a.ConsecutiveDaysOOS)
		}
		alertPairs, trackedPairs := oosPairs(validFacts, payload.ComputedOOSAlerts, latestDate)
		var oosMonths []string
		if trackedPairs > 0 && len(latestDate) >= 7 {
			oosMonths = []string{latestDate[:7]}
		}

		wbMeta = bigquery.TenantWorkbookAnalytics{
			SupplierShares:       payload.SupplierShares,
			CategoryMarketTotals: payload.CategoryMarketTotals,
			MonthlyTrends:        payload.MonthlyTrends,
			PricingItems:         payload.ComputedPricingItems,
			OOSIncidents:         len(payload.ComputedOOSAlerts),
			EstimatedLostRevenue: lostRev,
			OOSRatePct:           bigquery.OOSRatePct(alertPairs, trackedPairs),
			OOSAlertPairs:        alertPairs,
			OOSTrackedPairs:      trackedPairs,
			OOSMonths:            oosMonths,
			RevenueMoMPct:        payload.RevenueMoMPct,
			RevenueYoYPct:        payload.RevenueYoYPct,
			UnitsMoMPct:          payload.UnitsMoMPct,
			UnitsYoYPct:          payload.UnitsYoYPct,
		}
		if !dryRun {
			// Snapshot latest stored period before merge so a historical upload cannot
			// overwrite OOS alerts derived from a newer period already on the tenant/chain.
			storedOOSPeriod := p.latestStoredSellOutPeriod(ctx, tenantID, payload.RetailerDetected)
			uploadOOSPeriod := maxPeriodYM(validFacts, payload.RetailerDetected)
			// Replace tenant facts, workbook analytics, and (when period allows) OOS alerts
			if err := p.bqRepo.ReplaceTenantFacts(ctx, tenantID, validFacts); err != nil {
				return nil, fmt.Errorf("failed to replace tenant facts in bigquery: %w", err)
			}
			directSinkMode = bqsink.ModeReplacePeriods
			if err := p.bqRepo.SetTenantWorkbookAnalytics(ctx, tenantID, wbMeta); err != nil {
				return nil, fmt.Errorf("failed to store workbook analytics in bigquery: %w", err)
			}
			if shouldReplaceOOSAlerts(uploadOOSPeriod, storedOOSPeriod) {
				if err := p.fsRepo.ReplaceOOSAlerts(ctx, tenantID, payload.ComputedOOSAlerts); err != nil {
					return nil, fmt.Errorf("failed to update OOS alerts in firestore: %w", err)
				}
			}
		}
	} else {
		for _, ss := range payload.SupplierShares {
			if ss.IsTenant {
				totalRevenue = ss.TotalRevenue
				totalQuantity = ss.TotalUnits
				tenantMarketSharePct = ss.MarketShare
			} else {
				competitorsDetected++
			}
		}
		for i := range payload.ComputedPricingItems {
			payload.ComputedPricingItems[i].RetailerChain = payload.RetailerDetected
		}
		wbMeta = bigquery.TenantWorkbookAnalytics{
			SupplierShares:       payload.SupplierShares,
			CategoryMarketTotals: payload.CategoryMarketTotals,
			MonthlyTrends:        payload.MonthlyTrends,
			PricingItems:         payload.ComputedPricingItems,
		}
		if !dryRun {
			// 2. Stream to BigQuery OLAP
			if err := p.bqRepo.InsertSellOutFacts(ctx, validFacts); err != nil {
				return nil, fmt.Errorf("failed to stream facts to bigquery: %w", err)
			}
			directSinkMode = bqsink.ModeUpsertRecords
			if len(wbMeta.PricingItems) > 0 || len(wbMeta.SupplierShares) > 0 {
				_ = p.bqRepo.SetTenantWorkbookAnalytics(ctx, tenantID, wbMeta)
			}
		}
	}

	reportedValidRows := len(validFacts)
	if payload.RawValidRowsCount > reportedValidRows {
		reportedValidRows = payload.RawValidRowsCount
	}
	totalRows := reportedValidRows + anomalyTotal
	if !dryRun {
		// 3. Record batch metadata in Firestore
		batch := domain.IngestionBatch{
			BatchID:          batchID,
			TenantID:         tenantID,
			Filename:         filename,
			RetailerDetected: payload.RetailerDetected,
			TotalRows:        totalRows,
			ValidRows:        reportedValidRows,
			AnomalyRows:      anomalyTotal,
			TotalRevenue:     totalRevenue,
			TotalQuantity:    totalQuantity,
			ConfidenceScore:  payload.ConfidenceScore,
			Status:           "completed",
			ProcessedAt:      now,
		}

		if err := p.fsRepo.SaveIngestionBatch(ctx, &batch); err != nil {
			return nil, fmt.Errorf("failed to save ingestion batch metadata: %w", err)
		}

		userID := "system-ingestion"
		userEmail := "ingestion@tashil.io"
		userRole := string(domain.RoleVendorAdmin)
		if claims, ok := middleware.GetUserClaims(ctx); ok && claims != nil {
			if claims.UserID != "" {
				userID = claims.UserID
			}
			if claims.Email != "" {
				userEmail = claims.Email
			}
			if claims.Role != "" {
				userRole = string(claims.Role)
			}
		}

		normSlug := strings.TrimPrefix(strings.TrimPrefix(strings.ToLower(strings.TrimSpace(tenantID)), "tenant-"), "tenant_")
		auditTenant := tenantID
		if normSlug != "" && normSlug != "system" {
			auditTenant = "tenant-" + normSlug
		}
		_ = p.fsRepo.SaveAuditLog(ctx, &domain.AuditLogEntry{
			LogID:     fmt.Sprintf("audit_%s", batchID),
			TenantID:  auditTenant,
			UserID:    userID,
			UserEmail: userEmail,
			UserRole:  userRole,
			Action:    "INGEST_UPLOAD",
			Resource:  filename,
			Details:   fmt.Sprintf("رفع وتوحيد ملف مبيعات %s (%s — %d سجل صالح، %d فرع، %d فئة)", filename, payload.RetailerDetected, reportedValidRows, len(discoveredStores), len(discoveredCategories)),
			IPAddress: "127.0.0.1",
			Status:    "SUCCESS",
			CreatedAt: now,
		})
	}

	// Keep HTTP response sample records compact for large workbooks
	sampleRecords := validNormalizedRecords
	if !keepValidNormalized {
		sampleRecords = sampleRecordsFromFacts(validFacts, latestDate, 120)
	} else if len(sampleRecords) > 120 {
		var ownSample []domain.NormalizedRecord
		for _, r := range validNormalizedRecords {
			if (r.IsOwnBrand || r.Supplier == "") && r.TransactionDate == latestDate {
				ownSample = append(ownSample, r)
				if len(ownSample) >= 120 {
					break
				}
			}
		}
		if len(ownSample) > 0 {
			sampleRecords = ownSample
		} else {
			sampleRecords = validNormalizedRecords[:120]
		}
	}

	// Omit full NormalizedRecords array inside Payload in HTTP response if huge
	respPayload := *payload
	listedAnomalies := payload.AnomaliesDetected
	if len(listedAnomalies) > domain.MaxListedAnomalies {
		listedAnomalies = listedAnomalies[:domain.MaxListedAnomalies]
	}
	respPayload.AnomaliesDetected = listedAnomalies
	respPayload.AnomaliesTotal = anomalyTotal
	// Non-dry-run uploads released payload.NormalizedRecords above, so always fall back to the
	// valid-record sample there (otherwise small commits would return a nil Payload.NormalizedRecords).
	if !dryRun || !keepValidNormalized || len(respPayload.NormalizedRecords) > 120 {
		respPayload.NormalizedRecords = sampleRecords
	}

	distinctMonths := make(map[string]bool)
	for _, ds := range payload.DetectedSheets {
		if len(ds.PeriodDate) >= 7 {
			distinctMonths[ds.PeriodDate[:7]] = true
		}
	}
	for _, f := range validFacts {
		if len(f.TransactionDate) >= 7 {
			distinctMonths[f.TransactionDate[:7]] = true
		}
	}
	archYear, archMonth := inferArchiveYearAndMonth(filename, requestedPeriodDate, latestDate, distinctMonths)
	// A dry-run is a preview: it never adds an archive entry. The file is archived on commit.
	var archivedEntry *ArchivedFile
	if !dryRun {
		archivedEntry = p.SaveArchivedFile(
			tenantID,
			batchID,
			filename,
			fileBytes,
			payload.RetailerDetected,
			archYear,
			archMonth,
			reportedValidRows,
			len(discoveredStores),
			totalRevenue,
			0,
			0,
			float64(totalQuantity),
		)
	}
	archiveID := ""
	if archivedEntry != nil {
		archiveID = archivedEntry.ID
	}

	if directSinkMode != "" {
		sinkMeta := bqsink.Meta{TenantID: tenantID, BatchID: batchID, SourceFile: filename}
		if archivedEntry != nil {
			sinkMeta.ArchiveID = archivedEntry.ID
		}
		directSync = p.sinkSellOut(ctx, sinkMeta, validFacts, directSinkMode)
	}

	res := &IngestionResult{
		BatchID:                batchID,
		ArchiveID:              archiveID,
		ArchivedFile:           archivedEntry,
		Filename:               filename,
		RetailerDetected:       payload.RetailerDetected,
		TotalRows:              totalRows,
		ValidRows:              reportedValidRows,
		AnomalyRows:            anomalyTotal,
		TotalRevenue:           totalRevenue,
		TotalQuantity:          totalQuantity,
		ConfidenceScore:        payload.ConfidenceScore,
		AutoCreatedStoresCount: autoCreatedCount,
		DiscoveredBranches:     discoveredStores,
		DiscoveredCategories:   discoveredCategories,
		CompetitorsDetected:    competitorsDetected,
		TenantMarketSharePct:   tenantMarketSharePct,
		SheetsProcessed:        payload.SheetsProcessed,
		DetectedSheets:         payload.DetectedSheets,
		SheetsDetectedCount:    len(payload.DetectedSheets),
		ColumnMapping:          payload.ColumnMapping,
		Anomalies:              listedAnomalies,
		SampleRecords:          sampleRecords,
		Payload:                &respPayload,
		IsStaged:               dryRun,
		IsCommitted:            !dryRun,
		DiscoveredRetailer:     discoveredChain,
		TargetRetailer:         effectiveChain,
		ChainMismatchDetected:  mismatch,
		SuggestedChain:         suggestedChain,
		SuggestedChainName:     suggestedChainName,
		AiModelUsed:            payload.AiModelUsed,
		AiTierUsed:             payload.AiTierUsed,
		Tier2Escalated:         payload.Tier2Escalated,
		MappingSource:          payload.MappingSource,
		MappingConfidence:      payload.MappingConfidence,
		Validation:             payload.Validation,
		BigQuerySync:           directSync,
	}
	attachGuardrails(res, payload.Validation)

	if dryRun && isPreviewOnly(ctx) {
		res.PreviewFacts = validFacts
		res.CompetitorLinesMerged = payload.CompetitorLinesMerged
		return res, nil
	}
	if dryRun {
		p.stagedMu.Lock()
		p.staged[batchID] = &StagedUpload{
			BatchID:                batchID,
			TenantID:               tenantID,
			Filename:               filename,
			TargetChain:            effectiveChain,
			DiscoveredChain:        discoveredChain,
			ValidFacts:             validFacts,
			ValidNormalizedRecords: validNormalizedRecords,
			WBMeta:                 wbMeta,
			DiscoveredStores:       discoveredStores,
			DiscoveredStoreMap:     discoveredStoreMap,
			OOSAlerts:              payload.ComputedOOSAlerts,
			Result:                 res,
			SheetMonths:            sheetMonths,
			IsWideMatrix:           payload.IsWideMatrixWorkbook,
			CreatedAt:              now,
			PeriodChoice:           periodChoice,
			ArchivePending:         true,
			FileBytes:              fileBytes,
			ArchYear:               archYear,
			ArchMonth:              archMonth,
			ArchRows:               reportedValidRows,
			ArchStores:             len(discoveredStores),
			ArchRevenue:            totalRevenue,
			ArchUnits:              float64(totalQuantity),
		}
		p.stagedMu.Unlock()
		_, interactive := uploadGuards(ctx)
		p.persistStaged(ctx, stagedDiskMeta{
			BatchID:         batchID,
			TenantID:        tenantID,
			Filename:        filename,
			TargetChain:     effectiveChain,
			RequestedPeriod: requestedPeriodDate,
			PeriodChoice:    periodChoice,
			Interactive:     interactive,
			ValidRows:       reportedValidRows,
			TotalRevenue:    totalRevenue,
			CreatedAt:       now,
		}, fileBytes)
	} else {
		p.notifyCommitted(tenantID)
	}

	return res, nil
}

// CommitStagedUpload executes final persistence of a reviewed staged upload into BigQuery and Firestore.
func (p *Processor) CommitStagedUpload(ctx context.Context, tenantID, batchID, targetChainOverride string) (*IngestionResult, error) {
	p.stagedMu.Lock()
	staged, ok := p.staged[batchID]
	if ok && staged != nil && normalizeArchiveTenantID(staged.TenantID) != normalizeArchiveTenantID(tenantID) {
		p.stagedMu.Unlock()
		return nil, &StagedUploadError{Status: 404, Message: "المعاينة دي مش تبع الحساب ده. مفيش حاجة اتحفظت."}
	}
	fromMemory := ok && staged != nil
	// Claim exclusively while keeping a local reference so a failed write can restore the preview.
	if fromMemory {
		delete(p.staged, batchID)
	}
	p.stagedMu.Unlock()
	commitOK := false
	defer func() {
		if commitOK || !fromMemory || staged == nil {
			return
		}
		p.stagedMu.Lock()
		if _, exists := p.staged[batchID]; !exists {
			p.staged[batchID] = staged
		}
		p.stagedMu.Unlock()
	}()
	if !fromMemory {
		// Another instance ran the dry-run: rebuild it from the archive mount (or 410 / 409).
		var err error
		if staged, err = p.restageFromDisk(ctx, tenantID, batchID); err != nil {
			return nil, err
		}
	}
	// Commit with the period choice the user made at the dry-run when the request carries none.
	if g, interactive := uploadGuards(ctx); interactive && g.PeriodChoice == "" && staged.PeriodChoice != "" {
		g.PeriodChoice = staged.PeriodChoice
		ctx = WithUploadGuards(ctx, g)
	}

	chainToUse := strings.ToLower(strings.TrimSpace(staged.TargetChain))
	if staged.IsProductMaster && chainToUse == "" {
		chainToUse = "product-master"
	}
	overrideNorm := strings.ToLower(strings.TrimSpace(targetChainOverride))
	if !staged.IsProductMaster && overrideNorm != "" && !strings.EqualFold(overrideNorm, chainToUse) {
		chainToUse = overrideNorm
		overrideStoreCache := make(map[string]domain.Store, 64)
		for i := range staged.ValidFacts {
			staged.ValidFacts[i].RetailerChain = chainToUse
			st, cached := overrideStoreCache[staged.ValidFacts[i].StoreName]
			if !cached {
				st = gemini.BuildBranchStoreMetadata(chainToUse, staged.ValidFacts[i].StoreName)
				overrideStoreCache[staged.ValidFacts[i].StoreName] = st
			}
			staged.ValidFacts[i].StoreID = st.ID
			staged.ValidFacts[i].StoreName = st.BranchName
			supplierKey := strings.TrimSpace(staged.ValidFacts[i].Supplier)
			staged.ValidFacts[i].RecordID = fmt.Sprintf("fact_%s_%s_%s_%s_%s_%s", tenantID, chainToUse, st.ID, supplierKey, staged.ValidFacts[i].Barcode, staged.ValidFacts[i].TransactionDate)
			// The cost was staged with the detected chain's terms.
			if f := &staged.ValidFacts[i]; p.bqRepo != nil && f.FactoryUnitCost > 0 {
				if att := p.bqRepo.AttributeProductMaster(tenantID, f.ItemCode, f.Barcode, f.SKUName); att.Applied {
					p.applySellOutChainCost(tenantID, f, att.Item)
				}
			}
		}
		for i := range staged.DiscoveredStores {
			staged.DiscoveredStores[i] = gemini.BuildBranchStoreMetadata(chainToUse, staged.DiscoveredStores[i].BranchName)
		}
		for i := range staged.WBMeta.PricingItems {
			staged.WBMeta.PricingItems[i].RetailerChain = chainToUse
		}
		for i := range staged.OOSAlerts {
			staged.OOSAlerts[i].RetailerChain = chainToUse
			st := gemini.BuildBranchStoreMetadata(chainToUse, staged.OOSAlerts[i].StoreName)
			staged.OOSAlerts[i].StoreID = st.ID
			staged.OOSAlerts[i].StoreName = st.BranchName
		}
	}

	requestedPeriodDate := gemini.GetRequestedPeriodDate(ctx)
	var commitYear, commitMonth string
	if len(requestedPeriodDate) >= 7 {
		commitYear = requestedPeriodDate[:4]
		commitMonth = requestedPeriodDate[5:7]
	}
	var updatedArchived *ArchivedFile
	if !staged.ArchivePending {
		updatedArchived = p.UpdateArchivedFileByBatch(batchID, chainToUse, commitYear, commitMonth)
	}

	commitChoice, cerr := sellOutPeriodChoice(ctx, requestedPeriodDate, staged.SheetMonths)
	if cerr != nil && !staged.IsSellInPlan && !staged.IsProductMaster {
		return nil, cerr
	}
	if commitChoice == "" && staged.PeriodChoice != "" && !staged.IsSellInPlan && !staged.IsProductMaster {
		commitChoice = staged.PeriodChoice
	}
	if staged.ArchivePending {
		// Archive only now, with the months the period choice implies: "sheet" -> the file's own
		// months (e.g. "08-09"), "form" -> the form month, otherwise what the dry-run inferred.
		archYear, archMonth := staged.ArchYear, staged.ArchMonth
		switch {
		case commitChoice == "sheet" && len(staged.SheetMonths) > 0:
			archYear, archMonth = sheetMonthsArchivePeriod(staged.SheetMonths)
		case commitYear != "" && commitMonth != "":
			archYear, archMonth = commitYear, commitMonth
		}
		updatedArchived = p.SaveArchivedFile(tenantID, batchID, staged.Filename, staged.FileBytes, chainToUse,
			archYear, archMonth, staged.ArchRows, len(staged.DiscoveredStores), staged.ArchRevenue, 0, 0, staged.ArchUnits)
	}
	if requestedPeriodDate != "" && commitChoice != "sheet" && (staged.Result == nil || len(staged.Result.DetectedSheets) <= 1 || commitChoice == "form") {
		for i := range staged.ValidFacts {
			staged.ValidFacts[i].TransactionDate = requestedPeriodDate
			supplierKey := strings.TrimSpace(staged.ValidFacts[i].Supplier)
			staged.ValidFacts[i].RecordID = fmt.Sprintf("fact_%s_%s_%s_%s_%s_%s", tenantID, staged.ValidFacts[i].RetailerChain, staged.ValidFacts[i].StoreID, supplierKey, staged.ValidFacts[i].Barcode, requestedPeriodDate)
		}
		for i := range staged.WBMeta.MonthlyTrends {
			staged.WBMeta.MonthlyTrends[i].Date = requestedPeriodDate
		}
		if staged.Result != nil {
			for i := range staged.Result.DetectedSheets {
				staged.Result.DetectedSheets[i].PeriodDate = requestedPeriodDate
			}
			for i := range staged.Result.SampleRecords {
				staged.Result.SampleRecords[i].TransactionDate = requestedPeriodDate
			}
		}
	}

	// Persist stores to Firestore
	if len(staged.DiscoveredStores) > 0 {
		_, _ = p.fsRepo.UpsertStoresByTenant(ctx, tenantID, staged.DiscoveredStores, staged.IsWideMatrix)
	}

	// Persist facts and analytics to BigQuery
	sinkMeta := bqsink.Meta{TenantID: tenantID, BatchID: batchID, SourceFile: staged.Filename}
	if updatedArchived != nil {
		sinkMeta.ArchiveID = updatedArchived.ID
	}
	var commitSync *bqsink.Result
	// markPrimaryCommitted flips commitOK and clears _staged disk immediately after the
	// main durable write so a later secondary failure cannot restore a preview that would
	// double-write on retry.
	markPrimaryCommitted := func() {
		commitOK = true
		p.removeStaged(tenantID, batchID)
	}
	if staged.IsProductMaster {
		if _, err := p.bqRepo.SetProductMaster(ctx, tenantID, staged.ProductMasterSummary); err != nil {
			return nil, fmt.Errorf("failed to persist product master items: %w", err)
		}
		markPrimaryCommitted()
		commitSync = p.sinkProductMaster(ctx, sinkMeta, staged.ProductMasterSummary)
	} else if staged.IsSellInPlan {
		if err := p.bqRepo.SetSellInRecords(ctx, tenantID, staged.Filename, staged.SellInRecords); err != nil {
			return nil, fmt.Errorf("failed to persist sell-in records: %w", err)
		}
		markPrimaryCommitted()
		commitSync = p.sinkSellIn(ctx, sinkMeta, staged.SellInRecords)
	} else if staged.IsWideMatrix {
		// Snapshot latest stored period before merge so a historical upload cannot
		// overwrite OOS alerts derived from a newer period already on the tenant/chain.
		storedOOSPeriod := p.latestStoredSellOutPeriod(ctx, tenantID, chainToUse)
		uploadOOSPeriod := maxPeriodYM(staged.ValidFacts, chainToUse)
		if err := p.bqRepo.ReplaceTenantFacts(ctx, tenantID, staged.ValidFacts); err != nil {
			return nil, fmt.Errorf("failed to replace tenant facts in bigquery: %w", err)
		}
		markPrimaryCommitted()
		commitSync = p.sinkSellOut(ctx, sinkMeta, staged.ValidFacts, bqsink.ModeReplacePeriods)
		if err := p.bqRepo.SetTenantWorkbookAnalytics(ctx, tenantID, staged.WBMeta); err != nil {
			return nil, fmt.Errorf("failed to store workbook analytics in bigquery: %w", err)
		}
		if shouldReplaceOOSAlerts(uploadOOSPeriod, storedOOSPeriod) {
			if err := p.fsRepo.ReplaceOOSAlerts(ctx, tenantID, staged.OOSAlerts); err != nil {
				return nil, fmt.Errorf("failed to update OOS alerts in firestore: %w", err)
			}
		}
	} else {
		if err := p.bqRepo.InsertSellOutFacts(ctx, staged.ValidFacts); err != nil {
			return nil, fmt.Errorf("failed to stream facts to bigquery: %w", err)
		}
		markPrimaryCommitted()
		commitSync = p.sinkSellOut(ctx, sinkMeta, staged.ValidFacts, bqsink.ModeUpsertRecords)
		if len(staged.WBMeta.PricingItems) > 0 || len(staged.WBMeta.SupplierShares) > 0 {
			_ = p.bqRepo.SetTenantWorkbookAnalytics(ctx, tenantID, staged.WBMeta)
		}
	}

	// Save batch record
	batch := domain.IngestionBatch{
		BatchID:          batchID,
		TenantID:         tenantID,
		Filename:         staged.Filename,
		RetailerDetected: chainToUse,
		TotalRows:        staged.Result.TotalRows,
		ValidRows:        staged.Result.ValidRows,
		AnomalyRows:      staged.Result.AnomalyRows,
		TotalRevenue:     staged.Result.TotalRevenue,
		TotalQuantity:    staged.Result.TotalQuantity,
		ConfidenceScore:  staged.Result.ConfidenceScore,
		Status:           "completed",
		ProcessedAt:      time.Now(),
	}
	_ = p.fsRepo.SaveIngestionBatch(ctx, &batch)

	// Save Audit Log
	normSlug := strings.TrimPrefix(strings.TrimPrefix(strings.ToLower(strings.TrimSpace(tenantID)), "tenant-"), "tenant_")
	auditTenant := tenantID
	if normSlug != "" && normSlug != "system" {
		auditTenant = "tenant-" + normSlug
	}
	_ = p.fsRepo.SaveAuditLog(ctx, &domain.AuditLogEntry{
		LogID:     fmt.Sprintf("audit_commit_%s", batchID),
		TenantID:  auditTenant,
		UserID:    "user-commit",
		UserEmail: "admin@tashil.io",
		UserRole:  string(domain.RoleVendorAdmin),
		Action:    "INGEST_COMMIT",
		Resource:  staged.Filename,
		Details:   fmt.Sprintf("حفظ واعتماد ملف %s لسلسلة %s (%d سجل صالح)", staged.Filename, chainToUse, staged.Result.ValidRows),
		IPAddress: "127.0.0.1",
		Status:    "SUCCESS",
		CreatedAt: time.Now(),
	})

	staged.Result.IsStaged = false
	staged.Result.IsCommitted = true
	staged.Result.BigQuerySync = commitSync
	staged.Result.RetailerDetected = chainToUse
	staged.Result.TargetRetailer = chainToUse
	staged.Result.DiscoveredBranches = staged.DiscoveredStores
	staged.Result.ChainMismatchDetected = false
	staged.Result.SuggestedChain = ""
	staged.Result.SuggestedChainName = ""
	if updatedArchived != nil {
		staged.Result.ArchivedFile = updatedArchived
		staged.Result.ArchiveID = updatedArchived.ID
	}
	if err := p.persistApprovedMappingCorrection(tenantID, staged); err != nil {
		return nil, err
	}
	p.removeStaged(tenantID, batchID)
	p.notifyCommitted(tenantID)
	return staged.Result, nil
}

// ProcessProductMaster parses and ingests an Adeco Product Master & Price List workbook (.xlsx or .csv).
func (p *Processor) ProcessProductMaster(ctx context.Context, tenantID, filename string, fileBytes []byte, dryRun bool) (*IngestionResult, error) {
	// The deleted flag is cleared by SaveArchivedFile, only once the file parsed and was archived.

	summary, err := gemini.ParseProductMasterWorkbook(tenantID, filename, fileBytes)
	if err != nil {
		return nil, fmt.Errorf("failed to parse product master workbook: %w", err)
	}
	if summary == nil || len(summary.Items) == 0 {
		return nil, fmt.Errorf("no valid product master SKU rows found in %s", filename)
	}

	items := summary.Items
	sheetName := summary.SheetDateLabel

	batchID := fmt.Sprintf("batch_pm_%s_%s", time.Now().Format("20060102150405"), uuid.New().String()[:8])
	effectiveChain := "product-master"

	catSet := make(map[string]bool)
	var totalCartonValue float64
	var totalUnitsPerCarton int
	samples := make([]domain.NormalizedRecord, 0, 20)

	for _, item := range items {
		if item.Category != "" {
			catSet[item.Category] = true
		}
		totalCartonValue += item.NetCartonInvoiceCost
		totalUnitsPerCarton += item.UnitsPerCarton
		if len(samples) < 20 {
			samples = append(samples, domain.NormalizedRecord{
				RawStoreName:     fmt.Sprintf("%s (%s)", item.ItemCode, item.ItemType),
				ResolvedStoreID:  item.ItemCodePrefix,
				ItemCode:         item.ItemCode,
				Barcode:          item.Barcode,
				SKUName:          item.OfficialName,
				Category:         item.Category,
				Supplier:         "شركة ادكو (Adeco)",
				IsOwnBrand:       true,
				QuantitySold:     item.UnitsPerCarton,
				NetRevenue:       math.Round(item.NetCartonInvoiceCost*100) / 100,
				UnitPrice:        item.NetUnitInvoiceCost,
				RecommendedPrice: item.UnitPriceInclVAT,
				TransactionDate:  "2026-08-01",
			})
		}
	}

	discoveredCats := make([]string, 0, len(catSet))
	for cat := range catSet {
		discoveredCats = append(discoveredCats, cat)
	}

	var prevArch *ArchivedFile
	var prevBytes []byte
	if dryRun {
		prevArch, prevBytes = p.SnapshotExistingArchivedFile(tenantID, effectiveChain, filename)
	}
	archivedEntry := p.SaveArchivedFile(
		tenantID,
		batchID,
		filename,
		fileBytes,
		effectiveChain,
		"2026",
		"08",
		len(items),
		len(discoveredCats),
		math.Round(totalCartonValue*100)/100,
		float64(len(items)),
		0,
	)

	if !dryRun && p.onProductMaster != nil {
		p.onProductMaster(tenantID, filename, fileBytes)
	}
	if sheetName == "" {
		sheetName = "تحديث 01-08-2026"
	}

	result := &IngestionResult{
		BatchID:                batchID,
		ArchiveID:              archivedEntry.ID,
		ArchivedFile:           archivedEntry,
		Filename:               filename,
		RetailerDetected:       effectiveChain,
		DiscoveredRetailer:     effectiveChain,
		TargetRetailer:         effectiveChain,
		TotalRows:              len(items),
		ValidRows:              len(items),
		AnomalyRows:            0,
		TotalRevenue:           math.Round(totalCartonValue*100) / 100,
		TotalQuantity:          totalUnitsPerCarton,
		ConfidenceScore:        1.0,
		AutoCreatedStoresCount: 0,
		DiscoveredCategories:   discoveredCats,
		TenantMarketSharePct:   100.0,
		SheetsProcessed:        []string{sheetName},
		SheetsDetectedCount:    1,
		ColumnMapping: domain.ColumnMapping{
			StoreNameColumn:    "كود الصنف (Item Code) + نوع الصنف (عادي / عرض)",
			BarcodeColumn:      "الباركود الدولي (GTIN / EAN-13 Barcode)",
			SKUNameColumn:      "اسم الصنف بالعربي والإنجليزي (Official SKU Name)",
			QuantitySoldColumn: "عدد الوحدات بالكرتونة (Units / Carton)",
			NetRevenueColumn:   "سعر الكرتونة بعد الخصم شامل الضريبة (Net Carton Cost) + سعر المستهلك",
			CategoryColumn:     "البادئة والفئة السلعية (FGCL / FGDG / FGDW / FGGC / FGHC / FGLC / FGPC / PR)",
		},
		Anomalies:     []domain.IngestionAnomaly{},
		SampleRecords: samples,
		AiModelUsed:   "Adeco Product Master & Price List Engine",
		AiTierUsed:    "Tier 1 - Canonical SKU & Pricing Registry",
		IsStaged:      dryRun,
		IsCommitted:   !dryRun,
	}

	if dryRun {
		p.stagedMu.Lock()
		p.staged[batchID] = &StagedUpload{
			BatchID:              batchID,
			TenantID:             tenantID,
			Filename:             filename,
			TargetChain:          effectiveChain,
			DiscoveredChain:      effectiveChain,
			ProductMasterSummary: summary,
			IsProductMaster:      true,
			Result:               result,
			PrevArchivedFile:     prevArch,
			PrevArchivedBytes:    prevBytes,
			CreatedAt:            time.Now(),
		}
		p.stagedMu.Unlock()
		if p.bqRepo != nil {
			if stored, err := p.bqRepo.SetProductMaster(ctx, tenantID, summary); err == nil && stored != nil {
				result.ProductMasterSummary = stored
			} else {
				result.ProductMasterSummary = summary
			}
		} else {
			result.ProductMasterSummary = summary
		}
		return result, nil
	}

	if p.bqRepo != nil {
		stored, err := p.bqRepo.SetProductMaster(ctx, tenantID, summary)
		if err != nil {
			return nil, fmt.Errorf("failed to store product master items: %w", err)
		}
		result.ProductMasterSummary = stored
		result.BigQuerySync = p.sinkProductMaster(ctx, bqsink.Meta{TenantID: tenantID, BatchID: batchID, ArchiveID: result.ArchiveID, SourceFile: filename}, summary)
	} else {
		result.ProductMasterSummary = summary
	}
	p.notifyCommitted(tenantID)
	return result, nil
}

// ProcessSellInPlan parses and ingests a Supplier Sell-In & Forecasting Plan workbook (.xlsx or .csv).
func (p *Processor) ProcessSellInPlan(ctx context.Context, tenantID, filename string, fileBytes []byte, dryRun bool, targetChain string) (*IngestionResult, error) {
	// The deleted flag is cleared by SaveArchivedFile, only once the file parsed and was archived.

	if err := sellInChainGuard(ctx, targetChain); err != nil {
		return nil, err
	}
	if err := formulaGuard(ctx, filename, fileBytes); err != nil {
		return nil, err
	}
	records, parseReport, err := gemini.ParseSellInPlanWorkbookWithReport(tenantID, filename, fileBytes, targetChain)
	var layoutErr *gemini.SellInLayoutError
	var periodErr *gemini.SellInPeriodError
	var chainErr *gemini.SellInChainRequiredError
	if errors.As(err, &layoutErr) || errors.As(err, &periodErr) || errors.As(err, &chainErr) {
		// A known layout with missing headers or unreadable months is rejected, never guessed by AI.
		return nil, err
	}
	var warnings []UploadIssue
	mappingSource := gemini.MappingSourceDeterministic
	aiModelUsed, aiTierUsed := "", ""
	tier2Escalated := false
	var mappingConfidence float64
	if parseReport != nil && parseReport.MonthCheck != "" {
		warnings = append(warnings, UploadIssue{Code: "month_column_mismatch", Severity: "info", MessageAR: parseReport.MonthCheck})
	}
	if parseReport != nil && parseReport.QtyUOMFallbackRows > 0 {
		warnings = append(warnings, UploadIssue{
			Code:      "qty_uom_fallback",
			Severity:  "info",
			MessageAR: fmt.Sprintf("%d صف استخدم UnitsPerCarton من كارتة الأصناف لأن عمود U of M2 كان فاضي", parseReport.QtyUOMFallbackRows),
		})
	}
	if err != nil || len(records) == 0 {
		// Intelligent fallback: use Gemini / Wide-Matrix multi-sheet parser so any Excel workbook format works seamlessly in Sell-In!
		ctx = gemini.WithMappingPlanTenant(ctx, tenantID)
		payload, aiErr := p.geminiAgent.AnalyzeAndNormalize(ctx, filename, fileBytes)
		if aiErr != nil || payload == nil || len(payload.NormalizedRecords) == 0 {
			if err != nil {
				return nil, fmt.Errorf("failed to parse sell-in plan workbook: %w", err)
			}
			return nil, fmt.Errorf("no valid sell-in records found in %s", filename)
		}
		fbChain := strings.ToLower(strings.TrimSpace(targetChain))
		if fbChain == "" || fbChain == "all" {
			fbChain = strings.ToLower(strings.TrimSpace(payload.RetailerDetected))
		}
		if fbChain == "" || fbChain == "all" {
			fbChain = "fathalla"
		}
		nowUTC := time.Now().UTC()
		records = make([]domain.SellInRecord, 0, len(payload.NormalizedRecords))
		monthNamesEN := []string{"Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"}
		monthNamesAR := []string{"يناير", "فبراير", "مارس", "أبريل", "مايو", "يونيو", "يوليو", "أغسطس", "سبتمبر", "أكتوبر", "نوفمبر", "ديسمبر"}
		badPeriod, noQty := 0, 0
		var badSamples []string
		for idx, nr := range payload.NormalizedRecords {
			// No default year or month: a row without a real date rejects the file below.
			yr, mn, okDate := gemini.ParseDateToken(nr.TransactionDate)
			if !okDate || !nr.DateFromFile {
				badPeriod++
				if len(badSamples) < 5 {
					badSamples = append(badSamples, fmt.Sprintf("%q", nr.TransactionDate))
				}
				continue
			}
			mEN := monthNamesEN[mn-1]
			mAR := monthNamesAR[mn-1]
			qtyCases := float64(nr.QuantitySold)
			valEGP := nr.NetRevenue
			if (qtyCases == 0 && valEGP != 0) || nr.QtyInvented {
				// Units are never derived from value (the old value/420 guess); the row keeps 0 units.
				noQty++
				qtyCases = 0
			}
			tons := math.Round(math.Abs(qtyCases)*0.012*10000) / 10000
			stMeta := gemini.BuildBranchStoreMetadata(fbChain, nr.RawStoreName)
			txType := "مسحوبات بيع (Sale)"
			if qtyCases < 0 || valEGP < 0 {
				txType = "مرتجع (Return)"
			}
			records = append(records, domain.SellInRecord{
				RecordID:           fmt.Sprintf("sellin_%s_%d", tenantID, idx+1),
				TenantID:           tenantID,
				RetailerChain:      fbChain,
				Year:               yr,
				MonthNum:           mn,
				MonthEN:            mEN,
				MonthAR:            mAR,
				PeriodWeek:         "Full Month",
				RegionCode:         "ALX",
				Governorate:        stMeta.Governorate,
				Sector:             "MT",
				CustomerName:       stMeta.BranchName,
				CustomerBranchCode: stMeta.ID,
				Brand:              nr.Category,
				SubCategory:        nr.Category,
				ItemGroup:          nr.Barcode,
				ItemName:           nr.SKUName,
				PromotionType:      "عادي",
				SalesRep:           domain.ChainSalesTeamPlaceholder,
				NetQtyCases:        qtyCases,
				NetValueEGP:        valEGP,
				TurnoverEGP:        valEGP,
				WeightTons:         tons,
				ExpectedQtyCases:   qtyCases,
				ExpectedValueEGP:   valEGP,
				TransactionType:    txType,
				IngestedAt:         nowUTC,
			})
		}
		if badPeriod > 0 {
			return nil, fmt.Errorf("الملف %s اترفض ومفيش حاجة اتحفظت: %d صف من غير شهر وسنة واضحين (زي %s). اكتب التاريخ أو الشهر والسنة في كل صف وارفع الملف تاني",
				filename, badPeriod, strings.Join(badSamples, "، "))
		}
		if noQty > 0 {
			warnings = append(warnings, UploadIssue{Code: "missing_units", Severity: "warning", Count: noQty,
				MessageAR: fmt.Sprintf("%d صف ليه قيمة من غير كمية. الكمية اتسابت صفر (مفيش كمية اتحسبت من القيمة).", noQty)})
		}
		if src := strings.TrimSpace(payload.MappingSource); src != "" {
			mappingSource = src
		} else {
			mappingSource = gemini.MappingSourceAI
		}
		aiModelUsed = payload.AiModelUsed
		aiTierUsed = payload.AiTierUsed
		tier2Escalated = payload.Tier2Escalated
		mappingConfidence = payload.MappingConfidence
	}

	if gemini.IsSellInPlanWorkbookSource(filename, fileBytes) {
		// A Plan workbook is not Sell-In actuals: its rows are stamped and kept out of Sell-In totals,
		// achievement and the durable Sell-In table (the Brand Master reads them from the Plan store).
		for i := range records {
			records[i].SourceKind = domain.SellInSourceKindPlan
		}
		warnings = append(warnings, UploadIssue{
			Code:      "plan_file_not_sell_in",
			Severity:  "info",
			MessageAR: "الملف ده خطة (Sell_In_Plan) مش مسحوبات فعلية. اتحفظ لصفحة ماستر البراندات بس ومش داخل في إجماليات أو تحقيق السيل إن.",
		})
	}

	if err := resolveSellInPeriod(ctx, records); err != nil {
		return nil, err
	}
	if err := p.checkSellInPartialMonth(ctx, tenantID, filename, records); err != nil {
		return nil, err
	}
	allRecords := records
	layout := ""
	if parseReport != nil {
		layout = parseReport.Layout
	}
	records, quarantined, qIssue := p.quarantineSellIn(ctx, tenantID, filename, targetChain, layout, records, true)
	if qIssue != nil {
		warnings = append(warnings, *qIssue)
	}
	if g, inter := uploadGuards(ctx); inter && g.ReplaceConfirmed && !dryRun && p.customers != nil {
		// The user confirmed replacing these months: older files' quarantined stats for the same
		// (chain, month) are marked superseded (kept, traceable), so confirming them later cannot
		// bring the replaced month back.
		keys := map[string]bool{}
		for _, r := range allRecords {
			keys[storedChain(r)+"|"+periodKey(r.Year, r.MonthNum)] = true
		}
		p.customers.SupersedeMonths(ctx, tenantID, filename, keys)
	}
	// A file whose rows are all quarantined is still archived (rows_ingested = 0) and reported as a
	// success with warnings, so confirming the customer later can re-apply it from the archive.
	if chains, ok := reapplyChainsFrom(ctx); ok {
		// Confirmation re-apply: only the confirmed customer's chain is rewritten; other chains in the
		// same file are left exactly as they are.
		records = filterSellInByChain(records, chains)
		if err := p.checkReapplyOwnsMonths(tenantID, filename, records); err != nil {
			return nil, err
		}
	}

	effectiveChain := strings.ToLower(strings.TrimSpace(targetChain))
	if effectiveChain == "" || effectiveChain == "all" {
		if len(records) > 0 && records[0].RetailerChain != "" {
			effectiveChain = records[0].RetailerChain
		} else {
			effectiveChain = "fathalla"
		}
	}

	batchID := fmt.Sprintf("batch_sellin_%s_%s", time.Now().Format("20060102150405"), uuid.New().String()[:8])

	var totalRev float64
	var totalCases float64
	var totalTons float64
	govSet := make(map[string]domain.Store)
	catSet := make(map[string]bool)
	samples := make([]domain.NormalizedRecord, 0, 12)
	monthNums := make(map[int]bool)
	yearCounts := make(map[int]int)
	for i := range records {
		records[i].BatchID = batchID
		records[i].SourceFilename = filename
		records[i].RecordID = fmt.Sprintf("sellin_%s_%s_%d", tenantID, batchID, i+1)
		if targetChain != "" && targetChain != "all" {
			records[i].RetailerChain = effectiveChain
		}
		rec := records[i]
		if rec.Year >= 2020 {
			yearCounts[rec.Year]++
		}
		if rec.MonthNum >= 1 && rec.MonthNum <= 12 {
			monthNums[rec.MonthNum] = true
		}

		totalRev += rec.NetValueEGP
		totalCases += rec.NetQtyCases
		totalTons += rec.WeightTons
		if rec.Brand != "" {
			catSet[rec.Brand] = true
		}
		if rec.Governorate != "" {
			stKey := rec.RegionCode + "_" + rec.Governorate
			if _, ok := govSet[stKey]; !ok {
				chainName := getChainDisplayName(rec.RetailerChain)
				govSet[stKey] = domain.Store{
					ID:          fmt.Sprintf("%s_reg_%s", rec.RetailerChain, strings.ToLower(rec.RegionCode)),
					TenantID:    tenantID,
					Chain:       rec.RetailerChain,
					BranchName:  fmt.Sprintf("%s - إقليم %s (%s)", chainName, rec.Governorate, rec.RegionCode),
					Governorate: rec.Governorate,
					City:        rec.Governorate,
					IsActive:    true,
				}
			}
		}
		if len(samples) < 12 && rec.ItemName != "" {
			unitPrice := 0.0
			if rec.NetQtyCases != 0 {
				unitPrice = math.Round(math.Abs(rec.NetValueEGP/rec.NetQtyCases)*100) / 100
			}
			samples = append(samples, domain.NormalizedRecord{
				RawStoreName:    fmt.Sprintf("%s (%s) - %s", rec.Governorate, rec.RegionCode, rec.SalesRep),
				ResolvedStoreID: rec.RegionCode,
				Barcode:         fmt.Sprintf("SKU-%s-%03d", rec.Sector, (i%143)+1),
				SKUName:         rec.ItemName,
				Category:        fmt.Sprintf("%s (%s)", rec.Brand, rec.Sector),
				IsOwnBrand:      true,
				QuantitySold:    int(math.Round(rec.NetQtyCases)),
				NetRevenue:      math.Round(rec.NetValueEGP*100) / 100,
				UnitPrice:       unitPrice,
				TransactionDate: fmt.Sprintf("%d-%02d-15", rec.Year, rec.MonthNum),
			})
		}
	}

	discoveredBranches := make([]domain.Store, 0, len(govSet))
	for _, st := range govSet {
		discoveredBranches = append(discoveredBranches, st)
	}
	discoveredCats := make([]string, 0, len(catSet))
	for cat := range catSet {
		discoveredCats = append(discoveredCats, cat)
	}

	if len(records) == 0 {
		// All rows quarantined: the archive still names the file's real period (it adds no year to
		// SellInYears because rows_ingested is 0).
		for _, rec := range allRecords {
			if rec.Year >= 2020 {
				yearCounts[rec.Year]++
			}
			if rec.MonthNum >= 1 && rec.MonthNum <= 12 {
				monthNums[rec.MonthNum] = true
			}
		}
	}
	primaryYear := 2026
	maxYrCount := 0
	for y, cnt := range yearCounts {
		if cnt > maxYrCount {
			maxYrCount = cnt
			primaryYear = y
		}
	}
	archYear := strconv.Itoa(primaryYear)
	minM, maxM := 12, 1
	for m := range monthNums {
		if m < minM {
			minM = m
		}
		if m > maxM {
			maxM = m
		}
	}
	archMonth := "01"
	if len(monthNums) == 1 {
		archMonth = fmt.Sprintf("%02d", minM)
	} else if len(monthNums) > 1 {
		archMonth = fmt.Sprintf("%02d-%02d", minM, maxM)
	}

	var prevArch *ArchivedFile
	var prevBytes []byte
	if dryRun {
		prevArch, prevBytes = p.SnapshotExistingArchivedFile(tenantID, effectiveChain, filename)
	}
	// Block AI/cache/mock/flagged Sell-In direct commits before archive or BQ writes.
	if !dryRun {
		if err := enforceDurableWriteApproval(mappingSource, nil, 0, false, false); err != nil {
			return nil, err
		}
	}
	archivedEntry := p.SaveArchivedFile(
		tenantID,
		batchID,
		filename,
		fileBytes,
		effectiveChain,
		archYear,
		archMonth,
		len(records),
		len(discoveredBranches),
		math.Round(totalRev*100)/100,
		math.Round(totalCases*100)/100,
		math.Round(totalTons*100)/100,
	)

	// ConfidenceScore is AI mapping confidence only — never a hardcoded 0.99 for deterministic Sell-In.
	sellInConfidence := 0.0
	if mappingSource == gemini.MappingSourceAI || mappingSource == gemini.MappingSourceCache {
		sellInConfidence = mappingConfidence
	}
	result := &IngestionResult{
		BatchID:                batchID,
		ArchiveID:              archivedEntry.ID,
		ArchivedFile:           archivedEntry,
		Filename:               filename,
		RetailerDetected:       effectiveChain,
		DiscoveredRetailer:     effectiveChain,
		TargetRetailer:         effectiveChain,
		TotalRows:              len(records),
		ValidRows:              len(records),
		AnomalyRows:            0,
		TotalRevenue:           math.Round(totalRev*100) / 100,
		TotalQuantity:          int(math.Round(totalCases)),
		ConfidenceScore:        sellInConfidence,
		AutoCreatedStoresCount: len(discoveredBranches),
		DiscoveredBranches:     discoveredBranches,
		DiscoveredCategories:   discoveredCats,
		TenantMarketSharePct:   93.4,
		SheetsProcessed:        []string{"Sell_In_Plan"},
		SheetsDetectedCount:    len(monthNums),
		ColumnMapping: domain.ColumnMapping{
			StoreNameColumn:    "Region_Code / Governorate / Sales_Rep",
			BarcodeColumn:      "Sector + Brand + Item_Group",
			SKUNameColumn:      "اسم الصنف (Item_Name)",
			QuantitySoldColumn: "صافي الكمية بالكرتونة (Net_Qty_Cases) + المتوقع (EXP)",
			NetRevenueColumn:   "صافي القيمة بالجنيه (Net_Value_EGP) + المتوقع (EXP)",
			CategoryColumn:     "العلامة التجارية والقطاع (Brand / Sector)",
		},
		Anomalies:         []domain.IngestionAnomaly{},
		SampleRecords:     samples,
		AiModelUsed:       aiModelUsed,
		AiTierUsed:        aiTierUsed,
		Tier2Escalated:    tier2Escalated,
		MappingSource:     mappingSource,
		MappingConfidence: mappingConfidence,
		IsStaged:          dryRun,
		IsCommitted:       !dryRun,
	}
	attachGuardrails(result, nil)
	result.UploadWarnings = warnings
	result.QuarantinedCustomers = quarantined
	result.PeriodBreakdown = sellInBreakdown(records)
	if parseReport != nil {
		result.ParseLayout = parseReport.Layout
	}
	// reportUnknown uses read-only Product Master enrichment; it must not persist Sell-In rows.
	reportUnknown := func() {
		unknown, issue := p.unknownBarcodesAll(tenantID, records, allRecords)
		if issue == nil {
			return
		}
		result.UnknownBarcodes = unknown
		result.UploadWarnings = append(result.UploadWarnings, *issue)
		if !dryRun && p.onUploadIssues != nil {
			fileRows := len(allRecords)
			if fileRows < len(records) {
				fileRows = len(records)
			}
			p.onUploadIssues(ctx, tenantID, filename, unknown, fileRows)
		}
	}

	if dryRun {
		now := time.Now()
		p.stagedMu.Lock()
		p.staged[batchID] = &StagedUpload{
			BatchID:           batchID,
			TenantID:          tenantID,
			Filename:          filename,
			TargetChain:       effectiveChain,
			DiscoveredChain:   effectiveChain,
			SellInRecords:     records,
			IsSellInPlan:      true,
			DiscoveredStores:  discoveredBranches,
			Result:            result,
			PrevArchivedFile:  prevArch,
			PrevArchivedBytes: prevBytes,
			CreatedAt:         now,
			FileBytes:         fileBytes,
		}
		p.stagedMu.Unlock()
		_, interactive := uploadGuards(ctx)
		// Persist under _staged so another instance can commit after restart / cross-instance preview.
		p.persistStaged(ctx, stagedDiskMeta{
			BatchID:      batchID,
			TenantID:     tenantID,
			Filename:     filename,
			TargetChain:  effectiveChain,
			Interactive:  interactive,
			IsSellInPlan: true,
			ValidRows:    len(records),
			TotalRevenue: math.Round(totalRev*100) / 100,
			CreatedAt:    now,
		}, fileBytes)
		// Preview must never change committed Sell-In data (no SetSellInRecords on dry-run).
		reportUnknown()
		return result, nil
	}

	// Never call SetSellInRecords with an empty slice: nothing is replaced for any (chain, month)
	// and nothing is written to the sink when every row is quarantined.
	if len(records) > 0 {
		if err := p.bqRepo.SetSellInRecords(ctx, tenantID, filename, records); err != nil {
			return nil, fmt.Errorf("failed to store sell-in records: %w", err)
		}
	}
	reportUnknown()
	if len(records) > 0 {
		result.BigQuerySync = p.sinkSellIn(ctx, bqsink.Meta{TenantID: tenantID, BatchID: batchID, ArchiveID: result.ArchiveID, SourceFile: filename}, records)
		// Align archive rows_ingested with rows actually written to BigQuery (after period validation).
		if result.BigQuerySync != nil && result.BigQuerySync.Status == bqsink.StatusOK {
			written := result.BigQuerySync.RowsWritten
			p.setArchiveStoredRows(result.ArchiveID, written, batchID)
			result.ValidRows = written
			result.TotalRows = written
			if result.ArchivedFile != nil {
				result.ArchivedFile.RowsIngested = written
				result.ArchivedFile.BatchID = batchID
			}
		}
	}
	p.notifyCommitted(tenantID)
	return result, nil
}

// SaveApprovedMappingCorrection records a human-approved column-map correction for the
// staged preview (tenant-isolated) and writes it into the mapping plan cache via
// RememberCorrectedPlan / LearnFromCorrection so a later re-upload reuses it.
func (p *Processor) SaveApprovedMappingCorrection(tenantID, batchID string, plan *gemini.ColumnMapPlan) error {
	if plan == nil {
		return fmt.Errorf("corrected plan is required")
	}
	p.stagedMu.Lock()
	staged, ok := p.staged[batchID]
	if !ok || staged == nil || normalizeArchiveTenantID(staged.TenantID) != normalizeArchiveTenantID(tenantID) {
		p.stagedMu.Unlock()
		return &StagedUploadError{Status: 404, Message: "المعاينة دي مش تبع الحساب ده. مفيش حاجة اتحفظت."}
	}
	cp := *plan
	filename := staged.Filename
	fileBytes := staged.FileBytes
	p.stagedMu.Unlock()

	learner, ok := p.geminiAgent.(gemini.MappingCorrectionLearner)
	if !ok {
		return fmt.Errorf("mapping correction learning is unavailable")
	}
	sample, ok := gemini.MappingSampleFromFile(fileBytes)
	if !ok {
		return fmt.Errorf("could not read mapping sample from staged file")
	}
	if err := learner.RememberCorrectedPlan(tenantID, filename, sample, &cp); err != nil {
		return err
	}
	p.stagedMu.Lock()
	if staged, ok := p.staged[batchID]; ok && staged != nil &&
		normalizeArchiveTenantID(staged.TenantID) == normalizeArchiveTenantID(tenantID) {
		staged.CorrectedPlan = &cp
	}
	p.stagedMu.Unlock()
	return nil
}

// persistApprovedMappingCorrection promotes the staged correction (or the tenant-cached AI plan)
// into LearnFromCorrection after a successful commit.
func (p *Processor) persistApprovedMappingCorrection(tenantID string, staged *StagedUpload) error {
	if staged == nil || staged.IsProductMaster || staged.IsSellInPlan {
		return nil
	}
	learner, ok := p.geminiAgent.(gemini.MappingCorrectionLearner)
	if !ok {
		return nil
	}
	sample, ok := gemini.MappingSampleFromFile(staged.FileBytes)
	if !ok {
		return nil
	}
	plan := staged.CorrectedPlan
	if plan == nil {
		var found bool
		plan, _, found = learner.LookupCachedMappingPlan(tenantID, staged.Filename, sample)
		if !found || plan == nil {
			return nil
		}
	}
	if err := learner.LearnFromCorrection(tenantID, staged.Filename, sample, plan); err != nil {
		// Durable sell-out/sell-in data already committed above — do not imply nothing was saved.
		return fmt.Errorf("البيانات اتحفظت بنجاح، لكن تصحيح الربط ما اتسجلش للتعلم التلقائي: %w", err)
	}
	return nil
}

// DiscardStagedUpload drops an in-memory staged upload and removes its uncommitted archive entry without modifying any database.
func (p *Processor) DiscardStagedUpload(ctx context.Context, tenantID, batchID string) error {
	p.stagedMu.Lock()
	staged, ok := p.staged[batchID]
	if ok && staged != nil && normalizeArchiveTenantID(staged.TenantID) != normalizeArchiveTenantID(tenantID) {
		p.stagedMu.Unlock()
		return nil
	}
	delete(p.staged, batchID)
	p.stagedMu.Unlock()
	// Sell-Out previews have no archive entry: discarding clears the staging only.
	p.removeStaged(tenantID, batchID)
	if ok && staged != nil && staged.ArchivePending {
		return nil
	}
	if ok && staged != nil {
		p.RemoveArchivedFileByBatch(batchID, staged.PrevArchivedFile, staged.PrevArchivedBytes)
	} else {
		p.RemoveArchivedFileByBatch(batchID, nil, nil)
	}
	return nil
}

// sheetMonthsArchivePeriod turns the workbook's own months into the archive year/month ("08-09").
func sheetMonthsArchivePeriod(months []MonthSlice) (string, string) {
	year, minM, maxM := "", 99, 0
	for _, m := range months {
		if len(m.Period) < 7 {
			continue
		}
		if year == "" || m.Period[:4] > year {
			year = m.Period[:4]
		}
		var n int
		fmt.Sscanf(m.Period[5:7], "%d", &n)
		if n < minM {
			minM = n
		}
		if n > maxM {
			maxM = n
		}
	}
	if year == "" {
		return "", ""
	}
	if minM == maxM {
		return year, fmt.Sprintf("%02d", minM)
	}
	return year, fmt.Sprintf("%02d-%02d", minM, maxM)
}

// anomalyTally collects every anomaly of an upload (unique by row and type). Only the response lists a
// capped subset, so the count stays true however many rows are bad.
type anomalyTally struct {
	seen map[[2]string]struct{}
}

func newAnomalyTally(existing []domain.IngestionAnomaly) *anomalyTally {
	t := &anomalyTally{seen: make(map[[2]string]struct{}, len(existing))}
	for _, e := range existing {
		t.seen[[2]string{fmt.Sprint(e.RowNumber), e.IssueType}] = struct{}{}
	}
	return t
}

func (t *anomalyTally) add(list *[]domain.IngestionAnomaly, a domain.IngestionAnomaly) {
	k := [2]string{fmt.Sprint(a.RowNumber), a.IssueType}
	if _, dup := t.seen[k]; dup {
		return
	}
	t.seen[k] = struct{}{}
	*list = append(*list, a)
}

// competitorScopeOf is the CompetitorScope stored for a record: only competitor rows carry it.
func competitorScopeOf(rec domain.NormalizedRecord) string {
	if rec.IsOwnBrand || strings.TrimSpace(rec.Supplier) == "" {
		return ""
	}
	if domain.CompetitorRowIsBranch(rec.CompetitorScope) {
		return domain.CompetitorScopeBranch
	}
	return ""
}

type competitorGroup struct {
	rev      float64
	qty      int
	firstRow int
}

type competitorGroups map[string]*competitorGroup

func competitorGroupKey(rec domain.NormalizedRecord) string {
	bc := domain.CleanBarcode(rec.Barcode)
	if bc == "" {
		bc = rec.Barcode
	}
	return strings.TrimSpace(rec.Supplier) + "\x00" + bc + "\x00" + rec.TransactionDate
}

// isNamedCompetitorBranchRow is a branch-level competitor row of a real branch (not the
// unallocated reconciliation row).
func isNamedCompetitorBranchRow(rec domain.NormalizedRecord) bool {
	return competitorScopeOf(rec) == domain.CompetitorScopeBranch && !gemini.IsUnallocatedBranchName(rec.RawStoreName)
}

// competitorBranchGroups sums the named branch-level competitor rows of each product-month.
func competitorBranchGroups(recs []domain.NormalizedRecord) competitorGroups {
	g := competitorGroups{}
	for i, rec := range recs {
		if !isNamedCompetitorBranchRow(rec) {
			continue
		}
		k := competitorGroupKey(rec)
		cg := g[k]
		if cg == nil {
			cg = &competitorGroup{firstRow: i}
			g[k] = cg
		}
		cg.rev += rec.NetRevenue
		cg.qty += rec.QuantitySold
	}
	return g
}

// of returns the product-month group of a named branch-level competitor row, nil for any other row.
func (g competitorGroups) of(rec domain.NormalizedRecord) *competitorGroup {
	if len(g) == 0 || !isNamedCompetitorBranchRow(rec) {
		return nil
	}
	return g[competitorGroupKey(rec)]
}

func sampleRecordsFromFacts(facts []domain.SellOutFact, latestDate string, limit int) []domain.NormalizedRecord {
	if len(facts) == 0 || limit <= 0 {
		return nil
	}
	toRec := func(f domain.SellOutFact) domain.NormalizedRecord {
		return domain.NormalizedRecord{
			RawStoreName:     f.StoreName,
			ResolvedStoreID:  f.StoreID,
			ItemCode:         f.ItemCode,
			Barcode:          f.Barcode,
			SKUName:          f.SKUName,
			Category:         f.Category,
			Supplier:         f.Supplier,
			IsOwnBrand:       f.IsOwnBrand,
			QuantitySold:     f.QuantitySold,
			NetRevenue:       f.NetRevenue,
			UnitPrice:        f.UnitPrice,
			RecommendedPrice: f.RecommendedPrice,
			TransactionDate:  f.TransactionDate,
		}
	}
	var own []domain.NormalizedRecord
	for _, f := range facts {
		if (f.IsOwnBrand || f.Supplier == "") && (latestDate == "" || f.TransactionDate == latestDate) {
			own = append(own, toRec(f))
			if len(own) >= limit {
				return own
			}
		}
	}
	if len(own) > 0 {
		return own
	}
	n := len(facts)
	if n > limit {
		n = limit
	}
	out := make([]domain.NormalizedRecord, n)
	for i := 0; i < n; i++ {
		out[i] = toRec(facts[i])
	}
	return out
}
