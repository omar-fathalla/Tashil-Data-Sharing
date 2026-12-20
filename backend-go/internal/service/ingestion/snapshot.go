package ingestion

import (
	"bufio"
	"compress/gzip"
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"log"
	"os"
	"path/filepath"
	"reflect"
	"runtime"
	"runtime/debug"
	"sort"
	"strings"
	"sync"
	"sync/atomic"
	"time"
)

// Startup snapshot
//
// On boot the server used to re-parse every archived workbook (minutes on
// GCSFuse). After every successful data change we now also write a gzip'd JSON
// snapshot of the parsed in-memory dataset to <archive dir>/_snapshot/. On the
// next boot the snapshot is used only if it was written with the same schema and
// parser version (SnapshotParserVersion) and the archive, product-master and targets files
// match when it was taken. In every other case (missing, corrupt, stale, different build)
// the server falls back to the full Excel replay and then writes a fresh snapshot. The
// archive itself is never modified by this code.

const (
	// SnapshotSchemaVersion must be bumped whenever the snapshot layout changes.
	SnapshotSchemaVersion = 1
	snapshotDirName       = "_snapshot"
	snapshotFileName      = "state.json.gz"
	snapshotDebounce      = 5 * time.Second
	snapshotRebuildLease  = "snapshot-rebuild"
)

var (
	rebuildFollowerPoll    = 30 * time.Second
	rebuildFollowerMaxWait = 20 * time.Minute
)

// SnapshotStore is implemented by repositories whose in-memory state is rebuilt by the archive replay.
type SnapshotStore interface {
	ExportSnapshot() ([]byte, error)
	ImportSnapshot(raw []byte) error
}

// StreamingSnapshotStore writes a store's JSON directly to an io.Writer without buffering the full payload.
type StreamingSnapshotStore interface {
	StreamSnapshot(w io.Writer) error
}

// DecoderSnapshotStore decodes a store's JSON directly from a json.Decoder stream.
type DecoderSnapshotStore interface {
	ImportSnapshotFromDecoder(dec *json.Decoder) error
}

// SnapshotAdopter transfers state directly from a rebuilt store without a JSON serialize/decode round-trip.
type SnapshotAdopter interface {
	AdoptSnapshotFrom(src any) error
}

// ManifestEntry describes one input file the in-memory state was derived from.
type ManifestEntry struct {
	Path    string `json:"path"`
	Size    int64  `json:"size"`
	ModTime int64  `json:"mod_time_unix_nano"`
	SHA256  string `json:"sha256,omitempty"`
}

type snapshotMeta struct {
	SchemaVersion int             `json:"schema_version"`
	BuildID       string          `json:"build_id"`
	CreatedAt     time.Time       `json:"created_at"`
	Manifest      []ManifestEntry `json:"manifest"`
}

type snapshotConfig struct {
	mu        sync.Mutex // serialises snapshot writes
	timerMu   sync.Mutex
	timer     *time.Timer
	extraDirs []string
	extraFile []string
	buildID   string
	disabled  bool
	// applied holds archive workbook base names whose data this instance has loaded. Once tracking is on,
	// a snapshot only lists those files, so uploads handled by OTHER instances are replayed on the next
	// boot instead of being assumed present.
	applied  sync.Map
	tracking atomic.Bool
	// rebuild, when set, replays the whole archive into separate stores and returns their
	// exported state, so a full rebuild can run in the background while the old state is served.
	rebuild func(ctx context.Context) (bq, fs []byte, err error)
	// rebuildStores returns rebuilt stores directly so state can be adopted without a JSON round-trip.
	rebuildStores func(ctx context.Context) (bq, fs SnapshotStore, err error)
	// rebuildWait, when set, delays background rebuild until startup data loading closes it.
	rebuildWait <-chan struct{}
}

// withHeavy serializes memory-heavy work (full replay, background rebuild, archive-sync writes, snapshot export).
func (p *Processor) withHeavy(fn func()) {
	p.heavyMu.Lock()
	defer p.heavyMu.Unlock()
	fn()
}

// OnRebuilt runs after a background rebuild is swapped in (e.g. re-apply durable rows).
func (p *Processor) OnRebuilt(fn func()) *Processor {
	p.onRebuilt = fn
	return p
}

