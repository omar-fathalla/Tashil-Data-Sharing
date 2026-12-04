# تدقيق بوابة مدير النظام وصفحة «استهلاك الذكاء الاصطناعي»

> هذه الوثيقة هي نص التدقيق ومقترح إعادة التصميم كما اعتُمد قبل التنفيذ. لم تُحفظ النسخة الأصلية في المستودع، فأُعيد إنشاؤها هنا كما هي.
>
> **تعديل معتمد على المقترح (من تصميم Figma):** الجداول الثلاثة مكدّسة بعرض كامل فوق بعضها على سطح المكتب بدل الصف الثنائي في القسم 4.2، وعلى الجوال (`< 600px`) مبدّل من 3 تبويبات (`الشركات` | `النماذج` | `سجل الأسئلة`). مواصفات الجداول المنفَّذة: عرض ثابت لكل عمود، محاذاة العنوان مثل قيمه (الأرقام في نهاية السطر بأرقام متساوية العرض، والنص في بدايته، والحالات في المنتصف)، حشوة خلية `16px`، صفوف `56px`، ورأس `48px` بخلفية مستقلة، وصف «الإجمالي» مميّز في جدولي الشركات والنماذج.

## 1. ملخص تنفيذي ومنهجية الفحص

### منهجية التحقق والالتقاط المحلي (Release Web Build + Mocked API)
1. **قراءة الكود الكامل** للواجهة الأمامية والواجهة الخلفية ونظام التصميم:
   - شاشات بوابة مدير النظام وملفاتها: `tashil_web/lib/main.dart`، `tashil_web/lib/core/security/zero_trust_digest.dart`، `tashil_web/lib/features/auth/presentation/screens/super_admin_login_screen.dart`، `forgot_password_screen.dart`، `reset_password_screen.dart`، `tashil_web/lib/features/super_admin/presentation/screens/super_admin_screen.dart`، `system_version_card.dart`، `audit_logs_panel.dart`، `ai_usage_screen.dart`، `ai_usage_models.dart`، `ai_usage_repository.dart`.
   - مكونات نظام التصميم والاختبارات: `tashil_web/lib/core/design/*`، `tashil_web/lib/core/widgets/table_scroll_container.dart`، `m3_data_table.dart`، `m3_button.dart`، `m3_summary_kpi_card.dart`، `m3_states.dart`، `app_icons.dart`، `tashil_web/lib/core/utils/cairo_time.dart`، `tashil_web/test/m3_conventions_test.dart`، `docs/design-system/phase3-pages.md`، `docs/design-system/tashil-design-system-guide.md`.
   - الخادم الخلفي (`Go`): `backend-go/internal/handlers/ai_usage_handler.go`، `backend-go/internal/service/arabicqa/usage_summary.go`، `report_service.go`، `chat_anthropic.go`، `backend-go/internal/config/config.go`، `backend-go/cmd/server/main.go`.
2. **بناء نسخة Release محلية (`tashil_web/build/web`)** وتشغيلها عبر خادم محلي (`127.0.0.1`) مع **محاكاة كاملة للخادم الخلفي في المتصفح عبر Playwright** بدون أي استدعاءات خارجية، وباستخدام بيانات تجريبية موسومة بوضوح بـ `(مثال)` (تجاوز بصمة البريد في `main.dart.js` داخل الذاكرة فقط أثناء البث المحلي دون مسّ ملفات المستودع).
3. **التقاط ومراجعة بصرية كاملة** للقطات الشاشة (31 لقطة محفوظة في `/opt/cursor/artifacts/`):
   - صفحة `استهلاك الذكاء الاصطناعي` عند `1280x800` و`390x844` في ثلاث حالات: **الحالة الافتراضية**، **الحالة الفارغة**، و**حالة الصفوف الكثيرة** (مع تفعيل تحذير التبديل لـ Gemini واقتطاع السجلات).
   - جميع شاشات وحوارات بوابة مدير النظام الأخرى عند `1280x800` بالعربية (`admin-00` إلى `admin-10`).

### خلاصة الأسباب الجذرية لشكاوى المالك
شكوى المالك (*«الجداول مش منطقية، البيانات والأيقونات محطوطة غلط، عناوين الأعمدة والأعمدة نفسها مش متطابقة مع المحتوى، والنص مش متطبق صح»*) تطابق بدقة ما أثبتته اللقطات والكود:
1. **انزياح عناوين الأعمدة الرقمية عن خلاياها (`Critical`):** `ai_usage_screen.dart` يستخدم `_col(..., numeric: true)` عبر `M3DataTable`. يقوم `TableScrollContainer` بمحاذاة **عنوان العمود الرقمي** إلى `AlignmentDirectional.centerEnd` (أقصى **اليسار** في RTL)، بينما يقوم `DataTable` في Flutter بمحاذات **خلايا العمود الرقمي** إلى `Alignment.centerRight` (أقصى **اليمين** فيزيائياً حتى في RTL). النتيجة: في كل جدول يظهر العنوان في طرف والرقم في الطرف الآخر بفارق قد يتجاوز 140dp!
2. **انتكاس كامل عن نظام تصميم تسهيل (`Phase 3`):** أُضيفت الصفحة في PR `#280` بعد انتهاء Phase 3 باستخدام مكونات `M3*` المهجورة (`M3PageHeader`, `M3SummaryKpiCard`, `M3SectionTitle`, `M3Card`, `M3DataTable`, `M3Spacing`, `FontWeight.w900`) بدل مكونات الـ Playground المعتمدة (`TashilCard`, `TashilKpiCard`, `TashilDataTable`, `TashilTableCells`, `TashilBanner`, `TashilStatusTag`, `TashilSpacing`).
3. **تشوّهات النص ثنائي الاتجاه (BiDi) والأرقام والحوارات:** عكس ترتيب الوقت والتاريخ (`17:40 2026-12-04`)، عكس إدخال/إخراج الرموز (`1,640 / 18,420` مقابل رأس العمود `إدخال / إخراج`)، انفصال علامة `$` و`%` والأقواس (`(161.58$` و`200$` و`9.90$`)، وأسهم تصفّح مقلوبة في الجداول (`يمين ←` و`شمال →`) وأيقونة رجوع معكوسة (`←` في RTL).
4. **غياب الفلاتر والترتيب والصفحات وبعثرة التسلسل الهرمي:** 3 جداول متراصة بلا فرز أو إجماليات أو ترقيم صفحات أو بحث، إخفاء نص السؤال وزمن التنفيذ وحالة الاستعلام التفصيلية داخل `Tooltip` غير قابل للقراءة على الموبايل أو المسح السريع، وإظهار حقول `by_outcome` و`duration_ms` و`ai_calls` في استجابة الـ API دون عرضها في الواجهة.

---

## 2. تدقيق شاشات بوابة مدير النظام الأخرى (`admin-00` إلى `admin-10`)

قبل تفصيل صفحة `استهلاك الذكاء الاصطناعي`، كشف فحص بقية مسارات `/admin` عن الملاحظات التالية:

| الشاشة / الحوار | المرجع (`file:line` + اللقطة) | الملاحظة | الخطورة |
| :--- | :--- | :--- | :--- |
| بوابة الدخول عند الفتح المباشر لـ `/admin` | `tashil_web/lib/main.dart:27, 418-455` + `super_admin_login_screen.dart:153-380` · `admin-00-login-gate-cold-default.png`, `admin-01-login-gate.png` | المتغير `appLocaleNotifier` يبدأ بـ `Locale('en')`، و`SuperAdminLoginScreen` لا تمرر `onToggleLanguage` إلى `AuthSplitLayout` ولا تترجم نموذجها عند اختيار العربية؛ فتظهر البوابة عند الفتح المباشر بالإنجليزية LTR مع سطر وصف ورابط «نسيت كلمة المرور؟» بالعربية، وعند التحويل للعربية (`admin-01`) يصبح اللوح التسويقي عربيًا RTL بينما يبقى نموذج الدخول نفسه إنجليزيًا مختلطًا بالعربية (`Super Admin Security Gate`, `Zero-Trust Gate`, `Sign In`, `Portal`, `RLS Multi-Tenant Guard`). | **High** |
| شاشات استعادة وتعيين كلمة المرور | `forgot_password_screen.dart:180-295` · `admin-02-forgot-password.png`، `reset_password_screen.dart` · `admin-10-reset-password-link.png` | متسقة بصريًا بالعربية RTL وتوفر زر `English`، لكن في `admin-10-reset-password-link.png` ينقلب ترتيب النص في حقل كلمة المرور (`8 أحرف على الأقل` يظهر بصريًا `أحرف على الأقل 8` لعدم ضبط `TextAlign` أو عزل BiDi)، كما لا يزالان يستخدمان `M3Shape` و`CircularProgressIndicator` الخام. | **Low** |
| لوحة مدير النظام (`SuperAdminScreen`) — الهيدر وبطاقة الإصدار | `super_admin_screen.dart:199-279`، `system_version_card.dart:61-99` · `admin-03-dashboard-top.png` | 1) `SuperAdminScreen` لا تفرض `Directionality(textDirection: TextDirection.rtl)` فلو وصلها المدير عبر `/admin` تبقى LTR (عكس `AiUsageScreen`).<br>2) زر `تسجيل الخروج` ينكسر لسطر ثانٍ تحت أزرار الإجراءات في شاشة 1280px.<br>3) في `SystemVersionCard` يوجد تسمية إنجليزية `Release` وسط 4 تسميات عربية، وتنقلب القيمة `0.0.0-sample` إلى `sample-0.0.0` لغياب عزل LTR. | **Medium** |
| معالج شركة جديدة / تعديل شركة | `super_admin_screen.dart:930-1420` · `admin-05-new-company-wizard.png`, `admin-06-edit-company-dialog.png` | أسماء ألوان الهوية ما زالت بعلامات تجارية/إنجليزية ثابتة (`Adeco Green`, `Unilever Teal`, `Pepsi Crimson`, `Juhayna Emerald`, `Royal Indigo`, `Warm Amber`)؛ وفي `admin-05` شاشات ارتفاعها `800px` تضغط الحوار فتنقطع أزرار التأكيد أسفل التمرير الداخلي بدون مؤشر تمرير واضح، كما تنقلب علامة `.(Upload)` في النص الإرشادي. | **Medium** |
| نافذة كلمة المرور المؤقتة وحوار الحذف | `super_admin_screen.dart:138-144, 1621-1685` · `admin-07-reset-password-modal.png`, `admin-08-delete-company-confirm.png` | في `admin-07` تنعكس علامة `!` من نهاية كلمة المرور إلى بدايتها (`!SamplePass#2026`) لأن صندوق الكلمة لا يفرض `Directionality(textDirection: TextDirection.ltr)`؛ وفي `admin-08` لغة الحوار عامية حادة (`هتتحذف... ويتقفل`) مقابل فصحى بقية بوابة الإدارة (`سيتم توليد...`, `تحديث اسم الشركة`). | **Medium** |
| سجل التدقيق الأمني (`AuditLogsPanel`) | `audit_logs_panel.dart:1-120` · `admin-09-audit-logs.png` | بطاقات السجل تعرض حالات إنجليزية صرفة (`SUCCESS`, `FAILED`) وأدوارًا إنجليزية (`Vendor Admin`, `Chain KAM`, `Field Supervisor`) وجملة إنجليزية مكسورة الأسطر في سطر `#12` (`[Record` ثم `#7]`)، بدل استخدام `TashilDataTable` و`TashilStatusTag`. | **Low** |

