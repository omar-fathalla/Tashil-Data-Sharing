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

الصفحة اتبنت من جديد بمكونات الـ playground بس، بنفس طريقة Store Matrix. `returns_heatmap_matrix.dart` و`returns_monthly_chart.dart` و`returns_top_products_table.dart` اتمسحوا.

- **الهيدر**: `Text` بـ `headlineSmall` + وصف `bodyMedium`. الأزرار `TashilButtonGroup`: تحديث، تصدير CSV، مسح الفلاتر.
- **الفلاتر** في `TashilCard`: السنة `TashilConnectedButtonGroup` (pill) من السنين اللي فيها بيانات، والشهر والسلسلة ومجموعة الأصناف `TashilFilterChipGroup` (اختيار واحد) بالقيم اللي فيها بيانات بس. الفرع والصنف `TashilSearchField` + chips بأول 8 نتايج، والاختيار بيبعت **كود** الفرع / الصنف والباك إند بيطابقه بالظبط (مش جزء من الاسم). الأصناف محصورة في المجموعة المختارة. مدير حساب السلسلة مش بيشوف فلتر السلسلة، ومشرف المنطقة بيشوف فروع منطقته بس (الباك إند بيفرض الاتنين).
- **الكروت**: 4 × `TashilCard` (بدل `M3SummaryKpiCard`): قيمة المرتجعات + الكمية، نسبة المرتجع، الصافي بعد المرتجعات (بإشارته، والسالب بلون الخطأ)، والتغير عن الشهر اللي قبله. الـ skeleton بمقاسات التوكنز.
- **الجداول** (`TashilDataTable` + `TashilTableCells`):
  - **شهر بشهر** بدل الرسم البياني: الشهر، إجمالي التوريد، قيمة المرتجع، الصافي، نسبة المرتجع.
  - **الفروع × الشهور** بدل الـ heatmap: صف لكل فرع، عمود لكل شهر + عمود الإجمالي + صف «إجمالي الفروع». القيمة/النسبة `TashilConnectedButtonGroup` في `trailing`، وكل الأعمدة بتترتب، وفيه scroll أفقي. الشهر اللي مفيهوش بيانات «—». الضغط على الفرع بيفتح `showTashilSideSheet` بتفاصيله شهر بشهر.
  - **أكتر الأصناف مرتجعات**: أول 10 أصناف.
- **نسبة المرتجع**: `TashilStatusTag` تحذير من 5% وخطأ من 10%، بنفس المقياس للخلايا والإجماليات والجدول الشهري والكارت. 10% طلب صاحب المنتج، و5% (نص حد الخطأ) اختيارنا لـ «تحت الملاحظة». لو الإجمالي صفر النسبة `null` من الباك إند وبتظهر «—» في كل حتة (الكارت والجداول والـ CSV).
- **التغير الشهري**: قيمة مرتجعات الشهر المختار (أو آخر شهر فيه بيانات) مقابل الشهر اللي قبله في التقويم، ويناير بيتقارن بديسمبر السنة اللي فاتت. لو الشهر اللي قبله مفيهوش بيانات أو مفيهوش مرتجعات: «—» (مش +100%). الشهر اللي لسه ما خلصش (توقيت القاهرة) عليه `TashilStatusTag` «الشهر لسه ما خلصش».
- **التصدير**: ملف CSV واحد عربي (`ExportColumns.sellInReturns`، UTF-8 BOM): صف لكل فرع × شهر ظاهر، وبعده إجمالي الفرع، وبعدين غير الموزع وإجمالي الفروع. الشهر اللي مفيهوش بيانات خاناته فاضية (مش 0.00). الكمية لحد رقمين عشريين زي الشاشة. الزرار مقفول وقت التحميل أو الخطأ أو لو مفيش بيانات.
- **الحالات**: كل طلب ليه رقم تسلسل، فالرد القديم مايكتبش فوق الجديد. أول تحميل بيطلب `year=latest` (مفيش سنة احتياطية). الخطأ `TashilErrorState` بيمسح التقرير والاختيارات القديمة، والفراغ `TashilEmptyState` بزر مسح الفلاتر. تغيير الشركة بيصفّر الفلاتر. القيم اللي الباك إند شالها (مش موجودة في الاختيارات الجديدة) بتتشال من الحالة ومن الطلب اللي بعده (`applied_filters`).
- **غير موزع على فرع**: محسوب في الكروت والجدول الشهري، بس مش صف في جدول الفروع ولا في إجمالياته. بيظهر في `TashilBanner`. مشرف المنطقة مش بيشوفه.
- **اتشال**: `M3PageHeader`، `M3SummaryKpiCard`، `M3EqualHeightGrid`، `M3SectionTitle`، `M3ChipSurface`، `M3Button`، `M3ContentBoundary`، `M3ToolbarButtonTheme`، `M3Feedback`، `M3ErrorState`، `M3FadeThroughSwitcher`، `M3StatusColors`، `M3Dropdown` (كل القوايم المنسدلة)، `RefreshIndicator`، `Directionality` الإجباري، والـ `Card`/`DataTable`/`Table`/`CircularProgressIndicator`/`FilledButton` الخام.

