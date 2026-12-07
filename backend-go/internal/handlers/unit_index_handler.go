package handlers

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"sort"
	"strconv"
	"strings"
	"time"

	"github.com/tashil/data-sharing/backend/internal/domain"
	"github.com/tashil/data-sharing/backend/internal/middleware"
	"github.com/tashil/data-sharing/backend/internal/service/bigquery"
	"github.com/tashil/data-sharing/backend/internal/service/firestore"
	"github.com/tashil/data-sharing/backend/internal/service/unitindex"
)

// UnitIndexSource provides the tenant's prepared compare dataset.
type UnitIndexSource interface {
	UnitIndexDataset(tenantID string) *unitindex.Dataset
}

// UnitIndexHandler serves the competitor unit-price index (Compare page).
type UnitIndexHandler struct {
	src       UnitIndexSource
	mappings  firestore.CompetitorMappingRepository
	overrides firestore.SkuPackOverrideRepository
	audit     firestore.Repository
	now       func() time.Time
}

// NewUnitIndexHandler wires the handler. mappings, overrides and audit may be nil.
func NewUnitIndexHandler(src UnitIndexSource, mappings firestore.CompetitorMappingRepository,
	overrides firestore.SkuPackOverrideRepository, audit firestore.Repository) *UnitIndexHandler {
	return &UnitIndexHandler{src: src, mappings: mappings, overrides: overrides, audit: audit, now: time.Now}
}

// VATLabel marks every price on the page: sell-out prices are shelf prices.
const VATLabel = "شامل الضريبة"

type unitIndexChainOption struct {
	Key   string `json:"key"`
	Label string `json:"label"`
}

type unitIndexPeriod struct {
	Year   int   `json:"year"`
	Months []int `json:"months"`
}

type unitIndexStoreOption struct {
	ID      string `json:"id"`
	Name    string `json:"name"`
	OwnSKUs int    `json:"own_skus"`
	// CompetitorSKUs is the branch's competitor coverage; only filled for a branch-level period.
	CompetitorSKUs int `json:"competitor_skus,omitempty"`
}

type unitIndexOptions struct {
	Chains     []unitIndexChainOption `json:"chains"`
	Periods    []unitIndexPeriod      `json:"periods"`
	Stores     []unitIndexStoreOption `json:"stores"`
	Categories []string               `json:"categories"`
}

type unitIndexScope struct {
	Chain        string `json:"chain"`
	ChainLabel   string `json:"chain_label"`
	Store        string `json:"store"`
	StoreName    string `json:"store_name"`
	Year         int    `json:"year"`
	Month        int    `json:"month"`
	DefaultMonth string `json:"default_month"`
	IsDefault    bool   `json:"is_default"`
	Category     string `json:"category"`
	Search       string `json:"search"`
	BranchOnly   bool   `json:"branch_only"`
	// CompetitorBranchLevel: every month of the requested period holds branch-level competitor rows,
	// so branch peers, «الفرع فقط» and per-branch competitor coverage are available.
	CompetitorBranchLevel bool `json:"competitor_branch_level"`
	// CompetitorChainOnly / CompetitorNoteAR: in a branch view of a legacy or mixed period the
	// competitor data is chain-level. Set only when CompetitorBranchLevel is false.
	CompetitorChainOnly bool   `json:"competitor_chain_only"`
	CompetitorNoteAR    string `json:"competitor_note_ar,omitempty"`
}

type unitIndexRules struct {
	BandMin       float64 `json:"band_min"`
	BandMax       float64 `json:"band_max"`
	EqualBand     float64 `json:"equal_band"`
	LowCoverageN  int     `json:"low_coverage_n"`
	OutlierFactor float64 `json:"outlier_factor"`
	VATLabel      string  `json:"vat_label"`
}

