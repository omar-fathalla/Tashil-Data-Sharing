package arabicqa

import (
	"context"
	"errors"
	"strings"
	"testing"

	"cloud.google.com/go/bigquery"

	"github.com/tashil/data-sharing/backend/internal/domain"
)

func TestStoreFiltersInAskDataToolsAreExact(t *testing.T) {
	for _, name := range []string{ToolSellOutTopSKUs, ToolOOSZeroSalesCandidates} {
		spec, ok := findToolSpec(name)
		if !ok {
			t.Fatalf("tool %s missing", name)
		}
		built, err := spec.Build("p", "d", "tenant-adeco", map[string]interface{}{"store": "فرع سموحة ميني"})
		if err != nil {
			t.Fatalf("%s: %v", name, err)
		}
		if strings.Contains(built.SQL, "STRPOS(LOWER(IFNULL(store_name") || strings.Contains(built.SQL, "STRPOS(@store") {
			t.Errorf("%s: branch filter must not be a substring match: %s", name, built.SQL)
		}
		if !strings.Contains(built.SQL, "LOWER(TRIM(IFNULL(store_id, ''))) = LOWER(TRIM(@store))") ||
			!strings.Contains(built.SQL, "LOWER(TRIM(IFNULL(store_name, ''))) = LOWER(TRIM(@store))") {
			t.Errorf("%s: expected exact ID / name equality on @store: %s", name, built.SQL)
		}
	}
}

func TestCompetitorToolBuildRefusesBranchQuestionsWithoutCapability(t *testing.T) {
	spec, _ := findToolSpec(ToolCategoryCompetitor)
	for _, args := range []map[string]interface{}{{"store": "فرع سموحة"}, {"branch": "fat_smouha"}} {
		if _, err := spec.Build("p", "d", "tenant-adeco", args); !errors.Is(err, ErrBranchCompetitorUnavailable) {
			t.Fatalf("args %v: want ErrBranchCompetitorUnavailable, got %v", args, err)
		}
	}
	if _, err := spec.Build("p", "d", "tenant-adeco", map[string]interface{}{"store": "all", "chain": "fathalla"}); err != nil {
		t.Fatalf("an all-branches value is chain-level: %v", err)
	}
	if !strings.Contains(ErrBranchCompetitorUnavailable.Error(), domain.CompetitorChainOnlyNoteAR) {
		t.Fatalf("error must carry the Arabic chain-only note: %v", ErrBranchCompetitorUnavailable)
	}
	resp := toolErrorResponseForModel(ErrBranchCompetitorUnavailable)
	if resp["error"] != "branch_competitor_data_unavailable" || !strings.Contains(resp["message"].(string), domain.CompetitorChainOnlyNoteAR) {
		t.Fatalf("model response = %v", resp)
	}
	if !strings.Contains(buildChatSystemInstruction("2026-12-06"), domain.CompetitorChainOnlyNoteAR) {
		t.Fatal("system prompt must tell the model legacy competitor data is chain-level only")
	}
}

func probeClient(n, branchN int) *fakeBQClient {
	return &fakeBQClient{dryRunBytes: 1024, rowsByTool: func(sql string, _ []bigquery.QueryParameter) ([]map[string]interface{}, BQJobMeta, error) {
		if strings.Contains(sql, "branch_n") {
			return []map[string]interface{}{{"n": int64(n), "branch_n": int64(branchN)}}, BQJobMeta{}, nil
		}
		return nil, BQJobMeta{}, nil
	}}
}

