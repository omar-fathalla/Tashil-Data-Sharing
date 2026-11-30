import 'package:flutter/material.dart';

import '../design/components/tashil_button_group.dart';

/// Item descriptor for [M3SegmentedButtonGroup].
class M3SegmentItem<T> {
  final T value;
  final String label;
  final IconData? icon;

  const M3SegmentItem({
    required this.value,
    required this.label,
    this.icon,
  });
}

/// Single-choice group for 2 to 5 options. Kept for existing callers; it now
/// renders a [TashilConnectedButtonGroup] (the guide bans `SegmentedButton`)
/// with full-pill segments, which is the app's rule for 40dp controls.
class M3SegmentedButtonGroup<T> extends StatelessWidget {
  final List<M3SegmentItem<T>> segments;
  final T selectedValue;
  final ValueChanged<T> onSelectionChanged;
  final bool showSelectedCheckmark;

  const M3SegmentedButtonGroup({
    super.key,
    required this.segments,
    required this.selectedValue,
    required this.onSelectionChanged,
    this.showSelectedCheckmark = true,
  });

  @override
  Widget build(BuildContext context) {
    return TashilConnectedButtonGroup<T>(
      segments: [
        for (final s in segments)
          TashilSegment<T>(value: s.value, label: s.label, icon: s.icon),
      ],
      selected: selectedValue,
      onChanged: onSelectionChanged,
      shape: TashilConnectedShape.pill,
      showCheckmark: showSelectedCheckmark,
    );
  }
}
