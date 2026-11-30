# خطة تبنّي نظام تصميم تسهيل في Tashil Data Sharing

> الوثيقة دي **خطة بس**، مفيهاش أي تغيير في كود التطبيق.
> المرجع: [`tashil-design-system-guide.md`](./tashil-design-system-guide.md) (دليل نظام تصميم تسهيل، مبني على Material Design 3).
> كود تطبيق الـ POS (`tashil_erp`) مش موجود في الريبو ده، فالخطة مبنية على الدليل بس. أي مكوّن بنقول عليه "ننقله" لازم الكود بتاعه يتوفر من صاحب الـ POS الأول (شوف قسم المخاطر).
> الأرقام اتحسبت من `tashil_web/lib` على فرع `main` (commit `47ae58c`) باستخدام `rg`، وهي تقريبية: بعض الأعداد بتشمل ذكر الاسم في التعليقات أو داخل أسماء تانية.

---

## 0. الخلاصة في دقيقة

- التطبيق **مش بادئ من الصفر**: عنده بالفعل طبقة M3 خاصة بيه (`lib/core/theme`, `lib/core/layout`, `lib/core/widgets`)، فيها ألوان من seed، Cairo، شبكة مسافات، مقياس زوايا، Duration/Easing، window size classes، وحوالي 40 ويدجت مشتركة. ده معناه إن الشغل **ترحيل (migration) مش بناء**.
- أكبر فجوات مع الدليل:
  1. **مقياس المسافات مختلف في المعنى**: عندنا `M3Spacing.xs = 8`، والدليل `xs = 4`. نفس الاسم برقم تاني، يعني أي استبدال بالاسم بس هيكسر الشاشات بهدوء. محتاج codemod بخريطة صريحة.
  2. **مقياس الخطوط**: عندنا 624 استخدام لـ `FontWeight` منهم 244 بـ w800/w900، والدليل أقصى وزن مؤكد 700 (للـ Title/Label). و69 استخدام لأحجام خارج المقياس (9.5، 10.5، 11.5، 12.5، 13، 13.5…). ومفيش ارتفاع سطر عربي أطول بـ 7%.
  3. **`SegmentedButton`** (حوالي 26 ذكر في 16 ملف) و**`ChoiceChip`** (حوالي 10) و**`NavigationDrawer`** كلهم ممنوعين في الدليل.
  4. **التنقل**: عندنا Drawer على compact، وrail عرضه 80، وsidebar عرضه 250 من 840 وطالع. الدليل: شريط سفلي، Rail مطوي 96 من 600، Rail ممدود 240+ من 1200، ومفيش Drawer.
  5. **الـ Dark mode**: الـ theme الغامق موجود (`AppTheme.dark`) لكن `main.dart` مثبّت `ThemeMode.light`، وفيه 45 استخدام `Colors.*` (غير `transparent`) و32 `Color(0x…)` برّه ملفات الـ theme.
  6. **الخط**: Cairo بيتحمّل وقت التشغيل من Google Fonts (`GoogleFonts.cairoTextTheme()`)، مش مدمج في الـ assets. الدليل بيطلب خط مدمج.
  7. **مفيش Playground**، ومفيش Goldens حقيقية (`matchesGoldenFile` مش مستخدم)، فالـ regression البصري ضعيف.
- المقترح: **Phase 0** أسس (tokens + theme + typography + motion + layout) من غير ما أي شاشة تتغير بصريًا قدر الإمكان، بعدها **Phase 1** مكونات مشتركة، بعدها **Phase 2** الـ shell، وبعدها الصفحات واحدة واحدة بادئين بأصغر صفحة (Returns) كـ pilot.

---

## 1. الوضع الحالي

### 1.1 الحجم

| البند | القيمة |
| --- | --- |
| ملفات Dart في `tashil_web/lib` | 184 ملف، حوالي 92.6 ألف سطر (منهم `core/network/api_client.dart` لوحده 15,175 سطر) |
| الاختبارات | 200 ملف `*_test.dart`، حوالي 1,007 حالة اختبار |
| إصدار Flutter في الـ CI | 3.41.2 |
| الحزم | `flutter`, `flutter_localizations`, `google_fonts`, `intl`, `http`. مفيش `material_ui` ولا `animations` ولا `dynamic_color` |
| الـ Routing | `onGenerateRoute` يدوي في `main.dart` + `AppPageRoute` (slugs). مفيش `go_router` |

### 1.2 الـ Theme والـ Tokens (الملفات)

| الملف | بيعمل إيه |
| --- | --- |
| `lib/core/theme/app_theme.dart` (546 سطر) | `AppTheme.light/dark(seedColor)`: `ColorScheme.fromSeed` بـ `tonalSpot`، وكل component themes (buttons، input، dialog، navigation، chip، datatable، snackbar، bottom sheet، …) |
| `lib/core/theme/m3_color_roles.dart` | extension على `ColorScheme` + `TenantBrandSeeds` (seed لكل شركة: Adeco/admin `#35A211`، Unilever `#0D9488`، Pepsi `#B91C1C`، وألوان شركات متسجلة ديناميكيًا) |
| `lib/core/theme/m3_status_colors.dart` | `ThemeExtension` فيه success/warning/info (من seeds ثابتة)، `chartPalette`، `M3AccentRoles` (25 لون: teal، caution، purple، competitor…)، وألوان السلاسل (Carrefour، Fathalla…) |
| `lib/core/theme/m3_palette.dart` | 27 ثابت `Color(0xFF…)` (success، warning، danger، info، emerald…) و`M3Palette.*` مستخدمة 132 مرة في 12 ملف |
| `lib/core/theme/m3_typography.dart` + `m3_text_variants.dart` | `M3FontSize` (فيها 13 قيمة deprecated خارج المقياس)، `AppFontFallback` (Noto Sans Symbols 2 لرموز ▲ ▼ وعوازل bidi)، `M3TextVariants` |
| `lib/core/theme/m3_spacing.dart` | `M3Spacing`: `s2=2, xxs=4, xs=8, s12=12, sm=16, md=24, lg=32, xl=40, xxl=48, xxxl=64` + `gap*` و`p*` |
| `lib/core/theme/m3_shape.dart` | `M3Shape`: 0/4/8/12/16/20/28/32/48/999 + `radius*` و`shape*` |
| `lib/core/theme/m3_motion.dart` | Duration tokens (short1..extraLong4)، Easing curves (emphasized، standard…)، `M3FadeThroughSwitcher`، page transition مخصوصة. **مفيش Springs** |
| `lib/core/layout/window_size_classes.dart` | `M3Layout`: compact/medium/expanded/large/extraLarge + columns/margin/gutter |
| `lib/core/layout/m3_content_boundary.dart`, `m3_responsive_builder.dart` | حاوية بعرض كامل (`maxWidth` موجودة كـ parameter لكن مش بتتطبق) وبناء حسب القيود |

### 1.3 قيم مكتوبة بإيد (Hardcoded) على مستوى التطبيق

| النوع | العدد | ملاحظات |
| --- | --- | --- |
| `Color(0x…)` | 106 في 7 ملفات؛ **32 برّه `core/theme`** في 4 ملفات | `virtualized_sku_table.dart` (25)، `barcode_scanner_dialog.dart` (3)، `trade_marketing_models.dart` (3)، `data_sharing_logo.dart` (1). الباقي جوه ملفات الـ theme |
| `Colors.*` غير `transparent` | 45 في 9 ملفات (18 `Colors.white`) | الأكتر في `sell_in_explorer_screen.dart` (28)، `target_management_panel.dart` (11)، `chain_share_pie.dart` (11)، `upload_portal_screen.dart` (10)، `competitor_comparison_screen.dart` (10)، `super_admin_screen.dart` (9)، `barcode_scanner_dialog.dart` (8). و`Colors.transparent` 25 مرة (مقبول) |
| `fontSize:` | 202 في 31 ملف | 3 أرقام حرفية بس، الباقي `M3FontSize.*`. **69 استخدام** لأحجام deprecated خارج المقياس |
| `FontWeight.*` | 624 في 58 ملف | w600: 181، w700: 152، **w800: 199، w900: 45** |
| `letterSpacing:` / `height:` مكتوبين | 13 / 97 | |
| `EdgeInsets.*` | 473 في 65 ملف | مقابل `EdgeInsetsDirectional` 46 في 21 ملف. أغلبها `symmetric`/`all` (متماثلة، آمنة في RTL). غير المتماثلة الفعلية: `EdgeInsets.only(left/right)` مرة، و`fromLTRB` 6 مرات، و`Alignment.centerLeft/Right` 3 مرات |
| `SizedBox(width/height: <رقم>)` | 656 في 46 ملف | **220 قيمة مش مضاعف 4** (2، 3، 5، 6، 10، 14، 18…). أكتر القيم: 8 (179)، 12 (113)، 4 (77)، 6 (74)، 2 (48)، 10 (51) |
| `M3Spacing.*` / `M3Shape.*` | 816 مرة في 58 ملف / 374 في 55 ملف | يعني التوكنز مستخدمة فعلًا، والنص الباقي أرقام حرفية |
| `Radius.circular(<رقم>)` | 11 في 8 ملفات | `BorderRadius.circular(<رقم>)` صفر (فيه اختبار بيمنعها) |
| `Duration(milliseconds:)` / `Curves.*` | 25 في 8 ملفات / 7 في 5 ملفات | باقي الحركة من `M3Motion` |
| `withOpacity(` | 279 في 30 ملف | deprecated، مقابل `withValues(alpha:)` 141. الأكتر في `upload_portal_screen` (33) و`cpfr_dashboard_screen` (25) |

