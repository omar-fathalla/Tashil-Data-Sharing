import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/features/oos_chat/data/oos_chat_models.dart';
import 'package:tashil_web/features/oos_chat/data/oos_chat_repository.dart';
import 'package:tashil_web/features/oos_chat/presentation/oos_chat_workspace.dart';

import '../oos_m3_support.dart';
import 'oos_chat_fixtures.dart';

Future<void> _pump(
  WidgetTester tester,
  FakeOosChatRepository repo, {
  double width = 390,
  double height = 860,
}) =>
    pumpOos(
      tester,
      SingleChildScrollView(
        padding: const EdgeInsets.all(8),
        child: OosChatWorkspace(repository: repo),
      ),
      width: width,
      height: height,
    );

Future<void> _ask(WidgetTester tester, String q) async {
  await tester.ensureVisible(find.byKey(const ValueKey('oos_chat_input')));
  await tester.pumpAndSettle();
  await tester.enterText(find.byKey(const ValueKey('oos_chat_input')), q);
  await tester.pump();
  await tester.ensureVisible(find.byKey(const ValueKey('oos_chat_send')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('oos_chat_send')));
  await tester.pumpAndSettle();
}

void main() {
  ignoreGoogleFontLoadErrors();
  setUpAll(loadOosFonts);

  final saved = [
    OosSavedReport.fromJson(savedJson(id: 'a', title: 'تقرير أ')),
    OosSavedReport.fromJson(
        savedJson(id: 'b', title: 'تقرير مثبت', pinned: true)),
  ];

  for (final scale in [1.5, 2.0]) {
    for (final width in [360.0, 1280.0]) {
      testWidgets(
          'text scale $scale at ${width.toInt()}dp: report, saved list and dialogs do not overflow',
          (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final repo = FakeOosChatRepository(saved: saved);
        await _pump(tester, repo, width: width, height: 900);

        await _ask(tester, 'ما أكثر العلامات نقصًا؟');
        expect(find.text('العلامات الأكثر نقصًا هذا الشهر'), findsOneWidget);
        for (var i = 0; i < 2; i++) {
          await tester.ensureVisible(find.byKey(const ValueKey('oos_save_1')));
          await tester.pumpAndSettle();
        }
        await tester.tap(find.byKey(const ValueKey('oos_save_1')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('oos_save_dialog')), findsOneWidget);
        await tester.tap(find.text('إلغاء'));
        await tester.pumpAndSettle();

        if (width < 840) {
          await tester
              .ensureVisible(find.byKey(const ValueKey('oos_saved_toggle')));
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const ValueKey('oos_saved_toggle')));
          await tester.pumpAndSettle();
        }
        expect(find.byKey(const ValueKey('oos_saved_panel')), findsOneWidget);
        expect(find.text('تقرير مثبت'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('interactive controls meet the minimum touch target',
      (tester) async {
    final repo = FakeOosChatRepository(saved: saved);
    await _pump(tester, repo, width: 1280, height: 900);
    await _ask(tester, 'سؤال');
    for (final key in [
      'oos_chat_send',
      'oos_saved_pin_a',
      'oos_saved_rename_a',
      'oos_saved_delete_a',
      'oos_saved_refresh',
    ]) {
      final size = tester.getSize(find.byKey(ValueKey(key)));
      expect(size.height, greaterThanOrEqualTo(44), reason: key);
      expect(size.width, greaterThanOrEqualTo(44), reason: key);
    }
  });

  testWidgets('semantics: composer, quota, send and saved toggle are exposed',
      (tester) async {
    final handle = tester.ensureSemantics();
    final repo = FakeOosChatRepository(saved: saved);
    await _pump(tester, repo);
    expect(find.bySemanticsLabel(RegExp('المتبقي اليوم')), findsWidgets);
    expect(find.bySemanticsLabel('اسأل'), findsWidgets);
    expect(find.bySemanticsLabel(RegExp('التقارير المحفوظة')), findsWidgets);
    final send =
        tester.getSemantics(find.byKey(const ValueKey('oos_chat_send')));
    expect(send.getSemanticsData().flagsCollection.isButton, isTrue);
    handle.dispose();
  });

  testWidgets('semantics: errors and pending state are live regions',
      (tester) async {
    final handle = tester.ensureSemantics();
    final repo = FakeOosChatRepository()
      ..askHandler = (q) => const OosChatException(OosChatFailureKind.network);
    await _pump(tester, repo, width: 1280, height: 900);
    await _ask(tester, 'سؤال');
    final node =
        tester.getSemantics(find.byKey(const ValueKey('oos_error_generic')));
    var live = false;
    void visit(SemanticsNode n) {
      if (n.getSemanticsData().flagsCollection.isLiveRegion) live = true;
      n.visitChildren((c) {
        visit(c);
        return true;
      });
    }

    SemanticsNode? cur = node;
    while (cur != null && !live) {
      if (cur.getSemanticsData().flagsCollection.isLiveRegion) live = true;
      cur = cur.parent;
    }
    if (!live) visit(node);
    expect(live, isTrue);
    handle.dispose();
  });

  testWidgets('reduced motion: the thread settles without animation frames',
      (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final repo = FakeOosChatRepository();
    await _pump(tester, repo, width: 1280, height: 900);
    await tester.enterText(
        find.byKey(const ValueKey('oos_chat_input')), 'سؤال');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('oos_chat_send')));
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(find.text('العلامات الأكثر نقصًا هذا الشهر'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