var unitIndexRulesPayload = unitIndexRules{
	BandMin: unitindex.BandMin, BandMax: unitindex.BandMax, EqualBand: unitindex.EqualBand,
	LowCoverageN: unitindex.LowCoverageN, OutlierFactor: unitindex.OutlierFactor, VATLabel: VATLabel,
}

// unitIndexRequest is a parsed and RLS-clamped compare scope.
type unitIndexRequest struct {
	tenant string
	ds     *unitindex.Dataset
	q      unitindex.Query
	scope  unitIndexScope
	opts   unitindex.Options
	// chainPinned is true for chain-scoped callers (KAMs): one chain only.
	chainPinned bool
}

func isAllValue(v string) bool {
	v = strings.TrimSpace(v)
	return v == "" || strings.EqualFold(v, "all") || v == "الكل"
}

func cairoNow(now time.Time) time.Time {
	if loc, err := time.LoadLocation("Africa/Cairo"); err == nil {
		return now.In(loc)
	}
	return now.UTC()
}

// parse resolves chain → store → period with the caller's chain/region scope.
// Errors are written to w (Arabic messages) and ok is false.
func (h *UnitIndexHandler) parse(w http.ResponseWriter, r *http.Request) (req unitIndexRequest, ok bool) {
	tenantID, err := middleware.EnforceTenantRLS(r)
	if err != nil {
		writeErr(w, http.StatusUnauthorized, "unauthorized tenant context")
		return req, false
	}
	scopeChain, scopeRegion, ok := readScope(w, r)
	if !ok {
		return req, false
	}
	if h.src == nil {
		writeErr(w, http.StatusServiceUnavailable, "بيانات المقارنة غير متاحة حاليًا")
		return req, false
	}
	ds := h.src.UnitIndexDataset(tenantID)
	q := r.URL.Query()

	var allowed map[string]bool
	if scopeRegion != "" {
		allowed = map[string]bool{}
		for id, si := range ds.Stores {
			if bigquery.SellOutStoreRegion(id, si.Name) == scopeRegion {
				allowed[id] = true
			}
		}
	}

	chains := ds.Chains()
	chain := domain.CanonicalChainKey(scopedChain(q.Get("chain"), scopeChain))
	if chain == "" {
		chain = h.defaultChain(ds, chains, allowed)
	} else if !containsString(chains, chain) && scopeChain == "" {
		writeErr(w, http.StatusBadRequest, "السلسلة غير موجودة في بيانات البيع")
		return req, false
	}

	store := strings.TrimSpace(q.Get("store"))
	if isAllValue(store) {
		store = ""
	}
	if store != "" {
		si := ds.Stores[store]
		if si == nil || si.Chain != chain {
			writeErr(w, http.StatusBadRequest, "الفرع غير موجود في السلسلة المختارة")
			return req, false
		}
		if allowed != nil && !allowed[store] {
			writeErr(w, http.StatusForbidden, "الفرع خارج نطاق صلاحياتك")
			return req, false
		}
	}

	current := cairoNow(h.now()).Format("2006-01")
	def := ds.LatestCompleteMonth(chain, current)
	if def == "" {
		if months := ds.Months(chain); len(months) > 0 {
			def = months[len(months)-1]
		}
	}
	defYear, defMonth := 0, 0
	if len(def) == 7 {
		defYear, _ = strconv.Atoi(def[:4])
		defMonth, _ = strconv.Atoi(def[5:])
	}

	rawYear := strings.TrimSpace(q.Get("year"))
	rawMonth := strings.TrimSpace(q.Get("month"))
	year, month := defYear, defMonth
	isDefault := true
	if rawYear != "" && !strings.EqualFold(rawYear, "latest") {
		v, err := strconv.Atoi(rawYear)
		if err != nil || v < 2000 || v > 2100 {
			writeErr(w, http.StatusBadRequest, "السنة غير صحيحة")
			return req, false
		}
		year, isDefault = v, false
		if rawMonth == "" {
			month = 0
		}
	}
	if rawMonth != "" && !strings.EqualFold(rawMonth, "latest") {
		v, err := strconv.Atoi(rawMonth)
		if err != nil || v < 0 || v > 12 {
			writeErr(w, http.StatusBadRequest, "الشهر غير صحيح")
			return req, false
		}
		month, isDefault = v, false
	}

	category := strings.TrimSpace(q.Get("category"))
	if isAllValue(category) {
		category = ""
	}
	search := strings.TrimSpace(q.Get("search"))
	if len([]rune(search)) > 80 {
		writeErr(w, http.StatusBadRequest, "نص البحث طويل جدًا")
		return req, false
	}
	branchOnly, _ := strconv.ParseBool(strings.TrimSpace(q.Get("branch_only")))

	if allowed != nil && !chainHasAllowedStore(ds, chain, allowed) {
		writeErr(w, http.StatusForbidden, "السلسلة خارج نطاق صلاحياتك")
		return req, false
	}

	req = unitIndexRequest{
		chainPinned: scopeChain != "",
		tenant:      tenantID,
		ds:          ds,
		q: unitindex.Query{Chain: chain, Store: store, Year: year, Month: month, Category: category,
			Search: search, BranchOnly: branchOnly && store != "", AllowedStores: allowed},
		scope: unitIndexScope{Chain: chain, ChainLabel: ds.ChainLabels[chain], Store: store, Year: year, Month: month,
			DefaultMonth: def, IsDefault: isDefault, Category: category, Search: search, BranchOnly: branchOnly && store != ""},
	}
	if si := ds.Stores[store]; si != nil {
		req.scope.StoreName = si.Name
	}
	months := ds.ScopeMonths(req.q)
	req.scope.CompetitorBranchLevel = len(months) > 0 && ds.CompetitorBranchLevelPeriod(chain, months)
	if !req.scope.CompetitorBranchLevel {
		// Legacy or mixed period: branch_only is ignored and a branch view reads chain-level competitors.
		req.q.BranchOnly = false
		req.scope.BranchOnly = false
		if store != "" {
			req.scope.CompetitorChainOnly = true
			req.scope.CompetitorNoteAR = domain.CompetitorChainOnlyNoteAR
		}
	}
	req.opts = h.loadOptions(r.Context(), tenantID, chain)
	return req, true
}