### 1.4 الويدجتس المشتركة الموجودة (`lib/core/widgets`)

حوالي 40 ملف. الأهم:

- **الأزرار**: `m3_button.dart` (`M3Button`، `M3PageHeader`، `M3ActionItem`، `M3ActionButtonGroup` deprecated)، `m3_button_group.dart` (standard 12dp)، `m3_toolbar_button.dart` (شكل موحد 40dp StadiumBorder)، `archive_actions_group.dart`.
- **الاختيار والفلاتر**: `m3_segmented_button_group.dart` (غلاف رفيع على `SegmentedButton` الرسمي)، `m3_segment_label.dart`، `m3_filter_chip_group.dart`، `m3_chip_surface.dart`، `m3_menu_filter.dart`، `m3_dropdown.dart` (`DropdownMenu`)، `m3_divided_controls.dart`.
- **الحقول**: `m3_text_field.dart`، `m3_search_field.dart` (فيه `M3SearchFieldWidth` و`M3FlexWrap` لمقاس الـ placeholder، مش `SearchBar` كامل).
- **الحاويات والجداول**: `m3_card.dart`، `m3_tonal_surface.dart`، `m3_table_surface.dart`، `m3_data_table.dart` (56 سطر)، `table_scroll_container.dart` (568 سطر، أسهم + scrollbar + RTL)، `m3_table_text.dart`، `m3_wrap_text.dart`، `hyphenated_code_text.dart`.
- **الـ KPI والـ layout**: `kpi_card.dart`، `m3_summary_kpi_card.dart` (المرجع)، `m3_equal_height_grid.dart` (أعمدة 4/2/1 عند 960/580)، `m3_fill_layout.dart`، `m3_responsive_tab_bar.dart` (tab bar متصل مخصوص، مش `TabBar`)، `m3_section_title.dart`.
- **الحالات والتغذية الراجعة**: `m3_states.dart` (`M3EmptyState`، `M3LoadingState`، `M3SkeletonBox`، `M3ErrorState`، `M3ErrorBanner`)، `m3_feedback.dart` (Snackbars + حوار التكرار، **160 استخدام في 26 ملف**)، `m3_dialogs.dart` (`M3ConfirmDialog` بس).
- **أرقام ونصوص**: `atomic_numeric_text.dart`، `m3_status_tag.dart`، `app_icons.dart` (Rounded فقط، فيه اختبار).
- **أدوات الاختبار**: `lib/core/testing/test_semantics.dart` (`TestIds` و`TestSemantics`، 75 استخدام في 17 ملف).

### 1.5 الـ RTL

- الـ shell كله RTL دايمًا: `shellTextDirectionFor(...)` بترجّع `TextDirection.rtl` للغتين.
- `MaterialApp` من غير `Directionality` عام، واللغة الافتراضية **`Locale('en')`** (مع `ar` متاحة بـ `toggleAppLocale()`)، والمحتوى كله عربي. يعني `GlobalMaterialLocalizations` الإنجليزي هو اللي شغال (مثلًا `showDatePicker` في `cascading_filter_toolbar.dart`). مفيش `ar_EG` ولا Localizations بأرقام غربية.
- كل صفحة تقريبًا بتلف نفسها بـ `Directionality(textDirection: rtl)`: 63 استخدام `Directionality(` في 30 ملف، و99 استخدام `TextDirection.*` في 44 ملف. وفي أماكن بتفرض `ltr` (شريط التابات، أسماء الإنجليزي، الأكواد).
- عزل الأرقام واللاتيني داخل العربي بـ Unicode isolates (LRI/PDI) يدويًا في `bidi_text.dart` و`CurrencyFormatter` (59 استخدام لـ `ltrIsolate` أو `\u2066`)، بدل `Bidi.ltr()` اللي الدليل بيقترحها. أيقونات الاتجاه: `AppIcons.chevronEnd` وغيرها بـ `matchTextDirection` (فيه اختبار `rtl_directional_test.dart`).
- الأيقونات الاتجاهية والـ rail: الـ sidebar على اليمين. الـ Rail/Sidebar مبنيين يدوي (`desktop_sidebar.dart`، `narrow_sidebar.dart`) مش `NavigationRail`.

### 1.6 الخطوط

- `app_theme.dart` بيستدعي `GoogleFonts.cairoTextTheme()` (مع try/catch للـ offline وللاختبارات). **مفيش Cairo في `pubspec.yaml`**؛ الـ assets فيها `NotoSansSymbols2-Arrows.ttf` بس (fallback لـ ▲ ▼ وعوازل bidi).
- `web/index.html` فيه `preconnect` + `<link>` لـ Google Fonts (Cairo بأوزان 400-800). ده مش بيفيد CanvasKit، لأن الـ google_fonts package هو اللي بيجيب الخط بـ HTTP وقت التشغيل.
- الاختبارات بتحمّل Cairo حقيقي من `test/fonts/Cairo-Variable.ttf` (`test/support/real_fonts.dart`) عشان قياسات النص العربي تطلع صح.
- الأرقام الجدولية (tabular figures): 5 استخدامات متفرقة بس لـ `FontFeature`، مش معمّمة.
- مقياس الخطوط الرسمي M3 (15 نمط) موجود في `app_theme.dart` بأحجام الدليل، **لكن** بارتفاعات سطر لاتينية فقط، وبأوزان `titleMedium/Small = w500` من غير الأنماط المؤكدة.

### 1.7 الـ Dark mode والـ Accessibility

- `AppTheme.dark(...)` موجود، لكن `main.dart` مثبّت `themeMode: ThemeMode.light`، وكل شاشة بتتلف بـ `Theme(data: AppTheme.light(...))` (6 مواضع). يعني الغامق **مش متجرّب** على أي شاشة.
- `app_shell.dart` مثبّت `Brightness.dark` لأيقونات status bar على compact.
- مفيش مستويات التباين الثلاثة (standard/medium/high) ولا `dynamic_color`. دعم النص الكبير (`textScaler`) وتقليل الحركة (`disableAnimations`) شبه معدوم (استخدامات متفرقة جوه widgets مشتركة).
- الـ semantics: `TestSemantics` + Playwright بيشغّل `?semantics=1`. اتسجّل في `main.dart` إن فرض الـ semantics دايمًا كان بيبلع ضغطات الماوس على sidebar (Pricing → Compare)، فاتقفل وبقى opt-in.

### 1.8 الأرقام والفلوس

- `CurrencyFormatter` (`core/utils/currency_formatter.dart`): `formatEGP(double)` بـ `NumberFormat('#,##0.00','en_US')`، `formatCompactEGP` (K/M بـ word joiner)، `formatSignedPct`، `formatMarginEGP`… **401 استخدام في 34 ملف**. أرقام غربية، فاصل آلاف بفاصلة، "ج.م" بعد الرقم، السالب بعلامة U+2212 جوه LRI…PDI.
- **الفلوس بتتعامل كـ `double` مش قروش صحيحة** (الباك إند بيرجّع أرقام عشرية). `NumberFormat` مباشر في `product_master_screen.dart` و`pm_catalog_table.dart` (بيتجاوز `CurrencyFormatter`). مفيش `MoneyText` ويدجت.
- التواريخ: `AppDateFormat` (`yyyy-MM-dd`). عزل الجمع العربي: `arabic_plural.dart`.

### 1.9 الاختبارات (علاقتها بالتغيير)

