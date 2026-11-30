# Phase 0: الأسس (Foundations) — اللي اتعمل فعلًا

الملف ده بيوثّق تنفيذ Phase 0 من [`adoption-plan.md`](adoption-plan.md) (القسم 4). الشغل كله **إضافة جنب القديم**: مفيش صفحة اتعدّلت، و`M3Spacing` و`M3Shape` و`M3Motion` و`M3Layout` و`M3StatusColors` اتساب زي ما هو.

## الملفات الجديدة

| الملف | المحتوى |
| --- | --- |
| `lib/core/design/tokens.dart` | `TashilSpacing` (شبكة 4dp)، `TashilDividerInset`، `TashilRadius`، `TashilSizes` (من غير مقاسات الـ POS)، `TashilContrast` (standard / medium / high + `ratio()`) |
| `lib/core/design/semantic_colors.dart` | `TashilSemanticColors` (success / warning / info بأدوار كاملة، ثابتة مش بتتبع الـ tenant) + `TashilTone` |
| `lib/core/design/typography.dart` | `TashilType`: مقياس الـ15 نمط، الوزن المؤكد، ارتفاع السطر العربي، `tabular()`، حد أقصى w700 |
| `lib/core/design/motion.dart` | `TashilSpring` (9 springs)، `TashilEasing` (6)، `TashilMotion.scaled(context, d)` |
| `lib/core/design/layout.dart` | `TashilBreakpoint`، `TashilLayoutMetrics`، `TashilNavigationMode`، `TashilPaneLayout`، `TashilDensity` |
| `lib/core/design/digits.dart` | `TashilDigits.toWestern()` لتطبيع الأرقام الهندية في الإدخال |
| `lib/features/playground/` + `lib/main_playground.dart` | الـ Playground (5 تابات: ألوان، خطوط، مسافات وأشكال، حركة، تخطيط) |
| `assets/fonts/cairo/` | Cairo ثابت بأوزان 400/500/600/700 + رخصة OFL |
| `test/design/` | 95 اختبار للـ tokens والـ theme والـ layout والـ Playground والخط المدمج |

## حالة بنود الخطة

| # | البند | الحالة | ملاحظة |
| --- | --- | --- | --- |
| 0.1 | `TashilSpacing` / `TashilRadius` / `TashilSizes` | تم | `TashilSpacing.legacyRename` فيها خريطة الأسماء (نفس القيمة بالـ dp) للـ codemod |
| 0.2 | codemod المسافات | مؤجل | الخريطة جاهزة، السكريبت لسه |
| 0.3 | دمج الألوان | جزئي | `TashilSemanticColors` + `TashilContrast` اتضافوا. `M3Palette` و`M3StatusColors` و`M3AccentRoles` لسه منفصلين، و`TashilChartColors` لسه |
| 0.4 | typography | جزئي | `TashilType` بقى مصدر المقياس و`app_theme` بيبنيه منه **بنفس القيم القديمة بالظبط** (اختبار بيجمّد الأحجام والأوزان والارتفاعات والألوان). ارتفاع السطر العربي +7% ورا `AppTheme.light(arabicLineHeight: true)` ومقفول افتراضيًا. `M3FontSize` و`M3TextVariants` لسه |
| 0.5 | Cairo مدمج | تم (جزئي) | شوف تحت |
| 0.6 | motion | تم للـ tokens | تحويل الـ `Duration`/`Curves` الحرفية في الصفحات لسه |
| 0.7 | layout | جزئي | نفس حدود الدليل (600/840/1200/1600) ونفس حدود `M3WindowSizeClass` (اختبار بيقارنهم كل 10dp). الأعمدة والهوامش من جدول الدليل. `M3Layout` والـ breakpoints المحلية (768، 580، 960) ما اتلمستش |
| 0.8 | `Locale('ar','EG')` عام | مؤجل | ده اللي بيغيّر كل الـ pickers. اتضاف بس `TashilDigits` |
| 0.9 | `TashilTheme` | جزئي | `AppTheme.light/dark` اتزوّد فيهم `contrast` و`arabicLineHeight` وبقى فيهم `TashilSemanticColors`. `ThemeMode.light` لسه ثابت، و`Theme(AppTheme.light)` المتكرر لسه |
| 0.10 | Playground | تم | نقطة دخول منفصلة، مش في الـ build المنشور |
| 0.11 | حراس الاتفاقيات | مؤجل | اتضاف `lib/core/design/` لـ allowlist الـ `Color(0x…)` بس |

