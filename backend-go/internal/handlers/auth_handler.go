package handlers

import (
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"strings"
	"sync"
	"time"
	"unicode/utf8"

	"github.com/tashil/data-sharing/backend/internal/config"
	"github.com/tashil/data-sharing/backend/internal/domain"
	"github.com/tashil/data-sharing/backend/internal/middleware"
	"github.com/tashil/data-sharing/backend/internal/security"
	"github.com/tashil/data-sharing/backend/internal/service/firestore"
)

// Generic forgot-password acknowledgement — identical for known and unknown emails
// so responses never enumerate accounts or leak reset tokens.
const forgotPasswordAckMessage = "إذا كان البريد مسجلاً، فسيتم إرسال رابط استعادة كلمة المرور"

const (
	authLoginRateLimitMsg  = "تم تجاوز عدد محاولات تسجيل الدخول. حاول مرة أخرى لاحقاً"
	authForgotRateLimitMsg = "تم تجاوز عدد طلبات استعادة كلمة المرور. حاول مرة أخرى لاحقاً"

	authLoginMaxAttempts  = 10
	authLoginWindow       = time.Minute
	authForgotMaxAttempts = 5
	authForgotWindow      = 15 * time.Minute

	authTokenTTL           = 24 * time.Hour
	authRememberMeTokenTTL = 30 * 24 * time.Hour
)

// loginTokenTTL is the JWT lifetime for a login: 30 days with "Remember Me", else 24 hours.
func loginTokenTTL(rememberMe bool) time.Duration {
	if rememberMe {
		return authRememberMeTokenTTL
	}
	return authTokenTTL
}

// AuthHandler coordinates authentication and password recovery endpoints.
// Rate-limit maps are in-memory only (acceptable while Cloud Run maxScale=1).
type AuthHandler struct {
	fsRepo firestore.Repository
	authMW *middleware.AuthMiddleware
	// publicBaseURL is the web app origin used for portal links (config PUBLIC_BASE_URL).
	publicBaseURL string

	rateMu     sync.Mutex
	loginHits  map[string][]time.Time // failed logins only: IP|email → timestamps
	forgotHits map[string][]time.Time
}

// NewAuthHandler constructs an AuthHandler.
func NewAuthHandler(fsRepo firestore.Repository, authMW *middleware.AuthMiddleware) *AuthHandler {
	return &AuthHandler{
		fsRepo:        fsRepo,
		authMW:        authMW,
		publicBaseURL: config.DefaultPublicBaseURL,
		loginHits:     make(map[string][]time.Time),
		forgotHits:    make(map[string][]time.Time),
	}
}

// WithPublicBaseURL sets the web app origin used for portal links in the login response.
func (h *AuthHandler) WithPublicBaseURL(baseURL string) *AuthHandler {
	h.publicBaseURL = config.PublicBaseURL(baseURL)
	return h
}

// tokenClaimsFor builds the JWT claims of a stored user.
func tokenClaimsFor(user *domain.TenantUser) domain.UserClaims {
	c := domain.UserClaims{
		UserID:         user.UserID,
		TenantID:       user.TenantID,
		Email:          user.Email,
		Role:           user.Role,
		Name:           user.FullName,
		RoleDisplayAr:  user.RoleDisplayAr,
		AssignedChain:  user.AssignedChain,
		AssignedRegion: user.AssignedRegion,
	}
	if !user.PasswordChangedAt.IsZero() {
		c.PasswordChangedAtMs = user.PasswordChangedAt.UnixMilli()
	}
	return c
}

// pruneRateLocked drops expired hits and returns the remaining count for key.
// Caller must hold h.rateMu.
func (h *AuthHandler) pruneRateLocked(bucket map[string][]time.Time, key string, window time.Duration) int {
	now := time.Now()
	cutoff := now.Add(-window)
	kept := bucket[key][:0]
	for _, t := range bucket[key] {
		if t.After(cutoff) {
			kept = append(kept, t)
		}
	}
	bucket[key] = kept
	return len(kept)
}

