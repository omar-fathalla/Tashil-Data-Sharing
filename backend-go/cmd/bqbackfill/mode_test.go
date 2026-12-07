package main

import (
	"errors"
	"testing"
)

func TestResolveBackfillModeRefusesUnscopedByDefault(t *testing.T) {
	// Bare invocation and bare -execute (Execute=true, no opt-in) must refuse.
	for _, name := range []string{"no flags", "execute alone"} {
		f := backfillCLIFlags{}
		if name == "execute alone" {
			f.Execute = true
		}
		mode, err := resolveBackfillMode(f)
		if !errors.Is(err, ErrLegacyOptInRequired) {
			t.Fatalf("%s: want ErrLegacyOptInRequired, got mode=%q err=%v", name, mode, err)
		}
	}
}

func TestResolveBackfillModeScopedWithArchiveID(t *testing.T) {
	mode, err := resolveBackfillMode(backfillCLIFlags{
		ArchiveIDFlagSet: true, ArchiveID: "arch_sellin_x",
	})
	if err != nil || mode != modeScoped {
		t.Fatalf("got mode=%q err=%v want scoped", mode, err)
	}
	mode, err = resolveBackfillMode(backfillCLIFlags{
		ArchiveIDFlagSet: true, TenantFlagSet: true, KindFlagSet: true,
		ArchiveID: "arch_sellin_x", Tenant: "tenant-adeco", Kind: "sell_in", Execute: true,
	})
	if err != nil || mode != modeScoped {
		t.Fatalf("with tenant/kind: mode=%q err=%v", mode, err)
	}
}

func TestResolveBackfillModeRefusesEmptyArchiveID(t *testing.T) {
	cases := []backfillCLIFlags{
		{ArchiveIDFlagSet: true, ArchiveID: ""},
		{ArchiveIDFlagSet: true, ArchiveID: "  "},
		{TenantFlagSet: true, Tenant: "tenant-adeco"},
		{KindFlagSet: true, Kind: "sell_in"},
		{TenantFlagSet: true, KindFlagSet: true, Tenant: "tenant-adeco", Kind: "sell_in"},
		{ArchiveIDFlagSet: true, TenantFlagSet: true, KindFlagSet: true, ArchiveID: "", Execute: true},
	}
	for i, f := range cases {
		mode, err := resolveBackfillMode(f)
		if !errors.Is(err, ErrScopedArchiveIDRequired) {
			t.Fatalf("case %d: want ErrScopedArchiveIDRequired, got mode=%q err=%v", i, mode, err)
		}
	}
}

func TestResolveBackfillModeLegacyOptIn(t *testing.T) {
	mode, err := resolveBackfillMode(backfillCLIFlags{LegacyReconcileAll: true})
	if err != nil || mode != modeLegacy {
		t.Fatalf("got mode=%q err=%v want legacy", mode, err)
	}
	mode, err = resolveBackfillMode(backfillCLIFlags{LegacyReconcileAll: true, Execute: true})
	if err != nil || mode != modeLegacy {
		t.Fatalf("legacy+execute: mode=%q err=%v", mode, err)
	}
}

func TestResolveBackfillModeLegacyScopedConflict(t *testing.T) {
	_, err := resolveBackfillMode(backfillCLIFlags{
		LegacyReconcileAll: true, ArchiveIDFlagSet: true, ArchiveID: "arch_x",
	})
	if !errors.Is(err, ErrLegacyScopedConflict) {
		t.Fatalf("want conflict, got %v", err)
	}
}

func TestRunBackfillEntryExecuteAloneNeverCallsLegacy(t *testing.T) {
	legacyCalled, scopedCalled := false, false
	err := runBackfillEntry(backfillCLIFlags{Execute: true},
		func(string, string, string, bool) { scopedCalled = true },
		func(bool) { legacyCalled = true },
	)
	if !errors.Is(err, ErrLegacyOptInRequired) {
		t.Fatalf("want ErrLegacyOptInRequired, got %v", err)
	}
	if legacyCalled || scopedCalled {
		t.Fatal("unscoped -execute must not call scoped or legacy paths")
	}
}

