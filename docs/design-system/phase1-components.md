# Phase 1: المكونات المشتركة (تتبّع التنفيذ)

Phase 1 من [`adoption-plan.md`](adoption-plan.md) متقسّم على PRs متتالية. المكونات الجديدة في `lib/core/design/components/` وبتتعرض في تاب «المكونات» في الـ Playground. الأغلفة القديمة (`M3*`) بتفضل بنفس الـ API وبتفوّض للجديد، فالصفحات بتاخد التغيير من غير ما نلمسها.

| PR | المحتوى | الحالة |
| --- | --- | --- |
| 1a | `TashilConnectedButtonGroup` (بديل `SegmentedButton`)، `TashilButtonGroup` (standard)، `TashilFilterChipGroup`، `TashilStatusTag` | هذا الـ PR |
| 1b | حوارات وأوراق (`showTashilDialog`، `TashilFormDialog`، `showTashilChoiceDialog`، bottom/side sheet)، حالات فاضي/خطأ/تحميل/skeleton، `TashilBanner` | PR 1b |
| 1c | حقول (`TashilTextField`، `TashilSearch`، `DateField`)، كروت | لاحقًا |
| 1d | `TashilDataTable` وخلايا الأرقام و`MoneyText` | لاحقًا |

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
