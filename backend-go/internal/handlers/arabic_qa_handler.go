package handlers

import (
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"strings"

	"github.com/tashil/data-sharing/backend/internal/middleware"
	"github.com/tashil/data-sharing/backend/internal/service/arabicqa"
)

const maxChatRequestBodyBytes = 2 << 20 // 2 MiB safety cap on JSON request bodies

// ArabicQAHandler serves Phase C Arabic Q&A and the OOS BigQuery data-chat reports API.
type ArabicQAHandler struct {
	svc *arabicqa.Service
}

// NewArabicQAHandler wires the Arabic Q&A / OOS data-chat service.
func NewArabicQAHandler(svc *arabicqa.Service) *ArabicQAHandler {
	return &ArabicQAHandler{svc: svc}
}

type askRequest struct {
	Question string `json:"question"`
}

// HandleAsk serves POST /api/v1/analytics/ask (legacy Phase C endpoint, preserved intact).
func (h *ArabicQAHandler) HandleAsk(w http.ResponseWriter, r *http.Request) {
	tenantID, err := middleware.EnforceTenantRLS(r)
	if err != nil {
		writeErr(w, http.StatusUnauthorized, "unauthorized tenant context")
		return
	}
	if rejectScopedRoles(w, r) {
		return
	}
	if h.svc == nil {
		writeErr(w, http.StatusServiceUnavailable, "خدمة الأسئلة العربية مش متاحة")
		return
	}
	var req askRequest
	if err := json.NewDecoder(io.LimitReader(r.Body, maxChatRequestBodyBytes)).Decode(&req); err != nil || strings.TrimSpace(req.Question) == "" {
		writeErr(w, http.StatusBadRequest, "question مطلوب (سؤال بالعربي)")
		return
	}
	ans, err := h.svc.Ask(r.Context(), tenantID, req.Question)
	if err != nil {
		writeErr(w, http.StatusBadRequest, err.Error())
		return
	}
	writeJSON(w, http.StatusOK, ans)
}

// HandleCapabilities serves GET /api/v1/analytics/ask/capabilities (preserved intact).
func (h *ArabicQAHandler) HandleCapabilities(w http.ResponseWriter, r *http.Request) {
	if _, err := middleware.EnforceTenantRLS(r); err != nil {
		writeErr(w, http.StatusUnauthorized, "unauthorized tenant context")
		return
	}
	caps := arabicqa.Capabilities()
	writeJSON(w, http.StatusOK, map[string]interface{}{
		"capabilities": caps,
		"count":        len(caps),
		"read_only":    true,
		"note_ar":      "الأسئلة مسموحة على بيانات المستأجر فقط — مفيش كتابة على BigQuery ولا SQL حر.",
	})
}

// chatIdentity extracts the verified (tenantID, userID) pair from JWT claims.
// Uses WriteClaims so user_id always comes from the verified token (never spoofable via headers).
func chatIdentity(w http.ResponseWriter, r *http.Request) (tenantID, userID string, ok bool) {
	tID, err := middleware.EnforceTenantRLS(r)
	if err != nil {
		writeErr(w, http.StatusUnauthorized, "unauthorized tenant context")
		return "", "", false
	}
	claims, hasClaims := middleware.WriteClaims(r.Context())
	if !hasClaims || claims == nil || strings.TrimSpace(claims.UserID) == "" {
		writeErr(w, http.StatusUnauthorized, "verified user identity required")
		return "", "", false
	}
	if middleware.IsSystemTenant(tID) {
		writeErr(w, http.StatusBadRequest, "يجب اختيار مستأجر محدد عبر X-Tenant-ID قبل استخدام المحادثة")
		return "", "", false
	}
	return tID, strings.TrimSpace(claims.UserID), true
}

func writeChatServiceError(w http.ResponseWriter, err error) {
	var qErr *arabicqa.QuotaExceededError
	if errors.As(err, &qErr) {
		writeJSON(w, http.StatusTooManyRequests, map[string]interface{}{
			"error": qErr.Error(),
			"code":  "daily_quota_exceeded",
			"quota": qErr.Quota,
		})
		return
	}
	if errors.Is(err, arabicqa.ErrSavedReportNotFound) {
		writeErr(w, http.StatusNotFound, err.Error())
		return
	}
	if errors.Is(err, arabicqa.ErrSavedReportTooLarge) {
		writeErr(w, http.StatusRequestEntityTooLarge, err.Error())
		return
	}
	// 502, not 503: the web chat client treats 503 on /oos-chat/* as "chat switched off" and hides the
	// workspace, while 502 is shown as a retryable error with this message.
	if errors.Is(err, arabicqa.ErrDataServiceUnavailable) {
		writeJSON(w, http.StatusBadGateway, map[string]interface{}{
			"error": arabicqa.ErrDataServiceUnavailable.Error(),
			"code":  "data_source_unavailable",
		})
		return
	}
	writeErr(w, http.StatusBadRequest, err.Error())
}