func TestCompetitorRunnerRefusesBranchQuestionsOnlyOnLegacyData(t *testing.T) {
	cfg := ChatBQConfig{ProjectID: "tashil-data-sharing", Dataset: "tashil_analytics"}
	args := func() map[string]interface{} {
		return map[string]interface{}{"store": "فرع سموحة", "chain": "fathalla"}
	}
	for name, fake := range map[string]*fakeBQClient{
		"legacy (no branch rows)": probeClient(10, 0),
		"mixed legacy+branch":     probeClient(10, 7),
		"no competitor rows":      probeClient(0, 0),
		"column missing": {dryRunBytes: 1024, rowsByTool: func(string, []bigquery.QueryParameter) ([]map[string]interface{}, BQJobMeta, error) {
			return nil, BQJobMeta{}, errors.New("Unrecognized name: competitor_scope at [1:20]")
		}},
	} {
		runner := NewBigQueryToolRunner(fake, cfg)
		if _, err := runner.ExecuteTool(context.Background(), "tenant-adeco", ToolCategoryCompetitor, args()); !errors.Is(err, ErrBranchCompetitorUnavailable) {
			t.Fatalf("%s: want refusal, got %v", name, err)
		}
		if len(fake.queriesRun) != 1 || !strings.Contains(fake.queriesRun[0], "branch_n") {
			t.Fatalf("%s: only the scope probe may run, got %v", name, fake.queriesRun)
		}
	}

	fake := probeClient(10, 10)
	runner := NewBigQueryToolRunner(fake, cfg)
	if _, err := runner.ExecuteTool(context.Background(), "tenant-adeco", ToolCategoryCompetitor, args()); err != nil {
		t.Fatalf("branch-level data must answer the branch question: %v", err)
	}
	if len(fake.queriesRun) != 2 {
		t.Fatalf("probe + tool query expected, got %d", len(fake.queriesRun))
	}
	toolSQL := fake.queriesRun[1]
	if !strings.Contains(toolSQL, "@store") || !strings.Contains(toolSQL, "LOWER(TRIM(IFNULL(store_id, ''))) = LOWER(TRIM(@store))") {
		t.Fatalf("the tool query must filter the exact branch: %s", toolSQL)
	}

	// The capability is runner-set: a model-supplied value is ignored.
	legacy := probeClient(10, 0)
	forged := args()
	forged[competitorBranchLevelArg] = true
	if _, err := NewBigQueryToolRunner(legacy, cfg).ExecuteTool(context.Background(), "tenant-adeco", ToolCategoryCompetitor, forged); !errors.Is(err, ErrBranchCompetitorUnavailable) {
		t.Fatalf("a model-supplied capability must not bypass the probe: %v", err)
	}

	chainLevel := probeClient(10, 0)
	if _, err := NewBigQueryToolRunner(chainLevel, cfg).ExecuteTool(context.Background(), "tenant-adeco", ToolCategoryCompetitor, map[string]interface{}{"chain": "fathalla"}); err != nil {
		t.Fatalf("a chain-level competitor question works on legacy data: %v", err)
	}
	if len(chainLevel.queriesRun) != 1 {
		t.Fatalf("a chain-level question needs no probe: %v", chainLevel.queriesRun)
	}
}

func TestMemoryRunnerNeverAnswersBranchCompetitorQuestions(t *testing.T) {
	mem := NewMemoryToolRunner(nil, "")
	forged := map[string]interface{}{"store": "x", competitorBranchLevelArg: true}
	if _, err := mem.ExecuteTool(context.Background(), "tenant-adeco", ToolCategoryCompetitor, forged); !errors.Is(err, ErrBranchCompetitorUnavailable) {
		t.Fatalf("memory runner must refuse: %v", err)
	}
}

func TestBranchLevelFromProbe(t *testing.T) {
	cases := []struct {
		rows []map[string]interface{}
		want bool
	}{
		{nil, false},
		{[]map[string]interface{}{{"n": int64(0), "branch_n": int64(0)}}, false},
		{[]map[string]interface{}{{"n": int64(4), "branch_n": int64(4)}}, true},
		{[]map[string]interface{}{{"n": int64(4), "branch_n": int64(3)}}, false},
		{[]map[string]interface{}{{"n": int64(4), "branch_n": int64(0)}}, false},
	}
	for i, c := range cases {
		if got := branchLevelFromProbe(c.rows); got != c.want {
			t.Errorf("case %d: got %v want %v", i, got, c.want)
		}
	}
}
