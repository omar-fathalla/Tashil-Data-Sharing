# Phase 3: الصفحات واحدة واحدة

حالة التنفيذ لكل PR في Phase 3 من [`adoption-plan.md`](adoption-plan.md). كل صفحة PR لوحدها، ولقطات قبل/بعد في وصف الـ PR. صفحة OOS (`/adeco/oos`) خارج النطاق.

| الترتيب | الصفحة | الحالة |
| --- | --- | --- |
| 1 | Returns (pilot) | PR 3-returns |
| 2 | Errors + Product Match + Pending Customers + Sell-In Assist | PR 3-errors-group |
| 3 | Store Matrix | PR 3-store-matrix |
| 4 | Dashboard (executive) | PR 3-dashboard |
| 5 | Pricing | PR 3-pricing |
| 6 | Sell-Out، Sell-In، Targets | PR 3-sell-out-in |
| 7 | Product Master | PR 3-product-master |
| 8 | CPFR | PR 3-cpfr |
| 9 | Trade Marketing، Compare | PR 3-tm-compare |
| 10 | Upload | PR 3-upload |
| 11 | Auth، Super Admin، User profile dialog | PR 3-auth-admin |
| 12 | Navigation (sidebar, rail, profile card, 404) | PR 3-remaining |
| 13 | Arabic Q&A | مؤجل: قرار منتج (توصيل أو حذف) |

## Returns (pilot)

- `SegmentedButton<bool>` (قيمة/نسبة) بقى `TashilConnectedButtonGroup` بشكل `pill` (قرار F1). أزرار الهيدر في `Wrap` بدل `Row` عشان تنزل سطر تاني بدل ما تعمل overflow على العروض الضيقة.
- `Card.outlined` + `Padding` (4 مواضع) بقى `TashilCard.outlined(padding: ...)`، وحالة التحميل بقت `TashilLoadingState`.
- المسافات: `M3Spacing.pMd/pSm/sm` وأرقام `4/12/16/24/48` الحرفية بقت `TashilSpacing` (xs 4، md 12، lg 16، xl 24، xxl 32). `6dp` بقت `sm` (8) و`48dp` بقت `xxl` (32) لأن القيمتين برا شبكة 4dp / مقياس الدليل.
- الأوزان: `w800/w900` بقت `w700` و`w600` بقت `w500` (الحد الأقصى `w700`). ده تغيير مرئي بسيط في عناوين الكروت والجداول (أخف شوية).
- ما اتغيرش: ألوان الـ heatmap (`M3StatusColors`)، `M3Dropdown`، `M3Button` (بتفوّض للثيم)، `CurrencyFormatter`.

### الاختبارات
`returns_m3_test` بيدوّر على `TashilConnectedButtonGroup<bool>` بدل `SegmentedButton<bool>`. باقي اختبارات الـ fit (1024 و1280 بالـ sidebar) عدّت من غير تعديل.

### مؤجل
- تقليص allowlist `m3_conventions_test` للصفحة (القواعد الجديدة لسه ما اتفعّلتش).
- `ReturnsTopProductsTable` بيتحول لـ `TashilDataTable` مع باقي الجداول.

## Errors + Product Match + Pending Customers + Sell-In Assist

- أدوات جديدة في `tokens.dart`: `TashilInsets` و`TashilGap` (const) بنفس قيم `M3Spacing` القديمة، عشان الـ codemod يبدّل من غير ما يتغير اللي على الشاشة. `TashilGap.hSm/hLg/hXl` هم `hGapXS/SM/MD` القديمة (8/16/24).
- `scripts/tashil_spacing_codemod.py`: بيبدّل `M3Spacing.*` لـ `TashilSpacing/TashilInsets/TashilGap`، وبـ `--weights` بينزّل `w800/w900` لـ `w700` و`w600` لـ `w500`. بيتشغّل على ملفات الصفحة بس (من غير `dart format` على الملف كله).
- فلتر الحالة في Product Match وPending Customers وSell-In Assist: `SegmentedButton<String>` بقى `TashilConnectedButtonGroup<String>` بشكل `pill` (قرار F1). الـ keys (`product_match_status_filter` ... إلخ) زي ما هي.
- صفحة Errors: المسافات والأوزان بس، من غير تغيير مرئي (لقطة قبل/بعد متطابقة بكسل ببكسل).

