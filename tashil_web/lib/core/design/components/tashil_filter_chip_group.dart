import 'package:flutter/material.dart';

import '../tokens.dart';

/// One option of a [TashilFilterChipGroup].
class TashilChipOption<T> {
  const TashilChipOption(
    this.value,
    this.label, {
    this.icon,
    this.semanticsIdentifier,
    this.enabled = true,
  });

  final T value;

  /// 20 characters at most (guide C-11). Longer labels are not cut here; they
  /// make the chip wider, so shorten the text at the call site.
  final String label;
  final IconData? icon;
  final String? semanticsIdentifier;
  final bool enabled;
}

/// A group of filter chips (guide C-11): filter a list by one or more values.
///
/// Replaces `ChoiceChip`, which the guide bans. For exactly one of 2 to 5
/// options use `TashilConnectedButtonGroup` instead; set [singleSelect] here
/// only when there are too many options for a button group (then one chip is
/// always selected, like a choice chip, but built from `FilterChip`).
///
/// Chips are 8dp apart in both directions and wrap onto more rows. The label
/// never fades its edge: CanvasKit can measure a pure-Arabic label a fraction
/// of a pixel narrower than it paints, and the chip's default fade would then
/// draw a faded edge on text that fits.
class TashilFilterChipGroup<T> extends StatelessWidget {
  const TashilFilterChipGroup({
    super.key,
    required this.options,
    required this.selected,
    required this.onChanged,
    this.singleSelect = false,
    this.showCheckmark = true,
  });

  final List<TashilChipOption<T>> options;
  final Set<T> selected;
  final ValueChanged<Set<T>> onChanged;
  final bool singleSelect;
  final bool showCheckmark;

  void _toggle(T value, bool on) {
    if (singleSelect) {
      onChanged({value});
      return;
    }
    final next = Set<T>.of(selected);
    on ? next.add(value) : next.remove(value);
    onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: TashilSpacing.sm,
      runSpacing: TashilSpacing.sm,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final o in options) _chip(o),
      ],
    );
  }

  Widget _chip(TashilChipOption<T> o) {
    final chip = FilterChip(
      key: ValueKey('tashil_chip_${o.value}'),
      label: Text(
        o.label,
        softWrap: false,
        overflow: TextOverflow.visible,
      ),
      avatar: o.icon == null || selected.contains(o.value)
          ? null
          : Icon(o.icon, size: 18.0),
      selected: selected.contains(o.value),
      showCheckmark: showCheckmark,
      onSelected: o.enabled ? (on) => _toggle(o.value, on) : null,
    );
    if (o.semanticsIdentifier == null) return chip;
    return Semantics(identifier: o.semanticsIdentifier, child: chip);
  }
}