// defaultChain is the chain with the most own revenue the caller can see.
func (h *UnitIndexHandler) defaultChain(ds *unitindex.Dataset, chains []string, allowed map[string]bool) string {
	best, bestRev := "", -1.0
	for _, c := range chains {
		if allowed != nil && !chainHasAllowedStore(ds, c, allowed) {
			continue
		}
		if rev := ds.OwnRevenue(c); rev > bestRev {
			best, bestRev = c, rev
		}
	}
	return best
}

func chainHasAllowedStore(ds *unitindex.Dataset, chain string, allowed map[string]bool) bool {
	for id := range allowed {
		if si := ds.Stores[id]; si != nil && si.Chain == chain {
			return true
		}
	}
	return false
}

func containsString(list []string, v string) bool {
	for _, s := range list {
		if s == v {
			return true
		}
	}
	return false
}

// loadOptions reads owner pins/exclusions for the chain and every size override.
// Firestore errors degrade to "no analyst input" rather than failing the page.
func (h *UnitIndexHandler) loadOptions(ctx context.Context, tenantID, chain string) unitindex.Options {
	opts := unitindex.Options{Pins: map[string]map[string]bool{}, Excludes: map[string]map[string]bool{},
		Overrides: map[string]unitindex.Override{}}
	if h.mappings != nil {
		if items, err := h.mappings.ListCompetitorMappings(ctx, tenantID, domain.CompetitorMappingFilter{}); err == nil {
			for _, m := range items {
				if domain.CanonicalChainKey(m.RetailerChain) != chain {
					continue
				}
				target := opts.Pins
				if m.IsExclude() {
					target = opts.Excludes
				}
				own := strings.TrimSpace(m.OwnBarcode)
				if target[own] == nil {
					target[own] = map[string]bool{}
				}
				target[own][strings.TrimSpace(m.CompetitorBarcode)] = true
			}
		}
	}
	if h.overrides != nil {
		if items, err := h.overrides.ListSkuPackOverrides(ctx, tenantID); err == nil {
			for _, o := range items {
				opts.Overrides[o.Barcode] = unitindex.Override{Barcode: o.Barcode, Qty: o.Qty, Unit: unitindex.Unit(o.Unit),
					Multiplier: o.Multiplier, Kind: unitindex.PackKind(o.Kind), Note: o.Note}
			}
		}
	}
	return opts
}