- مفيش `matchesGoldenFile` في أي مكان. اللي بيحمي الشكل: `text_style_snapshot_test.dart` + `test/snapshots/*.txt` (11 ملف نصي بالـ TextStyle المحسوب لـ Executive وSell-In/Out)، واختبارات "fit" عند 1280 و1024 (`*_fit_1280_test`، `*_m3_*_test`، `live_*`)، واختبارات `shots` بتكتب PNG لما متغيّر بيئة يتحدد (مش مقارنة).
- **اختبارات بتفرض قواعد المصدر**: `m3_conventions_test.dart` (ممنوع `DropdownButton`، `BorderRadius.circular` الحرفي، `fontSize` الحرفي، `Color(0x…)` برّه الـ allowlist، `TextStyle(fontSize:)` برّه الـ theme مع **allowlist قديمة لعدد من الملفات الكبيرة**)، `m3_theme_test.dart` (بتثبّت مقياس المسافات 8dp، Duration tokens، الـ shape scale)، `button_shapes_f1_test.dart` (كل تحكم 40dp full-round والـ chips 8dp)، `bundled_font_glyph_coverage_test.dart`.
- `navigation_destinations_test` و`nav_semantics_uniqueness_test` بيفترضوا وجود الـ Drawer على compact.

---

## 2. خريطة المطابقة: الدليل مقابل التطبيق

الحالات: **موجود** (يكفي بتعديلات بسيطة)، **جزئي**، **ناقص**، **مش منطبق** (مش مناسب لداشبورد بيانات).

### 2.1 الأسس (Foundations)

| ID | العنصر | الموجود في التطبيق (ملف) | الحالة | المطلوب |
| --- | --- | --- | --- | --- |
| F-01 | أدوار الألوان ومستويات التباين | `core/theme/app_theme.dart` (`fromSeed` tonalSpot) | جزئي | الأدوار موجودة. ناقص: `TashilContrast` (standard/medium/high) وتوصيله بإعداد النظام، واختبار تباين لكل زوج على غرار `color_test.dart` |
| F-02 | مصادر الألوان | `core/theme/m3_color_roles.dart` (`TenantBrandSeeds`) | جزئي | الـ seed لكل شركة موجود وده بيقابل "ثابت، لون المحل". **قرار**: الدليل seed تسهيل `#0B6E4F`، والتطبيق seed الـ tenant (`#35A211` لـ Adeco). نحافظ على seed الـ tenant ونتعامل مع الدليل كـ default لما مفيش tenant. الـ dynamic color مش منطبق على الويب |
| F-03 | ألوان من المحتوى | — | مش منطبق | مفيش صور أصناف في الداشبورد. ممكن نفكر فيه لشعار الشركة لاحقًا، مش أولوية |
| F-04 | الألوان الدلالية | `m3_status_colors.dart` + `m3_palette.dart` | جزئي | الفكرة موجودة (success/warning/info + containers). المطلوب: توحيد المصدرين (`M3Palette` الثابت و`M3StatusColors` المشتق) في مصدر واحد، وتطابق قيم الدليل (`success #2E7D32`، `warning #B26A00`؛ عندنا warning seed `#F9A825`)، ودمج `M3AccentRoles` (25 دور) في أدوار دلالية أقل، ونقل ألوان السلاسل (Carrefour…) لـ ThemeExtension مستقل |
| F-05 | الخطوط | `app_theme.dart`، `m3_typography.dart`، `m3_text_variants.dart` | جزئي | أحجام الـ scale صح. ناقص: ارتفاع السطر العربي (+7%)، الأنماط المؤكدة (`TashilType.emphasized`)، حد أقصى للوزن 700، أرقام جدولية على مستوى الـ theme، دمج Cairo في الـ assets، وإلغاء `M3FontSize` والـ `M3TextVariants` المهجورة |
| F-06 | الأشكال | `core/theme/m3_shape.dart` | موجود | نفس قيم الدليل + قيم زيادة (20/32/48). نعمل alias `TashilRadius` ونقرر نشيل الزيادة. تنضيف 11 `Radius.circular` حرفي |
| F-07 | نقاط التوقف | `core/layout/window_size_classes.dart` | جزئي | الحدود (600/840/1200/1600) نفسها. الفروق: عندنا 12 عمود من 840 والدليل 8 (expanded)، هوامش 32/64 عندنا والدليل 24 للكل. وفيه breakpoints محلية متفرقة (768 في OOS، 580 في الجداول، 960/580 في KPI grid) لازم تتوحد |
| F-08 | الـ Panes والتقسيم | — | جزئي / مش منطبق | `PaneLayout` مش لازم كمكوّن عام. الـ master-detail بتاع Compare وProduct Match ممكن يستفيد منه في expanded+. قرار مؤجل لما نوصل لصفحة Compare |
| F-09 | الهيكل: الأشرطة والـ Rails | `features/navigation/presentation/app_shell.dart`، `desktop_sidebar.dart`، `narrow_sidebar.dart`، `nav_catalog.dart` | جزئي | الفروق الكبيرة: Drawer على compact (ممنوع)، rail عرضه 80 (الدليل 96)، sidebar بعرض 250 من 840 (الدليل Rail مطوي لحد 1199 وممدود 240+ من 1200). تفاصيل في قسم 5 |
| F-10 | الأعمدة والمساطر | `m3_equal_height_grid.dart` (`M3KpiGridColumns`) | جزئي | الـ grid الحالي بأعمدة مبنية على عرض المحتوى (960/580). نربطه بـ F-07 بدل أرقام ثابتة |
| F-11 | مقياس المسافات | `core/theme/m3_spacing.dart` | جزئي (متعارض) | الأسماء نفسها بقيم مختلفة: عندنا `xs=8, sm=16, md=24, lg=32` والدليل `xs=4, sm=8, md=12, lg=16, xl=24, xxl=32`. نعمل `TashilSpacing` بقيم الدليل ونعمل codemod من القديم للجديد: `xxs(4)→xs`، `xs(8)→sm`، `s12(12)→md`، `sm(16)→lg`، `md(24)→xl`، `lg(32)→xxl`. وقيم `xl(40)/xxl(48)/xxxl(64)/s2(2)` ملهاش مقابل، تتحدد حالة بحالة (غالبًا 40 → 32 أو 48 → `minTouch`) |
| F-12 | الكثافة | `visualDensity: standard` في الـ theme | ناقص | اختياري. الجداول الكبيرة (Sell-Out، Product Master، Upload) أولى بيه. نأجله لما التوكنز تثبت |
| F-13 | الاتجاه RTL | `main.dart`، `app_shell.dart`، `core/utils/bidi_text.dart`، `core/widgets/app_icons.dart` | جزئي | ناقص: لغة `ar_EG` فعلية، `Directionality` واحد على مستوى `MaterialApp` بدل 63 مكان، `Bidi.ltr()/auto()` بدل الـ isolates اليدوية (أو الإبقاء عليها بقرار واضح)، وتحويل الـ `EdgeInsets` غير المتماثلة لـ `EdgeInsetsDirectional` |
| F-14 | طول السطر 40-60 حرف | `M3ContentBoundary` (maxWidth غير مفعّل) | مش منطبق (أغلبه) | داشبورد بيانات بعرض كامل. ينطبق على الـ dialogs الطويلة وكروت الشرح (مثل AI summary في الداشبورد وOOS) |
| F-15 | الحركة: Springs | — | ناقص | `TashilSpring`. استخدامها الواقعي عندنا: `ButtonGroup`، فتح الـ rail، وتبديل التابات. مش لازم في الجداول والرسوم |
| F-16 | الحركة: Easing والمدة | `core/theme/m3_motion.dart` | موجود | نفس الـ tokens تقريبًا. ناقص `TashilMotion.scaled(context, d)` لاحترام "إيقاف الحركة"، وتحويل 25 `Duration(milliseconds:)` و7 `Curves.*` لـ tokens |
| F-17 | أنماط الانتقال | `M3FadeThroughSwitcher`، `M3SharedAxisPageTransitionsBuilder` | جزئي | مبنية يدويًا من غير حزمة `animations`. نقرر: نكمل بالمبني يدويًا (أقل dependencies) أو نضيف `animations` |
| F-18 | إمكانية الوصول والكتابة | `core/testing/test_semantics.dart`، `docs/SEMANTICS_TEST_IDS.md` | جزئي | ناقص: فحص النص 200%، تقليل الحركة، قواعد الكتابة (مفيش نقطة بعد جملة واحدة، "هل أنت متأكد؟"…) كـ lint يدوي للـ copy. الـ copy بتاع الواجهة فيه خليط عربي/إنجليزي في تسميات التنقل (مقصود: الـ section عربي والعناصر إنجليزي) |
| F-19 | أهداف اللمس 48/56 | `app_theme.dart` (`minimumSize 64x40` + `MaterialTapTargetSize.padded`) | جزئي | الأزرار 40dp بهدف لمس 48. على الويب بالماوس 44 مقبول حسب الدليل. زرار 56 للـ POS مش منطبق. نراجع المخالفات في جداول وأيقونات `visualDensity.compact` (app_shell compact) |
| F-20 | الفلوس والأرقام | `core/utils/currency_formatter.dart` | جزئي | الأرقام الغربية وفاصل الآلاف موجودين. الفلوس `double` مش قروش صحيحة (قرار منفصل مع الباك إند، **مش في نطاق التبنّي**). المطلوب: `MoneyText` ويدجت فوق `CurrencyFormatter`، وإيقاف `NumberFormat` المباشر (4 مواضع في Product Master)، وأرقام جدولية |

