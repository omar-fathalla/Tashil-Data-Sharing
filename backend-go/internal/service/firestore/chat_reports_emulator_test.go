package firestore

import (
	"context"
	"errors"
	"strings"
	"testing"
	"time"

	"github.com/tashil/data-sharing/backend/internal/service/arabicqa"
)

func runChatStoreSuite(t *testing.T, c *Client, tenant string) {
	t.Helper()
	ctx := context.Background()
	now := time.Date(2026, 11, 30, 11, 0, 0, 0, time.UTC)

	// 1. Atomic daily cap per (tenant, user, UTC day).
	q1, err := c.CheckAndIncrementDailyCap(ctx, tenant, "user_alpha", 2, now)
	if err != nil || q1.Used != 1 || q1.Remaining != 1 {
		t.Fatalf("q1=%+v err=%v", q1, err)
	}
	q2, err := c.CheckAndIncrementDailyCap(ctx, tenant, "user_alpha", 2, now)
	if err != nil || q2.Used != 2 || q2.Remaining != 0 {
		t.Fatalf("q2=%+v err=%v", q2, err)
	}
	_, err = c.CheckAndIncrementDailyCap(ctx, tenant, "user_alpha", 2, now)
	var capErr *arabicqa.QuotaExceededError
	if !errors.As(err, &capErr) {
		t.Fatalf("expected QuotaExceededError at cap=2, got %v", err)
	}
	// Separate user has independent counter.
	qBeta, err := c.GetDailyQuota(ctx, tenant, "user_beta", 2, now)
	if err != nil || qBeta.Used != 0 || qBeta.Remaining != 2 {
		t.Fatalf("qBeta=%+v err=%v", qBeta, err)
	}

	// Monthly AI spend ledger: additive per UTC month, zero when absent.
	ledgerKey := "test-" + tenant
	if got, err := c.GetAIUsageMicroUSD(ctx, ledgerKey); err != nil || got != 0 {
		t.Fatalf("empty ledger = %d err=%v", got, err)
	}
	if total, err := c.AddAIUsageMicroUSD(ctx, ledgerKey, 1_500_000); err != nil || total != 1_500_000 {
		t.Fatalf("ledger add 1 = %d err=%v", total, err)
	}
	if total, err := c.AddAIUsageMicroUSD(ctx, ledgerKey, 250_000); err != nil || total != 1_750_000 {
		t.Fatalf("ledger add 2 = %d err=%v", total, err)
	}
	if got, _ := c.GetAIUsageMicroUSD(ctx, ledgerKey+"-other"); got != 0 {
		t.Fatalf("another month must start empty, got %d", got)
	}

	// 2. Saved reports with nested [][]ReportCell tables (verifying Firestore nested-array safe serialization) + strict per-user isolation.
	sampleRep := &arabicqa.Report{
		ReportID:  "rep_101",
		TenantID:  tenant,
		Question:  "نواقص كارفور",
		Status:    arabicqa.ReportStatusOK,
		TitleAR:   "تقرير نواقص كارفور",
		SummaryAR: "تم رصد 2 صنف بإجمالي فاقد 5,200.00 ج.م.",
		KPIChips: []arabicqa.ReportKPIChip{
			{ID: "f1", LabelAR: "الفاقد", Value: 5200, FormattedValue: "5,200.00 ج.م", Unit: "EGP", Tone: "critical", SourceTool: "oos_zero_sales_candidates"},
		},
		Tables: []arabicqa.ReportTable{
			{
				ID:      "tbl_1",
				TitleAR: "الأصناف",
				Columns: []arabicqa.ReportTableColumn{
					{Key: "sku_name", LabelAR: "الصنف", Type: "string", Align: "right"},
					{Key: "lost", LabelAR: "الفاقد", Type: "currency", Align: "left"},
				},
				Rows: [][]arabicqa.ReportCell{
					{{Raw: "جبنة فيتا", Display: "جبنة فيتا"}, {Raw: 5200.0, Display: "5,200.00 ج.م"}},
				},
				RowCount:   1,
				SourceTool: "oos_zero_sales_candidates",
			},
		},
		GeneratedAt: now,
		ReadOnly:    true,
	}

	r1, err := c.CreateSavedReport(ctx, arabicqa.SavedReport{
		ID:        "srep_1",
		TenantID:  tenant,
		UserID:    "user_alpha",
		TitleAR:   "تقرير أول",
		Question:  "نواقص كارفور",
		Mode:      arabicqa.SaveModeSnapshot,
		Pinned:    false,
		Snapshot:  sampleRep,
		CreatedAt: now,
		UpdatedAt: now,
		LastRunAt: now,
	})
	if err != nil || r1 == nil {
		t.Fatalf("CreateSavedReport r1 failed: %v", err)
	}
	_, err = c.CreateSavedReport(ctx, arabicqa.SavedReport{
		ID:        "srep_2",
		TenantID:  tenant,
		UserID:    "user_alpha",
		TitleAR:   "تقرير مثبت",
		Question:  "أعلى الأصناف",
		Mode:      arabicqa.SaveModeRerun,
		Pinned:    true,
		Snapshot:  sampleRep,
		CreatedAt: now.Add(time.Second),
		UpdatedAt: now.Add(time.Second),
		LastRunAt: now.Add(time.Second),
	})
	if err != nil {
		t.Fatalf("CreateSavedReport r2 failed: %v", err)
	}

	// List must return pinned first and only user_alpha's reports.
	listAlpha, err := c.ListSavedReports(ctx, tenant, "user_alpha")
	if err != nil || len(listAlpha) != 2 || listAlpha[0].ID != "srep_2" {
		t.Fatalf("unexpected listAlpha: %+v err=%v", listAlpha, err)
	}
	if len(listAlpha[0].Snapshot.Tables) != 1 || len(listAlpha[0].Snapshot.Tables[0].Rows) != 1 {
		t.Fatalf("nested table rows lost on Firestore round-trip: %+v", listAlpha[0].Snapshot)
	}

	// user_beta must NOT see, fetch, update, or delete user_alpha's reports!
	listBeta, err := c.ListSavedReports(ctx, tenant, "user_beta")
	if err != nil || len(listBeta) != 0 {
		t.Fatalf("user_beta saw reports: %+v err=%v", listBeta, err)
	}
	if _, err := c.GetSavedReport(ctx, tenant, "user_beta", "srep_1"); !errors.Is(err, arabicqa.ErrSavedReportNotFound) {
		t.Fatalf("expected ErrSavedReportNotFound for cross-user Get, got %v", err)
	}
	newTitle := "اختراق"
	if _, err := c.UpdateSavedReport(ctx, tenant, "user_beta", "srep_1", arabicqa.SavedReportPatch{TitleAR: &newTitle}); !errors.Is(err, arabicqa.ErrSavedReportNotFound) {
		t.Fatalf("expected ErrSavedReportNotFound for cross-user Update, got %v", err)
	}
	if err := c.DeleteSavedReport(ctx, tenant, "user_beta", "srep_1"); !errors.Is(err, arabicqa.ErrSavedReportNotFound) {
		t.Fatalf("expected ErrSavedReportNotFound for cross-user Delete, got %v", err)
	}

	// Owner rename + pin + mode switch succeeds.
	renamed := "تقرير نواقص كارفور المحدّث"
	pinTrue := true
	rerunMode := arabicqa.SaveModeRerun
	updated, err := c.UpdateSavedReport(ctx, tenant, "user_alpha", "srep_1", arabicqa.SavedReportPatch{
		TitleAR: &renamed,
		Pinned:  &pinTrue,
		Mode:    &rerunMode,
	})
	if err != nil || updated.TitleAR != renamed || !updated.Pinned || updated.Mode != arabicqa.SaveModeRerun {
		t.Fatalf("UpdateSavedReport failed: %+v err=%v", updated, err)
	}

	// Delete by owner succeeds.
	if err := c.DeleteSavedReport(ctx, tenant, "user_alpha", "srep_1"); err != nil {
		t.Fatalf("DeleteSavedReport failed: %v", err)
	}
	if _, err := c.GetSavedReport(ctx, tenant, "user_alpha", "srep_1"); !errors.Is(err, arabicqa.ErrSavedReportNotFound) {
		t.Fatalf("expected deleted report to return ErrSavedReportNotFound, got %v", err)
	}

	// 3. PII-free question log round-trip.
	if err := c.RecordQuestionLog(ctx, arabicqa.QuestionLogEntry{
		ID:               "qlog_test_1",
		TenantID:         tenant,
		UserID:           "user_alpha",
		ReportID:         "rep_101",
		QuestionRedacted: "تواصل مع sales@adeco.eg رقم 01234567890",
		Status:           "ok",
		ToolsUsed:        []string{"oos_zero_sales_candidates"},
		ModelUsed:        arabicqa.DefaultChatModel,
		BytesProcessed:   4096,
		DurationMs:       35,
		CreatedAt:        now,
	}); err != nil {
		t.Fatalf("RecordQuestionLog failed: %v", err)
	}
	logs, err := c.ListQuestionLogsForTest(ctx, tenant)
	if err != nil || len(logs) != 1 {
		t.Fatalf("ListQuestionLogsForTest=%+v err=%v", logs, err)
	}
	if strings.Contains(logs[0].QuestionRedacted, "sales@adeco.eg") || strings.Contains(logs[0].QuestionRedacted, "01234567890") {
		t.Fatalf("PII not redacted in stored question log: %+v", logs[0])
	}
}

func TestChatReportsAndDailyCapMemory(t *testing.T) {
	c := NewClient("mock-db", true)
	runChatStoreSuite(t, c, "tenant-adeco")
}

func TestChatReportsAndDailyCapEmulator(t *testing.T) {
	c := openProductMatchEmulatorClient(t)
	runChatStoreSuite(t, c, uniqueTenant(t))
}