// WithBackgroundRebuild registers the off-line full rebuild used when the snapshot is outdated.
func (p *Processor) WithBackgroundRebuild(fn func(ctx context.Context) (bq, fs []byte, err error)) *Processor {
	p.snap.rebuild = fn
	return p
}

// WithBackgroundRebuildStores registers an off-line full rebuild returning rebuilt stores directly
// so they can be adopted without double-allocating a JSON snapshot in memory.
func (p *Processor) WithBackgroundRebuildStores(fn func(ctx context.Context) (bq, fs SnapshotStore, err error)) *Processor {
	p.snap.rebuildStores = fn
	return p
}

// WithBackgroundRebuildAfter defers background rebuild until ready is closed (so startup durable sync
// and /readyz complete without competing for memory or CPU).
func (p *Processor) WithBackgroundRebuildAfter(ready <-chan struct{}) *Processor {
	p.snap.rebuildWait = ready
	return p
}

// ImportState replaces the live replayed state (same sections as the startup snapshot).
func (p *Processor) ImportState(bqRaw, fsRaw []byte) error {
	bq, fsr, ok := p.snapshotStores()
	if !ok {
		return errors.New("snapshot not supported")
	}
	if err := fsr.ImportSnapshot(fsRaw); err != nil {
		return err
	}
	return bq.ImportSnapshot(bqRaw)
}

func (p *Processor) adoptOrImportStores(tbq, tfs SnapshotStore) error {
	bq, fsr, ok := p.snapshotStores()
	if !ok {
		return errors.New("snapshot not supported")
	}
	if adopter, ok := fsr.(SnapshotAdopter); ok {
		if err := adopter.AdoptSnapshotFrom(tfs); err != nil {
			return err
		}
	} else {
		raw, err := tfs.ExportSnapshot()
		if err != nil {
			return err
		}
		if err := fsr.ImportSnapshot(raw); err != nil {
			return err
		}
	}
	if adopter, ok := bq.(SnapshotAdopter); ok {
		return adopter.AdoptSnapshotFrom(tbq)
	}
	raw, err := tbq.ExportSnapshot()
	if err != nil {
		return err
	}
	return bq.ImportSnapshot(raw)
}

// loadAnySnapshot imports a snapshot with the current schema regardless of build or archive
// changes. Used only to serve something immediately while a background rebuild runs.
func (p *Processor) loadAnySnapshot() error {
	bq, fsr, ok := p.snapshotStores()
	if !ok {
		return errors.New("snapshot not supported")
	}
	_, err := readSnapshotFile(p.SnapshotPath(), func(meta *snapshotMeta) error {
		if meta.SchemaVersion != SnapshotSchemaVersion {
			return errors.New("snapshot unusable")
		}
		return nil
	}, bq, fsr)
	return err
}

func (p *Processor) markArchiveApplied(path string) {
	if path != "" {
		p.snap.applied.Store(filepath.Base(path), true)
	}
}

var (
	buildIDOnce sync.Once
	buildIDVal  string
)

// SnapshotParserVersion identifies the parsing/state logic a snapshot was built with.
// Bump it whenever a change to the ingestion parsers or the in-memory models would make
// an existing snapshot produce different data. Unrelated deploys keep the snapshot valid,
// so a new build no longer forces a multi-minute full archive replay.
const SnapshotParserVersion = "parser-2026-11-17-sheet-category-spelling"

// currentBuildID returns the snapshot compatibility key (schema + parser version), not a
// hash of the binary, so the snapshot survives deploys that do not change parsing.
func currentBuildID() string {
	buildIDOnce.Do(func() {
		buildIDVal = fmt.Sprintf("schema-%d/%s", SnapshotSchemaVersion, SnapshotParserVersion)
	})
	return buildIDVal
}

// WithSnapshotInputs registers extra directories / files (product master, targets,
// seed workbooks) whose contents feed the in-memory state, so a change to any of
// them invalidates the snapshot.
func (p *Processor) WithSnapshotInputs(dirs []string, files []string) *Processor {
	p.snap.extraDirs = append(p.snap.extraDirs, dirs...)
	p.snap.extraFile = append(p.snap.extraFile, files...)
	return p
}

