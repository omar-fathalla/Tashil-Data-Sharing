package main

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"
)

func shortenLongPoll(t *testing.T, d time.Duration) {
	t.Helper()
	old := jobLongPollWait
	jobLongPollWait = d
	t.Cleanup(func() { jobLongPollWait = old })
}

// startBlockingJob starts an async upload whose handler blocks until release is closed,
// then answers 200. Returns the handler and the job id.
func startBlockingJob(t *testing.T, dir string) (http.Handler, chan struct{}, string) {
	t.Helper()
	release := make(chan struct{})
	next := http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		<-release
		w.WriteHeader(http.StatusOK)
		_, _ = w.Write([]byte(`{"ok":true}`))
	})
	h := newAsyncJobs(dir).wrap(next)
	req := httptest.NewRequest(http.MethodPost, "/api/v1/ingest/upload", strings.NewReader("abc"))
	req.Header.Set(asyncJobHeader, "1")
	rr := httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusAccepted {
		t.Fatalf("expected 202, got %d", rr.Code)
	}
	var started map[string]string
	_ = json.Unmarshal(rr.Body.Bytes(), &started)
	if !isValidJobID(started["job_id"]) {
		t.Fatalf("bad job id: %s", rr.Body.String())
	}
	return h, release, started["job_id"]
}

// releaseWhenDone closes release and waits until the job is terminal, so the job
// goroutine has finished writing to the temp dir before t.TempDir cleanup runs.
func releaseWhenDone(t *testing.T, dir string, release chan struct{}, id string) {
	t.Helper()
	close(release)
	deadline := time.Now().Add(3 * time.Second)
	for time.Now().Before(deadline) {
		if rec := newAsyncJobs(dir).load(id); rec != nil && rec.Status != "running" {
			return
		}
		time.Sleep(10 * time.Millisecond)
	}
}

func pollJob(h http.Handler, id string, ctx context.Context) (jobRecord, int, time.Duration) {
	req := httptest.NewRequest(http.MethodGet, "/api/v1/jobs/"+id, nil)
	if ctx != nil {
		req = req.WithContext(ctx)
	}
	rr := httptest.NewRecorder()
	start := time.Now()
	h.ServeHTTP(rr, req)
	var rec jobRecord
	_ = json.Unmarshal(rr.Body.Bytes(), &rec)
	return rec, rr.Code, time.Since(start)
}

func TestJobLongPollReturnsWhenJobFinishesMidPoll(t *testing.T) {
	shortenLongPoll(t, 5*time.Second)
	h, release, id := startBlockingJob(t, t.TempDir())
	go func() {
		time.Sleep(150 * time.Millisecond)
		close(release)
	}()
	rec, code, took := pollJob(h, id, nil)
	if code != http.StatusOK || rec.Status != "done" || rec.HTTPStatus != 200 || !strings.Contains(string(rec.Body), `"ok":true`) {
		t.Fatalf("want terminal done job, got code=%d rec=%+v", code, rec)
	}
	if took < 100*time.Millisecond || took > 3*time.Second {
		t.Fatalf("poll should return soon after completion, took %s", took)
	}
}

func TestJobLongPollReturnsRunningAfterWaitWindow(t *testing.T) {
	shortenLongPoll(t, 150*time.Millisecond)
	dir := t.TempDir()
	h, release, id := startBlockingJob(t, dir)
	defer releaseWhenDone(t, dir, release, id)
	rec, code, took := pollJob(h, id, nil)
	if code != http.StatusOK || rec.Status != "running" || rec.ID != id {
		t.Fatalf("want running job, got code=%d rec=%+v", code, rec)
	}
	if took < 140*time.Millisecond || took > 3*time.Second {
		t.Fatalf("poll should hold about the wait window, took %s", took)
	}
}

func TestJobLongPollStopsWhenClientDisconnects(t *testing.T) {
	shortenLongPoll(t, 10*time.Second)
	dir := t.TempDir()
	h, release, id := startBlockingJob(t, dir)
	defer releaseWhenDone(t, dir, release, id)
	ctx, cancel := context.WithCancel(context.Background())
	go func() {
		time.Sleep(100 * time.Millisecond)
		cancel()
	}()
	done := make(chan time.Duration, 1)
	go func() {
		_, _, took := pollJob(h, id, ctx)
		done <- took
	}()
	select {
	case took := <-done:
		if took > 3*time.Second {
			t.Fatalf("handler did not exit promptly after cancel, took %s", took)
		}
	case <-time.After(5 * time.Second):
		t.Fatal("handler blocked after client disconnect")
	}
}

func TestJobLongPollCompletedJobReturnsImmediately(t *testing.T) {
	shortenLongPoll(t, 5*time.Second)
	dir := t.TempDir()
	h, release, id := startBlockingJob(t, dir)
	close(release)
	deadline := time.Now().Add(3 * time.Second)
	for {
		jobs := newAsyncJobs(dir) // disk view, no completion channel
		if rec := jobs.load(id); rec != nil && rec.Status != "running" {
			break
		}
		if time.Now().After(deadline) {
			t.Fatal("job did not finish")
		}
		time.Sleep(10 * time.Millisecond)
	}
	for name, handler := range map[string]http.Handler{"owner": h, "peer-from-disk": newAsyncJobs(dir).wrap(http.NotFoundHandler())} {
		rec, code, took := pollJob(handler, id, nil)
		if code != http.StatusOK || rec.Status != "done" {
			t.Fatalf("%s: want done, got code=%d rec=%+v", name, code, rec)
		}
		if took > time.Second {
			t.Fatalf("%s: completed job must not wait, took %s", name, took)
		}
	}
	// Unknown job: 404 immediately.
	rr := httptest.NewRecorder()
	start := time.Now()
	h.ServeHTTP(rr, httptest.NewRequest(http.MethodGet, "/api/v1/jobs/"+newJobID(), nil))
	if rr.Code != http.StatusNotFound || time.Since(start) > time.Second {
		t.Fatalf("unknown job: code=%d took %s", rr.Code, time.Since(start))
	}
}

func TestJobLongPollDiskRunningJobSeenByPeer(t *testing.T) {
	shortenLongPoll(t, 5*time.Second)
	dir := t.TempDir()
	owner := newAsyncJobs(dir)
	rec := &jobRecord{ID: newJobID(), Path: "/api/v1/ingest/upload", Status: "running", CreatedAt: time.Now().UTC()}
	owner.save(rec)
	peer := newAsyncJobs(dir).wrap(http.NotFoundHandler())

	// Peer sees it finish on the shared mount and returns before the window ends.
	go func() {
		time.Sleep(200 * time.Millisecond)
		cp := *rec
		cp.Status = "done"
		cp.HTTPStatus = 200
		owner.save(&cp)
	}()
	got, code, took := pollJob(peer, rec.ID, nil)
	if code != http.StatusOK || got.Status != "done" || took > 3*time.Second {
		t.Fatalf("peer long-poll: code=%d rec=%+v took %s", code, got, took)
	}

	// Orphaned running record (owner gone): peer returns running after the window.
	shortenLongPoll(t, 300*time.Millisecond)
	orphan := &jobRecord{ID: newJobID(), Path: "/api/v1/ingest/upload", Status: "running", CreatedAt: time.Now().UTC()}
	owner.save(orphan)
	got, code, took = pollJob(peer, orphan.ID, nil)
	if code != http.StatusOK || got.Status != "running" || took < 280*time.Millisecond || took > 3*time.Second {
		t.Fatalf("orphan long-poll: code=%d rec=%+v took %s", code, got, took)
	}
}
