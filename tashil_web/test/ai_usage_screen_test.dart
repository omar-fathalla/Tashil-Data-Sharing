import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:tashil_web/core/theme/app_theme.dart';
import 'package:tashil_web/features/super_admin/data/ai_usage_models.dart';
import 'package:tashil_web/features/super_admin/data/ai_usage_repository.dart';
import 'package:tashil_web/features/super_admin/presentation/screens/ai_usage_screen.dart';

Map<String, dynamic> _payload({
  String month = '2026-12',
  bool current = true,
  double spend = 12.5,
  bool switched = false,
  List<Map<String, dynamic>>? days,
}) =>
    {
      'month': month,
      'is_current_month': current,
      'truncated': false,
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
        'month': 130,
        'today': 7,
        'ai_questions': 125,
        'avg_cost_usd': 0.1,
      },
      'tokens': {'input': 1234567, 'output': 89000, 'ai_calls': 250},
      'pricing': {
        'provider': 'anthropic',
        'model': 'claude-sonnet-5-5',
        'input_usd_per_mtok': 2.0,
        'output_usd_per_mtok': 10.0,
        'source_url': 'https://docs.anthropic.com/en/docs/about-claude/pricing',
      },
      'by_tenant': [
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
          [
            for (var i = 1; i <= 5; i++)
              {
                'key': '2026-12-0$i',
                'questions': i,
                'ai_calls': i * 2,
                'input_tokens': i * 1000,
                'output_tokens': i * 100,
                'cost_usd': i == 3 ? 0.0 : i * 1.0,
              },
          ],
      'by_model': [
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
      'by_outcome': {'ok': 120, 'fallback': 10},
      'recent': [
        {
          'created_at': '2026-12-02T10:05:00Z',
          'tenant_id': 'adeco',
          'user_id': 'user-adeco-admin-01',
          'provider': 'anthropic',
          'model': 'claude-sonnet-5-5',
          'ai_calls': 2,
          'input_tokens': 11915,
          'output_tokens': 1500,
          'cost_usd': 0.0388,
          'outcome': 'ok',
          'status': 'ok',
          'duration_ms': 9000,
          'report_id': 'rep_1',
          'question_preview': 'ما أكثر الأصناف المعرضة لانعدام المخزون؟',
        },
        {
          'created_at': '2026-07-01T10:00:00Z',
          'tenant_id': 'pepsi',
          'user_id': 'u2',
          'provider': 'gemini',
          'model': 'gemini-3.8-flash',
          'ai_calls': 2,
          'input_tokens': 4000,
          'output_tokens': 300,
          'cost_usd': 0.0,
          'outcome': 'fallback',
          'status': 'ok',
          'duration_ms': 5000,
          'report_id': 'rep_2',
          'question_preview': '',
        },
      ],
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

Widget _app(AiUsageRepository repo, {VoidCallback? onBack}) => MaterialApp(
      theme: AppTheme.light(),
      home: AiUsageScreen(
        repository: repo,
        onBack: onBack,
        now: () => DateTime.utc(2026, 12, 2, 12),
      ),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  Future<void> setSize(WidgetTester tester, Size size) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
  }

  test('AiUsageSummary parses the backend payload', () {
    final s = AiUsageSummary.fromJson(_payload());
    expect(s.month, '2026-12');
    expect(s.spend.creditRemainingUsd, 187.5);
    expect(s.questions.month, 130);
    expect(s.byTenant.first.key, 'adeco');
    expect(s.byModel[1].provider, 'gemini');
    expect(s.byOutcome['fallback'], 10);
    expect(s.recent.first.createdAt, DateTime.utc(2026, 12, 2, 10, 5));
    expect(s.pricing.outputUsdPerMTok, 10.0);
  });

  testWidgets('shows KPIs, chart, tables and the pricing note (RTL, desktop)',
      (tester) async {
    await setSize(tester, const Size(1400, 2600));
    final repo = _FakeRepo((_) async => AiUsageSummary.fromJson(_payload()));
    await tester.pumpWidget(_app(repo));
    expect(find.byType(CircularProgressIndicator), findsWidgets);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(repo.months, ['2026-12']);
    expect(
        Directionality.of(
            tester.element(find.byKey(const ValueKey('ai_usage_screen')))),
        TextDirection.rtl);
    expect(find.text('استهلاك الذكاء الاصطناعي'), findsOneWidget);

    expect(find.byKey(const ValueKey('ai_usage_kpi_spend')), findsOneWidget);
    expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('ai_usage_kpi_spend')))
            .data,
        r'$12.50');
    expect(find.text('المصروف هذا الشهر'), findsOneWidget);
    expect(find.text(r'المتبقي من $200'), findsOneWidget);
    expect(
        tester
            .widget<Text>(
                find.byKey(const ValueKey('ai_usage_remaining_value')))
            .data,
        r'$187.50');
    final progress = tester.widget<LinearProgressIndicator>(
        find.byKey(const ValueKey('ai_usage_credit_progress')));
    expect(progress.value, closeTo(12.5 / 200, 1e-9));
    expect(find.textContaining(r'التحويل إلى Gemini عند $180'), findsOneWidget);
    expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('ai_usage_kpi_questions')))
            .data,
        '130');
    expect(find.textContaining('اليوم: 7'), findsOneWidget);
    expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('ai_usage_kpi_avg')))
            .data,
        r'$0.100');
    expect(find.text('عدد الأسئلة'), findsOneWidget);
    expect(find.text('متوسط تكلفة السؤال'), findsOneWidget);

    // Daily chart: one bar per day, the zero day has no height.
    expect(find.byKey(const ValueKey('ai_usage_daily_chart')), findsOneWidget);
    expect(
        find.byKey(const ValueKey('ai_usage_bar_2026-12-05')), findsOneWidget);
    expect(
        find.byKey(const ValueKey('ai_usage_bar_2026-12-03')), findsOneWidget);
    expect(
        tester
            .getSize(find.byKey(const ValueKey('ai_usage_bar_2026-12-03')))
            .height,
        0);
    expect(
        tester
            .getSize(find.byKey(const ValueKey('ai_usage_bar_2026-12-05')))
            .width,
        greaterThan(10));
    expect(
        tester
            .getSize(find.byKey(const ValueKey('ai_usage_bar_2026-12-05')))
            .height,
        greaterThan(tester
            .getSize(find.byKey(const ValueKey('ai_usage_bar_2026-12-01')))
            .height));

    // By company and by model.
    expect(find.byKey(const ValueKey('ai_usage_tenant_table')), findsOneWidget);
    expect(find.text('adeco'), findsWidgets);
    expect(find.text(r'$10.00'), findsWidgets);
    expect(find.text('claude-sonnet-5-5'), findsWidgets);
    expect(find.text('gemini-3.8-flash (Gemini)'), findsWidgets);
    expect(find.text('1,000,000'), findsOneWidget);

    // Recent questions: Cairo time (UTC+2 in winter, UTC+3 in summer), status labels.
    expect(find.text('2026-12-02 12:05'), findsOneWidget);
    expect(find.text('2026-07-01 13:00'), findsOneWidget);
    expect(find.text('user-adeco-admin-01'), findsOneWidget);
    expect(find.text('11,915 / 1,500'), findsOneWidget);
    expect(find.text('ناجح'), findsOneWidget);
    expect(find.text('بديل'), findsOneWidget);
    expect(find.text(r'$0.0388'), findsOneWidget);

    // Pricing note: the rates used by the backend and the authoritative bill.
    final note = tester
        .widget<Text>(find.byKey(const ValueKey('ai_usage_pricing_text')))
        .data!;
    expect(note, contains('تقديرية'));
    expect(note, contains(r'الإدخال $2 لكل مليون رمز'));
    expect(note, contains(r'الإخراج $10 لكل مليون رمز'));
    expect(note, contains('console.anthropic.com'));
    expect(find.byKey(const ValueKey('ai_usage_switched')), findsNothing);
  });

  testWidgets('month selector reloads, and cannot go past the current month',
      (tester) async {
    await setSize(tester, const Size(1400, 2600));
    final repo = _FakeRepo((m) async => AiUsageSummary.fromJson(_payload(
        month: m ?? '2026-12',
        current: m == '2026-12',
        spend: m == '2026-12' ? 12.5 : 3.0)));
    await tester.pumpWidget(_app(repo));
    await tester.pumpAndSettle();

    IconButton next() => tester
        .widget<IconButton>(find.byKey(const ValueKey('ai_usage_next_month')));
    expect(next().onPressed, isNull);

    await tester.tap(find.byKey(const ValueKey('ai_usage_prev_month')));
    await tester.pumpAndSettle();
    expect(repo.months, ['2026-12', '2026-11']);
    expect(
        find.byKey(const ValueKey('ai_usage_month_key')).evaluate().isNotEmpty,
        isTrue);
    expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('ai_usage_month_key')))
            .data,
        '2026-11');
    expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('ai_usage_month_label')))
            .data,
        'نوفمبر 2026');
    expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('ai_usage_kpi_spend')))
            .data,
        r'$3.00');
    expect(find.text('المصروف في الشهر'), findsOneWidget);
    expect(next().onPressed, isNotNull);

    await tester.tap(find.byKey(const ValueKey('ai_usage_next_month')));
    await tester.pumpAndSettle();
    expect(repo.months.last, '2026-12');
    expect(next().onPressed, isNull);
  });

  testWidgets(
      'warns when the Gemini switch budget is spent and the credit is nearly gone',
      (tester) async {
    await setSize(tester, const Size(1400, 2600));
    final repo = _FakeRepo((_) async =>
        AiUsageSummary.fromJson(_payload(spend: 195, switched: true)));
    await tester.pumpWidget(_app(repo));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ai_usage_switched')), findsOneWidget);
    final progress = tester.widget<LinearProgressIndicator>(
        find.byKey(const ValueKey('ai_usage_credit_progress')));
    expect(progress.value, closeTo(195 / 200, 1e-9));
    expect(
        progress.color,
        Theme.of(tester.element(find.byKey(const ValueKey('ai_usage_screen'))))
            .colorScheme
            .error);
  });

  testWidgets('empty month renders without data', (tester) async {
    await setSize(tester, const Size(1400, 2600));
    final repo = _FakeRepo(
        (_) async => AiUsageSummary.fromJson(_payload(spend: 0, days: [
              for (var i = 1; i <= 2; i++)
                {'key': '2026-12-0$i', 'cost_usd': 0.0}
            ])));
    await tester.pumpWidget(_app(repo));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ai_usage_daily_empty')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('non super admin sees a forbidden state without a retry',
      (tester) async {
    await setSize(tester, const Size(1400, 1200));
    final repo = _FakeRepo((_) async => throw const AiUsageException(
        AiUsageFailureKind.forbidden,
        statusCode: 403));
    await tester.pumpWidget(_app(repo));
    await tester.pumpAndSettle();
    expect(find.text('هذه الصفحة للمشرف العام فقط'), findsOneWidget);
    expect(find.text('إعادة المحاولة'), findsNothing);
    expect(find.byKey(const ValueKey('ai_usage_kpi_spend')), findsNothing);
  });

  testWidgets('a failed load can be retried', (tester) async {
    await setSize(tester, const Size(1400, 2600));
    var calls = 0;
    final repo = _FakeRepo((_) async {
      calls++;
      if (calls == 1) throw const AiUsageException(AiUsageFailureKind.network);
      return AiUsageSummary.fromJson(_payload());
    });
    await tester.pumpWidget(_app(repo));
    await tester.pumpAndSettle();
    expect(find.text('تعذّر تحميل بيانات الاستهلاك'), findsOneWidget);
    await tester.tap(find.text('إعادة المحاولة'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ai_usage_kpi_spend')), findsOneWidget);
  });

  testWidgets('narrow phone layout has no overflow and back works',
      (tester) async {
    await setSize(tester, const Size(390, 2800));
    var back = 0;
    final repo = _FakeRepo((_) async => AiUsageSummary.fromJson(_payload()));
    await tester.pumpWidget(_app(repo, onBack: () => back++));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(
        find.byKey(const ValueKey('ai_usage_kpi_remaining')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ai_usage_back')));
    expect(back, 1);
  });
}
