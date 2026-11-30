import 'package:flutter/material.dart';

import '../semantic_colors.dart';
import '../tokens.dart';

/// Meaning of a [TashilStatusTag].
enum TashilStatusTone { neutral, success, warning, info, error }

/// Read-only status label (guide C-25: "status for display only, not a chip").
///
/// Chips in M3 are tapped; a status is not, so it is a pill with no outline
/// and no touch feedback. Colours come from [TashilSemanticColors] (and the
/// `ColorScheme` for error and neutral), so every tone passes 4.5:1 at the
/// standard contrast level and 7:1 at high contrast.
///
/// Pair the colour with words or an [icon]: colour alone must not carry the
/// state.
class TashilStatusTag extends StatelessWidget {
  const TashilStatusTag({
    super.key,
    required this.label,
    this.tone = TashilStatusTone.neutral,
    this.icon,
    this.dense = true,
    this.semanticsLabel,
  });

  final String label;
  final TashilStatusTone tone;

  /// Optional 16dp leading icon.
  final IconData? icon;

  /// 24dp tall when true (default), 32dp otherwise.
  final bool dense;

  /// Read by screen readers instead of [label] (for example "الحالة: متاح").
  final String? semanticsLabel;

  static (Color background, Color foreground) colorsFor(
    BuildContext context,
    TashilStatusTone tone,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final semantic = TashilSemanticColors.of(context);
    TashilToneRoles roles(TashilTone t) => semantic.rolesFor(t, scheme);
    return switch (tone) {
      TashilStatusTone.neutral => (
          scheme.surfaceContainerHigh,
          scheme.onSurface,
        ),
      TashilStatusTone.success => (
          roles(TashilTone.success).container,
          roles(TashilTone.success).onContainer,
        ),
      TashilStatusTone.warning => (
          roles(TashilTone.warning).container,
          roles(TashilTone.warning).onContainer,
        ),
      TashilStatusTone.info => (
          roles(TashilTone.info).container,
          roles(TashilTone.info).onContainer,
        ),
      TashilStatusTone.error => (
          roles(TashilTone.error).container,
          roles(TashilTone.error).onContainer,
        ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final (background, foreground) = colorsFor(context, tone);
    final textTheme = Theme.of(context).textTheme;
    final text = Text(
      label,
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.visible,
      style: textTheme.labelMedium?.copyWith(color: foreground),
    );
    final tag = DecoratedBox(
      decoration: ShapeDecoration(
        color: background,
        shape: const StadiumBorder(),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: dense ? 24.0 : 32.0),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: dense ? TashilSpacing.sm : TashilSpacing.md,
          ),
          child: Center(
            widthFactor: 1.0,
            heightFactor: 1.0,
            child: icon == null
                ? text
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(icon, size: 16.0, color: foreground),
                      const SizedBox(width: TashilSpacing.xs),
                      text,
                    ],
                  ),
          ),
        ),
      ),
    );
    if (semanticsLabel == null) return tag;
    return Semantics(label: semanticsLabel, excludeSemantics: true, child: tag);
  }
}
