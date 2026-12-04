package unitindex

import (
	"math"
	"testing"
)

type golden struct {
	name    string
	in      ParseInput
	qty     float64
	unit    Unit
	mult    int
	kind    PackKind
	conf    Confidence
	usable  bool
	bareNum float64
}

func own(name string) ParseInput      { return ParseInput{Name: name, IsOwn: true} }
func ownOffer(name string) ParseInput { return ParseInput{Name: name, IsOwn: true, IsOffer: true} }
func comp(name string) ParseInput     { return ParseInput{Name: name} }

// goldenCases covers the analyst prototype strings plus every failure the
// spec called out, each with the reading the compare page must use.
var goldenCases = []golden{
	// Prototype strings.
	{"kg single", comp("فيبا 4 كجم منظف"), 4, UnitKg, 1, KindSingle, ConfHigh, true, 0},
	{"base+bonus with carton *12", own("جلاسى 500 +100 مل تفاح اقتصادى *12"), 0.6, UnitL, 1, KindSingle, ConfMed, true, 0},
	{"2ق pack count", comp("كير اند مورصابون سائل للايدى عود 350 مل 2ق"), 0.7, UnitL, 2, KindMultipack, ConfMed, true, 0},
	{"*2ق pack count", comp("لودفيك مسحوق غسالات اطباق 1ك *2ق عرض"), 2, UnitKg, 2, KindMultipack, ConfMed, true, 0},
	{"cross bleach bundle", comp("كلوركس الوان 950 مل + كلوركس مبيض 950 مل"), 1.9, UnitL, 1, KindBundle, ConfMed, true, 0},
	{"washes", comp("كمفورت بيور 31 غسلة"), 31, UnitWash, 1, KindSingle, ConfHigh, true, 0},
	{"1+1 before size", comp("مكستول مطهر عام عرض 1+1 250 مل"), 0.5, UnitL, 2, KindMultipack, ConfMed, true, 0},
	{"glued م", comp("د.بيكمان منظف مطابخ وازالة شحوم500م"), 0.5, UnitL, 1, KindSingle, ConfHigh, true, 0},
	{"shrink same item with بلس +", own("عرض شرنك فيبا بلس + 3 كجم & فيبا 3 كجم - 3 مجموعه"), 6, UnitKg, 1, KindMultipack, ConfMed, true, 0},

	// Spec failure list.
	{"no unit own", own("فيبا 700 منظف متعدد الاغراض لافندر"), 0, "", 1, KindSingle, ConfNone, false, 700},
	{"no unit competitor", comp("بريكس منظف توليت 450 خوخ"), 0, "", 1, KindSingle, ConfNone, false, 450},
	{"no unit with discount", comp("جنرال مطهر ارضيات 730 خصم 4ج"), 0, "", 1, KindSingle, ConfNone, false, 730},
	{"no number", comp("سانت ايفز شاور جيل بخلاصة الفانيليا وحليب الشوفان"), 0, "", 1, KindSingle, ConfNone, false, 0},
	{"typo اتر", comp("اوكسى منعم ومعطر اقمشه نسيم الشرق 1 اتر"), 1, UnitL, 1, KindSingle, ConfMed, true, 0},
	{"typo مم", comp("كلوركس ابيض عادى 250مم"), 0.25, UnitL, 1, KindSingle, ConfMed, true, 0},
	{"unit before number", comp("ديتول مطهر مل 260"), 0.26, UnitL, 1, KindSingle, ConfMed, true, 0},
	{"latin glued to مل", comp("شاور 500ملrose oud"), 0.5, UnitL, 1, KindSingle, ConfHigh, true, 0},
	{"cross brand shrink", own("عرض شرنك فيبا 4 كجم & ماكسيل ماجيك 1 لتر ارضيات - 3 مجموعة"), 5, UnitKg, 1, KindBundle, ConfMed, true, 0},
	{"bag bundle", own("عرض شنطة كلوريل ( عبوة 1050 جم مبيض & عبوة  1 ك 2*1 & عبوة 1ك 4*1 & عبوة  الوان 1 ك )  3 مجموعة"), 4.05, UnitKg, 1, KindBundle, ConfMed, true, 0},
	{"own offer N*1 = packs", ownOffer("عرض فيبا 730 جم 3*1 روائح عادية - 4 مجموعة"), 2.19, UnitKg, 3, KindMultipack, ConfMed, true, 0},
	{"competitor 3*1 = 3-in-1", comp("اديداس شاور جل 400 مل 3*1 Pure Game"), 0.4, UnitL, 1, KindSingle, ConfHigh, true, 0},
	{"percent bonus explains label", comp("فايتر فلاش مسلك بالوعات 1لتر (709+ 40% زيادة)"), 1, UnitL, 1, KindSingle, ConfHigh, true, 0},

	// Own official-name patterns.
	{"own 4*1 formula", own("كلوريل ليمون (4×1) 2 كجم"), 2, UnitKg, 1, KindSingle, ConfHigh, true, 0},
	{"own parens count", ownOffer("عرض شرنك ديفاتول 125 مل مطهر عام مركز ( 2 عبوة ) - 12 مجموعة"), 0.25, UnitL, 2, KindMultipack, ConfMed, true, 0},
	{"own - N عبوة carton", own("فيبا 500 جم منظف متعدد الاغراض تفاح - 12 عبوة"), 0.5, UnitKg, 1, KindSingle, ConfHigh, true, 0},
	{"own gift same unit", ownOffer("عرض وزن زيادة فيبا 4 كجم ليمون عرض 600 جم هدية"), 4.6, UnitKg, 1, KindSingle, ConfMed, true, 0},
	{"unitless gift after kg", own("فلفيتا جيل اوتوماتيك بقوة الاوكسجين 1كجم +500 هدية"), 1.5, UnitKg, 1, KindSingle, ConfMed, true, 0},
	{"discount is not bonus", ownOffer("عرض سعر جلاسى 500+100 مل اكوامارين اقتصادى *12 خصم 30%"), 0.6, UnitL, 1, KindSingle, ConfMed, true, 0},
	{"dish vs salt bundle", own("فيبا دش لغسالات الاطباق 1ك+ ملح 1ك هدية"), 2, UnitKg, 1, KindBundle, ConfMed, true, 0},
	{"oven vs grease bundle", own("ماكسيل 500 مل افران رشاش+منظف اتساخات 700مل رشاش"), 1.2, UnitL, 1, KindBundle, ConfMed, true, 0},
	{"spray + refill same item", own("جلاسى رشاش 500ملل+غيار 500ملل"), 1, UnitL, 1, KindMultipack, ConfMed, true, 0},
	{"two sizes, no joiner", own("كلوريل1050جم مببض(3عبوه1050جم مبيض&عبوه2*1)"), 2.1, UnitKg, 1, KindMultipack, ConfReview, false, 0},
	{"refill of unknown size", own("ماكسيل ماجيك رشاش  700مل+2غيار"), 0.7, UnitL, 1, KindSingle, ConfReview, false, 0},
	{"brand-only bundle", own("عرض الصيف (فيبا + فلفيتا جل يدوي + ماكسيل ارضيات)"), 0, "", 1, KindBundle, ConfNone, false, 0},

	// Competitor patterns from the archive.
	{"a*b pieces", comp("لودفيك اقراص غساله اطباق نعناع 30*2 قرص عرض"), 60, UnitPc, 2, KindMultipack, ConfMed, true, 0},
	{"pieces bonus", comp("لودفيك اقراص غساله اطباق ليمون 30+14 قرص عرض"), 44, UnitPc, 1, KindSingle, ConfMed, true, 0},
	{"pieces breakdown", comp("فينيش كوانتم 45 قرص (35 قرص + 10 مجاناً)"), 45, UnitPc, 1, KindSingle, ConfHigh, true, 0},
	{"wash + litre dual", comp("اريال باور جيل مركز بلاك 34غسله-1.7لتر"), 1.7, UnitL, 1, KindSingle, ConfHigh, true, 0},
	{"comma decimal litre", comp("اريال باور جيل مركز فريش پينك 19غسله- 1,045لتر"), 1.045, UnitL, 1, KindSingle, ConfHigh, true, 0},
	{"غ as washes", comp("برسيل جيل مركز ملابس الوان 648 مل 24 غ"), 0.648, UnitL, 1, KindSingle, ConfHigh, true, 0},
	{"2+1 free packs", comp("فينيش مسحوق غسالات اطباق عادى 1ك 2+1 هدية"), 3, UnitKg, 3, KindMultipack, ConfMed, true, 0},
	{"glued خ discount", comp("فينش اقراص غسالات 30قرص2ق خ20%على ق الثانيه"), 60, UnitPc, 2, KindMultipack, ConfMed, true, 0},
	{"خوخ is not a discount", comp("ليزا شاور جيل خوخ 500مل"), 0.5, UnitL, 1, KindSingle, ConfHigh, true, 0},
	{"money saving note", comp("كمفورت 3 لتر ازرق وفر20ج"), 3, UnitL, 1, KindSingle, ConfHigh, true, 0},
	{"7*1 formula", comp("فلاش منظف متعدد الاغراض 7*1 - 1لتر ليمون"), 1, UnitL, 1, KindSingle, ConfHigh, true, 0},
	{"12X carton", comp("لوكس شاور غاردينيا 250مل12X خصم سعر"), 0.25, UnitL, 1, KindSingle, ConfHigh, true, 0},
	{"product code ignored", comp("د.بيكمان منظف سجاد 650جم-42283"), 0.65, UnitKg, 1, KindSingle, ConfHigh, true, 0},
	{"implausible size", comp("ديتول منظف ارضيات ماك اكوا 1.3مل خ 15%"), 0.0013, UnitL, 1, KindSingle, ConfReview, false, 0},
	{"shower + cream bundle", comp("دوف شاور مرطب التغذيه بعمق500مل + دوف كريم 75 ملى"), 0.575, UnitL, 1, KindBundle, ConfMed, true, 0},
	{"parts plus count ambiguous", comp("بريل سائل اطباق 600 جم 2ق + بريل 465 جم"), 1.065, UnitKg, 1, KindMultipack, ConfReview, false, 0},
	{"arabic-indic digits", comp("فيبا ٣ كجم ليمون"), 3, UnitKg, 1, KindSingle, ConfHigh, true, 0},
	{"عبوتين", comp("ديتول 500 مل عبوتين"), 1, UnitL, 2, KindMultipack, ConfMed, true, 0},

	// Verification fixes (October 2026 serving view).
	{"ثنائى is a 2-pack", comp("ديتول مطهر عام 950 مل ثنائى"), 1.9, UnitL, 2, KindMultipack, ConfMed, true, 0},
	{"ثنائي after size", own("ديتول مطهر عام ثنائي 950 مل"), 1.9, UnitL, 2, KindMultipack, ConfMed, true, 0},
	{"ثلاثي is a 3-pack", comp("ديتول مطهر عام 950 مل ثلاثي"), 2.85, UnitL, 3, KindMultipack, ConfMed, true, 0},
	{"ثنائي not doubled by explicit count", comp("ديتول 500 مل ثنائي 2ق"), 1, UnitL, 2, KindMultipack, ConfMed, true, 0},
	{"pump+refill without size stays unread", own("ديفا هند سوب (1 مضخة +1 غيار)"), 0, "", 1, KindSingle, ConfNone, false, 0},
	{"pump+refill with size in the name", own("ديفا هند سوب 500 مل (1 مضخة +1 غيار)"), 0.5, UnitL, 1, KindSingle, ConfHigh, true, 0},
	{"pump+refill before the size", own("ديفا هند سوب (1 مضخه + 1 غيار) 400 مل"), 0.4, UnitL, 1, KindSingle, ConfHigh, true, 0},
}