### 2.2 المكونات (Components)

| ID | المكون | الموجود (ملف) | الحالة | المطلوب |
| --- | --- | --- | --- | --- |
| C-01 | الأزرار | `m3_button.dart`، `m3_toolbar_button.dart`، button themes في `app_theme.dart` | موجود | محاذاة مع قاعدة "رئيسي واحد في الشاشة" وتوحيد استخدام `M3Button` بدل `FilledButton/OutlinedButton.icon` الخام (حوالي 100 استخدام خام) |
| C-02 | أزرار الأيقونات | `IconButton` (67 استخدام) | جزئي | فحص `tooltip` على كل استخدام |
| C-03 / C-04 | FAB / Extended FAB | `floatingActionButtonTheme` بس | مش منطبق | مفيش FAB في داشبورد ديسكتوب |
| C-05 | FAB menu | — | مش منطبق | |
| C-06 | مجموعات الأزرار | `m3_button_group.dart` (standard)، `m3_segmented_button_group.dart` | جزئي | الـ standard موجود. **الـ connected ناقص**. وفيه 26 ذكر لـ `SegmentedButton` (16 ملف) لازم يتحوّلوا لـ connected ButtonGroup. **ملاحظة**: `M3SegmentedButtonGroup` نفسه غلاف على `SegmentedButton` الرسمي، يعني مش بديل |
| C-07 | شريط الأدوات العائم | — | مش منطبق | |
| C-08 | حقول النص | `m3_text_field.dart`، `inputDecorationTheme` | جزئي | الـ theme outlined فعلًا. فيه `TextField` خام جنب `M3TextField`، وصفحة الـ login بحقول underline وhint بدل label. المطلوب `TashilTextField` + `FormColumn` + `RequiredFieldsNote` وحالات error/read-only |
| C-09 | البحث | `m3_search_field.dart` (مقاس الـ placeholder بس) + `TextField` خام | جزئي | نبني `TashilSearch` outlined بسيط (من غير overlay كامل). مهم: Enter يشغّل البحث (قارئ الباركود موجود في Sell-Out) |
| C-10 | القوائم المنسدلة | `m3_dropdown.dart` (`DropdownMenu`)، `m3_menu_filter.dart` (`MenuAnchor`) | موجود | `groupedMenuChildren` (فجوات وحذف أخير) مش لازم. نتأكد إن `DropdownMenu` الخام (في dialogs Trade Marketing) يتحول لـ `M3Dropdown` |
| C-11 | الشرايح | `m3_chip_surface.dart`، `m3_filter_chip_group.dart`، `m3_status_tag.dart` | جزئي | **`ChoiceChip` (حوالي 10) ممنوع**، و`ActionChip` (7) و`Chip` (11) يحتاجوا مراجعة. الشرايح للعرض بس (حالة) لازم تبقى `StatusTag` مش chips. `MenuFilterChip`/`InputChipField` مش مطلوبين حاليًا |
| C-12 | Checkbox / Radio / Switch | الرسمي (2 Checkbox، 2 SwitchListTile) | موجود | استخدام قليل، مفيش شغل |
| C-13 | المنزلق | `Slider` (2 استخدام) | جزئي | يكفي الرسمي حاليًا. `RangeSlider` لفلتر السعر لو اتطلب |
| C-14 | اختيار التاريخ | `showDatePicker` (2 في `cascading_filter_toolbar.dart`) | جزئي | `DateField` (كتابة + تقويم) ولوكاليزيشن بأرقام غربية. المرتبط بـ F-13 |
| C-15 | اختيار الوقت | — | مش منطبق | |
| C-16 | حقول التمرير | — | مش منطبق | |
| C-17 | شريط التنقل السفلي | `NavigationBar` في `app_shell.dart` (5 وجهات) | جزئي | 4 وجهات + "More" بتفتح bottom sheet. الدليل: 3-5 وجهات، يستخبى مع الـ scroll، ارتفاع 64. نتأكد مع المنتج إن compact أولوية فعلًا (الـ README بيقول "Desktop-First") |
| C-18 | Navigation rail | `narrow_sidebar.dart` (80dp مخصص)، `desktop_sidebar.dart` (250dp مخصص) | جزئي | نتحول لـ `TashilNavigationRail` مطوي 96 وممدود 240+ ونحافظ على الأقسام (`NavSectionLabel`) والـ badge (`AppNavItem.badgeCount`) |
| C-19 | التنقل المتكيف | `app_shell.dart` | جزئي | `AdaptiveNavigationScaffold` يحلّ محل الفروع الثلاثة اليدوية في `build()`. لازم يحافظ على الـ `Stack` بتاع الـ hit-test (مرتبط بمشكلة semantics) |
| C-20 | التابات | `m3_responsive_tab_bar.dart` (مخصص، بشكل segmented)، `TabBar` في Product Master | جزئي | الدليل بيقول التابات الرسمية. التابات عندنا 4 في Sell-Out/Sell-In/CPFR، 3 في Product Master/Trade Marketing، 2 في Compare. قرار تصميمي: نبدّل بـ `TabBar` الرسمي أو نعتمد الشكل الحالي كاستثناء موثّق |
| C-21 | Top app bar | `AppBar` على compact فقط، و`M3PageHeader` للصفحات | جزئي | `M3PageHeader` (عنوان + وصف + أفعال) هو الأساس على الديسكتوب. يتبقى مطابقته مع `Title Large` |
| C-22 | الكروت | `m3_card.dart` (filled/outlined/elevated)، `cardTheme` | موجود | استبدال `Card(` الخام (حوالي 220 ذكر لـ `Card(`/`M3Card(`، بيشمل كروت KPI) بـ `M3Card` حسب الحاجة. 336 `Container(` فيها كروت يدوية، أغلبها مقبول |
| C-23 | القوائم | `ListTile` (21) | موجود | |
| C-24 | جدول البيانات | `m3_data_table.dart` (56 سطر)، `table_scroll_container.dart`، `m3_table_surface.dart`، `m3_table_text.dart`؛ و`DataTable(` خام (27 في 15 ملف)، و`virtualized_sku_table.dart` مخصص (1,431 سطر) | جزئي | **أهم نقطة لداشبورد**. الدليل بيقول `DataTable` في scroll أفقي للتقارير بس. محتاجين `TashilDataTable` أغنى: رأس ثابت، محاذاة أرقام، sort، pagination، density، RTL scroll. وجداول Pricing/Compare/CPFR/Sell-Out/Upload تتحول عليه |
| C-25 | الشارات | `AppNavItem.badgeCount` + `Badge` في الـ sidebar | جزئي | `badgeTheme` موجود. يتحقق منه في `nav_catalog` (OOS = 3 ثابتة حاليًا، تحتاج بيانات حقيقية، مش شغل DS) |
| C-26 | الفواصل | `Divider` (46)، `VerticalDivider` (6)، `dividerTheme` | موجود | `TashilDividerInset` مش مهم |
| C-27 | الحوارات | `m3_dialogs.dart` (`M3ConfirmDialog` بس)، `dialogTheme`؛ و`showDialog` (50 في 28 ملف)، `AlertDialog(` (42) | جزئي | `showTashilDialog` (fade+scale، قواعد الأزرار والعنوان) + `FormDialog` + `showChoiceDialog`. أغلب الحوارات تحتاج تحويل |
| C-28 | الورقة السفلية | `showModalBottomSheet` (1، "More" في `app_shell.dart`) + `bottomSheetTheme` | موجود (قليل) | |
| C-29 | الورقة الجانبية | — | ناقص | مفيد على الويب لتفاصيل الصف (Target Detail، Product Match، Audit logs). اختياري، مرحلة متأخرة |
| C-30 | Snackbar | `m3_feedback.dart` (`M3Feedback`، 160 استخدام)، `snackBarTheme` | موجود | تحويل 15 `SnackBar(` خام في 3 ملفات (Compare، Product Master `pm_catalog_table`، Sell-Out) لـ `M3Feedback`. ومراجعة النصوص (فعل واحد، "تراجع" مش "إلغاء") |
| C-31 | مؤشر التحميل | `M3LoadingState`، `M3SkeletonBox`، `CircularProgressIndicator` (47 في 31 ملف) | جزئي | `DelayedLoadingIndicator` (أقل من 200ms مفيش حاجة) و`LoadingIndicator` Expressive (يعتمد على الحزمة، شوف المخاطر). الـ skeletons موجودة وكويسة، نكمل عليها |
| C-32 | مؤشرات التقدم | `LinearProgressIndicator` (19) | موجود | قاعدة "أكتر من 5 ثواني أو التقدم معروف" مطبّقة في الرفع (`AiAnalysisProgressCard`) |
| C-33 | التلميحات | `Tooltip(` (60 استخدام، `tooltipTheme`) | موجود (Plain) | `RichTooltip` مش ضروري |
| C-34 | اللافتة | `M3ErrorBanner` (`MaterialBanner`)، `MaterialBanner` مباشر في Trade Marketing | جزئي | توحيد على `M3ErrorBanner` أو `TashilBanner` |