> **ملاحظة هيكلية:** لا توجد صفحات إعدادات أو تبويبات أخرى داخل `SuperAdminScreen`؛ كل ما في `/admin` هو: بوابة الدخول، نسيت/إعادة تعيين كلمة المرور، لوحة الشركات وسجل التدقيق (مع نوافذ الإضافة والتعديل وإعادة كلمة المرور والحذف)، وصفحة `استهلاك الذكاء الاصطناعي`.

---

## 3. التدقيق التفصيلي لصفحة «استهلاك الذكاء الاصطناعي» (`AiUsageScreen`)

### أ. مخالفة نظام التصميم واختبارات الامتثال (`m3_conventions_test.dart` وPhase 3)

| # | المشكلة | المرجع (`file:line` + اللقطة) | لماذا هي مشكلة | الخطورة |
| :--- | :--- | :--- | :--- | :--- |
| A-1 | استخدام حزمة `M3*` المهجورة بالكامل بعد Phase 3 | `ai_usage_screen.dart:4-12, 107, 111, 123, 154, 159, 326-356, 371-400, 456, 505, 590, 621, 654, 699` · `ai-usage-default-1280-01-top.png` | تنص وثيقة `docs/design-system/phase3-pages.md:246` على عدم بقاء أي `M3Spacing.*` أو مكونات `M3*` القديمة في `lib/features/` (ما عدا OOS وPlayground). صفحة `AiUsageScreen` استعادت `M3PageHeader` و`M3ActionButtonGroup` و`M3SummaryKpiCard` و`M3SectionTitle` و`M3Card` و`M3DataTable` و`M3LoadingState` و`M3ErrorState` و`M3Spacing` و`M3Shape`. كما لا توجد قاعدة لـ `features/super_admin` في `tashil_web/test/m3_conventions_test.dart` تمنع هذه المخالفات. | **High** |
| A-2 | استخدام وزن خط `FontWeight.w900` الممنوع + عدم تساوي ارتفاع كروت الـ KPI | `m3_summary_kpi_card.dart:28` + `ai_usage_screen.dart:371-492` vs `typography.dart:75` · `ai-usage-default-1280-01-top.png` | يحدّد `TashilType.maxWeight = FontWeight.w700` أقصى وزن مسموح به، بينما `M3SummaryKpiCard` يفرض `w900` وارتفاعًا غير ثابت. لأن الكارت الثاني (`_RemainingCard`) مرسوم يدويًا وفيه `LinearProgressIndicator` وسطري شرح، أصبح ارتفاعه أطول بصريًا من أشقائه الثلاثة (`ai-usage-default-1280-01-top.png`) بدل الالتزام بـ `TashilKpiCard.minHeight = 138.0` و`TashilKpiCard.valueWidget` / `tag`. | **Medium** |
| A-3 | غياب الحشوة حول عنوان الجداول داخل `TableScrollContainer` | `tashil_data_table.dart:109` + `table_scroll_container.dart:243-258` · `ai-usage-default-1280-02-mid.png`, `ai-usage-default-390-02-kpis-chart.png` | عند وجود صفوف، يمرّر `TashilDataTable` معامل `padding: null` إلى `TableScrollContainer`، فيلتصق عنوان الجدول (`حسب الشركة`، `آخر الأسئلة`) بالحد الأيمن للإطار دون هامش (`0dp`)، بخلاف بطاقة الرسم البياني (`16dp`) وبخلاف حالة التحميل/الفراغ في `TashilDataTable:96` التي تضع `TashilSpacing.lg`. يظهر ذلك بوضوح خاصة عند `390px` حيث يلامس حرف `ح` في `حسب الشركة` إطار البطاقة مباشرة. | **Medium** |
| A-4 | لافتات التنبيه مرسومة يدويًا بدل `TashilBanner` | `ai_usage_screen.dart:319-358` vs `tashil_banner.dart:12-100` · `ai-usage-many-1280-01-top.png` | `_Notice` يعيد بناء `Container` بـ `M3Shape.radiusMd` وألوان `cs.errorContainer` فقط دون `liveRegion: true` لقارئ الشاشة، ودون دعم عنوان/إجراء، وبفجوة ضيقة (`4dp`) وبأيقونة `warning_amber_rounded` / `info_outline_rounded` بدل `TashilBanner` المعياري. | **Low** |
| A-5 | غياب حد عرض المحتوى (`maxWidth`) على الشاشات العريضة | `ai_usage_screen.dart:105-108` vs `super_admin_screen.dart:201` | `SuperAdminScreen` تستخدم `M3ContentBoundary` وهوامش `TashilSpacing.xl` (`24dp`)، بينما `AiUsageScreen` تمد الجدول والبطاقات على كامل عرض الشاشة بهامش `12dp` (`M3Spacing.md`)، ما يضخّم الفراغ الأفقي داخل الجداول ويفاقم تشتّت الأعمدة. | **Medium** |

---

### ب. بنية الجداول والمحاذاة والـ BiDi والترتيب (`Table UX`)

| # | المشكلة | المرجع (`file:line` + اللقطة) | لماذا هي مشكلة | الخطورة |
| :--- | :--- | :--- | :--- | :--- |
| B-1 | **تعارض حاد في محاذاة رؤوس الأعمدة الرقمية مقابل الخلايا في RTL** | `ai_usage_screen.dart:580-581` + `table_scroll_container.dart:481-486` + `/opt/flutter/.../data_table.dart:928, 999` · `ai-usage-default-1280-02-mid.png`, `ai-usage-many-1280-02-tenants.png`, `ai-usage-many-1280-03-models-recent.png` | لأن `_col(label, numeric: numeric)` يترك `headingRowAlignment = null`، يقوم `TableScrollContainer` بمحاذات الرأس عبر `AlignmentDirectional.centerEnd` (أي **أقصى اليسار** في RTL)، بينما `DataTable` في Flutter يحاذي خلايا `numeric: true` إلى `Alignment.centerRight` (أي **أقصى اليمين فيزيائياً**). في جدول `حسب الشركة` وجدول `حسب النموذج` (`ai-usage-many-1280-02-tenants.png`) ينفصل عنوان `الأسئلة` و`رموز الإدخال` و`رموز الإخراج` و`التكلفة` عن أرقامها بنحو `100–150dp` في عمود واحد؛ فتبدو كل قيمة وكأنها تابعة للعمود المجاور! (بخلاف `TashilTableCells.column` التي تستخدم `MainAxisAlignment.center` فتفعّل `centerCellsUnderCenteredHeadings`). | **Critical** |
| B-2 | **عمود مزدوج مكسور بالـ BiDi: `الرموز (إدخال / إخراج)`** | `ai_usage_screen.dart:663, 674` · `ai-usage-default-1280-02-mid.png`, `ai-usage-many-1280-03-models-recent.png` | دمج رقمين داخل خلية واحدة (`'${_int(r.inputTokens)} / ${_int(r.outputTokens)}'`) يُعكس بصريًا عبر خوارزمية BiDi: العنوان العربي يُقرأ من اليمين لليسار (`إدخال` يمين، `إخراج` يسار)، لكن القيمة `'18,420 / 1,640'` تُرسم كـ `1,640 / 18,420` (الإخراج على اليسار والإدخال على اليمين في قراءة RTL، لكن أي قارئ للأرقام LTR يظن أن `1,640` هو الإدخال و`18,420` هو الإخراج!). كما يجمع مقياسين مختلفَي التكلفة (الإخراج أغلى 5× من الإدخال: `$10` مقابل `$2` للمليون) ويمنع الفرز حسب كل منهما. | **High** |
| B-3 | **غياب `FontFeature.tabularFigures()` عن خلايا الأرقام** | `ai_usage_screen.dart:603-607, 636-640, 674-675` vs `tashil_data_table.dart:196-210` + `typography.dart:271` | استخدام `DataCell(Text(...))` مباشرة بدون `TashilTableCells.number` أو `TashilType.tabular` يجعل محاذاة الأرقام بين الصفوف عرضة للاختلاف في السماكة عند أي خط احتياطي. | **Medium** |
| B-4 | **فصل بيانات حيوية في الـ API وتجاهلها أو دفنها في `Tooltip`** | `ai_usage_models.dart:31, 180-212` + `ai_usage_screen.dart:676-681` · `ai-usage-default-1280-02-mid.png` | يعيد الـ backend ويُحلِّل الموديل الحقول: `questionPreview` (نص السؤال)، `status` (`ok`, `insufficient_data`, `refused`, `data_unavailable`)، `durationMs` (الزمن بالمللي ثانية)، `aiCalls` (عدد الاستدعاءات لكل سؤال)، `reportId`، وملخص `byOutcome`. في جدول `آخر الأسئلة`: 1) `questionPreview` و`status` مخفيّان تمامًا داخل `Tooltip` على كلمة `الحالة` فقط — يستحيل مسحه بصريًا أو فتحه باللمس على `390px`؛ 2) `durationMs` و`aiCalls` و`byOutcome` لا تُعرض في أي مكان بالشاشة رغم أنها أساسية لتفسير الأسئلة المكلفة أو البطيئة! | **High** |
| B-5 | **الاعتماد على معرّفات خام (`tenantId`, `userId`) بدل أسماء مفهومة** | `ai_usage_screen.dart:603, 671-672` + `usage_summary.go:202, 272` · `ai-usage-default-1280-02-mid.png`, `ai-usage-many-1280-03-models-recent.png` | يظهر `sample-company-01` و`usr-sample-alpha-01` كمعرّفات تقنية بدل اسم الشركة المقروء من قائمة الشركات (`displayName`) أو البريد/الاسم، ما يصعّب على المشرف تمييز الشركة أو المستخدم فورًا. | **Medium** |
| B-6 | **عدم وجود فرز (`onSort`)، ولا إجماليات (`Totals`)، ولا ترقيم/تحديد صفحات، ولا رأس ثابت** | `ai_usage_screen.dart:590-684` · `ai-usage-many-1280-02-tenants.png`, `ai-usage-many-1280-04-recent-bottom.png` | 1) لا يوجد أي عمود قابل للفرز في الجداول الثلاثة.<br>2) لا يوجد صف إجماليات في جدول الشركات أو النماذج للتحقق من مطابقة مجموع الشركات (`logged_spend_usd`) مع المبلغ الإجمالي (`month_spend_usd`).<br>3) عند عودة 50–200 سؤال في `recent` (`aiUsageDefaultRecent = 50`, `Max = 200`) تُرسم كلها في عمود واحد طويل بلا ترقيم صفحات أو زر «عرض المزيد»، وعند التمرير للأسفل (`ai-usage-many-1280-04-recent-bottom.png`) يختفي رأس الجدول تمامًا فيستحيل معرفة العمود! | **High** |
| B-7 | **أزرار التمرير `يمين ←` و`شمال →` مقلوبة وتظهر بلا داعٍ في 1280px** | `table_scroll_container.dart:206-226` · `ai-usage-default-1280-02-mid.png`, `ai-usage-default-390-02-kpis-chart.png` | في `ai-usage-default-1280-02-mid.png` تظهر لوحة `اسحب أو تحرك: يمين ← | شمال →` فوق جدول `آخر الأسئلة` رغم أن الجدول يناسب العرض بالكامل تقريبًا؛ والأخطر أن Flutter يعكس `Icons.arrow_forward_rounded` (في RTL يظهر `←`) مع كلمة `يمين`، ويعكس `Icons.arrow_back_rounded` (في RTL يظهر `→`) مع كلمة `شمال`! أي أن زر «يمين» يحمل سهمًا لليسار وزر «شمال» يحمل سهمًا لليمين! | **High** |

