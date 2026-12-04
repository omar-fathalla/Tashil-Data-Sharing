// Package unitindex computes the competitive unit-price index for the
// compare page: pack-size parsing, peer matching and revenue-weighted roll-ups.
// Everything here is pure Go (no I/O) so the same logic runs for branch,
// chain and month scopes and is fully unit-testable.
package unitindex

import (
	"strings"
	"unicode"
)

// Normalize folds Arabic spelling variants, digits and punctuation so the
// size parser and the brand / keyword matchers see one canonical form.
func Normalize(s string) string {
	var b strings.Builder
	b.Grow(len(s))
	for _, r := range s {
		switch {
		case r >= '٠' && r <= '٩':
			r = '0' + (r - '٠')
		case r >= '۰' && r <= '۹':
			r = '0' + (r - '۰')
		}
		switch r {
		case 'ـ':
			continue
		case '٫':
			r = '.'
		case '،', '٬':
			r = ','
		case '×', 'Х':
			r = '*'
		case 'أ', 'إ', 'آ', 'ٱ':
			r = 'ا'
		case 'ى':
			r = 'ي'
		case 'ة':
			r = 'ه'
		case 'پ':
			r = 'ب'
		case 'ڤ':
			r = 'ف'
		case 'ک':
			r = 'ك'
		case 'ی':
			r = 'ي'
		case '\u00a0', '\t', '\n', '\r':
			r = ' '
		}
		if r >= 0x064B && r <= 0x0652 {
			continue
		}
		b.WriteRune(unicode.ToLower(r))
	}
	return strings.Join(strings.Fields(b.String()), " ")
}

// NormalizeSearch is Normalize plus removal of spaces, used for loose
// substring search over SKU names and barcodes.
func NormalizeSearch(s string) string {
	return strings.ReplaceAll(Normalize(s), " ", "")
}

func isArabicLetter(r rune) bool {
	return r >= 0x0621 && r <= 0x064A || r >= 0x0671 && r <= 0x06D3
}

func isLatinLetter(r rune) bool {
	return r >= 'a' && r <= 'z' || r >= 'A' && r <= 'Z'
}

// tokens splits a normalized string on non-letter/non-digit runes and strips
// common Arabic proclitics so keyword matching works on "بالليمون" / "للاطباق".
func tokens(s string) []string {
	raw := strings.FieldsFunc(s, func(r rune) bool {
		return !(isArabicLetter(r) || isLatinLetter(r))
	})
	out := make([]string, 0, len(raw)*2)
	for _, t := range raw {
		out = append(out, t)
		for _, p := range []string{"بال", "وال", "لل", "ال", "و", "ب", "ل"} {
			if strings.HasPrefix(t, p) && len([]rune(t))-len([]rune(p)) >= 3 {
				out = append(out, strings.TrimPrefix(t, p))
				break
			}
		}
	}
	return out
}
