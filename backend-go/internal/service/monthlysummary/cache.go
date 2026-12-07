package monthlysummary

import (
	"container/list"
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"sync"
	"time"

	"github.com/tashil/data-sharing/backend/internal/domain"
)

const (
	DefaultCacheEntries = 256
	DefaultCacheTTL     = 24 * time.Hour
	// A failed or ungrounded model answer is remembered briefly so a bad key or outage does not
	// trigger one model call per page load.
	DefaultNegativeTTL = 5 * time.Minute
	fillTimeout        = 60 * time.Second
)

// Cache is an in-memory LRU with TTL for AI narratives. Keys hash the tenant + filter scope, the
// model and the aggregate numbers, so identical numbers reuse the same narrative and any change in
// the data produces a new key. Invalidate drops everything when the data reloads.
type Cache struct {
	mu          sync.Mutex
	max         int
	ttl, negTTL time.Duration
	now         func() time.Time
	ll          *list.List
	items       map[string]*list.Element
	inflight    map[string]struct{}
	gen         uint64
	wg          sync.WaitGroup
}

type cacheEntry struct {
	key     string
	ai      aiNarrative
	expires time.Time
}

// NewCache returns a cache; non-positive arguments select the defaults.
func NewCache(maxEntries int, ttl, negativeTTL time.Duration) *Cache {
	if maxEntries <= 0 {
		maxEntries = DefaultCacheEntries
	}
	if ttl <= 0 {
		ttl = DefaultCacheTTL
	}
	if negativeTTL <= 0 {
		negativeTTL = DefaultNegativeTTL
	}
	return &Cache{
		max: maxEntries, ttl: ttl, negTTL: negativeTTL, now: time.Now,
		ll: list.New(), items: map[string]*list.Element{}, inflight: map[string]struct{}{},
	}
}

// Invalidate drops every entry and discards results of generations that are still running.
func (c *Cache) Invalidate() {
	if c == nil {
		return
	}
	c.mu.Lock()
	c.gen++
	c.ll.Init()
	c.items = map[string]*list.Element{}
	c.inflight = map[string]struct{}{}
	c.mu.Unlock()
}

// Len is the number of cached entries (including remembered failures).
func (c *Cache) Len() int {
	c.mu.Lock()
	defer c.mu.Unlock()
	return c.ll.Len()
}

// Wait blocks until background fills have finished (tests and graceful shutdown).
func (c *Cache) Wait() { c.wg.Wait() }

func (c *Cache) lookup(key string) (aiNarrative, bool) {
	c.mu.Lock()
	defer c.mu.Unlock()
	el, ok := c.items[key]
	if !ok {
		return aiNarrative{}, false
	}
	e := el.Value.(*cacheEntry)
	if !c.now().Before(e.expires) {
		c.ll.Remove(el)
		delete(c.items, key)
		return aiNarrative{}, false
	}
	c.ll.MoveToFront(el)
	return e.ai, true
}

// fill runs gen in the background unless the same key is already being generated.
func (c *Cache) fill(key string, gen func(context.Context) (aiNarrative, bool)) {
	c.mu.Lock()
	if _, busy := c.inflight[key]; busy {
		c.mu.Unlock()
		return
	}
	c.inflight[key] = struct{}{}
	startGen := c.gen
	c.wg.Add(1)
	c.mu.Unlock()

	go func() {
		defer c.wg.Done()
		ctx, cancel := context.WithTimeout(context.Background(), fillTimeout)
		defer cancel()
		ai, ok := safeGenerate(ctx, gen)

		c.mu.Lock()
		defer c.mu.Unlock()
		if c.gen != startGen {
			return // data reloaded while the model was running: the result may describe old numbers
		}
		delete(c.inflight, key)
		ttl := c.ttl
		if !ok {
			ai, ttl = aiNarrative{}, c.negTTL
		}
		c.storeLocked(key, ai, ttl)
	}()
}

func safeGenerate(ctx context.Context, gen func(context.Context) (aiNarrative, bool)) (ai aiNarrative, ok bool) {
	defer func() {
		if recover() != nil {
			ai, ok = aiNarrative{}, false
		}
	}()
	return gen(ctx)
}

func (c *Cache) storeLocked(key string, ai aiNarrative, ttl time.Duration) {
	if el, ok := c.items[key]; ok {
		c.ll.Remove(el)
	}
	c.items[key] = c.ll.PushFront(&cacheEntry{key: key, ai: ai, expires: c.now().Add(ttl)})
	for c.ll.Len() > c.max {
		last := c.ll.Back()
		c.ll.Remove(last)
		delete(c.items, last.Value.(*cacheEntry).key)
	}
}

func cacheKey(scope, model string, agg domain.MonthlySummaryAggregates) string {
	facts, _ := json.Marshal(agg)
	h := sha256.New()
	h.Write([]byte(scope))
	h.Write([]byte{0})
	h.Write([]byte(model))
	h.Write([]byte{0})
	h.Write(facts)
	return hex.EncodeToString(h.Sum(nil))
}
