import 'package:flutter/material.dart';

/// The 15 M3 text roles, in `TextTheme` order.
enum TashilTextRole {
  displayLarge,
  displayMedium,
  displaySmall,
  headlineLarge,
  headlineMedium,
  headlineSmall,
  titleLarge,
  titleMedium,
  titleSmall,
  bodyLarge,
  bodyMedium,
  bodySmall,
  labelLarge,
  labelMedium,
  labelSmall,
}

/// One row of the guide's type scale (guide 4.3).
@immutable
class TashilTypeSpec {
  const TashilTypeSpec({
    required this.size,
    required this.latinLineHeight,
    required this.arabicLineHeight,
    required this.weight,
    required this.emphasizedWeight,
    this.letterSpacing,
  });

  /// Font size in sp.
  final double size;

  /// Line height in dp for Latin text (the M3 baseline).
  final double latinLineHeight;

  /// Line height in dp for Arabic: about 7% taller than Latin, because M3
  /// puts Arabic in the "medium" script category.
  final double arabicLineHeight;

  /// Regular weight.
  final FontWeight weight;

  /// Weight for selected, unread, primary-action and badge text.
  final FontWeight emphasizedWeight;

  final double? letterSpacing;

  double lineHeight({required bool arabic}) =>
      arabic ? arabicLineHeight : latinLineHeight;

  /// `TextStyle.height` is a multiplier of [TextStyle.fontSize].
  double heightMultiplier({required bool arabic}) =>
      lineHeight(arabic: arabic) / size;
}

/// Tashil typography (guide 4.3): Cairo, the 15-style M3 scale, emphasized
/// weights, Arabic line height.
///
/// Rules baked in here:
/// * no weight above [maxWeight] (w700). The app historically used w800/w900
///   in pages; theme defaults never do.
/// * Cairo digits are Western and tabular; [tabular] pins that on a style when
///   a column of figures must not jitter.
abstract final class TashilType {
  /// Display and headline family. Both are Cairo today; change the token to
  /// try another face, not the screens.
  static const String brandFont = 'Cairo';

  /// Family for every other style.
  static const String plainFont = 'Cairo';

  /// Heaviest weight allowed anywhere in the theme.
  static const FontWeight maxWeight = FontWeight.w700;

  /// Arabic line height over Latin (guide 4.3), documented for tests and the
  /// Playground. The per-role Arabic heights below are the rounded results.
  static const double arabicLineHeightFactor = 1.07;

  static const Map<TashilTextRole, TashilTypeSpec> scale =
      <TashilTextRole, TashilTypeSpec>{
    TashilTextRole.displayLarge: TashilTypeSpec(
      size: 57,
      latinLineHeight: 64,
      arabicLineHeight: 68,
      weight: FontWeight.w400,
      emphasizedWeight: FontWeight.w500,
    ),
    TashilTextRole.displayMedium: TashilTypeSpec(
      size: 45,
      latinLineHeight: 52,
      arabicLineHeight: 56,
      weight: FontWeight.w400,
      emphasizedWeight: FontWeight.w500,
    ),
    TashilTextRole.displaySmall: TashilTypeSpec(
      size: 36,
      latinLineHeight: 44,
      arabicLineHeight: 47,
      weight: FontWeight.w400,
      emphasizedWeight: FontWeight.w500,
    ),
    TashilTextRole.headlineLarge: TashilTypeSpec(
      size: 32,
      latinLineHeight: 40,
      arabicLineHeight: 43,
      weight: FontWeight.w400,
      emphasizedWeight: FontWeight.w500,
    ),
    TashilTextRole.headlineMedium: TashilTypeSpec(
      size: 28,
      latinLineHeight: 36,
      arabicLineHeight: 39,
      weight: FontWeight.w400,
      emphasizedWeight: FontWeight.w500,
    ),
    TashilTextRole.headlineSmall: TashilTypeSpec(
      size: 24,
      latinLineHeight: 32,
      arabicLineHeight: 34,
      weight: FontWeight.w400,
      emphasizedWeight: FontWeight.w500,
    ),
    TashilTextRole.titleLarge: TashilTypeSpec(
      size: 22,
      latinLineHeight: 28,
      arabicLineHeight: 30,
      weight: FontWeight.w400,
      emphasizedWeight: FontWeight.w500,
    ),
    TashilTextRole.titleMedium: TashilTypeSpec(
      size: 16,
      latinLineHeight: 24,
      arabicLineHeight: 26,
      weight: FontWeight.w500,
      emphasizedWeight: FontWeight.w700,
    ),
    TashilTextRole.titleSmall: TashilTypeSpec(
      size: 14,
      latinLineHeight: 20,
      arabicLineHeight: 21,
      weight: FontWeight.w500,
      emphasizedWeight: FontWeight.w700,
    ),
    TashilTextRole.bodyLarge: TashilTypeSpec(
      size: 16,
      latinLineHeight: 24,
      arabicLineHeight: 26,
      weight: FontWeight.w400,
      emphasizedWeight: FontWeight.w500,
    ),
    TashilTextRole.bodyMedium: TashilTypeSpec(
      size: 14,
      latinLineHeight: 20,
      arabicLineHeight: 21,
      weight: FontWeight.w400,
      emphasizedWeight: FontWeight.w500,
    ),
    TashilTextRole.bodySmall: TashilTypeSpec(
      size: 12,
      latinLineHeight: 16,
      arabicLineHeight: 17,
      weight: FontWeight.w400,
      emphasizedWeight: FontWeight.w500,
    ),
    TashilTextRole.labelLarge: TashilTypeSpec(
      size: 14,
      latinLineHeight: 20,
      arabicLineHeight: 21,
      weight: FontWeight.w500,
      emphasizedWeight: FontWeight.w700,
      letterSpacing: 0.1,
    ),
    TashilTextRole.labelMedium: TashilTypeSpec(
      size: 12,
      latinLineHeight: 16,
      arabicLineHeight: 17,
      weight: FontWeight.w500,
      emphasizedWeight: FontWeight.w700,
    ),
    TashilTextRole.labelSmall: TashilTypeSpec(
      size: 11,
      latinLineHeight: 16,
      arabicLineHeight: 17,
      weight: FontWeight.w500,
      emphasizedWeight: FontWeight.w700,
    ),
  };

