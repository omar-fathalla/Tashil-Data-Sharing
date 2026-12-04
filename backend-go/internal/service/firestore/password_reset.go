package firestore

import (
	"context"
	"errors"
	"fmt"
	"log"
	"strings"
	"time"

	cloudFirestore "cloud.google.com/go/firestore"
	"google.golang.org/api/iterator"
	"google.golang.org/grpc/codes"
	"google.golang.org/grpc/status"

	"github.com/tashil/data-sharing/backend/internal/domain"
	"github.com/tashil/data-sharing/backend/internal/security"
)

const (
	passwordResetCollection = "password_reset_tokens"
	// Super Admin identity is digest/env backed and never lives in tenant_users. A completed
	// self-service reset is stored here so it survives restarts (and replaces the env digest hash).
	superAdminCredentialsCollection = "system_metadata"
	superAdminCredentialsDoc        = "super_admin_credentials"
	resetTokenFirestoreTimeout      = 8 * time.Second
	// Expired / used reset records are deleted opportunistically once they are this old.
	resetTokenRetention = 24 * time.Hour
)

var (
	// ErrResetTokenInvalid means the token is unknown or was already used.
	ErrResetTokenInvalid = errors.New("reset token invalid or already used")
	// ErrResetTokenExpired means the token existed but its expiry has passed.
	ErrResetTokenExpired = errors.New("reset token expired")
)

// FindUsersByEmail returns all accounts whose login email matches (case-insensitive).
func (c *Client) FindUsersByEmail(ctx context.Context, email string) ([]domain.TenantUser, error) {
	c.mu.RLock()
	defer c.mu.RUnlock()

	if !c.authReady {
		if c.authErr != nil {
			return nil, fmt.Errorf("auth users not ready: %w", c.authErr)
		}
		return nil, fmt.Errorf("auth users not ready")
	}
	clean := strings.TrimSpace(strings.ToLower(email))
	if clean == "" {
		return nil, nil
	}

	var out []domain.TenantUser
	if security.IsSuperAdminEmailDigest(clean) {
		if u, ok := c.users[reservedSuperAdminUserID]; ok {
			u.Email = clean
			out = append(out, u)
		}
	}
	for id, u := range c.users {
		if isReservedAuthUserID(id) || u.Role == domain.RoleSuperAdmin {
			continue
		}
		if strings.EqualFold(strings.TrimSpace(u.Email), clean) {
			out = append(out, u)
		}
	}
	return out, nil
}

func (c *Client) resetTokenDoc(hash string) *cloudFirestore.DocumentRef {
	return c.fsClient.Collection(passwordResetCollection).Doc(hash)
}

// CreatePasswordResetToken stores tok and invalidates all older tokens of the same user.
func (c *Client) CreatePasswordResetToken(ctx context.Context, tok domain.PasswordResetToken) error {
	if tok.TokenHash == "" || tok.UserID == "" {
		return fmt.Errorf("token hash and user id are required")
	}
	if tok.CreatedAt.IsZero() {
		tok.CreatedAt = time.Now().UTC()
	}
	tok.UsedAt = time.Time{}

	if c.fsClient != nil {
		fsCtx, cancel := context.WithTimeout(ctx, resetTokenFirestoreTimeout)
		defer cancel()
		// One equality filter: no composite index needed.
		iter := c.fsClient.Collection(passwordResetCollection).Where("UserID", "==", tok.UserID).Documents(fsCtx)
		defer iter.Stop()
		batch := c.fsClient.Batch()
		for {
			doc, err := iter.Next()
			if err == iterator.Done {
				break
			}
			if err != nil {
				return fmt.Errorf("list reset tokens: %w", err)
			}
			batch.Delete(doc.Ref)
		}
		batch.Set(c.resetTokenDoc(tok.TokenHash), tok)
		if _, err := batch.Commit(fsCtx); err != nil {
			return fmt.Errorf("store reset token: %w", err)
		}
		return nil
	}

	c.resetMu.Lock()
	defer c.resetMu.Unlock()
	if c.resetTokens == nil {
		c.resetTokens = make(map[string]domain.PasswordResetToken)
	}
	for h, existing := range c.resetTokens {
		if existing.UserID == tok.UserID || time.Since(existing.ExpiresAt) > resetTokenRetention {
			delete(c.resetTokens, h)
		}
	}
	c.resetTokens[tok.TokenHash] = tok
	return nil
}

