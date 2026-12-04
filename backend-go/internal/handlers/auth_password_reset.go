package handlers

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log"
	"net/http"
	"net/mail"
	"strings"
	"time"

	"github.com/tashil/data-sharing/backend/internal/domain"
	"github.com/tashil/data-sharing/backend/internal/security"
	"github.com/tashil/data-sharing/backend/internal/service/firestore"
	"github.com/tashil/data-sharing/backend/internal/service/mailer"
)

// PasswordResetTTL is how long an emailed reset link stays valid.
const PasswordResetTTL = 30 * time.Minute

// adminPortalSlug is the portal value for the Super Admin (returns to /admin after a reset).
const adminPortalSlug = "admin"

const (
	resetTokenInvalidMsg = "رابط إعادة التعيين غير صالح أو تم استخدامه من قبل"
	resetTokenExpiredMsg = "انتهت صلاحية رابط إعادة التعيين. اطلب رابطاً جديداً"
	resetWeakPasswordMsg = "كلمة المرور يجب أن تكون 8 أحرف على الأقل وتحتوي على حرف ورقم"
	resetTooLongMsg      = "كلمة المرور طويلة جداً (الحد الأقصى 72 بايت)"
	resetSuccessMsg      = "تم تحديث كلمة المرور بنجاح، يمكنك الآن تسجيل الدخول"
)

// Machine-readable codes returned with reset-password errors.
const (
	resetCodeInvalid     = "token_invalid"
	resetCodeExpired     = "token_expired"
	resetCodeWeak        = "weak_password"
	resetCodeMissing     = "missing_fields"
	resetCodeRateLimited = "rate_limited"
)

// rejectWeakPassword writes the 400 for a password that breaks the policy (min 8, a letter, a
// number) and returns false; it returns true, writing nothing, when the password is acceptable.
func rejectWeakPassword(w http.ResponseWriter, password string) bool {
	switch security.ValidatePasswordPolicy(password) {
	case "":
		return true
	case security.PasswordTooLong:
		writeCodedErr(w, http.StatusBadRequest, resetTooLongMsg, resetCodeWeak)
	default:
		writeCodedErr(w, http.StatusBadRequest, resetWeakPasswordMsg, resetCodeWeak)
	}
	return false
}

func writeCodedErr(w http.ResponseWriter, status int, msg, code string) {
	writeJSON(w, status, map[string]string{"error": msg, "code": code})
}

// plausibleEmail is a cheap shape check (it says nothing about whether the account exists).
func plausibleEmail(email string) bool {
	if len(email) > 254 || strings.ContainsAny(email, "\r\n") {
		return false
	}
	addr, err := mail.ParseAddress(email)
	return err == nil && addr.Address == email
}

// portalSlugFor is the portal a user returns to after a reset: "admin" for the Super Admin,
// otherwise the company slug.
func portalSlugFor(u domain.TenantUser) string {
	if u.Role == domain.RoleSuperAdmin {
		return adminPortalSlug
	}
	return strings.TrimPrefix(strings.ToLower(strings.TrimSpace(u.TenantID)), "tenant-")
}

// HandleForgotPassword serves POST /api/v1/auth/forgot-password.
//
// It always answers the same generic 200 (whether or not an account exists) and never returns
// the token. Lookup, token creation and email delivery happen after the response so timing does
// not reveal the account either. Requests are rate-limited per IP and per email.
func (h *AuthHandler) HandleForgotPassword(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		http.Error(w, `{"error":"method not allowed"}`, http.StatusMethodNotAllowed)
		return
	}

	var req domain.ForgotPasswordRequest
	if err := json.NewDecoder(io.LimitReader(r.Body, authBodyLimit)).Decode(&req); err != nil {
		http.Error(w, `{"error":"invalid request body"}`, http.StatusBadRequest)
		return
	}
	email := strings.ToLower(strings.TrimSpace(req.Email))
	if email == "" {
		http.Error(w, `{"error":"email is required"}`, http.StatusBadRequest)
		return
	}
	if !plausibleEmail(email) {
		http.Error(w, `{"error":"invalid email"}`, http.StatusBadRequest)
		return
	}

	ip := extractRequestIP(r)
	if !h.allowRate(h.forgotIP, ip, authForgotIPMaxAttempts, authForgotWindow) ||
		!h.allowRate(h.forgotMail, email, authForgotEmailMaxAttempts, authForgotWindow) {
		writeErr(w, http.StatusTooManyRequests, authForgotRateLimitMsg)
		return
	}

	hint := strings.TrimPrefix(strings.ToLower(strings.TrimSpace(req.TenantID)), "tenant-")
	h.runAsync(func() { h.processForgotPassword(email, hint, ip) })

	writeJSON(w, http.StatusOK, domain.ForgotPasswordResponse{Message: forgotPasswordAckMessage})
}

