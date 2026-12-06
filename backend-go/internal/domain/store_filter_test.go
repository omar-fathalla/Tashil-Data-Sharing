package domain

import "testing"

func TestStoreFilterMatchesIsExactNotSubstring(t *testing.T) {
	type store struct{ id, name string }
	smouha := store{"fat_smouha", "فرع سموحة"}
	mini := store{"fat_smouha_mini", "فرع سموحة ميني"}
	cases := []struct {
		filter string
		want   map[store]bool
	}{
		{"fat_smouha", map[store]bool{smouha: true, mini: false}},
		{"fat_smouha_mini", map[store]bool{smouha: false, mini: true}},
		{"فرع سموحة", map[store]bool{smouha: true, mini: false}},
		{"فرع سموحة ميني", map[store]bool{smouha: false, mini: true}},
		{"  FAT_SMOUHA ", map[store]bool{smouha: true, mini: false}},
		{"سموحة", map[store]bool{smouha: false, mini: false}},
		{"", map[store]bool{smouha: true, mini: true}},
		{"all", map[store]bool{smouha: true, mini: true}},
		{"الكل", map[store]bool{smouha: true, mini: true}},
	}
	for _, c := range cases {
		for s, want := range c.want {
			if got := StoreFilterMatches(c.filter, s.id, s.name); got != want {
				t.Errorf("filter %q vs %+v = %v, want %v", c.filter, s, got, want)
			}
		}
	}
}

// IDs such as "2", "mall" and "outlet" are contained in other branches' IDs; the old two-way
// substring match pulled the parent in as soon as the child (or vice versa) was selected.
func TestStoreFilterShortIDsDoNotWiden(t *testing.T) {
	ids := []string{"2", "12", "mall", "city_mall", "outlet", "city_outlet", "s20"}
	for _, filter := range []string{"2", "mall", "outlet"} {
		var got []string
		for _, id := range ids {
			if StoreFilterMatches(filter, id, "") {
				got = append(got, id)
			}
		}
		if len(got) != 1 || got[0] != filter {
			t.Errorf("filter %q matched %v, want only itself", filter, got)
		}
	}
	// A long filter that happens to contain a short ID must not select that short branch either.
	if StoreFilterMatches("city_mall", "mall", "") || StoreFilterMatches("fat_smouha_mini", "fat_smouha", "") {
		t.Error("filter containing a branch ID must not select that branch")
	}
}

func TestStoreScopeKeepsAreaLabelsButIsolatesRealStores(t *testing.T) {
	stores := [][2]string{{"fat_smouha", "فرع سموحة"}, {"fat_smouha_mini", "فرع سموحة ميني"}, {"fat_rehab", "فرع الرحاب"}}
	has := func(key string) bool {
		for _, s := range stores {
			if StoreFilterKey(s[0]) == key || StoreFilterKey(s[1]) == key {
				return true
			}
		}
		return false
	}
	exact := NewStoreScope("فرع سموحة", has)
	if !exact.Matches("fat_smouha", "فرع سموحة") || exact.Matches("fat_smouha_mini", "فرع سموحة ميني") {
		t.Error("a scope equal to one store must not absorb a store whose name contains it")
	}
	area := NewStoreScope("رحاب", has)
	if !area.Matches("fat_rehab", "فرع الرحاب") || area.Matches("fat_smouha", "فرع سموحة") {
		t.Error("an area label keeps matching by substring")
	}
	if all := NewStoreScope("كل الفروع", has); all.Active() || !all.Matches("x", "y") {
		t.Error("the all-branches label must not restrict")
	}
}
