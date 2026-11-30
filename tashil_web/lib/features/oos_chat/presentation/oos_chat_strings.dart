import 'package:flutter/widgets.dart';

/// Arabic-first copy for the OOS data chat, with an English set. The language is
/// chosen by the nearest [OosChatLanguage] (the chat header toggle) and defaults
/// to Arabic. The app-wide `Locale` is deliberately ignored: it defaults to `en`
/// while every page of the product is Arabic.
class OosChatStrings {
  const OosChatStrings._(this._en);

  final bool _en;

  static const OosChatStrings ar = OosChatStrings._(false);
  static const OosChatStrings en = OosChatStrings._(true);

  static OosChatStrings of(BuildContext context) =>
      OosChatLanguage.of(context) ? en : ar;

  String _t(String ar, String en) => _en ? en : ar;

  bool get isEnglish => _en;

  // Header
  String get title => _t('اسأل بياناتك', 'Ask your data');
  String get languageToggle => _t('English', 'العربية');
  String get languageToggleTooltip =>
      _t('Switch to English', 'التبديل إلى العربية');
  String get subtitle => _t(
        'اسأل عن النواقص والمبيعات بالعربي، والأرقام كلها من مخزن البيانات مباشرة',
        'Ask about stock-outs and sales. Every figure comes straight from the data warehouse',
      );
  String quotaChip(int remaining, int limit) => _t(
        'المتبقي اليوم: $remaining من $limit',
        'Left today: $remaining of $limit',
      );
  String get quotaLabel => _t('الأسئلة المتبقية اليوم', 'Questions left today');

  // Composer
  String get composerLabel => _t('اكتب سؤالك', 'Type your question');
  String get composerHint => _t(
        'مثال: ما أكثر الأصناف نقصًا هذا الشهر؟',
        'Example: Which items are out of stock most this month?',
      );
  String get send => _t('اسأل', 'Ask');
  String get sending => _t('جاري التحليل', 'Analyzing');
  String get composerHelper => _t(
        'للقراءة فقط. لا يمكن تعديل البيانات من هنا',
        'Read-only. Data cannot be changed from here',
      );

  // Empty thread
  String get emptyTitle => _t('ابدأ بسؤال عن بياناتك', 'Start with a question');
  String get emptyMessage => _t(
        'اختر سؤالًا من القائمة أو اكتب سؤالك',
        'Pick a suggestion or type your own',
      );
  List<String> get defaultSuggestions => _en
      ? const [
          'Which brands have the highest out-of-stock rate this month?',
          'Which branches lost the most sales to stock-outs?',
          'How did on-shelf availability change versus last month?',
        ]
      : const [
          'ما أكثر العلامات التجارية نقصًا في المخزون هذا الشهر؟',
          'ما الفروع الأكثر خسارة في المبيعات بسبب النواقص؟',
          'كيف تغيّر توافر الأصناف على الرفوف مقارنة بالشهر الماضي؟',
        ];

  // Turn
  String get thinking => _t('جاري تحليل سؤالك من بيانات الشركة',
      'Analyzing your question against company data');
  String get you => _t('سؤالك', 'Your question');

