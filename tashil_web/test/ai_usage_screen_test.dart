import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:tashil_web/core/design/components/tashil_data_table.dart';
import 'package:tashil_web/core/design/components/tashil_kpi_card.dart';
import 'package:tashil_web/core/network/api_client.dart';
import 'package:tashil_web/core/theme/app_theme.dart';
import 'package:tashil_web/features/super_admin/data/ai_usage_models.dart';
import 'package:tashil_web/features/super_admin/data/ai_usage_repository.dart';
import 'package:tashil_web/features/super_admin/presentation/screens/ai_usage_screen.dart';

Map<String, dynamic> _recent({
  required String at,
  String tenant = 'adeco',
  String user = 'user-adeco-admin-01',
  String provider = 'anthropic',
  String model = 'claude-sonnet-5-5',
  int input = 11915,
  int output = 1500,
  double cost = 0.0388,
  String outcome = 'ok',
  String status = 'ok',
  int ms = 9000,
  String report = 'rep_1',
  String q = 'ما أكثر الأصناف المعرضة لانعدام المخزون؟',
}) =>
    {
      'created_at': at,
      'tenant_id': tenant,
      'user_id': user,
      'provider': provider,
      'model': model,
      'ai_calls': 2,
      'input_tokens': input,
      'output_tokens': output,
      'cost_usd': cost,
      'outcome': outcome,
      'status': status,
      'duration_ms': ms,
      'report_id': report,
      'question_preview': q,
    };

Map<String, dynamic> _payload({
  String month = '2026-12',
  bool current = true,
  double spend = 12.5,
  bool switched = false,
  bool truncated = false,
  bool empty = false,
  List<Map<String, dynamic>>? days,
  List<Map<String, dynamic>>? recent,
}) =>
    {
      'month': month,
      'is_current_month': current,
      'truncated': truncated,
      'spend': {
        'month_spend_usd': spend,
        'ledger_spend_usd': spend,
        'ledger_available': true,
        'logged_spend_usd': spend,
        'monthly_credit_usd': 200.0,
        'credit_remaining_usd': 200.0 - spend,
        'credit_used_pct': spend / 2,
        'switch_budget_usd': 180.0,
        'switch_budget_remaining_usd': 180.0 - spend,
        'switched_to_gemini': switched,
      },
      'questions': {
        'month': empty ? 0 : 130,
        'today': empty ? 0 : 7,
        'ai_questions': empty ? 0 : 125,
        'avg_cost_usd': empty ? 0 : 0.1,
      },
      'tokens': {'input': 1234567, 'output': 89000, 'ai_calls': 250},
      'pricing': {
        'provider': 'anthropic',
        'model': 'claude-sonnet-5-5',
        'input_usd_per_mtok': 2.0,
        'output_usd_per_mtok': 10.0,
        'source_url': 'https://docs.anthropic.com/en/docs/about-claude/pricing',
      },
      'by_tenant': empty
          ? []
          : [
              {
                'key': 'adeco',
                'questions': 100,
                'ai_calls': 200,
                'input_tokens': 1000000,
                'output_tokens': 70000,
                'cost_usd': 10.0
              },
              {
                'key': 'pepsi',
                'questions': 30,
                'ai_calls': 50,
                'input_tokens': 234567,
                'output_tokens': 19000,
                'cost_usd': 2.5
              },
            ],
      'by_day': days ??
          (empty
              ? []
              : [
                  for (var i = 1; i <= 2; i++)
                    {
                      'key': '2026-12-0$i',
                      'questions': i,
                      'ai_calls': i * 2,
                      'input_tokens': i * 1000,
                      'output_tokens': i * 100,
                      'cost_usd': i * 1.0,
                    },
                ]),
      'by_model': empty
          ? []
          : [
              {
                'key': 'anthropic/claude-sonnet-5-5',
                'provider': 'anthropic',
                'model': 'claude-sonnet-5-5',
                'questions': 120,
                'ai_calls': 240,
                'input_tokens': 1200000,
                'output_tokens': 85000,
                'cost_usd': 12.5
              },
              {
                'key': 'gemini/gemini-3.8-flash',
                'provider': 'gemini',
                'model': 'gemini-3.8-flash',
                'questions': 10,
                'ai_calls': 10,
                'input_tokens': 34567,
                'output_tokens': 4000,
                'cost_usd': 0.0
              },
            ],
      'by_outcome': empty ? {} : {'ok': 120, 'fallback': 10},
      'recent': recent ??
          (empty
              ? []
              : [
                  _recent(at: '2026-12-02T10:05:00Z'),
                  _recent(
                    at: '2026-12-01T10:00:00Z',
                    tenant: 'pepsi',
                    user: 'u2',
                    provider: 'gemini',
                    model: 'gemini-3.8-flash',
                    input: 4321,
                    output: 300,
                    cost: 0,
                    outcome: 'fallback',
                    status: 'data_unavailable',
                    ms: 5000,
                    report: 'rep_2',
                    q: '',
                  ),
                ]),
    };