func (h *UnitIndexHandler) options(req unitIndexRequest, res *unitindex.Result) unitIndexOptions {
	ds := req.ds
	opt := unitIndexOptions{Chains: []unitIndexChainOption{}, Periods: []unitIndexPeriod{}, Stores: []unitIndexStoreOption{},
		Categories: ds.Categories(req.q.Chain)}
	for _, c := range ds.Chains() {
		if req.chainPinned && c != req.q.Chain {
			continue
		}
		if req.q.AllowedStores != nil && !chainHasAllowedStore(ds, c, req.q.AllowedStores) {
			continue
		}
		opt.Chains = append(opt.Chains, unitIndexChainOption{Key: c, Label: ds.ChainLabels[c]})
	}
	byYear := map[int][]int{}
	for _, m := range ds.Months(req.q.Chain) {
		y, _ := strconv.Atoi(m[:4])
		mo, _ := strconv.Atoi(m[5:])
		byYear[y] = append(byYear[y], mo)
	}
	for y, ms := range byYear {
		opt.Periods = append(opt.Periods, unitIndexPeriod{Year: y, Months: ms})
	}
	sort.Slice(opt.Periods, func(i, j int) bool { return opt.Periods[i].Year > opt.Periods[j].Year })
	// Every branch of the selected chain (inside the caller's allowed set), not only
	// those with sales in the current month or category: the picker is a child of the
	// chain filter and must list the chain's branches whatever the other filters are.
	counts := map[string]unitindex.BranchCoverage{}
	for _, b := range res.Quality.Branches {
		counts[b.StoreID] = b
	}
	for id, si := range ds.Stores {
		if si == nil || si.Chain != req.q.Chain {
			continue
		}
		if req.q.AllowedStores != nil && !req.q.AllowedStores[id] {
			continue
		}
		b := counts[id]
		opt.Stores = append(opt.Stores, unitIndexStoreOption{ID: id, Name: firstNonEmptyStr(si.Name, id),
			OwnSKUs: b.OwnSKUs, CompetitorSKUs: b.CompetitorSKUs})
	}
	sort.Slice(opt.Stores, func(i, j int) bool {
		if opt.Stores[i].Name != opt.Stores[j].Name {
			return opt.Stores[i].Name < opt.Stores[j].Name
		}
		return opt.Stores[i].ID < opt.Stores[j].ID
	})
	if opt.Categories == nil {
		opt.Categories = []string{}
	}
	return opt
}

// HandleIndex serves GET /api/v1/analytics/competitive-unit-index.
//
// Query: chain, store, year (int|latest), month (0 = كل الشهور, 1..12, latest),
// category, search, branch_only. Response: {scope, options, rules, result}.
func (h *UnitIndexHandler) HandleIndex(w http.ResponseWriter, r *http.Request) {
	req, ok := h.parse(w, r)
	if !ok {
		return
	}
	res := req.ds.Compute(req.q, req.opts)
	writeJSON(w, http.StatusOK, map[string]interface{}{
		"scope":   req.scope,
		"options": h.options(req, &res),
		"rules":   unitIndexRulesPayload,
		"result":  res,
	})
}