  // Statuses
  String get insufficientTitle =>
      _t('البيانات غير كافية للإجابة', 'Not enough data to answer');
  String get insufficientBody => _t(
        'لم نجد بيانات كافية في المخزن لهذا السؤال. جرّب فترة أو علامة تجارية مختلفة',
        'The warehouse has no sufficient data for this question. Try a different period or brand',
      );
  String get refusedTitle =>
      _t('لا يمكن تنفيذ هذا الطلب', 'This request cannot be run');
  String get refusedBody => _t(
        'المحادثة للقراءة فقط ولا تنفّذ تعديلات أو استعلامات مباشرة',
        'Chat is read-only and does not run changes or raw queries',
      );
  String get quotaTitle =>
      _t('وصلت للحد اليومي للأسئلة', 'Daily question limit reached');
  String quotaBody(int limit) => _t(
        'استخدمت كل أسئلة اليوم ($limit). تتجدد الحصة الساعة 00:00 بتوقيت UTC',
        'You used all of today\'s $limit questions. The limit resets at 00:00 UTC',
      );
  String get quotaBodyNoLimit => _t(
        'استخدمت كل أسئلة اليوم. تتجدد الحصة الساعة 00:00 بتوقيت UTC',
        'You used all of today\'s questions. The limit resets at 00:00 UTC',
      );
  String get errorTitle =>
      _t('تعذر الحصول على الإجابة', 'Could not get an answer');
  String get errorNetwork => _t(
        'تعذر الاتصال بالخادم. تأكد من الاتصال بالإنترنت وحاول مرة أخرى',
        'Could not reach the server. Check your connection and try again',
      );
  String get errorGeneric => _t(
        'حدث خطأ غير متوقع. حاول مرة أخرى بعد قليل',
        'Something went wrong. Try again in a moment',
      );
  String get errorUnauthorized => _t(
        'انتهت الجلسة أو لا تملك صلاحية. سجّل الدخول مرة أخرى',
        'Your session expired or you lack access. Sign in again',
      );
  String get retry => _t('إعادة المحاولة', 'Try again');
  String get dismiss => _t('إخفاء', 'Dismiss');

  // Disabled backend
  String get disabledTitle =>
      _t('الخدمة غير مفعّلة بعد', 'Service not enabled yet');
  String get disabledBody => _t(
        'محادثة البيانات غير مفعّلة حاليًا في هذه البيئة. سنخبرك فور تفعيلها',
        'Data chat is not enabled in this environment yet. It will appear here once it is on',
      );
  String get checkAgain => _t('تحقق مرة أخرى', 'Check again');
  String get loadingService =>
      _t('جاري التحقق من الخدمة', 'Checking the service');

  // Report
  String get readOnly => _t('للقراءة فقط', 'Read-only');
  String get summary => _t('الملخص', 'Summary');
  String get findings => _t('الملاحظات', 'Findings');
  String get recommendations => _t('التوصيات', 'Recommendations');
  String get tables => _t('الجداول', 'Tables');
  String get charts => _t('الرسوم البيانية', 'Charts');
  String get evidence => _t('الأرقام المرجعية', 'Referenced figures');
  String sources(int n) => _t('المصادر ($n)', 'Sources ($n)');
  String model(String m) => _t('النموذج: $m', 'Model: $m');
  String generatedAt(String when) => _t('أُنشئ في $when', 'Generated $when');
  String get cached => _t('من الذاكرة المؤقتة', 'From cache');
  String truncated(int shown, int total) => _t(
        'يعرض أول $shown من $total صفًا',
        'Showing first $shown of $total rows',
      );
  String get rowsLabel => _t('عدد الصفوف', 'Rows');
  String get tablesUsed => _t('الجداول', 'Tables');
  String get period => _t('الفترة', 'Period');
  String get lastIngested => _t('آخر تحديث للبيانات', 'Data last updated');
  String get queriedAt => _t('وقت الاستعلام', 'Queried at');
  String priority(String p) => switch (p) {
        'high' => _t('أولوية عالية', 'High priority'),
        'medium' => _t('أولوية متوسطة', 'Medium priority'),
        'low' => _t('أولوية منخفضة', 'Low priority'),
        _ => _t('توصية', 'Recommendation'),
      };
  String severity(String s) => switch (s) {
        'critical' => _t('حرج', 'Critical'),
        'warning' => _t('تحذير', 'Warning'),
        'positive' => _t('إيجابي', 'Positive'),
        _ => _t('معلومة', 'Info'),
      };
  String chartSemantics(String title) =>
      _t('رسم بياني: $title', 'Chart: $title');
  String get chartNoData => _t('لا توجد بيانات للرسم', 'No data to chart');