func (p *Processor) snapshotStores() (SnapshotStore, SnapshotStore, bool) {
	if p.snap.disabled || p.archiveDir == "" {
		return nil, nil, false
	}
	bq, ok1 := p.bqRepo.(SnapshotStore)
	fsr, ok2 := p.fsRepo.(SnapshotStore)
	if !ok1 || !ok2 {
		return nil, nil, false
	}
	return bq, fsr, true
}

// SnapshotPath is where the startup snapshot lives.
func (p *Processor) SnapshotPath() string {
	if p.archiveDir == "" {
		return ""
	}
	return filepath.Join(p.archiveDir, snapshotDirName, snapshotFileName)
}

func (p *Processor) buildID() string {
	if p.snap.buildID != "" {
		return p.snap.buildID
	}
	return currentBuildID()
}

func fileSHA256Hex(path string) string {
	f, err := os.Open(path)
	if err != nil {
		return ""
	}
	defer f.Close()
	h := sha256.New()
	if _, err := io.Copy(h, f); err != nil {
		return ""
	}
	return hex.EncodeToString(h.Sum(nil))
}

// buildManifest lists every input file (sorted) with size and mtime (plus SHA256 for non-archive inputs
// so container image rebuilds that only refresh mtimes do not falsely invalidate the snapshot).
func (p *Processor) buildManifest() ([]ManifestEntry, error) {
	var out []ManifestEntry
	addDir := func(label, root string, hashContent bool) error {
		if root == "" {
			return nil
		}
		err := filepath.WalkDir(root, func(path string, d fs.DirEntry, err error) error {
			if err != nil {
				if path == root && errors.Is(err, fs.ErrNotExist) {
					return fs.SkipDir
				}
				return err
			}
			if d.IsDir() {
				if d.Name() == snapshotDirName || d.Name() == "_jobs" {
					return fs.SkipDir
				}
				return nil
			}
			info, err := d.Info()
			if err != nil {
				return err
			}
			rel, _ := filepath.Rel(root, path)
			entry := ManifestEntry{
				Path:    label + ":" + filepath.ToSlash(rel),
				Size:    info.Size(),
				ModTime: info.ModTime().UnixNano(),
			}
			if hashContent {
				entry.SHA256 = fileSHA256Hex(path)
			}
			out = append(out, entry)
			return nil
		})
		if errors.Is(err, fs.SkipDir) {
			return nil
		}
		return err
	}
	if err := addDir("archive", p.archiveDir, false); err != nil {
		return nil, err
	}
	for i, d := range p.snap.extraDirs {
		if filepath.Clean(d) == filepath.Clean(p.archiveDir) {
			continue
		}
		if err := addDir(fmt.Sprintf("extra%d", i), d, true); err != nil {
			return nil, err
		}
	}
	for _, f := range p.snap.extraFile {
		info, err := os.Stat(f)
		if err != nil {
			out = append(out, ManifestEntry{Path: "file:" + f, Size: -1})
			continue
		}
		out = append(out, ManifestEntry{
			Path:    "file:" + f,
			Size:    info.Size(),
			ModTime: info.ModTime().UnixNano(),
			SHA256:  fileSHA256Hex(f),
		})
	}
	sort.Slice(out, func(i, j int) bool { return out[i].Path < out[j].Path })
	return out, nil
}

// WriteSnapshot captures the current in-memory dataset, streaming it straight to the gzip file
// under heavyMu so it never overlaps a replay or allocates a full-dataset byte buffer.
func (p *Processor) WriteSnapshot() error {
	var err error
	p.withHeavy(func() { err = p.writeSnapshotGated() })
	return err
}