### الباك إند (`GET /api/v1/analytics/sell-in-returns`)

- **الصافي = الإجمالي − المرتجعات**. الإشارة بتتحدد من نوع السطر، فالمرتجع المتسجل بقيمة موجبة (نوعه «مرتجع») بقى بينقص الصافي بدل ما يزوده (مثال من الملف الحي: الرحاب كان 895,026.94 + 4,878.05).
- **تعريف المرتجع ما اتغيرش** (`IsSellInReturn`): كمية أو قيمة سالبة أو نوع «مرتجع». إلغاء الفاتورة المكررة (`*-SHIP DT`) مش مرتجع وبيتشال هو والفاتورة من الإجمالي.
- `year` غايب أو `latest` = آخر سنة فيها بيانات. سنة أو شهر غلط (مش رقم، 0، برا 2000–2100، شهر برا 1–12) = 400 برسالة عربي، ومفيش «كل السنين» (السنة الصفر كانت بتجمع السنين).
- لو بيانات Sell-In مش متحملة في الذاكرة للشركة: 503 برسالة عربي (`data_ready: false`)، مش 200 فاضي، ومش بيتخزن في الكاش.
- الرد: `{data_ready, year, month, months, kpis, monthly, branches, column_totals, grand_total, unallocated, top_returned_products, available_years, available_months, chains, branch_options, product_groups, product_options, applied_filters, thresholds, return_rule}`.
- **أسماء المجموعات**: ملف GP بيحط كود الصنف (`FGCC-0001-0002`) في `ItemGroup`، فالمجموعة بقت: اسم `ItemGroup` لو مش كود، وإلا القسم من Product Master (`DepartmentAr`)، وإلا القسم من بادئة الكود، وإلا العائلة، والكود آخر حل.
- السلسلة الفاضية = `fathalla` في المسارين (الكاش والـ fallback). الكاش محدود (256 مدخل) وبيمسح النسخ القديمة الأول، والمفتاح فيه كل الفلاتر والشهر الحالي (عشان علامة الشهر اللي ما خلصش).
- الكمية بتتقرّب مرة واحدة على الإجمالي (رقمين عشريين)، مش لكل سطر.

### الاختبارات
- `sell_in_returns_screen_test` (سلوك الصفحة)، `returns_m3_test` (المقاسات من 360 لـ 1440 ومفيش مكونات قديمة)، `sell_in_returns_reversals_test`، `export_columns_test`، و`zz_returns_shots_test` (لقطات لما `TASHIL_SHOTS_DIR` يتحدد). الصفحة اتشالت من اختبار عناوين `M3PageHeader` في `visual_consistency_v186_test`.
- `m3_conventions_test`: قاعدة للصفحة بتمنع المكونات القديمة والقيم الحرفية (الخط والوزن ومقاسات الـ skeleton).
- Go: `sellin_returns_rebuild_test.go` (إشارة الصافي، الفلاتر بالظبط، النسبة `null`، التغير عبر السنة، الشهر اللي ما خلصش، السنة الافتراضية، غير الموزع، الفلاتر القديمة، أسماء المجموعات، الكاش) و`sellin_returns_handler_test.go` (400، 503، `latest`، مدير الحساب ومشرف المنطقة).

## Errors + Product Match + Pending Customers + Sell-In Assist

- أدوات جديدة في `tokens.dart`: `TashilInsets` و`TashilGap` (const) بنفس قيم `M3Spacing` القديمة، عشان الـ codemod يبدّل من غير ما يتغير اللي على الشاشة. `TashilGap.hSm/hLg/hXl` هم `hGapXS/SM/MD` القديمة (8/16/24).
- `scripts/tashil_spacing_codemod.py`: بيبدّل `M3Spacing.*` لـ `TashilSpacing/TashilInsets/TashilGap`، وبـ `--weights` بينزّل `w800/w900` لـ `w700` و`w600` لـ `w500`. بيتشغّل على ملفات الصفحة بس (من غير `dart format` على الملف كله).
- فلتر الحالة في Product Match وPending Customers وSell-In Assist: `SegmentedButton<String>` بقى `TashilConnectedButtonGroup<String>` بشكل `pill` (قرار F1). الـ keys (`product_match_status_filter` ... إلخ) زي ما هي.
- صفحة Errors: المسافات والأوزان بس، من غير تغيير مرئي (لقطة قبل/بعد متطابقة بكسل ببكسل).