### 2.3 مكونات تسهيل الخاصة بنقطة البيع (P) والـ Expressive

| ID | المكوّن | المقابل في التطبيق | الحالة | ملاحظة |
| --- | --- | --- | --- | --- |
| P-01 | `ProductTile` | صفوف جدول Product Master (`pm_catalog_table.dart`) | مش منطبق | شكل مختلف (جدول، مش قائمة بصورة وزرار إضافة). نقتبس القاعدة (Wrap للسعر والشارة) بس |
| P-02 | `StockBadge` | `M3StatusTag`، `TargetStatusPill`، شريط severity في OOS | جزئي | نوحّد على `StatusTag` واحد بأدوار success/warning/error. `SyncStatusLabel` مش منطبق |
| P-03 | `CartLine` / `CheckoutBar` / `QtyStepper` | — | مش منطبق | |
| P-04 | `NumericKeypad` | — | مش منطبق | |
| P-05 | `ReceiptPreview` (طابعة حرارية 384 نقطة) | `ExcelExportService` (تقارير HTML للطباعة) | مش منطبق | مفيش إيصالات. التصدير Excel/CSV/Print تقارير عادية |
| P-06 | `EmptyState` | `M3EmptyState` في `m3_states.dart` | موجود لكن قليل الاستخدام | مستخدم في 4 ملفات بس. أغلب الشاشات عندها `_buildEmptyState` مخصص (OOS، Compare، Sell-In derived targets…) |
| — | `MoneyText` | `CurrencyFormatter` (نصوص) | ناقص | ويدجت فوق الـ formatter الحالي، مش قروش |
| — | Expressive: `ButtonGroup`، `FabMenu`، `LoadingIndicator`، side sheets، `RichTooltip`، `TashilToolbar`، `PaneDragHandle`، `ScrollField`، `ScrollTimePicker` | — | الأول والـ LoadingIndicator والـ side sheet مفيدين؛ الباقي مش منطبق | الباقي (FabMenu، Toolbar، ScrollField، TimePicker، PaneDragHandle) ملوش استخدام في داشبورد |
| — | Playground (8 تابات) | مفيش | ناقص | شوف المرحلة 0.10 |

---

## 3. الصفحات والـ Routes

الحجم تقدير تقني مش زمني: **S** (تغييرات محدودة في ملف واحد أو اتنين، أغلبها استبدال مكونات)، **M** (تغييرات في عدة أقسام بنفس الصفحة أو في ويدجتس فرعية)، **L** (ملف كبير متعدد التابات أو الحوارات، أو تأثير واسع على اختبارات موجودة).

الأعمدة: `Slug` هو الـ path بعد `/{tenant}`. عدد الأسطر هو حجم ملف الشاشة الرئيسي (مش المشتقات).

### 3.1 صفحات الـ shell (13 route)

| # | Path | الشاشة (أسطر) | أهم الويدجتس المستخدمة | تغييرات نظام التصميم المطلوبة | الحجم |
| --- | --- | --- | --- | --- | --- |
| 0 | `/{tenant}` (و`/dashboard` غير مستخدمة كـ URL) | `ExecutiveScreen` (747) + `market_share_section` (2,032) + `pareto_category_section` (1,559) + `sellout_trend_chart` (1,069) + `chain_share_pie` (292) + `bento_kpi_grid` | `M3PageHeader`، `M3MenuFilter` ×3، `SegmentedButton` ×3 (فترة/ربع)، `M3SummaryKpiCard`، `CustomPaint` ×4 (الترند)، `Table` (مش DataTable) في market share، `FilterChip` ×3 في Pareto | `SegmentedButton`→ connected `ButtonGroup`؛ `FilterChip` → `M3FilterChipGroup`؛ `market_share_section` الجدول والـ empty/loading على المكونات المشتركة؛ ألوان السلاسل من ThemeExtension؛ تقليل `FontWeight` (46) و`SizedBox` (69)؛ تحقق dark للـ `CustomPaint` (الألوان جايه من الـ theme فكويس) | **L** |
| 1 | `/sell-out` | `SellOutExplorerScreen` (3,702) + `cascading_filter_toolbar` (801) + `virtualized_sku_table` (1,431) + `target_management_panel` (1,948 مشترك مع Sell-In) | 4 تابات (`M3ResponsiveTabBar`)، KPI grid، فلاتر متتالية، `DataTable` ×5 وجدول افتراضي، `ChoiceChip` ×4 (margin/growth)، `TextField` خام، `showDatePicker`، باركود | `ChoiceChip`→`FilterChip`/`ButtonGroup`؛ `virtualized_sku_table`: 25 لون hex → أدوار دلالية + `SegmentedButton` → `ButtonGroup`؛ `TextField` خام → `TashilSearch`؛ `FontWeight` 33؛ `DateField` ولوكاليزيشن `ar_EG` | **L** |
| 2 | `/sell-in` | `SellInExplorerScreen` (4,323، **أكبر شاشة**) + `sell_in_price_waterfall_card` (466) + `sell_in_derived_targets_view` (1,489) | 4 تابات، KPI، `DataTable` ×7 مع server pagination، `ChoiceChip` ×2، `Colors.*` 28 مرة (أعلى ملف في التطبيق)، شريط waterfall | إزالة `Colors.*` (28) لصالح الأدوار؛ `ChoiceChip`→`ButtonGroup`؛ `FontWeight` 55 و`fontSize` 19؛ `_buildEmptyState` → `M3EmptyState`؛ banners | **L** |
| 3 | `/returns` | `SellInReturnsScreen` (563) + `returns_heatmap_matrix` (570) + `returns_monthly_chart` (148) + `returns_top_products_table` (141) | KPI grid، `SegmentedButton` ×1 (قيمة/نسبة)، `M3Dropdown` ×5، heatmap بـ `Color.lerp` + `M3StatusColors`، جدول `Table` | `SegmentedButton`→`ButtonGroup`؛ spacing tokens؛ empty state لـ "مفيش بيانات شهرية". **أنسب صفحة pilot** (أقل ديون: صفر hex وصفر `Colors.*`) | **S** |
| 4 | `/oos` | `OOSDashboardScreen` (1,834) | KPI ×5، بطاقة Gemini، بانر نقص الماركات، فلاتر + `TextField` خام، `SegmentedButton` ×1 (كروت/مصفوفة)، `FilterChip` للماركات، `DataTable`، `AlertDialog` (طلب شراء طارئ)، breakpoint محلي 768 | `SegmentedButton`→`ButtonGroup`؛ `FilterChip`→`M3FilterChipGroup`؛ `TextField`→`TashilSearch`؛ الحوار → `showTashilDialog`؛ `M3Palette.warning` → دور دلالي؛ 12 `fontSize` → `textTheme`؛ breakpoint 768→600 (يحتاج مراجعة تصميم لأن الشاشات الصغيرة ما بتتجرّبش) | **M** |
| 5 | `/store-matrix` | `StoreMatrixScreen` (1,784) | فلاتر ×3 + بحث، `_filterTab` (أزرار يدوية) للمنطقة/الفئة، KPI ×3، `DataTable` + كروت compact، ألوان السلاسل من `M3Palette` | `_filterTab` → connected `ButtonGroup`؛ `TextField`→`TashilSearch`؛ `DataTable`→`TashilDataTable`؛ ألوان السلاسل من الـ ThemeExtension؛ `withOpacity` (8) | **M** |
| 6 | `/pricing` | `PricingComplianceScreen` (2,132) | صفحة واحدة بدون تابات: KPI ×4، `M3SegmentedButtonGroup` ×2، `FilterChip` للفئات، `DataTable` + كروت <580، قسم أثر الأسعار، `Dialog.fullscreen` بتفتح `ProductMasterScreen` | segmented→`ButtonGroup`؛ `FilterChip` الخام → المجموعة المشتركة؛ الـ `Dialog.fullscreen` → `FormDialog` (أو صفحة، قرار تصميمي)؛ 12 `fontSize` و17 `FontWeight`؛ empty state | **M** |
| 7 | `/compare` | `CompetitorComparisonScreen` (3,678) + `competitor_suggestions_review` (789) + `competitor_ai_picks_row` (246) + `chart_callout_layout` (71) | تابين، KPI مخصص (`_buildKpiCard` موازي لـ `M3SummaryKpiCard`)، master–detail، `CustomPaint` ×3 مع `Colors.white` ×10، `FilterChip` للخط الزمني، `AlertDialog` ×2، `SnackBar` خام ×6 جنب `M3Feedback` | `Colors.white` في الـ painter → أدوار الـ surface (خطر dark عالي)؛ 6 `SnackBar` → `M3Feedback`؛ 61 `FontWeight` و15 `fontSize`؛ `_buildKpiCard` → `M3SummaryKpiCard`؛ حوارات؛ `fromLTRB`؛ master–detail ممكن يبقى Pane | **L** |
| 8 | `/trade-marketing` | `TradeMarketingRoiScreen` (2,663) + `trade_marketing_models` (707) + `roi_lift` | 3 تابات، `DataTable` ×4، `LinearProgressIndicator`، `MaterialBanner`، 4 حوارات فيها `DropdownMenu` خام، `Colors.grey`، `Color(0x…)` ×3 في الموديل (ألوان الفئات) | حوارات → `showTashilDialog` و`M3Dropdown`؛ `MaterialBanner` → `TashilBanner`؛ 24 `fontSize` و37 `FontWeight`؛ ألوان الفئات من الـ palette الدلالي/chart palette | **L** |
| 9 | `/cpfr` | `CPFRDashboardScreen` (2,693) + `cpfr_models` (1,102) | رأس بـ `M3ButtonGroup`، بطاقة رفع Sell-In، فلاتر `M3Dropdown`، 4 تابات، `DataTable` ×6، شرايح حالة، `showDialog` ×1 | 38 `FontWeight` و10 `fontSize`، 25 `withOpacity`، 16 `EdgeInsets` و40 `SizedBox`؛ شرايح الحالة → `StatusTag`؛ الجداول → `TashilDataTable`؛ تفكيك الملف (2.7k سطر) | **L** |
| 10 | `/upload` (مخفي من القوائم، `showInMenu:false`) | `UploadPortalScreen` (2,884) + 7 ويدجتس (`ai_analysis_progress_card` 767، `sell_in_upload_target` 386، `upload_checks` 221، `dropzone_file_picker` 192، `register_chain_dialog` 180…) | سياق الشركة/الفترة، dropzone، قائمة فحص قبل الرفع، تقدم AI، جدول شذوذ، أرشيف بـ `DataTable`، 4 حوارات، `withOpacity` ×33 | حوارات (4+) → `showTashilDialog`؛ 31 `EdgeInsets` و37 `SizedBox`؛ 33 `FontWeight`؛ `Colors.*` ×11؛ حالات dropzone من أدوار الـ theme؛ stepper/progress بمواصفات الدليل (C-31/32) | **L** |
| 11 | `/product-master` | `ProductMasterScreen` (1,874) + `pm_catalog_table` (719) + `chain_discount_profiles_card` (613) | `NestedScrollView` + `TabBar` (3 تابات)، بحث `TextField` خام، `FilterChip` ×3، جدول بـ sliver + pagination، رفع/أرشيف، حوارات SKU، `SnackBar` خام ×3، `NumberFormat` مباشر ×4 | بحث → `TashilSearch`؛ `FilterChip` → مجموعة مشتركة؛ `SnackBar` → `M3Feedback`؛ `NumberFormat` → `MoneyText`/`CurrencyFormatter`؛ حوارات؛ 15+ `FontWeight` و7 `fontSize` (على الـ allowlist القديمة) | **L** |
| 12 | `/data-errors` | `DataQualityScreen` (1,120) | `M3PageHeader` + `M3ButtonGroup`، KPI، بحث `M3SearchField`، فلاتر، `M3ChipSurface`، `DataTable` ×2، polling | أقرب صفحة لمطابقة الدليل. تغييرات: حوار تغيير الحالة، empty/loading، الجدول → `TashilDataTable` | **M** |

