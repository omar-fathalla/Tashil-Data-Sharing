import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/features/oos_chat/data/oos_chat_models.dart';
import 'package:tashil_web/features/oos_chat/data/oos_chat_repository.dart';
import 'package:tashil_web/features/oos_chat/presentation/oos_chat_workspace.dart';

import '../oos_m3_support.dart';
import 'oos_chat_fixtures.dart';

Future<void> _pump(
  WidgetTester tester,
  FakeOosChatRepository repo, {
  Size size = const Size(1280, 900),
}) async {
  await pumpOos(
    tester,
    Padding(
      padding: const EdgeInsets.all(16),
      child: OosChatWorkspace(repository: repo),
    ),
    width: size.width,
    height: size.height,
  );
}

Future<void> _ask(WidgetTester tester, String q) async {
  await tester.enterText(find.byKey(const ValueKey('oos_chat_input')), q);
  await tester.pump();
  await tester.tap(find.byKey(const ValueKey('oos_chat_send')));
  await tester.pumpAndSettle();
}

void main() {
  ignoreGoogleFontLoadErrors();
  setUpAll(loadOosFonts);

  testWidgets('shows the quota chip and suggestions after the service probe',
      (tester) async {
    final repo = FakeOosChatRepository(examples: ['كم صنف منعدم اليوم؟']);
    await _pump(tester, repo);

    expect(find.text('اسأل بياناتك'), findsOneWidget);
    expect(find.text('المتبقي اليوم: 47 من 50'), findsOneWidget);
    expect(find.text('كم صنف منعدم اليوم؟'), findsOneWidget);
    expect(repo.calls, containsAll(['quota', 'examples', 'list']));
  });

  testWidgets('asks a question and renders the full structured report',
      (tester) async {
    final repo = FakeOosChatRepository();
    await _pump(tester, repo);
    await _ask(tester, 'ما أكثر العلامات نقصًا؟');

    expect(repo.calls, contains('ask:ما أكثر العلامات نقصًا؟'));
    // Question bubble and report title/summary.
    expect(find.text('العلامات الأكثر نقصًا هذا الشهر'), findsOneWidget);
    expect(
        find.textContaining('فيبا الأعلى نقصًا بنسبة 12.5%'), findsOneWidget);
    // KPI chips render the server strings verbatim.
    expect(find.text('91.4%'), findsOneWidget);
    expect(find.text('18,250 ج.م'), findsOneWidget);
    expect(find.text('-1.2 نقطة'), findsOneWidget);
    // Table cells, including the truncation note from server counts.
    expect(find.text('أعلى الفروع نقصًا'), findsOneWidget);
    expect(find.text('9,100.50 ج.م'), findsOneWidget);
    expect(find.text('يعرض أول 2 من 14 صفًا'), findsOneWidget);
    // All five chart types.
    for (final t in [
      'الفاقد حسب العلامة',
      'النقص الشهري',
      'اتجاه التوافر',
      'النقص حسب الفئة',
      'حصة العلامات',
    ]) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    // Findings, recommendations and the evidence line.
    expect(find.text('نقص حرج في فيبا'), findsOneWidget);
    expect(find.text('فروع منعدمة (فيبا): 14'), findsOneWidget);
    expect(find.text('أولوية عالية'), findsOneWidget);
    expect(find.text('أعد التوريد لفيبا'), findsOneWidget);
    // Sources are collapsed, then expand.
    expect(find.text('المصادر (1)'), findsOneWidget);
    expect(find.text('نواقص الفروع'), findsNothing);
    await tester.ensureVisible(find.byKey(const ValueKey('oos_sources')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('المصادر (1)'));
    await tester.pumpAndSettle();
    expect(find.text('نواقص الفروع'), findsOneWidget);
    expect(find.text('من الذاكرة المؤقتة'), findsOneWidget);
    expect(find.textContaining('gemini-3.8-flash'), findsOneWidget);
    // Quota comes from the server response, not a client decrement.
    expect(find.text('المتبقي اليوم: 47 من 50'), findsOneWidget);
  });

  testWidgets('shows progress while a question is running and blocks resend',
      (tester) async {
    final gate = Completer<void>();
    final repo = FakeOosChatRepository()..askGate = () => gate.future;
    await _pump(tester, repo);
    await tester.enterText(
        find.byKey(const ValueKey('oos_chat_input')), 'سؤال');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('oos_chat_send')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byKey(const ValueKey('oos_pending')), findsOneWidget);
    expect(find.text('جاري التحليل'), findsOneWidget);
    final send = tester
        .widget<ButtonStyleButton>(find.byKey(const ValueKey('oos_chat_send')));
    expect(send.onPressed, isNull);

    gate.complete();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('oos_pending')), findsNothing);
    expect(find.text('العلامات الأكثر نقصًا هذا الشهر'), findsOneWidget);
  });

  testWidgets('picking a suggestion asks it', (tester) async {
    final repo = FakeOosChatRepository(examples: ['كم صنف منعدم اليوم؟']);
    await _pump(tester, repo);
    await tester.tap(find.text('كم صنف منعدم اليوم؟'));
    await tester.pumpAndSettle();
    expect(repo.calls, contains('ask:كم صنف منعدم اليوم؟'));
  });

  testWidgets('insufficient_data shows a clear Arabic warning', (tester) async {
    final repo = FakeOosChatRepository()
      ..askResult = (q) => OosReport.fromJson(reportJson(
            question: q,
            status: 'insufficient_data',
            title: 'لا توجد بيانات',
            summary: 'لا توجد بيانات كافية عن هذه الفترة في المخزن.',
            full: false,
          ));
    await _pump(tester, repo);
    await _ask(tester, 'ما نواقص 2019؟');

    expect(
        find.byKey(const ValueKey('oos_status_insufficient')), findsOneWidget);
    expect(find.text('البيانات غير كافية للإجابة'), findsOneWidget);
    expect(find.text('لا توجد بيانات كافية عن هذه الفترة في المخزن.'),
        findsOneWidget);
  });

  testWidgets('refused shows the read-only explanation', (tester) async {
    final repo = FakeOosChatRepository()
      ..askResult = (q) => OosReport.fromJson({
            ...reportJson(question: q, status: 'refused', full: false),
            'refusal_reason_ar': 'المحادثة للقراءة فقط ولا تنفّذ حذفًا.',
          });
    await _pump(tester, repo);
    await _ask(tester, 'احذف كل البيانات');

    expect(find.byKey(const ValueKey('oos_status_refused')), findsOneWidget);
    expect(find.text('لا يمكن تنفيذ هذا الطلب'), findsOneWidget);
    expect(find.text('المحادثة للقراءة فقط ولا تنفّذ حذفًا.'), findsOneWidget);
  });

  testWidgets('429 daily quota disables the composer with an Arabic message',
      (tester) async {
    final repo = FakeOosChatRepository()
      ..askHandler = (q) => const OosChatException(
            OosChatFailureKind.quotaExceeded,
            quota: OosQuota(limit: 50, used: 50, remaining: 0),
          );
    await _pump(tester, repo);
    await _ask(tester, 'سؤال');

    expect(find.byKey(const ValueKey('oos_error_quota')), findsOneWidget);
    expect(find.text('وصلت للحد اليومي للأسئلة'), findsWidgets);
    expect(find.text('المتبقي اليوم: 0 من 50'), findsOneWidget);
    expect(find.byKey(const ValueKey('oos_quota_banner')), findsOneWidget);
    final send = tester
        .widget<ButtonStyleButton>(find.byKey(const ValueKey('oos_chat_send')));
    expect(send.onPressed, isNull);
  });

  testWidgets('an exhausted quota at load time blocks asking', (tester) async {
    final repo = FakeOosChatRepository(
      quota: const OosQuota(limit: 50, used: 50, remaining: 0),
    );
    await _pump(tester, repo);
    expect(find.byKey(const ValueKey('oos_quota_banner')), findsOneWidget);
    await tester.enterText(
        find.byKey(const ValueKey('oos_chat_input')), 'سؤال');
    await tester.pump();
    final send = tester
        .widget<ButtonStyleButton>(find.byKey(const ValueKey('oos_chat_send')));
    expect(send.onPressed, isNull);
  });

  testWidgets('a network error shows retry which re-asks', (tester) async {
    var fail = true;
    final repo = FakeOosChatRepository()
      ..askHandler = (q) =>
          fail ? const OosChatException(OosChatFailureKind.network) : null;
    await _pump(tester, repo);
    await _ask(tester, 'سؤال');

    expect(find.byKey(const ValueKey('oos_error_generic')), findsOneWidget);
    expect(find.textContaining('تعذر الاتصال بالخادم'), findsOneWidget);

    fail = false;
    await tester.tap(find.text('إعادة المحاولة'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('oos_error_generic')), findsNothing);
    expect(find.text('العلامات الأكثر نقصًا هذا الشهر'), findsOneWidget);
  });

  testWidgets('disabled backend shows a graceful state, not an error',
      (tester) async {
    final repo = FakeOosChatRepository()
      ..quotaError =
          const OosChatException(OosChatFailureKind.disabled, statusCode: 503);
    await _pump(tester, repo);

    expect(find.byKey(const ValueKey('oos_disabled')), findsOneWidget);
    expect(find.text('الخدمة غير مفعّلة بعد'), findsOneWidget);
    expect(find.byKey(const ValueKey('oos_chat_input')), findsNothing);
    expect(find.byKey(const ValueKey('oos_service_error')), findsNothing);

    repo.quotaError = null;
    await tester.tap(find.text('تحقق مرة أخرى'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('oos_disabled')), findsNothing);
    expect(find.byKey(const ValueKey('oos_chat_input')), findsOneWidget);
  });

  testWidgets('an unreachable service shows an error with retry',
      (tester) async {
    final repo = FakeOosChatRepository()
      ..quotaError = const OosChatException(OosChatFailureKind.network);
    await _pump(tester, repo);
    expect(find.byKey(const ValueKey('oos_service_error')), findsOneWidget);
    expect(find.byKey(const ValueKey('oos_disabled')), findsNothing);
  });

  testWidgets('the language toggle switches the chat to English and back',
      (tester) async {
    final repo = FakeOosChatRepository();
    await _pump(tester, repo);
    await tester.tap(find.byKey(const ValueKey('oos_language_toggle')));
    await tester.pumpAndSettle();
    expect(find.text('Ask your data'), findsOneWidget);
    expect(find.text('Left today: 47 of 50'), findsOneWidget);
    expect(find.text('Ask'), findsOneWidget);

    await _ask(tester, 'Which brands are out of stock?');
    expect(find.text('Findings'), findsOneWidget);
    expect(find.text('Sources (1)'), findsOneWidget);
    // Server content stays as the server sent it.
    expect(find.text('العلامات الأكثر نقصًا هذا الشهر'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('oos_language_toggle')));
    await tester.pumpAndSettle();
    expect(find.text('اسأل بياناتك'), findsOneWidget);
  });

  for (final width in [360.0, 720.0, 1280.0]) {
    testWidgets('full report lays out without overflow at ${width.toInt()}dp',
        (tester) async {
      final repo = FakeOosChatRepository();
      await _pump(tester, repo, size: Size(width, 900));
      await _ask(tester, 'ما أكثر العلامات نقصًا؟');
      expect(find.text('العلامات الأكثر نقصًا هذا الشهر'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