// HandleOOSChatAsk serves POST /api/v1/analytics/oos-chat/ask
func (h *ArabicQAHandler) HandleOOSChatAsk(w http.ResponseWriter, r *http.Request) {
	tenantID, userID, ok := chatIdentity(w, r)
	if !ok {
		return
	}
	if rejectScopedRoles(w, r) {
		return
	}
	if h.svc == nil {
		writeErr(w, http.StatusServiceUnavailable, "خدمة محادثة البيانات غير متاحة حاليًا")
		return
	}
	var req askRequest
	if err := json.NewDecoder(io.LimitReader(r.Body, maxChatRequestBodyBytes)).Decode(&req); err != nil || strings.TrimSpace(req.Question) == "" {
		writeErr(w, http.StatusBadRequest, "question مطلوب")
		return
	}
	rep, _, err := h.svc.AskReport(r.Context(), arabicqa.AskReportInput{
		TenantID: tenantID,
		UserID:   userID,
		Question: req.Question,
	})
	if err != nil {
		writeChatServiceError(w, err)
		return
	}
	writeJSON(w, http.StatusOK, rep)
}

// HandleOOSChatTools serves GET /api/v1/analytics/oos-chat/tools
func (h *ArabicQAHandler) HandleOOSChatTools(w http.ResponseWriter, r *http.Request) {
	if _, err := middleware.EnforceTenantRLS(r); err != nil {
		writeErr(w, http.StatusUnauthorized, "unauthorized tenant context")
		return
	}
	tools := arabicqa.ToolCatalog()
	writeJSON(w, http.StatusOK, map[string]interface{}{
		"tools":                   tools,
		"count":                   len(tools),
		"read_only":               true,
		"default_model":           arabicqa.DefaultChatModel,
		"bq_dataset":              "tashil_analytics",
		"bq_location":             arabicqa.DefaultChatBQLocation,
		"target_service_account":  arabicqa.DefaultChatReadOnlyServiceAccount,
		"daily_question_cap":      arabicqa.DefaultDailyQuestionCap,
		"number_formatting":       "western_digits_server_injected",
	})
}

// HandleOOSChatQuota serves GET /api/v1/analytics/oos-chat/quota
func (h *ArabicQAHandler) HandleOOSChatQuota(w http.ResponseWriter, r *http.Request) {
	tenantID, userID, ok := chatIdentity(w, r)
	if !ok {
		return
	}
	if h.svc == nil {
		writeErr(w, http.StatusServiceUnavailable, "خدمة محادثة البيانات غير متاحة حاليًا")
		return
	}
	quota, err := h.svc.GetQuota(r.Context(), tenantID, userID)
	if err != nil {
		writeChatServiceError(w, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]interface{}{
		"quota": quota,
	})
}

// HandleListSavedReports serves GET /api/v1/analytics/oos-chat/reports
func (h *ArabicQAHandler) HandleListSavedReports(w http.ResponseWriter, r *http.Request) {
	tenantID, userID, ok := chatIdentity(w, r)
	if !ok {
		return
	}
	if rejectScopedRoles(w, r) {
		return
	}
	if h.svc == nil {
		writeErr(w, http.StatusServiceUnavailable, "خدمة محادثة البيانات غير متاحة حاليًا")
		return
	}
	items, err := h.svc.ListSavedReports(r.Context(), tenantID, userID)
	if err != nil {
		writeChatServiceError(w, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]interface{}{
		"reports": items,
		"count":   len(items),
	})
}

// HandleCreateSavedReport serves POST /api/v1/analytics/oos-chat/reports
func (h *ArabicQAHandler) HandleCreateSavedReport(w http.ResponseWriter, r *http.Request) {
	tenantID, userID, ok := chatIdentity(w, r)
	if !ok {
		return
	}
	if rejectScopedRoles(w, r) {
		return
	}
	if h.svc == nil {
		writeErr(w, http.StatusServiceUnavailable, "خدمة محادثة البيانات غير متاحة حاليًا")
		return
	}
	var in arabicqa.CreateSavedReportInput
	if err := json.NewDecoder(io.LimitReader(r.Body, maxChatRequestBodyBytes)).Decode(&in); err != nil {
		writeErr(w, http.StatusBadRequest, "صيغة الطلب غير صالحة")
		return
	}
	saved, err := h.svc.CreateSavedReport(r.Context(), tenantID, userID, in)
	if err != nil {
		writeChatServiceError(w, err)
		return
	}
	writeJSON(w, http.StatusCreated, saved)
}

