package firestore

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/tashil/data-sharing/backend/internal/domain"
	"github.com/tashil/data-sharing/backend/internal/security"
)

func tokenRec(user, hash string, created time.Time) domain.PasswordResetToken {
	return domain.PasswordResetToken{
		TokenHash: hash, UserID: user, PortalSlug: "adeco",
		CreatedAt: created, ExpiresAt: created.Add(30 * time.Minute),
	}
}

func TestResetTokenSingleUse(t *testing.T) {
	c := NewClient("db", true)
	ctx := context.Background()
	now := time.Now()
	if err := c.CreatePasswordResetToken(ctx, tokenRec("u1", "h1", now)); err != nil {
		t.Fatal(err)
	}
	if _, err := c.ConsumePasswordResetToken(ctx, "h1", now.Add(time.Minute)); err != nil {
		t.Fatalf("first consume: %v", err)
	}
	if _, err := c.ConsumePasswordResetToken(ctx, "h1", now.Add(2*time.Minute)); !errors.Is(err, ErrResetTokenInvalid) {
		t.Fatalf("second consume: want ErrResetTokenInvalid, got %v", err)
	}
}

func TestResetTokenConcurrentConsumeOnlyOneWins(t *testing.T) {
	c := NewClient("db", true)
	ctx := context.Background()
	now := time.Now()
	_ = c.CreatePasswordResetToken(ctx, tokenRec("u1", "h1", now))

	var wins atomic.Int32
	var wg sync.WaitGroup
	for i := 0; i < 20; i++ {
		wg.Add(1)
		go func() {
			defer wg.Done()
			if _, err := c.ConsumePasswordResetToken(ctx, "h1", now.Add(time.Minute)); err == nil {
				wins.Add(1)
			}
		}()
	}
	wg.Wait()
	if wins.Load() != 1 {
		t.Fatalf("exactly one concurrent redemption may succeed, got %d", wins.Load())
	}
}

func TestResetTokenExpiryBoundary(t *testing.T) {
	c := NewClient("db", true)
	ctx := context.Background()
	now := time.Now()
	_ = c.CreatePasswordResetToken(ctx, tokenRec("u1", "h1", now))
	_ = c.CreatePasswordResetToken(ctx, tokenRec("u2", "h2", now))

	if _, err := c.ConsumePasswordResetToken(ctx, "h1", now.Add(30*time.Minute-time.Nanosecond)); err != nil {
		t.Fatalf("just before expiry: %v", err)
	}
	if _, err := c.ConsumePasswordResetToken(ctx, "h2", now.Add(30*time.Minute)); !errors.Is(err, ErrResetTokenExpired) {
		t.Fatalf("at expiry: want ErrResetTokenExpired, got %v", err)
	}
}

func TestResetTokenNewRequestInvalidatesOlder(t *testing.T) {
	c := NewClient("db", true)
	ctx := context.Background()
	now := time.Now()
	_ = c.CreatePasswordResetToken(ctx, tokenRec("u1", "old", now))
	_ = c.CreatePasswordResetToken(ctx, tokenRec("u2", "other-user", now))
	_ = c.CreatePasswordResetToken(ctx, tokenRec("u1", "new", now.Add(time.Second)))

	if _, err := c.ConsumePasswordResetToken(ctx, "old", now.Add(time.Minute)); !errors.Is(err, ErrResetTokenInvalid) {
		t.Fatalf("older token must be invalid, got %v", err)
	}
	if _, err := c.ConsumePasswordResetToken(ctx, "new", now.Add(time.Minute)); err != nil {
		t.Fatalf("new token: %v", err)
	}
	if _, err := c.ConsumePasswordResetToken(ctx, "other-user", now.Add(time.Minute)); err != nil {
		t.Fatalf("another user's token must be unaffected: %v", err)
	}
}