### مؤجل
- `Card.outlined` + `Padding` في الصفحات دي لسه، وكذلك حقول البحث (`TextField` → `TashilSearchField`) وجدول Errors → `TashilDataTable`.

## Store Matrix

الصفحة اتبنت من جديد بمكونات الـ playground بس (`main_playground.dart` + `features/playground/tabs`). أي حاجة مش في الـ playground اتشالت.

- **الهيدر**: `Text` بـ `headlineSmall` + وصف `bodyMedium` (زي الـ playground، مفيش مكون هيدر). الأزرار `TashilButtonGroup`: تحديث، تصدير إكسل (`ExcelExportService` + `ExportColumns.storeMatrix`)، مسح الفلاتر.
- **الفلاتر** في `TashilCard`: السنة والفئة `TashilConnectedButtonGroup` (pill)، الشهر والسلسلة والمنطقة `TashilFilterChipGroup` (اختيار واحد)، والبحث `TashilSearchField`. السنين والشهور والسلاسل جاية من الباك إند (اللي فيها بيانات بس)، والسنة الافتراضية آخر سنة فيها بيانات (`year=latest`). مدير حساب السلسلة مش بيشوف فلتر السلسلة، ومشرف المنطقة مش بيشوف فلتر المنطقة.
- **البحث** بيوحّد الكتابة (أ/إ/آ→ا، ة→ه، ى→ي، من غير تطويل ولا تشكيل) وبيدوّر في الاسم والسلسلة والمنطقة والفئة بالعربي بس. الأقواس اللاتيني في أسماء السلاسل اتشالت من العرض ومن البحث. كروت الفئات مش بتتغير مع البحث.
- **كروت الفئات**: 3 × `TashilCard` + `TashilStatusTag` + `TashilMoneyText` (بدل `M3SummaryKpiCard`)، والأرقام من ملخص `tiers` في رد الباك إند (قبل فلتر الفئة).
- **الجدول**: `TashilDataTable` + `TashilTableCells`، صفوف 48dp، كل الأعمدة قابلة للترتيب، والأعمدة الرقمية `numeric`. الفئة `TashilStatusTag` (أ success، ب info، ج neutral) والمبالغ `TashilTableCells.money`. الضغط على اسم الفرع بيفتح `showTashilSideSheet` بتفاصيله (متوسط المبيعات الشهري، الشهور والأيام المحسوبة).
- **الحالات**: التحميل `TashilDataTable(isLoading)` (من غير صفوف قديمة ولا عدد قديم)، الخطأ `TashilErrorState` مع إعادة المحاولة، والفراغ `TashilEmptyState` بزر مسح الفلاتر. كل طلب ليه رقم تسلسل، فالرد القديم مايكتبش فوق الجديد.
- **غير موزع على فرع**: مش فرع، فمش بيدخل في الترتيب ولا الفئات ولا العدد. إجماليه بيظهر في `TashilBanner`.
- **اتشال**: `M3PageHeader`، `M3SectionTitle`، `M3ChipSurface`، `M3Button`، `M3ContentBoundary`، `M3FadeThroughSwitcher`، `M3SummaryKpiCard`، `M3Dropdown`، الـ `Card`/`DataTable`/`CircularProgressIndicator` الخام، `withOpacity`، أحجام الخط الحرفية و`w800`، قائمة الكروت المضغوطة، الميداليات، نقط ألوان السلاسل، شريط الفئة، وشارة «ترتيب».
- الملف خرج من allowlist الـ `fontSize` في `m3_conventions_test`، واتضافت قاعدة للصفحة بتمنع المكونات القديمة والقيم الحرفية.

### قاعدة الفئة (الباك إند)

