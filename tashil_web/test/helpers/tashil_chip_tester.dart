import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Taps the chip labelled [label] inside the chip group keyed [group]
/// (TashilFilterChipGroup / TashilConnectedButtonGroup replace dropdowns).
Future<void> selectTashilChip(
    WidgetTester tester, Key group, String label) async {
  final chip = find
      .descendant(
        of: find.byKey(group),
        matching: find.textContaining(label),
      )
      .first;
  await tester.ensureVisible(chip);
  await tester.pumpAndSettle();
  await tester.tap(chip);
  await tester.pumpAndSettle();
}
