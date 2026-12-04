package unitindex

import (
	"fmt"
	"math"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"unicode/utf8"
)

// Unit is the base unit a pack size is normalized to.
type Unit string

const (
	UnitKg   Unit = "kg"
	UnitL    Unit = "L"
	UnitPc   Unit = "pc"
	UnitWash Unit = "wash"
)

// Confidence grades how much the index can trust a parsed size.
// high/med/override enter the index; review/none are listed in data quality.
type Confidence string

const (
	ConfHigh     Confidence = "high"
	ConfMed      Confidence = "med"
	ConfReview   Confidence = "review"
	ConfNone     Confidence = "none"
	ConfOverride Confidence = "override"
)

// Usable reports whether a size with this confidence may enter the index.
func (c Confidence) Usable() bool {
	return c == ConfHigh || c == ConfMed || c == ConfOverride
}

// PackKind separates plain packs, same-item multipacks and cross-item bundles.
type PackKind string

const (
	KindSingle    PackKind = "single"
	KindMultipack PackKind = "multipack"
	KindBundle    PackKind = "bundle"
)

// Part is one sized component of a pack (e.g. the 200 مل bonus in 500+200 مل).
type Part struct {
	Qty   float64 `json:"qty"`
	Unit  Unit    `json:"unit"`
	Bonus bool    `json:"bonus,omitempty"`
}

// PackSize is the parser output for one SKU name.
type PackSize struct {
	Qty             float64    `json:"qty"`
	Unit            Unit       `json:"unit"`
	PerPack         float64    `json:"per_pack"`
	Multiplier      int        `json:"multiplier"`
	Parts           []Part     `json:"parts,omitempty"`
	AltQty          float64    `json:"alt_qty,omitempty"`
	AltUnit         Unit       `json:"alt_unit,omitempty"`
	MixedKgL        bool       `json:"mixed_kg_l,omitempty"`
	Washes          float64    `json:"washes,omitempty"`
	Kind            PackKind   `json:"kind"`
	Confidence      Confidence `json:"confidence"`
	Rule            string     `json:"rule"`
	Notes           []string   `json:"notes,omitempty"`
	BareNumber      float64    `json:"bare_number,omitempty"`
	NeedsPriceCheck bool       `json:"needs_price_check,omitempty"`
}

// ParseInput carries the SKU name plus the facts that change how carton and
// formula markers are read (own SKUs use "*12" / "- 6 مجموعة" as carton counts).
type ParseInput struct {
	Name    string
	IsOwn   bool
	IsOffer bool
}

type tokKind int

const (
	tkBare tokKind = iota
	tkMass
	tkVol
	tkPc
	tkWash
	tkPack
	tkPackOrPc
	tkCarton
)

type numTok struct {
	val      float64
	start    int
	end      int
	uend     int
	kind     tokKind
	factor   float64
	sub      bool
	typo     bool
	used     bool
	bonus    bool
	inParens bool
	word     string
}

type unitWord struct {
	w      string
	kind   tokKind
	factor float64
	sub    bool
	typo   bool
}

