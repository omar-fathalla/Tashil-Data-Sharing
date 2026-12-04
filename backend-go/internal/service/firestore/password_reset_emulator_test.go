package firestore

import (
	"context"
	"errors"
	"sync"
	"sync/atomic"
	"testing"
	"time"
)

// Exercises the Firestore (not in-memory) reset-token path against the emulator. Skips without
// FIRESTORE_EMULATOR_HOST; the CI emulator job runs tests matching "Emulator".
func TestPasswordResetTokensEmulator(t *testing.T) {
	c := openProductMatchEmulatorClient(t)
	ctx := context.Background()
	now := time.Now().UTC()
	user := uniqueTenant(t)

	if err := c.CreatePasswordResetToken(ctx, tokenRec(user, user+"-old", now)); err != nil {
		t.Fatal(err)
	}
	if err := c.CreatePasswordResetToken(ctx, tokenRec(user, user+"-new", now.Add(time.Second))); err != nil {
		t.Fatal(err)
	}
	if _, err := c.ConsumePasswordResetToken(ctx, user+"-old", now.Add(time.Minute)); !errors.Is(err, ErrResetTokenInvalid) {
		t.Fatalf("older token must be gone, got %v", err)
	}

	var wins atomic.Int32
	var wg sync.WaitGroup
	for i := 0; i < 8; i++ {
		wg.Add(1)
		go func() {
			defer wg.Done()
			if _, err := c.ConsumePasswordResetToken(ctx, user+"-new", now.Add(time.Minute)); err == nil {
				wins.Add(1)
			}
		}()
	}
	wg.Wait()
	if wins.Load() != 1 {
		t.Fatalf("exactly one redemption may win, got %d", wins.Load())
	}
	if _, err := c.ConsumePasswordResetToken(ctx, user+"-new", now.Add(time.Minute)); !errors.Is(err, ErrResetTokenInvalid) {
		t.Fatalf("used token: %v", err)
	}

	if err := c.CreatePasswordResetToken(ctx, tokenRec(user, user+"-exp", now)); err != nil {
		t.Fatal(err)
	}
	if _, err := c.ConsumePasswordResetToken(ctx, user+"-exp", now.Add(31*time.Minute)); !errors.Is(err, ErrResetTokenExpired) {
		t.Fatalf("expired token: %v", err)
	}
}
