package monthlysummary

import (
	"context"
	"errors"
	"sync/atomic"
	"testing"
	"time"
)

type countingGen struct {
	calls   atomic.Int32
	release chan struct{}
	fail    bool
}

func (g *countingGen) gen(aiJSON string) TextGenerator {
	return func(ctx context.Context, model, prompt string) (string, error) {
		g.calls.Add(1)
		if g.release != nil {
			<-g.release
		}
		if g.fail {
			return "", errors.New("boom")
		}
		return aiJSON, nil
	}
}

func cachedOpts(c *Cache, g *countingGen) Options {
	agg := BuildAggregates(fixtureKPIs())
	return Options{Cache: c, Generator: g.gen(validAIPayloadJSON(agg)), Model: "gemini-test"}
}

func TestAttachScopedReturnsTemplateImmediatelyThenCachedAI(t *testing.T) {
	c := NewCache(0, 0, 0)
	g := &countingGen{release: make(chan struct{})}
	opts := cachedOpts(c, g)

	done := make(chan struct{})
	var first = fixtureKPIs()
	go func() {
		AttachScoped(context.Background(), first, opts, "t1|MTD")
		close(done)
	}()
	select {
	case <-done:
	case <-time.After(2 * time.Second):
		t.Fatal("AttachScoped blocked on the model")
	}
	want := DeterministicNarrateAR(BuildAggregates(fixtureKPIs()))
	if s := first.MonthlySummary; s.MappingSource != SourceDeterministic || s.NarrativeAR != want || !s.Grounded {
		t.Fatalf("first load must be the template: %+v", s)
	}

	close(g.release)
	c.Wait()

	second := fixtureKPIs()
	AttachScoped(context.Background(), second, opts, "t1|MTD")
	if second.MonthlySummary.MappingSource != SourceAI || second.MonthlySummary.ModelUsed != "gemini-test" {
		t.Fatalf("second load must use the cached AI narrative: %+v", second.MonthlySummary)
	}
	sync := Build(context.Background(), fixtureKPIs(), Options{Generator: opts.Generator, Model: opts.Model})
	if second.MonthlySummary.NarrativeAR != sync.NarrativeAR {
		t.Fatal("cached narrative differs from the synchronous AI narrative")
	}
	if n := g.calls.Load(); n != 2 { // one background fill + the sync comparison above
		t.Fatalf("model calls=%d", n)
	}
}

func TestAttachScopedDedupesConcurrentFills(t *testing.T) {
	c := NewCache(0, 0, 0)
	g := &countingGen{release: make(chan struct{})}
	opts := cachedOpts(c, g)
	for i := 0; i < 10; i++ {
		AttachScoped(context.Background(), fixtureKPIs(), opts, "t1|MTD")
	}
	close(g.release)
	c.Wait()
	if n := g.calls.Load(); n != 1 {
		t.Fatalf("want 1 model call for identical inputs, got %d", n)
	}
}

func TestCacheKeyedByTenantFiltersAndNumbers(t *testing.T) {
	c := NewCache(0, 0, 0)
	g := &countingGen{}
	opts := cachedOpts(c, g)
	AttachScoped(context.Background(), fixtureKPIs(), opts, "tenant-a|MTD")
	c.Wait()
	AttachScoped(context.Background(), fixtureKPIs(), opts, "tenant-b|MTD")
	c.Wait()
	AttachScoped(context.Background(), fixtureKPIs(), opts, "tenant-a|YTD")
	c.Wait()
	if n := g.calls.Load(); n != 3 {
		t.Fatalf("different tenant/filters must not share an entry, calls=%d", n)
	}

	changed := fixtureKPIs()
	changed.TotalRevenue += 1000
	out := AttachScoped(context.Background(), changed, opts, "tenant-a|MTD")
	if out.MappingSource != SourceDeterministic {
		t.Fatal("changed numbers must not reuse a narrative generated for other numbers")
	}
	c.Wait()
}

