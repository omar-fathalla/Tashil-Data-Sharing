import 'package:flutter/material.dart';

import '../design/components/tashil_filter_chip_group.dart';

/// One option of an [M3FilterChipGroup].
class M3ChipOption<T> {
  const M3ChipOption(this.value, this.label, {this.icon});
  final T value;
  final String label;
  final IconData? icon;
}

/// Filter chips (use [M3SegmentedButtonGroup] for 2–5 mutually exclusive
/// options instead). Kept for existing callers; renders a
/// [TashilFilterChipGroup].
class M3FilterChipGroup<T> extends StatelessWidget {
  const M3FilterChipGroup({
    super.key,
    required this.options,
    required this.selected,
    required this.onChanged,
    this.singleSelect = false,
  });

  final List<M3ChipOption<T>> options;
  final Set<T> selected;
  final ValueChanged<Set<T>> onChanged;

  /// When true exactly one chip is selected (the old choice-chip behaviour).
  final bool singleSelect;

  @override
  Widget build(BuildContext context) {
    return TashilFilterChipGroup<T>(
      options: [
        for (final o in options)
          TashilChipOption<T>(o.value, o.label, icon: o.icon),
      ],
      selected: selected,
      onChanged: onChanged,
      singleSelect: singleSelect,
    );
  }
}
