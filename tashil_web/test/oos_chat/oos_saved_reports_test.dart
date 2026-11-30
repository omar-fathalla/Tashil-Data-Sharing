import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/features/oos_chat/data/oos_chat_models.dart';
import 'package:tashil_web/features/oos_chat/data/oos_chat_repository.dart';
import 'package:tashil_web/features/oos_chat/presentation/oos_chat_workspace.dart';

import '../oos_m3_support.dart';
import 'oos_chat_fixtures.dart';

OosSavedReport _saved(
  String id,
  String title, {
  bool pinned = false,
  String mode = 'snapshot',
  String updatedAt = '2026-11-30T09:00:00Z',
}) =>
    OosSavedReport.fromJson(savedJson(
      id: id,
      title: title,
      pinned: pinned,
      mode: mode,
      updatedAt: updatedAt,
    ));

Future<void> _pump(
  WidgetTester tester,
  FakeOosChatRepository repo, {
  double width = 1280,
  double height = 900,
}) async {
  await pumpOos(
    tester,
    Padding(
      padding: const EdgeInsets.all(16),
      child: OosChatWorkspace(repository: repo),
    ),
    width: width,
    height: height,
  );
}

Future<void> _ask(WidgetTester tester, String q) async {
  await tester.enterText(find.byKey(const ValueKey('oos_chat_input')), q);
  await tester.pump();
  await tester.tap(find.byKey(const ValueKey('oos_chat_send')));
  await tester.pumpAndSettle();
}

Future<void> _openMenu(WidgetTester tester, String id) async {
  await tester.tap(find.byKey(ValueKey('oos_saved_menu_$id')));
  await tester.pumpAndSettle();
}

Future<void> _tapMenuItem(WidgetTester tester, String key) async {
  await tester.tap(find.byKey(ValueKey(key)));
  await tester.pumpAndSettle();
}

