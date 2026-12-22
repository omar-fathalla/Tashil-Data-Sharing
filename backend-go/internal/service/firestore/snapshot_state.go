package firestore

import (
	"bytes"
	"encoding/json"
	"fmt"
	"io"

	"github.com/tashil/data-sharing/backend/internal/domain"
)

// snapshotState holds the in-memory entities that the startup archive replay
// rebuilds in this repository (stores, OOS alerts, ingestion batches and the
// per-chain store counts). Users, tenants and other Firestore-backed entities
// are NOT included: they are loaded from Cloud Firestore on every boot.
type snapshotState struct {
	Stores           map[string][]domain.Store `json:"stores"`
	Alerts           []domain.OOSAlert         `json:"alerts"`
	Batches          []domain.IngestionBatch   `json:"batches"`
	CleanedTenants   map[string]bool           `json:"cleaned_tenants"`
	ChainStoreCounts map[string]int            `json:"chain_store_counts"`
}

func (c *Client) liveSnapshotStateLocked() *snapshotState {
	counts := make(map[string]int, len(c.retailChains))
	for k, rc := range c.retailChains {
		counts[k] = rc.StoreCount
	}
	return &snapshotState{
		Stores:           c.stores,
		Alerts:           c.alerts,
		Batches:          c.batches,
		CleanedTenants:   c.cleanedTenants,
		ChainStoreCounts: counts,
	}
}

// ExportSnapshot serialises the replay-derived entities as JSON bytes.
func (c *Client) ExportSnapshot() ([]byte, error) {
	c.mu.RLock()
	defer c.mu.RUnlock()
	live := c.liveSnapshotStateLocked()
	raw, err := json.Marshal(live)
	if err != nil {
		return nil, fmt.Errorf("firestore snapshot encode: %w", err)
	}
	return raw, nil
}

// StreamSnapshot encodes the replay-derived entities as JSON straight to w. encoding/json still
// builds the encoded value in one internal buffer before writing it.
func (c *Client) StreamSnapshot(w io.Writer) error {
	c.mu.RLock()
	defer c.mu.RUnlock()
	live := c.liveSnapshotStateLocked()
	if err := json.NewEncoder(w).Encode(live); err != nil {
		return fmt.Errorf("firestore snapshot stream: %w", err)
	}
	return nil
}

// ImportSnapshot restores entities produced by ExportSnapshot.
func (c *Client) ImportSnapshot(raw []byte) error {
	return c.ImportSnapshotFromDecoder(json.NewDecoder(bytes.NewReader(raw)))
}

// ImportSnapshotFromDecoder restores entities by streaming JSON directly from dec.
func (c *Client) ImportSnapshotFromDecoder(dec *json.Decoder) error {
	var st snapshotState
	if err := dec.Decode(&st); err != nil {
		return fmt.Errorf("firestore snapshot decode: %w", err)
	}
	c.applySnapshotState(&st)
	return nil
}

// AdoptSnapshotFrom transfers rebuilt state directly from src without a JSON round-trip.
func (c *Client) AdoptSnapshotFrom(src any) error {
	other, ok := src.(*Client)
	if !ok || other == nil {
		return fmt.Errorf("firestore snapshot adopt: unexpected source type %T", src)
	}
	if other == c {
		return nil
	}
	other.mu.Lock()
	st := other.liveSnapshotStateLocked()
	other.stores = nil
	other.alerts = nil
	other.batches = nil
	other.cleanedTenants = nil
	other.mu.Unlock()

	c.applySnapshotState(st)
	return nil
}

func (c *Client) applySnapshotState(st *snapshotState) {
	c.mu.Lock()
	defer c.mu.Unlock()
	c.stores = st.Stores
	if c.stores == nil {
		c.stores = make(map[string][]domain.Store)
	}
	c.alerts = st.Alerts
	c.batches = st.Batches
	c.cleanedTenants = st.CleanedTenants
	if c.cleanedTenants == nil {
		c.cleanedTenants = make(map[string]bool)
	}
	for k, n := range st.ChainStoreCounts {
		if rc, ok := c.retailChains[k]; ok {
			rc.StoreCount = n
			c.retailChains[k] = rc
		}
	}
}