func (p *Processor) writeSnapshotGated() error {
	bq, fsr, ok := p.snapshotStores()
	if !ok {
		return nil
	}
	p.snap.mu.Lock()
	defer p.snap.mu.Unlock()

	before, err := p.buildManifest()
	if err != nil {
		return fmt.Errorf("snapshot manifest: %w", err)
	}
	manifest := before
	if p.snap.tracking.Load() {
		kept := before[:0:0]
		for _, e := range before {
			if strings.HasPrefix(e.Path, "archive:") && !isArchiveMetadataPath(e.Path) {
				if _, ok := p.snap.applied.Load(filepath.Base(e.Path)); !ok {
					continue
				}
			}
			kept = append(kept, e)
		}
		manifest = kept
	}

	head, err := json.Marshal(snapshotMeta{
		SchemaVersion: SnapshotSchemaVersion,
		BuildID:       p.buildID(),
		CreatedAt:     time.Now().UTC(),
		Manifest:      manifest,
	})
	if err != nil {
		return fmt.Errorf("snapshot encode: %w", err)
	}

	target := p.SnapshotPath()
	if err := os.MkdirAll(filepath.Dir(target), 0o755); err != nil {
		return fmt.Errorf("snapshot mkdir: %w", err)
	}
	tmp, err := os.CreateTemp(filepath.Dir(target), ".state-*.tmp")
	if err != nil {
		return fmt.Errorf("snapshot temp: %w", err)
	}
	tmpName := tmp.Name()
	abort := func() {
		_ = tmp.Close()
		_ = os.Remove(tmpName)
	}

	cw := &countingWriter{w: tmp}
	bw := bufio.NewWriterSize(cw, 64*1024)
	zw := gzip.NewWriter(bw)

	if _, err := zw.Write(head[:len(head)-1]); err != nil {
		_ = zw.Close()
		abort()
		return fmt.Errorf("snapshot write: %w", err)
	}
	if _, err := zw.Write([]byte(`,"bigquery":`)); err != nil {
		_ = zw.Close()
		abort()
		return fmt.Errorf("snapshot write: %w", err)
	}
	if err := writeStoreSnapshot(zw, bq); err != nil {
		_ = zw.Close()
		abort()
		return err
	}
	if _, err := zw.Write([]byte(`,"firestore":`)); err != nil {
		_ = zw.Close()
		abort()
		return fmt.Errorf("snapshot write: %w", err)
	}
	if err := writeStoreSnapshot(zw, fsr); err != nil {
		_ = zw.Close()
		abort()
		return err
	}
	if _, err := zw.Write([]byte("}\n")); err != nil {
		_ = zw.Close()
		abort()
		return fmt.Errorf("snapshot write: %w", err)
	}
	if err := zw.Close(); err != nil {
		abort()
		return fmt.Errorf("snapshot gzip: %w", err)
	}
	if err := bw.Flush(); err != nil {
		abort()
		return fmt.Errorf("snapshot flush: %w", err)
	}

	after, err := p.buildManifest()
	if err != nil {
		abort()
		return fmt.Errorf("snapshot manifest: %w", err)
	}
	if !reflect.DeepEqual(before, after) {
		abort()
		return errors.New("snapshot skipped: archive changed while capturing state")
	}

	if err := tmp.Sync(); err != nil {
		abort()
		return fmt.Errorf("snapshot sync: %w", err)
	}
	if err := tmp.Close(); err != nil {
		_ = os.Remove(tmpName)
		return fmt.Errorf("snapshot close: %w", err)
	}
	if err := os.Rename(tmpName, target); err != nil {
		_ = os.Remove(tmpName)
		return fmt.Errorf("snapshot rename: %w", err)
	}
	log.Printf("[Tashil Snapshot] Wrote %s (%d bytes, %d input files)", target, cw.n, len(manifest))
	return nil
}

func writeStoreSnapshot(w io.Writer, store SnapshotStore) error {
	if ss, ok := store.(StreamingSnapshotStore); ok {
		return ss.StreamSnapshot(w)
	}
	raw, err := store.ExportSnapshot()
	if err != nil {
		return err
	}
	_, err = w.Write(raw)
	return err
}

// ScheduleSnapshot writes a snapshot shortly after the last data change (debounced).
func (p *Processor) ScheduleSnapshot() {
	if _, _, ok := p.snapshotStores(); !ok || p.replaying.Load() {
		return
	}
	p.snap.timerMu.Lock()
	defer p.snap.timerMu.Unlock()
	if p.snap.timer != nil {
		p.snap.timer.Stop()
	}
	p.snap.timer = time.AfterFunc(snapshotDebounce, func() {
		if err := p.WriteSnapshot(); err != nil {
			log.Printf("[Tashil Snapshot] %v", err)
		}
	})
}