func (h *AuthHandler) isRateLimited(bucket map[string][]time.Time, key string, max int, window time.Duration) bool {
	h.rateMu.Lock()
	defer h.rateMu.Unlock()
	return h.pruneRateLocked(bucket, key, window) >= max
}

func (h *AuthHandler) recordRateHit(bucket map[string][]time.Time, key string, window time.Duration) {
	h.rateMu.Lock()
	defer h.rateMu.Unlock()
	_ = h.pruneRateLocked(bucket, key, window)
	bucket[key] = append(bucket[key], time.Now())
}

// allowRate records a hit unless the key is already at the limit (used for forgot-password).
func (h *AuthHandler) allowRate(bucket map[string][]time.Time, key string, max int, window time.Duration) bool {
	h.rateMu.Lock()
	defer h.rateMu.Unlock()
	if h.pruneRateLocked(bucket, key, window) >= max {
		return false
	}
	bucket[key] = append(bucket[key], time.Now())
	return true
}

// authRateKey uses extractRequestIP (X-Forwarded-For leftmost hop — Cloud Run/GFE
// and Firebase Hosting populate this with the client IP) plus a normalized email.
func authRateKey(r *http.Request, email string) string {
	ip := extractRequestIP(r)
	email = strings.ToLower(strings.TrimSpace(email))
	if email == "" {
		return ip
	}
	return ip + "|" + email
}

// HandleLogin serves POST /api/v1/auth/login.
func (h *AuthHandler) HandleLogin(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		http.Error(w, `{"error":"method not allowed"}`, http.StatusMethodNotAllowed)
		return
	}

	// Refresh before credential check so peer password/Active changes converge
	// (single-instance stopgap still applies; see docs/DEPLOY.md).
	if err := h.fsRepo.EnsureAuthUsersFresh(r.Context()); err != nil {
		http.Error(w, `{"error":"authentication service unavailable"}`, http.StatusServiceUnavailable)
		return
	}

	var req domain.LoginRequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		http.Error(w, `{"error":"invalid request body"}`, http.StatusBadRequest)
		return
	}

	if req.Email == "" || req.Password == "" {
		http.Error(w, `{"error":"email and password are required"}`, http.StatusBadRequest)
		return
	}

	rateKey := authRateKey(r, req.Email)
	if h.isRateLimited(h.loginHits, rateKey, authLoginMaxAttempts, authLoginWindow) {
		writeErr(w, http.StatusTooManyRequests, authLoginRateLimitMsg)
		return
	}

	recordLoginFailure := func() {
		h.recordRateHit(h.loginHits, rateKey, authLoginWindow)
	}

	user, err := h.fsRepo.GetUserByEmail(r.Context(), req.TenantID, req.Email)
	if err != nil {
		recordLoginFailure()
		http.Error(w, `{"error":"invalid credentials or unassigned company"}`, http.StatusUnauthorized)
		return
	}

	if !user.Active {
		recordLoginFailure()
		http.Error(w, `{"error":"account is deactivated"}`, http.StatusForbidden)
		return
	}

	if !security.CheckPassword(req.Password, user.PasswordHash) {
		recordLoginFailure()
		http.Error(w, `{"error":"invalid credentials"}`, http.StatusUnauthorized)
		return
	}

	// Update last login
	now := time.Now()
	user.LastLogin = now
	_ = h.fsRepo.SaveUser(r.Context(), user)

	// Record enterprise audit log for successful login
	_ = h.fsRepo.SaveAuditLog(r.Context(), &domain.AuditLogEntry{
		TenantID:  normalizeAuditTenantID(user.TenantID),
		UserID:    user.UserID,
		UserEmail: user.Email,
		UserRole:  string(user.Role),
		Action:    "AUTH_LOGIN",
		Resource:  "auth/login",
		Details:   fmt.Sprintf("تسجيل دخول ناجح للمستخدم %s (%s)", user.FullName, user.Email),
		IPAddress: extractRequestIP(r),
		Status:    "SUCCESS",
		CreatedAt: now,
	})

	// Fetch tenant profile (or system profile for Super Admin)
	var tenantProfile domain.TenantProfile
	if user.Role == domain.RoleSuperAdmin {
		tenantProfile = domain.TenantProfile{
			TenantID:       "system",
			DisplayName:    "لوحة الإدارة العليا (Super Admin)",
			Slug:           "admin",
			PortalURL:      strings.TrimRight(h.publicBaseURL, "/") + "/admin",
			BrandSeedColor: "#0F172A",
			AdminEmail:     user.Email,
			ActiveChains:   []string{"carrefour", "fathalla", "gomla", "spinneys"},
			CreatedAt:      user.CreatedAt,
		}
	} else {
		tp, err := h.fsRepo.GetTenantProfile(r.Context(), user.TenantID)
		if err == nil && tp != nil {
			tenantProfile = *tp
		} else {
			tenantProfile = domain.TenantProfile{
				TenantID:       user.TenantID,
				DisplayName:    user.FullName,
				Slug:           user.TenantID,
				PortalURL:      domain.TenantPortalURL(h.publicBaseURL, user.TenantID),
				BrandSeedColor: "#35A211",
				AdminEmail:     user.Email,
			}
		}
	}

	// Issue JWT token with claims
	tokenStr, err := h.authMW.GenerateToken(tokenClaimsFor(user), loginTokenTTL(req.RememberMe))

	if err != nil {
		http.Error(w, `{"error":"failed to generate access token"}`, http.StatusInternalServerError)
		return
	}

	resp := domain.LoginResponse{
		Token:  tokenStr,
		User:   *user,
		Tenant: tenantProfile,
	}

	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(resp)
}

