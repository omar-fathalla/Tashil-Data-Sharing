package handlers

import (
	"encoding/json"
	"net/http"
	"strings"

	"github.com/tashil/data-sharing/backend/internal/domain"
	"github.com/tashil/data-sharing/backend/internal/middleware"
	"github.com/tashil/data-sharing/backend/internal/service/firestore"
)

// StoreHandler provides store and tenant master metadata.
type StoreHandler struct {
	fsRepo firestore.Repository
}

// NewStoreHandler constructs a StoreHandler.
func NewStoreHandler(fsRepo firestore.Repository) *StoreHandler {
	return &StoreHandler{fsRepo: fsRepo}
}

// HandleGetStores serves GET /api/v1/stores.
func (h *StoreHandler) HandleGetStores(w http.ResponseWriter, r *http.Request) {
	tenantID, err := middleware.EnforceTenantRLS(r)
	if err != nil {
		http.Error(w, `{"error":"unauthorized tenant context"}`, http.StatusUnauthorized)
		return
	}

	scopeChain, scopeRegion, ok := readScope(w, r)
	if !ok {
		return
	}

	stores, err := h.fsRepo.GetStoresByTenant(r.Context(), tenantID)
	if err != nil {
		http.Error(w, `{"error":"failed to get stores"}`, http.StatusInternalServerError)
		return
	}
	if scopeChain != "" || scopeRegion != "" {
		memo := regionMemo{}
		kept := make([]domain.Store, 0, len(stores))
		for _, st := range stores {
			if scopeChain != "" && !sameChain(st.Chain, scopeChain) {
				continue
			}
			if scopeRegion != "" && memo.sellOut(st.ID, st.BranchName) != scopeRegion {
				continue
			}
			kept = append(kept, st)
		}
		stores = kept
	}

	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(map[string]interface{}{
		"stores": stores,
		"count":  len(stores),
	})
}

// HandleGetTenants serves GET /api/v1/tenants. Only a super admin (by token, not simulation) sees
// every tenant; everyone else sees their own.
func (h *StoreHandler) HandleGetTenants(w http.ResponseWriter, r *http.Request) {
	claims, ok := middleware.WriteClaims(r.Context())
	if !ok || claims == nil {
		http.Error(w, `{"error":"unauthorized tenant context"}`, http.StatusUnauthorized)
		return
	}
	tenants, err := h.fsRepo.ListTenants(r.Context())
	if err != nil {
		http.Error(w, `{"error":"failed to list tenants"}`, http.StatusInternalServerError)
		return
	}
	if claims.Role != domain.RoleSuperAdmin {
		own := make([]domain.Tenant, 0, 1)
		for _, t := range tenants {
			if strings.EqualFold(t.ID, claims.TenantID) || strings.EqualFold(t.Code, claims.TenantID) {
				own = append(own, t)
			}
		}
		tenants = own
	}

	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(tenants)
}

// HandleGetBatches serves GET /api/v1/batches.
func (h *StoreHandler) HandleGetBatches(w http.ResponseWriter, r *http.Request) {
	tenantID, err := middleware.EnforceTenantRLS(r)
	if err != nil {
		http.Error(w, `{"error":"unauthorized tenant context"}`, http.StatusUnauthorized)
		return
	}

	scopeChain, scopeRegion, ok := readScope(w, r)
	if !ok {
		return
	}
	// Upload batches are whole files with no region split.
	if scopeRegion != "" {
		writeErr(w, http.StatusForbidden, scopedRoleDenyMsg)
		return
	}

	batches, err := h.fsRepo.ListIngestionBatches(r.Context(), tenantID)
	if err != nil {
		http.Error(w, `{"error":"failed to list batches"}`, http.StatusInternalServerError)
		return
	}
	if scopeChain != "" {
		kept := make([]domain.IngestionBatch, 0, len(batches))
		for _, b := range batches {
			if sameChain(b.RetailerDetected, scopeChain) {
				kept = append(kept, b)
			}
		}
		batches = kept
	}

	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(batches)
}
