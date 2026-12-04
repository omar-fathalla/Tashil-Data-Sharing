package unitindex

import "testing"

func TestMatchesSearch(t *testing.T) {
	shower := []string{"ديفا سائل الاستحمام 1 لتر", "Diva Shower Gel 1L", "Diva", "6221234567890"}
	cases := []struct {
		name  string
		query string
		item  []string
		want  bool
	}{
		{"empty matches everything", "  ", shower, true},
		{"synonym دوش finds استحمام", "دوش", shower, true},
		{"synonym شاور finds استحمام", "شاور", shower, true},
		{"synonym استحمام finds shower gel", "استحمام", []string{"Diva Shower Gel 1L"}, true},
		{"synonym with article", "الدوش", shower, true},
		{"hamza and taa marbuta folded", "ســائل", []string{"سايل غسيل"}, true},
		{"أ إ آ fold to ا", "أطباق", []string{"صابون سائل اطباق"}, true},
		{"ى folds to ي", "فيبا ليمونى", []string{"فيبا ليموني"}, true},
		{"ة folds to ه", "مسحوقة", []string{"مسحوقه غسيل"}, true},
		{"tashkeel stripped", "سَائِل", shower, true},
		{"matches brand", "ديفا", []string{"سائل استحمام", "", "ديفا", "1"}, true},
		{"matches barcode", "6221234", shower, true},
		{"every word must match", "دوش فيبا", shower, false},
		{"words in any order", "1 لتر دوش", shower, true},
		{"spaces ignored", "فيباجل", []string{"فيبا جل 4 كجم"}, true},
		{"unrelated word does not match", "شامبو", shower, false},
		{"synonym does not leak across groups", "جل", []string{"مسحوق غسيل"}, false},
	}
	for _, c := range cases {
		if got := MatchesSearch(c.query, c.item...); got != c.want {
			t.Errorf("%s: MatchesSearch(%q) = %v, want %v", c.name, c.query, got, c.want)
		}
	}
}
