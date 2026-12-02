package firestore

import (
	"context"
	"encoding/json"
	"fmt"
	"strings"
	"time"

	cloudFirestore "cloud.google.com/go/firestore"
	"google.golang.org/api/iterator"
	"google.golang.org/grpc/codes"
	"google.golang.org/grpc/status"

	"github.com/tashil/data-sharing/backend/internal/service/arabicqa"
)

const (
	chatWorkspacesCollection = "oos_chat_workspaces"
	savedReportsSubcol       = "saved_reports"
	dailyUsageSubcol         = "daily_usage"
	questionLogsCollection   = "oos_chat_question_logs"
	aiUsageCollection        = "oos_chat_ai_usage"
	maxSavedReportJSONBytes  = 800 * 1024 // 800 KiB safety margin under Firestore's 1 MiB doc cap
)

var (
	_ arabicqa.ChatStore    = (*Client)(nil)
	_ arabicqa.AIUsageStore = (*Client)(nil)
)

type chatMemoryState struct {
	aiUsage map[string]int64
	quotas  map[string]int
	logs    []arabicqa.QuestionLogEntry
	reports map[string]map[string]arabicqa.SavedReport
}

func (c *Client) ensureChatMemLocked() *chatMemoryState {
	if c.chatMem == nil {
		c.chatMem = &chatMemoryState{
			quotas:  make(map[string]int),
			reports: make(map[string]map[string]arabicqa.SavedReport),
		}
	}
	return c.chatMem
}

func chatWorkspaceDocID(tenantID, userID string) (slug, cleanUID, docID string, err error) {
	slug = normalizeFirestoreTenantSlug(tenantID)
	cleanUID = strings.TrimSpace(userID)
	if slug == "" || cleanUID == "" {
		return "", "", "", fmt.Errorf("tenant_id and user_id are required")
	}
	if strings.Contains(cleanUID, "/") || cleanUID == "." || cleanUID == ".." {
		return "", "", "", fmt.Errorf("invalid user_id")
	}
	return slug, cleanUID, slug + "__" + cleanUID, nil
}

type firestoreDailyQuotaDoc struct {
	TenantID  string    `firestore:"tenant_id"`
	UserID    string    `firestore:"user_id"`
	DayUTC    string    `firestore:"day_utc"`
	UsedCount int       `firestore:"used_count"`
	UpdatedAt time.Time `firestore:"updated_at"`
}

// firestoreSavedReportDoc stores scalar fields for indexing plus JSON-encoded Report
// (avoiding Firestore's nested-array restriction on [][]ReportCell while preserving exact cell types).
type firestoreSavedReportDoc struct {
	ID           string     `firestore:"id"`
	TenantID     string     `firestore:"tenant_id"`
	UserID       string     `firestore:"user_id"`
	TitleAR      string     `firestore:"title_ar"`
	Question     string     `firestore:"question"`
	Mode         string     `firestore:"mode"`
	Pinned       bool       `firestore:"pinned"`
	PinnedAt     *time.Time `firestore:"pinned_at,omitempty"`
	SnapshotJSON string     `firestore:"snapshot_json"`
	CreatedAt    time.Time  `firestore:"created_at"`
	UpdatedAt    time.Time  `firestore:"updated_at"`
	LastRunAt    time.Time  `firestore:"last_run_at"`
}

func toFirestoreSavedReportDoc(r arabicqa.SavedReport) (*firestoreSavedReportDoc, error) {
	var snapJSON string
	if r.Snapshot != nil {
		raw, err := json.Marshal(r.Snapshot)
		if err != nil {
			return nil, fmt.Errorf("marshal saved report payload: %w", err)
		}
		if len(raw) > maxSavedReportJSONBytes {
			return nil, arabicqa.ErrSavedReportTooLarge
		}
		snapJSON = string(raw)
	}
	var pinnedAt *time.Time
	if r.PinnedAt != nil {
		t := r.PinnedAt.UTC()
		pinnedAt = &t
	}
	return &firestoreSavedReportDoc{
		ID:           r.ID,
		TenantID:     normalizeFirestoreTenantSlug(r.TenantID),
		UserID:       strings.TrimSpace(r.UserID),
		TitleAR:      r.TitleAR,
		Question:     r.Question,
		Mode:         string(r.Mode),
		Pinned:       r.Pinned,
		PinnedAt:     pinnedAt,
		SnapshotJSON: snapJSON,
		CreatedAt:    r.CreatedAt.UTC(),
		UpdatedAt:    r.UpdatedAt.UTC(),
		LastRunAt:    r.LastRunAt.UTC(),
	}, nil
}