- الفئة حسب **متوسط المبيعات الشهري** للفرع في الفترة: إجمالي مبيعات أصناف الشركة ÷ عدد الشهور (YYYY-MM) اللي فيها بيانات للفرع. فئة أ من 600 ألف ج.م في الشهر، فئة ب من 300 ألف، وفئة ج أقل من كده.
- فلتر العلامة التجارية والسلسلة مش بيغيّر فئة الفرع (المقام بتاع كل فرع لوحده).
- متوسط البيع اليومي = الوحدات ÷ أيام الشهور اللي فيها بيانات (أيام التقويم الحقيقية، فبراير 28 أو 29)، ولو في فلتر تاريخ بيتقص على أوله وآخره.
- الترتيب 1، 2، 3… جوه الفلتر الحالي: المبيعات تنازلي، بعدين الوحدات، بعدين كود الفرع.
- الرد: `{stores, unallocated, period, total, chains, tiers, tier_rule}`. الـ client لسه بيقبل القائمة القديمة.

## Dashboard (executive)

- `executive_screen.dart`: فلتر الفترة (شهري/ربع سنوي/سنوي) وفلتر الربع بقوا `TashilConnectedButtonGroup` بشكل `pill` بدل `SegmentedButton` (نفس الـ keys). قاعدة "كل segment ≥ 112dp ومتساوي" القديمة اتشالت لأن الـ segments بقت بعرض المحتوى (حد أدنى 64dp)؛ اختبارات `executive_m3_compliance_test` و`executive_header_real_font_test` اتحدّثت لده. `M3SegmentLabel` لسه موجود في `core/widgets` لحد ما نشيله مع الباقي.
- `Card.outlined(child: Padding(...))` (7 مواضع في chain_share_pie وmarket_share_section وpareto وsellout_trend) بقى `TashilCard.outlined(padding: ...)` عن طريق `scripts/tashil_card_codemod.py`. تغيير مرئي بسيط: `TashilCard` بتقص المحتوى (`clip: antiAlias`).
- مسافات وأوزان زي باقي الصفحات. `test/snapshots/executive*.txt` اتسجّلت من جديد (فرق الأوزان `w600→w500` بس).

### مؤجل
- `FilterChip` في `pareto_category_section` → `TashilFilterChipGroup`.
- الكروت اللي ليها شكل خاص (`Card.filled`، `Card.outlined` بأرقام مختلفة) في `market_share_section` وsellout_trend (حالة الفراغ) وmonthly_summary_card.

## Pricing

- `pricing_compliance_screen.dart`: مسافات (`M3Spacing.*` → `TashilSpacing/TashilInsets/TashilGap`) وأوزان (`w800/w900` → `w700`، `w600` → `w500`) بس. فلتر العروض وعدد الصفوف بالصفحة كانوا بيفوّضوا لـ `TashilConnectedButtonGroup` من Phase 1.
- التغيير المرئي: أوزان الخط في الكروت والجدول أخف شوية، الباقي زي ما هو.

### مؤجل
- شبكة التصنيف (`FilterChip` متعدد الأسطر داخل `LayoutBuilder`) محتاجة نسخة Tashil تدعم label من 3 أسطر قبل ما تتبدّل؛ اختبارات الـ fit (`pricing_fit_1280_test`) بتحميها.
- `showDialog(Dialog.fullscreen)` لكارتة الأصناف لسه raw؛ هيتحول لـ `showTashilFullScreenDialog` لو اتعمل.
- كارتين الفلتر والجدول (`Card` بسطح خاص).

## Sell-Out و Sell-In و Targets

- كل ملفات `sell_out_analytics` (شاشتي Sell-Out وSell-In، والـ widgets بتاعة المستهدفات: target detail/breakdown/share wizard/derived targets، الجداول، الـ waterfall): مسافات وأوزان بالـ codemod.
- `ChoiceChip` اتشال بالكامل من الصفحات دي:
  - `SellTableFilterChips` (فلتر الهامش/العروض المشترك بين الجدولين): `TashilConnectedButtonGroup` pill بأيقونات AppIcons. الـ keys بقت `tashil_segment_<value>` بدل `sell_filter_chip_<value>`.
  - مطابقة الفترة / العام كاملًا في Sell-In: `TashilConnectedButtonGroup<bool>`.
  - فلتر حالة نمو الفروع في Sell-Out (3 إلى 4 خيارات): `TashilConnectedButtonGroup<String>`.