### 3.2 صفحات خارج الـ shell أو بتتفتح بـ push/in-panel

| الصفحة | Path / طريقة الوصول | الملف (أسطر) | أهم الويدجتس | تغييرات مطلوبة | الحجم |
| --- | --- | --- | --- | --- | --- |
| Shell نفسه (التنقل) | كل الصفحات | `app_shell.dart` (811)، `desktop_sidebar.dart` (268)، `narrow_sidebar.dart` (220)، `nav_catalog.dart` (362) | sidebar/rail/`NavigationDrawer`/`NavigationBar`/bottom sheet "More" | شيل Drawer، rail مطوي 96 وممدود 240+ من 1200، tokens بدل أرقام (12، 28، 250، 80)، `Brightness.dark` من الـ theme، تحديث `navigation_destinations_test` و`nav_semantics_uniqueness_test` | **L** |
| Not Found | `/{tenant}/{slug مجهول}` | `not_found_page.dart` (45) | `M3EmptyState` + `M3Button` | قاعدة الكتابة فقط | **S** |
| Login الشركات | `/` و`/{tenant}` | `tenant_login_screen.dart` (765) | `TextFormField` بخط underline وhint، `Checkbox`، حركة دخول، `fontSize` ×15، `fontFamily:'Cairo'` مباشر | حقول outlined بـ label ونجمة للمطلوب (`TashilTextField`)؛ إزالة `TextStyle`/`fontFamily` الحرفي؛ حركة بـ tokens؛ `ar_EG` | **L** |
| Login السوبر أدمن | `/admin` (بوابة) | `super_admin_login_screen.dart` (464) | outlined fields، `M3ActionButtonGroup`، شارات أمان يدوية | الشارات → `StatusTag`/`FilterChip`؛ spacing | **M** |
| لوحة السوبر أدمن | `/admin` | `super_admin_screen.dart` (1,733) + `audit_logs_panel.dart` (1,002) + `system_version_card.dart` (103) | CRUD شركات، `ChoiceChip` ×2، `Colors.*` ×9 (white)، 4 حوارات، `M3SegmentedButtonGroup` في الـ audit، قائمة paginated | `ChoiceChip`→`FilterChip`؛ `Colors.white` → on-colors؛ حوارات؛ segmented→`ButtonGroup`؛ 22 `FontWeight` في الـ audit | **L** |
| حوار الملف الشخصي | من الـ shell | `user_profile_dialog.dart` (782) | `AlertDialog`، `M3ActionButtonGroup`، حقول، اختيار شخصية RBAC، `AuditLogsPanel` | `FormDialog`، persona → `FilterChip`، حقول outlined | **L** |
| Forgot password / Security guard | حوار / wrapper | `forgot_password_dialog.dart` (63)، `security_guard.dart` (118) | `AlertDialog`، `Card` | `showTashilDialog`، `withOpacity` | **S** |
| Product Match Review | `Navigator.push` من `/data-errors` (`dq_product_match_review`) | `product_match_review_screen.dart` (608) | `Scaffold`+`AppBar`، `SegmentedButton`، checkboxes، 3 `AlertDialog`، `Card` | `ButtonGroup`، `showTashilDialog`، `M3EmptyState`/`M3ErrorState`، `M3SummaryKpiCard` للمؤشرات | **M** |
| Pending Customers | push من Errors وSell-In (حوار الحجر) وUpload | `pending_customers_screen.dart` (417) | `SegmentedButton`، بحث، `Card.outlined`، 3 حوارات، `Chip` | `TashilSearch`، `ButtonGroup`، `showTashilDialog`، `StatusTag` بدل `Chip` | **M** |
| Sell-In Assist | push من `/data-errors` (`dq_sellin_assist`) | `sellin_assist_screen.dart` (341) | `SegmentedButton`، `Chip`، بانر، حوار | نفس نمط Product Match | **M** |
| Target Detail | **داخل** `TargetManagementPanel` (بتحل محله، مش route) | `target_detail_page.dart` (1,396) | تابات `M3SegmentedButtonGroup`، `CustomPaint` تراكمي، `DataTable`، كروت شهرية | segmented→`ButtonGroup`؛ ألوان الـ painter؛ تحقق dark | **M** |
| Target Breakdown / Share Wizard / Barcode | حوارات | `target_breakdown_dialog.dart` (768)، `share_target_wizard.dart` (905)، `barcode_scanner_dialog.dart` (487) | `Dialog`، wizard بـ 3 خطوات (stepper مخصص)، محاكاة كاميرا بألوان ثابتة | `FormDialog`؛ wizard بمواصفات الدليل؛ الباركود: ألوان inverse-surface وtokens للحركة | **M** / **M** / **S** |
| Arabic Q&A | **غير موصّلة** (`ArabicQaScreen` مش مستخدمة برّه فولدرها، اختبارات بس) | `arabic_qa_screen.dart` (173) | `AppBar`، `ActionChip`، `TextField`، `Card` | قرار منتج: تتوصّل بـ route ولا تتشال. لو اتوصّلت: `TashilSearch` وchips بدل `ActionChip` | **M** (لو اتوصّلت) |