---

### ج. التسلسل الهرمي للمعلومات (KPIs مقابل الرسم والجداول)

| # | المشكلة | المرجع (`file:line` + اللقطة) | لماذا هي مشكلة | الخطورة |
| :--- | :--- | :--- | :--- | :--- |
| C-1 | **الخلط بين الـ Ledger ومجموع الأسئلة وعدم إبراز الميزانية ($200 وحد التحويل $180) بوضوح** | `ai_usage_screen.dart:371-492` + `usage_summary.go:280-299` · `ai-usage-default-1280-01-top.png`, `ai-usage-many-1280-01-top.png` | كارت `المتبقي من $200` يحشر 4 أرقام في سطرين مزدحمين (`مستهلك 9.2% · التحويل إلى Gemini عند $180 (متبقٍ $161.58)`)، بينما عندما `ledgerAvailable == true` ويختلف سجل الفوترة عن مجموع أسئلة الدردشة (`loggedSpendUsd` — مثلاً بسبب استهلاك آخر أو فرق تقريبي) لا يظهر الرقمان معًا للمقارنة. كما أن العنوان الفرعي للصفحة لا يوضح أن التكلفة المجمعة في الجداول تخص محادثة «اسأل بياناتك» فقط (`oos_chat_question_logs`) ولا تشمل استدعاءات Gemini في معالجة ملفات الرفع (`ingestion`) أو مطابقة الأصناف (`product_match`). | **Medium** |
| C-2 | **ترتيب الزمن في الرسم اليومي وتعارض التوقيت (`UTC` مقابل `القاهرة`)** | `ai_usage_screen.dart:511, 524-573, 657` · `ai-usage-default-1280-01-top.png`, `ai-usage-many-1280-01-top.png` | 1) الرسم البياني بعنوان `المصروف اليومي (بالدولار، بتوقيت UTC)` بينما جدول `آخر الأسئلة` عنوانه الفرعي `الوقت بتوقيت القاهرة` — سؤال أُجري الساعة 01:00 صباحًا بتوقيت القاهرة يظهر في اليوم *السابق* في الرسم!<br>2) الرسم المرسوم بـ `FractionallySizedBox` يفتقر لمحور `Y` وخطوط الشبكة وخط مرجعي (مثل متوسط الصرف اليومي أو حد $6/يوم للوصول لـ $180 شهريًا)، ويضع `الأعلى: $2.86` في منتصف محور `X` فتوحي كأنها قيمة اليوم الأوسط! ولا توجد آلية لمس لاختيار يوم معين على `390px` (الـ `Tooltip` يختفي باللمس أو يغطي الأعمدة كما ظهر في التجربة)، ولا يوجد زر `عرض كجدول` المعتمد في `TashilLineChart`. | **High** |
| C-3 | **توزيع النتائج (`byOutcome`) غائب تمامًا عن العرض** | `ai_usage_models.dart:31` + `usage_summary.go:196-200` | المشرف يحتاج معرفة نسبة النجاح مقابل التحويل لـ Gemini (`fallback`) مقابل الأخطاء (`error`) خلال الشهر في نظرة سريعة، ورغم وجود `data.byOutcome` في النموذج، لا يظهر أي مؤشر أو شريط ملخص له. | **Medium** |
| C-4 | **جدول النماذج يربك المشرف في الشهور العادية ويعرض تكلفة Gemini كـ `$0.00` بلا سياق** | `ai_usage_screen.dart:621-644` · `ai-usage-default-1280-02-mid.png` | العنوان مكتوب ثابتًا `حسب النموذج (Claude مقابل Gemini البديل)` حتى لو تم استخدام نموذج واحد أو كانت القائمة فارغة؛ كما تظهر تكلفة `gemini-3.8-flash` بقيمة `$0.00` بجانب `$18.42` بدون علامة «غير مسعّر» أو شارة توضيحية في الخلية نفسها (النص التوضيحي مدفون في أسفل الصفحة فقط). | **Medium** |
| C-5 | **تكرار غير مبرر بين `ملاحظة عن التكلفة` وبين القيم المعروضة + غياب التصفية** | `ai_usage_screen.dart:134-138, 690-725` | لا توجد أي فلاتر (شركة، نموذج، نتيجة/حالة، نطاق أيام أو بحث نصي)؛ وبالتالي إذا أراد المشرف العام الإجابة عن: «ما أغلى 5 أسئلة لشركة معينة هذا الشهر؟» أو «لماذا ظهرت أخطاء اليوم؟» فعليه تصفح كل الجداول يدويًا. | **High** |

---

### د. الأيقونات (`Icons`)

| # | المشكلة | المرجع (`file:line` + اللقطة) | لماذا هي مشكلة | الخطورة |
| :--- | :--- | :--- | :--- | :--- |
| D-1 | **أيقونة الرجوع تشير لليسار (`←`) في واجهة RTL** | `ai_usage_screen.dart:120` · `ai-usage-default-1280-01-top.png` | استخدمت الصفحة `Icons.arrow_forward_rounded` لزر `رجوع`! لأن أيقونة `arrow_forward_rounded` تحمل `matchTextDirection: true` فإنها تنعكس في RTL إلى سهم لليسار `←` (وهو اتجاه «الأمام» بالعربي)، بينما يجب أن يشير زر الرجوع لليمين `→` عبر `Icons.arrow_back_rounded` (أو أيقونة `AppIcons`). | **High** |
| D-2 | **أيقونات التصفح بين الشهور معكوسة مع الإتجاه أو مربكة بجانب الرقم `2026-12`** | `ai_usage_screen.dart:282-312` · `ai-usage-default-1280-01-top.png` | زر «الشهر السابق» على اليمين بأيقونة `>` وزر «الشهر التالي» على اليسار بأيقونة `<` يتفقان نظريًا مع السرد العربي (`السابق` يمين، `التالي` يسار)، لكن وضع المحدد معزولًا تحت خط الفاصل في مساحة فارغة وتكرار `2026-12` تحته بخط صغير يضعف ارتباطه البصري بأزرار `تحديث`، في حين يفضّل دليل تسهيل (`TashilButtonGroup` + `TashilConnectedButtonGroup`) دمج أدوات الفترة والتحديث داخل الهيدر أو بطاقة الفلاتر. | **Low** |
| D-3 | **تضارب أيقونات التنبيه والمعلومات مع `AppIcons` و`TashilBanner`** | `ai_usage_screen.dart:340-341, 706` vs `app_icons.dart:80-82` & `tashil_banner.dart:34-36` | تستخدم الصفحة `Icons.warning_amber_rounded` و`Icons.info_outline_rounded` بدل `Icons.warning_rounded` و`Icons.info_rounded` (`TashilBanner.defaultIcon` و`AppIcons.info`) وبعضها بدون حاوية متسقة مع `TashilKpiCard` (حيث يستعمل الكارت الثاني `_RemainingCard` أيقونة خنزير الادخار `savings_rounded` داخل مربع ملون مهجور من `M3SummaryKpiCard` بينما `TashilKpiCard` يضع أيقونة `20dp` نظيفة بلا صندوق خلفي). | **Low** |
| D-4 | **أيقونات `يمين` و`شمال` المعكوسة في شريط تمرير الجداول** | `table_scroll_container.dart:209, 219` · `ai-usage-default-1280-02-mid.png`, `ai-usage-default-390-02-kpis-chart.png` | `OutlinedButton.icon(icon: Icon(Icons.arrow_forward_rounded), label: Text('يمين'))` ينتج عنه بصريًا `يمين ←` في RTL! و`arrow_back_rounded` مع `شمال` ينتج `شمال →`! أي أن الأيقونة تناقض الكلمة حرفيًا. | **High** |

---

### هـ. النصوص العربية، خلط اللغات، وتنسيق الأرقام والعملات والتواريخ (`Copy & BiDi`)

