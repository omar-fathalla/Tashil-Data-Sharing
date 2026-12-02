import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:tashil_web/core/theme/app_theme.dart';

import 'support/real_fonts.dart';

Future<void> pumpOos(
  WidgetTester tester,
  Widget page, {
  double width = 1280,
  double height = 3600,
}) async {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.light(),
    locale: const Locale('ar'),
    supportedLocales: const [Locale('ar'), Locale('en')],
    localizationsDelegates: const [
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    home: Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        body: RepaintBoundary(
          key: const ValueKey('oos_shot_root'),
          child: page,
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

Future<void> saveOosShot(WidgetTester tester, String path) async {
  final finder = find.byKey(const ValueKey('oos_shot_root'));
  expect(finder, findsOneWidget);
  await tester.runAsync(() async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(finder);
    final image = await boundary.toImage(pixelRatio: 1.0);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final file = File(path);
    file.parent.createSync(recursive: true);
    file.writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

Future<void> loadOosFonts() async {
  await loadRealCairoFont();
  final bytes = File('test/fonts/Cairo-Variable.ttf').readAsBytesSync();
  final data = ByteData.view(Uint8List.fromList(bytes).buffer);
  const families = [
    'Cairo-Regular',
    'Cairo-Medium',
    'Cairo-SemiBold',
    'Cairo-Bold',
    'Cairo-ExtraBold',
    'Cairo-Black',
    'Cairo-Light',
    'Cairo-ExtraLight',
  ];
  for (final family in families) {
    await (FontLoader(family)..addFont(Future.value(data))).load();
  }
}

void ignoreGoogleFontLoadErrors() {
  final previous = reportTestException;
  reportTestException = (details, testDescription) {
    final s = '${details.exception}\n${details.exceptionAsString()}';
    if (s.contains('google_fonts') ||
        s.contains('Failed to load font') ||
        s.contains('allowRuntimeFetching') ||
        s.contains('Cairo-Regular') ||
        s.contains('Cairo-')) {
      return;
    }
    previous(details, testDescription);
  };
}

void disableGoogleFontsFetch() {
  GoogleFonts.config.allowRuntimeFetching = false;
}
