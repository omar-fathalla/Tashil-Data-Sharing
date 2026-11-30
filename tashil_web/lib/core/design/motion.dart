import 'package:flutter/physics.dart';
import 'package:flutter/widgets.dart';

import '../theme/m3_motion.dart';

/// Spring tokens of M3 Expressive motion (guide 4.7, part 1).
///
/// Spatial springs move things (position, size, shape) and may overshoot a
/// little. Effects springs change colour or opacity and never overshoot.
@immutable
class TashilSpring {
  const TashilSpring({
    required this.dampingRatio,
    required this.stiffness,
    required this.duration,
  });

  /// Damping ratio (1.0 = critically damped, below 1.0 overshoots).
  final double dampingRatio;
  final double stiffness;

  /// Time to settle, for places that need a fixed `Duration`
  /// (`AnimationController`, implicit animations).
  final Duration duration;

  /// True for spatial springs: the value may pass the target and come back.
  bool get overshoots => dampingRatio < 1.0;

  /// Physics description with unit mass.
  SpringDescription get description => SpringDescription.withDampingRatio(
        mass: 1.0,
        stiffness: stiffness,
        ratio: dampingRatio,
      );

  /// Simulation for `AnimationController.animateWith` or a manual ticker.
  SpringSimulation simulate({
    double from = 0.0,
    double to = 1.0,
    double velocity = 0.0,
  }) =>
      SpringSimulation(description, from, to, velocity);

  /// Small parts: press, shape morph, toggle.
  static const TashilSpring fastSpatial = TashilSpring(
    dampingRatio: 0.6,
    stiffness: 800,
    duration: Duration(milliseconds: 350),
  );

  /// Most motion: lists, cards, sheets.
  static const TashilSpring defaultSpatial = TashilSpring(
    dampingRatio: 0.8,
    stiffness: 380,
    duration: Duration(milliseconds: 500),
  );

  /// Full-screen motion.
  static const TashilSpring slowSpatial = TashilSpring(
    dampingRatio: 0.8,
    stiffness: 200,
    duration: Duration(milliseconds: 650),
  );

  static const TashilSpring fastEffects = TashilSpring(
    dampingRatio: 1.0,
    stiffness: 3800,
    duration: Duration(milliseconds: 150),
  );

  static const TashilSpring defaultEffects = TashilSpring(
    dampingRatio: 1.0,
    stiffness: 1600,
    duration: Duration(milliseconds: 200),
  );

  static const TashilSpring slowEffects = TashilSpring(
    dampingRatio: 1.0,
    stiffness: 800,
    duration: Duration(milliseconds: 300),
  );

  /// Calmer spatial set for dense data screens (reports, tables).
  static const TashilSpring standardFastSpatial = TashilSpring(
    dampingRatio: 0.9,
    stiffness: 1400,
    duration: Duration(milliseconds: 350),
  );

  static const TashilSpring standardDefaultSpatial = TashilSpring(
    dampingRatio: 0.9,
    stiffness: 700,
    duration: Duration(milliseconds: 500),
  );

  static const TashilSpring standardSlowSpatial = TashilSpring(
    dampingRatio: 0.9,
    stiffness: 300,
    duration: Duration(milliseconds: 750),
  );

  static const List<TashilSpring> all = <TashilSpring>[
    fastSpatial,
    defaultSpatial,
    slowSpatial,
    fastEffects,
    defaultEffects,
    slowEffects,
    standardFastSpatial,
    standardDefaultSpatial,
    standardSlowSpatial,
  ];
}

/// A transition token: easing curve plus its duration (guide 4.7, part 2).
///
/// Curves are the same objects as `M3Motion`'s, so existing animations and
/// these tokens cannot drift apart.
@immutable
class TashilEasing {
  const TashilEasing({required this.curve, required this.duration});

  final Curve curve;
  final Duration duration;

  /// Starts and ends on screen.
  static const TashilEasing emphasized = TashilEasing(
    curve: M3Motion.emphasized,
    duration: Duration(milliseconds: 500),
  );

  /// Entering the screen.
  static const TashilEasing emphasizedDecelerate = TashilEasing(
    curve: M3Motion.emphasizedDecelerate,
    duration: Duration(milliseconds: 400),
  );

  /// Leaving the screen.
  static const TashilEasing emphasizedAccelerate = TashilEasing(
    curve: M3Motion.emphasizedAccelerate,
    duration: Duration(milliseconds: 200),
  );

  /// Small transitions.
  static const TashilEasing standard = TashilEasing(
    curve: M3Motion.standard,
    duration: Duration(milliseconds: 300),
  );

  static const TashilEasing standardDecelerate = TashilEasing(
    curve: M3Motion.standardDecelerate,
    duration: Duration(milliseconds: 250),
  );

  static const TashilEasing standardAccelerate = TashilEasing(
    curve: M3Motion.standardAccelerate,
    duration: Duration(milliseconds: 200),
  );

  static const List<TashilEasing> all = <TashilEasing>[
    emphasized,
    emphasizedDecelerate,
    emphasizedAccelerate,
    standard,
    standardDecelerate,
    standardAccelerate,
  ];
}

/// Motion helpers.
abstract final class TashilMotion {
  /// True when the system asks to reduce motion ("remove animations").
  static bool reduced(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context);

  /// Every duration goes through here so the system setting is honoured: the
  /// result is [Duration.zero] when motion is reduced.
  static Duration scaled(BuildContext context, Duration duration) =>
      reduced(context) ? Duration.zero : duration;
}