### مؤجل
- `Card.outlined` + `Padding` في الصفحات دي لسه، وكذلك حقول البحث (`TextField` → `TashilSearchField`) وجدول Errors → `TashilDataTable`.

## Store Matrix

الصفحة اتبنت من جديد بمكونات الـ playground بس (`main_playground.dart` + `features/playground/tabs`). أي حاجة مش في الـ playground اتشالت.

- **الهيدر**: `Text` بـ `headlineSmall` + وصف `bodyMedium` (زي الـ playground، مفيش مكون هيدر). الأزرار `TashilButtonGroup`: تحديث، تصدير إكسل، مسح الفلاتر. التصدير ملف `.xlsx` حقيقي (`ExcelExportService.downloadXlsx` + `XlsxWriter` من غير مكتبة) بنفس الصفوف الظاهرة بعد الفلاتر والبحث، الأرقام أرقام، الشيت من اليمين لليسار والعناوين من `ExportColumns.storeMatrix`.
- **الفلاتر** في `TashilCard`: السنة والفئة `TashilConnectedButtonGroup` (pill)، الشهر والسلسلة والمنطقة `TashilFilterChipGroup` (اختيار واحد)، والبحث `TashilSearchField`. السنين والشهور والسلاسل جاية من الباك إند (اللي فيها بيانات بس)، والسنة الافتراضية آخر سنة فيها بيانات (`year=latest`). مدير حساب السلسلة مش بيشوف فلتر السلسلة، ومشرف المنطقة مش بيشوف فلتر المنطقة.
- **البحث** بيوحّد الكتابة (أ/إ/آ→ا، ة→ه، ى→ي، من غير تطويل ولا تشكيل، الأرقام الهندية والفارسية → 0–9، اللاتيني case-insensitive، والشرطة والشرطة السفلية مسافة) وبيدوّر في الاسم وكود الفرع والسلسلة (بالعربي واللاتيني، مثلًا `Beet El-Gomla`) والمنطقة والفئة. أسماء لاتينية معروفة (`Smouha`, `Fathalla`, `Alex`, `Kafr El Dawar`…) بتتحوّل لنصها العربي (3 حروف أو أكتر، بالبداية). الأقواس اللاتيني لسه متشالة من العرض بس. كروت الفئات مش بتتغير مع البحث.
- **شارة «شهور • من مايو»** (الصف وsheet الفرع) متغلّفة بـ RLI…PDI (`rtlIsolate`) فالرقم يفضل على يمين «شهور» حتى لو الفقرة اتحلّت LTR.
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

الصفحة (`/<tenant>/cpfr`) اتبنت من جديد بمكونات الـ playground بس، بنفس طريقة Returns. التبويبات الأربعة القديمة بقت صفحة واحدة، ورفع خطة التوريد وزرع البيانات اتشالوا من الصفحة.

