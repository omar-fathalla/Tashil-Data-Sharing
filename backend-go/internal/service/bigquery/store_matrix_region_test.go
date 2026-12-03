package bigquery

import (
	"testing"

	"github.com/tashil/data-sharing/backend/internal/domain"
	"github.com/tashil/data-sharing/backend/internal/service/branchnorm"
)

const (
	regionEast  = "شرق الإسكندرية"
	regionWest  = "غرب الإسكندرية"
	regionDelta = "الدلتا والبحيرة"
	regionCairo = "القاهرة الكبرى"
)

// Every branch of the Fathalla catalog with the region it had before the blanket
// fat_ → شرق الإسكندرية fallback was removed. The ID is fat_<frozen slug>.
var fathallaRegions = []struct{ slug, name, region string }{
	{"smouha", "سموحة", regionEast},
	{"smouha_mini", "سموحة ميني", regionEast},
	{"gardenia", "جاردينيا", regionEast},
	{"hanoville", "هانوفيل", regionWest},
	{"october", "أكتوبر", regionCairo},
	{"tanta", "طنطا", regionDelta},
	{"tanta_outlet", "طنطا - اوت ليت مول", regionDelta},
	{"agamy_star", "عجمي ستار", regionWest},
	{"ibrahimia", "الإبراهيمية", regionEast},
	{"ibrahimia_mini", "الإبراهيمية ميني", regionEast},
	{"sidi_gaber_mini", "سيدي جابر ميني", regionEast},
	{"sidi_gaber_station", "سيدي جابر المحطة", regionEast},
	{"kafr_eldawar", "كفر الدوار", regionDelta},
	{"kafr_eldawar_mall", "كفر الدوار - مول", regionDelta},
	{"matrouh", "مطروح", regionWest},
	{"damanhour_andalus", "دمنهور الأندلس", regionDelta},
	{"damanhour_stadium", "دمنهور - الاستاد", regionDelta},
	{"anfoushy", "الأنفوشي", regionWest},
	{"mahalla", "المحلة الكبرى", regionDelta},
	{"fleming", "فلمنج", regionEast},
	{"dekheila_mini", "الدخيلة ميني", regionWest},
	{"dekheila_mini_2", "الدخيلة مينى 2", regionWest},
	{"sidi_bishr_mini", "سيدي بشر ميني", regionEast},
	{"rozana", "روزانا", regionEast},
	{"elnasr", "النصر", regionEast},
	{"toson", "طوسون", regionEast},
	{"abu_youssef", "ابو يوسف", regionWest},
	{"stanley", "ستانلي", regionEast},
	{"amwaj_north_coast", "أمواج - الساحل الشمالي", regionWest},
	{"malak_hefny", "ملك حفنى", regionEast},
	{"city_square", "سيتي سكوير", regionEast},
	{"rehab_city", "مدينة الرحاب", regionCairo},
	{"nice_2", "نيس2", regionEast},
	{"new_damietta", "دمياط الجديدة", regionDelta},
	{"maadi", "المعادي", regionCairo},
	{"dokki", "الدقي", regionCairo},
	{"nasr_city", "مدينة نصر", regionCairo},
	{"badr_city", "مدينة بدر", regionCairo},
}

func TestFathallaBranchRegionsAreUnchanged(t *testing.T) {
	for _, b := range fathallaRegions {
		id := "fat_" + b.slug
		for _, name := range []string{"فرع فتح الله - " + b.name, "فتح الله - " + b.name, b.name} {
			if got := storeMatrixRegion(id, name); got != b.region {
				t.Errorf("matrix %s %q: want %s got %s", id, name, b.region, got)
			}
		}
		if got := getStoreRegion(id, ""); got != b.region {
			t.Errorf("by ID only %s: want %s got %s", id, b.region, got)
		}
	}
	if _, ok := branchnorm.BySlug("badr_city"); !ok || len(fathallaRegions) != branchnorm.CatalogSize() {
		t.Fatalf("this table must list every catalog branch (%d of %d)", len(fathallaRegions), branchnorm.CatalogSize())
	}
}