// processForgotPassword finds the account(s) for email and emails each a single-use reset link.
// Nothing here is observable by the requester, and no log line contains the email, token or link.
func (h *AuthHandler) processForgotPassword(email, tenantHint, ip string) {
	ctx, cancel := context.WithTimeout(context.Background(), 45*time.Second)
	defer cancel()

	matched, sent := 0, 0
	defer func() {
		log.Printf("[auth] password reset requested (accounts=%d, emails_sent=%d, email_configured=%v)",
			matched, sent, h.mailer.Configured())
	}()

	_ = h.fsRepo.EnsureAuthUsersFresh(ctx)
	users, err := h.fsRepo.FindUsersByEmail(ctx, email)
	if err != nil {
		log.Printf("[auth] password reset lookup failed: %v", err)
		return
	}

	var active []domain.TenantUser
	for _, u := range users {
		if u.Active {
			active = append(active, u)
		}
	}
	// The portal the request came from narrows the match, but only when it matches an account:
	// the generic company login sends a placeholder tenant.
	if tenantHint != "" {
		var narrowed []domain.TenantUser
		for _, u := range active {
			if portalSlugFor(u) == tenantHint {
				narrowed = append(narrowed, u)
			}
		}
		if len(narrowed) > 0 {
			active = narrowed
		}
	}
	if len(active) > maxResetEmailsPerRequest {
		active = active[:maxResetEmailsPerRequest]
	}
	matched = len(active)

	// Without a configured sender nothing can be delivered, so do not mint tokens. The log-only
	// sender records (without any recipient or link) that mail was requested but not sent.
	if !h.mailer.Configured() {
		_ = h.mailer.Send(ctx, mailer.Message{Subject: mailer.ResetSubject})
		return
	}

	for _, u := range active {
		if err := h.sendResetEmail(ctx, u, ip); err != nil {
			log.Printf("[auth] password reset email failed (user_id=%s): %v", u.UserID, err)
			continue
		}
		sent++
	}
}

func (h *AuthHandler) sendResetEmail(ctx context.Context, u domain.TenantUser, ip string) error {
	token, err := security.GenerateResetToken()
	if err != nil {
		return err
	}
	now := h.now().UTC()
	portal := portalSlugFor(u)
	rec := domain.PasswordResetToken{
		TokenHash:  security.HashResetToken(token),
		UserID:     u.UserID,
		PortalSlug: portal,
		CreatedAt:  now,
		ExpiresAt:  now.Add(PasswordResetTTL),
	}
	if err := h.fsRepo.CreatePasswordResetToken(ctx, rec); err != nil {
		return fmt.Errorf("store token: %w", err)
	}
	link := mailer.BuildResetLink(h.publicBaseURL, token, portal)
	msg, err := mailer.PasswordResetMessage(u.Email, link, PasswordResetTTL)
	if err != nil {
		return err
	}
	if err := h.mailer.Send(ctx, msg); err != nil {
		return fmt.Errorf("send: %w", err)
	}
	_ = h.fsRepo.SaveAuditLog(ctx, &domain.AuditLogEntry{
		TenantID:  normalizeAuditTenantID(u.TenantID),
		UserID:    u.UserID,
		UserEmail: u.Email,
		UserRole:  string(u.Role),
		Action:    "PASSWORD_RESET_REQUESTED",
		Resource:  "auth/forgot-password",
		Details:   fmt.Sprintf("تم إرسال رابط إعادة تعيين كلمة المرور إلى %s", u.Email),
		IPAddress: ip,
		Status:    "SUCCESS",
		CreatedAt: now,
	})
	return nil
}

// HandleResetPassword serves POST /api/v1/auth/reset-password.
//
// The password policy is checked and the password hashed before the token is consumed, so a
// rejected password does not burn the link. Consuming the token is atomic (single use); a
// successful reset bumps PasswordChangedAt, which makes every JWT issued before it (including
// 30-day remember-me tokens) fail verification.
func (h *AuthHandler) HandleResetPassword(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		http.Error(w, `{"error":"method not allowed"}`, http.StatusMethodNotAllowed)
		return
	}

	var req domain.ResetPasswordRequest
	if err := json.NewDecoder(io.LimitReader(r.Body, authBodyLimit)).Decode(&req); err != nil {
		http.Error(w, `{"error":"invalid request body"}`, http.StatusBadRequest)
		return
	}
	token := strings.TrimSpace(req.Token)
	if token == "" || req.NewPassword == "" {
		writeCodedErr(w, http.StatusBadRequest, "token and new_password are required", resetCodeMissing)
		return
	}

	ip := extractRequestIP(r)
	if !h.allowRate(h.resetHits, ip, authResetMaxAttempts, authResetWindow) {
		writeCodedErr(w, http.StatusTooManyRequests, authForgotRateLimitMsg, resetCodeRateLimited)
		return
	}

	if !rejectWeakPassword(w, req.NewPassword) {
		return
	}

	hash, err := security.HashPassword(req.NewPassword)
	if err != nil {
		http.Error(w, `{"error":"failed to process password"}`, http.StatusInternalServerError)
		return
	}

	now := h.now()
	rec, err := h.fsRepo.ConsumePasswordResetToken(r.Context(), security.HashResetToken(token), now)
	switch {
	case errors.Is(err, firestore.ErrResetTokenExpired):
		writeCodedErr(w, http.StatusBadRequest, resetTokenExpiredMsg, resetCodeExpired)
		return
	case errors.Is(err, firestore.ErrResetTokenInvalid):
		writeCodedErr(w, http.StatusBadRequest, resetTokenInvalidMsg, resetCodeInvalid)
		return
	case err != nil:
		log.Printf("[auth] reset token redemption failed: %v", err)
		http.Error(w, `{"error":"failed to verify reset token"}`, http.StatusInternalServerError)
		return
	}

	user, err := h.fsRepo.GetUserByID(r.Context(), rec.UserID)
	if err != nil || user == nil || !user.Active {
		writeCodedErr(w, http.StatusBadRequest, resetTokenInvalidMsg, resetCodeInvalid)
		return
	}

	if err := h.fsRepo.UpdateUserPassword(r.Context(), user.UserID, hash); err != nil {
		log.Printf("[auth] reset password update failed (user_id=%s): %v", user.UserID, err)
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
		IPAddress: ip,
		Status:    "SUCCESS",
		CreatedAt: now,
	})

	writeJSON(w, http.StatusOK, domain.ResetPasswordResponse{Message: resetSuccessMsg, Portal: rec.PortalSlug})
}
