package firestore

import (
	"context"
	"crypto/sha1"
	"encoding/hex"
	"errors"
	"fmt"
	"sort"
	"strings"
	"time"

	"google.golang.org/api/iterator"

	"github.com/tashil/data-sharing/backend/internal/domain"
)

// skuPackOverridesCollection is created by Firestore on the first owner save;
// documents use deterministic ids, so repeated saves are idempotent upserts.
const skuPackOverridesCollection = "sku_pack_overrides"

// ErrSkuPackOverrideNotFound is returned when an override does not exist for the tenant.
var ErrSkuPackOverrideNotFound = errors.New("sku pack override not found")

// SkuPackOverrideRepository persists analyst-confirmed pack sizes per barcode.
type SkuPackOverrideRepository interface {
	SaveSkuPackOverride(ctx context.Context, o *domain.SkuPackOverride) error
	ListSkuPackOverrides(ctx context.Context, tenantID string) ([]domain.SkuPackOverride, error)
	DeleteSkuPackOverride(ctx context.Context, tenantID, id string) error
}

var _ SkuPackOverrideRepository = (*Client)(nil)

// SkuPackOverrideID derives a deterministic id from tenant + barcode.
func SkuPackOverrideID(tenantID, barcode string) string {
	key := normalizeFirestoreTenantSlug(tenantID) + "|" + normKey(barcode)
	sum := sha1.Sum([]byte(key))
	return "spo_" + hex.EncodeToString(sum[:])[:20]
}

// SaveSkuPackOverride upserts the tenant's override for one barcode.
func (c *Client) SaveSkuPackOverride(ctx context.Context, o *domain.SkuPackOverride) error {
	if o == nil {
		return fmt.Errorf("sku pack override cannot be nil")
	}
	slug := normalizeFirestoreTenantSlug(o.TenantID)
	o.TenantID = slug
	o.Barcode = strings.TrimSpace(o.Barcode)
	if o.Barcode == "" || o.Qty <= 0 || o.Unit == "" {
		return fmt.Errorf("barcode, qty and unit are required")
	}
	o.ID = SkuPackOverrideID(slug, o.Barcode)
	now := time.Now().UTC()

	c.packOvMu.RLock()
	if prev, ok := c.packOvs[o.ID]; ok && prev.TenantID == slug {
		o.CreatedAt, o.CreatedBy = prev.CreatedAt, prev.CreatedBy
	}
	c.packOvMu.RUnlock()
	if c.fsClient != nil && o.CreatedAt.IsZero() {
		if snap, err := c.fsClient.Collection(skuPackOverridesCollection).Doc(o.ID).Get(ctx); err == nil {
			var existing domain.SkuPackOverride
			if snap.DataTo(&existing) == nil && existing.TenantID == slug && !existing.CreatedAt.IsZero() {
				o.CreatedAt, o.CreatedBy = existing.CreatedAt, existing.CreatedBy
			}
		}
	}
	if o.CreatedAt.IsZero() {
		o.CreatedAt = now
	}
	o.UpdatedAt = now

	if c.fsClient != nil {
		if _, err := c.fsClient.Collection(skuPackOverridesCollection).Doc(o.ID).Set(ctx, *o); err != nil {
			return fmt.Errorf("firestore save sku pack override: %w", err)
		}
	}
	c.packOvMu.Lock()
	if c.packOvs == nil {
		c.packOvs = make(map[string]domain.SkuPackOverride)
	}
	c.packOvs[o.ID] = *o
	c.packOvMu.Unlock()
	return nil
}

// ListSkuPackOverrides returns the tenant's overrides, newest first.
func (c *Client) ListSkuPackOverrides(ctx context.Context, tenantID string) ([]domain.SkuPackOverride, error) {
	slug := normalizeFirestoreTenantSlug(tenantID)
	var out []domain.SkuPackOverride
	if c.fsClient != nil {
		it := c.fsClient.Collection(skuPackOverridesCollection).Where("tenant_id", "==", slug).Documents(ctx)
		defer it.Stop()
		for {
			snap, err := it.Next()
			if err == iterator.Done {
				break
			}
			if err != nil {
				return nil, fmt.Errorf("firestore list sku pack overrides: %w", err)
			}
			var o domain.SkuPackOverride
			if snap.DataTo(&o) == nil {
				out = append(out, o)
			}
		}
		c.packOvMu.Lock()
		if c.packOvs == nil {
			c.packOvs = make(map[string]domain.SkuPackOverride)
		}
		for _, o := range out {
			c.packOvs[o.ID] = o
		}
		c.packOvMu.Unlock()
	} else {
		c.packOvMu.RLock()
		for _, o := range c.packOvs {
			if o.TenantID == slug {
				out = append(out, o)
			}
		}
		c.packOvMu.RUnlock()
	}
	sort.Slice(out, func(i, j int) bool { return out[i].UpdatedAt.After(out[j].UpdatedAt) })
	return out, nil
}

// DeleteSkuPackOverride removes an override only if it belongs to tenantID.
func (c *Client) DeleteSkuPackOverride(ctx context.Context, tenantID, id string) error {
	slug := normalizeFirestoreTenantSlug(tenantID)
	id = strings.TrimSpace(id)
	if id == "" {
		return ErrSkuPackOverrideNotFound
	}
	found := false
	c.packOvMu.Lock()
	if o, ok := c.packOvs[id]; ok {
		if o.TenantID != slug {
			c.packOvMu.Unlock()
			return ErrSkuPackOverrideNotFound
		}
		delete(c.packOvs, id)
		found = true
	}
	c.packOvMu.Unlock()

	if c.fsClient != nil {
		doc := c.fsClient.Collection(skuPackOverridesCollection).Doc(id)
		snap, err := doc.Get(ctx)
		if err != nil {
			if found {
				return nil
			}
			return ErrSkuPackOverrideNotFound
		}
		var o domain.SkuPackOverride
		if snap.DataTo(&o) != nil || o.TenantID != slug {
			return ErrSkuPackOverrideNotFound
		}
		if _, err := doc.Delete(ctx); err != nil {
			return fmt.Errorf("firestore delete sku pack override: %w", err)
		}
		return nil
	}
	if !found {
		return ErrSkuPackOverrideNotFound
	}
	return nil
}