func TestBadrIsGreaterCairoWhateverTheIDOrSpelling(t *testing.T) {
	cases := []struct{ id, name string }{
		{"fat_badr_city", "فرع فتح الله - مدينة بدر"},
		{"fat_auto_e6d66810", "فرع فتح الله - مدينة بدر"},
		{"fat_auto_e6d66810", "فتح الله - مدينه بدر"},
		{"fat_auto_e6d66810", ""},
		{"fat_auto_e6d66810", "Badr City"},
		{"fat_auto_e6d66810", "فرع فتح الله - بدر"},
	}
	for _, c := range cases {
		if got := storeMatrixRegion(c.id, c.name); got != regionCairo {
			t.Errorf("%s %q: want %s got %s", c.id, c.name, regionCairo, got)
		}
	}
}

func TestLegacyStoreIDsMapToCatalogIDs(t *testing.T) {
	if got := branchnorm.CanonicalStoreID("fat_auto_e6d66810"); got != "fat_badr_city" {
		t.Fatalf("legacy Badr ID must map to the catalog ID, got %s", got)
	}
	if branchnorm.CanonicalStoreID("fat_smouha") != "fat_smouha" || branchnorm.CanonicalStoreID("fat_auto_deadbeef") != "fat_auto_deadbeef" {
		t.Fatal("other IDs must be left alone")
	}
}

// No branch is placed in a region by a guess: unknown branches stay «غير محدد».
func TestUnknownBranchGetsNeutralRegion(t *testing.T) {
	for _, c := range []struct{ id, name string }{
		{"fat_auto_12345678", "فرع فتح الله - فرع جديد"},
		{"fat_auto_12345678", ""},
		{"fat_zzz", "فتح الله - ززز"},
		{"kaz_auto_abcdef01", "كازيون - مكان غير معروف"},
	} {
		if got := storeMatrixRegion(c.id, c.name); got != RegionUnknown {
			t.Errorf("%s %q: want %s got %s", c.id, c.name, RegionUnknown, got)
		}
	}
	if RegionUnknown != "غير محدد" {
		t.Fatal("neutral region label changed")
	}
}

// Rows stored under the auto ID and rows stored under the catalog ID are one branch.
func TestStoreMatrixMergesLegacyBadrIDAndFlagsPartialMonths(t *testing.T) {
	tn := "tenant-sm-badr"
	name := "فرع فتح الله - مدينة بدر"
	facts := []domain.SellOutFact{
		smFact(tn, "fathalla", "fat_auto_e6d66810", name, "b1", "2026-05-05", 100, 1),
		smFact(tn, "fathalla", "fat_badr_city", name, "b2", "2026-06-05", 100, 1),
		smFact(tn, "fathalla", "fat_smouha", "سموحة", "s1", "2026-01-05", 100, 1),
		smFact(tn, "fathalla", "fat_smouha", "سموحة", "s2", "2026-06-05", 100, 1),
	}
	res := loadMatrix(t, facts, tn, StoreMatrixFilter{Year: 2026})
	badr := storeByID(res, "fat_badr_city")
	if badr == nil || len(res.Stores) != 2 {
		t.Fatalf("legacy and catalog rows must merge into one branch: %+v", res.Stores)
	}
	if badr.Region != regionCairo {
		t.Fatalf("Badr region: %s", badr.Region)
	}
	if badr.MonthsWithData != 2 || badr.FirstMonth != "2026-05" {
		t.Fatalf("Badr months %d first %q", badr.MonthsWithData, badr.FirstMonth)
	}
	if sm := storeByID(res, "fat_smouha"); sm == nil || sm.MonthsWithData != 2 || sm.FirstMonth != "2026-01" {
		t.Fatalf("Smouha: %+v", sm)
	}
	if len(res.Period.Months) != 3 {
		t.Fatalf("the period spans Jan, May and Jun: %v", res.Period.Months)
	}
}