func fromFirestoreSavedReportDoc(d firestoreSavedReportDoc) (*arabicqa.SavedReport, error) {
	var rep *arabicqa.Report
	if strings.TrimSpace(d.SnapshotJSON) != "" {
		var parsed arabicqa.Report
		if err := json.Unmarshal([]byte(d.SnapshotJSON), &parsed); err != nil {
			return nil, fmt.Errorf("unmarshal saved report payload: %w", err)
		}
		rep = &parsed
	}
	mode := arabicqa.SaveMode(d.Mode)
	if mode != arabicqa.SaveModeRerun {
		mode = arabicqa.SaveModeSnapshot
	}
	return &arabicqa.SavedReport{
		ID:        d.ID,
		TenantID:  "tenant-" + d.TenantID,
		UserID:    d.UserID,
		TitleAR:   d.TitleAR,
		Question:  d.Question,
		Mode:      mode,
		Pinned:    d.Pinned,
		PinnedAt:  d.PinnedAt,
		Snapshot:  rep,
		CreatedAt: d.CreatedAt.UTC(),
		UpdatedAt: d.UpdatedAt.UTC(),
		LastRunAt: d.LastRunAt.UTC(),
	}, nil
}

// CheckAndIncrementDailyCap atomically checks and increments (tenantID, userID, UTC day) usage.
// Returns *arabicqa.QuotaExceededError when Used >= dailyLimit.
func (c *Client) CheckAndIncrementDailyCap(ctx context.Context, tenantID, userID string, dailyLimit int, now time.Time) (arabicqa.QuotaStatus, error) {
	slug, cleanUID, wsID, err := chatWorkspaceDocID(tenantID, userID)
	if err != nil {
		return arabicqa.QuotaStatus{}, err
	}
	if dailyLimit <= 0 {
		dailyLimit = arabicqa.DefaultDailyQuestionCap
	}
	dayUTC, resetAt := arabicqa.QuotaWindowUTC(now)

	if c.fsClient != nil {
		docRef := c.fsClient.Collection(chatWorkspacesCollection).Doc(wsID).Collection(dailyUsageSubcol).Doc(dayUTC)
		var usedAfter int
		allowed := false
		txErr := c.fsClient.RunTransaction(ctx, func(ctx context.Context, tx *cloudFirestore.Transaction) error {
			snap, err := tx.Get(docRef)
			used := 0
			if err != nil {
				if status.Code(err) != codes.NotFound {
					return err
				}
			} else {
				var existing firestoreDailyQuotaDoc
				if err := snap.DataTo(&existing); err != nil {
					return err
				}
				used = existing.UsedCount
			}
			if used >= dailyLimit {
				usedAfter = used
				allowed = false
				return nil
			}
			usedAfter = used + 1
			allowed = true
			return tx.Set(docRef, firestoreDailyQuotaDoc{
				TenantID:  slug,
				UserID:    cleanUID,
				DayUTC:    dayUTC,
				UsedCount: usedAfter,
				UpdatedAt: now.UTC(),
			})
		})
		if txErr != nil {
			return arabicqa.QuotaStatus{}, fmt.Errorf("firestore quota txn: %w", txErr)
		}
		rem := dailyLimit - usedAfter
		if rem < 0 {
			rem = 0
		}
		qs := arabicqa.QuotaStatus{
			Limit:     dailyLimit,
			Used:      usedAfter,
			Remaining: rem,
			DayUTC:    dayUTC,
			ResetAt:   resetAt,
		}
		if !allowed {
			return qs, &arabicqa.QuotaExceededError{Quota: qs}
		}
		return qs, nil
	}

	c.chatMu.Lock()
	defer c.chatMu.Unlock()
	mem := c.ensureChatMemLocked()
	key := wsID + "::" + dayUTC
	used := mem.quotas[key]
	if used >= dailyLimit {
		qs := arabicqa.QuotaStatus{
			Limit:     dailyLimit,
			Used:      used,
			Remaining: 0,
			DayUTC:    dayUTC,
			ResetAt:   resetAt,
		}
		return qs, &arabicqa.QuotaExceededError{Quota: qs}
	}
	used++
	mem.quotas[key] = used
	rem := dailyLimit - used
	if rem < 0 {
		rem = 0
	}
	return arabicqa.QuotaStatus{
		Limit:     dailyLimit,
		Used:      used,
		Remaining: rem,
		DayUTC:    dayUTC,
		ResetAt:   resetAt,
	}, nil
}