// loadSnapshot restores state from the snapshot if it is present, intact and current.
func (p *Processor) loadSnapshot() error {
	_, err := p.loadSnapshotIncremental()
	return err
}

// isArchiveMetadataPath reports manifest paths that hold archive metadata, not uploaded workbooks.
// They change on every upload (sidecars, legacy index, tombstones) and do not need a data replay.
func isArchiveMetadataPath(path string) bool {
	if !strings.HasPrefix(path, "archive:") {
		return false
	}
	rel := strings.TrimPrefix(path, "archive:")
	base := rel
	if i := strings.LastIndex(rel, "/"); i >= 0 {
		base = rel[i+1:]
	}
	return base == "index.json" || base == "deleted_tombstones.json" || strings.HasSuffix(base, ".tmp") ||
		strings.Contains(rel, "/"+archiveSidecarDir+"/") || strings.HasPrefix(rel, "_")
}

func nonArchiveManifestEqual(old, cur ManifestEntry) bool {
	if old.Size != cur.Size {
		return false
	}
	if old.SHA256 != "" && cur.SHA256 != "" {
		return old.SHA256 == cur.SHA256
	}
	return old.ModTime == cur.ModTime
}

// diffSnapshotManifest compares the snapshot's inputs with the files on disk. It returns the archived
// workbooks that are new or changed since the snapshot. needFull is true when a workbook was removed or a
// non-archive input (seed files) changed; those cannot be applied incrementally.
func diffSnapshotManifest(snap, current []ManifestEntry) (added []string, needFull bool) {
	snapMap := make(map[string]ManifestEntry, len(snap))
	for _, e := range snap {
		snapMap[e.Path] = e
	}
	curMap := make(map[string]bool, len(current))
	for _, e := range current {
		curMap[e.Path] = true
		old, ok := snapMap[e.Path]
		if ok {
			if strings.HasPrefix(e.Path, "archive:") {
				if old.Size == e.Size && old.ModTime == e.ModTime {
					continue
				}
			} else if nonArchiveManifestEqual(old, e) {
				continue
			}
		}
		if isArchiveMetadataPath(e.Path) {
			continue
		}
		if !strings.HasPrefix(e.Path, "archive:") {
			return nil, true
		}
		added = append(added, strings.TrimPrefix(e.Path, "archive:"))
	}
	for _, e := range snap {
		if !curMap[e.Path] && !isArchiveMetadataPath(e.Path) {
			return nil, true
		}
	}
	return added, false
}

// loadSnapshotIncremental restores the snapshot and returns the archived workbooks added since it was
// written; the caller replays only those files.
func (p *Processor) loadSnapshotIncremental() ([]string, error) {
	bq, fsr, ok := p.snapshotStores()
	if !ok {
		return nil, errors.New("snapshot not supported")
	}
	current, err := p.buildManifest()
	if err != nil {
		return nil, fmt.Errorf("snapshot manifest: %w", err)
	}
	var added []string
	meta, err := readSnapshotFile(p.SnapshotPath(), func(m *snapshotMeta) error {
		if m.SchemaVersion != SnapshotSchemaVersion {
			return fmt.Errorf("snapshot schema %d != %d", m.SchemaVersion, SnapshotSchemaVersion)
		}
		if m.BuildID == "" || m.BuildID != p.buildID() {
			return errors.New("snapshot was written by a different server build")
		}
		var needFull bool
		added, needFull = diffSnapshotManifest(m.Manifest, current)
		if needFull {
			return fmt.Errorf("snapshot stale: archive files changed (%d in snapshot, %d on disk)", len(m.Manifest), len(current))
		}
		return nil
	}, bq, fsr)
	if err != nil {
		return nil, err
	}
	for _, e := range meta.Manifest {
		if strings.HasPrefix(e.Path, "archive:") && !isArchiveMetadataPath(e.Path) {
			p.markArchiveApplied(e.Path)
		}
	}
	return added, nil
}

