// Owner rule: the four Upload KPI cards share one design (TashilKpiCard):
// equal height, width, icon size and value typography. Made-up fixtures. Real Cairo font, 1280dp.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:tashil_web/core/data/app_cache.dart';
import 'package:tashil_web/core/design/components/tashil_kpi_card.dart';
import 'package:tashil_web/core/theme/app_theme.dart';
import 'package:tashil_web/features/data_ingestion/presentation/screens/upload_portal_screen.dart';

import 'support/real_fonts.dart';
import 'upload_page_m3_test.dart' show UploadFixtureApi;

class _Metrics {
  _Metrics({
    required this.height,
    required this.width,
    required this.iconSize,
    required this.valueSize,
    required this.valueWeight,
    required this.valueFamily,
  });

  final double height;
  final double width;
  final double? iconSize;
  final double? valueSize;
  final FontWeight? valueWeight;
  final String? valueFamily;
}

Future<void> _fonts() async {
  await loadRealCairoFont();
  final bytes = File('test/fonts/Cairo-Variable.ttf').readAsBytesSync();
  final data = ByteData.view(Uint8List.fromList(bytes).buffer);
  await (FontLoader('Cairo-Regular')..addFont(Future.value(data))).load();
}

Future<void> _pump(WidgetTester tester, Widget page) async {
  tester.view.physicalSize = const Size(1280, 3000);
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
      child: Scaffold(body: page),
    ),
  ));
  await tester.pumpAndSettle();
}

_Metrics _read(WidgetTester tester, Key key, Key valueKey) {
  final card = find.byKey(key);
  expect(card, findsOneWidget, reason: '$key missing');
  final icon = tester.widget<Icon>(
      find.descendant(of: card, matching: find.byType(Icon)).first);
  final value = tester.widget<Text>(find.byKey(valueKey));
  final style = DefaultTextStyle.of(tester.element(find.byKey(valueKey)))
      .style
      .merge(value.style);
  return _Metrics(
    height: tester.getRect(card).height,
    width: tester.getRect(card).width,
    iconSize: icon.size,
    valueSize: style.fontSize,
    valueWeight: style.fontWeight,
    valueFamily: style.fontFamily,
  );
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  setUpAll(_fonts);
  setUp(AppCache.clear);

  testWidgets('Upload KPI cards are shared TashilKpiCards with equal metrics',
      (tester) async {
    await _pump(tester, UploadPortalScreen(apiClient: UploadFixtureApi()));
    expect(find.byType(TashilKpiCard), findsNWidgets(4));
    final names = ['Files', 'Chains', 'Records', 'Revenue'];
    final metrics = [
      for (final n in names)
        _read(tester, ValueKey('kpi_card_$n'), ValueKey('kpi_value_$n')),
    ];
    for (final m in metrics.skip(1)) {
      expect(m.iconSize, metrics.first.iconSize);
      expect(m.valueSize, metrics.first.valueSize);
      expect(m.valueWeight, metrics.first.valueWeight);
      expect(m.valueFamily, metrics.first.valueFamily);
      expect(m.width, closeTo(metrics.first.width, 1.0));
      expect(m.height, closeTo(metrics.first.height, 2.0),
          reason: 'KPI tiles share a height');
    }
  });
}