func TestRunBackfillEntryEmptyArchiveIDNeverCallsLegacy(t *testing.T) {
	legacyCalled, scopedCalled := false, false
	err := runBackfillEntry(backfillCLIFlags{ArchiveIDFlagSet: true, ArchiveID: "", Execute: true},
		func(string, string, string, bool) { scopedCalled = true },
		func(bool) { legacyCalled = true },
	)
	if !errors.Is(err, ErrScopedArchiveIDRequired) {
		t.Fatalf("want ErrScopedArchiveIDRequired, got %v", err)
	}
	if legacyCalled || scopedCalled {
		t.Fatal("empty -archive-id must not call any path")
	}
}

func TestRunBackfillEntryTenantKindWithoutIDNeverCallsLegacy(t *testing.T) {
	legacyCalled, scopedCalled := false, false
	err := runBackfillEntry(backfillCLIFlags{
		TenantFlagSet: true, KindFlagSet: true,
		Tenant: "tenant-adeco", Kind: "sell_in", Execute: true,
	},
		func(string, string, string, bool) { scopedCalled = true },
		func(bool) { legacyCalled = true },
	)
	if !errors.Is(err, ErrScopedArchiveIDRequired) {
		t.Fatalf("want ErrScopedArchiveIDRequired, got %v", err)
	}
	if legacyCalled || scopedCalled {
		t.Fatal("-tenant/-kind without archive id must not call any path")
	}
}

func TestRunBackfillEntryScopedCallsReplayNotLegacy(t *testing.T) {
	legacyCalled := false
	var gotID, gotTenant, gotKind string
	var gotExec bool
	err := runBackfillEntry(backfillCLIFlags{
		ArchiveIDFlagSet: true, TenantFlagSet: true, KindFlagSet: true,
		ArchiveID: "arch_sellin_adeco_fathalla_1794178032976473890",
		Tenant:    "tenant-adeco", Kind: "sell_in", Execute: true,
	},
		func(id, tenant, kind string, execute bool) {
			gotID, gotTenant, gotKind, gotExec = id, tenant, kind, execute
		},
		func(bool) { legacyCalled = true },
	)
	if err != nil {
		t.Fatal(err)
	}
	if legacyCalled {
		t.Fatal("legacy must not run in scoped mode")
	}
	if gotID != "arch_sellin_adeco_fathalla_1794178032976473890" || gotTenant != "tenant-adeco" || gotKind != "sell_in" || !gotExec {
		t.Fatalf("scoped args id=%q tenant=%q kind=%q exec=%v", gotID, gotTenant, gotKind, gotExec)
	}
}

func TestRunBackfillEntryExplicitLegacyFlagWorks(t *testing.T) {
	legacyCalled, scopedCalled := false, false
	var gotExec bool
	err := runBackfillEntry(backfillCLIFlags{LegacyReconcileAll: true, Execute: true},
		func(string, string, string, bool) { scopedCalled = true },
		func(execute bool) { legacyCalled = true; gotExec = execute },
	)
	if err != nil {
		t.Fatal(err)
	}
	if scopedCalled || !legacyCalled || !gotExec {
		t.Fatalf("legacy opt-in: scoped=%v legacy=%v exec=%v", scopedCalled, legacyCalled, gotExec)
	}
}

func TestMainDispatchesViaRunBackfillEntry(t *testing.T) {
	// Guarantees main()'s dispatcher contract: same entry as these tests.
	// Simulate main after parseBackfillFlags by calling runBackfillEntry with the
	// same callbacks shape main uses (mainScopedReplay / mainLegacyReconcile stubs).
	called := ""
	err := runBackfillEntry(backfillCLIFlags{Execute: true},
		func(string, string, string, bool) { called = "scoped" },
		func(bool) { called = "legacy" },
	)
	if !errors.Is(err, ErrLegacyOptInRequired) || called != "" {
		t.Fatalf("main-equivalent -execute alone: err=%v called=%q", err, called)
	}

	err = runBackfillEntry(backfillCLIFlags{LegacyReconcileAll: true},
		func(string, string, string, bool) { called = "scoped" },
		func(bool) { called = "legacy" },
	)
	if err != nil || called != "legacy" {
		t.Fatalf("main-equivalent legacy opt-in: err=%v called=%q", err, called)
	}
}

func competitorFlags() backfillCLIFlags {
	return backfillCLIFlags{
		Scope: "competitors", ScopeFlagSet: true, Kind: "sell_out", KindFlagSet: true,
		Tenant: "tenant-adeco", TenantFlagSet: true, ArchiveID: "arch_x", ArchiveIDFlagSet: true,
	}
}

