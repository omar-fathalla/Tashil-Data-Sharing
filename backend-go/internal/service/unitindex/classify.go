package unitindex

import (
	"sort"
	"strings"
)

// Form is the physical form of a product. Only liquids and gels convert
// 1 kg = 1 L; powders stay in kg and pieces / washes are separate units.
type Form string

const (
	FormLiquid Form = "liquid"
	FormGel    Form = "gel"
	FormPowder Form = "powder"
	FormTablet Form = "tablet"
)

// KgEqualsL reports whether this form may compare kg against L.
func (f Form) KgEqualsL() bool { return f == FormLiquid || f == FormGel }

type brandAlias struct {
	alias, brand string
}

// brandAliases maps normalized name prefixes to a display brand. Longer
// aliases win so «ديفاتول» is not read as «ديفا».
var brandAliases = func() []brandAlias {
	raw := map[string]string{
		"فيبا": "فيبا", "فلفيتا": "فلفيتا", "فلفتا": "فلفيتا", "ماكسيل": "ماكسيل", "ماكسل": "ماكسيل",
		"كلوريل": "كلوريل", "كوريل": "كلوريل", "جلاسي": "جلاسي", "ديفاتول": "ديفاتول", "ديفاسول": "ديفاسول",
		"ديفا": "ديفا", "سبيد": "سبيد", "فما": "فيما", "فيما": "فيما",
		"ديتول": "ديتول", "فريدا": "فريدا", "كلوركس": "كلوركس", "لوكس": "لوكس", "كامينا": "كامينا",
		"اوكسي": "اوكسي", "اديداس": "اديداس", "موشن": "موشن", "موود": "موود", "مود": "موود", "لودفيك": "لودفيك",
		"د.بيكمان": "د.بيكمان", "بيكمان": "د.بيكمان", "هاربيك": "هاربيك", "بالموليف": "بالموليف", "جليد": "جليد",
		"فلوري": "فلوري", "برسيل": "برسيل", "فلاش": "فلاش", "كمفورت": "كمفورت", "كومفورت": "كمفورت",
		"فينيش": "فينيش", "فينش": "فينيش", "بريكس": "بريكس", "بركس": "بريكس", "استونش": "استونش",
		"ايفا": "ايفا", "دوف": "دوف", "جنرال": "جنرال", "لونا": "لونا", "اريال": "اريال", "لوريال": "لوريال",
		"ريفولي": "ريفولي", "سكاي": "سكاي", "دووش": "دووش", "دوش": "دووش", "فانيش": "فانيش", "بريل": "بريل",
		"تايد": "تايد", "فيري": "فيري", "داوني": "داوني", "لينور": "لينور", "جونسون": "جونسون", "نيفيا": "نيفيا",
		"اكتافيتا": "اكتافيتا", "روزجاردن": "روز جاردن", "انشانتر": "انشانتر", "يارا": "يارا", "ايزي": "ايزي",
		"ريبوك": "ريبوك", "ليزا": "ليزا", "عربيات": "عربيات", "سيف": "سيف", "فاي": "فاي", "فايتر": "فايتر",
		"باهي": "باهي", "فاست": "فاست", "افوفا": "افوفا", "جليسوليد": "جليسوليد", "شوارز": "شوارزكوف",
		"شوارتس": "شوارزكوف", "شوراتز": "شوارزكوف", "بروكسي": "بروكسي", "جوجو": "جوجو", "كامي": "كامي",
		"سيتريس": "سيتريس", "سيترس": "سيتريس", "بليدج": "بليدج", "شاينكس": "شاينكس", "مكستول": "مكستول",
		"ويندكس": "ويندكس", "فيبريز": "فيبريز", "رادوكس": "رادوكس", "اسبيروكس": "اسبيروكس", "ميرور": "ميرور",
		"كلورش": "كلورش", "كلارو": "كلارو", "سولينا": "سولينا", "ماتركس": "ماتريكس", "ماتريكس": "ماتريكس",
		"وفير": "وفير", "فيتاريتش": "فيتاريتش", "موبيليكس": "موبيليكس", "ديفيرسي": "ديفيرسي",
	}
	out := make([]brandAlias, 0, len(raw))
	for a, b := range raw {
		out = append(out, brandAlias{Normalize(a), b})
	}
	sort.Slice(out, func(i, j int) bool {
		if len(out[i].alias) != len(out[j].alias) {
			return len(out[i].alias) > len(out[j].alias)
		}
		return out[i].alias < out[j].alias
	})
	return out
}()