  // Saved reports
  String get savedTitle => _t('التقارير المحفوظة', 'Saved reports');
  String savedTitleCount(int n) =>
      _t('التقارير المحفوظة ($n)', 'Saved reports ($n)');
  String get savedPrivate => _t('خاصة بك فقط', 'Private to you');
  String get savedEmptyTitle => _t('لا توجد تقارير محفوظة', 'No saved reports');
  String get savedEmptyBody => _t(
        'احفظ أي إجابة لتجدها هنا لاحقًا',
        'Save an answer to find it here later',
      );
  String get savedLoadError =>
      _t('تعذر تحميل التقارير المحفوظة', 'Could not load saved reports');
  String get refresh => _t('تحديث', 'Refresh');
  String get open => _t('فتح', 'Open');
  String get save => _t('حفظ التقرير', 'Save report');
  String get saved => _t('محفوظ', 'Saved');
  String get saveDialogTitle => _t('حفظ التقرير', 'Save report');
  String get saveNameLabel => _t('اسم التقرير', 'Report name');
  String get saveModeLabel => _t('طريقة الحفظ', 'Save mode');
  String get modeSnapshot => _t('لقطة ثابتة', 'Snapshot');
  String get modeSnapshotHint => _t(
        'يحفظ الأرقام كما هي الآن',
        'Keeps the figures exactly as they are now',
      );
  String get modeRerun => _t('إعادة تشغيل', 'Re-run');
  String get modeRerunHint => _t(
        'يعيد السؤال على بيانات حديثة عند الطلب',
        'Asks the question again on fresh data on demand',
      );
  String get saveConfirm => _t('حفظ', 'Save');
  String get cancel => _t('إلغاء', 'Cancel');
  String get pin => _t('تثبيت', 'Pin');
  String get unpin => _t('إلغاء التثبيت', 'Unpin');
  String get pinned => _t('مثبّت', 'Pinned');
  String get rename => _t('إعادة تسمية', 'Rename');
  String get renameDialogTitle => _t('إعادة تسمية التقرير', 'Rename report');
  String get renameConfirm => _t('حفظ الاسم', 'Save name');
  String get nameRequired => _t('الاسم مطلوب', 'Name is required');
  String get rerun => _t('إعادة التشغيل', 'Re-run');
  String get switchToSnapshot =>
      _t('تحويل إلى لقطة ثابتة', 'Switch to snapshot');
  String get switchToRerun => _t('تحويل إلى إعادة تشغيل', 'Switch to re-run');
  String get delete => _t('حذف', 'Delete');
  String get deleteTitle => _t('حذف التقرير؟', 'Delete this report?');
  String deleteBody(String name) => _t(
        'سيُحذف التقرير "$name" نهائيًا ولا يمكن التراجع',
        'The report "$name" will be deleted permanently',
      );
  String get moreActions => _t('المزيد من الإجراءات', 'More actions');
  String get lastRun => _t('آخر تشغيل', 'Last run');
  String get savedSnapshotBanner => _t('تقرير محفوظ', 'Saved report');
  String get showSaved => _t('التقارير المحفوظة', 'Saved reports');

  // Feedback
  String get savedOk => _t('تم حفظ التقرير', 'Report saved');
  String get renamedOk => _t('تمت إعادة التسمية', 'Report renamed');
  String get deletedOk => _t('تم حذف التقرير', 'Report deleted');
  String get rerunOk =>
      _t('تم تحديث التقرير ببيانات جديدة', 'Report refreshed with fresh data');
  String get pinnedOk => _t('تم تثبيت التقرير', 'Report pinned');
  String get unpinnedOk => _t('أُلغي تثبيت التقرير', 'Report unpinned');
  String get modeChangedOk => _t('تم تغيير طريقة الحفظ', 'Save mode changed');
  String get tooLarge => _t(
        'حجم التقرير يتجاوز الحد المسموح للحفظ',
        'The report is too large to save',
      );
  String get notFound =>
      _t('التقرير المحفوظ غير موجود', 'Saved report not found');
  String get actionFailed =>
      _t('تعذر إتمام العملية. حاول مرة أخرى', 'The action failed. Try again');
}

/// Supplies the chat language to descendants. `english == false` is Arabic.
class OosChatLanguage extends InheritedWidget {
  const OosChatLanguage({
    super.key,
    required this.english,
    required super.child,
  });

  final bool english;

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<OosChatLanguage>()?.english ??
      false;

  @override
  bool updateShouldNotify(OosChatLanguage oldWidget) =>
      english != oldWidget.english;
}