func checkResetToken(tok domain.PasswordResetToken, now time.Time) error {
	if !tok.UsedAt.IsZero() {
		return ErrResetTokenInvalid
	}
	if !now.Before(tok.ExpiresAt) {
		return ErrResetTokenExpired
	}
	return nil
}

// ConsumePasswordResetToken validates the token and marks it used in one atomic step, so two
// concurrent redemptions of the same link cannot both succeed.
func (c *Client) ConsumePasswordResetToken(ctx context.Context, tokenHash string, now time.Time) (*domain.PasswordResetToken, error) {
	if tokenHash == "" {
		return nil, ErrResetTokenInvalid
	}

	if c.fsClient != nil {
		fsCtx, cancel := context.WithTimeout(ctx, resetTokenFirestoreTimeout)
		defer cancel()
		ref := c.resetTokenDoc(tokenHash)
		var out domain.PasswordResetToken
		err := c.fsClient.RunTransaction(fsCtx, func(_ context.Context, tx *cloudFirestore.Transaction) error {
			snap, err := tx.Get(ref)
			if err != nil {
				if status.Code(err) == codes.NotFound {
					return ErrResetTokenInvalid
				}
				return err
			}
			var tok domain.PasswordResetToken
			if err := snap.DataTo(&tok); err != nil {
				return err
			}
			if err := checkResetToken(tok, now); err != nil {
				return err
			}
			tok.UsedAt = now.UTC()
			out = tok
			return tx.Update(ref, []cloudFirestore.Update{{Path: "UsedAt", Value: tok.UsedAt}})
		})
		if err != nil {
			if errors.Is(err, ErrResetTokenInvalid) || errors.Is(err, ErrResetTokenExpired) {
				return nil, err
			}
			return nil, fmt.Errorf("consume reset token: %w", err)
		}
		return &out, nil
	}

	c.resetMu.Lock()
	defer c.resetMu.Unlock()
	tok, ok := c.resetTokens[tokenHash]
	if !ok {
		return nil, ErrResetTokenInvalid
	}
	if err := checkResetToken(tok, now); err != nil {
		return nil, err
	}
	tok.UsedAt = now.UTC()
	c.resetTokens[tokenHash] = tok
	return &tok, nil
}

type superAdminCredentialsRecord struct {
	PasswordHash      string
	PasswordChangedAt time.Time
}

// persistSuperAdminCredentials stores the Super Admin's self-service password so it survives
// restarts. The seeded env-digest hash is replaced by it on the next load.
func (c *Client) persistSuperAdminCredentials(ctx context.Context, u domain.TenantUser) error {
	if c.persistSuperAdminFn != nil {
		return c.persistSuperAdminFn(ctx, u)
	}
	if c.fsClient == nil {
		return nil
	}
	fsCtx, cancel := context.WithTimeout(ctx, 5*time.Second)
	defer cancel()
	_, err := c.fsClient.Collection(superAdminCredentialsCollection).Doc(superAdminCredentialsDoc).
		Set(fsCtx, superAdminCredentialsRecord{PasswordHash: u.PasswordHash, PasswordChangedAt: u.PasswordChangedAt})
	if err != nil {
		return fmt.Errorf("persist super admin credentials: %w", err)
	}
	return nil
}

// loadSuperAdminCredentials applies a stored Super Admin password override, if any.
func (c *Client) loadSuperAdminCredentials(ctx context.Context) {
	if c.fsClient == nil {
		return
	}
	snap, err := c.fsClient.Collection(superAdminCredentialsCollection).Doc(superAdminCredentialsDoc).Get(ctx)
	if err != nil {
		if status.Code(err) != codes.NotFound {
			log.Printf("[Firestore] Warning: super admin credential override not loaded: %v", err)
		}
		return
	}
	var d superAdminCredentialsRecord
	if err := snap.DataTo(&d); err != nil || d.PasswordHash == "" {
		return
	}
	c.mu.Lock()
	defer c.mu.Unlock()
	if u, ok := c.users[reservedSuperAdminUserID]; ok {
		u.PasswordHash = d.PasswordHash
		u.PasswordChangedAt = d.PasswordChangedAt
		c.users[reservedSuperAdminUserID] = u
		log.Printf("[Firestore] Super admin password override loaded (self-service reset)")
	}
}