func TestCacheInvalidateOnReload(t *testing.T) {
	c := NewCache(0, 0, 0)
	g := &countingGen{}
	opts := cachedOpts(c, g)
	AttachScoped(context.Background(), fixtureKPIs(), opts, "t|MTD")
	c.Wait()
	if c.Len() != 1 {
		t.Fatalf("len=%d", c.Len())
	}
	c.Invalidate()
	if c.Len() != 0 {
		t.Fatal("Invalidate must empty the cache")
	}
	out := AttachScoped(context.Background(), fixtureKPIs(), opts, "t|MTD")
	if out.MappingSource != SourceDeterministic {
		t.Fatal("after invalidation the template is served until refilled")
	}
	c.Wait()
}

func TestCacheInvalidateDiscardsInFlightFill(t *testing.T) {
	c := NewCache(0, 0, 0)
	g := &countingGen{release: make(chan struct{})}
	opts := cachedOpts(c, g)
	AttachScoped(context.Background(), fixtureKPIs(), opts, "t|MTD")
	c.Invalidate()
	close(g.release)
	c.Wait()
	if c.Len() != 0 {
		t.Fatal("a fill that started before a data reload must not be stored")
	}
}

func TestCacheTTLAndNegativeTTL(t *testing.T) {
	now := time.Now()
	c := NewCache(0, time.Hour, time.Minute)
	c.now = func() time.Time { return now }

	bad := &countingGen{fail: true}
	opts := cachedOpts(c, bad)
	AttachScoped(context.Background(), fixtureKPIs(), opts, "t|MTD")
	c.Wait()
	AttachScoped(context.Background(), fixtureKPIs(), opts, "t|MTD")
	c.Wait()
	if n := bad.calls.Load(); n != 1 {
		t.Fatalf("a failure must be remembered briefly, calls=%d", n)
	}
	now = now.Add(2 * time.Minute)
	AttachScoped(context.Background(), fixtureKPIs(), opts, "t|MTD")
	c.Wait()
	if n := bad.calls.Load(); n != 2 {
		t.Fatalf("after the negative TTL the model is retried, calls=%d", n)
	}

	good := &countingGen{}
	gopts := cachedOpts(c, good)
	AttachScoped(context.Background(), fixtureKPIs(), gopts, "u|MTD")
	c.Wait()
	now = now.Add(2 * time.Hour)
	out := AttachScoped(context.Background(), fixtureKPIs(), gopts, "u|MTD")
	if out.MappingSource != SourceDeterministic {
		t.Fatal("expired entry must not be served")
	}
	c.Wait()
}

func TestCacheLRUEviction(t *testing.T) {
	c := NewCache(2, 0, 0)
	g := &countingGen{}
	opts := cachedOpts(c, g)
	for _, scope := range []string{"a", "b", "c"} {
		AttachScoped(context.Background(), fixtureKPIs(), opts, scope)
		c.Wait()
	}
	if c.Len() != 2 {
		t.Fatalf("len=%d want 2", c.Len())
	}
	if out := AttachScoped(context.Background(), fixtureKPIs(), opts, "a"); out.MappingSource != SourceDeterministic {
		t.Fatal("oldest entry should have been evicted")
	}
	c.Wait()
}

func TestAttachScopedWithoutCacheIsSynchronous(t *testing.T) {
	g := &countingGen{}
	opts := cachedOpts(nil, g)
	k := fixtureKPIs()
	AttachScoped(context.Background(), k, opts, "x")
	if k.MonthlySummary.MappingSource != SourceAI {
		t.Fatal("without a cache the behaviour is unchanged (synchronous AI)")
	}
}

func TestAttachScopedUngroundedAIStaysTemplate(t *testing.T) {
	c := NewCache(0, 0, 0)
	opts := Options{Cache: c, Model: "m", Generator: func(context.Context, string, string) (string, error) {
		return "free prose with 999 numbers", nil
	}}
	AttachScoped(context.Background(), fixtureKPIs(), opts, "t")
	c.Wait()
	k := fixtureKPIs()
	AttachScoped(context.Background(), k, opts, "t")
	if k.MonthlySummary.MappingSource != SourceDeterministic {
		t.Fatalf("ungrounded AI must never be shipped: %+v", k.MonthlySummary)
	}
}