func TestParseGolden(t *testing.T) {
	for _, tc := range goldenCases {
		t.Run(tc.name, func(t *testing.T) {
			got := Parse(tc.in)
			if math.Abs(got.Qty-tc.qty) > 1e-6 {
				t.Errorf("%q qty = %v, want %v (%+v)", tc.in.Name, got.Qty, tc.qty, got)
			}
			if tc.qty > 0 && got.Unit != tc.unit {
				t.Errorf("%q unit = %q, want %q", tc.in.Name, got.Unit, tc.unit)
			}
			if got.Multiplier != tc.mult {
				t.Errorf("%q multiplier = %d, want %d", tc.in.Name, got.Multiplier, tc.mult)
			}
			if got.Kind != tc.kind {
				t.Errorf("%q kind = %q, want %q", tc.in.Name, got.Kind, tc.kind)
			}
			if got.Confidence != tc.conf {
				t.Errorf("%q confidence = %q, want %q (notes %v)", tc.in.Name, got.Confidence, tc.conf, got.Notes)
			}
			if got.Confidence.Usable() != tc.usable {
				t.Errorf("%q usable = %v, want %v", tc.in.Name, got.Confidence.Usable(), tc.usable)
			}
			if got.BareNumber != tc.bareNum {
				t.Errorf("%q bare number = %v, want %v", tc.in.Name, got.BareNumber, tc.bareNum)
			}
		})
	}
}