var multiWordBrands = map[string]string{
	"كير اند مور": "كير اند مور", "اولد سبايس": "اولد سبايس", "سانت ايفز": "سانت ايفز",
	"روز جاردن": "روز جاردن", "د. بيكمان": "د.بيكمان", "د.كلين": "د.كلين", "مستر مسل": "مستر مسل",
}

var brandSkipWords = map[string]bool{
	"عرض": true, "شرنك": true, "سعر": true, "شنطه": true, "منظف": true, "مزيل": true, "سائل": true,
	"صابون": true, "مسحوق": true, "جل": true, "جيل": true, "معطر": true, "مطهر": true, "ملمع": true,
	"منعم": true, "اقراص": true, "زيت": true, "ملح": true, "وزن": true, "زياده": true, "خاص": true,
	"العرض": true, "هديه": true, "جديد": true,
}

func brandsInSegment(seg string) map[string]bool {
	out := map[string]bool{}
	for _, tok := range strings.Fields(seg) {
		for _, a := range brandAliases {
			if strings.HasPrefix(tok, a.alias) {
				if len([]rune(a.alias)) <= 3 && tok != a.alias {
					continue
				}
				out[a.brand] = true
				break
			}
		}
	}
	return out
}

// Brand infers a display brand from a SKU name.
func Brand(name string) string {
	n := Normalize(name)
	for mw, b := range multiWordBrands {
		if strings.Contains(n, Normalize(mw)) {
			return b
		}
	}
	fields := strings.Fields(strings.NewReplacer("(", " ", ")", " ", "+", " ", "&", " ", "*", " ").Replace(n))
	for i, tok := range fields {
		if i > 3 {
			break
		}
		for _, a := range brandAliases {
			if strings.HasPrefix(tok, a.alias) && (len([]rune(a.alias)) > 3 || tok == a.alias) {
				return a.brand
			}
		}
	}
	for _, tok := range fields {
		if _, isType := typeKeywords[tok]; isType || brandSkipWords[tok] || len([]rune(tok)) < 2 {
			continue
		}
		if strings.IndexFunc(tok, func(r rune) bool { return r >= '0' && r <= '9' }) >= 0 {
			continue
		}
		return tok
	}
	return ""
}

var typeKeywords = map[string]string{
	"اطباق": "dish", "صحون": "dish", "دش": "dish", "ديش": "dish", "اواني": "dish",
	"ملح": "salt", "رينس": "rinse", "رينز": "rinse", "لمعان": "rinse", "شطف": "rinse",
	"منعم": "softener", "بقع": "stain", "شامبو": "shampoo", "غسول": "bodywash", "استحمام": "bodywash",
	"شاور": "bodywash", "شاورجل": "bodywash", "مبيض": "bleach", "كلور": "bleach",
	"تواليت": "toilet", "توليت": "toilet", "تويليت": "toilet", "ارضيات": "floor", "فلور": "floor",
	"افران": "oven", "فرن": "oven", "مطابخ": "kitchen", "مطبخ": "kitchen", "دهون": "kitchen",
	"شحوم": "kitchen", "اتساخات": "kitchen", "زجاج": "glass", "متعدد": "multi", "ثلاجات": "fridge",
	"ثلاجه": "fridge", "حمامات": "bath", "حمام": "bath", "سيراميك": "bath", "استانلس": "steel",
	"ستانلس": "steel", "ايدي": "hand", "هاند": "hand", "جلد": "leather", "سجاد": "carpet",
	"مسلك": "drain", "بالوعات": "drain", "اخشاب": "wood", "خشب": "wood", "باركيه": "wood",
	"مطهر": "disinfectant", "شاورجيل": "bodywash", "كريم": "cream", "زيت": "rinse", "جل": "gel",
	"جيل": "gel", "كريستال": "glass",
}