// GetDailyQuota returns the current daily usage for (tenantID, userID) without incrementing.
func (c *Client) GetDailyQuota(ctx context.Context, tenantID, userID string, dailyLimit int, now time.Time) (arabicqa.QuotaStatus, error) {
	_, _, wsID, err := chatWorkspaceDocID(tenantID, userID)
	if err != nil {
		return arabicqa.QuotaStatus{}, err
	}
	if dailyLimit <= 0 {
		dailyLimit = arabicqa.DefaultDailyQuestionCap
	}
	dayUTC, resetAt := arabicqa.QuotaWindowUTC(now)

	if c.fsClient != nil {
		docRef := c.fsClient.Collection(chatWorkspacesCollection).Doc(wsID).Collection(dailyUsageSubcol).Doc(dayUTC)
		snap, err := docRef.Get(ctx)
		used := 0
		if err != nil {
			if status.Code(err) != codes.NotFound {
				return arabicqa.QuotaStatus{}, fmt.Errorf("firestore get quota: %w", err)
			}
		} else {
			var existing firestoreDailyQuotaDoc
			if err := snap.DataTo(&existing); err == nil {
				used = existing.UsedCount
			}
		}
		rem := dailyLimit - used
		if rem < 0 {
			rem = 0
		}
		return arabicqa.QuotaStatus{
			Limit:     dailyLimit,
			Used:      used,
			Remaining: rem,
			DayUTC:    dayUTC,
			ResetAt:   resetAt,
		}, nil
	}

	c.chatMu.Lock()
	defer c.chatMu.Unlock()
	mem := c.ensureChatMemLocked()
	used := mem.quotas[wsID+"::"+dayUTC]
	rem := dailyLimit - used
	if rem < 0 {
		rem = 0
	}
	return arabicqa.QuotaStatus{
		Limit:     dailyLimit,
		Used:      used,
		Remaining: rem,
		DayUTC:    dayUTC,
		ResetAt:   resetAt,
	}, nil
}

// RecordQuestionLog stores a PII-free question telemetry record (strictly tenant_id + user_id + redacted question).
func (c *Client) RecordQuestionLog(ctx context.Context, entry arabicqa.QuestionLogEntry) error {
	slug, cleanUID, _, err := chatWorkspaceDocID(entry.TenantID, entry.UserID)
	if err != nil {
		return err
	}
	entry.TenantID = slug
	entry.UserID = cleanUID
	entry.QuestionRedacted = arabicqa.RedactQuestionPII(entry.QuestionRedacted)
	if entry.CreatedAt.IsZero() {
		entry.CreatedAt = time.Now().UTC()
	}

	if c.fsClient != nil {
		id := strings.TrimSpace(entry.ID)
		if id == "" {
			id = fmt.Sprintf("qlog_%d", time.Now().UTC().UnixNano())
			entry.ID = id
		}
		if _, err := c.fsClient.Collection(questionLogsCollection).Doc(id).Set(ctx, entry); err != nil {
			return fmt.Errorf("firestore save question log: %w", err)
		}
		return nil
	}

	c.chatMu.Lock()
	defer c.chatMu.Unlock()
	mem := c.ensureChatMemLocked()
	mem.logs = append(mem.logs, entry)
	return nil
}

// ListQuestionLogsBetween returns question logs with from <= created_at < to, newest first, capped at
// limit (<=0 means 20000). It serves the Super Admin AI-usage page; it is not tenant scoped.
func (c *Client) ListQuestionLogsBetween(ctx context.Context, from, to time.Time, limit int) ([]arabicqa.QuestionLogEntry, error) {
	if limit <= 0 {
		limit = 20000
	}
	if c.fsClient != nil {
		it := c.fsClient.Collection(questionLogsCollection).
			Where("created_at", ">=", from.UTC()).
			Where("created_at", "<", to.UTC()).
			OrderBy("created_at", cloudFirestore.Desc).
			Limit(limit).
			Documents(ctx)
		defer it.Stop()
		var out []arabicqa.QuestionLogEntry
		for {
			snap, err := it.Next()
			if err == iterator.Done {
				break
			}
			if err != nil {
				return nil, fmt.Errorf("firestore list question logs: %w", err)
			}
			var e arabicqa.QuestionLogEntry
			if err := snap.DataTo(&e); err == nil {
				out = append(out, e)
			}
		}
		return out, nil
	}
	c.chatMu.Lock()
	defer c.chatMu.Unlock()
	mem := c.ensureChatMemLocked()
	var out []arabicqa.QuestionLogEntry
	for i := len(mem.logs) - 1; i >= 0 && len(out) < limit; i-- {
		e := mem.logs[i]
		if !e.CreatedAt.Before(from) && e.CreatedAt.Before(to) {
			out = append(out, e)
		}
	}
	return out, nil
}

