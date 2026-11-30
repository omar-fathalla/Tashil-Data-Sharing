import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/core/design/motion.dart';
import 'package:tashil_web/core/theme/m3_motion.dart';

void main() {
  group('TashilSpring table', () {
    // name, damping, stiffness, ms
    final guide = <(TashilSpring, double, double, int)>[
      (TashilSpring.fastSpatial, 0.6, 800, 350),
      (TashilSpring.defaultSpatial, 0.8, 380, 500),
      (TashilSpring.slowSpatial, 0.8, 200, 650),
      (TashilSpring.fastEffects, 1.0, 3800, 150),
      (TashilSpring.defaultEffects, 1.0, 1600, 200),
      (TashilSpring.slowEffects, 1.0, 800, 300),
      (TashilSpring.standardFastSpatial, 0.9, 1400, 350),
      (TashilSpring.standardDefaultSpatial, 0.9, 700, 500),
      (TashilSpring.standardSlowSpatial, 0.9, 300, 750),
    ];

    test('values match the guide', () {
      for (final g in guide) {
        expect(g.$1.dampingRatio, g.$2);
        expect(g.$1.stiffness, g.$3);
        expect(g.$1.duration, Duration(milliseconds: g.$4));
      }
      expect(TashilSpring.all.length, guide.length);
    });

    test('effects springs never overshoot, spatial ones do', () {
      expect(TashilSpring.fastEffects.overshoots, isFalse);
      expect(TashilSpring.defaultEffects.overshoots, isFalse);
      expect(TashilSpring.slowEffects.overshoots, isFalse);
      expect(TashilSpring.fastSpatial.overshoots, isTrue);
      expect(TashilSpring.defaultSpatial.overshoots, isTrue);
      expect(TashilSpring.standardDefaultSpatial.overshoots, isTrue);
    });

    test('every spring settles on the target', () {
      for (final s in TashilSpring.all) {
        final sim = s.simulate(from: 0, to: 1);
        expect(sim.x(10), closeTo(1, 0.001));
        expect(sim.isDone(10), isTrue);
      }
    });

    test('spatial springs pass the target, effects springs stay below it', () {
      double peak(TashilSpring s) {
        final sim = s.simulate(from: 0, to: 1);
        var max = 0.0;
        for (var t = 0.0; t < 2.0; t += 0.005) {
          final x = sim.x(t);
          if (x > max) max = x;
        }
        return max;
      }

      expect(peak(TashilSpring.fastSpatial), greaterThan(1.0));
      expect(peak(TashilSpring.defaultSpatial), greaterThan(1.0));
      expect(peak(TashilSpring.defaultEffects), lessThanOrEqualTo(1.0 + 1e-9));
      expect(peak(TashilSpring.fastEffects), lessThanOrEqualTo(1.0 + 1e-9));
    });

    test('description uses unit mass and the given ratio', () {
      final d = TashilSpring.defaultSpatial.description;
      expect(d.mass, 1);
      expect(d.stiffness, 380);
      expect(d.damping, closeTo(2 * 0.8 * math.sqrt(380), 1e-9));
      expect(TashilSpring.defaultSpatial.simulate(), isA<SpringSimulation>());
    });
  });

  group('TashilEasing table', () {
    test('durations match the guide', () {
      expect(
          TashilEasing.emphasized.duration, const Duration(milliseconds: 500));
      expect(TashilEasing.emphasizedDecelerate.duration,
          const Duration(milliseconds: 400));
      expect(TashilEasing.emphasizedAccelerate.duration,
          const Duration(milliseconds: 200));
      expect(TashilEasing.standard.duration, const Duration(milliseconds: 300));
      expect(TashilEasing.standardDecelerate.duration,
          const Duration(milliseconds: 250));
      expect(TashilEasing.standardAccelerate.duration,
          const Duration(milliseconds: 200));
      expect(TashilEasing.all.length, 6);
    });

    test('curves are the same objects as the legacy M3Motion curves', () {
      expect(identical(TashilEasing.emphasized.curve, M3Motion.emphasized),
          isTrue);
      expect(TashilEasing.emphasizedDecelerate.curve,
          M3Motion.emphasizedDecelerate);
      expect(TashilEasing.emphasizedAccelerate.curve,
          M3Motion.emphasizedAccelerate);
      expect(TashilEasing.standard.curve, M3Motion.standard);
      expect(
          TashilEasing.standardDecelerate.curve, M3Motion.standardDecelerate);
      expect(
          TashilEasing.standardAccelerate.curve, M3Motion.standardAccelerate);
    });

    test('every curve runs from 0 to 1', () {
      for (final e in TashilEasing.all) {
        expect(e.curve.transform(0), closeTo(0, 1e-9));
        expect(e.curve.transform(1), closeTo(1, 1e-9));
      }
    });
  });

  group('TashilMotion.scaled', () {
    Future<Duration> scaledWith(
        WidgetTester tester, bool disableAnimations) async {
      late Duration result;
      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(disableAnimations: disableAnimations),
          child: Builder(builder: (context) {
            result =
                TashilMotion.scaled(context, const Duration(milliseconds: 300));
            return const SizedBox();
          }),
        ),
      );
      return result;
    }

    testWidgets('returns the duration when motion is allowed', (tester) async {
      expect(
          await scaledWith(tester, false), const Duration(milliseconds: 300));
    });

    testWidgets('returns zero when the system reduces motion', (tester) async {
      expect(await scaledWith(tester, true), Duration.zero);
    });
  });
}