func typesInSegment(seg string) map[string]bool {
	out := map[string]bool{}
	for _, tok := range tokens(seg) {
		if g, ok := typeKeywords[tok]; ok {
			out[g] = true
		}
	}
	return out
}

func hasToken(seg, word string) bool {
	for _, tok := range tokens(seg) {
		if tok == word {
			return true
		}
	}
	return false
}

func disjoint(a, b map[string]bool) bool {
	if len(a) == 0 || len(b) == 0 {
		return false
	}
	for k := range a {
		if b[k] {
			return false
		}
	}
	return true
}

func containsDigit(s string) bool {
	return strings.IndexFunc(s, func(r rune) bool { return r >= '0' && r <= '9' }) >= 0
}

// segments splits a normalized name on «+» / «&» and folds sizeless pieces
// (e.g. «فيبا بلس +») into the neighbouring sized segment.
func segments(text string) []string {
	raw := strings.FieldsFunc(text, func(r rune) bool { return r == '+' || r == '&' })
	sized := 0
	for _, s := range raw {
		if containsDigit(s) {
			sized++
		}
	}
	if sized == 0 {
		out := raw[:0:0]
		for _, s := range raw {
			if strings.TrimSpace(strings.Trim(s, "() ")) != "" {
				out = append(out, s)
			}
		}
		return out
	}
	var out []string
	pending := ""
	for _, s := range raw {
		if !containsDigit(s) {
			pending += " " + s
			continue
		}
		out = append(out, pending+" "+s)
		pending = ""
	}
	if pending != "" && len(out) > 0 {
		out[len(out)-1] += " " + pending
	}
	return out
}

// detectKind flags cross-item bundles: parts with different brands or
// different product types (مبيض vs ألوان, دش vs ملح, أفران vs دهون).
func detectKind(text string, _ []Part, _ int) PackKind {
	segs := segments(text)
	if len(segs) < 2 {
		return KindSingle
	}
	if hasToken(text, "شنطه") {
		return KindBundle
	}
	brands := make([]map[string]bool, len(segs))
	types := make([]map[string]bool, len(segs))
	colour := make([]bool, len(segs))
	anyColour := false
	for i, s := range segs {
		brands[i] = brandsInSegment(s)
		types[i] = typesInSegment(s)
		colour[i] = hasToken(s, "الوان") || hasToken(s, "ملونه")
		anyColour = anyColour || colour[i]
	}
	bleachContext := strings.Contains(text, "كلور") || strings.Contains(text, "مبيض")
	for i := 0; i < len(segs); i++ {
		for j := i + 1; j < len(segs); j++ {
			if disjoint(brands[i], brands[j]) || disjoint(types[i], types[j]) {
				return KindBundle
			}
			if anyColour && bleachContext && colour[i] != colour[j] {
				return KindBundle
			}
		}
	}
	return KindSingle
}

// InferForm picks the product form from the SKU name, falling back to the
// category default (مساحيق / ملح → powder, أقراص → tablet, everything else liquid).
func InferForm(name, category string) Form {
	toks := tokens(Normalize(name))
	has := func(words ...string) bool {
		for _, t := range toks {
			for _, w := range words {
				if t == w {
					return true
				}
			}
		}
		return false
	}
	switch {
	case has("مسحوق", "بودر", "بودره", "حبيبات", "powder"):
		return FormPowder
	case has("اقراص", "قرص", "تاب", "كبسولات", "كبسوله", "tabs"):
		return FormTablet
	case has("جل", "جيل", "gel", "شاورجل", "شاورجيل"):
		return FormGel
	case has("سائل", "رشاش", "بخاخ", "سبراي", "اسبراي", "liquid"):
		return FormLiquid
	}
	c := Normalize(category)
	switch {
	case strings.Contains(c, "جيل") || strings.Contains(c, "جل "):
		return FormGel
	case strings.Contains(c, "اقراص"):
		return FormTablet
	case strings.Contains(c, "مسحوق") || strings.Contains(c, "مساحيق") || strings.Contains(c, "ملح"):
		return FormPowder
	}
	return FormLiquid
}