- **الهيدر**: `Text` بـ `headlineSmall` («التجديد وأوامر الشراء») + وصف `bodyMedium`. الأزرار `TashilButtonGroup`: تحديث، تصدير (tooltip «تصدير بصيغة CSV»)، مسح الفلاتر. تحتهم سطر «مصدر البيانات» (للقراءة بس) وزر يفتح صفحة رفع البيانات.
- **الأقسام**: `TashilConnectedButtonGroup` واحد بيبدّل بين 4 أقسام: «التوريد والكاشير»، «الرصيد وأمر الشراء»، «التوقع والعلامات»، «المناطق والمرتجعات». القسم الرابع فيه مبدّل تاني (المناطق / المندوبين / المرتجعات)، فكل تصدير بيطابق جدول واحد ظاهر.
- **الفلاتر** في `TashilCard`: السنة `TashilConnectedButtonGroup` من السنين اللي فيها بيانات، والشهر `TashilFilterChipGroup` بالشهور اللي فيها بيانات بس + «السنة كلها». الافتراضي آخر سنة وآخر شهر (`year=latest&month=latest`). السلسلة والقطاع والمنطقة chips من اختيارات الباك إند. مدير حساب السلسلة بيشوف سلسلته مقفولة، ومشرف المنطقة منطقته مقفولة (الباك إند بيفرض الاتنين). كل الأقسام بتمشي على الفترة المختارة، والتوقع على الشهر المختار.
- **البحث**: `TashilSearchField` فوري على الجهاز، بيوحّد الكتابة (تشكيل، تطويل، أ/إ/آ/ٱ→ا، ة→ه، ى→ي، ؤ→و، ئ→ي) وبيحوّل الأرقام الهندية (٠–٩ و۰–۹) لأرقام لاتيني، وكل كلمة لازم تطابق الكود أو الباركود أو الاسم أو العلامة أو المندوب. زر المسح بيرجّع كل الصفوف.
- **الكروت**: `CpfrKpiCard` (مبني على `TashilCard` + `TashilSkeleton`) في شبكة بتتظبط حسب الـ breakpoint. الهامش بيظهر للأدمن والمدير بس. الرقم التقديري عليه `TashilStatusTag` «تقديري» + `TashilBanner` بيشرح السبب.
- **الجداول** (`TashilDataTable` + `TashilTableCells`): شهر بشهر، أمر الشراء لكل صنف × منطقة، العلامات، المناطق، المندوبين، المرتجعات. «ظاهر X من N» + «عرض المزيد» / «عرض الكل» (50 صف في المرة)، وكل الأعمدة بتترتب، والضغط على الصف بيفتح `showTashilSideSheet` بالتفاصيل. قيمة واحدة في كل خانة، والأسماء الطويلة بتلف لحد 3 أسطر (أقصى عرض `TashilSizes.navRailExtended`). الرقم اللي مالوش تعريف (مفيش Sell-Out، مفيش سنة سابقة) «—» مش 0.
- **أمر الشراء**: فلتر الحالة chips بالعدد (من الباك إند)، ومدة التوريد (2/4/7/14 يوم) والمخزون الاحتياطي (0/3/7/14 يوم) `TashilConnectedButtonGroup`.
- **التنبيهات** (`TashilBanner`): التوريد كله متسجل على سلسلة واحدة (عند «كل السلاسل» أو السلسلة نفسها)، السلسلة المختارة مالهاش توريد في الفترة (مع السلاسل اللي عليها التوريد ونسبتها)، كاشير سلاسل مالهاش توريد في نفس الشهر (مستبعد من التصريف والرصيد)، أرقام تقديرية، شهور بانتظار ملف Sell-Out، صفوف Sell-Out اترفضت لتاريخ مش مفهوم، أصناف من غير تكلفة (بتفتح القائمة في side sheet)، والأرقام المالية مخفية للدور ده.
- **التصدير**: CSV عربي لكل قسم بالظبط زي اللي على الشاشة (كل الصفوف بعد الفلتر والبحث، مش الصفحة الظاهرة بس). الأرقام أرقام، والنصوص اللي بتبدأ بـ `= + - @` بتتحمي بـ `'`. اسم الملف `cpfr_<القسم>_<السنة_الشهر>_<التاريخ>.csv`. الزرار مقفول وقت التحميل أو الخطأ أو لو الجدول فاضي.
- **جدول السلاسل**: في قسم «التوريد والكاشير» لما يكون فيه أكتر من سلسلة: صافي التوريد ونسبته، الكاشير ونسبته، الشهور المتطابقة، والتصريف لكل سلسلة، والسلسلة المختارة متعلّمة.
- **الحالات**: كل طلب ليه رقم تسلسل، فالرد القديم مايكتبش فوق الجديد. الـ chip بيتغيّر على الشاشة فورًا والطلب بيتبعت بعد 300 ms من آخر تغيير (`cpfrFilterDebounce`). كل قسم بيطلب الجداول بتاعته بس (`sections`)، والكاش على الجهاز مفتاحه فيه القسم. أول تحميل skeleton؛ بعد كده الأرقام القديمة فاضلة وتحتها `TashilLoadingState(linear: true)` لحد ما الرد يوصل، وجدول القسم بس هو اللي بيبقى skeleton لو لسه ماتحمّلش. الخطأ `TashilErrorState` بإعادة المحاولة، ومفيش بيانات وهمية خالص (الـ fallback المحلي اتشال من `ApiClient`). تغيير الشركة بيصفّر الفلاتر.
- **نسبة المرتجع**: لو أكبر من 100% (مرتجعات فترة أقدم) بتظهر «أكتر من 100%» بدل الرقم الفعلي (633%)، ولو التوريد أقل من 1,000 ج.م أو صفر بتظهر «—». في الحالتين tooltip بيشرح السبب (جدول المندوبين، أكتر الأصناف مرتجعات، كارت نسبة المرتجع، الـ side sheets)، والتصدير بيطابق الشاشة (فاضي أو النص).
- **المندوبين**: `فريق مبيعات السلاسل` و«غير محدد» مش مندوبين (ملفات السلاسل مفيهاش مندوب): الباك إند مابيعرضهمش (`rep_data_available` في الرد). لو مفيش مندوب حقيقي في أي ملف توريد، قسم المندوبين بيعرض حالة فاضية بتشرح إن مفيش بيانات مندوبين اتّرفعت.
- **سنة السلسلة**: لو السلسلة المختارة مالهاش بيانات في السنة الحالية والصفحة اتحوّلت لآخر سنة فيها بيانات (بيت الجملة: 2025 بس)، `TashilBanner` بيشرح ده لحد ما تتغير السلسلة أو السنة.
- **مسح الفلاتر** بيرجّع كمان القسم، مبدّل المناطق/المندوبين/المرتجعات، والترتيب.
- **اتشال**: رفع خطة التوريد (`loadSellInPlanWorkbook`)، زرع البيانات، حوار «دليل البيانات المطلوبة»، `_buildFallbackCPFRDashboard`، `M3PageHeader`، `M3SummaryKpiCard`، `M3Button`، `M3Feedback`، `M3ResponsiveTabBar`، القوايم المنسدلة، والـ `Card`/`DataTable`/`Table`/`AlertDialog` الخام.