func TestParseOwnOfferFormulaNeedsPriceCheck(t *testing.T) {
	got := Parse(ownOffer("عرض فيبا 730 جم 3*1 روائح عادية - 4 مجموعة"))
	if !got.NeedsPriceCheck {
		t.Fatalf("own offer N*1 multiplier must be verified against the single-pack price: %+v", got)
	}
	plain := Parse(own("كلوريل لافندر 2 كجم 2*1"))
	if plain.Multiplier != 1 || plain.NeedsPriceCheck {
		t.Fatalf("non-offer 2*1 is a formula marker: %+v", plain)
	}
}

func TestParseDualLabelKeepsAlternative(t *testing.T) {
	got := Parse(own("كلوريل كلور 500جم -430مل"))
	if got.Qty != 0.5 || got.Unit != UnitKg || got.AltQty != 0.43 || got.AltUnit != UnitL {
		t.Fatalf("dual label = %+v", got)
	}
}

func TestLabel(t *testing.T) {
	cases := map[string]string{
		"فيبا 4 كجم منظف":                      "4 كجم",
		"جلاسى 500 +100 مل تفاح اقتصادى":       "500 مل + 100 مل",
		"فيبا 730جم*2ق خصم سعر":                "2 × 730 جم",
		"كمفورت بيور 31 غسلة":                  "31 غسلة",
		"عرض شرنك فيبا 4 كجم & فيبا 2 كجم":     "4 كجم + 2 كجم",
		"ماكسيل اقراص غسالات 30ق":              "30 قطعة",
		"فلفيتا منعم ملابس 1.5 لتر رائحة تدوم": "1.5 لتر",
	}
	for name, want := range cases {
		if got := Parse(comp(name)).Label(); got != want {
			t.Errorf("Label(%q) = %q, want %q", name, got, want)
		}
	}
}