// HandleForgotPassword serves POST /api/v1/auth/forgot-password.
// Always returns the same generic 200 body; never returns the reset token.
// Token is stored server-side for the reset-password endpoint (email OOB when wired).
func (h *AuthHandler) HandleMe(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet && r.Method != http.MethodHead {
		http.Error(w, `{"error":"method not allowed"}`, http.StatusMethodNotAllowed)
		return
	}
	claims, ok := middleware.GetUserClaims(r.Context())
	if !ok || claims == nil {
		http.Error(w, `{"error":"unauthorized"}`, http.StatusUnauthorized)
		return
	}
	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(map[string]string{
		"user_id":   claims.UserID,
		"tenant_id": claims.TenantID,
		"email":     claims.Email,
		"role":      string(claims.Role),
	})
}

func (h *AuthHandler) HandleForgotPassword(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		http.Error(w, `{"error":"method not allowed"}`, http.StatusMethodNotAllowed)
		return
	}

	var req domain.ForgotPasswordRequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		http.Error(w, `{"error":"invalid request body"}`, http.StatusBadRequest)
		return
	}

	if req.Email == "" {
		http.Error(w, `{"error":"email is required"}`, http.StatusBadRequest)
		return
	}

	if !h.allowRate(h.forgotHits, authRateKey(r, req.Email), authForgotMaxAttempts, authForgotWindow) {
		writeErr(w, http.StatusTooManyRequests, authForgotRateLimitMsg)
		return
	}

	writeForgotAck := func() {
		w.Header().Set("Content-Type", "application/json")
		w.WriteHeader(http.StatusOK)
		_ = json.NewEncoder(w).Encode(domain.ForgotPasswordResponse{
			Message: forgotPasswordAckMessage,
		})
	}

	user, err := h.fsRepo.GetUserByEmail(r.Context(), req.TenantID, req.Email)
	if err != nil {
		writeForgotAck()
		return
	}

	resetToken := security.GenerateResetToken()
	expiry := time.Now().Add(1 * time.Hour)

	// Store server-side only. Deliver via email when an outbound mail channel exists;
	// never put the token in the HTTP response.
	if err := h.fsRepo.SetUserResetToken(r.Context(), user.UserID, resetToken, expiry); err != nil {
		// Do not reveal whether the account exists; still return the generic ack.
		writeForgotAck()
		return
	}

	writeForgotAck()
}

