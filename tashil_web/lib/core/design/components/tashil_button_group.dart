import 'package:flutter/material.dart';

import '../../testing/test_semantics.dart';
import '../motion.dart';
import '../tokens.dart';
import 'spring_value.dart';

/// Heights of grouped buttons. The guide has XS to XL; a dashboard only needs
/// the first three.
enum TashilButtonSize {
  /// 32dp: dense toolbars.
  xs(32.0, 12.0, 18.0),

  /// 40dp: the default everywhere.
  small(40.0, 16.0, 20.0),

  /// 56dp: a primary choice on its own row.
  medium(56.0, 24.0, 24.0);

  const TashilButtonSize(this.height, this.horizontalPadding, this.iconSize);

  final double height;
  final double horizontalPadding;
  final double iconSize;

  TextStyle? labelStyle(TextTheme theme) => switch (this) {
        xs => theme.labelMedium,
        small => theme.labelLarge,
        medium => theme.titleSmall,
      };
}

/// Corner treatment of the segments in a [TashilConnectedButtonGroup].
enum TashilConnectedShape {
  /// The guide's connected group: outer corners are round, the corners facing
  /// a neighbour are 8dp, and the selected segment is fully round.
  connected,

  /// Every segment is a full pill. This is what the app uses today (owner
  /// decision F1: every 40dp control is full-round). Pressing still morphs the
  /// segment so the feedback is the same.
  pill,
}

/// One option of a [TashilConnectedButtonGroup].
class TashilSegment<T> {
  const TashilSegment({
    required this.value,
    required this.label,
    this.icon,
    this.tooltip,
    this.semanticsIdentifier,
    this.enabled = true,
  });

  final T value;
  final String label;
  final IconData? icon;
  final String? tooltip;

  /// Stable id for web automation (see `docs/SEMANTICS_TEST_IDS.md`).
  final String? semanticsIdentifier;
  final bool enabled;
}

/// Connected button group (guide C-06): pick exactly one of 2 to 5 options.
///
/// Replaces `SegmentedButton`, which the guide bans. Segments sit 2dp apart,
/// the selected one uses `secondaryContainer`, and a segment morphs its corners
/// with `TashilSpring.fastSpatial` when it is pressed or selected.
///
/// If the segments do not fit the available width they wrap to a second row
/// instead of overflowing.
///
/// The tap target is [TashilSizes.minTouch] tall while the painted segment keeps
/// the height of [size].
class TashilConnectedButtonGroup<T> extends StatelessWidget {
  const TashilConnectedButtonGroup({
    super.key,
    required this.segments,
    required this.selected,
    required this.onChanged,
    this.size = TashilButtonSize.small,
    this.shape = TashilConnectedShape.connected,
    this.showCheckmark = true,
    this.minSegmentWidth = 64.0,
  }) : assert(segments.length > 0);

  final List<TashilSegment<T>> segments;
  final T selected;
  final ValueChanged<T> onChanged;
  final TashilButtonSize size;
  final TashilConnectedShape shape;

  /// Shows a check before the selected label so selection is not colour-only.
  final bool showCheckmark;

  /// Minimum label width, so short labels ("قيمة") do not make a thin segment.
  final double minSegmentWidth;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 2.0,
      runSpacing: 2.0,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (var i = 0; i < segments.length; i++)
          _Segment<T>(
            key: ValueKey('tashil_segment_${segments[i].value}'),
            segment: segments[i],
            selected: segments[i].value == selected,
            isFirst: i == 0,
            isLast: i == segments.length - 1,
            size: size,
            shape: shape,
            showCheckmark: showCheckmark,
            minWidth: minSegmentWidth,
            onTap: segments[i].enabled
                ? () {
                    if (segments[i].value != selected) {
                      onChanged(segments[i].value);
                    }
                  }
                : null,
          ),
      ],
    );
  }
}

class _Segment<T> extends StatefulWidget {
  const _Segment({
    super.key,
    required this.segment,
    required this.selected,
    required this.isFirst,
    required this.isLast,
    required this.size,
    required this.shape,
    required this.showCheckmark,
    required this.minWidth,
    required this.onTap,
  });

  final TashilSegment<T> segment;
  final bool selected;
  final bool isFirst;
  final bool isLast;
  final TashilButtonSize size;
  final TashilConnectedShape shape;
  final bool showCheckmark;
  final double minWidth;
  final VoidCallback? onTap;

