package main

import (
	"errors"
	"strings"

	"github.com/tashil/data-sharing/backend/internal/service/ingestion"
)

// ErrScopedArchiveIDRequired is returned when scoped sell-in replay is requested
// without a non-empty -archive-id. Callers must exit non-zero before any sink writes.
var ErrScopedArchiveIDRequired = errors.New(
	"archive id is required for sell-in month-cycle replay (refusing blind rewrite; pass -archive-id=<id>)",
)

// ErrLegacyOptInRequired is returned when neither scoped replay nor explicit legacy
// opt-in is selected. Unscoped -execute must never fall into all-tenant orphan cleanup.
var ErrLegacyOptInRequired = errors.New(
	"refusing unscoped bqbackfill (no all-tenant orphan cleanup by default); pass -archive-id=<id> for sell-in month-cycle replay, or -legacy-reconcile-all for the old full-archive reconcile",
)

// ErrLegacyScopedConflict is returned when -legacy-reconcile-all is combined with scoped flags.
var ErrLegacyScopedConflict = errors.New(
	"cannot combine -legacy-reconcile-all with scoped -archive-id/-tenant/-kind",
)

// ErrCompetitorsKind is returned when -scope=competitors is combined with a kind other than sell_out.
var ErrCompetitorsKind = errors.New(
	"-scope=competitors replays Sell-Out competitor rows only: pass -kind=sell_out",
)

// ErrUnknownScope is returned for a -scope value other than "competitors".
var ErrUnknownScope = errors.New(`unknown -scope (only "competitors" exists)`)

// ErrCompetitorsDatasetRequired is returned by -execute without an explicit -dataset.
var ErrCompetitorsDatasetRequired = errors.New(
	"-execute needs an explicit -dataset (refusing to write to a dataset taken from the environment)",
)

// ErrCompetitorsProdRequiresFlag is returned by -execute on the production dataset without -allow-prod.
var ErrCompetitorsProdRequiresFlag = errors.New(
	"-execute on the production dataset tashil_analytics also needs -allow-prod (staging first; production only after Mohamed's go)",
)

// ErrCompetitorTotalPolicy is returned for a -competitor-total value other than sheet_total or branch_sum.
var ErrCompetitorTotalPolicy = errors.New(`unknown -competitor-total (use "sheet_total" or "branch_sum")`)

// ProdDataset is the production BigQuery dataset the competitor replay refuses without -allow-prod.
const ProdDataset = "tashil_analytics"

// backfillMode is either legacy full-archive reconcile or scoped sell-in archive replay.
type backfillMode string

const (
	modeLegacy backfillMode = "legacy"
	modeScoped backfillMode = "scoped"
	// modeCompetitors is the scoped Sell-Out competitor-row replay (TDS-10).
	modeCompetitors backfillMode = "competitors"
)

// backfillCLIFlags is the parsed CLI surface shared by main() and tests.
type backfillCLIFlags struct {
	Execute            bool
	LegacyReconcileAll bool
	ArchiveID          string
	Tenant             string
	Kind               string
	ArchiveIDFlagSet   bool
	TenantFlagSet      bool
	KindFlagSet        bool
	Scope              string
	ScopeFlagSet       bool
	Dataset            string
	AllowProd          bool
	// CompetitorTotal is -competitor-total: sheet_total (default) or branch_sum.
	CompetitorTotal string
}

// resolveBackfillMode decides CLI mode from which flags were explicitly set.
//
//	scoped: -archive-id / -tenant / -kind present → require non-empty archive id
//	legacy: only with explicit -legacy-reconcile-all
//	else: refuse (covers bare -execute)
func resolveBackfillMode(f backfillCLIFlags) (backfillMode, error) {
	scoped := f.ArchiveIDFlagSet || f.TenantFlagSet || f.KindFlagSet || f.ScopeFlagSet
	if scoped && f.LegacyReconcileAll {
		return "", ErrLegacyScopedConflict
	}
	if f.ScopeFlagSet {
		if strings.ToLower(strings.TrimSpace(f.Scope)) != "competitors" {
			return "", ErrUnknownScope
		}
		if strings.ToLower(strings.TrimSpace(f.Kind)) != "sell_out" {
			return "", ErrCompetitorsKind
		}
		if strings.TrimSpace(f.ArchiveID) == "" {
			return "", ErrScopedArchiveIDRequired
		}
		if _, err := ingestion.ParseCompetitorTotalPolicy(f.CompetitorTotal); err != nil {
			return "", ErrCompetitorTotalPolicy
		}
		if f.Execute {
			if err := validateCompetitorsExecute(f); err != nil {
				return "", err
			}
		}
		return modeCompetitors, nil
	}
	if scoped {
		if strings.TrimSpace(f.ArchiveID) == "" {
			return "", ErrScopedArchiveIDRequired
		}
		return modeScoped, nil
	}
	if f.LegacyReconcileAll {
		return modeLegacy, nil
	}
	return "", ErrLegacyOptInRequired
}

// validateCompetitorsExecute is the write gate of the competitor replay: an explicit dataset, and the
// production dataset only with -allow-prod.
func validateCompetitorsExecute(f backfillCLIFlags) error {
	ds := strings.TrimSpace(f.Dataset)
	if ds == "" {
		return ErrCompetitorsDatasetRequired
	}
	if strings.EqualFold(ds, ProdDataset) && !f.AllowProd {
		return ErrCompetitorsProdRequiresFlag
	}
	return nil
}

// runBackfillEntry is the single CLI dispatcher used by main() and tests.
// On error neither scoped nor legacy callbacks run.
func runBackfillEntry(
	f backfillCLIFlags,
	scoped func(archiveID, tenant, kind string, execute bool),
	legacy func(execute bool),
	competitors ...func(f backfillCLIFlags),
) error {
	mode, err := resolveBackfillMode(f)
	if err != nil {
		return err
	}
	switch mode {
	case modeScoped:
		scoped(strings.TrimSpace(f.ArchiveID), f.Tenant, f.Kind, f.Execute)
	case modeLegacy:
		legacy(f.Execute)
	case modeCompetitors:
		if len(competitors) == 0 || competitors[0] == nil {
			return ErrLegacyOptInRequired
		}
		competitors[0](f)
	default:
		return ErrLegacyOptInRequired
	}
	return nil
}