// ListQuestionLogsForTest returns recorded question logs in mock/emulator tests.
func (c *Client) ListQuestionLogsForTest(ctx context.Context, tenantID string) ([]arabicqa.QuestionLogEntry, error) {
	slug := normalizeFirestoreTenantSlug(tenantID)
	if c.fsClient != nil {
		it := c.fsClient.Collection(questionLogsCollection).Where("tenant_id", "==", slug).Documents(ctx)
		defer it.Stop()
		var out []arabicqa.QuestionLogEntry
		for {
			snap, err := it.Next()
			if err == iterator.Done {
				break
			}
			if err != nil {
				return nil, err
			}
			var e arabicqa.QuestionLogEntry
			if err := snap.DataTo(&e); err == nil {
				out = append(out, e)
			}
		}
		return out, nil
	}
	c.chatMu.Lock()
	defer c.chatMu.Unlock()
	mem := c.ensureChatMemLocked()
	var out []arabicqa.QuestionLogEntry
	for _, e := range mem.logs {
		if e.TenantID == slug {
			out = append(out, e)
		}
	}
	return out, nil
}

// CreateSavedReport creates a saved report privately scoped under oos_chat_workspaces/{tenant}__{user}/saved_reports/{id}.
func (c *Client) CreateSavedReport(ctx context.Context, report arabicqa.SavedReport) (*arabicqa.SavedReport, error) {
	_, cleanUID, wsID, err := chatWorkspaceDocID(report.TenantID, report.UserID)
	if err != nil {
		return nil, err
	}
	if strings.TrimSpace(report.ID) == "" || strings.Contains(report.ID, "/") {
		return nil, fmt.Errorf("invalid report id")
	}
	report.UserID = cleanUID
	doc, err := toFirestoreSavedReportDoc(report)
	if err != nil {
		return nil, err
	}

	if c.fsClient != nil {
		ref := c.fsClient.Collection(chatWorkspacesCollection).Doc(wsID).Collection(savedReportsSubcol).Doc(report.ID)
		if _, err := ref.Set(ctx, *doc); err != nil {
			return nil, fmt.Errorf("firestore save report: %w", err)
		}
		return fromFirestoreSavedReportDoc(*doc)
	}

	c.chatMu.Lock()
	defer c.chatMu.Unlock()
	mem := c.ensureChatMemLocked()
	if mem.reports[wsID] == nil {
		mem.reports[wsID] = make(map[string]arabicqa.SavedReport)
	}
	cp, err := fromFirestoreSavedReportDoc(*doc)
	if err != nil {
		return nil, err
	}
	mem.reports[wsID][report.ID] = *cp
	return cp, nil
}

// ListSavedReports lists saved reports owned by (tenantID, userID), sorted pinned first then newest.
func (c *Client) ListSavedReports(ctx context.Context, tenantID, userID string) ([]arabicqa.SavedReport, error) {
	_, _, wsID, err := chatWorkspaceDocID(tenantID, userID)
	if err != nil {
		return nil, err
	}

	if c.fsClient != nil {
		it := c.fsClient.Collection(chatWorkspacesCollection).Doc(wsID).Collection(savedReportsSubcol).Documents(ctx)
		defer it.Stop()
		out := make([]arabicqa.SavedReport, 0)
		for {
			snap, err := it.Next()
			if err == iterator.Done {
				break
			}
			if err != nil {
				return nil, fmt.Errorf("firestore list saved reports: %w", err)
			}
			var d firestoreSavedReportDoc
			if err := snap.DataTo(&d); err != nil {
				continue
			}
			sr, err := fromFirestoreSavedReportDoc(d)
			if err != nil {
				continue
			}
			out = append(out, *sr)
		}
		arabicqa.SortSavedReports(out)
		return out, nil
	}

	c.chatMu.Lock()
	defer c.chatMu.Unlock()
	mem := c.ensureChatMemLocked()
	bucket := mem.reports[wsID]
	out := make([]arabicqa.SavedReport, 0, len(bucket))
	for _, r := range bucket {
		out = append(out, r)
	}
	arabicqa.SortSavedReports(out)
	return out, nil
}