  @override
  State<_Segment<T>> createState() => _SegmentState<T>();
}

class _SegmentState<T> extends State<_Segment<T>> {
  bool _pressed = false;
  bool _focused = false;

  double get _full => widget.size.height / 2;

  /// Corner radius of the corners that face a neighbour.
  double get _innerRadius {
    if (_pressed) return TashilRadius.extraSmall;
    if (widget.selected) return _full;
    return widget.shape == TashilConnectedShape.pill
        ? _full
        : TashilRadius.small;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final enabled = widget.onTap != null;
    final seg = widget.segment;

    final Color background =
        widget.selected ? scheme.secondaryContainer : Colors.transparent;
    final Color foreground =
        widget.selected ? scheme.onSecondaryContainer : scheme.onSurface;
    final Color content =
        enabled ? foreground : scheme.onSurface.withValues(alpha: 0.38);
    final Color border =
        enabled ? scheme.outline : scheme.onSurface.withValues(alpha: 0.12);

    final tapHeight = widget.size.height < TashilSizes.minTouch
        ? TashilSizes.minTouch
        : widget.size.height;

    Widget visual = TashilSpringValue(
      value: _innerRadius,
      builder: (context, radius, child) {
        final inner = Radius.circular(radius.clamp(0.0, _full));
        final outer = Radius.circular(_full);
        final single = widget.isFirst && widget.isLast;
        final start = single || widget.isFirst ? outer : inner;
        final end = single || widget.isLast ? outer : inner;
        final shapeBorder = RoundedRectangleBorder(
          borderRadius: BorderRadiusDirectional.only(
            topStart: start,
            bottomStart: start,
            topEnd: end,
            bottomEnd: end,
          ),
          side: BorderSide(
            color: _focused ? scheme.primary : border,
            width: _focused ? 2.0 : 1.0,
          ),
        );
        return Material(
          color: background,
          animationDuration: Duration.zero,
          shape: shapeBorder,
          child: InkWell(
            customBorder: shapeBorder,
            onTap: widget.onTap,
            onHighlightChanged: (v) => setState(() => _pressed = v),
            onFocusChange: (v) => setState(() => _focused = v),
            overlayColor: WidgetStateProperty.resolveWith((states) {
              if (states.contains(WidgetState.pressed)) {
                return content.withValues(alpha: 0.10);
              }
              if (states.contains(WidgetState.focused)) {
                return content.withValues(alpha: 0.10);
              }
              if (states.contains(WidgetState.hovered)) {
                return content.withValues(alpha: 0.08);
              }
              return Colors.transparent;
            }),
            child: child,
          ),
        );
      },
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: widget.size.height),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: widget.size.horizontalPadding,
          ),
          child: IconTheme(
            data: IconThemeData(color: content, size: widget.size.iconSize),
            child: DefaultTextStyle(
              style:
                  (widget.size.labelStyle(theme.textTheme) ?? const TextStyle())
                      .copyWith(color: content),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _Leading(
                    show: widget.selected && widget.showCheckmark,
                    icon: seg.icon,
                  ),
                  ConstrainedBox(
                    constraints: BoxConstraints(minWidth: widget.minWidth),
                    child: Text(
                      seg.label,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.visible,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    visual = SizedBox(
      height: tapHeight,
      child: Center(widthFactor: 1.0, child: visual),
    );

    Widget result = MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: visual,
      ),
    );

    if (seg.tooltip != null) {
      result = Tooltip(message: seg.tooltip!, child: result);
    }

    return Semantics(
      container: true,
      button: true,
      selected: widget.selected,
      enabled: enabled,
      inMutuallyExclusiveGroup: true,
      identifier: seg.semanticsIdentifier,
      label: seg.label,
      onTap: widget.onTap,
      excludeSemantics: true,
      child: result,
    );
  }
}

/// Check mark (when selected) or the segment's own icon, with the width change
/// animated so the segment does not jump when it becomes selected.
class _Leading extends StatelessWidget {
  const _Leading({required this.show, required this.icon});

  final bool show;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final IconData? data = show ? Icons.check_rounded : icon;
    const gap = TashilSpacing.sm;
    return AnimatedSize(
      duration: TashilMotion.scaled(
        context,
        TashilSpring.fastEffects.duration,
      ),
      curve: Curves.easeOut,
      alignment: AlignmentDirectional.centerStart,
      child: data == null
          ? const SizedBox.shrink()
          : Padding(
              padding: const EdgeInsetsDirectional.only(end: gap),
              child: Icon(data),
            ),
    );
  }
}