- `VirtualizedSkuTable`: `SegmentedButton` للترتيب بقى `TashilConnectedButtonGroup` (أيقونة السهم بتبدّل حسب اتجاه الترتيب زي ما كانت).
- `test/snapshots/sell_*.txt` اتسجّلت من جديد؛ الفرق أوزان وأيقونات الـ segments الجديدة.

### مؤجل
- الكروت المخصصة (`Card` بسطح خاص) وجداول Sell-Out/Sell-In → `TashilDataTable` (الجداول virtualized وفيها sticky columns فمحتاجة PR لوحدها).
- شارة `target_status_pill` → `TashilStatusTag`.
- الحوارات في Targets (`showDialog`) → `showTashilDialog`.

## Product Master

- مسافات وأوزان بالـ codemod في `product_master_screen.dart` و`pm_catalog_table.dart` و`chain_discount_profiles_card.dart`.
- حوارا التأكيد (حذف شيت الأسعار، حذف إعدادات السلسلة) بقوا `showTashilConfirmDialog` (نمط danger). أضفنا `confirmKey` اختياري لـ `TashilConfirmDialog` عشان الاختبارات تلاقي زر التأكيد بنفس المفتاح (`chain_discount_confirm_delete_btn`).
- التغيير المرئي: حوار حذف الشيت بقى بشكل `TashilDialog` (من غير أيقونة الحذف الكبيرة) وزر التأكيد tonal-error.

### مؤجل
- حوارات النماذج (إضافة/تعديل صنف، عرض الفروقات) لسه `showDialog` لأنها فيها حقول؛ هتتحول لما `TashilDialog` يدعم محتوى نموذج بالكامل.
- فلاتر القائمة (`_PmFilterMenuChip`) نمط menu-chip خاص بالصفحة.
- جدول الكارتة (`pm_catalog_table`) → `TashilDataTable`.

## CPFR

- `cpfr_dashboard_screen.dart`: مسافات وأوزان بالـ codemod. الصفحة أصلًا بتستخدم مكونات Phase 1 (`M3SegmentedButtonGroup` → `TashilConnectedButtonGroup`، `M3Card`، `M3DataTable`)، فمفيش تغييرات مكونات.
- التغيير المرئي: أوزان العناوين وأرقام الـ KPI أخف شوية (الحد الأقصى `w700`).

### مؤجل
- حوار "دليل البيانات المطلوبة" (`showDialog` + `AlertDialog`): عنوانه Row فيه أيقونة وعناصر LTR معزولة، و`TashilDialog.title` نص بس. محتاج دعم `titleWidget` قبل التحويل.

## Trade Marketing و Compare

- مسافات وأوزان بالـ codemod: `trade_marketing_roi_screen.dart`، و`competitor_comparison_screen.dart` وwidgets الاقتراحات (`competitor_suggestions_review`, `competitor_ai_picks_row`).
- حوار حذف منتج منافس في Compare بقى `showTashilConfirmDialog` (danger).
- التغيير المرئي: الأوزان أخف شوية؛ حوار الحذف بقى بشكل `TashilDialog` وزر التأكيد tonal-error بدل زر primary بأيقونة.
- `FilterChip` تبديل المسار الزمني (`compare_timeline_toggle`) فضل زي ما هو: ده filter chip حقيقي (toggle مستقل).

### مؤجل
- حوارات Trade Marketing الأربعة (مصروف جديد، رفع Excel/CSV، محاكي ROI، وحوار الحملة): فيها نماذج ومحتوى مخصص، محتاجة `TashilDialog` يدعم `titleWidget` ومحتوى نموذج.
- حوار اقتراحات المنافسين (`showDialog` بمحتوى كبير).

