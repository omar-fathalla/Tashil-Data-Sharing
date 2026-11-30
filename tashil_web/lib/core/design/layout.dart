import 'package:flutter/material.dart';

import 'tokens.dart';

/// Window breakpoints of the guide (4.8). Same thresholds as the legacy
/// `M3WindowSizeClass` (600 / 840 / 1200 / 1600); columns, margins and pane
/// counts follow the guide table rather than the legacy `M3Layout` numbers.
enum TashilBreakpoint {
  /// Under 600dp.
  compact(minWidth: 0, columns: 4, margin: 16, maxPanes: 1),

  /// 600 to 839dp.
  medium(minWidth: 600, columns: 8, margin: 24, maxPanes: 1),

  /// 840 to 1199dp.
  expanded(minWidth: 840, columns: 8, margin: 24, maxPanes: 2),

  /// 1200 to 1599dp.
  large(minWidth: 1200, columns: 12, margin: 24, maxPanes: 2),

  /// 1600dp and up.
  extraLarge(minWidth: 1600, columns: 12, margin: 24, maxPanes: 3);

  const TashilBreakpoint({
    required this.minWidth,
    required this.columns,
    required this.margin,
    required this.maxPanes,
  });

  /// Inclusive lower bound of the window width in dp.
  final double minWidth;
  final int columns;

  /// Horizontal page margin in dp.
  final double margin;

  /// Most panes that fit side by side. `medium` shows one pane, or two for
  /// light content (see [TashilPaneLayout.lightContent]).
  final int maxPanes;

  static TashilBreakpoint fromWidth(double width) {
    var result = TashilBreakpoint.compact;
    for (final b in TashilBreakpoint.values) {
      if (width >= b.minWidth) result = b;
    }
    return result;
  }

  bool operator <(TashilBreakpoint other) => index < other.index;
  bool operator <=(TashilBreakpoint other) => index <= other.index;
  bool operator >(TashilBreakpoint other) => index > other.index;
  bool operator >=(TashilBreakpoint other) => index >= other.index;

  /// Fixed supporting-pane width (guide: 360dp on expanded, 412dp on large),
  /// or null where the layout shows a single pane.
  double? get fixedPaneWidth => switch (this) {
        TashilBreakpoint.compact || TashilBreakpoint.medium => null,
        TashilBreakpoint.expanded => TashilSizes.paneFixedExpanded,
        TashilBreakpoint.large ||
        TashilBreakpoint.extraLarge =>
          TashilSizes.paneFixedLarge,
      };
}

/// How primary navigation presents at a breakpoint.
enum TashilNavigationMode {
  /// Compact: bottom navigation bar.
  bottomBar,

  /// Medium (and expanded by default): collapsed rail.
  railCollapsed,

  /// Large and up (optional on expanded): extended rail.
  railExtended,
}

/// Resolved layout facts for the current window.
@immutable
class TashilLayoutMetrics {
  const TashilLayoutMetrics(this.width);

  factory TashilLayoutMetrics.fromWidth(double width) =>
      TashilLayoutMetrics(width);

  final double width;

  TashilBreakpoint get size => TashilBreakpoint.fromWidth(width);
  int get columns => size.columns;
  double get margin => size.margin;
  int get maxPanes => size.maxPanes;

  /// Navigation presentation. [allowExtended] lets an expanded window use the
  /// extended rail (the guide allows either there).
  TashilNavigationMode navigationMode({bool allowExtended = false}) {
    switch (size) {
      case TashilBreakpoint.compact:
        return TashilNavigationMode.bottomBar;
      case TashilBreakpoint.medium:
        return TashilNavigationMode.railCollapsed;
      case TashilBreakpoint.expanded:
        return allowExtended
            ? TashilNavigationMode.railExtended
            : TashilNavigationMode.railCollapsed;
      case TashilBreakpoint.large:
      case TashilBreakpoint.extraLarge:
        return TashilNavigationMode.railExtended;
    }
  }