/// Visual kind of a [TashilButtonItem].
enum TashilButtonKind { filled, tonal, outlined, text, danger }

/// One action of a [TashilButtonGroup].
class TashilButtonItem {
  const TashilButtonItem({
    required this.label,
    required this.onPressed,
    this.icon,
    this.kind = TashilButtonKind.tonal,
    this.selected,
    this.tooltip,
    this.semanticsIdentifier,
    this.isLoading = false,
    this.key,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final TashilButtonKind kind;

  /// When non-null the item is a toggle and a selected one uses the
  /// `secondary` fill.
  final bool? selected;
  final String? tooltip;
  final String? semanticsIdentifier;
  final bool isLoading;
  final Key? key;
}

/// Standard button group (guide C-06): related actions in a row, 12dp apart.
/// Pressing morphs the button's corners from a pill to 8dp with
/// `TashilSpring.fastSpatial`.
///
/// Items wrap onto a new row when the width runs out. (The guide's compact
/// overflow menu is not implemented: dashboards have few actions per group.)
class TashilButtonGroup extends StatelessWidget {
  const TashilButtonGroup({
    super.key,
    required this.items,
    this.size = TashilButtonSize.small,
  });

  final List<TashilButtonItem> items;
  final TashilButtonSize size;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: TashilSpacing.md,
      runSpacing: TashilSpacing.sm,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [for (final i in items) _buildItem(context, i)],
    );
  }

  ButtonStyle _style(ColorScheme scheme, TashilButtonItem i) {
    final base = switch (i.kind) {
      TashilButtonKind.danger => FilledButton.styleFrom(
          backgroundColor: scheme.errorContainer,
          foregroundColor: scheme.onErrorContainer,
        ),
      _ when i.selected == true => FilledButton.styleFrom(
          backgroundColor: scheme.secondary,
          foregroundColor: scheme.onSecondary,
        ),
      _ => const ButtonStyle(),
    };
    return base.copyWith(
      minimumSize: WidgetStatePropertyAll(Size(0, size.height)),
      animationDuration: TashilSpring.fastSpatial.duration,
      shape: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.pressed)
            ? const RoundedRectangleBorder(
                borderRadius: TashilRadius.smallBorder,
              )
            : const StadiumBorder(),
      ),
    );
  }

  Widget _buildItem(BuildContext context, TashilButtonItem i) {
    final scheme = Theme.of(context).colorScheme;
    final onPressed = i.isLoading ? null : i.onPressed;
    final style = _style(scheme, i);
    final Widget? leading = i.isLoading
        ? const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : (i.icon == null ? null : Icon(i.icon));
    final label = Text(i.label);

    Widget button = switch (i.kind) {
      TashilButtonKind.filled => leading == null
          ? FilledButton(
              key: i.key, onPressed: onPressed, style: style, child: label)
          : FilledButton.icon(
              key: i.key,
              onPressed: onPressed,
              style: style,
              icon: leading,
              label: label),
      TashilButtonKind.outlined => leading == null
          ? OutlinedButton(
              key: i.key, onPressed: onPressed, style: style, child: label)
          : OutlinedButton.icon(
              key: i.key,
              onPressed: onPressed,
              style: style,
              icon: leading,
              label: label),
      TashilButtonKind.text => leading == null
          ? TextButton(
              key: i.key, onPressed: onPressed, style: style, child: label)
          : TextButton.icon(
              key: i.key,
              onPressed: onPressed,
              style: style,
              icon: leading,
              label: label),
      TashilButtonKind.tonal || TashilButtonKind.danger => leading == null
          ? FilledButton.tonal(
              key: i.key, onPressed: onPressed, style: style, child: label)
          : FilledButton.tonalIcon(
              key: i.key,
              onPressed: onPressed,
              style: style,
              icon: leading,
              label: label),
    };

    if (i.tooltip != null) {
      button = Tooltip(message: i.tooltip!, child: button);
    }
    if (i.semanticsIdentifier != null) {
      button = TestSemantics.button(
        identifier: i.semanticsIdentifier!,
        label: i.label,
        onPressed: onPressed,
        child: button,
      );
    }
    return button;
  }
}