var unitWords = func() []unitWord {
	ws := []unitWord{
		{"كيلو جرام", tkMass, 1, false, false},
		{"كيلوجرام", tkMass, 1, false, false},
		{"كيلوغرام", tkMass, 1, false, false},
		{"كيلو", tkMass, 1, false, false},
		{"كجم", tkMass, 1, false, false},
		{"كج", tkMass, 1, false, false},
		{"كغ", tkMass, 1, false, false},
		{"kg", tkMass, 1, false, false},
		{"ك", tkMass, 1, false, false},
		{"جرام", tkMass, 0.001, true, false},
		{"غرام", tkMass, 0.001, true, false},
		{"جم", tkMass, 0.001, true, false},
		{"غم", tkMass, 0.001, true, false},
		{"gm", tkMass, 0.001, true, false},
		{"gr", tkMass, 0.001, true, false},
		{"g", tkMass, 0.001, true, false},
		{"غ", tkMass, 0.001, true, false},
		{"ملليلتر", tkVol, 0.001, true, false},
		{"مليلتر", tkVol, 0.001, true, false},
		{"مللي", tkVol, 0.001, true, false},
		{"ملي", tkVol, 0.001, true, false},
		{"ملل", tkVol, 0.001, true, false},
		{"مل", tkVol, 0.001, true, false},
		{"ml", tkVol, 0.001, true, false},
		{"مم", tkVol, 0.001, true, true},
		{"م", tkVol, 0.001, true, false},
		{"لترات", tkVol, 1, false, false},
		{"لتر", tkVol, 1, false, false},
		{"ليتر", tkVol, 1, false, false},
		{"اتر", tkVol, 1, false, true},
		{"ltr", tkVol, 1, false, false},
		{"lt", tkVol, 1, false, false},
		{"l", tkVol, 1, false, false},
		{"ل", tkVol, 1, false, false},
		{"اقراص", tkPc, 1, false, false},
		{"قرص", tkPc, 1, false, false},
		{"كبسولات", tkPc, 1, false, false},
		{"كبسوله", tkPc, 1, false, false},
		{"تابلت", tkPc, 1, false, false},
		{"تاب", tkPc, 1, false, false},
		{"حبات", tkPc, 1, false, false},
		{"حبه", tkPc, 1, false, false},
		{"مناديل", tkPc, 1, false, false},
		{"منديل", tkPc, 1, false, false},
		{"ورقات", tkPc, 1, false, false},
		{"ورقه", tkPc, 1, false, false},
		{"شرائح", tkPc, 1, false, false},
		{"شريحه", tkPc, 1, false, false},
		{"pcs", tkPc, 1, false, false},
		{"tabs", tkPc, 1, false, false},
		{"caps", tkPc, 1, false, false},
		{"غسلات", tkWash, 1, false, false},
		{"غسله", tkWash, 1, false, false},
		{"washes", tkWash, 1, false, false},
		{"wash", tkWash, 1, false, false},
		{"عبوات", tkPack, 1, false, false},
		{"عبوه", tkPack, 1, false, false},
		{"قطعه", tkPackOrPc, 1, false, false},
		{"قطع", tkPackOrPc, 1, false, false},
		{"ق", tkPackOrPc, 1, false, false},
		{"مجموعات", tkCarton, 1, false, false},
		{"مجموعه", tkCarton, 1, false, false},
		{"مجوعه", tkCarton, 1, false, false},
		{"مج", tkCarton, 1, false, false},
		{"كرتونه", tkCarton, 1, false, false},
	}
	sort.SliceStable(ws, func(i, j int) bool { return len(ws[i].w) > len(ws[j].w) })
	return ws
}()

var (
	reNumber       = regexp.MustCompile(`\d+(?:[.,]\d+)?`)
	reBonusPct     = regexp.MustCompile(`(\d+(?:[.,]\d+)?)\s*%\s*(?:زياده|مجانا|مجاني|اضافيه|اضافي|هديه|free|extra|more)`)
	reBonusPctPre  = regexp.MustCompile(`(?:زياده|اضافي)\s*(\d+(?:[.,]\d+)?)\s*%`)
	reDiscount     = regexp.MustCompile(`(?:^|[^\p{Arabic}\d])(?:خصم|خ|بسعر|وفر)\s*\d+(?:[.,]\d+)?\s*(?:%|جنيه|ج)?`)
	reMoney        = regexp.MustCompile(`\d+(?:[.,]\d+)?\s*(?:جنيه|ج)(?:[^\p{Arabic}\p{Latin}]|$)`)
	rePercent      = regexp.MustCompile(`\d+(?:[.,]\d+)?\s*%`)
	reInOne        = regexp.MustCompile(`\d+\s*في\s*\d+`)
	reBonusWord    = regexp.MustCompile(`هديه|مجانا|مجاني|زياده|اضافي|free|extra`)
	reRefillWord   = regexp.MustCompile(`^\s*(?:غيار|عبوه|رشاش|اقتصادي|بامب)`)
	reTwoPacksWord = regexp.MustCompile(`(?:^|[^\p{Arabic}])عبوتين(?:[^\p{Arabic}]|$)`)
	reDuoWord      = regexp.MustCompile(`(?:^|[^\p{Arabic}])(ثنائي|ثلاثي)ه?(?:[^\p{Arabic}]|$)`)
	rePumpRefill   = regexp.MustCompile(`\([^()]*(?:مضخه|بامب|رشاش)[^()]*غيار[^()]*\)|\([^()]*غيار[^()]*(?:مضخه|بامب|رشاش)[^()]*\)|\d*\s*(?:مضخه|بامب)\s*\+\s*\d*\s*غيار`)
)

