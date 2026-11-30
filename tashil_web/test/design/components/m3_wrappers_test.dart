import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/core/design/components/tashil_button_group.dart';
import 'package:tashil_web/core/design/components/tashil_filter_chip_group.dart';
import 'package:tashil_web/core/widgets/m3_filter_chip_group.dart';
import 'package:tashil_web/core/widgets/m3_segmented_button_group.dart';

import 'component_harness.dart';

void main() {
  group('legacy wrappers delegate to the Tashil components', () {
    testWidgets('M3SegmentedButtonGroup is a pill connected group',
        (tester) async {
      String selected = 'a';
      await pumpComponent(
        tester,
        StatefulBuilder(
          builder: (context, set) => M3SegmentedButtonGroup<String>(
            segments: const [
              M3SegmentItem(value: 'a', label: 'قيمة'),
              M3SegmentItem(value: 'b', label: 'وحدات'),
            ],
            selectedValue: selected,
            onSelectionChanged: (v) => set(() => selected = v),
            showSelectedCheckmark: false,
          ),
        ),
      );
      final group = tester.widget<TashilConnectedButtonGroup<String>>(
          find.byType(TashilConnectedButtonGroup<String>));
      expect(group.shape, TashilConnectedShape.pill);
      expect(group.showCheckmark, isFalse);
      expect(find.byType(SegmentedButton<String>), findsNothing);
      await tester.tap(find.text('وحدات'));
      await tester.pumpAndSettle();
      expect(selected, 'b');
    });

    testWidgets('M3FilterChipGroup is a TashilFilterChipGroup', (tester) async {
      Set<String> selected = {'a'};
      await pumpComponent(
        tester,
        StatefulBuilder(
          builder: (context, set) => M3FilterChipGroup<String>(
            options: const [
              M3ChipOption('a', 'مشروبات'),
              M3ChipOption('b', 'ألبان'),
            ],
            selected: selected,
            singleSelect: true,
            onChanged: (v) => set(() => selected = v),
          ),
        ),
      );
      expect(find.byType(TashilFilterChipGroup<String>), findsOneWidget);
      await tester.tap(find.text('ألبان'));
      await tester.pumpAndSettle();
      expect(selected, {'b'});
    });
  });
}