## Upload

- كل ملفات `data_ingestion`: مسافات وأوزان بالـ codemod، و`Card.outlined` + `Padding` في `upload_checks` بقى `TashilCard.outlined`.
- حوار "حذف السلسلة من قائمة الشركة" بقى `showTashilConfirmDialog` (danger). الباقي لسه كما هو عن قصد: الصفحة بتتحكم في رفع بيانات حقيقية فبنقلل المخاطرة.
- التغيير المرئي: الأوزان أخف شوية، وحوار الحذف بقى بشكل `TashilDialog`.

### مؤجل
- حوارات الرفع الحرجة (تأكيد الاعتماد والحفظ، حذف الشيت، تعديل سلسلة، تسجيل سلسلة، اختيار هدف Sell-In، تأكيدات `upload_checks`): كلها فيها عناوين بأيقونة/Row ومحتوى مخصص. محتاجة `TashilDialog` بدعم `titleWidget` + محتوى نموذج.
- `preupload_fix_list` (`Card.outlined` بلون مخصص).

## Auth و Super Admin و User profile

- ملفات `auth` (دخول الشركة، دخول السوبر أدمن، نسيت كلمة المرور، ملف المستخدم، security guard) و`super_admin` (الشاشة، سجل التدقيق، بطاقة النسخة): مسافات وأوزان بالـ codemod.
- `ChoiceChip` (اختيار لون الهوية، موضعين في Super Admin) بقى `FilterChip(showCheckmark: false)`، زي ما `TashilFilterChipGroup` بيبنيه. الأفاتار لونه swatch فمش بنستخدم المجموعة الجاهزة (أيقونة بس).
- التغيير المرئي: أوزان الخط أخف شوية؛ شرائح لون الهوية بتتبدّل شكلها من choice chip لـ filter chip بدون علامة اختيار.

### مؤجل
- حقول الدخول (`TextField`) → `TashilTextField` (محتاجة تحقق من الـ autofill وكتابة كلمة السر).
- `UserProfileDialog` و`ForgotPasswordDialog` → `TashilDialog` (محتاجين `titleWidget` + محتوى نموذج).
- `system_version_card` (`Card.outlined` بحدود مخصصة).

## Navigation widgets (بقايا)

- `desktop_sidebar`, `narrow_sidebar`, `tenant_profile_card`, `app_shell`, `not_found_page`: آخر استخدامات `M3Spacing.*` وأوزان `w800/w600` اتبدّلت بالـ codemod. التغيير المرئي: عناوين الأقسام والاسم في الـ sidebar أخف شوية.
- بعد الـ PR ده مفيش `M3Spacing.*` ولا `w800/w900` في `lib/features` غير OOS (خارج النطاق) والـ playground، ما عدا `M3Spacing.s2` (2dp) و`M3Spacing.xl`: قيم برا شبكة 4dp بتتحط في PR تنظيف لو قررنا نغيّرها.

## Arabic Q&A

`ArabicQaScreen` مش موصّلة بأي route (اختبارات بس). الخطة بتقول إنها قرار منتج (توصيل أو حذف)، فمتحوّلتش. لو اتوصّلت: `TashilSearchField` وشرايح بدل `ActionChip`.

## ملخص ما تبقى بعد Phase 3

- **جداول**: Returns top-products، Sell-Out/Sell-In (virtualized)، Product Master، Errors، Pending Customers → `TashilDataTable`.
- **حوارات**: نماذج Upload وTrade Marketing وCompare ومساعد الحوارات (`titleWidget` + محتوى نموذج في `TashilDialog`).
- **كروت** ذات السطح الخاص (`surfaceContainerLow` + `radiusLg`): قرار تصميمي على سطح الكروت قبل التحويل لـ `TashilCard`.
- **حقول**: `TextField` في الصفحات (login وبحث) → `TashilTextField` / `TashilSearchField`.
- تفعيل قواعد `m3_conventions_test` الجديدة وتقليص الـ allowlist.