### الباك إند (`GET /api/v1/analytics/cpfr`)

- **التواريخ صارمة**: تاريخ Sell-Out مش مفهوم مابيتحطش في شهر غلط؛ بيتعد في `rejected_sell_out_rows`. الشهر اللي فيه توريد ومفيهوش Sell-Out حالته `awaiting_sell_out` ونسبة التصريف بتاعه «—» (بدل 0% ورصيد متجمد زي مايو–ديسمبر 2025).
- **Sell-Out بيتوزع مرة واحدة** على الصنف × المنطقة، فمجموع الأصناف = الإجمالي، وعدد «توريد عاجل» مايزيدش عن عدد الأصناف × المناطق.
- **تعريف واحد**: التصريف = Sell-Out ÷ Sell-In لنفس الفترة، وحد واحد (`sell_through_threshold_pct` = 75). نسبة المرتجع = المرتجعات ÷ الإجمالي زي صفحة Returns، و`null` لو الإجمالي صفر (مش معتمدة على ترتيب الصفوف). الفترة مابتخلطش سنين.
- **الفلاتر**: `year` (فاضي/`latest`/2000–2100)، `month` (فاضي/`latest`/0–12)، `po_limit` (`all` أو 1–100000، والرد فيه `po_total_items`)، `lead_time_days` 1–60، `safety_stock_days` 0–60، `stock_status`، `chain`، `sector`، `region`. `sections` (`reconciliation`/`stock`/`forecast`/`breakdown`، مفصولة بفاصلة، فاضي = الكل). أي قيمة غلط = 400 برسالة عربي. فلتر السلسلة بيغيّر كل الكروت.
- **المطابقة لكل سلسلة × شهر**: صافي التوريد والكاشير المعروضين هم كل الصفوف، لكن التصريف والرصيد عند السلسلة والهامش والنمو (الشهور المتطابقة) والرصيد في أمر الشراء بيتحسبوا من السلسلة × الشهر اللي فيه توريد وكاشير مع بعض بس. قبل كده «كل السلاسل» كانت بتطابق على مستوى الشهر كله، فتوريد فتح الله كان بيتقابل مع كاشير كل السلاسل والرصيد كان بيطلع أقل من رصيد فتح الله لوحدها. الكاشير اللي مالوش توريد بيرجع في `summary.unmatched_sell_out_egp` و`unmatched_sell_out_chains`.
- **`chain_breakdown`**: صافي التوريد والكاشير لكل سلسلة في الفترة (الكاشير من غير فلتر منطقة بس)، ونسبة كل واحد، والشهور المتطابقة، والتصريف. بيوضح ليه رقم سلسلة ممكن يساوي «كل السلاسل»: كل توريد ADECO متسجل على عملاء مجموعة فتح الله.
- **الملخص = مجموع الشهور**: كل رقم في `summary` هو مجموع صفوف `monthly_reconciliation` بعد التقريب، فكارت الشهر ومجموع صف الشهر نفس الرقم بالظبط.
- **المناطق والقطاعات**: الاسم من الكود (`ALX` الإسكندرية، `BRG` برج العرب...)، و`MT` المنظفات والعناية المنزلية، `CC` العناية بالسيارات. سلسلة QA Test مستبعدة.
- **الصلاحيات**: chain_kam على سلسلته، وfield_supervisor على منطقته. التكلفة والهامش والأسماء المالية للأدمن والمدير بس (`scope.show_financials`). الـ scope جزء من مفتاح الكاش.
- **الكاش**: snapshot لكل شركة (الصفوف بعد التوحيد والتصنيف وكل الـ lookups) بيتبني مرة واحدة لكل نسخة من البيانات، وبيتسخّن بعد كل رفع. فوقه LRU (256 مدخل) + singleflight لكل فلتر، والـ read lock بيتساب قبل الحساب. `sections` بيقصّ الرد بس، فالأقسام بتشارك نفس الحساب. على 270 ألف صف كاشير: الـ snapshot من 5–6.5 ث لـ 1.5 ث، وتغيير الفلتر من 5.6–7.3 ث لـ 0.23 ث.
- الرد: `{data_ready, year, month, period_label, available_years, available_months, chain_options, region_options, sector_options, applied_filters, scope, summary, forecast, stock_counts, monthly_reconciliation, inventory_and_po_items, po_total_items, brand_forecasts, region_performance, sales_rep_scorecards, promo_and_returns, missing_cost_items, chain_breakdown, sections, is_estimated, estimate_notes, rejected_sell_out_rows, pending_sell_out_months, sell_through_threshold_pct}`.