## Cairo المدمج

- **إزاي:** `google_fonts` بيدوّر في الـ assets على ملف باسم `Cairo-<Weight>.ttf` قبل ما يروح للنت. فحطينا 4 نسخ ثابتة (طالعة من الخط المتغير `test/fonts/Cairo-Variable.ttf` بـ `fontTools.varLib.instancer`، نفس تغطية الحروف). مفيش تغيير في الكود: نفس أسماء العائلات (`Cairo_regular`، `Cairo_500`…).
- **الأثر على الإنتاج:** الـ theme بيطلب Regular و Medium بس، فالمتصفح بيحمّل ملفين من `/assets/assets/fonts/cairo/` بدل طلب من `fonts.gstatic.com`. على login بنفس اللقطتين (إنجليزي وعربي) الفرق **صفر بكسل** بين الـ build القديم والجديد.
- **الحجم:** `main.dart.js` زاد حوالي 1KB. مجلد `build/web` زاد حوالي 650KB (4 ملفات × 160KB، بتتحمّل عند الطلب بس).
- **متبقي (متاجّل عمدًا):**
  - `<link>` Google Fonts في `web/index.html` لسه موجود. الـ engine لسه بيطلب Roboto وNoto Sans Arabic كـ fallback للحروف الناقصة. شيلهم بعد ما نقيس على بيئة حقيقية.
  - `allowRuntimeFetching` لسه شغال كشبكة أمان لوزن غير مدمج (مثلاً w800 لو حد استخدم `GoogleFonts.cairo(fontWeight: w800)` مباشرة، وده مش بيحصل دلوقتي). الصفحات بتستخدم `copyWith(fontWeight:)` على ستايلات الـ theme، فالأوزان w800/w900 فيها بتتحول لـ faux-bold زي ما كانت.
- **في الاختبارات:** `test/flutter_test_config.dart` بيخبّي الخط المدمج عن `google_fonts` عشان اختبارات الـ fit والـ snapshots تفضل بتقيس بنفس الخط اللي كانت بتقيس بيه (لما شغّلنا الخط الحقيقي فيها، 3 اختبارات اتغيرت). `test/design/bundled_cairo_test.dart` بيشغّل الـ manifest الحقيقي ويثبت إن الخط المدمج بيتحمّل من غير شبكة.

## تشغيل الـ Playground

```bash
cd tashil_web
flutter run -d chrome -t lib/main_playground.dart
```

- مش بيتفتح من `lib/main.dart` ولا فيه route ليه في الإنتاج. اختبار (`playground_test.dart`) بيفشل لو أي ملف خارج `features/playground` استورده.
- لو حد عمل release build من نقطة الدخول دي من غير `--dart-define=TASHIL_PLAYGROUND=true` هيشوف رسالة "Playground is available in debug builds only".
- فيه مفاتيح: فاتح/غامق، تباين standard/medium/high، وارتفاع السطر العربي +7%.

## التغييرات المرئية في الصفحات الحالية

**مفيش.** اتتحقق بـ:
1. اختبار بيجمّد قيم الـ `TextTheme` القديمة (حجم، وزن، ارتفاع، لون، letterSpacing، fallback).
2. `text_style_snapshot_test` والـ 1100+ اختبار الموجودين من غير تعديل.
3. مقارنة لقطة login (إنجليزي وعربي، 1280×800) بين `main` والفرع بعد `flutter build web`: الفرق صفر بكسل.

## ملاحظات لـ Phase 1

- **`FilterChip` بنص عربي صرف** بيرسم حافة باهتة (fade) على CanvasKit في الـ Playground حتى لما النص ماشي في الشريحة. السبب مش `letterSpacing` (جرّبناه). الحل المؤقت في الـ Playground: `Text(softWrap: false, overflow: TextOverflow.visible)`. لازم `TashilFilterChipGroup` يعمل نفس الحاجة أو يزوّد padding.
- `TashilSemanticColors.warning` أغمق من `M3StatusColors.warning` القديم (الأول من `#B26A00` بحسب الدليل، التاني من `#F9A825`). الصفحات اللي هتتنقل هتشوف الفرق ده.