// GetSavedReport loads one saved report owned by (tenantID, userID); returns ErrSavedReportNotFound if absent.
func (c *Client) GetSavedReport(ctx context.Context, tenantID, userID, reportID string) (*arabicqa.SavedReport, error) {
	slug, cleanUID, wsID, err := chatWorkspaceDocID(tenantID, userID)
	if err != nil {
		return nil, err
	}
	reportID = strings.TrimSpace(reportID)
	if reportID == "" || strings.Contains(reportID, "/") {
		return nil, arabicqa.ErrSavedReportNotFound
	}

	if c.fsClient != nil {
		ref := c.fsClient.Collection(chatWorkspacesCollection).Doc(wsID).Collection(savedReportsSubcol).Doc(reportID)
		snap, err := ref.Get(ctx)
		if err != nil {
			if status.Code(err) == codes.NotFound {
				return nil, arabicqa.ErrSavedReportNotFound
			}
			return nil, fmt.Errorf("firestore get saved report: %w", err)
		}
		var d firestoreSavedReportDoc
		if err := snap.DataTo(&d); err != nil {
			return nil, err
		}
		if d.TenantID != slug || d.UserID != cleanUID {
			return nil, arabicqa.ErrSavedReportNotFound
		}
		return fromFirestoreSavedReportDoc(d)
	}

	c.chatMu.Lock()
	defer c.chatMu.Unlock()
	mem := c.ensureChatMemLocked()
	r, ok := mem.reports[wsID][reportID]
	if !ok {
		return nil, arabicqa.ErrSavedReportNotFound
	}
	cp := r
	return &cp, nil
}

// UpdateSavedReport atomically updates mutable fields of a user's saved report.
func (c *Client) UpdateSavedReport(ctx context.Context, tenantID, userID, reportID string, patch arabicqa.SavedReportPatch) (*arabicqa.SavedReport, error) {
	slug, cleanUID, wsID, err := chatWorkspaceDocID(tenantID, userID)
	if err != nil {
		return nil, err
	}
	reportID = strings.TrimSpace(reportID)
	if reportID == "" || strings.Contains(reportID, "/") {
		return nil, arabicqa.ErrSavedReportNotFound
	}

	if c.fsClient != nil {
		ref := c.fsClient.Collection(chatWorkspacesCollection).Doc(wsID).Collection(savedReportsSubcol).Doc(reportID)
		var updated *arabicqa.SavedReport
		txErr := c.fsClient.RunTransaction(ctx, func(ctx context.Context, tx *cloudFirestore.Transaction) error {
			snap, err := tx.Get(ref)
			if err != nil {
				if status.Code(err) == codes.NotFound {
					return arabicqa.ErrSavedReportNotFound
				}
				return err
			}
			var d firestoreSavedReportDoc
			if err := snap.DataTo(&d); err != nil {
				return err
			}
			if d.TenantID != slug || d.UserID != cleanUID {
				return arabicqa.ErrSavedReportNotFound
			}
			cur, err := fromFirestoreSavedReportDoc(d)
			if err != nil {
				return err
			}
			applySavedReportPatch(cur, patch)
			nextDoc, err := toFirestoreSavedReportDoc(*cur)
			if err != nil {
				return err
			}
			if err := tx.Set(ref, *nextDoc); err != nil {
				return err
			}
			updated = cur
			return nil
		})
		if txErr != nil {
			return nil, txErr
		}
		return updated, nil
	}

	c.chatMu.Lock()
	defer c.chatMu.Unlock()
	mem := c.ensureChatMemLocked()
	bucket := mem.reports[wsID]
	if bucket == nil {
		return nil, arabicqa.ErrSavedReportNotFound
	}
	cur, ok := bucket[reportID]
	if !ok {
		return nil, arabicqa.ErrSavedReportNotFound
	}
	applySavedReportPatch(&cur, patch)
	if _, err := toFirestoreSavedReportDoc(cur); err != nil {
		return nil, err
	}
	bucket[reportID] = cur
	cp := cur
	return &cp, nil
}