### الاختبارات
- `cpfr_screen_test` (سلوك الصفحة: الأقسام، الفترة، الفلاتر المقفولة، البحث، الترتيب، الـ side sheet، التصدير، الخطأ، التسلسل)، `cpfr_data_test` (الموديلات، التوحيد، حماية CSV، اسم الملف، باراميترات الـ API)، `export_columns_test`، و`table_text_v131/v132/v133` و`visual_consistency_v186` اتحدّثوا للتصميم الجديد. `cpfr_dashboard_refinements_test` و`cpfr_fit_1280_test` و`cpfr_m3_v134_test` و`cpfr_missing_dash_test` اتمسحوا (كانوا بيثبّتوا التصميم القديم).
- اختبارات Sell-In explorer اللي كانت معتمدة على البيانات الوهمية بقت بتاخدها من `test/support/cpfr_offline_fallback.dart` (للاختبارات بس).
- `m3_conventions_test`: CPFR خرجت من الـ allowlist القديمة، واتضافت قاعدة «CPFR uses only design-system playground components and tokens».
- Go: `cpfr_dashboard_test.go` (التواريخ، الفترة، فلتر السلسلة، التوزيع، حد أمر الشراء، المناطق، التصريف، التوقع، QA Test، الصلاحيات، الكاش)، `cpfr_chain_match_test.go` (الكروت بتختلف لكل سلسلة، المطابقة لكل سلسلة × شهر، `chain_breakdown`، الملخص = مجموع الشهور، `sections`، الـ snapshot)، `cpfr_dashboard_bench_test.go`، و`cpfr_handler_test.go` (400، `latest`، `po_limit`، الأدوار، `chain` من الطلب للكروت، `sections`).
- Flutter: `cpfr_screen_test` فيه كمان: الـ chip بيوصل للـ URL عن طريق `ApiCpfrRepository` و`ApiClient` الحقيقيين، الـ debounce وشريط التحميل، الرد القديم بيتجاهل، تحميل كل قسم لوحده، تنبيهات وجدول السلاسل، «مسح الفلاتر» بيصفّر كل حاجة، البحث اللاتيني والهندي وزر المسح، تصدير المبدّل التاني، و2025 من غير Sell-Out «—».

## Trade Marketing

- مسافات وأوزان بالـ codemod: `trade_marketing_roi_screen.dart`.
- زر التصدير في شاشة ROI اسمه «تصدير» ومعاه tooltip «تصدير بصيغة CSV» (زي CPFR والمقارنة).

### مؤجل
- حوارات Trade Marketing الأربعة (مصروف جديد، رفع Excel/CSV، محاكي ROI، وحوار الحملة): فيها نماذج ومحتوى مخصص، محتاجة `TashilDialog` يدعم `titleWidget` ومحتوى نموذج.

## Compare (مقارنة المنافسين)

الصفحة (`/<tenant>/compare`) اتبنت من الأول بمكونات الـ playground بس، بنفس طريقة Returns وCPFR. المقارنة بقت بسعر الكيلو/اللتر بدل سعر العبوة، والـ 14 صنف المكتوبين في الكود (`rawDefs`) ومحاكي السعر وصف اقتراحات الذكاء الاصطناعي في الجدول اتشالوا.