// HandleSKU serves GET /api/v1/analytics/competitive-unit-index/sku/{barcode}
// with the same scope parameters: peers, out-of-band candidates, trend, branches.
func (h *UnitIndexHandler) HandleSKU(w http.ResponseWriter, r *http.Request) {
	req, ok := h.parse(w, r)
	if !ok {
		return
	}
	barcode := strings.TrimSpace(r.PathValue("barcode"))
	q := req.q
	q.Category, q.Search = "", ""
	d, found := req.ds.Detail(q, barcode, req.opts)
	if !found {
		writeErr(w, http.StatusNotFound, "لا توجد مبيعات لهذا الصنف في النطاق المختار")
		return
	}
	writeJSON(w, http.StatusOK, map[string]interface{}{"scope": req.scope, "rules": unitIndexRulesPayload, "detail": d})
}

type packOverridePayload struct {
	Barcode    string  `json:"barcode"`
	SkuName    string  `json:"sku_name"`
	Qty        float64 `json:"qty"`
	Unit       string  `json:"unit"`
	Multiplier int     `json:"multiplier"`
	Kind       string  `json:"kind"`
	Note       string  `json:"note"`
}

func (p *packOverridePayload) normalize() {
	p.Barcode, p.SkuName, p.Note = strings.TrimSpace(p.Barcode), strings.TrimSpace(p.SkuName), strings.TrimSpace(p.Note)
	p.Unit, p.Kind = strings.TrimSpace(p.Unit), strings.ToLower(strings.TrimSpace(p.Kind))
	if strings.EqualFold(p.Unit, "l") {
		p.Unit = string(unitindex.UnitL)
	} else {
		p.Unit = strings.ToLower(p.Unit)
	}
	if p.Multiplier < 1 {
		p.Multiplier = 1
	}
}

func (p packOverridePayload) validate() error {
	if p.Barcode == "" {
		return errors.New("الباركود مطلوب")
	}
	switch unitindex.Unit(p.Unit) {
	case unitindex.UnitKg, unitindex.UnitL, unitindex.UnitPc, unitindex.UnitWash:
	default:
		return errors.New("الوحدة يجب أن تكون كجم أو لتر أو قطعة أو غسلة")
	}
	maxQty := 30.0
	if unitindex.Unit(p.Unit) == unitindex.UnitPc || unitindex.Unit(p.Unit) == unitindex.UnitWash {
		maxQty = 500
	}
	if p.Qty <= 0 || p.Qty > maxQty {
		return fmt.Errorf("الحجم يجب أن يكون أكبر من صفر ولا يزيد عن %g", maxQty)
	}
	if p.Multiplier > 48 {
		return errors.New("عدد العبوات لا يزيد عن 48")
	}
	switch unitindex.PackKind(p.Kind) {
	case "", unitindex.KindSingle, unitindex.KindMultipack, unitindex.KindBundle:
	default:
		return errors.New("نوع العبوة غير صحيح")
	}
	if len([]rune(p.Note)) > 300 {
		return errors.New("الملاحظة طويلة جدًا")
	}
	return nil
}

func (h *UnitIndexHandler) recordAudit(r *http.Request, c *domain.UserClaims, action, details string) {
	if h.audit == nil {
		return
	}
	_ = h.audit.SaveAuditLog(r.Context(), &domain.AuditLogEntry{
		TenantID: normalizeAuditTenantID(c.TenantID), UserID: c.UserID, UserEmail: c.Email,
		UserRole: string(c.Role), Action: action, Resource: "sku_pack_override",
		Details: details, IPAddress: extractRequestIP(r),
	})
}