| # | المشكلة | المرجع (`file:line` + اللقطة) | لماذا هي مشكلة | الخطورة |
| :--- | :--- | :--- | :--- | :--- |
| E-1 | **تموضع `$` و`%` والأقواس المقلوبة عبر BiDi في الكروت واللافتات والـ Tooltip** | `ai_usage_screen.dart:191, 397, 457, 483, 567` · `ai-usage-default-1280-01-top.png`, `ai-usage-many-1280-01-top.png`, `ai-usage-many-390-02-kpis-chart.png` | تظهر في اللقطات نصوص مكسورة بصريًا لعدم تغليف القيم الدولارية بعزل اتجاهي (RLI/LRI):<br>• العنوان: `المتبقي من 200$` (بدل `$200`).<br>• السطر الفرعي في الكارت الثاني: `(161.58$` في السطر الثاني منفصلًا عن `متبقٍ` في السطر الأول!<br>• السطر الفرعي في الكارت الرابع (`:397`): `رموز: 1,842,500 إدخال / 146,200 إخراج` ينكسر على سطرين وتشتت فيه الشرطة `/` القراءة.<br>• رسم اليومي: `الأعلى: 2.86$` و`الأعلى: 9.90$`.<br>• لافتة التحذير: `(180.00$)`.<br>• في جدول `حسب النموذج`: `gemini-3.8-flash (Gemini)` يكرّر كلمة Gemini مرتين بلا داعٍ. | **High** |
| E-2 | **انقلاب التاريخ والوقت في عمود `الوقت`** | `ai_usage_screen.dart:670` + `cairo_time.dart:35-38` · `ai-usage-default-1280-02-mid.png` | الدالة `CairoTime.format` تُعيد `'2026-12-04 17:40'` كسلسلة نصية داخل خلية RTL، فيقلب المحرك الترتيب البصري إلى **`17:40 2026-12-04`** (الساعة على اليسار والتاريخ على اليمين أو العكس حسب القراءة)، ما يصعّب المقارنة السريعة مع الأوقات العربية الصريحة (`4 ديسمبر · 17:40`). | **Medium** |
| E-3 | **الترجمة الحرفية وكلمات عامية/إنجليزية تسرب تفاصيل الكود وتجاهل `sourceUrl`** | `ai_usage_screen.dart:16, 250, 260, 677-681, 713-719` · `ai-usage-default-1280-03-bottom.png` | 1) `_PricingNote` يقول: *«بحسب الأسعار المستخدمة في الكود»* — لغة مطورين لا تناسب مشرفًا إداريًا؛ والأفضل «وفق تعرفة النماذج المعتمدة حاليًا».<br>2) كلمة `بديل` وحدها لنتيجة `fallback` غامضة؛ هل تعني نموذجًا احتياطيًا مجانيًا أم خطأ؟ الأوضح `تحويل تلقائي (Gemini)`.<br>3) النص الثابت `'console.anthropic.com'` (`:16, 718`) يتجاهل `p.sourceUrl` المرسل من الخادم (`docs.anthropic.com/en/docs/about-claude/pricing` في `cmd/server/main.go:410`) ويتسبب في انتقال النقطة لبداية السطر (`.console.anthropic.com`).<br>4) الـ `Tooltip` في عمود `الحالة` يعرض قيم status الإنجليزية الخام مثل `data_unavailable` و`ok` و`insufficient_data` أمام المستخدم العربي! | **Medium** |
| E-4 | **تموضع زر `تحديث` في منتصف الهيدر** | `ai_usage_screen.dart:111-132` + `m3_button.dart:302-306` · `ai-usage-default-1280-01-top.png` | `M3PageHeader` يعطي `titleBlock` `Expanded` ويعطي `actions` `Flexible`، وبسبب `M3ActionButtonGroup` يطفو زر `تحديث` في وسط المساحة الفارغة تقريبًا على شاشة 1280px بدل استقراره عند الطرف المقابل (`AlignmentDirectional.centerEnd`). | **Medium** |

---

### و. الاستجابة عند عرض `390x844` (`Responsiveness`)

| # | المشكلة | المرجع (`file:line` + اللقطة) | لماذا هي مشكلة | الخطورة |
| :--- | :--- | :--- | :--- | :--- |
| F-1 | **الجداول الثلاثة تقص أسماء الشركات وتُخفي كل الأرقام على 390px** | `ai_usage_screen.dart:590-684` · `ai-usage-default-390-02-kpis-chart.png`, `ai-usage-many-390-02-kpis-chart.png`, `ai-usage-many-390-03-tenants.png` | على عرض `390px`: 1) في `ai-usage-many-390-02-kpis-chart.png` يملأ اسم الشركة الطويل عرض البطاقة بالكامل ويلتصق بالحد الأيسر، ولا يظهر أي عمود رقمي (لا الأسئلة ولا التكلفة) إلا بعد التمرير الأفقي!<br>2) في `آخر الأسئلة` يظهر عمودا `الوقت` و`الشركة` فقط وجزء مقصوص من `المستخدم`، بينما تختفي النماذج والرموز والتكلفة والحالة!<br>3) نص السؤال في الـ `Tooltip` غير متاح عمليًا لمستخدم الجوال (لا يوجد hover، والضغط لا يفتح تفاصيل الصف). | **High** |
| F-2 | **تكدّس 4 كروت رأسية + 3 جداول + رسم طويل دون إيجاز أو تبويب** | `ai_usage_screen.dart:192-205` · `ai-usage-default-390-01-top.png` .. `-04-bottom.png` | يحتاج المستخدم على `390px` إلى التمرير 4 شاشات كاملة فقط في الحالة الافتراضية (وأكثر من 7 شاشات في حالة الصفوف الكثيرة) للوصول من أعلى الصفحة إلى آخر سؤال أو ملاحظة التسعير، دون إمكانية طيّ أو التبديل بين الأقسام كما في `CPFR` و`Compare` (`TashilConnectedButtonGroup`). | **Medium** |
| F-3 | **تغطية الـ Tooltip للرسم البياني على 390px وغياب التفاعل باللمس** | `ai_usage_screen.dart:531-555` · `ai-usage-many-390-02-kpis-chart.png` | `Tooltip` المربوط بكل شريط من الـ 31 شريطًا ضيق للغاية (`~9dp` عرض الشريط على 390px!)، ما يجعل إصابة يوم معين باللمس صعبًا جدًا، وعند ظهوره يغطي ثلث الأعمدة بدون إبراز العمود المختار. | **Medium** |

---

### ز. حالات الفراغ، التحميل، التحديث، الصلاحية والخطأ (`States`)

| # | المشكلة | المرجع (`file:line` + اللقطة) | لماذا هي مشكلة | الخطورة |
| :--- | :--- | :--- | :--- | :--- |
| G-1 | **حالة الفراغ تعرض 3 جداول بأشرطة عناوين فارغة تمامًا بلا رسالة** | `ai_usage_screen.dart:590-684` + `m3_data_table.dart:31-45` · `ai-usage-empty-1280-01-top.png`, `ai-usage-empty-390-02-mid.png` | `M3DataTable` لا يمرّر `emptyState` إلى `TashilDataTable`، والصفحة نفسها لا تتحقق من `rows.isEmpty`؛ فيظهر في الشهور الخالية من الاستهلاك 3 صناديق جداول برأس رمادي وتحتها فراغ تام، وهو ما يحذّر منه `TashilDataTable` صراحةً (*«Pass emptyState so a page never shows a header over nothing»*). | **High** |
| G-2 | **أثناء إعادة التحميل أو تبديل الشهر، تُعرض أرقام الشهر السابق باهتة (`Opacity 0.5`) بلا Skeleton** | `ai_usage_screen.dart:168-170` vs `tashil_kpi_card.dart:109-116` & `tashil_data_table.dart:85` | عند الانتقال من ديسمبر إلى نوفمبر، تبقى أرقام ديسمبر ظاهرًة بشفافية `0.5` مع عنوان `نوفمبر 2026` حتى يرد الخادم، مما يخلق لحظة تضليل بصرية تربط أرقام شهر بشهر آخر! المعيار في تسهيل (`TashilKpiCard(isLoading: true)` + `TashilLoadingState(linear: true)`) هو إظهار `TashilSkeleton` في التحميل الأول وإظهار شريط تحميل خطي واضح أثناء التحديث. | **Medium** |
| G-3 | **رسالة الخطأ لا تميّز انقطاع الشبكة عن خطأ الخادم ولا تعرض حالة 400/503** | `ai_usage_screen.dart:158-165` + `ai_usage_repository.dart:45-64` | يتم التمييز بين `forbidden` (401/403) وبقية الأخطاء فقط، فتظهر نفس الرسالة العامة `تحقق من الاتصال ثم أعد المحاولة` حتى لو عاد الخادم بـ `500` أو `503 ai usage store is not configured`. | **Low** |

---

### ح. إمكانية الوصول والتباين والدلالات (`Accessibility & Semantics`)

| # | المشكلة | المرجع (`file:line` + اللقطة) | لماذا هي مشكلة | الخطورة |
| :--- | :--- | :--- | :--- | :--- |
| H-1 | **الرسم البياني اليومي بلا وصف دلالي (`Semantics`) ولا جدول بديل** | `ai_usage_screen.dart:525-575` vs `tashil_line_chart.dart:241-265` | بعكس `TashilLineChart` الذي يبني `Semantics(label:, value: summary)` ويوفر زر `عرض كجدول`، يرسم `_DailySpendCard` 31 صندوقًا بـ `Tooltip` منفصل لكل يوم؛ قارئ الشاشة لا يحصل على ملخص السلسلة أو اليوم الأعلى كوحدة واحدة ولا على جدول بديل متاح بلوحة المفاتيح. | **Medium** |
| H-2 | **نقص المعرفات الدلالية الثابتة (`Semantics identifiers`) وتجاهل أسس التباين في `_Notice`** | `ai_usage_screen.dart:332-352` | لا تستخدم الصفحة `TestSemantics` أو `TashilDataTable(semanticsLabel:)`، وزر إغلاق أو مسح غير موجود عند التبديل، بينما يستخدم `_Notice` (تحذير التبديل لـ Gemini) لون `errorContainer` كتحذير دائم بينما المعيار في `TashilStatusTag` يخصّص `warning` للتحذير التشغيلِي (`تحويل تلقائي عند $180`) و`error` للخطأ/الفشل. | **Low** |

---

## 4. مقترح إعادة التصميم الكامل (Redesign Proposal)

يعتمد المقترح بالكامل على **مكونات وتوكنز نظام تصميم تسهيل المعتمدة** (`TashilCard`, `TashilKpiCard`, `TashilButtonGroup`, `TashilConnectedButtonGroup`, `TashilFilterChipGroup`, `TashilSearchField`, `TashilDataTable`, `TashilTableCells`, `TashilStatusTag`, `TashilBanner`, `TashilChartCard`, `TashilEmptyState`, `TashilErrorState`, `TashilLoadingState`, `TashilSkeleton`, `showTashilSideSheet`, `TashilSpacing`, `TashilGap`, `TashilRadius`, `TashilType.tabular`)، وبنفس أسلوب صفحات المرحلة الثالثة (`Returns`, `CPFR`, `Store Matrix`, `Compare`).