func TestResetTokenRequiresHashAndUser(t *testing.T) {
	c := NewClient("db", true)
	if err := c.CreatePasswordResetToken(context.Background(), domain.PasswordResetToken{}); err == nil {
		t.Fatal("expected error for empty token record")
	}
	if _, err := c.ConsumePasswordResetToken(context.Background(), "", time.Now()); !errors.Is(err, ErrResetTokenInvalid) {
		t.Fatalf("empty hash: %v", err)
	}
}

func TestFindUsersByEmail(t *testing.T) {
	const salt = "unit-salt"
	const adminEmail = "owner@example.invalid"
	digest := func(v string) string {
		sum := sha256.Sum256([]byte(salt + v))
		return hex.EncodeToString(sum[:])
	}
	t.Setenv("SUPERADMIN_SALT", salt)
	t.Setenv("SUPERADMIN_EMAIL_DIGEST", digest(adminEmail))
	t.Setenv("SUPERADMIN_PASS_DIGEST", digest("pw"))
	c := NewClient("db", true)
	ctx := context.Background()

	got, err := c.FindUsersByEmail(ctx, "  ADMIN@adeco-retail.com ")
	if err != nil || len(got) != 1 || got[0].UserID != "user-adeco-admin-01" {
		t.Fatalf("adeco admin lookup: %+v, %v", got, err)
	}

	got, _ = c.FindUsersByEmail(ctx, strings.ToUpper(adminEmail))
	if len(got) != 1 || got[0].Role != domain.RoleSuperAdmin || got[0].Email != adminEmail {
		t.Fatalf("super admin lookup: %+v", got)
	}

	if got, _ := c.FindUsersByEmail(ctx, "nobody@example.invalid"); len(got) != 0 {
		t.Fatalf("unknown email: %+v", got)
	}
	if got, _ := c.FindUsersByEmail(ctx, ""); len(got) != 0 {
		t.Fatalf("empty email: %+v", got)
	}
}

func TestSuperAdminPasswordIsPersistedOutsideTenantUsers(t *testing.T) {
	t.Setenv("SUPERADMIN_SALT", "s")
	t.Setenv("SUPERADMIN_EMAIL_DIGEST", "e")
	t.Setenv("SUPERADMIN_PASS_DIGEST", "p")
	c := NewClient("db", true)

	var persisted domain.TenantUser
	var calls int
	c.persistSuperAdminFn = func(_ context.Context, u domain.TenantUser) error {
		persisted, calls = u, calls+1
		return nil
	}
	c.persistTenantUserFn = func(context.Context, domain.TenantUser) error {
		t.Error("super admin must never be written to tenant_users")
		return nil
	}

	hash, _ := security.HashPassword("PersistMe123")
	if err := c.UpdateUserPassword(context.Background(), reservedSuperAdminUserID, hash); err != nil {
		t.Fatal(err)
	}
	if calls != 1 || persisted.PasswordHash != hash || persisted.PasswordChangedAt.IsZero() {
		t.Fatalf("calls=%d persisted=%+v", calls, persisted)
	}
	u, _ := c.GetUserByID(context.Background(), reservedSuperAdminUserID)
	if u.PasswordHash != hash || u.PasswordChangedAt.IsZero() {
		t.Fatalf("in-memory super admin not updated: %+v", u)
	}
}

func TestSuperAdminPersistFailureDoesNotPublish(t *testing.T) {
	t.Setenv("SUPERADMIN_SALT", "s")
	t.Setenv("SUPERADMIN_EMAIL_DIGEST", "e")
	t.Setenv("SUPERADMIN_PASS_DIGEST", "p")
	c := NewClient("db", true)
	before, _ := c.GetUserByID(context.Background(), reservedSuperAdminUserID)
	c.persistSuperAdminFn = func(context.Context, domain.TenantUser) error { return errors.New("fs down") }
	if err := c.UpdateUserPassword(context.Background(), reservedSuperAdminUserID, "x"); err == nil {
		t.Fatal("expected error")
	}
	after, _ := c.GetUserByID(context.Background(), reservedSuperAdminUserID)
	if after.PasswordHash != before.PasswordHash {
		t.Fatal("failed persist must not change the live password")
	}
}