  /// Applies the scale to [base] (the Cairo `TextTheme` built by the caller).
  ///
  /// Colours follow the app's existing theme so existing pages do not shift:
  /// primary text roles use `onSurface`, secondary roles (`titleSmall`,
  /// `bodyMedium`, `bodySmall`) use `onSurfaceVariant`, labels inherit.
  ///
  /// [arabicLineHeight] switches line heights to the Arabic column of the
  /// guide. It is off by default: turning it on makes every line about 7%
  /// taller, which is a visible change that the page migrations opt into.
  static TextTheme textTheme({
    required TextTheme base,
    required ColorScheme colorScheme,
    bool arabicLineHeight = false,
  }) {
    final onS = colorScheme.onSurface;
    final onSV = colorScheme.onSurfaceVariant;

    TextStyle? style(TextStyle? b, TashilTextRole role, Color? color) {
      final spec = scale[role]!;
      return b?.copyWith(
        fontSize: spec.size,
        fontWeight: spec.weight,
        color: color,
        letterSpacing: spec.letterSpacing,
        height: spec.heightMultiplier(arabic: arabicLineHeight),
      );
    }

    return base.copyWith(
      displayLarge: style(base.displayLarge, TashilTextRole.displayLarge, onS),
      displayMedium:
          style(base.displayMedium, TashilTextRole.displayMedium, onS),
      displaySmall: style(base.displaySmall, TashilTextRole.displaySmall, onS),
      headlineLarge:
          style(base.headlineLarge, TashilTextRole.headlineLarge, onS),
      headlineMedium:
          style(base.headlineMedium, TashilTextRole.headlineMedium, onS),
      headlineSmall:
          style(base.headlineSmall, TashilTextRole.headlineSmall, onS),
      titleLarge: style(base.titleLarge, TashilTextRole.titleLarge, onS),
      titleMedium: style(base.titleMedium, TashilTextRole.titleMedium, onS),
      titleSmall: style(base.titleSmall, TashilTextRole.titleSmall, onSV),
      bodyLarge: style(base.bodyLarge, TashilTextRole.bodyLarge, onS),
      bodyMedium: style(base.bodyMedium, TashilTextRole.bodyMedium, onSV),
      bodySmall: style(base.bodySmall, TashilTextRole.bodySmall, onSV),
      labelLarge: style(base.labelLarge, TashilTextRole.labelLarge, null),
      labelMedium: style(base.labelMedium, TashilTextRole.labelMedium, null),
      labelSmall: style(base.labelSmall, TashilTextRole.labelSmall, null),
    );
  }

  /// The `TextStyle` for [role] from [textTheme].
  static TextStyle? styleFor(TextTheme textTheme, TashilTextRole role) =>
      switch (role) {
        TashilTextRole.displayLarge => textTheme.displayLarge,
        TashilTextRole.displayMedium => textTheme.displayMedium,
        TashilTextRole.displaySmall => textTheme.displaySmall,
        TashilTextRole.headlineLarge => textTheme.headlineLarge,
        TashilTextRole.headlineMedium => textTheme.headlineMedium,
        TashilTextRole.headlineSmall => textTheme.headlineSmall,
        TashilTextRole.titleLarge => textTheme.titleLarge,
        TashilTextRole.titleMedium => textTheme.titleMedium,
        TashilTextRole.titleSmall => textTheme.titleSmall,
        TashilTextRole.bodyLarge => textTheme.bodyLarge,
        TashilTextRole.bodyMedium => textTheme.bodyMedium,
        TashilTextRole.bodySmall => textTheme.bodySmall,
        TashilTextRole.labelLarge => textTheme.labelLarge,
        TashilTextRole.labelMedium => textTheme.labelMedium,
        TashilTextRole.labelSmall => textTheme.labelSmall,
      };

  /// Emphasized variant of [role] (guide: selected, unread, primary actions,
  /// badges). Never heavier than [maxWeight].
  static TextStyle emphasized(TextTheme textTheme, TashilTextRole role) {
    final base = styleFor(textTheme, role) ?? const TextStyle();
    return base.copyWith(fontWeight: scale[role]!.emphasizedWeight);
  }

  /// Pins tabular (equal-width) figures so columns of numbers stay aligned.
  /// Cairo's default digits are already Western; this only makes the intent
  /// explicit on styles that fall back to another face.
  static TextStyle tabular(TextStyle style) {
    final features = <FontFeature>[
      ...?style.fontFeatures,
      const FontFeature.tabularFigures(),
    ];
    return style.copyWith(fontFeatures: features);
  }

  /// The theme default weights must not exceed [maxWeight].
  static bool isWithinMaxWeight(FontWeight? weight) =>
      weight == null || weight.value <= maxWeight.value;
}