  /// Width the navigation rail occupies in [navigationMode].
  double navigationWidth({bool allowExtended = false}) =>
      switch (navigationMode(allowExtended: allowExtended)) {
        TashilNavigationMode.bottomBar => 0,
        TashilNavigationMode.railCollapsed => TashilSizes.navRailCollapsed,
        TashilNavigationMode.railExtended => TashilSizes.navRailExtended,
      };

  /// Full-screen dialogs only on compact; regular dialogs from 600dp.
  bool get dialogsAreFullScreen => size == TashilBreakpoint.compact;
}

/// Layout entry points.
abstract final class TashilLayout {
  static TashilLayoutMetrics of(BuildContext context) =>
      TashilLayoutMetrics.fromWidth(MediaQuery.sizeOf(context).width);

  static TashilLayoutMetrics fromConstraints(BoxConstraints constraints) =>
      TashilLayoutMetrics.fromWidth(constraints.maxWidth);

  static TashilBreakpoint breakpointOf(BuildContext context) =>
      of(context).size;
}

/// Reflow strategy for the secondary pane when the window is too narrow for
/// two panes.
enum TashilPaneAdaptation {
  /// Hide the secondary pane.
  hide,

  /// Show the secondary pane below the primary one.
  reflow,
}

/// Primary + supporting pane layout (guide 4.8, Panes).
///
/// From `expanded` (840dp) the supporting pane is a fixed 360dp (412dp from
/// `large`) with a 24dp gap, and the primary pane takes the rest. In RTL the
/// primary pane is on the right, because the first child of a `Row` starts at
/// the reading start. Below that the supporting pane is hidden or reflowed
/// under the primary one per [adaptation].
class TashilPaneLayout extends StatelessWidget {
  const TashilPaneLayout({
    super.key,
    required this.primary,
    this.secondary,
    this.adaptation = TashilPaneAdaptation.reflow,
    this.lightContent = false,
    this.gap = TashilSizes.paneGap,
  });

  final Widget primary;
  final Widget? secondary;
  final TashilPaneAdaptation adaptation;

  /// Light content (a short form, a summary card) may use two panes already on
  /// `medium`; heavy content (tables) keeps one.
  final bool lightContent;
  final double gap;

  @override
  Widget build(BuildContext context) {
    final second = secondary;
    if (second == null) return primary;
    return LayoutBuilder(
      builder: (context, constraints) {
        final bp = TashilLayout.fromConstraints(constraints).size;
        final twoPanes = bp >= TashilBreakpoint.expanded ||
            (lightContent && bp == TashilBreakpoint.medium);
        if (!twoPanes) {
          if (adaptation == TashilPaneAdaptation.hide) return primary;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [primary, SizedBox(height: gap), second],
          );
        }
        final width = bp.fixedPaneWidth ?? TashilSizes.paneFixedExpanded;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: primary),
            SizedBox(width: gap),
            SizedBox(width: width, child: second),
          ],
        );
      },
    );
  }
}

/// Density steps (guide 4.9): 0 down to -3, each step removes 4dp of padding.
/// Optional and chosen by the person, never applied automatically. Touch
/// targets stay at [TashilSizes.minTouch] whatever the density.
enum TashilDensity {
  standard(0),
  compact(-1),
  dense(-2),
  denser(-3);

  const TashilDensity(this.step);

  final int step;

  /// Padding removed from each side's usual value, in dp (0, 4, 8, 12).
  double get paddingReduction => -step * 4.0;

  /// Shrinks [padding] by [paddingReduction], never below zero.
  double reduce(double padding) =>
      (padding - paddingReduction).clamp(0.0, double.infinity);

  /// Flutter `VisualDensity` with the same step (Flutter steps are 4dp too).
  VisualDensity get visualDensity =>
      VisualDensity(horizontal: step.toDouble(), vertical: step.toDouble());
}