class _FakeRepo implements AiUsageRepository {
  _FakeRepo(this.handler);

  final Future<AiUsageSummary> Function(String? month) handler;
  final List<String?> months = [];

  @override
  Future<AiUsageSummary> load({String? month}) {
    months.add(month);
    return handler(month);
  }
}

Future<List<TenantProfileModel>> _tenants() async => [
      TenantProfileModel(
          tenantId: 'adeco',
          displayName: 'أديكو (مثال)',
          slug: 'tenant-adeco',
          portalUrl: '',
          brandSeedColor: '#35A211'),
      TenantProfileModel(
          tenantId: 'tenant-pepsi',
          displayName: 'بيبسي (مثال)',
          slug: 'tenant-pepsi',
          portalUrl: '',
          brandSeedColor: '#B91C1C'),
    ];

Widget _app(
  AiUsageRepository repo, {
  VoidCallback? onBack,
  Future<List<TenantProfileModel>> Function()? tenants = _tenants,
}) =>
    MaterialApp(
      theme: AppTheme.light(),
      home: AiUsageScreen(
        repository: repo,
        onBack: onBack,
        loadTenants: tenants,
        now: () => DateTime.utc(2026, 12, 2, 12),
      ),
    );

String _textOf(WidgetTester tester, String key) =>
    tester.widget<Text>(find.byKey(ValueKey(key))).data!;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  Future<void> setSize(WidgetTester tester, Size size) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
  }

  Future<_FakeRepo> pumpDefault(WidgetTester tester,
      {Size size = const Size(1280, 4000),
      Map<String, dynamic> Function(String? m)? payload}) async {
    await setSize(tester, size);
    final repo = _FakeRepo(
        (m) async => AiUsageSummary.fromJson((payload ?? (_) => _payload())(m)));
    await tester.pumpWidget(_app(repo));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    return repo;
  }

  test('AiUsageSummary parses the backend payload, including the rate source',
      () {
    final s = AiUsageSummary.fromJson(_payload());
    expect(s.month, '2026-12');
    expect(s.spend.creditRemainingUsd, 187.5);
    expect(s.questions.month, 130);
    expect(s.byTenant.first.key, 'adeco');
    expect(s.byModel[1].provider, 'gemini');
    expect(s.byOutcome['fallback'], 10);
    expect(s.recent.first.createdAt, DateTime.utc(2026, 12, 2, 10, 5));
    expect(s.pricing.outputUsdPerMTok, 10.0);
    expect(s.pricing.sourceUrl,
        'https://docs.anthropic.com/en/docs/about-claude/pricing');
  });

  testWidgets('desktop: header, KPIs, chart, three full-width tables, note',
      (tester) async {
    final repo = await pumpDefault(tester);
    expect(repo.months, ['2026-12']);
    expect(
        Directionality.of(
            tester.element(find.byKey(const ValueKey('ai_usage_screen')))),
        TextDirection.rtl);
    expect(find.text('استهلاك الذكاء الاصطناعي'), findsOneWidget);
    expect(find.byType(TashilKpiCard), findsNWidgets(4));

    expect(_textOf(tester, 'ai_usage_kpi_spend'), r'$12.50');
    expect(find.text('مصروف الشهر'), findsOneWidget);
    expect(_textOf(tester, 'ai_usage_remaining_value'), r'$187.50');
    final progress = tester.widget<LinearProgressIndicator>(
        find.byKey(const ValueKey('ai_usage_credit_progress')));
    expect(progress.value, closeTo(12.5 / 200, 1e-9));
    expect(find.text('وضع طبيعي'), findsOneWidget);
    expect(_textOf(tester, 'ai_usage_kpi_remaining_detail'),
        contains('حد التحويل إلى Gemini عند \u2066\$180\u2069'));
    expect(_textOf(tester, 'ai_usage_kpi_questions'), '130');
    expect(_textOf(tester, 'ai_usage_kpi_questions_detail'),
        allOf(contains('اليوم: 7'), contains('استدعاءات النماذج: 250')));
    expect(_textOf(tester, 'ai_usage_kpi_avg'), r'$0.100');
    expect(_textOf(tester, 'ai_usage_kpi_avg_detail'),
        contains('\u20661.23M\u2069'));

    // Daily chart: zero-filled to "today" (2 Dec), peak in the header.
    expect(find.byKey(const ValueKey('ai_usage_daily_chart')), findsOneWidget);
    expect(find.byKey(const ValueKey('ai_usage_bar_2026-12-02')), findsOneWidget);
    expect(
        tester
            .getSize(find.byKey(const ValueKey('ai_usage_bar_2026-12-02')))
            .height,
        greaterThan(tester
            .getSize(find.byKey(const ValueKey('ai_usage_bar_2026-12-01')))
            .height));
    expect(_textOf(tester, 'ai_usage_daily_max'), contains('2 ديسمبر'));

    // Tables are stacked full width, in order.
    final tenant = tester.getRect(find.byKey(const ValueKey('ai_usage_tenant_table')));
    final model = tester.getRect(find.byKey(const ValueKey('ai_usage_model_table')));
    final recent = tester.getRect(find.byKey(const ValueKey('ai_usage_recent_table')));
    expect(tenant.width, moreOrLessEquals(model.width));
    expect(model.width, moreOrLessEquals(recent.width));
    expect(tenant.bottom, lessThan(model.top));
    expect(model.bottom, lessThan(recent.top));

    // Company names from the tenants call; ids underneath.
    expect(find.text('أديكو (مثال)'), findsWidgets);
    expect(find.text('بيبسي (مثال)'), findsWidgets);
    expect(find.text('1,000,000'), findsOneWidget);
    expect(find.text('70,000'), findsOneWidget);
    expect(find.text('80.0%'), findsOneWidget);
    expect(find.text('الإجمالي'), findsNWidgets(2));
    expect(_textOf(tester, 'ai_usage_tenant_total_cost'), r'$12.50');

    // Models: clean names with a provider tag, Gemini is unpriced.
    expect(find.text('claude-sonnet-5-5'), findsOneWidget);
    expect(find.text('gemini-3.8-flash'), findsOneWidget);
    expect(find.text('Anthropic مدفوع'), findsOneWidget);
    expect(find.text('Gemini بديل'), findsOneWidget);
    expect(find.text('غير مسعّر'), findsOneWidget);
    expect(find.text('ناجح: 120'), findsOneWidget);

    // Recent: Cairo date and time apart, tokens in separate columns.
    expect(find.text('2026-12-02'), findsOneWidget);
    expect(find.text('12:05'), findsOneWidget);
    expect(find.text('11,915'), findsOneWidget);
    expect(find.text('1,500'), findsOneWidget);
    expect(find.text('9.0 ث'), findsOneWidget);
    expect(find.text(r'$0.0388'), findsOneWidget);
    expect(find.text('— (بدون نص مسجّل)'), findsOneWidget);
    expect(find.text('تحويل لـ Gemini'), findsOneWidget);

    final note = _textOf(tester, 'ai_usage_pricing_text');
    expect(note, contains('تقديرية'));
    expect(note, contains('\u2066\$2\u2069 لكل مليون رمز إدخال'));
    expect(note, contains('\u2066\$10\u2069 لكل مليون رمز إخراج'));
    expect(note, contains('docs.anthropic.com/en/docs/about-claude/pricing'));
    expect(note, isNot(contains('console.anthropic.com')));
    expect(note, isNot(contains('الكود')));
    expect(find.byKey(const ValueKey('ai_usage_switched')), findsNothing);
    expect(find.byKey(const ValueKey('ai_usage_clear_filters')), findsNothing);
  });

  testWidgets('company table: report density, totals row, headings over values',
      (tester) async {
    await pumpDefault(tester);
    final table = find.byKey(const ValueKey('ai_usage_tenant_table'));
    final dt = tester.widget<DataTable>(
        find.descendant(of: table, matching: find.byType(DataTable)));
    expect(dt.dataRowMinHeight, TashilDataTable.reportRowHeight);
    expect(dt.headingRowHeight, TashilDataTable.reportHeadingHeight);
    expect(dt.horizontalMargin, TashilDataTable.reportCellPadding);
    expect(dt.columns.every((c) => c.columnWidth != null), isTrue);
    expect(dt.rows.last.color, isNotNull, reason: 'highlighted totals row');
    expect(dt.sortColumnIndex, 5);
    expect(dt.sortAscending, isFalse);

    Rect inTable(String text) => tester.getRect(
        find.descendant(of: table, matching: find.text(text)).first);
    // Numbers are end-aligned: in RTL their left edges match the heading's.
    expect(inTable(r'$10.00').left,
        moreOrLessEquals(inTable('التكلفة').left, epsilon: 1));
    expect(inTable(r'$12.50').left,
        moreOrLessEquals(inTable('التكلفة').left, epsilon: 1));
    expect(inTable('100').left,
        moreOrLessEquals(inTable('الأسئلة').left, epsilon: 1));
    // Text is start-aligned: right edges match.
    expect(inTable('أديكو (مثال)').right,
        moreOrLessEquals(inTable('الشركة').right, epsilon: 1));
    // Default sort is cost descending.
    expect(inTable('أديكو (مثال)').top, lessThan(inTable('بيبسي (مثال)').top));
  });

  testWidgets('at 1280 the questions log fits without sideways scrolling',
      (tester) async {
    await pumpDefault(tester);
    final table = find.byKey(const ValueKey('ai_usage_recent_table'));
    final dt = tester.widget<DataTable>(
        find.descendant(of: table, matching: find.byType(DataTable)));
    expect(dt.columns, hasLength(10));
    final fixed = dt.columns
        .map((c) => (c.columnWidth! is MaxColumnWidth)
            ? ((c.columnWidth! as MaxColumnWidth).a as FixedColumnWidth).value
            : (c.columnWidth! as FixedColumnWidth).value)
        .fold<double>(0, (s, w) => s + w);
    expect(fixed, lessThanOrEqualTo(tester.getSize(table).width));
    expect(
        tester
            .getRect(find.descendant(of: table, matching: find.byType(DataTable)))
            .width,
        moreOrLessEquals(tester.getSize(table).width, epsilon: 2));
    final scroll = tester.state<ScrollableState>(find
        .descendant(of: table, matching: find.byType(Scrollable))
        .first);
    expect(scroll.position.maxScrollExtent, 0);
  });

  testWidgets('tapping a company filters the log; clear filters restores it',
      (tester) async {
    await pumpDefault(tester);
    expect(find.text('11,915'), findsOneWidget);
    expect(find.text('4,321'), findsOneWidget);

    await tester.tap(find.descendant(
        of: find.byKey(const ValueKey('ai_usage_tenant_table')),
        matching: find.text('بيبسي (مثال)')));
    await tester.pumpAndSettle();
    expect(find.text('11,915'), findsNothing);
    expect(find.text('4,321'), findsOneWidget);
    expect(find.byKey(const ValueKey('ai_usage_filtered_tag')), findsOneWidget);
    expect(_textOf(tester, 'ai_usage_recent_count'), contains('من أصل 2'));

    await tester.tap(find.byKey(const ValueKey('ai_usage_clear_filters')));
    await tester.pumpAndSettle();
    expect(find.text('11,915'), findsOneWidget);
    expect(find.byKey(const ValueKey('ai_usage_filtered_tag')), findsNothing);
  });

  testWidgets('outcome chips, the model switch and search narrow the log',
      (tester) async {
    await pumpDefault(tester);
    expect(find.text('تحويل لـ Gemini (10)'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('tashil_chip_outcome:fallback')));
    await tester.pumpAndSettle();
    expect(find.text('11,915'), findsNothing);
    expect(find.text('4,321'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('tashil_chip_outcome:*')));
    await tester.tap(find.byKey(const ValueKey('tashil_segment_anthropic')));
    await tester.pumpAndSettle();
    expect(find.text('4,321'), findsNothing);
    expect(find.text('gemini-3.8-flash'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('tashil_segment_all')));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.descendant(
            of: find.byKey(const ValueKey('ai_usage_search')),
            matching: find.byType(TextField)),
        'المخزون');
    await tester.pumpAndSettle();
    expect(find.text('11,915'), findsOneWidget);
    expect(find.text('4,321'), findsNothing);

    await tester.enterText(
        find.descendant(
            of: find.byKey(const ValueKey('ai_usage_search')),
            matching: find.byType(TextField)),
        'لا يوجد');
    await tester.pumpAndSettle();
    expect(find.text('لا توجد نتائج مطابقة للفلاتر'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the day range narrows the chart and the log', (tester) async {
    await pumpDefault(tester);
    await tester.tap(find.byKey(const ValueKey('tashil_segment__DayRange.today')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ai_usage_bar_2026-12-01')), findsNothing);
    expect(find.byKey(const ValueKey('ai_usage_bar_2026-12-02')), findsOneWidget);
    expect(find.text('4,321'), findsNothing);
    expect(find.text('11,915'), findsOneWidget);
  });

  testWidgets('Gemini switch: warning banner whose action filters to Gemini',
      (tester) async {
    await pumpDefault(tester,
        payload: (_) => _payload(spend: 185, switched: true, truncated: true));
    expect(find.byKey(const ValueKey('ai_usage_switched')), findsOneWidget);
    expect(find.byKey(const ValueKey('ai_usage_truncated')), findsOneWidget);
    expect(find.text('تم التحويل لـ Gemini'), findsOneWidget);
    final progress = tester.widget<LinearProgressIndicator>(
        find.byKey(const ValueKey('ai_usage_credit_progress')));
    expect(
        progress.color,
        Theme.of(tester.element(find.byKey(const ValueKey('ai_usage_screen'))))
            .colorScheme
            .error);

    await tester.tap(find.text('عرض أسئلة Gemini'));
    await tester.pumpAndSettle();
    expect(find.text('claude-sonnet-5-5'), findsNothing);
    expect(find.text('gemini-3.8-flash'), findsOneWidget);
    expect(find.text('11,915'), findsNothing);
  });

  testWidgets('a recent row opens «تفاصيل السؤال» with every field',
      (tester) async {
    await pumpDefault(tester);
    await tester.tap(find.text('ما أكثر الأصناف المعرضة لانعدام المخزون؟'));
    await tester.pumpAndSettle();
    expect(find.text('تفاصيل السؤال'), findsOneWidget);
    final sheet = find.byKey(const ValueKey('ai_usage_details'));
    expect(sheet, findsOneWidget);
    Finder inSheet(String t) =>
        find.descendant(of: sheet, matching: find.text(t));
    expect(inSheet('مكتمل'), findsOneWidget);
    expect(inSheet('ناجح'), findsOneWidget);
    expect(inSheet('أديكو (مثال)'), findsOneWidget);
    expect(inSheet('user-adeco-admin-01'), findsOneWidget);
    expect(inSheet('2026-12-02 10:05 UTC'), findsOneWidget);
    expect(inSheet('rep_1'), findsOneWidget);
    expect(find.byKey(const ValueKey('ai_usage_details_copy')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the log pages 15 at a time and the page size can change',
      (tester) async {
    await pumpDefault(tester,
        payload: (_) => _payload(recent: [
              for (var i = 0; i < 40; i++)
                _recent(
                    at: '2026-12-02T${(i % 10).toString().padLeft(2, '0')}:${i.toString().padLeft(2, '0')}:00Z',
                    report: 'rep_$i',
                    input: 20000 + i),
            ]));
    expect(_textOf(tester, 'ai_usage_page_label'), 'الصفحة 1 من 3');
    expect(_textOf(tester, 'ai_usage_recent_count'),
        contains('\u20661–15\u2069 من 40'));
    await tester.tap(find.byKey(const ValueKey('ai_usage_page_next')));
    await tester.pumpAndSettle();
    expect(_textOf(tester, 'ai_usage_page_label'), 'الصفحة 2 من 3');
    await tester.tap(find.byKey(const ValueKey('tashil_segment_50')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ai_usage_page_label')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty month: no table headers, one empty state with a way back',
      (tester) async {
    await setSize(tester, const Size(1280, 3000));
    final repo = _FakeRepo((m) async => AiUsageSummary.fromJson(m == '2026-11'
        ? _payload(month: '2026-11', current: false, spend: 0, empty: true)
        : _payload()));
    await tester.pumpWidget(_app(repo));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ai_usage_prev_month')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ai_usage_empty_month')), findsOneWidget);
    expect(find.text('لا يوجد استهلاك مسجّل في شهر نوفمبر 2026'), findsOneWidget);
    expect(find.byType(DataTable), findsNothing);
    expect(find.byKey(const ValueKey('ai_usage_daily_chart')), findsNothing);
    expect(_textOf(tester, 'ai_usage_remaining_value'), r'$200.00');
    await tester.tap(find.byKey(const ValueKey('ai_usage_back_to_current')));
    await tester.pumpAndSettle();
    expect(repo.months.last, '2026-12');
    expect(find.byKey(const ValueKey('ai_usage_tenant_table')), findsOneWidget);
  });

  testWidgets(
      'changing month shows skeletons, never the old month, and next is '
      'disabled on the current month', (tester) async {
    await setSize(tester, const Size(1280, 3000));
    final pending = Completer<AiUsageSummary>();
    final repo = _FakeRepo((m) => m == '2026-11'
        ? pending.future
        : Future.value(AiUsageSummary.fromJson(_payload())));
    await tester.pumpWidget(_app(repo));
    await tester.pumpAndSettle();

    IconButton next() => tester
        .widget<IconButton>(find.byKey(const ValueKey('ai_usage_next_month')));
    expect(next().onPressed, isNull);

    await tester.tap(find.byKey(const ValueKey('ai_usage_prev_month')));
    await tester.pump();
    expect(repo.months, ['2026-12', '2026-11']);
    expect(_textOf(tester, 'ai_usage_month_label'), 'نوفمبر 2026');
    expect(_textOf(tester, 'ai_usage_month_key'), '2026-11');
    expect(find.byKey(const ValueKey('ai_usage_kpi_spend')), findsNothing);
    expect(find.byType(Opacity), findsNothing);
    expect(
        tester
            .widgetList<TashilKpiCard>(find.byType(TashilKpiCard))
            .every((c) => c.isLoading),
        isTrue);

    pending.complete(AiUsageSummary.fromJson(
        _payload(month: '2026-11', current: false, spend: 3)));
    await tester.pumpAndSettle();
    expect(_textOf(tester, 'ai_usage_kpi_spend'), r'$3.00');
    expect(next().onPressed, isNotNull);
    await tester.tap(find.byKey(const ValueKey('ai_usage_next_month')));
    await tester.pumpAndSettle();
    expect(repo.months.last, '2026-12');
    expect(next().onPressed, isNull);
  });

  testWidgets('a failed refresh keeps the data under an error banner',
      (tester) async {
    await setSize(tester, const Size(1280, 3000));
    var calls = 0;
    final repo = _FakeRepo((_) async {
      calls++;
      if (calls == 2) throw const AiUsageException(AiUsageFailureKind.network);
      return AiUsageSummary.fromJson(_payload());
    });
    await tester.pumpWidget(_app(repo));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ai_usage_refresh')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ai_usage_stale')), findsOneWidget);
    expect(_textOf(tester, 'ai_usage_kpi_spend'), r'$12.50');
    await tester.tap(find.text('إعادة المحاولة'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ai_usage_stale')), findsNothing);
  });

  group('initial load errors', () {
    Future<void> pumpError(WidgetTester tester, AiUsageException e) async {
      await setSize(tester, const Size(1280, 1600));
      await tester.pumpWidget(_app(_FakeRepo((_) async => throw e)));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ai_usage_kpi_spend')), findsNothing);
    }

    testWidgets('forbidden has no retry', (tester) async {
      await pumpError(tester,
          const AiUsageException(AiUsageFailureKind.forbidden, statusCode: 403));
      expect(find.text('هذه الصفحة للمشرف العام فقط'), findsOneWidget);
      expect(find.text('إعادة المحاولة'), findsNothing);
    });

    testWidgets('network and server failures are told apart', (tester) async {
      await pumpError(
          tester, const AiUsageException(AiUsageFailureKind.network));
      expect(find.text('تعذّر الاتصال بالخادم'), findsOneWidget);
      expect(find.text('إعادة المحاولة'), findsOneWidget);
    });

    testWidgets('503 says the service is not configured', (tester) async {
      await pumpError(tester,
          const AiUsageException(AiUsageFailureKind.server, statusCode: 503));
      expect(find.text('خدمة تقارير الاستهلاك غير مفعّلة'), findsOneWidget);
    });

    testWidgets('a failed load can be retried', (tester) async {
      await setSize(tester, const Size(1280, 3000));
      var calls = 0;
      final repo = _FakeRepo((_) async {
        calls++;
        if (calls == 1) {
          throw const AiUsageException(AiUsageFailureKind.server,
              statusCode: 500);
        }
        return AiUsageSummary.fromJson(_payload());
      });
      await tester.pumpWidget(_app(repo));
      await tester.pumpAndSettle();
      expect(find.text('تعذّر تحميل بيانات الاستهلاك'), findsOneWidget);
      await tester.tap(find.text('إعادة المحاولة'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ai_usage_kpi_spend')), findsOneWidget);
    });
  });

  testWidgets('ids stay readable when the tenants call fails', (tester) async {
    await setSize(tester, const Size(1280, 3000));
    final repo = _FakeRepo((_) async => AiUsageSummary.fromJson(_payload()));
    await tester.pumpWidget(_app(repo, tenants: () async => throw Exception()));
    await tester.pumpAndSettle();
    expect(find.text('adeco'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('phone: three tabs, cards, bottom sheet, no overflow, back',
      (tester) async {
    await setSize(tester, const Size(390, 3200));
    var back = 0;
    final repo = _FakeRepo((_) async => AiUsageSummary.fromJson(_payload()));
    await tester.pumpWidget(_app(repo, onBack: () => back++));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    expect(find.byKey(const ValueKey('ai_usage_mobile_tabs')), findsOneWidget);
    expect(find.byType(DataTable), findsNothing);
    expect(find.byKey(const ValueKey('ai_usage_tenant_card_adeco')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('ai_usage_tenant_totals')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('tashil_segment__Section.models')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ai_usage_model_totals')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('tashil_segment__Section.recent')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ai_usage_recent_card_rep_1')),
        findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ai_usage_recent_card_rep_1')));
    await tester.pumpAndSettle();
    expect(find.text('تفاصيل السؤال'), findsOneWidget);
    expect(find.text('مكتمل'), findsOneWidget);
    expect(tester.takeException(), isNull);
    Navigator.of(tester.element(find.byKey(const ValueKey('ai_usage_details'))))
        .pop();
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('ai_usage_back')));
    expect(back, 1);
    expect(
        tester
            .widget<Icon>(find.descendant(
                of: find.byKey(const ValueKey('ai_usage_back')),
                matching: find.byType(Icon)))
            .icon,
        Icons.arrow_back_rounded);
  });
}