// HandleGetSavedReport serves GET /api/v1/analytics/oos-chat/reports/{id}
func (h *ArabicQAHandler) HandleGetSavedReport(w http.ResponseWriter, r *http.Request) {
	tenantID, userID, ok := chatIdentity(w, r)
	if !ok {
		return
	}
	if rejectScopedRoles(w, r) {
		return
	}
	if h.svc == nil {
		writeErr(w, http.StatusServiceUnavailable, "خدمة محادثة البيانات غير متاحة حاليًا")
		return
	}
	reportID := strings.TrimSpace(r.PathValue("id"))
	saved, err := h.svc.GetSavedReport(r.Context(), tenantID, userID, reportID)
	if err != nil {
		writeChatServiceError(w, err)
		return
	}
	writeJSON(w, http.StatusOK, saved)
}

type updateSavedReportRequest struct {
	TitleAR *string            `json:"title_ar,omitempty"`
	Pinned  *bool              `json:"pinned,omitempty"`
	Mode    *arabicqa.SaveMode `json:"mode,omitempty"`
}

// HandleUpdateSavedReport serves PATCH/PUT /api/v1/analytics/oos-chat/reports/{id}
func (h *ArabicQAHandler) HandleUpdateSavedReport(w http.ResponseWriter, r *http.Request) {
	tenantID, userID, ok := chatIdentity(w, r)
	if !ok {
		return
	}
	if h.svc == nil {
		writeErr(w, http.StatusServiceUnavailable, "خدمة محادثة البيانات غير متاحة حاليًا")
		return
	}
	reportID := strings.TrimSpace(r.PathValue("id"))
	var req updateSavedReportRequest
	if err := json.NewDecoder(io.LimitReader(r.Body, maxChatRequestBodyBytes)).Decode(&req); err != nil {
		writeErr(w, http.StatusBadRequest, "صيغة الطلب غير صالحة")
		return
	}
	if req.TitleAR == nil && req.Pinned == nil && req.Mode == nil {
		writeErr(w, http.StatusBadRequest, "لا توجد حقول للتحديث (title_ar أو pinned أو mode)")
		return
	}
	updated, err := h.svc.UpdateSavedReport(r.Context(), tenantID, userID, reportID, arabicqa.SavedReportPatch{
		TitleAR: req.TitleAR,
		Pinned:  req.Pinned,
		Mode:    req.Mode,
	})
	if err != nil {
		writeChatServiceError(w, err)
		return
	}
	writeJSON(w, http.StatusOK, updated)
}

// HandleDeleteSavedReport serves DELETE /api/v1/analytics/oos-chat/reports/{id}
func (h *ArabicQAHandler) HandleDeleteSavedReport(w http.ResponseWriter, r *http.Request) {
	tenantID, userID, ok := chatIdentity(w, r)
	if !ok {
		return
	}
	if h.svc == nil {
		writeErr(w, http.StatusServiceUnavailable, "خدمة محادثة البيانات غير متاحة حاليًا")
		return
	}
	reportID := strings.TrimSpace(r.PathValue("id"))
	if err := h.svc.DeleteSavedReport(r.Context(), tenantID, userID, reportID); err != nil {
		writeChatServiceError(w, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]interface{}{
		"deleted": true,
		"id":      reportID,
	})
}

// HandleRerunSavedReport serves POST /api/v1/analytics/oos-chat/reports/{id}/rerun
func (h *ArabicQAHandler) HandleRerunSavedReport(w http.ResponseWriter, r *http.Request) {
	tenantID, userID, ok := chatIdentity(w, r)
	if !ok {
		return
	}
	if rejectScopedRoles(w, r) {
		return
	}
	if h.svc == nil {
		writeErr(w, http.StatusServiceUnavailable, "خدمة محادثة البيانات غير متاحة حاليًا")
		return
	}
	reportID := strings.TrimSpace(r.PathValue("id"))
	updated, _, err := h.svc.RerunSavedReport(r.Context(), tenantID, userID, reportID)
	if err != nil {
		writeChatServiceError(w, err)
		return
	}
	writeJSON(w, http.StatusOK, updated)
}