// HandleResetPassword serves POST /api/v1/auth/reset-password.
func (h *AuthHandler) HandleResetPassword(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		http.Error(w, `{"error":"method not allowed"}`, http.StatusMethodNotAllowed)
		return
	}

	var req domain.ResetPasswordRequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		http.Error(w, `{"error":"invalid request body"}`, http.StatusBadRequest)
		return
	}

	if req.Token == "" || req.NewPassword == "" {
		http.Error(w, `{"error":"token and new_password are required"}`, http.StatusBadRequest)
		return
	}

	if len(req.NewPassword) < 8 {
		http.Error(w, `{"error":"password must be at least 8 characters long"}`, http.StatusBadRequest)
		return
	}

	user, err := h.fsRepo.GetUserByResetToken(r.Context(), req.Token)
	if err != nil {
		http.Error(w, `{"error":"invalid or expired reset token"}`, http.StatusBadRequest)
		return
	}

	hash, err := security.HashPassword(req.NewPassword)
	if err != nil {
		http.Error(w, `{"error":"failed to process password"}`, http.StatusInternalServerError)
		return
	}

	if err := h.fsRepo.UpdateUserPassword(r.Context(), user.UserID, hash); err != nil {
		http.Error(w, `{"error":"failed to update password"}`, http.StatusInternalServerError)
		return
	}

	_ = h.fsRepo.SaveAuditLog(r.Context(), &domain.AuditLogEntry{
		TenantID:  normalizeAuditTenantID(user.TenantID),
		UserID:    user.UserID,
		UserEmail: user.Email,
		UserRole:  string(user.Role),
		Action:    "PASSWORD_RESET",
		Resource:  "auth/reset-password",
		Details:   fmt.Sprintf("استعادة وتحديث كلمة المرور للمستخدم %s", user.Email),
		IPAddress: extractRequestIP(r),
		Status:    "SUCCESS",
		CreatedAt: time.Now(),
	})

	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(domain.ResetPasswordResponse{
		Message: "تم تحديث كلمة المرور بنجاح، يمكنك الآن تسجيل الدخول",
	})
}

