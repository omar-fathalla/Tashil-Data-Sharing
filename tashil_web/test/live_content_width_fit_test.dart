// v141 live-test follow-up: tests must use the real content width
// (1280 viewport minus the 250dp sidebar = 1030) with real Cairo and
// the longest live-like labels. The previous 1280-only harness missed
// category clipping and the clipped RRP header.
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/core/theme/app_theme.dart';
import 'package:tashil_web/features/pricing_compliance/presentation/screens/pricing_compliance_screen.dart';

import 'pricing_m3_support.dart';
import 'support/live_viewport.dart';
import 'support/text_visibility.dart';

const kLiveCarpetCategory = 'منظفات سجاد ومفروشات';
const kLiveRrpHeader = 'السعر الموصى به (RRP)';

Future<void> _pumpAtLiveContent(
  WidgetTester tester,
  Widget page, {
  double height = 3600,
}) async {
  tester.view.physicalSize = Size(kLiveContentWidth, height);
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

Future<void> _pumpAtLiveViewportWithSidebar(
  WidgetTester tester,
  Widget page, {
  double height = 3600,
}) async {
  tester.view.physicalSize = Size(kLiveViewportWidth, height);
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
      child: Row(
        children: [
          const SizedBox(
            width: kLiveSidebarWidth,
            child: ColoredBox(color: Color(0xFFECEEE6)),
          ),
          Expanded(child: Scaffold(body: page)),
        ],
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

bool _inContent(WidgetTester tester, Finder f, {required double contentWidth}) {
  expect(f, findsWidgets);
  final box = tester.getRect(f.first);
  return box.left < contentWidth - 1 &&
      box.right > 1 &&
      box.top < 8000 &&
      box.bottom > 0;
}

/// Delegates to [labelFullyVisible]: glyphs must sit inside the column cell,
/// not merely inside the table (the v151 RRP false pass).
bool _labelFullyVisible(WidgetTester tester, Finder scope, String expected) {
  return labelFullyVisible(tester, expected, scope: scope);
}

double _hScrollExtent(WidgetTester tester, Finder scope) {
  final scrollable =
      find.descendant(of: scope, matching: find.byType(Scrollable));
  if (scrollable.evaluate().isEmpty) return 0;
  for (final el in scrollable.evaluate()) {
    final s = el.widget as Scrollable;
    if (s.axisDirection == AxisDirection.right ||
        s.axisDirection == AxisDirection.left) {
      final state = tester.state<ScrollableState>(find.byWidget(s));
      if (state.position.hasContentDimensions) {
        return state.position.maxScrollExtent;
      }
    }
  }
  return 0;
}

void main() {
  ignoreGoogleFontLoadErrors();
  setUpAll(() async {
    await loadPricingFonts();
  });

  testWidgets(
      'Pricing long categories and RRP header fit at live 1030 content width',
      (tester) async {
    await _pumpAtLiveContent(
      tester,
      PricingComplianceScreen(apiClient: PricingShotApiClient()),
      height: 3600,
    );
    await tester.tap(find.text('عروض نشطة'));
    await tester.pumpAndSettle();

    for (final name in [
      kLiveCarpetCategory,
      'مسحوق غسالات اطباق',
      kLongCategory,
    ]) {
      final chip = find.widgetWithText(FilterChip, name);
      expect(chip, findsOneWidget, reason: name);
      expect(_inContent(tester, chip, contentWidth: kLiveContentWidth), isTrue,
          reason: name);
      expect(_labelFullyVisible(tester, chip, name), isTrue,
          reason: 'category "$name" must wrap inside the chip, not clip');
    }

    final rrp = find.text(kLiveRrpHeader);
    expect(rrp, findsOneWidget);
    expect(_inContent(tester, rrp, contentWidth: kLiveContentWidth), isTrue);
    final rrpText = tester.widget<Text>(rrp);
    expect(rrpText.maxLines, greaterThanOrEqualTo(2));
    expect(rrpText.overflow, isNot(TextOverflow.ellipsis));
    expect(rrpText.overflow, isNot(TextOverflow.fade));
    final table = find.byKey(const ValueKey('pricing_compliance_table'));
    expect(table, findsOneWidget);
    expect(_labelFullyVisible(tester, table, kLiveRrpHeader), isTrue,
        reason:
            'RRP header must wrap inside its column cell, not just the table');
    expect(rrpText.softWrap, isTrue,
        reason: 'DataTable headings default to softWrap: false; must override');
    expect(
        _hScrollExtent(
            tester, find.byKey(const ValueKey('pricing_table_scroll'))),
        lessThanOrEqualTo(2.0));
  });

  testWidgets(
      'Pricing long categories still wrap when the 250dp sidebar is present at 1280',
      (tester) async {
    await _pumpAtLiveViewportWithSidebar(
      tester,
      PricingComplianceScreen(apiClient: PricingShotApiClient()),
    );
    await tester.tap(find.text('عروض نشطة'));
    await tester.pumpAndSettle();
    final chip = find.widgetWithText(FilterChip, kLiveCarpetCategory);
    expect(chip, findsOneWidget);
    expect(_inContent(tester, chip, contentWidth: kLiveContentWidth), isTrue);
    expect(_labelFullyVisible(tester, chip, kLiveCarpetCategory), isTrue);
    expect(
        _labelFullyVisible(
            tester,
            find.byKey(const ValueKey('pricing_compliance_table')),
            kLiveRrpHeader),
        isTrue);
  });
}
