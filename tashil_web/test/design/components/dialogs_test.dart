import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/core/design/components/tashil_dialogs.dart';
import 'package:tashil_web/core/widgets/m3_dialogs.dart';

import 'component_harness.dart';

Widget _opener(Future<Object?> Function(BuildContext) open,
        ValueChanged<Object?> onResult) =>
    Builder(
      builder: (context) => TextButton(
        onPressed: () async => onResult(await open(context)),
        child: const Text('افتح'),
      ),
    );

void main() {
  group('showTashilConfirmDialog', () {
    testWidgets('confirm completes true, cancel completes false',
        (tester) async {
      Object? result = 'unset';
      await pumpComponent(
        tester,
        _opener(
          (c) => showTashilConfirmDialog(c,
              title: 'إلغاء الفاتورة',
              message: 'مش هتقدر ترجّعها',
              confirmLabel: 'إلغاء الفاتورة'),
          (r) => result = r,
        ),
      );
      await tester.tap(find.text('افتح'));
      await tester.pumpAndSettle();
      expect(find.text('مش هتقدر ترجّعها'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'إلغاء الفاتورة'));
      await tester.pumpAndSettle();
      expect(result, true);

      await tester.tap(find.text('افتح'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('إلغاء'));
      await tester.pumpAndSettle();
      expect(result, false);
    });

    testWidgets('Esc and barrier tap complete null', (tester) async {
      Object? result = 'unset';
      await pumpComponent(
        tester,
        _opener(
          (c) => showTashilConfirmDialog(c,
              title: 'ت', message: 'م', confirmLabel: 'تأكيد'),
          (r) => result = r,
        ),
      );
      await tester.tap(find.text('افتح'));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(result, isNull);
    });

    testWidgets('danger uses the error tonal style', (tester) async {
      await pumpComponent(
        tester,
        _opener(
          (c) => showTashilConfirmDialog(c,
              title: 'حذف',
              message: 'م',
              confirmLabel: 'احذف الملف',
              danger: true),
          (_) {},
        ),
      );
      await tester.tap(find.text('افتح'));
      await tester.pumpAndSettle();
      final scheme =
          Theme.of(tester.element(find.byType(AlertDialog))).colorScheme;
      final button = tester.widget<FilledButton>(
          find.widgetWithText(FilledButton, 'احذف الملف'));
      expect(button.style!.backgroundColor!.resolve({}), scheme.errorContainer);
    });

    testWidgets('dialog is capped at 560dp on a wide screen', (tester) async {
      await pumpComponent(
        tester,
        _opener(
          (c) => showTashilDialog<void>(
            context: c,
            builder: (_) => const TashilDialog(
              title: 'عريض',
              content: SizedBox(width: 2000, height: 20),
              actions: [],
            ),
          ),
          (_) {},
        ),
        width: 1600,
      );
      await tester.tap(find.text('افتح'));
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(AlertDialog)).width,
          lessThanOrEqualTo(kTashilDialogMaxWidth));
    });

    testWidgets('long content scrolls instead of overflowing', (tester) async {
      await pumpComponent(
        tester,
        _opener(
          (c) => showTashilDialog<void>(
            context: c,
            builder: (_) => TashilDialog(
              title: 'طويل',
              content: Column(children: [
                for (var i = 0; i < 40; i++) Text('سطر $i'),
              ]),
            ),
          ),
          (_) {},
        ),
        height: 400,
      );
      await tester.tap(find.text('افتح'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('M3ConfirmDialog.show is the same dialog', (tester) async {
      Object? result;
      await pumpComponent(
        tester,
        _opener(
          (c) => M3ConfirmDialog.show(c,
              title: 'ت', message: 'م', confirmLabel: 'تأكيد'),
          (r) => result = r,
        ),
      );
      await tester.tap(find.text('افتح'));
      await tester.pumpAndSettle();
      expect(find.byType(TashilConfirmDialog), findsOneWidget);
      await tester.tap(find.text('تأكيد'));
      await tester.pumpAndSettle();
      expect(result, true);
    });
  });

  group('showTashilChoiceDialog', () {
    testWidgets('tapping a choice returns its value and marks selection',
        (tester) async {
      Object? result;
      await pumpComponent(
        tester,
        _opener(
          (c) => showTashilChoiceDialog<String>(
            c,
            title: 'طريقة الدفع',
            selected: 'cash',
            choices: const [
              TashilChoice(value: 'cash', label: 'كاش'),
              TashilChoice(value: 'visa', label: 'فيزا', subtitle: 'بطاقة'),
            ],
          ),
          (r) => result = r,
        ),
      );
      await tester.tap(find.text('افتح'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.radio_button_checked_rounded), findsOneWidget);
      expect(find.text('بطاقة'), findsOneWidget);
      await tester.tap(find.text('فيزا'));
      await tester.pumpAndSettle();
      expect(result, 'visa');
    });

    testWidgets('cancel returns null', (tester) async {
      Object? result = 'unset';
      await pumpComponent(
        tester,
        _opener(
          (c) => showTashilChoiceDialog<String>(c,
              title: 'ت',
              choices: const [TashilChoice(value: 'a', label: 'أ')]),
          (r) => result = r,
        ),
      );
      await tester.tap(find.text('افتح'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('إلغاء'));
      await tester.pumpAndSettle();
      expect(result, isNull);
    });
  });

  group('TashilFormDialog', () {
    testWidgets('submit disables buttons while running, then closes on true',
        (tester) async {
      Object? result = 'unset';
      await pumpComponent(
        tester,
        _opener(
          (c) => TashilFormDialog.show(
            c,
            title: 'صنف جديد',
            form: const Text('حقول'),
            onSubmit: () => Future<bool>.delayed(Duration.zero, () => true),
          ),
          (r) => result = r,
        ),
      );
      await tester.tap(find.text('افتح'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('حفظ'));
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      final cancel = tester.widget<TextButton>(find.byType(TextButton).last);
      expect(cancel.onPressed, isNull);
      await tester.pumpAndSettle();
      expect(result, true);
    });

    testWidgets('returning false keeps the dialog open', (tester) async {
      await pumpComponent(
        tester,
        _opener(
          (c) => TashilFormDialog.show(
            c,
            title: 'ت',
            form: const Text('حقول'),
            onSubmit: () async => false,
          ),
          (_) {},
        ),
      );
      await tester.tap(find.text('افتح'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('حفظ'));
      await tester.pumpAndSettle();
      expect(find.byType(TashilFormDialog), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('an invalid form does not call onSubmit', (tester) async {
      final key = GlobalKey<FormState>();
      var calls = 0;
      await pumpComponent(
        tester,
        _opener(
          (c) => TashilFormDialog.show(
            c,
            title: 'ت',
            formKey: key,
            form: Form(
              key: key,
              child: TextFormField(
                validator: (v) => (v ?? '').isEmpty ? 'مطلوب' : null,
              ),
            ),
            onSubmit: () async {
              calls++;
              return true;
            },
          ),
          (_) {},
        ),
      );
      await tester.tap(find.text('افتح'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('حفظ'));
      await tester.pumpAndSettle();
      expect(calls, 0);
      expect(find.text('مطلوب'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField), 'قيمة');
      await tester.tap(find.text('حفظ'));
      await tester.pumpAndSettle();
      expect(calls, 1);
      expect(find.byType(TashilFormDialog), findsNothing);
    });

    testWidgets('cancel completes false', (tester) async {
      Object? result;
      await pumpComponent(
        tester,
        _opener(
          (c) => TashilFormDialog.show(c,
              title: 'ت', form: const Text('حقول'), onSubmit: () async => true),
          (r) => result = r,
        ),
      );
      await tester.tap(find.text('افتح'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('إلغاء'));
      await tester.pumpAndSettle();
      expect(result, false);
    });
  });
}
