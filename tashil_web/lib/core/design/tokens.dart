import 'package:flutter/widgets.dart';

/// Tashil Design System tokens (see docs/design-system/tashil-design-system-guide.md).
///
/// These live next to, not on top of, the legacy `M3Spacing` / `M3Shape`
/// tokens: the legacy spacing names carry different values (`M3Spacing.xs` is
/// 8dp, `TashilSpacing.xs` is 4dp), so pages migrate with an explicit mapping
/// instead of a silent rename. See [TashilSpacing.fromLegacy].

/// 4dp spacing grid (guide 4.4).
///
/// Padding sits inside an element, gaps between elements, margins outside.
/// Use `EdgeInsetsDirectional` so start/end flip in RTL.
abstract final class TashilSpacing {
  /// Icon-to-text, dense items.
  static const double xs = 4.0;

  /// Between chips, between targets.
  static const double sm = 8.0;

  /// Inner gaps.
  static const double md = 12.0;

  /// Base padding, page margin on compact windows.
  static const double lg = 16.0;

  /// Between sections, page margin from 600dp.
  static const double xl = 24.0;

  /// Large separators.
  static const double xxl = 32.0;

  /// Horizontal page margin on dense (handheld) layouts.
  static const double page = 16.0;

  /// Every grid value, ascending. Used by tests and the Playground.
  static const List<double> scale = <double>[xs, sm, md, lg, xl, xxl];

  /// Value-preserving rename map for the page migrations: legacy `M3Spacing`
  /// member to the [TashilSpacing] member with the same dp value. The legacy
  /// `s2`, `xl` (40), `xxl` (48) and `xxxl` (64) have no counterpart and are
  /// decided case by case.
  static const Map<String, String> legacyRename = <String, String>{
    'M3Spacing.xxs': 'TashilSpacing.xs',
    'M3Spacing.xs': 'TashilSpacing.sm',
    'M3Spacing.s12': 'TashilSpacing.md',
    'M3Spacing.sm': 'TashilSpacing.lg',
    'M3Spacing.md': 'TashilSpacing.xl',
    'M3Spacing.lg': 'TashilSpacing.xxl',
  };

  static EdgeInsetsDirectional get allXs => const EdgeInsetsDirectional.all(xs);
  static EdgeInsetsDirectional get allSm => const EdgeInsetsDirectional.all(sm);
  static EdgeInsetsDirectional get allMd => const EdgeInsetsDirectional.all(md);
  static EdgeInsetsDirectional get allLg => const EdgeInsetsDirectional.all(lg);
  static EdgeInsetsDirectional get allXl => const EdgeInsetsDirectional.all(xl);

  /// Horizontal page margin for a given window width (guide 4.8): 16dp below
  /// 600dp, 24dp from 600dp.
  static double pageMarginForWidth(double width) => width < 600.0 ? lg : xl;
}

/// Divider insets (guide 4.4).
abstract final class TashilDividerInset {
  /// Full inset on both sides.
  static const double both = 16.0;

  /// After a 24dp icon.
  static const double afterIcon = 56.0;

  /// After a 56dp thumbnail.
  static const double afterThumbnail = 88.0;
}

/// M3 corner scale (guide 4.5).
abstract final class TashilRadius {
  static const double none = 0.0;
  static const double extraSmall = 4.0;
  static const double small = 8.0;
  static const double medium = 12.0;
  static const double large = 16.0;
  static const double extraLarge = 28.0;
  static const double full = 999.0;

  static const List<double> scale = <double>[
    none,
    extraSmall,
    small,
    medium,
    large,
    extraLarge,
    full,
  ];

  static const BorderRadius noneBorder = BorderRadius.zero;
  static const BorderRadius extraSmallBorder =
      BorderRadius.all(Radius.circular(extraSmall));
  static const BorderRadius smallBorder =
      BorderRadius.all(Radius.circular(small));
  static const BorderRadius mediumBorder =
      BorderRadius.all(Radius.circular(medium));
  static const BorderRadius largeBorder =
      BorderRadius.all(Radius.circular(large));
  static const BorderRadius extraLargeBorder =
      BorderRadius.all(Radius.circular(extraLarge));
  static const BorderRadius fullBorder =
      BorderRadius.all(Radius.circular(full));

  static const RoundedRectangleBorder extraSmallShape =
      RoundedRectangleBorder(borderRadius: extraSmallBorder);
  static const RoundedRectangleBorder smallShape =
      RoundedRectangleBorder(borderRadius: smallBorder);
  static const RoundedRectangleBorder mediumShape =
      RoundedRectangleBorder(borderRadius: mediumBorder);
  static const RoundedRectangleBorder largeShape =
      RoundedRectangleBorder(borderRadius: largeBorder);
  static const RoundedRectangleBorder extraLargeShape =
      RoundedRectangleBorder(borderRadius: extraLargeBorder);
  static const StadiumBorder fullShape = StadiumBorder();
}

/// Touch and component sizes (guide 4.6), trimmed for a web dashboard.
///
/// The POS-only sizes (`posButtonHeight`, `keypadKey`, `receiptDots`) do not
/// apply to a data dashboard and are intentionally not ported.
abstract final class TashilSizes {
  /// Minimum M3 touch target.
  static const double minTouch = 48.0;

  /// Minimum target with a mouse pointer.
  static const double minPointer = 44.0;

  /// Gap between adjacent targets.
  static const double targetGap = 8.0;

  /// Item thumbnail in lists (product image).
  static const double thumbnail = 56.0;

  /// Standard icon size and the dense variant.
  static const double icon = 24.0;
  static const double iconDense = 18.0;

  /// Collapsed navigation rail width (guide 4.8).
  static const double navRailCollapsed = 96.0;

  /// Extended navigation rail width (guide 4.8: 240dp and up).
  static const double navRailExtended = 240.0;

  /// Fixed supporting pane width on expanded / large windows (guide 4.8).
  static const double paneFixedExpanded = 360.0;
  static const double paneFixedLarge = 412.0;

  /// Gap between panes.
  static const double paneGap = 24.0;

  /// Target size for the current input: [minPointer] with a mouse,
  /// [minTouch] otherwise.
  static double targetFor({required bool pointerIsMouse}) =>
      pointerIsMouse ? minPointer : minTouch;
}

/// Contrast levels (guide 4.1), mapped onto `ColorScheme.fromSeed(contrastLevel:)`.
enum TashilContrast {
  /// Default. Keeps the visual hierarchy.
  standard(0.0),

  /// At least 3:1 everywhere.
  medium(0.5),

  /// About 7:1 for text. Used automatically when the OS asks for high contrast.
  high(1.0);

  const TashilContrast(this.level);

  /// Value passed to `ColorScheme.fromSeed(contrastLevel:)`.
  final double level;

  /// Picks the level from the ambient [MediaQuery]: [high] when the platform
  /// requests high contrast, otherwise [standard].
  static TashilContrast of(BuildContext context) =>
      fromHighContrast(MediaQuery.highContrastOf(context));

  static TashilContrast fromHighContrast(bool highContrast) =>
      highContrast ? TashilContrast.high : TashilContrast.standard;

  /// WCAG contrast ratio between two colours (1.0 to 21.0).
  static double ratio(Color a, Color b) {
    final la = a.computeLuminance();
    final lb = b.computeLuminance();
    final hi = la > lb ? la : lb;
    final lo = la > lb ? lb : la;
    return (hi + 0.05) / (lo + 0.05);
  }
}