func applySavedReportPatch(cur *arabicqa.SavedReport, patch arabicqa.SavedReportPatch) {
	now := time.Now().UTC()
	if patch.TitleAR != nil {
		cur.TitleAR = *patch.TitleAR
	}
	if patch.Pinned != nil {
		cur.Pinned = *patch.Pinned
		if *patch.Pinned {
			t := now
			cur.PinnedAt = &t
		} else {
			cur.PinnedAt = nil
		}
	}
	if patch.Mode != nil {
		cur.Mode = *patch.Mode
	}
	if patch.Snapshot != nil {
		cp := *patch.Snapshot
		cur.Snapshot = &cp
	}
	if patch.LastRunAt != nil {
		cur.LastRunAt = patch.LastRunAt.UTC()
	}
	cur.UpdatedAt = now
}

// DeleteSavedReport deletes a saved report owned by (tenantID, userID).
func (c *Client) DeleteSavedReport(ctx context.Context, tenantID, userID, reportID string) error {
	slug, cleanUID, wsID, err := chatWorkspaceDocID(tenantID, userID)
	if err != nil {
		return err
	}
	reportID = strings.TrimSpace(reportID)
	if reportID == "" || strings.Contains(reportID, "/") {
		return arabicqa.ErrSavedReportNotFound
	}

	if c.fsClient != nil {
		ref := c.fsClient.Collection(chatWorkspacesCollection).Doc(wsID).Collection(savedReportsSubcol).Doc(reportID)
		return c.fsClient.RunTransaction(ctx, func(ctx context.Context, tx *cloudFirestore.Transaction) error {
			snap, err := tx.Get(ref)
			if err != nil {
				if status.Code(err) == codes.NotFound {
					return arabicqa.ErrSavedReportNotFound
				}
				return err
			}
			var d firestoreSavedReportDoc
			if err := snap.DataTo(&d); err != nil {
				return err
			}
			if d.TenantID != slug || d.UserID != cleanUID {
				return arabicqa.ErrSavedReportNotFound
			}
			return tx.Delete(ref)
		})
	}

	c.chatMu.Lock()
	defer c.chatMu.Unlock()
	mem := c.ensureChatMemLocked()
	bucket := mem.reports[wsID]
	if bucket == nil {
		return arabicqa.ErrSavedReportNotFound
	}
	if _, ok := bucket[reportID]; !ok {
		return arabicqa.ErrSavedReportNotFound
	}
	delete(bucket, reportID)
	return nil
}

// AddAIUsageMicroUSD atomically adds the estimated model cost (millionths of a USD) to the UTC month's
// ledger document and returns the new month total.
func (c *Client) AddAIUsageMicroUSD(ctx context.Context, monthUTC string, deltaMicroUSD int64) (int64, error) {
	monthUTC = strings.TrimSpace(monthUTC)
	if monthUTC == "" {
		return 0, fmt.Errorf("month is required")
	}
	if c.fsClient != nil {
		ref := c.fsClient.Collection(aiUsageCollection).Doc(monthUTC)
		if _, err := ref.Set(ctx, map[string]interface{}{
			"month":           monthUTC,
			"spent_micro_usd": cloudFirestore.Increment(deltaMicroUSD),
			"updated_at":      time.Now().UTC(),
		}, cloudFirestore.MergeAll); err != nil {
			return 0, fmt.Errorf("firestore add ai usage: %w", err)
		}
		return c.GetAIUsageMicroUSD(ctx, monthUTC)
	}
	c.chatMu.Lock()
	defer c.chatMu.Unlock()
	mem := c.ensureChatMemLocked()
	if mem.aiUsage == nil {
		mem.aiUsage = make(map[string]int64)
	}
	mem.aiUsage[monthUTC] += deltaMicroUSD
	return mem.aiUsage[monthUTC], nil
}

// GetAIUsageMicroUSD returns the estimated model spend recorded for the UTC month (0 when none).
func (c *Client) GetAIUsageMicroUSD(ctx context.Context, monthUTC string) (int64, error) {
	monthUTC = strings.TrimSpace(monthUTC)
	if monthUTC == "" {
		return 0, fmt.Errorf("month is required")
	}
	if c.fsClient != nil {
		snap, err := c.fsClient.Collection(aiUsageCollection).Doc(monthUTC).Get(ctx)
		if err != nil {
			if status.Code(err) == codes.NotFound {
				return 0, nil
			}
			return 0, fmt.Errorf("firestore get ai usage: %w", err)
		}
		v, err := snap.DataAt("spent_micro_usd")
		if err != nil {
			return 0, nil
		}
		n, _ := v.(int64)
		return n, nil
	}
	c.chatMu.Lock()
	defer c.chatMu.Unlock()
	return c.ensureChatMemLocked().aiUsage[monthUTC], nil
}
