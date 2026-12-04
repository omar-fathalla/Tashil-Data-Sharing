package arabicqa

import (
	"strings"
	"testing"
)

func TestProfitToolsLeaveOutMonthsBeforePriceList(t *testing.T) {
	for _, name := range []string{ToolSellOutOverviewMonthly, ToolPricingMargin} {
		spec, ok := findToolSpec(name)
		if !ok {
			t.Fatalf("missing tool %s", name)
		}
		for _, tc := range []struct{ in, want string }{{"2026-08-01", "2026-08"}, {"", ""}, {"garbage", ""}} {
			built, err := spec.Build("tashil-data-sharing", "tashil_analytics", "tenant-adeco", map[string]interface{}{costFromArg: tc.in})
			if err != nil {
				t.Fatal(err)
			}
			if err := ValidateReadOnlyParameterizedSQL(built.SQL, "tashil-data-sharing", "tashil_analytics", built.Params); err != nil {
				t.Fatalf("%s: %v", name, err)
			}
			got := "<unset>"
			for _, p := range built.Params {
				if p.Name == "cost_from" {
					got = p.Value.(string)
				}
			}
			if got != tc.want {
				t.Fatalf("%s cost_from(%q) = %q, want %q", name, tc.in, got, tc.want)
			}
			if !strings.Contains(built.SQL, costedRowSQL) {
				t.Fatalf("%s must cost only rows in priced months:\n%s", name, built.SQL)
			}
			if _, leaked := built.SanitizedArgs[costFromArg]; leaked {
				t.Fatalf("%s: runner-only arg leaked into the shown args", name)
			}
		}
	}
}

func TestNullToolValuesAreUnavailableNotZero(t *testing.T) {
	spec, _ := findToolSpec(ToolSellOutOverviewMonthly)
	built, err := spec.Build("p", "d", "tenant-adeco", nil)
	if err != nil {
		t.Fatal(err)
	}
	exec := &ToolExecutionResult{
		ToolName: built.ToolName, Columns: built.Columns, EntityKey: built.EntityKey,
		Rows: []map[string]interface{}{
			{"month_key": "2026-01", "net_revenue": 1000.0, "retailer_gross_profit": nil},
			{"month_key": "2026-08", "net_revenue": 2000.0, "retailer_gross_profit": 300.0},
		},
	}
	store := NewFactStore()
	payload := store.RegisterToolExecution(exec)
	res, ok := store.Result(payload["result_id"].(string))
	if !ok {
		t.Fatal("result not registered")
	}
	if _, has := res.RowFacts[0]["retailer_gross_profit"]; has {
		t.Fatal("a NULL profit must not become a citable fact")
	}
	if id := res.SummaryID["sum_retailer_gross_profit"]; id != "" {
		if f, _ := store.Fact(id); f.Value != 300 {
			t.Fatalf("profit total must cover only months with a cost, got %v", f.Value)
		}
	}
	tbl, err := buildReportTableFromResult("t1", "", res, []string{"month_key", "retailer_gross_profit"})
	if err != nil {
		t.Fatal(err)
	}
	if d := tbl.Rows[0][1].Display; d != unavailableDisplay {
		t.Fatalf("NULL profit must show «—», got %q", d)
	}
	if d := tbl.Rows[1][1].Display; d == unavailableDisplay {
		t.Fatalf("a real profit must be shown, got %q", d)
	}
}
