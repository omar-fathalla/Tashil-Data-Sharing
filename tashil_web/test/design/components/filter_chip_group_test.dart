import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/core/design/components/tashil_filter_chip_group.dart';
import 'package:tashil_web/core/design/tokens.dart';

import 'component_harness.dart';

const _options = <TashilChipOption<String>>[
  TashilChipOption('a', 'مشروبات', semanticsIdentifier: 'chip-a'),
  TashilChipOption('b', 'ألبان'),
  TashilChipOption('c', 'منظفات'),
];

void main() {
  group('TashilFilterChipGroup', () {
    testWidgets('multi-select toggles chips on and off', (tester) async {
      var selected = <String>{'a'};
      await pumpComponent(
        tester,
        StatefulBuilder(
          builder: (context, set) => TashilFilterChipGroup<String>(
            options: _options,
            selected: selected,
            onChanged: (v) => set(() => selected = v),
          ),
        ),
      );
      await tester.tap(find.text('ألبان'));
      await tester.pumpAndSettle();
      expect(selected, {'a', 'b'});
      await tester.tap(find.text('مشروبات'));
      await tester.pumpAndSettle();
      expect(selected, {'b'});
    });

    testWidgets('single-select always keeps exactly one chip', (tester) async {
      var selected = <String>{'a'};
      await pumpComponent(
        tester,
        StatefulBuilder(
          builder: (context, set) => TashilFilterChipGroup<String>(
            options: _options,
            selected: selected,
            singleSelect: true,
            onChanged: (v) => set(() => selected = v),
          ),
        ),
      );
      await tester.tap(find.text('منظفات'));
      await tester.pumpAndSettle();
      expect(selected, {'c'});
      await tester.tap(find.text('منظفات'));
      await tester.pumpAndSettle();
      expect(selected, {'c'});
    });

    testWidgets('a disabled option does not change the selection',
        (tester) async {
      var calls = 0;
      await pumpComponent(
        tester,
        TashilFilterChipGroup<String>(
          options: const [
            TashilChipOption('a', 'متاح'),
            TashilChipOption('b', 'غير متاح', enabled: false),
          ],
          selected: const {},
          onChanged: (_) => calls++,
        ),
      );
      await tester.tap(find.text('غير متاح'));
      await tester.pumpAndSettle();
      expect(calls, 0);
    });

    testWidgets('chips are 8dp apart and wrap on narrow widths',
        (tester) async {
      await pumpComponent(
        tester,
        TashilFilterChipGroup<String>(
          options: [
            for (var i = 0; i < 8; i++) TashilChipOption('$i', 'فئة رقم $i'),
          ],
          selected: const {},
          onChanged: (_) {},
        ),
        width: 360,
      );
      expect(tester.takeException(), isNull);
      final wrap = tester.widget<Wrap>(find.byType(Wrap));
      expect(wrap.spacing, TashilSpacing.sm);
      expect(wrap.runSpacing, TashilSpacing.sm);
      final first = tester.getRect(find.byKey(const ValueKey('tashil_chip_0')));
      final last = tester.getRect(find.byKey(const ValueKey('tashil_chip_7')));
      expect(last.top, greaterThan(first.top), reason: 'wrapped');
    });

    testWidgets('label never fades; check mark replaces the option icon',
        (tester) async {
      await pumpComponent(
        tester,
        TashilFilterChipGroup<String>(
          options: const [
            TashilChipOption('a', 'قائمة', icon: Icons.list_rounded),
            TashilChipOption('b', 'شبكة', icon: Icons.grid_view_rounded),
          ],
          selected: const {'a'},
          onChanged: (_) {},
        ),
      );
      await tester.pumpAndSettle();
      final text = tester.widget<Text>(find.text('قائمة'));
      expect(text.overflow, TextOverflow.visible);
      expect(text.softWrap, isFalse);
      expect(find.byIcon(Icons.list_rounded), findsNothing);
      expect(find.byIcon(Icons.grid_view_rounded), findsOneWidget);
    });

    testWidgets('renders FilterChip, never ChoiceChip', (tester) async {
      await pumpComponent(
        tester,
        TashilFilterChipGroup<String>(
          options: _options,
          selected: const {'a'},
          onChanged: (_) {},
        ),
      );
      expect(find.byType(FilterChip), findsNWidgets(3));
      expect(find.byType(ChoiceChip), findsNothing);
    });

    testWidgets('semantics identifier is exposed', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpComponent(
        tester,
        TashilFilterChipGroup<String>(
          options: _options,
          selected: const {},
          onChanged: (_) {},
        ),
      );
      expect(find.bySemanticsIdentifier('chip-a'), findsOneWidget);
      handle.dispose();
    });
  });
}