func maskSpans(s string, re *regexp.Regexp) string {
	return re.ReplaceAllStringFunc(s, func(m string) string { return strings.Repeat(" ", len(m)) })
}

func parseNumber(raw string, sub bool) float64 {
	sep := strings.IndexAny(raw, ".,")
	if sep >= 0 {
		frac := raw[sep+1:]
		if sub && len(frac) == 3 {
			raw = raw[:sep] + frac
		} else {
			raw = raw[:sep] + "." + frac
		}
	}
	v, err := strconv.ParseFloat(raw, 64)
	if err != nil {
		return 0
	}
	return v
}

// matchUnit returns the unit word starting at s (after optional spaces).
func matchUnit(s string) (unitWord, int, bool) {
	trimmed := strings.TrimLeft(s, " ")
	skip := len(s) - len(trimmed)
	for _, u := range unitWords {
		if !strings.HasPrefix(trimmed, u.w) {
			continue
		}
		rest := trimmed[len(u.w):]
		next, _ := utf8.DecodeRuneInString(rest)
		ulen := utf8.RuneCountInString(u.w)
		latin := isLatinLetter([]rune(u.w)[0])
		switch {
		case rest == "":
		case latin:
			if isLatinLetter(next) {
				continue
			}
		case ulen >= 3:
		default:
			if isArabicLetter(next) {
				continue
			}
		}
		return u, skip + len(u.w), true
	}
	return unitWord{}, 0, false
}

func reverseUnit(before string) (unitWord, bool) {
	trimmed := strings.TrimRight(before, " ")
	if len(trimmed) == len(before) {
		return unitWord{}, false
	}
	for _, u := range unitWords {
		if u.kind != tkMass && u.kind != tkVol || utf8.RuneCountInString(u.w) < 2 {
			continue
		}
		if !strings.HasSuffix(trimmed, u.w) {
			continue
		}
		prev, _ := utf8.DecodeLastRuneInString(trimmed[:len(trimmed)-len(u.w)])
		if isArabicLetter(prev) || isLatinLetter(prev) {
			continue
		}
		return u, true
	}
	return unitWord{}, false
}

func parenDepthAt(s string, pos int) int {
	d := 0
	for i := 0; i < pos && i < len(s); i++ {
		switch s[i] {
		case '(', '[':
			d++
		case ')', ']':
			if d > 0 {
				d--
			}
		}
	}
	return d
}

func (t numTok) sized() bool {
	return t.kind == tkMass || t.kind == tkVol || t.kind == tkPc || t.kind == tkWash
}

func (t numTok) qty() float64 { return t.val * t.factor }

func isSmallInt(v float64, max float64) bool {
	return v >= 1 && v <= max && v == math.Trunc(v)
}

