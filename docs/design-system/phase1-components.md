# Phase 1: المكونات المشتركة (تتبّع التنفيذ)

Phase 1 من [`adoption-plan.md`](adoption-plan.md) متقسّم على PRs متتالية. المكونات الجديدة في `lib/core/design/components/` وبتتعرض في تاب «المكونات» في الـ Playground. الأغلفة القديمة (`M3*`) بتفضل بنفس الـ API وبتفوّض للجديد، فالصفحات بتاخد التغيير من غير ما نلمسها.

| PR | المحتوى | الحالة |
| --- | --- | --- |
| 1a | `TashilConnectedButtonGroup` (بديل `SegmentedButton`)، `TashilButtonGroup` (standard)، `TashilFilterChipGroup`، `TashilStatusTag` | هذا الـ PR |
| 1b | حوارات وأوراق (`showTashilDialog`، `TashilFormDialog`، `showTashilChoiceDialog`، bottom/side sheet)، حالات فاضي/خطأ/تحميل/skeleton، `TashilBanner` | PR 1b |
| 1c | حقول (`TashilTextField`، `TashilSearchField`، `TashilDateField`)، كروت (`TashilCard`) | PR 1c |
| 1d | `TashilDataTable` وخلايا الأرقام و`TashilMoneyText` | PR 1d |

## PR 1a

- **`TashilConnectedButtonGroup<T>`**: اختيار واحد من 2 إلى 5، فجوة 2dp، المختار `secondaryContainer`، الضغط والاختيار بيغيّروا الزوايا بـ `TashilSpring.fastSpatial` (فورًا لو "remove animations"). منطقة اللمس 48dp والمرسوم 40dp. لو العرض مش كفاية بيلف لصف تاني. `TashilConnectedShape.connected` هو شكل الدليل (زوايا داخلية 8dp)، و`pill` هو اللي بيستخدمه التطبيق (قرار F1: كل عنصر 40dp دايري بالكامل). `M3SegmentedButtonGroup` بقى بيفوّض له بـ `pill`.
- **`TashilButtonGroup`**: أفعال مرتبطة، 12dp بينهم، الزرار المضغوط بيتحوّل لـ 8dp. **مش متوصّل لحد دلوقتي**: `M3ButtonGroup` المستخدم في صفحات (منها OOS) ما اتلمسش.
- **`TashilFilterChipGroup`**: `FilterChip` فقط، 8dp بين الشرايح، التسمية من غير fade (ملاحظة Phase 0). `M3FilterChipGroup` بيفوّض له.
- **`TashilStatusTag`**: حالة للعرض بس (pill من غير إطار ولا touch)، ألوان من `TashilSemanticColors`، 24dp أو 32dp. اختبار بيثبّت 4.5:1 (7:1 في high) للتونات الخمسة في فاتح وغامق. **`M3StatusTag` ما اتغيّرش** لأن ألوانه ومقاسه (32dp) متأكد منهم اختبارات الداشبورد؛ بيتنقل مع صفحة الداشبورد.

### قرارات للمراجعة

1. الدليل بيقول زوايا داخلية 8dp لكن قرار F1 بيقول pill. التطبيق على `pill`، والدليل متاح في Playground.
2. شكل `SegmentedButton` القديم كان بيتمدد لعرض الحاوية كلها (مثلاً فلتر Pricing)، والجديد بياخد عرض محتواه.
3. `ChoiceChip` و`SegmentedButton` المباشرين في الصفحات لسه موجودين وبيتنقلوا في Phase 3 صفحة صفحة (OOS مستثناة).

## PR 1b

- **`showTashilDialog` / `TashilDialog`**: نقطة دخول واحدة، عرض أقصى 560dp، Esc والـ barrier بيقفلوا (`barrierDismissible: false` أثناء الحفظ). الجسم بيعمل scroll لو طويل.
- **`showTashilConfirmDialog`** (زرار التأكيد بيسمّي الفعل، و`danger` بيستخدم errorContainer)، **`showTashilChoiceDialog<T>`** (اختيار واحد من قايمة قصيرة، بدل `RadioListTile` المهمل)، **`TashilFormDialog`** (فورم + حفظ غير متزامن: الأزرار بتتعطل، spinner، الـ Esc متقفل، `formKey` للتحقق، `onSubmit` يرجّع true للإغلاق).
- **`showTashilBottomSheet`** (عرض أقصى 640dp، drag handle، safe area، لوحة المفاتيح) و**`showTashilSideSheet`** (من حافة النهاية، 360dp، حركة emphasized، fade لو reduced motion، وعلى compact بيبقى bottom sheet).
- **`TashilEmptyState` / `TashilErrorState` / `TashilLoadingState` / `TashilSkeleton`**: نفس شكل `M3*` بالظبط (أيقونة 48dp وفراغات من `TashilSpacing`) مع إضافة `liveRegion` للخطأ والتحميل. `M3EmptyState` و`M3ErrorState` و`M3LoadingState` و`M3SkeletonBox` و`M3ConfirmDialog` بيفوّضوا للجديد.
- **`TashilBanner`**: حالة مستمرة (success/warning/info/error) بألوان `TashilSemanticColors`، أيقونة افتراضية لكل tone، إجراء وإغلاق اختياريين، live region. `M3ErrorBanner` ما اتلمسش.

**مفيش تغيير مرئي** في الصفحات الحالية (اختبارات M3 كلها عدّت من غير تعديل). لسه 92 استدعاء `showDialog`/`AlertDialog` في الصفحات، وبيتنقلوا مع كل صفحة في Phase 3.

## PR 1c

