package unitindex

import "strings"

// searchSynonyms are words shoppers use interchangeably for the same product
// type, so «دوش» finds items named «شاور جل» or «سائل الاستحمام». Every entry is
// already in foldSearch form. Keep the list short and unambiguous.
var searchSynonyms = [][]string{
	{"دوش", "شاور", "استحمام", "shower"},
	{"سايل", "ليكويد", "liquid"},
	{"جل", "gel"},
	{"صحون", "اطباق"},
	{"مسحوق", "بودره", "powder"},
	{"شامبو", "shampoo"},
	{"صابون", "soap"},
}

var searchSynonymIndex = func() map[string][]string {
	m := map[string][]string{}
	for _, g := range searchSynonyms {
		for _, w := range g {
			m[w] = g
		}
	}
	return m
}()

// foldSearch is Normalize plus the hamza-on-yeh / waw forms and the «ال» article
// on each word, so «الاستحمام» and «استحمام» compare equal.
func foldSearch(s string) string {
	s = strings.NewReplacer("ئ", "ي", "ؤ", "و", "ء", "").Replace(Normalize(s))
	words := strings.Fields(s)
	for i, w := range words {
		if strings.HasPrefix(w, "ال") && len([]rune(w)) > 4 {
			words[i] = strings.TrimPrefix(w, "ال")
		}
	}
	return strings.Join(words, " ")
}

// MatchesSearch reports whether every word of query is found in the SKU's name,
// brand or barcode (a word may match through a synonym). A query that, with spaces
// removed, is a substring of the name also matches, so «فيبا جل» finds «فيباجل».
func MatchesSearch(query string, fields ...string) bool {
	q := foldSearch(query)
	if q == "" {
		return true
	}
	hay := foldSearch(strings.Join(fields, " "))
	if strings.Contains(strings.ReplaceAll(hay, " ", ""), strings.ReplaceAll(q, " ", "")) {
		return true
	}
	for _, w := range strings.Fields(q) {
		if !wordMatches(hay, w) {
			return false
		}
	}
	return true
}

func wordMatches(hay, w string) bool {
	if strings.Contains(hay, w) {
		return true
	}
	for _, alt := range searchSynonymIndex[w] {
		if strings.Contains(hay, alt) {
			return true
		}
	}
	return false
}