### 3.3 تلخيص الأحجام

| الحجم | الصفحات |
| --- | --- |
| **S** | Returns، Not Found، Forgot password، Security guard، Barcode scanner |
| **M** | OOS، Store Matrix، Pricing، Errors، Super-admin login، Product Match، Pending Customers، Sell-In Assist، Target Detail، Target Breakdown، Share Wizard، (Arabic Q&A لو اتوصّلت) |
| **L** | Dashboard، Sell-Out، Sell-In، Compare، Trade Marketing، CPFR، Upload، Product Master، Shell/Navigation، Tenant login، Super-admin dashboard، User profile dialog |

---

## 4. الترتيب المقترح

### Phase 0: الأسس (من غير تغيير بصري قدر الإمكان)

> **حالة التنفيذ:** Phase 0 اتنفّذ جزئيًا، التفاصيل وحالة كل بند في [`phase0-foundations.md`](phase0-foundations.md).

الهدف: نبني الـ tokens والـ theme الجداد **جنب** القديم، ونوصّلهم بحيث الشاشات القديمة تفضل شغالة. كل خطوة PR لوحدها وتعدّي `flutter analyze` و`flutter test`.

| # | الشغل | ملاحظات |
| --- | --- | --- |
| 0.1 | `lib/core/design/tokens.dart`: `TashilSpacing` (قيم الدليل)، `TashilRadius`، `TashilSizes` (minTouch 48/44 للماوس، thumbnail…)، وألوان دلالية | **مفيش اسم `M3Spacing` بقيم جديدة**. نسيب `M3Spacing` القديمة deprecated لحد ما الـ codemod يخلص (القيم متعارضة) |
| 0.2 | خريطة codemod للمسافات: `M3Spacing.{xxs→xs, xs→sm, s12→md, sm→lg, md→xl, lg→xxl}` + قواعد لـ `xl(40)`/`xxl(48)`/`xxxl(64)`/`s2` | سكريبت يتشغّل على ملفات بعد ملفات مع مراجعة. اختبار `m3_theme_test` للـ 8dp scale لازم يتعدّل عمدًا |
| 0.3 | `color_schemes.dart` + دمج `M3Palette` و`M3StatusColors` و`M3AccentRoles` في `TashilSemanticColors` (success/warning/info/error + containers) + `TashilChartColors` منفصلة. seed الـ tenant يفضل المدخل | اختبار تباين لكل زوج. ممكن نعمل alias قديم → جديد |
| 0.4 | `typography.dart`: ارتفاع سطر عربي +7%، `TashilType.emphasized`، حد أقصى وزن 700، أرقام جدولية، وإحلال `M3FontSize`/`M3TextVariants` | **هنا `test/snapshots/*.txt` هتتغير عمدًا**: نعيد تسجيلها في نفس الـ PR وبمراجعة للفرق |
| 0.5 | دمج Cairo في `assets/fonts/cairo/` + `GoogleFonts.config.allowRuntimeFetching = false` (أو إزالة `google_fonts`) + شيل `<link>` Google Fonts من `web/index.html` | قياس حجم الـ bundle وزمن أول رسم قبل/بعد (قسم المخاطر) |
| 0.6 | `motion.dart`: Springs (`TashilSpring`) + `TashilMotion.scaled(context, d)` + تحويل الـ `Duration`/`Curves` الحرفية (25/7) | |
| 0.7 | `layout.dart`: توحيد breakpoints (حدود الدليل) + أعمدة/هوامش + `TashilDensity` اختياري، وتوحيد الـ breakpoints المحلية (768، 580، 960) | تعديل `window_size_classes_test` |
| 0.8 | RTL على مستوى التطبيق: `Locale('ar','EG')` + `WesternDigitsMaterialLocalizations` + `Directionality` عام + `bidi.dart` (`Bidi.ltr/auto`) | **ده أخطر بند في Phase 0** لأنه بيغير سلوك كل `showDatePicker` والـ localizations. ممكن نأجله لما الصفحات تخلص |
| 0.9 | `app_theme.dart` يتحول لـ `TashilTheme.light/dark(seed)`، ونشغّل `ThemeMode` من إعداد المستخدم، ونشيل `Theme(AppTheme.light)` المتكرر (6 مواضع) | الغامق يفضل مخفي (flag) لحد ما الصفحات تتراجع |
| 0.10 | **Playground اختياري**: `lib/main_playground.dart` (نقطة دخول منفصلة، `flutter run -d chrome -t lib/main_playground.dart`) + `lib/features/playground/` بتابات الدليل التمانية (اللي ينطبق منها) | **مش route في الإنتاج** (عشان ما ندخلش شاشة داخلية في الـ build المنشور). تفيد كمرجع بصري وكأساس لاختبارات الـ overflow على 360/1280 والـ dark |
| 0.11 | قواعد حماية جديدة: توسيع `m3_conventions_test` (ممنوع `SegmentedButton`، `ChoiceChip`، `NavigationDrawer`، `Colors.*` غير transparent، `fontSize` حرفي، `FontWeight.w800/w900`، `EdgeInsets` غير الـ directional) **بـ allowlist لكل ملف بيتقلّص مع كل صفحة** | بتمنع الرجوع للوراء من غير ما توقف الشغل |

### Phase 1: المكونات المشتركة

الترتيب حسب عدد الاستخدامات وأثره:

1. `TashilButtonGroup` (standard + connected) يحلّ محل `SegmentedButton`/`M3SegmentedButtonGroup`/`M3ActionButtonGroup`.
2. `TashilFilterChipGroup` + `StatusTag` (يحل `ChoiceChip`/`Chip`/`ActionChip`).
3. `showTashilDialog` + `FormDialog` + `showChoiceDialog` (يحل 50 `showDialog` / 42 `AlertDialog`).
4. `TashilTextField` + `FormColumn` + `TashilSearch` (+ `DateField`).
5. `TashilEmptyState` (يتبني على `M3EmptyState`) وتعميمه، `TashilBanner`.
6. `MoneyText` فوق `CurrencyFormatter`.
7. `TashilDataTable` (الأثقل: رأس ثابت، sort، pagination، density، محاذاة أرقام، RTL scroll، dark).
8. `M3Feedback` → تعديل نصوص وقواعد الدليل (الـ API يفضل).

### Phase 2: الـ Shell والتنقل

`AdaptiveNavigationScaffold` + `TashilNavigationRail` (مطوي/ممدود) + شريط سفلي بدون Drawer. بنعمله **قبل** الصفحات لأن كل صفحة بتتعرض جواه، وأي فرق في العرض (96 بدل 80، 240 بدل 250) بيأثر على اختبارات الـ fit.

### Phase 3: الصفحات واحدة واحدة

| الترتيب | الصفحة | السبب |
| --- | --- | --- |
| 1 | **Returns** (S) | أنضف صفحة (صفر hex، صفر `Colors.*`)، فيها `SegmentedButton` واحد. pilot مثالي لاختبار codemod المسافات والـ `ButtonGroup` |
| 2 | **Errors** + Product Match + Pending Customers + Sell-In Assist | الأربعة بيرتبطوا ببعض (push من Errors)، وفيها نفس نمط `SegmentedButton`/`AlertDialog`/`Chip`، فبنتعلم مرة |
| 3 | **Store Matrix**، ثم **OOS** | نمط متكرر (فلتر segmented، بحث، chips، حوار)، ملف واحد لكل صفحة، وبيبنوا نمط للـ `TashilDataTable` |
| 4 | **Dashboard** | أول شاشة بتتفتح، فيها الرسوم (`CustomPaint`) وأول اختبار حقيقي للـ dark والألوان الدلالية. نقسمها: أولًا التحكمات (`SegmentedButton`/`FilterChip`)، بعدين `market_share_section` |
| 5 | **Pricing** | بعد Returns، Pricing هي أنضف صفحة كبيرة، وبتأكد الجداول والـ chips |
| 6 | **Sell-Out** ثم **Sell-In** (ومعاهم Targets) | أكبر مساحة وأكتر استخدام. بنبدأ بـ `SellTableFilterChips` (ChoiceChip → مجموعة مشتركة، تأثير على الصفحتين)، بعدين `virtualized_sku_table` (الألوان)، بعدين تمرير الـ typography مع `text_style_snapshot_test` كحارس |
| 7 | **Product Master** | بتتعمل بعد الـ `TashilSearch`/`TashilDataTable`/`MoneyText`. Pricing بتفتحها في `Dialog.fullscreen`، فنتأكد منها بعد Pricing |
| 8 | **CPFR** | تقل الـ typography وتفكيك الملف، بعد ما `TashilDataTable` يثبت |
| 9 | **Trade Marketing** ثم **Compare** | الأعقد (حوارات كتير، painters، `Colors.white`، SnackBars مختلطة). آخر ما نوصلهم لأن التوكنز والمكونات تكون ثابتة |
| 10 | **Upload** | حساسة (بتكتب بيانات) وفيها اختبارات كتير وPlaywright (`sellout-upload-preview`). بنأجّلها لحد ما المكونات تثبت، ومن غير تغيير سلوك |
| 11 | **Auth + Super Admin + User profile** | login آخر لأن الـ `ar_EG` والحقول outlined بتأثر على e2e (`login-smoke.spec.ts`). Super admin معزول ولا يخص المستخدم العادي، فأولويته أقل |
| 12 | **Arabic Q&A** | بعد قرار منتج (توصيل أو حذف) |