// Parse extracts the normalized pack size from a retailer or official SKU name.
func Parse(in ParseInput) PackSize {
	text := Normalize(in.Name)
	out := PackSize{Multiplier: 1, Kind: KindSingle, Confidence: ConfNone, Rule: "unparsed"}
	if text == "" {
		return out
	}
	notes := map[string]bool{}
	note := func(n string) { notes[n] = true }

	masked := text
	bonusPct := 0.0
	for _, re := range []*regexp.Regexp{reBonusPct, reBonusPctPre} {
		if m := re.FindStringSubmatch(masked); m != nil {
			bonusPct = parseNumber(m[1], false)
			note("bonus_percent")
		}
		masked = maskSpans(masked, re)
	}
	if rePumpRefill.MatchString(masked) {
		note("pump_refill_ignored")
		masked = maskSpans(masked, rePumpRefill)
	}
	masked = maskSpans(masked, reDiscount)
	masked = maskSpans(masked, reMoney)
	masked = maskSpans(masked, rePercent)
	if reInOne.MatchString(masked) {
		note("formula_ignored")
	}
	masked = maskSpans(masked, reInOne)

	locs := reNumber.FindAllStringIndex(masked, -1)
	toks := make([]numTok, 0, len(locs))
	for _, loc := range locs {
		raw := masked[loc[0]:loc[1]]
		tk := numTok{start: loc[0], end: loc[1], uend: loc[1], kind: tkBare, factor: 1}
		if u, n, ok := matchUnit(masked[loc[1]:]); ok {
			tk.kind, tk.factor, tk.sub, tk.typo, tk.word = u.kind, u.factor, u.sub, u.typo, u.w
			tk.uend = loc[1] + n
		}
		tk.val = parseNumber(raw, tk.sub)
		tk.inParens = parenDepthAt(masked, loc[0]) > 0
		if tk.typo {
			note("unit_typo")
		}
		toks = append(toks, tk)
	}

	// «14 غ 700 مل»: a lone غ next to a real size is a wash count, not grams.
	for i := range toks {
		if toks[i].word != "غ" {
			continue
		}
		for j, o := range toks {
			if j != i && (o.kind == tkMass || o.kind == tkVol) && o.word != "غ" {
				toks[i].kind, toks[i].factor, toks[i].sub = tkWash, 1, false
				break
			}
		}
	}

	gap := func(i int) string {
		if i+1 >= len(toks) {
			return ""
		}
		return strings.TrimSpace(masked[toks[i].uend:toks[i+1].start])
	}

	packCounts := []numTok{}
	offerN := 0
	bareMult := 0
	review := false
	unknownPart := false

	// Star expressions: formula markers (2*1), carton counts (*12) and a*b piece counts.
	for i := 0; i+1 < len(toks); i++ {
		if g := gap(i); g != "*" && g != "x" {
			continue
		}
		a, b := &toks[i], &toks[i+1]
		switch {
		case a.kind == tkBare && b.kind == tkBare:
			if (a.val == 1 || b.val == 1) && a.val <= 12 && b.val <= 12 {
				if in.IsOwn && in.IsOffer && offerN == 0 {
					offerN = int(math.Max(a.val, b.val))
				}
				note("formula_ignored")
			} else {
				note("star_unclear")
				review = true
			}
			a.used, b.used = true, true
		case a.kind == tkBare && b.sized():
			small, big := math.Min(a.val, b.val), math.Max(a.val, b.val)
			if isSmallInt(small, 12) {
				b.val = big
				a.used = true
				packCounts = append(packCounts, numTok{val: small, kind: tkPack})
			} else {
				review = true
				a.used = true
			}
		case a.sized() && b.kind == tkBare:
			switch {
			case b.val >= 5 || b.val == 1:
				note("carton_ignored")
			case isSmallInt(b.val, 4):
				packCounts = append(packCounts, numTok{val: b.val, kind: tkPack})
			}
			b.used = true
		}
	}

	// Detached star / x suffixes: «*12» carton counts on own SKUs, «x3» pack counts.
	for i := range toks {
		t := &toks[i]
		if t.used || t.kind != tkBare {
			continue
		}
		before := strings.TrimRight(masked[:t.start], " ")
		after := strings.TrimLeft(masked[t.uend:], " ")
		starred := strings.HasSuffix(before, "*")
		if !starred && strings.HasSuffix(before, "x") {
			prev, _ := utf8.DecodeLastRuneInString(before[:len(before)-1])
			starred = !isLatinLetter(prev)
		}
		if !starred && (strings.HasPrefix(after, "*") || strings.HasPrefix(after, "x")) {
			next, _ := utf8.DecodeRuneInString(strings.TrimLeft(after[1:], " "))
			starred = !(next >= '0' && next <= '9') && !isLatinLetter(next)
		}
		if !starred {
			continue
		}
		switch {
		case t.val >= 5 || t.val == 1:
			note("carton_ignored")
		case isSmallInt(t.val, 4):
			packCounts = append(packCounts, numTok{val: t.val, kind: tkPack})
		}
		t.used = true
	}

	// Plus expressions: 1+1 multipliers, base+bonus and unit inheritance.
	for i := 0; i+1 < len(toks); i++ {
		if gap(i) != "+" {
			continue
		}
		a, b := &toks[i], &toks[i+1]
		if a.used || b.used {
			continue
		}
		switch {
		case a.kind == tkBare && b.kind == tkBare:
			if isSmallInt(a.val, 4) && isSmallInt(b.val, 4) {
				bareMult += int(a.val + b.val)
				a.used, b.used = true, true
				continue
			}
			sum := a.val + b.val
			for _, t := range toks {
				if t.sized() && math.Abs(t.val-sum) < 1e-9 {
					a.used, b.used = true, true
					note("breakdown_ignored")
				}
			}
		case a.kind == tkBare && b.sized():
			a.kind, a.factor, a.sub = b.kind, b.factor, b.sub
			b.bonus = true
		case a.sized() && b.kind == tkBare:
			if b.val < 10 && reRefillWord.MatchString(masked[b.uend:]) {
				unknownPart = true
				b.used = true
				continue
			}
			b.kind, b.factor, b.sub = a.kind, a.factor, a.sub
			if !a.sub && b.val >= 10 && (a.kind == tkMass || a.kind == tkVol) {
				b.factor, b.sub = 0.001, true
			}
			b.bonus = true
		}
	}

	hasMassVol := false
	hasPc := false
	for _, t := range toks {
		if t.used {
			continue
		}
		if t.kind == tkMass || t.kind == tkVol {
			hasMassVol = true
		}
		if t.kind == tkPc {
			hasPc = true
		}
	}
	if !hasMassVol && !hasPc {
		for i := range toks {
			if toks[i].kind == tkPackOrPc && !toks[i].used {
				toks[i].kind = tkPc
				hasPc = true
				break
			}
		}
	}

	if !hasMassVol && !hasPc {
		for i := range toks {
			t := &toks[i]
			if t.kind != tkBare || t.used {
				continue
			}
			if u, ok := reverseUnit(masked[:t.start]); ok {
				t.kind, t.factor, t.sub = u.kind, u.factor, u.sub
				hasMassVol = true
				note("reverse_unit")
				break
			}
		}
	}

	primary := func(t numTok) bool {
		if t.used {
			return false
		}
		if hasMassVol {
			return t.kind == tkMass || t.kind == tkVol
		}
		if hasPc {
			return t.kind == tkPc
		}
		return t.kind == tkWash
	}

	var prim []int
	for i, t := range toks {
		if primary(t) {
			prim = append(prim, i)
		}
		if t.used {
			continue
		}
		switch t.kind {
		case tkWash:
			if hasMassVol || hasPc {
				out.Washes = t.val
			}
		case tkPack, tkPackOrPc:
			if t.kind == tkPackOrPc && !hasMassVol && !hasPc {
				continue
			}
			before := strings.TrimRight(masked[:t.start], " ")
			if in.IsOwn && !t.inParens && (strings.HasSuffix(before, "-") || t.val >= 5) {
				note("carton_ignored")
				continue
			}
			if t.val > 6 {
				note("carton_ignored")
				continue
			}
			packCounts = append(packCounts, t)
		case tkCarton:
			note("carton_ignored")
		}
	}

	if len(prim) == 0 {
		for _, t := range toks {
			if t.kind == tkBare && !t.used && t.val >= 20 {
				out.BareNumber = t.val
				break
			}
		}
		if bonusPct > 0 && out.BareNumber > 0 {
			note("bonus_percent")
		}
		out.Notes = sortedNotes(notes)
		out.Kind = detectKind(text, nil, 1)
		return out
	}

	// Build parts and read the joiners between consecutive primary sizes.
	parts := []Part{}
	dual := false
	firstOfMany := false
	lastBase := 0.0
	for k, idx := range prim {
		t := toks[idx]
		u := baseUnit(t.kind)
		isBonus := t.bonus
		if k > 0 {
			prevT := toks[prim[k-1]]
			between := masked[prevT.uend:t.start]
			after := masked[t.uend:]
			if len(after) > 24 {
				after = after[:24]
			}
			joined := strings.ContainsAny(between, "+&")
			switch {
			case strings.Contains(between, "-") && !joined && baseUnit(prevT.kind) != u:
				dual = true
				out.AltQty, out.AltUnit = t.qty(), u
				continue
			case joined:
				if reBonusWord.MatchString(after) || reBonusWord.MatchString(between) {
					isBonus = true
				}
				if strings.TrimSpace(between) == "+" && baseUnit(prevT.kind) == u && t.qty() <= lastBase/2 {
					isBonus = true
				}
			case startsWithBonusWord(after) || reBonusWord.MatchString(between):
				isBonus = true
			case baseUnit(prevT.kind) == u && math.Abs(prevT.qty()-t.qty()) < 1e-9 && k == 1 && !containsDigit(between):
				note("repeated_size")
				continue
			default:
				firstOfMany = true
			}
		}
		if !isBonus {
			lastBase = t.qty()
		}
		parts = append(parts, Part{Qty: t.qty(), Unit: u, Bonus: isBonus})
	}
	if len(parts) >= 3 {
		rest := 0.0
		for _, p := range parts[1:] {
			rest += p.Qty
		}
		if math.Abs(rest-parts[0].Qty) < 1e-6 {
			parts = parts[:1]
			firstOfMany = false
			note("breakdown_ignored")
		}
	}
	if firstOfMany {
		review = true
		note("first_of_many")
	}

	nonBonus := 0
	perPack := 0.0
	units := map[Unit]float64{}
	for _, p := range parts {
		perPack += p.Qty
		units[p.Unit] += p.Qty
		if !p.Bonus {
			nonBonus++
		}
	}
	if units[UnitKg] > 0 && units[UnitL] > 0 {
		out.MixedKgL = true
	}
	unit := parts[0].Unit
	if out.MixedKgL && units[UnitL] > units[UnitKg] {
		unit = UnitL
	}
	if bonusPct > 0 && len(parts) == 1 {
		// «1لتر (709+ 40% زيادة)» explains the label instead of adding to it.
		explained := false
		for _, t := range toks {
			if t.kind != tkBare || t.used {
				continue
			}
			grown := t.val * (1 + bonusPct/100)
			if math.Abs(grown-perPack*1000)/(perPack*1000) < 0.03 || math.Abs(grown-perPack)/perPack < 0.03 {
				explained = true
			}
		}
		if explained {
			note("breakdown_ignored")
			bonusPct = 0
		} else {
			perPack *= 1 + bonusPct/100
		}
	}

	mult := 1
	if reTwoPacksWord.MatchString(masked) {
		packCounts = append(packCounts, numTok{val: 2, kind: tkPack})
	}
	if m := reDuoWord.FindStringSubmatch(masked); m != nil && len(packCounts) == 0 && bareMult == 0 {
		n := 2.0
		if m[1] == "ثلاثي" {
			n = 3
		}
		packCounts = append(packCounts, numTok{val: n, kind: tkPack})
		note("duo_word")
	}
	if nonBonus <= 1 {
		var counts []float64
		for _, c := range packCounts {
			if c.val > 1 || len(packCounts) > 1 {
				counts = append(counts, c.val)
			}
		}
		switch {
		case len(counts) == 1:
			mult = int(counts[0])
		case len(counts) > 1:
			sum := 0.0
			for _, c := range counts {
				sum += c
			}
			if sum <= 12 {
				mult = int(sum)
			} else {
				review = true
			}
		}
		if bareMult > 0 {
			if mult > 1 {
				review = true
			} else {
				mult = bareMult
			}
		}
		if mult == 1 && offerN > 1 {
			mult = offerN
			out.NeedsPriceCheck = true
			note("offer_formula_multiplier")
		}
	} else {
		for _, c := range packCounts {
			if c.val > 1 {
				review = true
				note("parts_and_count")
				break
			}
		}
	}
	if mult < 1 {
		mult = 1
	}
	if unknownPart {
		review = true
		note("part_without_size")
	}
	if dual {
		note("dual_label")
	}

	out.Parts = parts
	out.PerPack = round6(perPack)
	out.Multiplier = mult
	out.Qty = round6(perPack * float64(mult))
	out.Unit = unit
	out.Kind = detectKind(text, nil, nonBonus*mult)
	if out.Kind == KindSingle && (mult > 1 || nonBonus > 1) {
		out.Kind = KindMultipack
	}

	switch {
	case unit == UnitPc:
		out.Rule = "pieces"
	case unit == UnitWash:
		out.Rule = "washes"
	case dual:
		out.Rule = "dual_label"
	case nonBonus > 1:
		out.Rule = "multipack_parts"
	case mult > 1:
		out.Rule = "pack_multiplier"
	case len(parts) > 1 || bonusPct > 0:
		out.Rule = "base_plus_bonus"
	default:
		out.Rule = "single"
	}
	if notes["reverse_unit"] {
		out.Rule = "reverse_unit"
	}

	plausible := true
	if (unit == UnitKg || unit == UnitL) && (out.PerPack > 30 || out.PerPack < 0.01) {
		plausible = false
	}
	if unit == UnitPc && out.PerPack > 500 {
		plausible = false
	}
	for _, t := range toks {
		if t.kind == tkBare && !t.used && t.val >= 10 && !t.inParens {
			if out.Kind == KindBundle {
				break
			}
			if t.val >= 1000 || strings.HasSuffix(strings.TrimRight(masked[:t.start], " "), "-") && t.end-t.start >= 4 {
				note("code_ignored")
				continue
			}
			review = true
			note("leftover_number")
			break
		}
	}

	switch {
	case !plausible:
		out.Confidence = ConfReview
		note("implausible_size")
	case review:
		out.Confidence = ConfReview
	case out.Rule == "single" && !notes["unit_typo"] && !out.NeedsPriceCheck:
		out.Confidence = ConfHigh
	case out.Rule == "pieces" || out.Rule == "washes":
		if mult == 1 && len(parts) == 1 {
			out.Confidence = ConfHigh
		} else {
			out.Confidence = ConfMed
		}
	default:
		out.Confidence = ConfMed
	}
	out.Notes = sortedNotes(notes)
	return out
}

