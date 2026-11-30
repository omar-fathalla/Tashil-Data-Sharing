import 'package:flutter/material.dart';

import 'tokens.dart';

/// Status tones used in the UI. `error` comes from the [ColorScheme]; the other
/// three come from [TashilSemanticColors].
enum TashilTone { success, warning, info, error }

/// One status colour with its on-colour and container pair.
@immutable
class TashilToneRoles {
  const TashilToneRoles({
    required this.color,
    required this.onColor,
    required this.container,
    required this.onContainer,
  });

  final Color color;
  final Color onColor;
  final Color container;
  final Color onContainer;

  static TashilToneRoles lerp(TashilToneRoles a, TashilToneRoles b, double t) =>
      TashilToneRoles(
        color: Color.lerp(a.color, b.color, t)!,
        onColor: Color.lerp(a.onColor, b.onColor, t)!,
        container: Color.lerp(a.container, b.container, t)!,
        onContainer: Color.lerp(a.onContainer, b.onContainer, t)!,
      );

  @override
  bool operator ==(Object other) =>
      other is TashilToneRoles &&
      other.color == color &&
      other.onColor == onColor &&
      other.container == container &&
      other.onContainer == onContainer;

  @override
  int get hashCode => Object.hash(color, onColor, container, onContainer);
}

/// Success / warning / info as full role sets (guide 4.1).
///
/// M3 only ships `error`. These three are fixed hues (they do not follow the
/// tenant seed, like `error`), and each gets `color`, `onColor`, `container`
/// and `onContainer` per brightness and [TashilContrast] level, generated from
/// the fixed source colour with the same HCT machinery as the main scheme.
///
/// Read with [TashilSemanticColors.of]. This sits beside the legacy
/// `M3StatusColors` extension (whose hues follow a different seed set); pages
/// move to this one as they migrate.
@immutable
class TashilSemanticColors extends ThemeExtension<TashilSemanticColors> {
  const TashilSemanticColors({
    required this.success,
    required this.warning,
    required this.info,
  });

  /// Source colours from the guide.
  static const Color successSeed = Color(0xFF2E7D32);
  static const Color warningSeed = Color(0xFFB26A00);
  static const Color infoSeed = Color(0xFF0277BD);

  final TashilToneRoles success;
  final TashilToneRoles warning;
  final TashilToneRoles info;

  factory TashilSemanticColors.generate({
    required Brightness brightness,
    TashilContrast contrast = TashilContrast.standard,
  }) {
    // `fidelity` keeps the source colour vivid for `color`/`onColor`;
    // `tonalSpot` gives the soft, light tint M3 uses for containers.
    TashilToneRoles roles(Color seed) {
      ColorScheme scheme(DynamicSchemeVariant variant) => ColorScheme.fromSeed(
            seedColor: seed,
            brightness: brightness,
            contrastLevel: contrast.level,
            dynamicSchemeVariant: variant,
          );
      final vivid = scheme(DynamicSchemeVariant.fidelity);
      final soft = scheme(DynamicSchemeVariant.tonalSpot);
      return TashilToneRoles(
        color: vivid.primary,
        onColor: vivid.onPrimary,
        container: soft.primaryContainer,
        onContainer: soft.onPrimaryContainer,
      );
    }

    return TashilSemanticColors(
      success: roles(successSeed),
      warning: roles(warningSeed),
      info: roles(infoSeed),
    );
  }

  /// Convenience for the extension registered on the theme, falling back to a
  /// generated set when the theme was built without it.
  static TashilSemanticColors of(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<TashilSemanticColors>() ??
        TashilSemanticColors.generate(
          brightness: theme.brightness,
          contrast: TashilContrast.of(context),
        );
  }

  /// Roles for [tone]. [TashilTone.error] resolves against [scheme].
  TashilToneRoles rolesFor(TashilTone tone, ColorScheme scheme) =>
      switch (tone) {
        TashilTone.success => success,
        TashilTone.warning => warning,
        TashilTone.info => info,
        TashilTone.error => TashilToneRoles(
            color: scheme.error,
            onColor: scheme.onError,
            container: scheme.errorContainer,
            onContainer: scheme.onErrorContainer,
          ),
      };

  @override
  bool operator ==(Object other) =>
      other is TashilSemanticColors &&
      other.success == success &&
      other.warning == warning &&
      other.info == info;

  @override
  int get hashCode => Object.hash(success, warning, info);

  @override
  TashilSemanticColors copyWith({
    TashilToneRoles? success,
    TashilToneRoles? warning,
    TashilToneRoles? info,
  }) =>
      TashilSemanticColors(
        success: success ?? this.success,
        warning: warning ?? this.warning,
        info: info ?? this.info,
      );

  @override
  TashilSemanticColors lerp(
    covariant ThemeExtension<TashilSemanticColors>? other,
    double t,
  ) {
    if (other is! TashilSemanticColors) return this;
    return TashilSemanticColors(
      success: TashilToneRoles.lerp(success, other.success, t),
      warning: TashilToneRoles.lerp(warning, other.warning, t),
      info: TashilToneRoles.lerp(info, other.info, t),
    );
  }
}