**التحقق في كل PR**: `flutter analyze` + `flutter test` + (للصفحات اللي ليها Playwright) `e2e`، وتقليص الـ allowlist بتاعة `m3_conventions_test` بتاعة الصفحة، ولقطات شاشة قبل/بعد على 1280 و1024 فاتح (والغامق بعد ما نشغّله).

---

## 5. المخاطر

| المخاطرة | الأثر | التخفيف |
| --- | --- | --- |
| **كود الـ POS مش في الريبو** | الدليل بيوصف `ButtonGroup`، `FabMenu`، `LoadingIndicator`، `DataTable`… كأنها جاهزة في `tashil_erp`، لكن عندنا الوصف بس | نطلب من صاحب الـ POS إما نسخة `lib/core/design` ونقلها، أو نكتب النسخة من الوصف (خطر انحراف بين المشروعين). **قرار قبل Phase 1**: هل نشارك الكود (package مشترك) ولا نكرره؟ |
| **اعتماد الدليل على `package:material_ui` ^1.1.0** | التطبيق على `flutter/material.dart` وFlutter 3.41.2. مش متأكدين إن الحزمة الجديدة متوافقة مع إصدار الـ CI وبتحتاج تغيير كل الـ imports | نجرّب في فرع تجريبي قبل ما نلتزم. لو مش متوافقة نبني الـ Expressive اللي محتاجينه فقط (`ButtonGroup`، `LoadingIndicator`) فوق الويدجتس الرسمية |
| **مقياس المسافات متعارض** | استبدال بالاسم بيكسر الشاشات من غير ما يبان (نفس الاسم، رقم تاني) | codemod بخريطة صريحة + اسم جديد (`TashilSpacing`) + مراجعة بصرية. نمنع استخدام `M3Spacing` الجديد بقيم مغايرة |
| **اختبارات semantics والـ Playwright** | التطبيق بيعتمد على `TestSemantics` ومعرّفات `nav-*`، `login-*`، `sellout-*`… (أكثر من 75 استخدام). أي ويدجت جديدة (`ButtonGroup`، `FilterChipGroup`، الـ rail) لازم تحتفظ بالمعرّفات وبقاعدة "معرّف واحد لكل وجهة" (`nav_semantics_uniqueness_test`). حذف الـ Drawer هيكسر اختبارات compact | نحط `TestSemantics` جوه الويدجتس المشتركة نفسها. نحدّث `docs/SEMANTICS_TEST_IDS.md` مع كل PR. نفضل نشغّل `e2e` على كل PR بيلمس الـ shell أو الفلاتر. **ما نفرضش `ensureSemantics()` دايمًا**: ده بيبلع ضغطات الماوس (مشكلة Pricing→Compare السابقة) |
| **Goldens مش موجودة** | مفيش شبكة أمان بصرية، والتغيير في الـ typography/المسافات ممكن يعدّي من غير ما نلاحظ | (أ) نبني Playground + اختبارات overflow على 360/1280. (ب) نسجّل golden لشاشات مختارة بخط Cairo الحقيقي (`test/support/real_fonts.dart`) بس **على Linux CI فقط** لأن الـ rendering بيختلف بين الأنظمة. (ج) `text_style_snapshot_test` بنسجّله عمدًا في Phase 0.4 وبعدها يفضل حارس |
| **Overflow من ارتفاع السطر العربي (+7%) والنص الكبير** | عندنا اختبارات fit دقيقة عند 1280/1024 (KPI، header، segmented). زيادة 7% في الارتفاع هتكسر بعضها. والدليل نفسه معترف إن النص 200% بيعمل overflow في 6 من 8 تابات | نطبّق على Phase 0 مع تشغيل كل اختبارات الـ fit، ونعدّل الأحجام الثابتة (`M3SummaryKpiStyle`، ارتفاع الصفوف) |
| **الأداء** | `M3EqualHeightGrid` بيعمل layout مرتين، الجداول الافتراضية (`virtualized_sku_table`، اختبار `virtualized_table_perf_test`)، وـ`CustomPaint` الكبيرة. Springs على كل صف (ButtonGroup في الجداول) وـ`ThemeExtension` أكبر ممكن يزوّد rebuild. و`AnimatedSwitcher` على الـ shell كله | قياس قبل/بعد على الصفحات الثقيلة (Sell-In بـ server pagination، Compare)، وـSprings للـ controls الصغيرة بس. نحافظ على `virtualized_table_perf_test` كحارس |
| **تحميل الخط العربي على الويب** | الحالي: Cairo بيتجاب وقت التشغيل من Google Fonts، فأول رسم ممكن يكون بخط بديل (FOUT) أو يفشل أوفلاين. الدمج بيحلّ ده لكن بيزوّد حجم التحميل (الخط variable، الحجم لازم يتقاس). وCanvasKit مش بيستخدم خطوط النظام، فمفيش fallback عربي لو الخط ما اتحمّلش | دمج Cairo في الـ assets، وقياس زمن الـ first paint وحجم الـ bundle قبل/بعد. نتأكد إن `NotoSansSymbols2` (▲ ▼، عوازل bidi) يفضل fallback (`bundled_font_glyph_coverage_test` يحرسه). الدليل بيحذّر إن Cairo ما فيهوش ✓ ✕ ← |
| **تفعيل الـ dark mode** | الـ theme الغامق موجود لكن مش متجرّب. فيه `Colors.white`/hex ثابتة (Compare painter، `virtualized_sku_table`، الباركود، شعار الشركة، أفاتار السوبر أدمن) ولون `Brightness.dark` ثابت في الـ status bar | نفعّله بـ flag بعد Phase 3 للصفحات الرئيسية، وPlayground + لقطات dark أثناء الترحيل |
| **الـ locale `en` الافتراضي** | الانتقال لـ `ar_EG` بيغيّر كل الـ Material localizations (التواريخ، النصوص الداخلية) وممكن يأثر على اختبارات بتبحث عن نصوص إنجليزي | نعمله كـ PR مستقل (0.8)، ونراجع اختبارات e2e اللي بتعتمد على النصوص |
| **تحويل الفلوس لقروش صحيحة** (الدليل بيطلبها) | الباك إند بيرجّع `double`، وتغيير ده بيلمس `api_client.dart` (15 ألف سطر) والـ Go backend | **خارج نطاق التبنّي**. نكتفي بـ `MoneyText` فوق `CurrencyFormatter`، ونسجّله كقرار مفتوح |
| **الـ CI والنشر** | تغييرات `tashil_web/**` بتشغّل Flutter analyze/test (2 shards) وPlaywright smoke، وبتؤدي لـ deploy بعد النجاح على `main` | كل PR صغير وقابل للـ revert. مفيش لمس لـ `.github/workflows` ولا `backend-go/data`. نراقب مدة الـ CI (الحد 70 دقيقة للـ shard) لو زودنا اختبارات Playground |

### قرارات مفتوحة (محتاجة رد من Mohamed)

1. نشارك كود الـ design system مع الـ POS (package مشترك) ولا نكرره؟
2. seed الألوان: نفضل seed الـ tenant (`#35A211` لـ Adeco) ولا ندمج مع أخضر تسهيل (`#0B6E4F`)؟ (المقترح: tenant seed يفضل.)
3. التابات: نعتمد `TabBar` الرسمي ولا نثبّت `M3ResponsiveTabBar` كاستثناء موثّق؟
4. الـ compact (أقل من 600) أولوية فعلًا؟ ده بيحدد حجم شغل الـ NavigationBar وإزالة الـ Drawer.
5. `ArabicQaScreen`: نوصّلها بـ route ولا نشيلها؟
6. الـ dark mode ضمن النطاق الأول ولا نؤجله لبعد الصفحات؟
7. نضيف `animations` و`material_ui` و`dynamic_color` (الأخيرة مش منطبقة على الويب)، ولا نكتفي بالمبني يدويًا؟