// readSnapshotFile streams a gzipped JSON snapshot into bq and fsr. Because metadata fields
// (schema_version, build_id, manifest) are written before bigquery/firestore, validate runs
// before decoding the large bigquery section so stale/mismatched snapshots fail without reading it.
func readSnapshotFile(path string, validate func(*snapshotMeta) error, bq, fsr SnapshotStore) (*snapshotMeta, error) {
	f, err := os.Open(path)
	if err != nil {
		return nil, fmt.Errorf("no snapshot: %w", err)
	}
	defer f.Close()
	zr, err := gzip.NewReader(f)
	if err != nil {
		return nil, fmt.Errorf("snapshot corrupt: %w", err)
	}
	defer zr.Close()

	dec := json.NewDecoder(zr)
	tok, err := dec.Token()
	if err != nil {
		return nil, fmt.Errorf("snapshot corrupt: %w", err)
	}
	if d, ok := tok.(json.Delim); !ok || d != '{' {
		return nil, errors.New("snapshot corrupt: expected object")
	}

	var (
		meta      snapshotMeta
		sawMeta   bool
		validated bool
		sawBQ     bool
		sawFS     bool
		deferredB json.RawMessage
		deferredF json.RawMessage
	)
	tryValidate := func() error {
		if validated || !sawMeta || meta.SchemaVersion == 0 || meta.BuildID == "" {
			return nil
		}
		if err := validate(&meta); err != nil {
			return err
		}
		validated = true
		return nil
	}
	importStore := func(store SnapshotStore) error {
		if ds, ok := store.(DecoderSnapshotStore); ok {
			if err := ds.ImportSnapshotFromDecoder(dec); err != nil {
				return fmt.Errorf("snapshot corrupt: %w", err)
			}
			return nil
		}
		var raw json.RawMessage
		if err := dec.Decode(&raw); err != nil {
			return fmt.Errorf("snapshot corrupt: %w", err)
		}
		if len(raw) == 0 {
			return errors.New("snapshot corrupt: missing sections")
		}
		return store.ImportSnapshot(raw)
	}

	for dec.More() {
		kt, err := dec.Token()
		if err != nil {
			return nil, fmt.Errorf("snapshot corrupt: %w", err)
		}
		key, ok := kt.(string)
		if !ok {
			return nil, errors.New("snapshot corrupt: expected key")
		}
		switch key {
		case "schema_version":
			if err := dec.Decode(&meta.SchemaVersion); err != nil {
				return nil, fmt.Errorf("snapshot corrupt: %w", err)
			}
		case "build_id":
			if err := dec.Decode(&meta.BuildID); err != nil {
				return nil, fmt.Errorf("snapshot corrupt: %w", err)
			}
		case "created_at":
			if err := dec.Decode(&meta.CreatedAt); err != nil {
				return nil, fmt.Errorf("snapshot corrupt: %w", err)
			}
		case "manifest":
			if err := dec.Decode(&meta.Manifest); err != nil {
				return nil, fmt.Errorf("snapshot corrupt: %w", err)
			}
			sawMeta = true
		case "bigquery":
			sawBQ = true
			if err := tryValidate(); err != nil {
				return nil, err
			}
			if validated {
				if err := importStore(bq); err != nil {
					return nil, err
				}
			} else {
				if err := dec.Decode(&deferredB); err != nil {
					return nil, fmt.Errorf("snapshot corrupt: %w", err)
				}
			}
		case "firestore":
			sawFS = true
			if err := tryValidate(); err != nil {
				return nil, err
			}
			if validated {
				if err := importStore(fsr); err != nil {
					return nil, err
				}
			} else {
				if err := dec.Decode(&deferredF); err != nil {
					return nil, fmt.Errorf("snapshot corrupt: %w", err)
				}
			}
		default:
			var skip json.RawMessage
			if err := dec.Decode(&skip); err != nil {
				return nil, fmt.Errorf("snapshot corrupt: %w", err)
			}
		}
	}

	if _, err := dec.Token(); err != nil {
		return nil, fmt.Errorf("snapshot corrupt: %w", err)
	}
	if _, err := io.Copy(io.Discard, zr); err != nil {
		return nil, fmt.Errorf("snapshot corrupt: %w", err)
	}
	if !validated {
		if err := validate(&meta); err != nil {
			return nil, err
		}
	}
	if !sawBQ || !sawFS {
		return nil, errors.New("snapshot corrupt: missing sections")
	}
	if len(deferredF) > 0 {
		if err := fsr.ImportSnapshot(deferredF); err != nil {
			return nil, err
		}
	}
	if len(deferredB) > 0 {
		if err := bq.ImportSnapshot(deferredB); err != nil {
			return nil, err
		}
	}
	return &meta, nil
}