void main() {
  ignoreGoogleFontLoadErrors();
  setUpAll(loadOosFonts);

  final base = [
    _saved('a', 'تقرير أ', updatedAt: '2026-11-20T09:00:00Z'),
    _saved('b', 'تقرير ب', updatedAt: '2026-11-25T09:00:00Z'),
    _saved('c', 'تقرير مثبت', pinned: true, updatedAt: '2026-11-01T09:00:00Z'),
  ];

  Iterable<String> order(WidgetTester tester) => tester
      .widgetList<InkWell>(find.byWidgetPredicate((w) =>
          w is InkWell &&
          w.key is ValueKey &&
          (w.key as ValueKey).value.toString().startsWith('oos_saved_open_')))
      .map((w) => (w.key as ValueKey).value.toString().substring(15));

  group('expanded side panel', () {
    testWidgets('lists reports pinned first, then newest', (tester) async {
      await _pump(tester, FakeOosChatRepository(saved: base));
      expect(find.byKey(const ValueKey('oos_saved_panel')), findsOneWidget);
      expect(find.text('التقارير المحفوظة (3)'), findsOneWidget);
      expect(find.text('خاصة بك فقط'), findsOneWidget);
      expect(order(tester).toList(), ['c', 'b', 'a']);
      expect(find.byKey(const ValueKey('oos_saved_toggle')), findsNothing);
    });

    testWidgets('empty state', (tester) async {
      await _pump(tester, FakeOosChatRepository());
      expect(find.byKey(const ValueKey('oos_saved_empty')), findsOneWidget);
      expect(find.text('لا توجد تقارير محفوظة'), findsOneWidget);
    });

    testWidgets('list failure shows an error with retry', (tester) async {
      final repo = FakeOosChatRepository(saved: base)
        ..savedListError = const OosChatException(OosChatFailureKind.network);
      await _pump(tester, repo);
      expect(find.byKey(const ValueKey('oos_saved_error')), findsOneWidget);
      repo.savedListError = null;
      await tester.tap(find.descendant(
        of: find.byKey(const ValueKey('oos_saved_error')),
        matching: find.text('إعادة المحاولة'),
      ));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('oos_saved_error')), findsNothing);
      expect(order(tester).toList(), ['c', 'b', 'a']);
    });

    testWidgets('opening a saved report shows its snapshot without asking',
        (tester) async {
      final repo = FakeOosChatRepository(saved: base);
      await _pump(tester, repo);
      await tester.tap(find.byKey(const ValueKey('oos_saved_open_b')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('oos_saved_badge')), findsOneWidget);
      expect(find.text('العلامات الأكثر نقصًا هذا الشهر'), findsOneWidget);
      expect(repo.calls.where((c) => c.startsWith('ask:')), isEmpty);
      // Opening the same snapshot again does not duplicate it.
      await tester.tap(find.byKey(const ValueKey('oos_saved_open_b')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('oos_saved_badge')), findsOneWidget);
    });

    testWidgets('pin toggles order and persists through the repository',
        (tester) async {
      final repo = FakeOosChatRepository(saved: base);
      await _pump(tester, repo);
      await tester.tap(find.byKey(const ValueKey('oos_saved_pin_a')));
      await tester.pumpAndSettle();
      expect(repo.calls, contains('update:a::true:'));
      expect(find.text('تم تثبيت التقرير'), findsOneWidget);
      // a (older than b, pinned) now sits above b; c (older pinned) below a.
      expect(order(tester).toList(), ['a', 'c', 'b']);

      await tester.tap(find.byKey(const ValueKey('oos_saved_pin_a')));
      await tester.pumpAndSettle();
      expect(repo.calls, contains('update:a::false:'));
      expect(order(tester).toList(), ['c', 'b', 'a']);
    });

    testWidgets('rename validates and updates the title', (tester) async {
      final repo = FakeOosChatRepository(saved: base);
      await _pump(tester, repo);
      await _openMenu(tester, 'b');
      await _tapMenuItem(tester, 'oos_saved_rename_b');
      expect(find.byKey(const ValueKey('oos_rename_dialog')), findsOneWidget);

      await tester.enterText(
          find.byKey(const ValueKey('oos_rename_name')), '  ');
      await tester.tap(find.byKey(const ValueKey('oos_rename_confirm')));
      await tester.pump();
      expect(find.text('الاسم مطلوب'), findsOneWidget);

      await tester.enterText(
          find.byKey(const ValueKey('oos_rename_name')), 'اسم جديد');
      await tester.tap(find.byKey(const ValueKey('oos_rename_confirm')));
      await tester.pumpAndSettle();
      expect(repo.calls, contains('update:b:اسم جديد::'));
      expect(find.text('اسم جديد'), findsOneWidget);
      expect(find.text('تمت إعادة التسمية'), findsOneWidget);
    });

    testWidgets('delete asks for confirmation; cancel keeps, confirm removes',
        (tester) async {
      final repo = FakeOosChatRepository(saved: base);
      await _pump(tester, repo);
      await _openMenu(tester, 'a');
      await _tapMenuItem(tester, 'oos_saved_delete_a');
      expect(find.text('حذف التقرير؟'), findsOneWidget);
      expect(find.textContaining('تقرير أ'), findsWidgets);
      await tester.tap(find.text('إلغاء'));
      await tester.pumpAndSettle();
      expect(repo.calls.where((c) => c.startsWith('delete:')), isEmpty);
      expect(order(tester).toList(), ['c', 'b', 'a']);

      await _openMenu(tester, 'a');
      await _tapMenuItem(tester, 'oos_saved_delete_a');
      await tester.tap(find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('حذف'),
      ));
      await tester.pumpAndSettle();
      expect(repo.calls, contains('delete:a'));
      expect(order(tester).toList(), ['c', 'b']);
      expect(find.text('تم حذف التقرير'), findsOneWidget);
    });

    testWidgets('deleting an opened report also removes it from the thread',
        (tester) async {
      final repo = FakeOosChatRepository(saved: base);
      await _pump(tester, repo);
      await tester.tap(find.byKey(const ValueKey('oos_saved_open_a')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('oos_saved_badge')), findsOneWidget);
      await _openMenu(tester, 'a');
      await _tapMenuItem(tester, 'oos_saved_delete_a');
      await tester.tap(find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('حذف'),
      ));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('oos_saved_badge')), findsNothing);
    });

    testWidgets('switch mode via the menu', (tester) async {
      final repo = FakeOosChatRepository(saved: base);
      await _pump(tester, repo);
      await _openMenu(tester, 'b');
      expect(find.text('تحويل إلى إعادة تشغيل'), findsOneWidget);
      await _tapMenuItem(tester, 'oos_saved_mode_b');
      expect(repo.calls, contains('update:b:::rerun'));
      expect(find.text('تم تغيير طريقة الحفظ'), findsOneWidget);
    });

    testWidgets('rerun from the menu refreshes the report and quota',
        (tester) async {
      final repo = FakeOosChatRepository(saved: base);
      await _pump(tester, repo);
      await _openMenu(tester, 'b');
      await _tapMenuItem(tester, 'oos_saved_rerun_b');
      expect(repo.calls, contains('rerun:b'));
      expect(find.text('نتيجة محدّثة'), findsOneWidget);
      expect(find.text('المتبقي اليوم: 46 من 50'), findsOneWidget);
      expect(find.text('تم تحديث التقرير ببيانات جديدة'), findsOneWidget);
    });

    testWidgets('mutation errors surface as an Arabic message', (tester) async {
      final repo = FakeOosChatRepository(saved: base)
        ..mutationError = const OosChatException(OosChatFailureKind.network);
      await _pump(tester, repo);
      await tester.tap(find.byKey(const ValueKey('oos_saved_pin_a')));
      await tester.pumpAndSettle();
      expect(find.textContaining('تعذر الاتصال بالخادم'), findsOneWidget);
      expect(order(tester).toList(), ['c', 'b', 'a']);
    });
  });

  group('saving an answer', () {
    testWidgets('save dialog defaults to the report title and snapshot mode',
        (tester) async {
      final repo = FakeOosChatRepository();
      await _pump(tester, repo);
      await _ask(tester, 'ما أكثر العلامات نقصًا؟');
      await tester.tap(find.byKey(const ValueKey('oos_save_1')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('oos_save_dialog')), findsOneWidget);
      final field =
          tester.widget<TextField>(find.byKey(const ValueKey('oos_save_name')));
      expect(field.controller!.text, 'العلامات الأكثر نقصًا هذا الشهر');
      await tester.tap(find.byKey(const ValueKey('oos_save_confirm')));
      await tester.pumpAndSettle();

      expect(repo.calls,
          contains('save:العلامات الأكثر نقصًا هذا الشهر:snapshot'));
      expect(find.byKey(const ValueKey('oos_save_1')), findsNothing);
      expect(find.byKey(const ValueKey('oos_saved_tag_1')), findsOneWidget);
      expect(find.text('تم حفظ التقرير'), findsOneWidget);
      expect(find.text('التقارير المحفوظة (1)'), findsOneWidget);
      expect(find.byKey(const ValueKey('oos_rerun_1')), findsOneWidget);
    });

    testWidgets('choose re-run mode and a custom name', (tester) async {
      final repo = FakeOosChatRepository();
      await _pump(tester, repo);
      await _ask(tester, 'سؤال');
      await tester.tap(find.byKey(const ValueKey('oos_save_1')));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.byKey(const ValueKey('oos_save_name')), 'تقريري الشهري');
      await tester.tap(find.byKey(const ValueKey('oos_save_mode_rerun')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('oos_save_confirm')));
      await tester.pumpAndSettle();
      expect(repo.calls, contains('save:تقريري الشهري:rerun'));
    });

    testWidgets('an empty name is rejected, cancel saves nothing',
        (tester) async {
      final repo = FakeOosChatRepository();
      await _pump(tester, repo);
      await _ask(tester, 'سؤال');
      await tester.tap(find.byKey(const ValueKey('oos_save_1')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('oos_save_name')), ' ');
      await tester.tap(find.byKey(const ValueKey('oos_save_confirm')));
      await tester.pump();
      expect(find.text('الاسم مطلوب'), findsOneWidget);
      await tester.tap(find.text('إلغاء'));
      await tester.pumpAndSettle();
      expect(repo.calls.where((c) => c.startsWith('save:')), isEmpty);
      expect(find.byKey(const ValueKey('oos_save_1')), findsOneWidget);
    });

    testWidgets('413 shows the too-large message and stays unsaved',
        (tester) async {
      final repo = FakeOosChatRepository()
        ..mutationError = const OosChatException(OosChatFailureKind.tooLarge);
      await _pump(tester, repo);
      await _ask(tester, 'سؤال');
      await tester.tap(find.byKey(const ValueKey('oos_save_1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('oos_save_confirm')));
      await tester.pumpAndSettle();
      expect(
          find.text('حجم التقرير يتجاوز الحد المسموح للحفظ'), findsOneWidget);
      expect(find.byKey(const ValueKey('oos_save_1')), findsOneWidget);
    });

    testWidgets('only successful answers can be saved', (tester) async {
      final repo = FakeOosChatRepository()
        ..askResult = (q) => OosReport.fromJson(reportJson(
              question: q,
              status: 'insufficient_data',
              full: false,
            ));
      await _pump(tester, repo);
      await _ask(tester, 'سؤال');
      expect(find.byKey(const ValueKey('oos_save_1')), findsNothing);
    });

    testWidgets('re-run from a saved answer in the thread', (tester) async {
      final repo = FakeOosChatRepository();
      await _pump(tester, repo);
      await _ask(tester, 'سؤال');
      await tester.tap(find.byKey(const ValueKey('oos_save_1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('oos_save_confirm')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('oos_rerun_1')));
      await tester.pumpAndSettle();
      expect(repo.calls, contains('rerun:saved_1'));
      expect(find.text('نتيجة محدّثة'), findsOneWidget);
    });
  });

  group('compact layout', () {
    testWidgets('saved reports live in a bottom sheet', (tester) async {
      final repo = FakeOosChatRepository(saved: base);
      await _pump(tester, repo, width: 390, height: 860);
      expect(find.byKey(const ValueKey('oos_saved_panel')), findsNothing);
      expect(find.text('التقارير المحفوظة (3)'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('oos_saved_toggle')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('oos_saved_panel')), findsOneWidget);
      expect(order(tester).toList(), ['c', 'b', 'a']);

      await tester.tap(find.byKey(const ValueKey('oos_saved_open_b')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('oos_saved_panel')), findsNothing);
      expect(find.byKey(const ValueKey('oos_saved_badge')), findsOneWidget);
      expect(find.text('العلامات الأكثر نقصًا هذا الشهر'), findsOneWidget);
    });

    testWidgets('the sheet and dialogs keep the English language',
        (tester) async {
      final repo = FakeOosChatRepository(saved: base);
      await _pump(tester, repo, width: 390, height: 860);
      await tester.tap(find.byKey(const ValueKey('oos_language_toggle')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('oos_saved_toggle')));
      await tester.pumpAndSettle();
      expect(find.text('Private to you'), findsOneWidget);
      await _openMenu(tester, 'b');
      expect(find.text('Rename'), findsOneWidget);
      await _tapMenuItem(tester, 'oos_saved_delete_b');
      expect(find.text('Delete this report?'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('rerun from the sheet closes it and shows the new report',
        (tester) async {
      final repo = FakeOosChatRepository(saved: base);
      await _pump(tester, repo, width: 390, height: 860);
      await tester.tap(find.byKey(const ValueKey('oos_saved_toggle')));
      await tester.pumpAndSettle();
      await _openMenu(tester, 'a');
      await _tapMenuItem(tester, 'oos_saved_rerun_a');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('oos_saved_panel')), findsNothing);
      expect(find.text('نتيجة محدّثة'), findsOneWidget);
    });
  });
}