func startsWithBonusWord(s string) bool {
	loc := reBonusWord.FindStringIndex(s)
	return loc != nil && strings.TrimSpace(s[:loc[0]]) == ""
}

func baseUnit(k tokKind) Unit {
	switch k {
	case tkMass:
		return UnitKg
	case tkVol:
		return UnitL
	case tkWash:
		return UnitWash
	default:
		return UnitPc
	}
}

func round6(v float64) float64 { return math.Round(v*1e6) / 1e6 }

func sortedNotes(m map[string]bool) []string {
	if len(m) == 0 {
		return nil
	}
	out := make([]string, 0, len(m))
	for k := range m {
		out = append(out, k)
	}
	sort.Strings(out)
	return out
}

// Label renders a short Arabic size label such as «2 × 730 جم» or «500+200 مل».
func (p PackSize) Label() string {
	if p.Qty <= 0 {
		return ""
	}
	parts := make([]string, 0, len(p.Parts))
	for _, part := range p.Parts {
		parts = append(parts, qtyLabel(part.Qty, part.Unit))
	}
	if len(parts) == 0 {
		parts = append(parts, qtyLabel(p.PerPack, p.Unit))
	}
	s := strings.Join(parts, " + ")
	if p.Multiplier > 1 {
		if len(parts) > 1 {
			s = "(" + s + ")"
		}
		s = fmt.Sprintf("%d × %s", p.Multiplier, s)
	}
	return s
}

// QtyLabel renders a quantity in its natural sub-unit (جم / مل under 1).
func QtyLabel(q float64, u Unit) string { return qtyLabel(q, u) }

func qtyLabel(q float64, u Unit) string {
	switch u {
	case UnitKg:
		if q < 1 {
			return trimFloat(q*1000) + " جم"
		}
		return trimFloat(q) + " كجم"
	case UnitL:
		if q < 1 {
			return trimFloat(q*1000) + " مل"
		}
		return trimFloat(q) + " لتر"
	case UnitWash:
		return trimFloat(q) + " غسلة"
	default:
		return trimFloat(q) + " قطعة"
	}
}

func trimFloat(v float64) string {
	s := strconv.FormatFloat(math.Round(v*1000)/1000, 'f', -1, 64)
	return s
}