// HandleListPackOverrides serves GET /api/v1/competitors/pack-overrides.
func (h *UnitIndexHandler) HandleListPackOverrides(w http.ResponseWriter, r *http.Request) {
	c, ok := tmClaims(w, r)
	if !ok {
		return
	}
	if h.overrides == nil {
		writeJSON(w, http.StatusOK, map[string]interface{}{"overrides": []domain.SkuPackOverride{}, "count": 0})
		return
	}
	items, err := h.overrides.ListSkuPackOverrides(r.Context(), c.TenantID)
	if err != nil {
		writeErr(w, http.StatusInternalServerError, "تعذر تحميل أحجام العبوات المعدلة")
		return
	}
	if items == nil {
		items = []domain.SkuPackOverride{}
	}
	writeJSON(w, http.StatusOK, map[string]interface{}{"overrides": items, "count": len(items)})
}

// HandleSavePackOverride serves POST /api/v1/competitors/pack-overrides (upsert per barcode).
func (h *UnitIndexHandler) HandleSavePackOverride(w http.ResponseWriter, r *http.Request) {
	c, ok := tmWriteClaims(w, r)
	if !ok {
		return
	}
	if !tmWriteRoles[c.Role] {
		writeErr(w, http.StatusForbidden, "دورك لا يسمح بتعديل أحجام العبوات")
		return
	}
	if h.overrides == nil {
		writeErr(w, http.StatusServiceUnavailable, "حفظ أحجام العبوات غير متاح حاليًا")
		return
	}
	var p packOverridePayload
	if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, 1<<16)).Decode(&p); err != nil {
		writeErr(w, http.StatusBadRequest, "بيانات الطلب غير صحيحة")
		return
	}
	p.normalize()
	if err := p.validate(); err != nil {
		writeErr(w, http.StatusBadRequest, err.Error())
		return
	}
	o := &domain.SkuPackOverride{TenantID: c.TenantID, Barcode: p.Barcode, SkuName: p.SkuName, Qty: p.Qty, Unit: p.Unit,
		Multiplier: p.Multiplier, Kind: p.Kind, Note: p.Note, CreatedBy: c.Email}
	if err := h.overrides.SaveSkuPackOverride(r.Context(), o); err != nil {
		writeErr(w, http.StatusInternalServerError, "تعذر حفظ حجم العبوة")
		return
	}
	h.recordAudit(r, c, "SAVE_SKU_PACK_OVERRIDE", fmt.Sprintf("%s barcode=%s qty=%g unit=%s x%d", o.ID, o.Barcode, o.Qty, o.Unit, o.Multiplier))
	writeJSON(w, http.StatusOK, map[string]interface{}{"override": o})
}

// HandleDeletePackOverride serves DELETE /api/v1/competitors/pack-overrides/{id}.
func (h *UnitIndexHandler) HandleDeletePackOverride(w http.ResponseWriter, r *http.Request) {
	c, ok := tmWriteClaims(w, r)
	if !ok {
		return
	}
	if !tmWriteRoles[c.Role] {
		writeErr(w, http.StatusForbidden, "دورك لا يسمح بتعديل أحجام العبوات")
		return
	}
	if h.overrides == nil {
		writeErr(w, http.StatusServiceUnavailable, "حفظ أحجام العبوات غير متاح حاليًا")
		return
	}
	id := strings.TrimSpace(r.PathValue("id"))
	if err := h.overrides.DeleteSkuPackOverride(r.Context(), c.TenantID, id); err != nil {
		if errors.Is(err, firestore.ErrSkuPackOverrideNotFound) {
			writeErr(w, http.StatusNotFound, "حجم العبوة المعدل غير موجود")
			return
		}
		writeErr(w, http.StatusInternalServerError, "تعذر حذف حجم العبوة")
		return
	}
	h.recordAudit(r, c, "DELETE_SKU_PACK_OVERRIDE", id)
	writeJSON(w, http.StatusOK, map[string]interface{}{"deleted": id})
}

func firstNonEmptyStr(vals ...string) string {
	for _, v := range vals {
		if v != "" {
			return v
		}
	}
	return ""
}
