import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:tashil_web/features/playground/playground_app.dart';

import '../support/real_fonts.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  setUpAll(loadRealCairoFont);

  group('Playground (dev-only)', () {
    test('production code never imports the playground', () {
      final offenders = <String>[
        for (final f
            in Directory('lib').listSync(recursive: true).whereType<File>())
          if (f.path.endsWith('.dart') &&
              !f.path
                  .replaceAll('\\', '/')
                  .startsWith('lib/features/playground/') &&
              !f.path.endsWith('main_playground.dart') &&
              f.readAsStringSync().contains('playground'))
            f.path,
      ];
      expect(offenders, isEmpty, reason: offenders.join('\n'));
    });

    test('enabled in debug builds', () {
      expect(PlaygroundApp.isEnabled, isTrue);
    });

    for (final size in const [Size(1280, 900), Size(360, 740)]) {
      testWidgets(
          'every tab renders at ${size.width.toInt()}dp without overflow',
          (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(const PlaygroundApp());
        await tester.pumpAndSettle();

        final tabs = tester.widgetList<Tab>(find.byType(Tab)).length;
        expect(tabs, 7);
        for (var i = 0; i < tabs; i++) {
          await tester.tap(find.byType(Tab).at(i));
          // Not pumpAndSettle: the loading-state sample spins forever.
          await tester.pump(const Duration(milliseconds: 600));
          await tester.pump(const Duration(milliseconds: 600));
          expect(tester.takeException(), isNull, reason: 'tab $i');
        }
      });
    }

    testWidgets(
        'theme controls rebuild with dark, high contrast and Arabic line height',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const PlaygroundApp());
      await tester.pumpAndSettle();

      ThemeData theme() =>
          Theme.of(tester.element(find.byType(Scaffold).first));
      final lightSurface = theme().colorScheme.surface;
      final lineHeight = theme().textTheme.bodyMedium!.height;

      await tester.tap(find.text('غامق'));
      await tester.pumpAndSettle();
      expect(theme().brightness, Brightness.dark);
      expect(theme().colorScheme.surface, isNot(lightSurface));

      await tester.tap(find.text('تباين high'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('ارتفاع سطر عربي +7%'));
      await tester.pumpAndSettle();
      expect(theme().textTheme.bodyMedium!.height, greaterThan(lineHeight!));
    });

    testWidgets('motion tab springs animate and settle', (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const PlaygroundApp());
      await tester.pumpAndSettle();
      await tester.tap(find.text('الحركة'));
      await tester.pumpAndSettle();

      await tester.tap(find.textContaining('fastSpatial').first);
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.hasRunningAnimations, isTrue);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });
}