### 4.1 المتطلبات الهندسية التمهيدية (System Fixes Before / With Page Rebuild)
1. **توحيد محاذاة الأعمدة الرقمية في `TableScrollContainer` / `TashilTableCells`:**
   - استخدام `TashilTableCells.column(...)` لجميع الأعمدة (ما يضبط `headingRowAlignment: MainAxisAlignment.center` ويفعّل `centerCellsUnderCenteredHeadings`)، أو معالجة `TableScrollContainer` (`table_scroll_container.dart:481-486`) بحيث إذا استُخدمت محاذاة الطرف، يتطابق العنوان والخلية على **نفس المحور الفعلي** (`AlignmentDirectional.centerEnd` + `Align(alignment: AlignmentDirectional.centerEnd)` داخل الخلية أو `MainAxisAlignment.center`).
   - إصلاح إضافي في `TableScrollContainer`:
     - تمرير `padding: TashilInsets.allLg` في `TashilDataTable:109` عند تمرير `title` كي لا يلتصق العنوان بالإطار؛
     - وعكس أيقونات شريط التمرير في `table_scroll_container.dart:209, 219` (باستخدام `Icons.chevron_right_rounded` مع `matchTextDirection: false` أو التحقق من `isRtl` بحيث يشير زر `يمين` لليمين `→` دائمًا وزر `يسار` لليسار `←` دائمًا، مع استبدال كلمة `شمال` بـ `يسار` الفصيحة).
2. **إضافة قاعدة `Super Admin` في `m3_conventions_test.dart`** تمنع أي استخدام جديد لـ `M3PageHeader`, `M3SummaryKpiCard`, `M3SectionTitle`, `M3DataTable`, `M3Spacing`, `FontWeight.w800/w900`, `Icons.arrow_forward_rounded` غير المتماثل مع RTL.
3. **إعدادات مساعدة على الخادم (تحسين اختياري غير مُلزم للإطلاق الأول):**
   - إرسال `tenant_display_name` (أو ربط `tenantId -> displayName` في الواجهة من `getAdminTenants()` كحل فوري بدون تعديل Go)، وإتاحة `by_day_tz=Africa/Cairo` لتجميع الأيام بتوقيت القاهرة أسوة بجدول الأسئلة، وتوسيع `GET /api/v1/admin/ai-usage` لاحقًا ببارامترات تصفية اختيارية (`tenant`, `provider`, `outcome`, `from_day`, `to_day`, `q`).

---

### 4.2 البنية الكلية للصفحة وترتيب الأقسام

يُحاط المحتوى بـ `Directionality(textDirection: TextDirection.rtl)` (تُزال فقط بعد توحيد إجبار RTL على كل `/admin` في `main.dart`) وبـ `ConstrainedBox(maxWidth: 1280)` في المنتصف مع هوامش `TashilSpacing.pageMarginForWidth(width)` (`16dp` تحت `600px` و`24dp` من `600px` فأعلى)، وتفصل الأقسام مسافة `TashilGap.xl` (`24dp`).

**ترتيب الأقسام من الأعلى للأسفل:**
1. **شريط العنوان العلوي (Header)** — `HeadlineSmall` + `BodyMedium` + `TashilButtonGroup` (`رجوع إلى بوابة الإدارة`، `تحديث`، `تصدير CSV`، `مسح الفلاتر`).
2. **بطاقة النطاق والفلاتر (Filters Card)** — `TashilCard` تحتوي: منتقي الشهر + الفلاتر التفاعلية (الشركة، النموذج/المزود، النتيجة، نطاق الأيام داخل الشهر، وبحث في نص السؤال والمستخدم).
3. **شريط التنبيهات التشغيلية (Contextual Banners)** — `TashilBanner` (يظهر فقط عند الحاجة: بلوغ حد التحويل لـ Gemini `$180`، اقتطاع البيانات `truncated`، أو فشل تحديث مع بقاء بيانات سابقة، أو فرق بين الـ Ledger ومجموع الأسئلة المسجلة).
4. **صف مؤشرات الأداء الرئيسية (4 × `TashilKpiCard`)** — نظرة مالية وتشغيلية واحدة متكافئة الارتفاع (`minHeight = 138dp`).
5. **الرسم البياني اليومي (Daily Spend & Volume Chart)** — `TashilChartCard` مع مبدّل المقياس (`التكلفة $` / `عدد الأسئلة`)، وخط مرجعي لمعدل الميزانية اليومي، وزر `عرض كجدول`.
6. **أقسام الجداول التحليلية:**
   - **على سطح المكتب (`>= 960px`):** صف ثنائي متجاور (`PaneGap = 24dp`) يجمع جدول `حسب الشركة` (نسبة 7 من 12) وجدول `حسب النموذج والنتيجة` (نسبة 5 من 12) لتقليل التمرير العمودي، أو فوق بعضهما مع مبدّل قسم عند الحاجة؛ يليه جدول `سجل الأسئلة الأخيرة` بعرض كامل.
   - **على الموبايل (`390px`):** استخدام `TashilConnectedButtonGroup` أعلى قسم التحليلات للتبديل بين 3 عروض مركّزة (`الشركات` | `النماذج والنتائج` | `سجل الأسئلة`) حتى لا يضطر المستخدم للتمرير عبر 7 شاشات متتالية، مع عرض البطاقات المتجاوبة أو جدول مضغوط.
7. **مذكرة التسعير والنطاق (Pricing & Scope Footer)** — `TashilCard.filled` مدمجة أسفل الصفحة بوضوح لغوي وعزل BiDi سليم.

---

### 4.3 تفاصيل الفلاتر وأدوات التحكم (`TashilCard` للفلاتر)

كل الفلاتر داخل `TashilCard` واحدة أسفل الهيدر مباشرة (بنفس أسلوب `Returns` و`CPFR`):

1. **الشهر المرجعي (Month Selector + Quick Presets):**
   - `TashilButtonGroup` مدمج: زر `الشهر السابق` (`Icons.chevron_right_rounded`) + تسمية الشهر بالعربية (`ديسمبر 2026`) مع عزل LTR لرمز الشهر (`2026-12`) + زر `الشهر التالي` (`Icons.chevron_left_rounded`, معطّل في الشهر الحالي).
   - بجانبه `TashilConnectedButtonGroup` (شكل `pill`، 3 خيارات لنطاق الأيام داخل الشهر المختار، تُفلتر `byDay` و`recent` ومجاميعهما مع شارة توضيحية عندما تكون أقدم من الشهر الكامل):
     - `الشهر كاملًا` (افتراضي)
     - `آخر 7 أيام`
     - `اليوم` (يظهر عند `isCurrentMonth == true` فقط)
2. **فلتر الشركة (`الشركة`):**
   - عندما يكون عدد الشركات النشطة في الشهر `<= 6`: `TashilFilterChipGroup` (`الكل` + أول 5 شركات حسب الصرف مع اسم العرض المقروء).
   - عندما يزيد عن `6` شركات: `TashilSearchField` مصغّر + `TashilFilterChipGroup` بأول 8 نتائج مطابقة (بنفس نمط `Store Matrix` و`Returns`)، والضغط على صف شركة في جدول `حسب الشركة` يقوم أيضًا بتحديد/تصفية `الشركة` في الصفحة فورًا مع زر `مسح الفلاتر`.
3. **فلتر النموذج والمزود (`النموذج`):**
   - `TashilConnectedButtonGroup` (شكل `pill`): `الكل` | `Claude` | `Gemini` | `أخرى/بدون نموذج` (أو ديناميكيًا بحسب `byModel` الموجود).
4. **فلتر النتيجة (`الحالة`):**
   - `TashilFilterChipGroup`: `الكل` | `ناجح (ok)` | `تحويل تلقائي (fallback)` | `خطأ (error)` — مع عرض العدد بجانب كل خيار من `data.byOutcome`، مما يستغل `by_outcome` المهمل حاليًا!
5. **بحث نصي (`بحث`):**
   - `TashilSearchField` بنص تلميح: `ابحث في نص السؤال أو المستخدم أو الشركة…` يصفّي جدول `سجل الأسئلة الأخيرة` لحظيًا بالاسم أو البريد أو نص السؤال أو رقم التقرير (`reportId`).

---

### 4.4 تفاصيل كروت المؤشرات الأربعة (`KPI Cards` عبر `TashilKpiCard`)

جميع الكروت الأربعة تستخدم `TashilKpiCard` (`minHeight: 138.0`، `TashilType.tabular`، أرقام محاذاة يمين/بداية مع عزل BiDi للدولار `$` عبر `\u2066$...\u2069`):

| # | العنوان (Label) | القيمة (Value) | النص الفرعي والشارة (`detail` + `tag`) | الأيقونة (`*_rounded`) | اللون / الدور الدلالي |
| :--- | :--- | :--- | :--- | :--- | :--- |
| 1 | `مصروف الشهر (Claude)` *(أو `إجمالي المصروف` عند التصفية)* | `\u2066$18.42\u2069` | `من سجل الفوترة الشهري · أسئلة الذكاء: 136` *(وإن وُجد فرق بين السجل والأسئلة المسجلة يُذكر هنا: `المسجل بالأسئلة: $X`)* · **`tag`:** `من أصل $200` (`neutral`) | `Icons.payments_rounded` | `scheme.primary` |
| 2 | `المتبقي من الرصيد الشهري` | `\u2066$181.58\u2069` *(مع `LinearProgressIndicator` مضمّن في `valueWidget` أو شريط أسفل الرقم بعرض موحد ضمن الـ 138dp)* | `مستهلك 9.2% · حد التحويل لـ Gemini عند $180 (متبقٍ $161.58)` *(تنسيق بعزل BiDi يمنع التفاف `(` و`$`)* · **`tag`:** `وضع طبيعي` (`success`) أو `اقترب من الحد` (`warning` من 75%–89%) أو `تم التحويل لـ Gemini` (`error` من 90% فأعلى أو عند `switchedToGemini`) | `Icons.account_balance_wallet_rounded` | `sem.success` / `sem.warning` / `scheme.error` |
| 3 | `الأسئلة والاستدعاءات` | `142` | `اليوم: 8 · استدعاءات النماذج: 274 · ناجح: 125 · خطأ: 4` *(يجمع `byOutcome` و`aiCalls` بصورة واضحة)* · **`tag`:** `نسبة النجاح 88%` (`success`/`warning`) | `Icons.forum_rounded` | `sem.info` |
| 4 | `متوسط تكلفة السؤال` | `\u2066$0.130\u2069` | `الإدخال: 1.84M · الإخراج: 146.2K رمز` *(مع إظهار الأرقام الكاملة عند التمرير في `tooltip` لتجنب ازدحام الأرقام الطويلة في الكارت)* | `Icons.calculate_rounded` | `scheme.tertiary` |

