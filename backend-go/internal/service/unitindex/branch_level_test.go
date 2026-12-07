package unitindex

import (
	"testing"

	"github.com/tashil/data-sharing/backend/internal/domain"
)

// branchRows is baseRows with competitor sales stored per branch (TDS-10 shape) and the own SKU on both branches.
func branchRows(branchLevel bool) []Row {
	rows := append(baseRows(), sale("own4", "فيبا 4 كجم ليمون", catDish, storeB, "2026-10-01", true, 5, 40))
	for i := range rows {
		if !rows[i].IsOwn {
			rows[i].CompetitorBranch = branchLevel
		}
	}
	return rows
}

func TestBranchLevelDataUsesTheBranchsOwnCompetitorPeers(t *testing.T) {
	ds := Prepare(branchRows(true))
	res := ds.Compute(Query{Chain: chainFat, Store: storeA, Year: 2026, Month: 10}, Options{})
	sku := findSKU(t, res, "own4")
	if sku.RefSource != RefBranch || sku.Fallback || sku.NPeers != 3 {
		t.Fatalf("branch A must use its own 3 competitors: %+v", sku)
	}
	for _, p := range sku.Peers {
		if p.Barcode == "c8kg" {
			t.Fatalf("competitor sold only in branch B leaked into branch A: %+v", p)
		}
	}
	if !res.CompetitorBranchLevel || res.CompetitorChainOnly || res.CompetitorNoteAR != "" {
		t.Fatalf("branch-level view carries no chain-only note: %+v", res)
	}
	if res.KPIs.VolumeShare == nil {
		t.Fatalf("a branch-level view may show the branch volume share")
	}

	chain := ds.Compute(Query{Chain: chainFat, Year: 2026, Month: 10}, Options{})
	if chain.CompetitorBranchLevel != true || chain.CompetitorChainOnly {
		t.Fatalf("chain view of branch-level data: %+v", chain)
	}
	if got := findSKU(t, chain, "own4"); got.NPeers != 4 || got.RefSource != RefChain {
		t.Fatalf("the chain view still pools every branch: %+v", got)
	}
}

func TestBranchLevelLowCoverageFallsBackToChainUnlessBranchOnly(t *testing.T) {
	ds := Prepare(branchRows(true))
	q := Query{Chain: chainFat, Store: storeB, Year: 2026, Month: 10}

	res := ds.Compute(q, Options{})
	sku := findSKU(t, res, "own4")
	if sku.RefSource != RefChain || !sku.Fallback || sku.NPeers != 4 {
		t.Fatalf("branch B has 1 competitor: it falls back to the chain's 4: %+v", sku)
	}
	if res.KPIs.ChainFallback != 1 {
		t.Fatalf("chain fallback count = %d", res.KPIs.ChainFallback)
	}

	q.BranchOnly = true
	only := ds.Compute(q, Options{})
	sku = findSKU(t, only, "own4")
	if sku.RefSource != RefBranch || sku.Fallback || sku.NPeers != 1 || !sku.LowCoverage {
		t.Fatalf("branch-only keeps the single branch competitor, low coverage, no fallback: %+v", sku)
	}
	if only.KPIs.ChainFallback != 0 {
		t.Fatalf("branch-only has no chain fallback: %d", only.KPIs.ChainFallback)
	}

	d, ok := ds.Detail(q, "own4", Options{})
	if !ok || d.SKU.RefSource != RefBranch || len(d.Candidates) == 0 {
		t.Fatalf("detail must agree with the list row: %+v ok=%v", d.SKU, ok)
	}
	for _, c := range d.Candidates {
		if c.Barcode != "c8kg" && !c.Excluded {
			t.Fatalf("branch detail lists only the branch's competitors, got %s", c.Barcode)
		}
	}
}

func TestBranchOnlyIsIgnoredOnLegacyData(t *testing.T) {
	ds := Prepare(branchRows(false))
	for _, branchOnly := range []bool{false, true} {
		res := ds.Compute(Query{Chain: chainFat, Store: storeB, Year: 2026, Month: 10, BranchOnly: branchOnly}, Options{})
		sku := findSKU(t, res, "own4")
		if sku.RefSource != RefChain || sku.Fallback || sku.NPeers != 4 {
			t.Fatalf("legacy data (branchOnly=%v) must use the chain reference: %+v", branchOnly, sku)
		}
		if res.CompetitorBranchLevel || !res.CompetitorChainOnly || res.CompetitorNoteAR != domain.CompetitorChainOnlyNoteAR {
			t.Fatalf("legacy branch view carries the chain-only note: %+v", res)
		}
		if res.KPIs.VolumeShare != nil {
			t.Fatalf("legacy branch view hides the branch share")
		}
	}
}

func TestMixedLegacyAndBranchMonthsDecidePerChainMonth(t *testing.T) {
	rows := branchRows(true)
	// September is legacy for the same chain: same competitor, one row, on one branch.
	rows = append(rows,
		sale("own4", "فيبا 4 كجم ليمون", catDish, storeB, "2026-09-01", true, 5, 40),
		sale("c3kg", "بريل 3 كجم", catDish, storeA, "2026-09-01", false, 20, 36),
	)
	ds := Prepare(rows)
	if !ds.CompetitorBranchLevel(chainFat, "2026-10") || ds.CompetitorBranchLevel(chainFat, "2026-09") {
		t.Fatalf("scope must be decided per chain x month")
	}
	if !ds.CompetitorBranchLevelPeriod(chainFat, []string{"2026-10"}) ||
		ds.CompetitorBranchLevelPeriod(chainFat, []string{"2026-09", "2026-10"}) {
		t.Fatalf("a period is branch-level only when every month with competitor rows is")
	}
	sep := ds.Compute(Query{Chain: chainFat, Store: storeB, Year: 2026, Month: 9}, Options{})
	if sep.CompetitorBranchLevel || !sep.CompetitorChainOnly {
		t.Fatalf("legacy month stays chain-only: %+v", sep)
	}
	all := ds.Compute(Query{Chain: chainFat, Store: storeB, Year: 2026, Month: 0, BranchOnly: true}, Options{})
	if all.CompetitorBranchLevel || !all.CompetitorChainOnly {
		t.Fatalf("a period touching a legacy month behaves like #306: %+v", all)
	}
}