- **الهيدر**: «مقارنة المنافسين» + وصف. `TashilButtonGroup`: تحديث، تصدير (tooltip «تصدير بصيغة CSV»)، مسح الفلاتر.
- **الفلاتر** في `TashilCard`: السلسلة chips (مقفولة لمدير حساب السلسلة)، الفرع (بحث + chips، `fat_rehab_city` = مدينة الرحاب)، ولما يتختار فرع `TashilConnectedButtonGroup` «مع سعر السلسلة» / «الفرع فقط». السنة pill، والشهر chips + «كل الشهور». التصنيف chips (التصنيفات زي ما هي، مفيش دمج). بحث الصنف `TashilSearchField` بـ debounce بيتبعت للباك إند. أول تحميل مابيبعتش أي فلتر: الباك إند بيختار السلسلة اللي فيها أكبر مبيعات أدكو وآخر شهر مكتمل.
- **التنبيهات** (`TashilBanner`): النطاق (السلسلة · الفرع · الشهر «آخر شهر مكتمل»)، الأسعار «شامل الضريبة»، نطاق الحجم 0.5×–2×، والكيلو = اللتر في السوائل والجل بس. ولو فيه أصناف في الفرع اتقارنت بـ «سعر السلسلة» (منافسين الفرع أقل من 3) تنبيه بزر «الفرع فقط».
- **الكروت الخمسة**: مؤشر السعر (المتوسط المرجّح بالحجم، والفرق عن الشهر اللي قبله بالنقط، والوسيط)، التغطية (أصناف متقارنة من المباعة + نسبة المبيعات)، أرخص / مساوي / أغلى (±1.5)، المؤشر مقابل المنافس الأول في كل تصنيف، وحصة أدكو من الحجم «من مبيعات <السلسلة> للتصنيف».
- **الأقسام** (`TashilConnectedButtonGroup`): «المقارنة» (جدول `TashilDataTable` لكل تصنيف فيه كل أصناف أدكو المباعة: الحجم، الكمية، سعر الوحدة لأدكو، متوسط ووسيط المنافسين، المؤشر كـ `TashilStatusTag`، وعدد المنافسين مع «سعر السلسلة» / «تغطية قليلة»؛ الصنف اللي مالوش مقارنة بيفضل ظاهر بحالته)، «العروض والشرنك» (العبوات المضاعفة والشرنك داخلين المؤشر، والعروض المجمّعة هنا بس، مع الخصم عن العبوة الفردية)، «جودة البيانات» (الصفوف المستبعدة، أحجام أدكو والمنافسين اللي مش مقروءة، فورم تعديل الحجم، الأحجام المتعدّلة، تغطية الفروع)، و«اقتراحات الذكاء الاصطناعي» (`CompetitorSuggestionsReview` زي ما هو).
- **الـ side sheet**: الضغط على الصنف بيفتح `showTashilSideSheet` من `GET .../competitive-unit-index/sku/{barcode}`: الحسبة كلها، كل المنافسين المرشحين (في المقارنة، مثبّت، مستبعد، حجمه برّه النطاق، سعر شاذ، المنافس الأول) مع «ثبّت» / «استبعد» / إلغاء للأدوار اللي ليها كتابة، وشهر بشهر، والفروع. التثبيت والاستبعاد بيتحفظوا في `competitor_mappings` (`kind` = `pin` / `exclude`).
- **الحالات**: رقم تسلسل لكل طلب، كاش `CacheStore` مفتاحه الدور والنطاق، `DataRefreshMixin` بيعيد التحميل بهدوء بعد أي حفظ، `TashilErrorState` برسالة الباك إند العربي، والـ skeleton في أول تحميل بس.
- **اتشال**: `rawDefs` و`_buildRichCompetitiveGroups` والمحاكي و`competitor_ai_picks_row` و`competitor_month_options` و`chart_callout_layout` والأصناف اليدوية (`custom-skus` في الواجهة) و`getCompetitiveMonthly`.

### تعديلات المتابعة (محرك + تصميم)

- **المحرك**: `bestParse` بيفضّل `sku_name` على الاسم الخام، ويرجع للخام بس لو `sku_name` مفيهوش حجم (أو حجمه مش موثوق ومفيهوش علامة عرض). الاسم اللي فيه علامة عرض/شرنك/عبوات (`عرض`، `شرنك`، `&`، `+`، `ثنائي`، `×N`، `(N عبوة)`) إجمالي حجمه هو اللي بيكسب. «ثنائي/ثنائى» عبوتين و«ثلاثي» تلاتة (ديتول 950 مل ثنائى = 1.9 لتر). عبوات المضخة والغيار (`(1 مضخة +1 غيار)`) بتتقرا بحجمها المكتوب لو موجود في `sku_name` أو الاسم الخام، ولو مفيش حجم تفضل في «أصناف محتاجة حجم» (مفيش كتابة على أي بيانات).
- **الأسعار الشاذة**: وسيط مرجّح بالمبيعات، وبنشيل بس السعر اللي أقل من الوسيط ÷ 6 أو أكتر من الوسيط × 6 **ومعزول** (مفيش سعر تاني جنبه في حدود ×/÷ 2)، فشريحة سعر حقيقية (مثلًا فئتين في تصنيف) متتشالش. العدد والأصناف بتظهر في «جودة البيانات» > «أسعار شاذة مستبعدة» (`quality.outlier_skus` و`quality.outliers`).
- **سلّم الأسعار** (تبويب `ComparePriceLadder`، `category.ladder` من الباك إند): جدول `TashilDataTable` مضغوط لكل تصنيف فيه أصناف أدكو وأعلى 25 منافس مبيعًا بسعر الكيلو/اللتر من الأرخص للأغلى، و«سعر معكوس» لما عبوة أكبر من نفس الخط (الماركة + الوحدة + الشكل) سعر وحدتها أعلى من عبوة أصغر.
- **الجداول على 1280**: المحتوى 1030dp بعد الـ sidebar، فجداول المقارنة والعروض والجودة والسلّم كلها `compact` (`columnSpacing` و`horizontalMargin` و`rowMaxHeight` في `TashilDataTable`)، وعناوين أقصر، وعلامات «سعر السلسلة» و«تغطية قليلة» تحت الاسم عن طريق `TashilTableCells.text(below:)`، وعمود «السعر» في العروض بيجمع سعر العبوة وسعر الوحدة والخصم. `compare_live_layout_test` بيثبّت إن مفيش overflow ولا scroll أفقي بخط Cairo الحقيقي.
- **`TashilKpiCard`** بقى فيه `tag` (pill جنب العنوان) و`valueWidget`، وكروت المقارنة بتستخدمه بدل كارت محلي.
- **الـ side sheet**: بيتقفل بس بالزر والـ scrim وEsc، مش بخطوة تاريخ المتصفح (زر الرجوع أو سوايب التراك باد) عن طريق `PopScope` في `showTashilSideSheet` (`dismissOnBrowserBack` افتراضي false). المنافسين متقسّمين بالماركة (الماركة اللي بتقصدها «المنافس الأول» فوق، وبعدها الأكبر حجمًا، وجوّه كل ماركة الأرخص بالكيلو/اللتر أولًا) مع متوسط مرجّح وعدد الأصناف في رأس كل ماركة، وأول 5 ماركات بس قبل «عرض الكل»، وبحث بالاسم أو الماركة، وسطر شرح، وتأكيد (`showTashilDialog`) قبل التثبيت/الاستبعاد وإلغاؤهم لأن التغيير بيسري على كل مستخدمي الصفحة. سطر الملخص: «273 منتج من 18 ماركة · سعر السلسلة».
- **حذف حجم معدّل** بيطلب تأكيد، وتبويب الاقتراحات (`competitor_suggestions_review.dart`) اتبنى على مكونات الـ playground (`TashilBanner` و`TashilErrorState` بدل الـ SnackBar، `TashilCard`، `TashilButtonGroup` للتنقل بين الصفحات، ومعرّفات `compare-ai-*`).