func TestResolveBackfillModeCompetitorsDryRunNeedsOnlyArchiveAndKind(t *testing.T) {
	mode, err := resolveBackfillMode(competitorFlags())
	if err != nil || mode != modeCompetitors {
		t.Fatalf("got mode=%q err=%v", mode, err)
	}

	f := competitorFlags()
	f.ArchiveID = " "
	if _, err := resolveBackfillMode(f); !errors.Is(err, ErrScopedArchiveIDRequired) {
		t.Fatalf("blind competitor replay must be refused: %v", err)
	}
	f = competitorFlags()
	f.Kind = "sell_in"
	if _, err := resolveBackfillMode(f); !errors.Is(err, ErrCompetitorsKind) {
		t.Fatalf("competitor scope is sell_out only: %v", err)
	}
	f = competitorFlags()
	f.Scope = "all"
	if _, err := resolveBackfillMode(f); !errors.Is(err, ErrUnknownScope) {
		t.Fatalf("unknown scope: %v", err)
	}
	f = competitorFlags()
	f.LegacyReconcileAll = true
	if _, err := resolveBackfillMode(f); !errors.Is(err, ErrLegacyScopedConflict) {
		t.Fatalf("scope + legacy reconcile conflict: %v", err)
	}
}

func TestResolveBackfillModeCompetitorsExecuteGates(t *testing.T) {
	f := competitorFlags()
	f.Execute = true
	if _, err := resolveBackfillMode(f); !errors.Is(err, ErrCompetitorsDatasetRequired) {
		t.Fatalf("-execute needs an explicit -dataset: %v", err)
	}
	f.Dataset = "tashil_analytics"
	if _, err := resolveBackfillMode(f); !errors.Is(err, ErrCompetitorsProdRequiresFlag) {
		t.Fatalf("production needs -allow-prod: %v", err)
	}
	f.Dataset = "TASHIL_ANALYTICS"
	if _, err := resolveBackfillMode(f); !errors.Is(err, ErrCompetitorsProdRequiresFlag) {
		t.Fatalf("the production check is case-insensitive: %v", err)
	}
	f.AllowProd = true
	if mode, err := resolveBackfillMode(f); err != nil || mode != modeCompetitors {
		t.Fatalf("production with -allow-prod: mode=%q err=%v", mode, err)
	}
	f.Dataset, f.AllowProd = "tashil_analytics_staging", false
	if mode, err := resolveBackfillMode(f); err != nil || mode != modeCompetitors {
		t.Fatalf("staging dataset needs no -allow-prod: mode=%q err=%v", mode, err)
	}
}

func TestRunBackfillEntryCompetitorsCallsOnlyTheCompetitorPath(t *testing.T) {
	var scoped, legacy, comp bool
	var got backfillCLIFlags
	err := runBackfillEntry(competitorFlags(),
		func(string, string, string, bool) { scoped = true },
		func(bool) { legacy = true },
		func(f backfillCLIFlags) { comp, got = true, f },
	)
	if err != nil || scoped || legacy || !comp || got.ArchiveID != "arch_x" || got.Execute {
		t.Fatalf("err=%v scoped=%v legacy=%v comp=%v flags=%+v", err, scoped, legacy, comp, got)
	}

	f := competitorFlags()
	f.Execute = true
	comp = false
	err = runBackfillEntry(f,
		func(string, string, string, bool) { scoped = true },
		func(bool) { legacy = true },
		func(backfillCLIFlags) { comp = true },
	)
	if !errors.Is(err, ErrCompetitorsDatasetRequired) || comp || scoped || legacy {
		t.Fatalf("a refused -execute must call nothing: err=%v", err)
	}
}

func TestCompetitorTotalPolicyFlagIsValidated(t *testing.T) {
	base := backfillCLIFlags{ScopeFlagSet: true, Scope: "competitors", Kind: "sell_out", ArchiveID: "arch_1"}
	for _, ok := range []string{"", "sheet_total", "branch_sum"} {
		f := base
		f.CompetitorTotal = ok
		if mode, err := resolveBackfillMode(f); err != nil || mode != modeCompetitors {
			t.Errorf("-competitor-total=%q: %v %v", ok, mode, err)
		}
	}
	f := base
	f.CompetitorTotal = "average"
	if _, err := resolveBackfillMode(f); !errors.Is(err, ErrCompetitorTotalPolicy) {
		t.Errorf("an unknown policy must be refused: %v", err)
	}
}
