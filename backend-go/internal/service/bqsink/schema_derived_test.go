package bqsink

import (
	"testing"

	"github.com/tashil/data-sharing/backend/internal/domain"
)

// Match-status fields are derived at enrichment time; they must not add columns to sell_in_records.
func TestSellInSchemaExcludesDerivedMatchFields(t *testing.T) {
	derived := map[string]bool{
		"item_match_status": true, "suggested_item_code": true, "suggested_item_name": true, "official_item_name": true,
	}
	for _, f := range SchemaFor(domain.SellInRecord{}) {
		if derived[f.Name] {
			t.Fatalf("derived field %q leaked into the BigQuery schema", f.Name)
		}
	}
	row := RowFor(domain.SellInRecord{ItemMatchStatus: "exact", OfficialItemName: "x"})
	for k := range derived {
		if _, ok := row[k]; ok {
			t.Fatalf("derived field %q leaked into the stored row", k)
		}
	}
}