- **`TashilTextField`**: `TextFormField` Outlined بتسمية دايمًا. `required` بيضيف ` *` للتسمية. الخطأ بيحل محل النص المساعد ومعاه أيقونة (مش اللون بس). `readOnly` بيكتب "للقراءة فقط". متعدد السطور بحد أقصى 4. `suffixText` للعملة، و`normalizeDigits` بيحوّل الأرقام العربي لغربي وإنت بتكتب، و`semanticsIdentifier`. حقل كلمة السر دايمًا سطر واحد.
- **`TashilFormColumn`** (فراغ 16dp وعرض أقصى 560dp) و**`TashilRequiredFieldsNote`**.
- **`TashilSearchField`**: على `SearchBar`، pill بخلفية `surfaceContainerHigh` وارتفاع 48dp على الأقل، زرار مسح، `onSubmitted` على Enter (قارئ الباركود بيبعت Enter)، و`onDebouncedChanged` للبحث أثناء الكتابة.
- **`TashilDateField`**: كتابة يوم/شهر/سنة (`dd/MM/yyyy`) بأرقام عربي أو غربي، مع زرار تقويم (`showDatePicker`)، ورفض التواريخ المستحيلة (31/02) وخارج النطاق برسالة واضحة.
- **`TashilCard`**: `filled` / `outlined` / `elevated` بزوايا 12dp وحشو 16dp. مع `onTap` بتبقى زرار كامل (ink + semantics). `M3Card` بيفوّض له بنفس المقاسات القديمة.

**مفيش تغيير مرئي** في الصفحات الحالية. `M3TextField` مالوش استخدامات فمش اتلمس. حقول `TextField`/`TextFormField` المباشرة في الصفحات بتتنقل في Phase 3.

## PR 1d

- **`TashilDataTable`** (C-24، للتقارير بس): `DataTable` بنفس الثيم داخل سطح outlined بزوايا 12dp وscroll أفقي (`TableScrollContainer`)، كثافة `comfortable` (48dp) أو `compact` (36 إلى 40dp، 40dp للهيدر). `emptyState` و`isLoading` اختياريين؛ من غيرهم الجدول الفاضي بيعرض الهيدر زي ما كان، فمفيش تغيير مرئي. `semanticsLabel` بيجمّع الجدول. `M3DataTable` بيفوّض له بنفس الأبعاد.
- **`TashilTableCells`**: `column` و`text` و`number` (أرقام جدولية، سطر واحد) و`money` و`status` (`TashilStatusTag`)، عشان كل الأعمدة تتفق على المحاذاة والأرقام. الافتراضي لسه **توسيط** (قاعدة الاتساق القديمة في Sell-Out/TM)، والمحاذاة تتغيّر بـ `align`. الدليل بيقول أرقام الأعمدة لليمين؛ ده قرار للمراجعة قبل Phase 3.
- **`TashilMoneyText`**: مبلغ EGP بأرقام جدولية على سطر واحد، العلامة السالبة بتفضل على يسار الأرقام في RTL (نفس `CurrencyFormatter`)، `fromPiastres` للقيم من الـ API، `negativeIsError` بيلوّن الخسارة، و`display: compact` للـ KPI.

**مفيش تغيير مرئي** في الصفحات الحالية. الجداول المباشرة بـ `DataTable` (Sell-Out وPricing وData Quality وغيرها) و`AtomicNumericText` بيتنقلوا في Phase 3 صفحة صفحة. لسه مأجّل: قواعد نص `M3Feedback` (وزن w600 في السناك بار) هتتعالج مع شريط الإشعارات.

## TashilLineChart (رسم خطي)

مكوّن الـ playground الوحيد للرسوم الخطية (`lib/core/design/components/tashil_line_chart.dart`). الريبو مفيهوش `fl_chart` فالرسم `CustomPainter` زي باقي الرسوم، وكل لون من `ColorScheme` (`TashilChartTone`: `emphasis` للموضوع، `reference` للمتوسط، و`a`–`f` للباقي) وكل مسافة وخط من الـ tokens، فتغيير الثيم بيغيّر كل الرسوم. 

- **الاستخدام**: `TashilLineChart(categories, series, semanticsLabel, valueLabel, axisCaption)`. كل `TashilChartSeries` ليه `id` و`label` و`points` بنفس عدد الفئات و`tone` و`emphasized` (خط أتخن) و`dashed` (متقطّع). `TashilChartPoint(value, details: [...])` والقيمة `null` (`TashilChartPoint.gap`) بتقطع الخط: **الفجوة مش صفر أبدًا**. `TashilChartCard(title, subtitle, child)` هو الإطار (`TashilCard`).
- **RTL**: الفئات (الشهور) بتتقري من اليمين لليسار والمحور الرأسي على اليمين، وبيرجع للعكس في LTR. التسميات والـ legend عربي.
- **اللون مش لوحده**: كل خط ليه شكل علامة مختلف (دايرة، مربع، معين، مثلث، ×، حلقة، +) وأدكو/المتوسط بالسُمك والتقطيع.
- **التفاعل**: hover/لمس على فئة بيطلّع tooltip (`tashil_chart_tooltip`) فيه الفئة وقيمة كل خط ومعاها `details` (مثلًا سعر العبوة والكمية والمؤشر).
- **الوصول**: `Semantics` بملخّص نصي (آخر قيمة لكل خط)، وزر «عرض كجدول» (`showTableToggle`) بيبدّل الرسم بـ `TashilDataTable` فيه نفس الأرقام.
- **الاختبارات**: `tashil_line_chart_test.dart` (widget: الفجوات، RTL/LTR، الـ tooltip، الجدول البديل، الـ semantics) وgoldens `test/goldens/tashil_line_chart_{rtl,ltr}.png`.
- **أول استخدام**: لوحة صنف «مقارنة المنافسين» (`compare_sku_panel.dart`): سعر الكيلو/اللتر شهر بشهر.