> **ملاحظة تصميمية:** عند تفعيل فلتر شركة أو نطاق أيام فرعي، يتغيّر وصف الكارت الأول/الثالث/الرابع أو يظهر `TashilStatusTag` «نتائج مفلترة» كي لا يظن المشرف أن أرقام الميزانية الشهرية الإجمالية (`$200` و`$180`) تابعة لشركة واحدة.

---

### 4.5 تفاصيل الرسم البياني (`Daily Spend & Questions Chart`)

- **الحاوية:** `TashilChartCard(title: 'التكلفة والأسئلة اليومية', subtitle: 'التجميع اليومي بالدولار (التوقيت القياسي: بتوقيت القاهرة / أو حسب بيانات UTC المجمعة)' )`.
- **نوع الرسم:** **رسم أعمدة زمني مع خط حدّ الميزانية اليومي** (مبني على `CustomPainter` بنفس نمط `TashilLineChart` مع `TashilChartTone` و`TashilType.tabular` — أو استخدام `TashilLineChart` بخطين: خط التكلفة اليومية + خط مرجعي متقطع لمعدل الاستهلاك اليومي الآمن `~$6.00/يوم` من رصيد `$180/شهر`).
- **تحسينات إلزامية عن الرسم الحالي:**
  1. **محور Y + خطوط شبكة أفقية:** 4–5 علامات منتظمة (`$0`، `$1`، `$2`، `$3`...) مع الوحدة `$` في رأس المحور.
  2. **ترتيب زمني واضح لـ RTL:** بما أن دليل تسهيل (`TashilLineChart:66`) يقرأ السلاسل الزمنية من اليمين لليسار في العربية (`1` على اليمين ← `31` على اليسار)، يجب عرض علامات الأيام كل `3` أو `5` أيام على محور X (`1`، `5`، `10`، `15`، `20`، `25`، `31`)، وتثبيت توحيد التوقيت (توضيح ما إذا كان اليوم بتوقيت القاهرة بعد تحديث الـ API أو إبقاء شارة صريحة `اليوم حسب UTC` بجانب العنوان دون تناقض مع الجدول).
  3. **بطاقة القراءة والتفاعل (Interactive Selection + Hover/Tap):** بدل أن يطفو `الأعلى: 2.86$` في منتصف محور `X`، تُعرض قراءة الذروة في **رأس بطاقة الرسم** (`الذروة: \u2066$2.86\u2069 في 10 ديسمبر · المتوسط اليومي: \u2066$1.23\u2069`)، وعند التمرير بالماوس أو الضغط بالإصبع على أي يوم (على 390px أيضًا) يُبرز العمود ويظهر ملخصه في بطاقة ثابتة أعلى/أسفل الرسم دون تغطية الأعمدة.
  4. **مبدّل المقياس وزر الجدول:** `TashilConnectedButtonGroup` لاختيار `التكلفة ($)` أو `عدد الأسئلة`، وزر `عرض كجدول` (نفس آلية `TashilLineChart`) يفتح `TashilDataTable` مضغوط بالأيام والأرقام.
  5. **إمكانية الوصول:** `Semantics(container: true, label:, value: summary)` كما في `TashilLineChart`.

---

### 4.6 مواصفات الجداول الثلاثة (`TashilDataTable` + `TashilTableCells`)

تُبنى الجداول الثلاثة جميعها بـ **`TashilDataTable`** وبأعمدة **`TashilTableCells.column`** (التي تضبط المحاذاة تلقائيًا بين الرأس والخلية)، مع أرقام بـ **`TashilType.tabular`** وعزل BiDi، **وإلغاء أي دمج لمقياسين في خلية واحدة**.

#### جدول (1): الاستهلاك حسب الشركة (`الاستهلاك حسب الشركة`)
- **الهدف:** الإجابة فورًا عن «أي الشركات تستهلك الميزانية؟ وما حصة كل شركة من التكلفة؟»
- **الكثافة:** `TashilTableDensity.comfortable` (`48dp` على 1280) / `compact` مع بطاقات اختيارية أو أعمدة مثبتة على `390px`.
- **الأعمدة بالترتيب من اليمين لليسار (RTL):**

| الترتيب (RTL) | عنوان العمود | المحاذاة (رأس وخلية) | التنسيق | قابل للفرز؟ |
| :---: | :--- | :--- | :--- | :--- |
| 1 | `الشركة` | `TextAlign.start` (يمين في RTL) | اسم العرض المقروء (إن وُجد في `tenants`) وتحته الكود `slug` بخط ثانوي عبر `TashilTableCells.text(below: ...)`، وبحد أقصى `maxWidth: 240dp` مع تغليف حتى سطرين و`Tooltip` | نعم (أبجدي) |
| 2 | `الأسئلة` | `Center` / متطابق `numeric: true` | عدد صحيح بفواصل غربية (`84`) عبر `TashilTableCells.number` | نعم |
| 3 | `الاستدعاءات` | `Center` / متطابق `numeric: true` | عدد صحيح (`164`) — كان مفقودًا في الجدول الحالي رغم وجوده في `AiUsageBucket.aiCalls`! | نعم |
| 4 | `رموز الإدخال` | `Center` / متطابق `numeric: true` | رقم مفصول بفواصل (`1,120,000`) | نعم |
| 5 | `رموز الإخراج` | `Center` / متطابق `numeric: true` | رقم مفصول بفواصل (`92,400`) | نعم |
| 6 | `التكلفة` | `Center` / متطابق `numeric: true` | `\u2066$11.45\u2069` (عشريان إذا `>= $1` أو 3–4 خانات للمبالغ الأصغر) | نعم (**الفرز الافتراضي: تنازلي**) |
| 7 | `الحصة %` | `Center` / متطابق `numeric: true` | نسبة من إجمالي المصروف المسجل (`62.2%`) — تعطي المشرف فورًا وزن الشركة في الفاتورة | نعم |

- **صف الإجمالي (`الإجمالي`):** يُعرض كصف أخير مميز الخلفية (`surfaceContainerLow` + وزن `w700`): مجموع الأسئلة، الاستدعاءات، رموز الإدخال، رموز الإخراج، إجمالي التكلفة المسجلة، و`100.0%`.
- **التفاعل:** الضغط على أي صف يطبّق فلتر هذه الشركة على الرسم وجدول الأسئلة الأخيرة (مع إشارة واضحة للفلتر المفعّل).

#### جدول (2): الاستهلاك حسب النموذج وحالة التنفيذ (`حسب النموذج`)
- **الهدف:** معرفة كم كلف `Claude` مقابل كم سؤالًا تحول إلى `Gemini` أو تعذّر بدون نموذج، ومقارنة كفاءة كل نموذج.
- **العنوان الفرعي:** يتكيّف مع البيانات الفعلية (مثل: `توزيع الأسئلة والتكلفة على النماذج المستخدمة هذا الشهر`) بدل العنوان الثابت `Claude مقابل Gemini البديل`.
- **الأعمدة بالترتيب من اليمين لليسار (RTL):**

| الترتيب (RTL) | عنوان العمود | المحاذاة (رأس وخلية) | التنسيق | قابل للفرز؟ |
| :---: | :--- | :--- | :--- | :--- |
| 1 | `النموذج` | `TextAlign.start` | اسم النموذج نظيفًا (`claude-sonnet-5-5`، `gemini-3.8-flash`، `بدون نموذج`) وتحته `TashilStatusTag` للمزود (`Anthropic مدفوع` بلون `info` / `Gemini بديل` بلون `warning` / `محلي` بلون `neutral`) — **بدون تكرار** `gemini-3.8-flash (Gemini)` | نعم |
| 2 | `الأسئلة` | `Center` | عدد صحيح (`129`) | نعم |
| 3 | `الاستدعاءات` | `Center` | عدد صحيح (`256`) | نعم |
| 4 | `رموز الإدخال` | `Center` | رقم مفصول بفواصل (`1,768,500`) | نعم |
| 5 | `رموز الإخراج` | `Center` | رقم مفصول بفواصل (`139,600`) | نعم |
| 6 | `التكلفة التقديرية` | `Center` | لنماذج Anthropic: `\u2066$18.42\u2069`؛ ولنماذج Gemini: `غير مسعّر ($0)` أو `$0.00` مع وسم توضيحي | نعم (**الفرز الافتراضي: تنازلي حسب التكلفة ثم الأسئلة**) |

- **صف الإجمالي + شريط ملخص النتائج (`توزيع الحالات`):** تحت جدول النماذج أو في نفس البطاقة يُعرض شريط شارات `TashilStatusTag` من `data.byOutcome`: `ناجح: 125` (`success`)، `تحويل تلقائي: 13` (`warning`)، `خطأ: 4` (`error`).

#### جدول (3): سجل الأسئلة والاستدعاءات الأخيرة (`سجل الأسئلة الأخيرة`)
- **الهدف:** مراجعة الأسئلة الأعلى تكلفة، اكتشاف الأخطاء، وفهم سبب الاستهلاك (كم استدعاء وكم رمزًا وكم استغرق السؤال؟ وماذا سأل المستخدم؟).
- **شريط أدوات الجدول (`trailing`):** عرض العدد (`ظاهر 1–15 من 50 سؤالًا`) + خيار حجم الصفحة (`15` / `25` / `50` عبر `TashilConnectedButtonGroup`) أو زر `عرض المزيد`.
- **الأعمدة بالترتيب من اليمين لليسار (RTL):**