// RestoreOrReplay loads the startup snapshot when valid; otherwise it performs
// the full archive replay and writes a fresh snapshot. It returns which path was used.
func (p *Processor) RestoreOrReplay(ctx context.Context) (string, error) {
	p.snap.tracking.Store(true)
	start := time.Now()
	if added, err := p.loadSnapshotIncremental(); err == nil {
		log.Printf("[Tashil Snapshot] Startup restored from snapshot %s in %s", p.SnapshotPath(), time.Since(start).Round(time.Millisecond))
		if len(added) == 0 {
			return "snapshot", nil
		}
		// Apply only the uploads made since the snapshot instead of replaying the whole archive.
		incStart := time.Now()
		rerr := p.replayArchivedPaths(ctx, added)
		log.Printf("[Tashil Snapshot] Incremental replay of %d new archive file(s) took %s", len(added), time.Since(incStart).Round(time.Millisecond))
		if rerr == nil {
			p.ScheduleSnapshot()
		}
		return "snapshot+incremental", rerr
	} else {
		log.Printf("[Tashil Snapshot] Snapshot not used (%v); falling back to full archive replay", err)
	}
	if p.snap.rebuildStores != nil || p.snap.rebuild != nil {
		if err := p.loadAnySnapshot(); err == nil {
			log.Printf("[Tashil Snapshot] Serving the previous snapshot now; full rebuild runs in the background")
			go p.runBackgroundRebuild(ctx)
			return "stale-snapshot+background-rebuild", nil
		}
	}
	// Make sure a partially imported snapshot can never leak into the replayed state.
	_ = p.bqRepo.ClearTenantData(ctx, "all")
	_ = p.fsRepo.ClearTenantData(ctx, "all")
	var err error
	p.withHeavy(func() {
		replayStart := time.Now()
		err = p.ReplayArchivedFilesToDatabase(ctx)
		log.Printf("[Tashil Snapshot] Full archive replay took %s", time.Since(replayStart).Round(time.Millisecond))
		if err == nil {
			if werr := p.writeSnapshotGated(); werr != nil {
				log.Printf("[Tashil Snapshot] Could not write snapshot after replay: %v", werr)
			}
		}
	})
	return "replay", err
}

// isSnapshotMutation reports whether a successful request may have changed replayed data.
func IsSnapshotMutation(method, path string) bool {
	if method == "GET" || method == "HEAD" || method == "OPTIONS" {
		return false
	}
	return strings.HasPrefix(path, "/api/v1/ingest/") ||
		strings.HasPrefix(path, "/api/v1/product-master") ||
		strings.HasPrefix(path, "/api/v1/analytics/targets")
}

func (p *Processor) holdRebuildLease(ctx context.Context) (ok bool, release func(), err error) {
	if p.syncLease == nil {
		return true, func() {}, nil
	}
	holder := syncLeaseHolder()
	ok, err = p.syncLease.TryAcquireLease(ctx, snapshotRebuildLease, holder, archiveSyncLeaseTTL)
	if err != nil || !ok {
		return false, func() {}, err
	}
	stop := make(chan struct{})
	done := make(chan struct{})
	go func() {
		defer close(done)
		t := time.NewTicker(archiveSyncLeaseTTL / 3)
		defer t.Stop()
		for {
			select {
			case <-stop:
				return
			case <-t.C:
				if _, err := p.syncLease.TryAcquireLease(context.Background(), snapshotRebuildLease, holder, archiveSyncLeaseTTL); err != nil {
					log.Printf("WARN [lease] %s renew: %v", snapshotRebuildLease, err)
				}
			}
		}
	}()
	return true, func() {
		close(stop)
		<-done
		rctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
		defer cancel()
		if err := p.syncLease.ReleaseLease(rctx, snapshotRebuildLease, holder); err != nil {
			log.Printf("WARN [lease] %s release: %v", snapshotRebuildLease, err)
		}
	}, nil
}

