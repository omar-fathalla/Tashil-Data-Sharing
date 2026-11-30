import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/core/design/components/tashil_card.dart';
import 'package:tashil_web/core/design/components/tashil_date_field.dart';
import 'package:tashil_web/core/design/components/tashil_search_field.dart';
import 'package:tashil_web/core/design/components/tashil_text_field.dart';
import 'package:tashil_web/core/design/tokens.dart';
import 'package:tashil_web/core/widgets/m3_card.dart';

import 'component_harness.dart';

void main() {
  group('TashilTextField', () {
    testWidgets('required adds an asterisk to the label', (tester) async {
      await pumpComponent(
        tester,
        const SizedBox(
            width: 300, child: TashilTextField(label: 'الاسم', required: true)),
      );
      expect(find.text('الاسم *'), findsOneWidget);
    });

    testWidgets('error replaces the helper and shows an icon', (tester) async {
      await pumpComponent(
        tester,
        const SizedBox(
          width: 300,
          child: TashilTextField(
            label: 'الاسم',
            helper: 'اسم الصنف',
            errorText: 'الاسم مطلوب',
          ),
        ),
      );
      await tester.pump();
      expect(find.text('الاسم مطلوب'), findsOneWidget);
      expect(find.text('اسم الصنف'), findsNothing);
      expect(find.byIcon(Icons.error_rounded), findsOneWidget);
    });

    testWidgets('validator error from a Form is shown with the icon',
        (tester) async {
      final key = GlobalKey<FormState>();
      await pumpComponent(
        tester,
        SizedBox(
          width: 300,
          child: Form(
            key: key,
            child: TashilTextField(
              label: 'السعر',
              validator: (v) => (v ?? '').isEmpty ? 'اكتب السعر' : null,
            ),
          ),
        ),
      );
      expect(key.currentState!.validate(), isFalse);
      await tester.pump();
      expect(find.text('اكتب السعر'), findsOneWidget);
      expect(find.byIcon(Icons.error_rounded), findsOneWidget);
    });

    testWidgets('read-only says so and does not take input', (tester) async {
      final c = TextEditingController(text: 'ثابت');
      await pumpComponent(
        tester,
        SizedBox(
          width: 300,
          child: TashilTextField(label: 'الكود', controller: c, readOnly: true),
        ),
      );
      expect(find.text(TashilTextField.readOnlyNote), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'تغيير');
      expect(c.text, 'ثابت');
    });

    testWidgets('multi-line is capped at 4 lines', (tester) async {
      await pumpComponent(
        tester,
        const SizedBox(
            width: 300, child: TashilTextField(label: 'ملاحظات', maxLines: 9)),
      );
      expect(tester.widget<TextField>(find.byType(TextField)).maxLines, 4);
    });

    testWidgets('suffix text shows the currency after the amount',
        (tester) async {
      await pumpComponent(
        tester,
        const SizedBox(
          width: 300,
          child: TashilTextField(label: 'السعر', suffixText: 'ج.م'),
        ),
      );
      await tester.tap(find.byType(TextField));
      await tester.pump();
      expect(find.text('ج.م'), findsOneWidget);
    });

    testWidgets('normalizeDigits converts Arabic digits as you type',
        (tester) async {
      final c = TextEditingController();
      await pumpComponent(
        tester,
        SizedBox(
          width: 300,
          child: TashilTextField(
              label: 'الكمية', controller: c, normalizeDigits: true),
        ),
      );
      await tester.enterText(find.byType(TextField), '١٢٣٫٥');
      expect(c.text, '123.5');
    });

    testWidgets('digits formatter leaves Latin text alone', (tester) async {
      const f = TashilDigitsFormatter();
      const v = TextEditingValue(text: 'abc 12');
      expect(f.formatEditUpdate(TextEditingValue.empty, v), v);
    });

    testWidgets('obscured fields stay single line', (tester) async {
      await pumpComponent(
        tester,
        const SizedBox(
          width: 300,
          child: TashilTextField(
              label: 'كلمة السر', obscureText: true, maxLines: 3),
        ),
      );
      expect(tester.widget<TextField>(find.byType(TextField)).maxLines, 1);
    });

    testWidgets('semantics identifier is exposed', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpComponent(
        tester,
        const SizedBox(
          width: 300,
          child: TashilTextField(
              label: 'البريد', semanticsIdentifier: 'login-email'),
        ),
      );
      expect(find.bySemanticsIdentifier('login-email'), findsOneWidget);
      handle.dispose();
    });
  });

  group('TashilFormColumn', () {
    testWidgets('spaces fields 16dp apart and caps width at 560dp',
        (tester) async {
      await pumpComponent(
        tester,
        const TashilFormColumn(children: [
          TashilTextField(key: ValueKey('a'), label: 'أ'),
          TashilTextField(key: ValueKey('b'), label: 'ب'),
        ]),
        width: 1400,
      );
      final a = tester.getRect(find.byKey(const ValueKey('a')));
      final b = tester.getRect(find.byKey(const ValueKey('b')));
      expect(a.width, 560);
      expect(b.top - a.bottom, TashilSpacing.lg);
    });

    testWidgets('uses the full width when narrow', (tester) async {
      await pumpComponent(
        tester,
        const TashilFormColumn(children: [
          TashilTextField(key: ValueKey('a'), label: 'أ'),
        ]),
        width: 360,
      );
      expect(tester.getSize(find.byKey(const ValueKey('a'))).width, 360 - 16);
    });

    testWidgets('required note renders', (tester) async {
      await pumpComponent(tester, const TashilRequiredFieldsNote());
      expect(find.text('* حقول مطلوبة'), findsOneWidget);
    });
  });

  group('TashilSearchField', () {
    testWidgets('Enter submits (barcode scanner path)', (tester) async {
      String? submitted;
      await pumpComponent(
        tester,
        SizedBox(
          width: 400,
          child: TashilSearchField(onSubmitted: (v) => submitted = v),
        ),
      );
      await tester.enterText(find.byType(TextField), '6221155001241');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(submitted, '6221155001241');
    });

    testWidgets('clear button appears with text and clears', (tester) async {
      final events = <String>[];
      await pumpComponent(
        tester,
        SizedBox(
          width: 400,
          child: TashilSearchField(
            onChanged: events.add,
            onCleared: () => events.add('cleared'),
          ),
        ),
      );
      expect(find.byIcon(Icons.close_rounded), findsNothing);
      await tester.enterText(find.byType(TextField), 'زيت');
      await tester.pump();
      expect(find.byIcon(Icons.close_rounded), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pump();
      expect(find.byIcon(Icons.close_rounded), findsNothing);
      expect(events, ['زيت', '', 'cleared']);
    });

    testWidgets('debounced callback fires once after the pause',
        (tester) async {
      final calls = <String>[];
      await pumpComponent(
        tester,
        SizedBox(
          width: 400,
          child: TashilSearchField(onDebouncedChanged: calls.add),
        ),
      );
      await tester.enterText(find.byType(TextField), 'ز');
      await tester.pump(const Duration(milliseconds: 100));
      await tester.enterText(find.byType(TextField), 'زي');
      await tester.pump(const Duration(milliseconds: 100));
      await tester.enterText(find.byType(TextField), 'زيت');
      expect(calls, isEmpty);
      await tester.pump(const Duration(milliseconds: 400));
      expect(calls, ['زيت']);
    });

    testWidgets('is a pill on surfaceContainerHigh at least 48dp tall',
        (tester) async {
      await pumpComponent(
        tester,
        const SizedBox(width: 400, child: TashilSearchField()),
      );
      final size = tester.getSize(find.byType(SearchBar));
      expect(size.height, greaterThanOrEqualTo(TashilSizes.minTouch));
      final scheme =
          Theme.of(tester.element(find.byType(SearchBar))).colorScheme;
      expect(
        tester
            .widget<SearchBar>(find.byType(SearchBar))
            .backgroundColor!
            .resolve({}),
        scheme.surfaceContainerHigh,
      );
    });

    testWidgets('works with an external controller', (tester) async {
      final c = TextEditingController(text: 'موجود');
      await pumpComponent(
        tester,
        SizedBox(width: 400, child: TashilSearchField(controller: c)),
      );
      expect(find.byIcon(Icons.close_rounded), findsOneWidget);
      c.text = '';
      await tester.pump();
      expect(find.byIcon(Icons.close_rounded), findsNothing);
    });
  });

  group('TashilDateField', () {
    final first = DateTime(2020);
    final last = DateTime(2030, 12, 31);

    test('parse and format', () {
      expect(TashilDateField.format(DateTime(2026, 3, 5)), '05/03/2026');
      expect(TashilDateField.parse('5/3/2026'), DateTime(2026, 3, 5));
      expect(TashilDateField.parse('٠٥-٠٣-٢٠٢٦'), DateTime(2026, 3, 5));
      expect(TashilDateField.parse('31/02/2026'), isNull);
      expect(TashilDateField.parse('2026/03/05'), isNull);
      expect(TashilDateField.parse('كلام'), isNull);
    });

    testWidgets('typing a full date emits it, Arabic digits included',
        (tester) async {
      DateTime? got;
      await pumpComponent(
        tester,
        SizedBox(
          width: 320,
          child: TashilDateField(
            label: 'من تاريخ',
            value: null,
            firstDate: first,
            lastDate: last,
            onChanged: (d) => got = d,
          ),
        ),
      );
      await tester.enterText(find.byType(TextField), '١٥/٠٣/٢٠٢٦');
      await tester.pump();
      expect(got, DateTime(2026, 3, 15));
    });

    testWidgets('invalid text shows the format error', (tester) async {
      await pumpComponent(
        tester,
        SizedBox(
          width: 320,
          child: TashilDateField(
            label: 'من تاريخ',
            value: null,
            firstDate: first,
            lastDate: last,
            onChanged: (_) {},
          ),
        ),
      );
      await tester.enterText(find.byType(TextField), '31/02/2026');
      await tester.pump();
      expect(find.text(TashilDateField.formatError), findsOneWidget);
    });

    testWidgets('out of range shows the range error and does not emit',
        (tester) async {
      DateTime? got;
      await pumpComponent(
        tester,
        SizedBox(
          width: 320,
          child: TashilDateField(
            label: 'من تاريخ',
            value: null,
            firstDate: first,
            lastDate: last,
            onChanged: (d) => got = d,
          ),
        ),
      );
      await tester.enterText(find.byType(TextField), '01/01/2010');
      await tester.pump();
      expect(find.text(TashilDateField.rangeError), findsOneWidget);
      expect(got, isNull);
    });

    testWidgets('shows the initial value and follows external changes',
        (tester) async {
      Widget build(DateTime? v) => SizedBox(
            width: 320,
            child: TashilDateField(
              label: 'تاريخ',
              value: v,
              firstDate: first,
              lastDate: last,
              onChanged: (_) {},
            ),
          );
      await pumpComponent(tester, build(DateTime(2026, 1, 2)));
      expect(find.text('02/01/2026'), findsOneWidget);
      await pumpComponent(tester, build(DateTime(2027, 6, 7)));
      expect(find.text('07/06/2027'), findsOneWidget);
    });

    testWidgets('calendar button picks a date', (tester) async {
      DateTime? got;
      await pumpComponent(
        tester,
        SizedBox(
          width: 320,
          child: TashilDateField(
            label: 'تاريخ',
            value: DateTime(2026, 3, 10),
            firstDate: first,
            lastDate: last,
            onChanged: (d) => got = d,
          ),
        ),
        height: 900,
      );
      await tester.tap(find.byIcon(Icons.calendar_month_rounded));
      await tester.pumpAndSettle();
      final l10n = MaterialLocalizations.of(
          tester.element(find.byType(TashilDateField)));
      await tester.tap(find.text(l10n.formatDecimal(15)).first);
      await tester.pump();
      await tester.tap(find.text(l10n.okButtonLabel));
      await tester.pumpAndSettle();
      expect(got, DateTime(2026, 3, 15));
      expect(find.text('15/03/2026'), findsOneWidget);
    });

    testWidgets('required empty field reports required', (tester) async {
      final key = GlobalKey<FormState>();
      await pumpComponent(
        tester,
        SizedBox(
          width: 320,
          child: Form(
            key: key,
            child: TashilDateField(
              label: 'تاريخ',
              value: null,
              required: true,
              firstDate: first,
              lastDate: last,
              onChanged: (_) {},
            ),
          ),
        ),
      );
      expect(key.currentState!.validate(), isFalse);
      await tester.pump();
      expect(find.text('التاريخ مطلوب'), findsOneWidget);
    });
  });

  group('TashilCard', () {
    testWidgets('variants use the guide colours and 12dp corners',
        (tester) async {
      await pumpComponent(
        tester,
        const Column(children: [
          TashilCard.filled(key: ValueKey('f'), child: Text('أ')),
          TashilCard.outlined(key: ValueKey('o'), child: Text('ب')),
          TashilCard(
              key: ValueKey('e'),
              variant: TashilCardVariant.elevated,
              child: Text('ج')),
        ]),
      );
      final scheme =
          Theme.of(tester.element(find.byKey(const ValueKey('f')))).colorScheme;
      Card card(String k) => tester.widget<Card>(find
              .descendant(
                  of: find.byKey(ValueKey(k)), matching: find.byType(Card))
              .first
              .evaluate()
              .isEmpty
          ? find.byKey(ValueKey(k))
          : find
              .descendant(
                  of: find.byKey(ValueKey(k)), matching: find.byType(Card))
              .first);
      expect(card('f').color, scheme.surfaceContainerHighest);
      expect(card('e').color, scheme.surfaceContainerLow);
      expect(card('f').shape, TashilRadius.mediumShape);
    });

    testWidgets('padding defaults to 16dp', (tester) async {
      await pumpComponent(
        tester,
        const TashilCard(
            child: SizedBox(key: ValueKey('c'), width: 100, height: 40)),
      );
      final card = tester.getRect(find.byType(Card));
      final child = tester.getRect(find.byKey(const ValueKey('c')));
      expect(child.left - card.left, 16.0);
    });

    testWidgets('onTap makes it a button with ink', (tester) async {
      var taps = 0;
      await pumpComponent(
        tester,
        TashilCard(
            onTap: () => taps++,
            semanticsLabel: 'فتح',
            child: const Text('بطاقة')),
      );
      await tester.tap(find.text('بطاقة'));
      expect(taps, 1);
      expect(find.byType(InkWell), findsOneWidget);
    });

    testWidgets('no onTap means no ink', (tester) async {
      await pumpComponent(tester, const TashilCard(child: Text('ثابتة')));
      expect(find.byType(InkWell), findsNothing);
    });

    testWidgets('M3Card delegates', (tester) async {
      await pumpComponent(
        tester,
        const M3Card.filled(child: Text('قديم')),
      );
      expect(find.byType(TashilCard), findsOneWidget);
    });
  });
}