| الترتيب (RTL) | عنوان العمود | المحاذاة (رأس وخلية) | التنسيق | قابل للفرز؟ |
| :---: | :--- | :--- | :--- | :--- |
| 1 | `الوقت (القاهرة)` | `Center` | تنسيق عربي صريح معزول الاتجاه لـ 24 ساعة بدون انقلاب التاريخ عن الوقت: `2026-12-04 · 17:40` (بفصل التاريخ `\u20662026-12-04\u2069` عن الساعة `\u206617:40\u2069`) | نعم (**الفرز الافتراضي: الأحدث أولًا**) |
| 2 | `الشركة والمستخدم` | `TextAlign.start` | اسم الشركة (مع `slug`) في السطر الأول، ومعرّف المستخدم في السطر الثاني بخط ثانوي `bodySmall` (`below:`) — يوفر عمودًا كاملًا على الشاشات الضيقة مع بقاء التصفية متاحة | نعم (حسب الشركة) |
| 3 | `السؤال` | `TextAlign.start` (`maxWidth: 260dp`) | عرض مباشر لأول سطرين من `questionPreview` (أو `— (بدون نص مسجّل)` إذا كان فارغًا)، والضغط على الصف يفتح `showTashilSideSheet` لعرض التفاصيل الكاملة | لا |
| 4 | `النموذج` | `Center` | شارة مدمجة أو اسم النموذج (`claude-sonnet-5-5` / `gemini-3.8-flash` / `بدون نموذج`) | نعم |
| 5 | `الاستدعاءات` | `Center` | عدد استدعاءات الـ AI للسؤال (`2`) | نعم |
| 6 | `رموز الإدخال` | `Center` | رقم مفرد مفصول بفواصل (`18,420`) — **فصل كامل عن الإخراج** | نعم |
| 7 | `رموز الإخراج` | `Center` | رقم مفرد مفصول بفواصل (`1,640`) | نعم |
| 8 | `المدة` | `Center` | الزمن بالثواني عشري واحد (`4.2 ث`) من `durationMs` (كان مهملًا بالكامل!) | نعم |
| 9 | `التكلفة` | `Center` | `\u2066$0.0532\u2069` (4 منازل عشرية لأن تكلفة السؤال الواحد بالـ سنت) | نعم (يتيح ترتيب «أغلى الأسئلة» بضغطة واحدة!) |
| 10 | `النتيجة` | `Center` | `TashilStatusTag` مع أيقونة: `ناجح` (`success`) / `تحويل لـ Gemini` (`warning`) / `خطأ` (`error`)، وتحتها عند الفشل رمز الحالة مترجمًا (مثل `بيانات غير متاحة` بدل `data_unavailable`) | نعم |

- **تفاصيل الصف (`showTashilSideSheet` على سطح المكتب / `BottomSheet` على 390px):**
  عند الضغط على أي صف في `سجل الأسئلة الأخيرة` تُفتح ورقة جانبية بعنوان `تفاصيل السؤال` تعرض: النص الكامل المسجّل (`questionPreview`)، الشركة، المستخدم، التوقيت بتوقيت القاهرة وUTC، المزوّد والنموذج، عدد الاستدعاءات، رموز الإدخال والإخراج مفصلة، المدة بالمللي ثانية، التكلفة التقديرية، حالة التنفيذ (`outcome` + `status` مترجمًا)، ومعرّف التقرير (`reportId`) مع زر نسخ.
- **التكلفة على 390px:** على الشاشات الضيقة (`< 600px`)، تُعرض كل شركة وكل سؤال في بطاقة ملخصة متجاوبة داخل التبويب المختار (تُبرز: الشركة/السؤال، التكلفة، النتيجة، والرموز) مع إمكانية التبديل لعرض الجدول الأفقي — أو يقتصر الجدول على الأعمدة الجوهرية (`الوقت`, `السؤال`, `التكلفة`, `النتيجة`) مع فتح كامل الحقول بالضغط على الصف في `BottomSheet` دون إجبار المستخدم على التمرير الأفقي لرؤية التكلفة والحالة!

---

### 4.7 حالات الصفحة (Loading / Stale Refresh / Empty / Filtered Empty / Error / Forbidden / Truncated)

| الحالة | السلوك التصميمي | النص العربي المقترح |
| :--- | :--- | :--- |
| **التحميل الأولي (`_data == null && _loading`)** | عرض الهيدر وشريط الفلاتر مع 4 بطاقات `TashilKpiCard(isLoading: true)` (تُظهر `TashilSkeleton`)، وهياكل `TashilSkeleton` داخل بطاقة الرسم و`TashilDataTable(isLoading: true)` في الجداول — **لا توجد دائرة دوارة منفردة في وسط صفحة بيضاء**. | `جارٍ تحميل بيانات استهلاك الذكاء الاصطناعي…` (لـ `Semantics`) |
| **إعادة التحميل / تغيير الشهر (`_data != null && _loading`)** | **لا نُبهت الصفحة بـ `Opacity(0.5)`** ولا نُبقي أرقام الشهر القديم مضلِّلة؛ عند تغيير الشهر نعرض `TashilKpiCard(isLoading: true)` + `TashilLoadingState(linear: true)` أسفل بطاقة الفلاتر، وعند الضغط على `تحديث` لنفس الشهر نعرض الشريط الخطي العلوي مع تحديث أزرار الأدوات لحالة `isLoading: true`. | `جارٍ تحديث بيانات الشهر المختار…` |
| **شهر بلا أي استهلاك (`questions.month == 0` والشهر كاملًا فارغ)** | **إخفاء الجداول الثلاثة الفارغة** وعدم رسم أي رأس جدول فوق لا شيء! تعرض الكروت الأربعة أصفار الشهر + المتبقي `$200.00` (`0%`)، ثم تُعرض بطاقة واحدة من `TashilEmptyState` (بزر `العودة للشهر الحالي` إن كان شهرًا ماضيًا). | العنوان: `لا يوجد استهلاك مسجّل في شهر نوفمبر 2026`<br>الرسالة: `لم تُسجَّل أي أسئلة في محادثة «اسأل بياناتك» خلال هذا الشهر.`<br>الزر: `العودة إلى الشهر الحالي` |
| **نتائج فارغة بسبب الفلاتر فقط** | الجداول تعرض `TashilEmptyState` داخل `TashilDataTable(emptyState: ...)` مع زر `مسح الفلاتر` (الكروت الشهرية تبقى ظاهرة لإعطاء السياق العام). | العنوان: `لا توجد نتائج مطابقة للفلاتر`<br>الرسالة: `جرّب تغيير الشركة أو النموذج أو مسح البحث.`<br>الزر: `مسح الفلاتر` |
| **اقتطاع السجلات (`truncated == true`)** | `TashilBanner(tone: TashilStatusTone.info)` أعلى الكروت يوضح سبب الاقتطاع (بلوغ حد الاستعلام 20,000 سجل) وأن الأرقام من سجل الفوترة الشهري أدق للحد المالي. | `عدد الأسئلة كبير هذا الشهر (تجاوز 20,000 سجل)؛ قد تكون الجداول التفصيلية جزئية بينما يظل إجمالي المصروف في الكارت من سجل الفوترة الشهري.` |
| **بلوغ حد التحويل لـ Gemini (`switchedToGemini == true`)** | `TashilBanner(tone: TashilStatusTone.warning)` (أو `error` عند تجاوز `$200`) مع أيقونة واضحة وإجراء سريع `عرض أسئلة Gemini` يضبط فلتر النموذج تلقائيًا على `Gemini`. | `بلغ استهلاك هذا الشهر حد التحويل ($180.00)، وتُجاب الأسئلة الجديدة تلقائيًا بنموذج Gemini البديل حتى بداية الشهر القادم.` + زر: `عرض أسئلة Gemini` |
| **فشل التحديث مع بقاء بيانات سابقة** | `TashilBanner(tone: TashilStatusTone.error, actionLabel: 'إعادة المحاولة')` يوضح تاريخ آخر نتيجة صالحة معروضة. | `تعذّر تحديث البيانات، وتظهر حاليًا آخر نتيجة ناجحة.` |
| **خطأ تحميل أولي (شبكة / خادم / صلاحية)** | `TashilErrorState` (يمسح أي بيانات قديمة): يميّز بين `401/403` (بدون زر إعادة المحاولة)، `503` (الخدمة غير مفعّلة)، وانقطاع الاتصال/الخادم (بزر `إعادة المحاولة`). | • **401/403:** `هذه الصفحة للمشرف العام فقط` / `سجّل الدخول بحساب مشرف النظام للوصول إلى تقارير الاستهلاك.`<br>• **شبكة:** `تعذّر الاتصال بالخادم` / `تحقق من الاتصال بالإنترنت ثم أعد المحاولة.`<br>• **خادم:** `تعذّر تحميل بيانات الاستهلاك` / `حدث خطأ غير متوقع في الخادم. أعد المحاولة بعد قليل.` |

---

### 4.8 مخطط الواجهة منخفض الدقة (`Wireframe`)

#### أ) شاشة سطح المكتب (`1280px` — RTL يقرأ من اليمين إلى اليسار)

```text
+---------------------------------------------------------------------------------------------------+
| [< مسح الفلاتر] [تصدير CSV] [تحديث]                     استهلاك الذكاء الاصطناعي [-> رجوع] |
|                                             تكلفة واستهلاك محادثة «اسأل بياناتك» عبر جميع الشركات |
+---------------------------------------------------------------------------------------------------+
| [بطاقة الفلاتر - TashilCard]                                                                      |
| الشهر: [> ديسمبر 2026 (2026-12) <]     النطاق: (الشهر كاملًا ✓) (آخر 7 أيام) (اليوم)               |
| الشركة: [الكل ✓] [شركة الأفق] [شركة النيل] [شركة الواحة]    النموذج: (الكل ✓)(Claude)(Gemini)      |
| النتيجة: [الكل ✓] [ناجح (125)] [تحويل لـ Gemini (13)] [خطأ (4)]   [ابحث في السؤال أو المستخدم...] |
+---------------------------------------------------------------------------------------------------+
| [TashilBanner - تحذير عند >= $180]: بلغ الاستهلاك حد التحويل ($180.00)...      [عرض أسئلة Gemini] |
+---------------------------------------------------------------------------------------------------+
| +---------------------+ +---------------------+ +---------------------+ +---------------------+ |
| | متوسط تكلفة السؤال  | | الأسئلة والاستدعاءات| | المتبقي من $200     | | مصروف الشهر (Claude)| |
| |              $0.130 | |                 142 | | [وضع طبيعي] $181.58 | | [من أصل $200] $18.42| |
| | إدخال 1.84M/إخراج 146K| | اليوم:8 · نجاح:88% | | [==------] مستهلك9.2%| | من سجل الفوترة الشهري| |
| +---------------------+ +---------------------+ +---------------------+ +---------------------+ |
+---------------------------------------------------------------------------------------------------+
| [TashilChartCard] التكلفة والأسئلة اليومية      المقياس: (التكلفة $ ✓)(الأسئلة)   [عرض كجدول]  |
| الذروة: $2.86 (10 ديسمبر) · المتوسط اليومي: $1.23                                                |
|  $3 +-----------------------------------------------------------------------------------------+   |
|  $2 |        ||          ||                                                                    |   |
|  $1 |  || || ||    || || || ||    ||                                                          |   |
|  $0 +--+--+--+-----+--+--+--+-----+-----------------------------------------------------------+   |
|      15   12   10   8   6   4   1                                      (الزمن يمين -> يسار RTL)   |
+---------------------------------------------------------------------------------------------------+
| +-------------------------------------------+ +-------------------------------------------------+ |
| | حسب النموذج والنتيجة     [TashilDataTable]| | الاستهلاك حسب الشركة           [TashilDataTable] | |
| +---------+-------+--------+-------+--------+ +-------------+-------+--------+---------+--------+ |
| | التكلفة | إخراج | إدخال  |الأسئلة|النموذج | | الحصة|التكلفة| إخراج | إدخال  | الأسئلة| الشركة | |
| +---------+-------+--------+-------+--------+ +-------------+-------+--------+---------+--------+ |
| |  $18.42 |139.6K | 1.77M  |  129  |Claude..| | 62.2%| $11.45|92,400 |1,120,000|   84   | الأفق  | |
| |   $0.00 | 6,600 | 74,000 |   13  |Gemini..| | 28.1%|  $5.18|39,800 | 512,000 |   41   | النيل  | |
| +---------+-------+--------+-------+--------+ |  9.7%|  $1.79|14,000 | 210,500 |   17   | الواحة | |
| | توزيع: [ناجح 125] [تحويل 13] [خطأ 4]     | |100%  | $18.42|146,200|1,842,500|  142  |الإجمالي| |
| +-------------------------------------------+ +-------------------------------------------------+ |
+---------------------------------------------------------------------------------------------------+
| سجل الأسئلة الأخيرة (بتوقيت القاهرة) · ظاهر 1–15 من 142 سؤال               الصفحة: (15 ✓)(25)(50) |
+--------+-------+-------+------+------+--------+---------+----------------------------+------------+
|النتيجة |التكلفة| المدة |إخراج |إدخال |استدعاء | النموذج | السؤال                     |الشركة/وقت  |
+--------+-------+-------+------+------+--------+---------+----------------------------+------------+
|[ناجح]  |$0.0532| 4.2 ث |1,640 |18,420|   2    |claude-..| ما أكثر الأصناف التي نفد...|الأفق·17:40 |
|[تحويل] |$0.0000| 2.9 ث |  710 | 9,300|   2    |gemini-..| قارن مبيعات سلسلة النيل... |النيل·15:15 |
|[خطأ]   |$0.0084| 1.4 ث |    0 | 4,200|   1    |claude-..| — (بدون نص مسجّل)          |الواحة·20:52|
+--------+-------+-------+------+------+--------+---------+----------------------------+------------+
|                                                 <  الصفحة 1 من 10  >                              |
+---------------------------------------------------------------------------------------------------+
| [i] ملاحظة عن التسعير والنطاق: تُحسب التكلفة التقديرية وفق تعرفة النماذج المعتمدة...               |
+---------------------------------------------------------------------------------------------------+
```