func (p *Processor) tryAdoptSnapshot(ctx context.Context) bool {
	var adopted bool
	var added []string
	p.withHeavy(func() {
		var err error
		added, err = p.loadSnapshotIncremental()
		if err != nil {
			return
		}
		adopted = true
	})
	if adopted && len(added) > 0 {
		_ = p.replayArchivedPaths(ctx, added)
	}
	return adopted
}

func (p *Processor) acquireRebuild(ctx context.Context) (run bool, release func()) {
	if p.syncLease == nil {
		return true, func() {}
	}
	deadline := time.Now().Add(rebuildFollowerMaxWait)
	for {
		ok, rel, err := p.holdRebuildLease(ctx)
		if err != nil {
			log.Printf("WARN [Tashil Snapshot] rebuild lease: %v; rebuilding locally", err)
			return true, func() {}
		}
		if ok {
			return true, rel
		}
		if p.tryAdoptSnapshot(ctx) {
			log.Printf("[Tashil Snapshot] Adopted the snapshot rebuilt by another instance")
			return false, func() {}
		}
		if time.Now().After(deadline) {
			log.Printf("[Tashil Snapshot] Waited %s for another instance's rebuild; rebuilding locally", rebuildFollowerMaxWait)
			return true, func() {}
		}
		select {
		case <-ctx.Done():
			return false, func() {}
		case <-time.After(rebuildFollowerPoll):
		}
	}
}

func (p *Processor) runBackgroundRebuild(ctx context.Context) {
	if p.snap.rebuildWait != nil {
		select {
		case <-p.snap.rebuildWait:
		case <-ctx.Done():
			return
		}
	}
	if !p.rebuilding.CompareAndSwap(false, true) {
		log.Printf("[Tashil Snapshot] Background rebuild already running on this instance; skipped")
		return
	}
	defer p.rebuilding.Store(false)

	run, release := p.acquireRebuild(ctx)
	defer release()
	if !run {
		return
	}

	start := time.Now()
	swapped := false
	p.withHeavy(func() {
		if p.snap.rebuildStores != nil {
			tbq, tfs, err := p.snap.rebuildStores(ctx)
			if err != nil {
				log.Printf("[Tashil Snapshot] Background rebuild failed after %s: %v", time.Since(start).Round(time.Millisecond), err)
				return
			}
			if err := p.adoptOrImportStores(tbq, tfs); err != nil {
				log.Printf("[Tashil Snapshot] Background rebuild adopt failed: %v", err)
				return
			}
			tbq, tfs = nil, nil
		} else if p.snap.rebuild != nil {
			bqRaw, fsRaw, err := p.snap.rebuild(ctx)
			if err != nil {
				log.Printf("[Tashil Snapshot] Background rebuild failed after %s: %v", time.Since(start).Round(time.Millisecond), err)
				return
			}
			if err := p.ImportState(bqRaw, fsRaw); err != nil {
				log.Printf("[Tashil Snapshot] Background rebuild import failed: %v", err)
				return
			}
			bqRaw, fsRaw = nil, nil
		} else {
			return
		}
		swapped = true
		runtime.GC()
		debug.FreeOSMemory()

		// Everything on disk at rebuild time is now loaded.
		if man, err := p.buildManifest(); err == nil {
			for _, e := range man {
				if strings.HasPrefix(e.Path, "archive:") && !isArchiveMetadataPath(e.Path) {
					p.markArchiveApplied(e.Path)
				}
			}
		}
		log.Printf("[Tashil Snapshot] Background rebuild swapped in after %s", time.Since(start).Round(time.Millisecond))
		if err := p.writeSnapshotGated(); err != nil {
			log.Printf("[Tashil Snapshot] Could not write snapshot after background rebuild: %v", err)
		}
	})
	if swapped && p.onRebuilt != nil {
		p.onRebuilt()
	}
}

type countingWriter struct {
	w io.Writer
	n int64
}

func (c *countingWriter) Write(b []byte) (int, error) {
	n, err := c.w.Write(b)
	c.n += int64(n)
	return n, err
}
