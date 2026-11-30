# Phase 2: الـ Shell والتنقل

حالة التنفيذ لكل PR في Phase 2 من [`adoption-plan.md`](adoption-plan.md).

| PR | المحتوى | الحالة |
| --- | --- | --- |
| 2a | شيل الـ Drawer على compact (<600): القايمة كلها في ورقة "More"، ومعاها الملف الشخصي وتسجيل الخروج | PR 2a |
| 2b | Rail مطوي 96 من 600 لحد 1199، وممدود 240 من 1200 | لاحقًا |

## PR 2a: لا Drawer على compact

- `NavigationDrawer` وزرار الـ hamburger اتشالوا من `AppShell`. الأقسام كلها (نفس `navSectionChildren`) في ورقة "More" اللي بتفتح من الشريط السفلي، وبقت `showTashilBottomSheet` (drag handle، عرض أقصى 640dp، safe area).
- الورقة اتضاف فيها اللي كان في الـ Drawer بس: الملف الشخصي، لوحة الأدمن (للسوبر أدمن)، تسجيل الخروج (`TestIds.logout` محفوظ). الـ AppBar فيه الملف الشخصي والأدمن زي ما كان.
- معرّفات `nav-*`: الورقة بتعلّم الوجهات اللي مش على الشريط السفلي بس، فكل معرّف ظاهر مرة واحدة (`nav_semantics_uniqueness_test`). حالة الـ Drawer اتشالت من الاختبار.
- اتشالت أوزان `w800/w600` اللي في عناصر الورقة (الدليل بيحدد الحد الأقصى بـ w700).

### اختبارات اتعدّلت عمدًا
`navigation_destinations_test` و`nav_semantics_uniqueness_test` و`sidebar_sections_test`: الـ Drawer اتبدّل بورقة "More"، وإضافة اختبار إن الورقة فيها الملف الشخصي وتسجيل الخروج وإن مفيش `NavigationDrawer` ولا hamburger.

### مأجّل
- ارتفاع الشريط السفلي 64dp وإخفاؤه مع الـ scroll (C-17).
- `AdaptiveNavigationScaffold` كويدجت واحد (بيتعمل مع 2b).