#### ب) شاشة الجوال (`390px` — RTL)

```text
+---------------------------------------+
| [-> رجوع]    استهلاك الذكاء الاصطناعي |
| محادثة «اسأل بياناتك» لكل الشركات     |
| [تحديث] [تصدير] [مسح الفلاتر]         |
+---------------------------------------+
| [بطاقة الفلاتر - TashilCard]          |
| [> ديسمبر 2026 (2026-12) <]           |
| (الشهر كاملًا ✓) (7 أيام) (اليوم)     |
| [ابحث في السؤال أو الشركة...]         |
| الشركة: [الكل ✓] [الأفق] [النيل] ...  |
| النموذج: (الكل ✓) (Claude) (Gemini)   |
+---------------------------------------+
| +-----------------------------------+ |
| | مصروف الشهر             [من $200] | |
| |                            $18.42 | |
| | من سجل الفوترة الشهري             | |
| +-----------------------------------+ |
| | المتبقي من $200       [وضع طبيعي] | |
| |                           $181.58 | |
| | [===---------------] مستهلك 9.2%  | |
| +-----------------------------------+ |
| | الأسئلة: 142   | متوسط السؤال: $0.13|
| +-----------------------------------+ |
| [الرسم اليومي + عرض كجدول]            |
| (مبدّل العرض على 390px):              |
| (الشركات ✓) (النماذج) (سجل الأسئلة)   |
| +-----------------------------------+ |
| | شركة الأفق للتجارة (مثال)   $11.45| |
| | 84 سؤال · 164 استدعاء · الحصة 62% | |
| | إدخال: 1,120,000 · إخراج: 92,400  | |
| +-----------------------------------+ |
| | شركة النيل الغذائية (مثال)   $5.18| |
| | 41 سؤال · 78 استدعاء · الحصة 28%  | |
| +-----------------------------------+ |
| (وعند اختيار "سجل الأسئلة"):          |
| | [ناجح] ما أكثر الأصناف التي نفد...| |
| | الأفق · 12-04 17:40 · $0.0532     | |
| | <-- اضغط لفتح الورقة السفلية      | |
| +-----------------------------------+ |
+---------------------------------------+
```

---

### 4.9 معجم النصوص العربية المعتمدة (`Arabic Copy Spec`)

| العنصر | النص العربي المعتمد (مع عزل BiDi عند اللزوم) |
| :--- | :--- |
| عنوان الصفحة | `استهلاك الذكاء الاصطناعي` |
| الوصف | `متابعة تكلفة واستهلاك واجهات الذكاء الاصطناعي لمحادثة «اسأل بياناتك» عبر جميع الشركات` |
| أزرار الهيدر | `رجوع` (تلميح)، `تحديث`، `تصدير CSV`، `مسح الفلاتر` |
| أزرار الشهر | `الشهر السابق`، `الشهر التالي` |
| خيارات نطاق الأيام | `الشهر كاملًا`، `آخر 7 أيام`، `اليوم` |
| فلاتر | `الشركة`، `النموذج`، `الحالة`، تلميح البحث: `ابحث في نص السؤال أو المستخدم أو الشركة…` |
| الكارت 1 | `مصروف الشهر` / `من سجل الفوترة الشهري` / شارة: `من أصل $200` |
| الكارت 2 | `المتبقي من الرصيد الشهري` / `مستهلك X% · حد التحويل إلى Gemini عند $180 (متبقٍ $Y)` / الشارات: `وضع طبيعي`، `اقترب من الحد`، `تم التحويل لـ Gemini` |
| الكارت 3 | `الأسئلة والاستدعاءات` / `اليوم: X · استدعاءات النماذج: Y · ناجح: N` / شارة: `نسبة النجاح X%` |
| الكارت 4 | `متوسط تكلفة السؤال` / `الإدخال: X · الإخراج: Y رمز` |
| عنوان الرسم | `التكلفة والأسئلة اليومية` / `الأعلى: $X · المتوسط اليومي: $Y` / أزرار: `التكلفة ($)`، `الأسئلة`، `عرض كجدول` |
| عناوين الجداول | `الاستهلاك حسب الشركة`، `الاستهلاك حسب النموذج وحالة التنفيذ`، `سجل الأسئلة الأخيرة` |
| حالات `outcome` | `ok` ← `ناجح` · `fallback` ← `تحويل لـ Gemini` · `error` ← `خطأ` |
| حالات `status` داخل التفاصيل | `ok` ← `مكتمل` · `insufficient_data` ← `بيانات غير كافية` · `refused` ← `مرفوض حسب القواعد` · `data_unavailable` ← `بيانات الشركة غير متاحة` · `quota_exceeded` ← `تجاوز الحد اليومي` |
| مذكرة التسعير (المعدّلة) | `التكاليف المعروضة تقديرية، وتُحسب من عدد الرموز وفق التعرفة المعتمدة حاليًا لنموذج claude-sonnet-5-5: $2 لكل مليون رمز إدخال، و$10 لكل مليون رمز إخراج. استهلاك نموذج Gemini البديل غير مسعّر هنا ويظهر بقيمة $0.00. تُحتسب المجاميع لأسئلة «اسأل بياناتك» فقط، والمرجع المالي الرسمي هو فاتورة console.anthropic.com.` |

---

## 5. فهرس لقطات الشاشة المحفوظة (Artifacts)

جميع اللقطات محفوظة في `/opt/cursor/artifacts/`:

### أ) لقطات بقية شاشات بوابة مدير النظام (`1280x800`)
- `admin-00-login-gate-cold-default.png` — فتح `/admin` مباشرة (يثبت عيب الإنجليزية/LTR الافتراضي وخلط اللغات)
- `admin-01-login-gate.png` — بوابة دخول المشرف العام بعد تفعيل العربية RTL (يثبت بقاء النموذج بالإنجليزية)
- `admin-02-forgot-password.png` — شاشة نسيت كلمة المرور (`portal=admin`) بالعربية RTL
- `admin-03-dashboard-top.png` — أعلى لوحة مدير النظام (`SuperAdminScreen`: الهيدر، `SystemVersionCard`، و4 كروت)
- `admin-04-companies-list.png` — قسم الشركات المسجلة وبواباتها
- `admin-05-new-company-wizard.png` — نافذة معالج إضافة شركة جديدة
- `admin-06-edit-company-dialog.png` — نافذة تعديل بيانات الشركة
- `admin-07-reset-password-modal.png` — نافذة توليد كلمة مرور مؤقتة جديدة
- `admin-08-delete-company-confirm.png` — حوار تأكيد حذف الشركة وإيقاف بوابتها
- `admin-09-audit-logs.png` — لوحة سجل التدقيق الأمني (`AuditLogsPanel`)
- `admin-10-reset-password-link.png` — شاشة تعيين كلمة مرور جديدة (`portal=admin`)

### ب) لقطات صفحة «استهلاك الذكاء الاصطناعي» (`1280x800` و`390x844`)
- **الحالة الافتراضية (`1280x800`):** `ai-usage-default-1280-01-top.png`، `ai-usage-default-1280-02-mid.png`، `ai-usage-default-1280-03-bottom.png`
- **الحالة الافتراضية (`390x844`):** `ai-usage-default-390-01-top.png`، `ai-usage-default-390-02-kpis-chart.png`، `ai-usage-default-390-03-tables.png`، `ai-usage-default-390-04-bottom.png`
- **الحالة الفارغة (`1280x800`):** `ai-usage-empty-1280-01-top.png`، `ai-usage-empty-1280-02-bottom.png`
- **الحالة الفارغة (`390x844`):** `ai-usage-empty-390-01-top.png`، `ai-usage-empty-390-02-mid.png`، `ai-usage-empty-390-03-bottom.png`
- **حالة الصفوف الكثيرة (`1280x800`):** `ai-usage-many-1280-01-top.png`، `ai-usage-many-1280-02-tenants.png`، `ai-usage-many-1280-03-models-recent.png`، `ai-usage-many-1280-04-recent-bottom.png`
- **حالة الصفوف الكثيرة (`390x844`):** `ai-usage-many-390-01-top.png`، `ai-usage-many-390-02-kpis-chart.png`، `ai-usage-many-390-03-tenants.png`، `ai-usage-many-390-04-recent.png`