// HandleChangePassword serves POST /api/v1/auth/change-password.
func (h *AuthHandler) HandleChangePassword(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		http.Error(w, `{"error":"method not allowed"}`, http.StatusMethodNotAllowed)
		return
	}

	claims, ok := middleware.GetUserClaims(r.Context())
	if !ok || claims == nil {
		http.Error(w, `{"error":"unauthorized"}`, http.StatusUnauthorized)
		return
	}

	var req domain.ChangePasswordRequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		http.Error(w, `{"error":"invalid request body"}`, http.StatusBadRequest)
		return
	}

	if req.OldPassword == "" || req.NewPassword == "" {
		http.Error(w, `{"error":"old_password and new_password are required"}`, http.StatusBadRequest)
		return
	}

	if len(req.NewPassword) < 8 {
		http.Error(w, `{"error":"new password must be at least 8 characters long"}`, http.StatusBadRequest)
		return
	}

	user, err := h.fsRepo.GetUserByID(r.Context(), claims.UserID)
	if err != nil {
		http.Error(w, `{"error":"user not found"}`, http.StatusNotFound)
		return
	}

	if !security.CheckPassword(req.OldPassword, user.PasswordHash) {
		http.Error(w, `{"error":"كلمة المرور الحالية غير صحيحة"}`, http.StatusBadRequest)
		return
	}

	newHash, err := security.HashPassword(req.NewPassword)
	if err != nil {
		http.Error(w, `{"error":"failed to process new password"}`, http.StatusInternalServerError)
		return
	}

	if err := h.fsRepo.UpdateUserPassword(r.Context(), user.UserID, newHash); err != nil {
		http.Error(w, `{"error":"failed to update password"}`, http.StatusInternalServerError)
		return
	}

	_ = h.fsRepo.SaveAuditLog(r.Context(), &domain.AuditLogEntry{
		TenantID:  normalizeAuditTenantID(user.TenantID),
		UserID:    user.UserID,
		UserEmail: user.Email,
		UserRole:  string(user.Role),
		Action:    "PASSWORD_CHANGE",
		Resource:  "auth/change-password",
		Details:   fmt.Sprintf("تغيير كلمة المرور للمستخدم %s", user.Email),
		IPAddress: extractRequestIP(r),
		Status:    "SUCCESS",
		CreatedAt: time.Now(),
	})

	w.Header().Set("Content-Type", "application/json")
	// Older tokens (including the one on this request) stop working now, so hand back a fresh one.
	resp := domain.ChangePasswordResponse{Message: "تم تعديل كلمة المرور بنجاح"}
	if updated, err := h.fsRepo.GetUserByID(r.Context(), user.UserID); err == nil && updated != nil {
		if tok, err := h.authMW.GenerateToken(tokenClaimsFor(updated), authTokenTTL); err == nil {
			resp.Token = tok
		}
	}
	_ = json.NewEncoder(w).Encode(resp)
}

const (
	minProfileNameRunes = 2
	maxProfileNameRunes = 80
)

// HandleUpdateMe serves PUT /api/v1/me: the signed-in user changes their own display name.
// It acts on the token's own user (never a simulated identity).
func (h *AuthHandler) HandleUpdateMe(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPut {
		http.Error(w, `{"error":"method not allowed"}`, http.StatusMethodNotAllowed)
		return
	}
	claims, ok := middleware.GetVerifiedClaims(r.Context())
	if !ok || claims == nil || strings.TrimSpace(claims.UserID) == "" {
		writeErr(w, http.StatusUnauthorized, "unauthorized")
		return
	}
	var req domain.UpdateMeRequest
	if err := json.NewDecoder(io.LimitReader(r.Body, 16<<10)).Decode(&req); err != nil {
		writeErr(w, http.StatusBadRequest, "invalid request body")
		return
	}
	name := strings.Join(strings.Fields(req.FullName), " ")
	if n := utf8.RuneCountInString(name); n < minProfileNameRunes || n > maxProfileNameRunes {
		writeErr(w, http.StatusBadRequest, fmt.Sprintf("الاسم لازم يكون من %d لـ %d حرف", minProfileNameRunes, maxProfileNameRunes))
		return
	}
	user, err := h.fsRepo.GetUserByID(r.Context(), claims.UserID)
	if err != nil || user == nil {
		writeErr(w, http.StatusNotFound, "user not found")
		return
	}
	previous := user.FullName
	user.FullName = name
	if err := h.fsRepo.SaveUser(r.Context(), user); err != nil {
		writeErr(w, http.StatusInternalServerError, "failed to update profile")
		return
	}
	_ = h.fsRepo.SaveAuditLog(r.Context(), &domain.AuditLogEntry{
		TenantID:  normalizeAuditTenantID(user.TenantID),
		UserID:    user.UserID,
		UserEmail: user.Email,
		UserRole:  string(user.Role),
		Action:    "PROFILE_UPDATE",
		Resource:  "me",
		Details:   fmt.Sprintf("تعديل الاسم من «%s» إلى «%s»", previous, name),
		IPAddress: extractRequestIP(r),
		Status:    "SUCCESS",
		CreatedAt: time.Now(),
	})
	writeJSON(w, http.StatusOK, map[string]interface{}{"user": user})
}