func TestNormalize(t *testing.T) {
	if got := Normalize("  فيبا   ٤ كجم  أوكسى ـ ليمونة "); got != "فيبا 4 كجم اوكسي ليمونه" {
		t.Fatalf("Normalize = %q", got)
	}
}

func TestBrandAndForm(t *testing.T) {
	brands := map[string]string{
		"ديفاتول 125 مل مطهر عام":                 "ديفاتول",
		"ديفا هاند ووش 500 مل":                    "ديفا",
		"كير اند مورصابون سائل للايدى عود 350 مل": "كير اند مور",
		"عرض شرنك فيبا 4 كجم & فيبا 2 كجم":        "فيبا",
		"فلفيتاجل1لترللغسالات العادية":            "فلفيتا",
		"هارپيك تواليت 700مل":                     "هاربيك",
		"عرض منظف تواليت 500مل (1+1)":             "",
	}
	for name, want := range brands {
		if got := Brand(name); got != want {
			t.Errorf("Brand(%q) = %q, want %q", name, got, want)
		}
	}
	forms := []struct {
		name, category string
		want           Form
	}{
		{"فيبا 4 كجم", "صابون سائل اطباق", FormLiquid},
		{"فلفيتا جيل اوتوماتيك 1كجم", "مساحيق جيل اتوماتيك", FormGel},
		{"اريال 2.5 كجم", "مساحيق جيل اتوماتيك", FormGel},
		{"فلفيتا مسحوق مزيل بقع 500 جم", "مزيلات بقع ملابس", FormPowder},
		{"فيبا مسحوق غسالات اطباق ديش عادى 1كجم", "مسحوق غسالات اطباق", FormPowder},
		{"ماكسيل ماجيك ماكس وان جل لغسالات الاطباق 1كجم", "مسحوق غسالات اطباق", FormGel},
		{"فيبا تاب 15قرص ماكس", "اقراص غسالات اطباق", FormTablet},
	}
	for _, f := range forms {
		if got := InferForm(f.name, f.category); got != f.want {
			t.Errorf("InferForm(%q, %q) = %q, want %q", f.name, f.category, got, f.want)
		}
	}
}
