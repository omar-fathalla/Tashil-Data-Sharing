package gemini

import (
	"fmt"
	"hash/fnv"
	"testing"

	"github.com/tashil/data-sharing/backend/internal/service/branchnorm"
)

// Rows uploaded before مدينة بدر joined the catalog carry fat_auto_<fnv32a(key)>; that ID
// must be exactly what the alias in branchnorm points away from.
func TestBadrLegacyAutoIDIsHashOfItsName(t *testing.T) {
	h := fnv.New32a()
	_, _ = h.Write([]byte(normalizeBranchKey("مدينة بدر")))
	legacy := fmt.Sprintf("fat_auto_%x", h.Sum32())
	if legacy != "fat_auto_e6d66810" {
		t.Fatalf("unexpected legacy ID %s", legacy)
	}
	if got := branchnorm.CanonicalStoreID(legacy); got != "fat_badr_city" {
		t.Fatalf("legacy ID not aliased: %s", got)
	}
}

func TestBadrGetsFrozenCatalogStoreID(t *testing.T) {
	for _, raw := range []string{"فرع فتح الله - مدينة بدر", "مدينة بدر", "فتح الله - مدينه بدر"} {
		st := BuildBranchStoreMetadata("fathalla", raw)
		if st.ID != "fat_badr_city" || st.Governorate != "القاهرة" {
			t.Errorf("%q: %+v", raw, st)
		}
	}
}
