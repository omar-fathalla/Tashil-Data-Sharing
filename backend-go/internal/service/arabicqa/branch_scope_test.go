package arabicqa

import (
	"context"
	"errors"
	"strings"
	"testing"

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

func TestCompetitorToolRefusesBranchLevelQuestions(t *testing.T) {
	spec, _ := findToolSpec(ToolCategoryCompetitor)
	for _, args := range []map[string]interface{}{{"store": "فرع سموحة"}, {"branch": "fat_smouha"}} {
		if _, err := spec.Build("p", "d", "tenant-adeco", args); !errors.Is(err, ErrBranchCompetitorUnavailable) {
			t.Fatalf("args %v: want ErrBranchCompetitorUnavailable, got %v", args, err)
		}
	}
	if _, err := spec.Build("p", "d", "tenant-adeco", map[string]interface{}{"store": "all", "chain": "fathalla"}); err != nil {
		t.Fatalf("an all-branches value is chain-level: %v", err)
	}

	fake := &fakeBQClient{dryRunBytes: 1024}
	runner := NewBigQueryToolRunner(fake, ChatBQConfig{ProjectID: "tashil-data-sharing", Dataset: "tashil_analytics"})
	if _, err := runner.ExecuteTool(context.Background(), "tenant-adeco", ToolCategoryCompetitor, map[string]interface{}{"store": "فرع سموحة"}); !errors.Is(err, ErrBranchCompetitorUnavailable) {
		t.Fatalf("runner must refuse before querying BigQuery, got %v", err)
	}
	if len(fake.queriesRun) != 0 {
		t.Fatalf("no query may run for a branch-level competitor question: %v", fake.queriesRun)
	}
	if !strings.Contains(ErrBranchCompetitorUnavailable.Error(), domain.CompetitorChainOnlyNoteAR) {
		t.Fatalf("error must carry the Arabic chain-only note: %v", ErrBranchCompetitorUnavailable)
	}

	resp := toolErrorResponseForModel(ErrBranchCompetitorUnavailable)
	if resp["error"] != "branch_competitor_data_unavailable" || !strings.Contains(resp["message"].(string), domain.CompetitorChainOnlyNoteAR) {
		t.Fatalf("model response = %v", resp)
	}
	if !strings.Contains(buildChatSystemInstruction("2026-12-06"), domain.CompetitorChainOnlyNoteAR) {
		t.Fatal("system prompt must tell the model competitor data is chain-level only")
	}

	mem := NewMemoryToolRunner(nil, "")
	if _, err := mem.ExecuteTool(context.Background(), "tenant-adeco", ToolCategoryCompetitor, map[string]interface{}{"store": "x"}); !errors.Is(err, ErrBranchCompetitorUnavailable) {
		t.Fatalf("memory runner must refuse too: %v", err)
	}
}