### الباك إند (`GET /api/v1/analytics/competitive-unit-index`)

- `internal/service/unitindex`: قراءة الحجم من الاسم (`sizeparse.go`)، التصنيف والشكل، تجهيز البيانات (استبعاد صفوف `fat_unallocated` الصفرية، والصفوف اللي السعر × الكمية فيها بيختلف عن القيمة بأكتر من 5%، والتكرار على الباركود × الفرع × اليوم)، والحساب: سعر الوحدة = Σالقيمة ÷ Σ(الكمية × حجم العبوة)، المرجع = المتوسط المرجّح بالحجم + الوسيط، الشاذ برّه [الوسيط/4، الوسيط×4] مستبعد، المؤشر = أدكو ÷ المرجع × 100، والتجميع مرجّح بالمبيعات على الأصناف المتقارنة بس. نفس المنطق في السلسلة والفرع والشهر و«كل الشهور».
- الفلاتر: `chain`، `store`، `year` (`latest` أو 2000–2100)، `month` (`latest` أو 0–12)، `category`، `search` (80 حرف)، `branch_only`. أي قيمة غلط = 400 برسالة عربي؛ الفرع برّه منطقة المشرف = 403.
- التعديلات اليدوية للحجم في Firestore `sku_pack_overrides` (`GET/POST /api/v1/competitors/pack-overrides`، `DELETE .../{id}`)، والـ id ثابت لكل باركود فالحفظ upsert.

### الاختبارات
- Flutter: `compare_unit_index_screen_test` (الافتراضي من الباك إند، كل فلتر بيوصل للطلب، «سعر السلسلة» و«الفرع فقط»، الكروت، الجداول، الـ side sheet والتثبيت/الاستبعاد، العروض، جودة البيانات والفورم، الذكاء الاصطناعي، الخطأ، الرد القديم، التصدير، العربي بس، وsemantics `compare-*`)، و`compare_unit_index_models_test` (الموديلات، الباراميترات، التنسيق، CSV، الترتيب، و`ApiClient` بالـ URL والـ body).
- `m3_conventions_test`: Compare خرجت من الـ allowlist القديمة، واتضافت قاعدة «Compare uses only design-system playground components and tokens» (ماعدا `competitor_suggestions_review.dart` اللي اتنقل زي ما هو).
- Go: golden cases لقراءة الحجم، الحساب، الـ handler، والـ routes.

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

- **جداول**: Sell-Out/Sell-In (virtualized)، Product Master، Errors، Pending Customers → `TashilDataTable`.
- **حوارات**: نماذج Upload وTrade Marketing ومساعد الحوارات (`titleWidget` + محتوى نموذج في `TashilDialog`).
- **كروت** ذات السطح الخاص (`surfaceContainerLow` + `radiusLg`): قرار تصميمي على سطح الكروت قبل التحويل لـ `TashilCard`.
- **حقول**: `TextField` في الصفحات (login وبحث) → `TashilTextField` / `TashilSearchField`.
- تفعيل قواعد `m3_conventions_test` الجديدة وتقليص الـ allowlist.
