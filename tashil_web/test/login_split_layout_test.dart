// Login redesign (Figma 36:2474): split layout at 1280 and single column at
// 390, support dialog, empty-email error state, decorative card semantics,
// brand-panel colours and the Super Admin screen on the same shell.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:tashil_web/core/design/components/tashil_text_field.dart';
import 'package:tashil_web/core/network/api_client.dart';
import 'package:tashil_web/core/storage/session_storage.dart';
import 'package:tashil_web/core/testing/test_semantics.dart';
import 'package:tashil_web/core/theme/app_theme.dart';
import 'package:tashil_web/core/theme/m3_color_roles.dart';
import 'package:tashil_web/features/auth/presentation/screens/super_admin_login_screen.dart';
import 'package:tashil_web/features/auth/presentation/screens/tenant_login_screen.dart';
import 'package:tashil_web/features/auth/presentation/widgets/auth_form_parts.dart';
import 'package:tashil_web/features/auth/presentation/widgets/auth_split_layout.dart';
import 'package:tashil_web/features/auth/presentation/screens/forgot_password_screen.dart';
import 'package:tashil_web/main.dart';

Widget _tenantLogin({
  Color seed = TenantBrandSeeds.adecoSeed,
  bool useTenantBrand = false,
  VoidCallback? onNavigateToAdmin,
}) {
  return MaterialApp(
    theme: AppTheme.light(seedColor: seed),
    home: TenantLoginScreen(
      apiClient: ApiClient(tenantId: 'tenant-adeco'),
      tenantSlug: 'adeco',
      onLoginSuccess: (_) {},
      onNavigateToAdmin: onNavigateToAdmin,
      useTenantBrand: useTenantBrand,
    ),
  );
}

Future<void> _pump(WidgetTester tester, Widget app, Size size) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(app);
  await tester.pumpAndSettle();
}

LinearGradient _brandGradient(WidgetTester tester) {
  final decorated = find.descendant(
    of: find.byType(AuthBrandPanel),
    matching: find.byType(DecoratedBox),
  );
  for (final element in decorated.evaluate()) {
    final box = (element.widget as DecoratedBox).decoration;
    if (box is BoxDecoration && box.gradient is LinearGradient) {
      return box.gradient! as LinearGradient;
    }
  }
  throw StateError('brand panel has no linear gradient');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  setUp(() {
    SessionStorage.clearAll();
    appLocaleNotifier.value = const Locale('ar');
  });

  tearDown(() {
    SessionStorage.clearAll();
    appLocaleNotifier.value = const Locale('en');
  });

  group('responsive split', () {
    testWidgets('1280: brand panel on the left (56%), form on the right (44%)',
        (tester) async {
      await _pump(tester, _tenantLogin(), const Size(1280, 800));

      final brand = find.byKey(AuthSplitLayout.brandPanelKey);
      final form = find.byKey(AuthSplitLayout.formPanelKey);
      expect(brand, findsOneWidget);
      expect(form, findsOneWidget);

      final brandRect = tester.getRect(brand);
      final formRect = tester.getRect(form);
      expect(brandRect.width, closeTo(1280 * 0.56, 1));
      expect(formRect.width, closeTo(1280 * 0.44, 1));
      expect(brandRect.right, lessThanOrEqualTo(formRect.left + 0.5));
      expect(formRect.right, closeTo(1280, 0.5));

      expect(
        find.byWidgetPredicate(
          (w) => w is RichText && w.text.toPlainText().contains('أذكى.'),
        ),
        findsOneWidget,
      );
      expect(find.text('رؤية موحّدة لأعمالك'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('1280 in English mirrors: form on the left', (tester) async {
      appLocaleNotifier.value = const Locale('en');
      await _pump(tester, _tenantLogin(), const Size(1280, 800));

      final brandRect =
          tester.getRect(find.byKey(AuthSplitLayout.brandPanelKey));
      final formRect = tester.getRect(find.byKey(AuthSplitLayout.formPanelKey));
      expect(formRect.right, lessThanOrEqualTo(brandRect.left + 0.5));
      expect(find.text('Welcome back'), findsOneWidget);
    });

    testWidgets('390: single column, no brand panel, no overflow',
        (tester) async {
      await _pump(tester, _tenantLogin(), const Size(390, 844));

      expect(find.byKey(AuthSplitLayout.brandPanelKey), findsNothing);
      expect(find.byType(AuthBrandPanel), findsNothing);
      final formRect = tester.getRect(find.byKey(AuthSplitLayout.formPanelKey));
      expect(formRect.width, 390);
      expect(find.text('مرحباً بعودتك'), findsOneWidget);
      expect(find.text('خصوصية بياناتك أولويتنا'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    for (final width in [360.0, 839.0]) {
      testWidgets('${width.toInt()}: still one column and nothing overflows',
          (tester) async {
        await _pump(tester, _tenantLogin(), Size(width, 740));
        expect(find.byType(AuthBrandPanel), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('840 is the first width with the split', (tester) async {
      await _pump(tester, _tenantLogin(), const Size(840, 800));
      expect(find.byType(AuthBrandPanel), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('form controls', () {
    testWidgets('fields and button are 56dp, fields filled and borderless',
        (tester) async {
      await _pump(tester, _tenantLogin(), const Size(1280, 800));

      for (final i in [0, 1]) {
        final field = find.byType(TextFormField).at(i);
        expect(tester.getSize(field).height, kAuthControlHeight);
        expect(tester.getSize(field).width, kAuthFormMaxWidth);
      }
      final button = find.byType(FilledButton);
      expect(tester.getSize(button).height, kAuthControlHeight);
      expect(tester.getSize(button).width, kAuthFormMaxWidth);

      final decoration = tester
          .widget<InputDecorator>(find.byType(InputDecorator).first)
          .decoration;
      final scheme = Theme.of(tester.element(find.byType(Scaffold))).colorScheme;
      expect(decoration.fillColor, scheme.surfaceContainerLow);
      expect(decoration.enabledBorder?.borderSide, BorderSide.none);
      expect(
        (decoration.enabledBorder! as OutlineInputBorder).borderRadius,
        BorderRadius.circular(12),
      );
    });

    testWidgets('empty email shows the validation error in the error colour',
        (tester) async {
      await _pump(tester, _tenantLogin(), const Size(1280, 800));

      await tester.tap(find.byType(FilledButton));
      await tester.pumpAndSettle();

      final scheme = Theme.of(tester.element(find.byType(Scaffold))).colorScheme;
      final emailError = find.text('يرجى إدخال البريد الإلكتروني');
      expect(emailError, findsOneWidget);
      expect(tester.widget<Text>(emailError).style?.color, scheme.error);
      expect(find.text('يرجى إدخال كلمة المرور'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('empty email error also shows on the single-column layout',
        (tester) async {
      appLocaleNotifier.value = const Locale('en');
      await _pump(tester, _tenantLogin(), const Size(390, 844));

      await tester.ensureVisible(find.byType(FilledButton));
      await tester.tap(find.byType(FilledButton));
      await tester.pumpAndSettle();

      expect(find.text('Please enter email'), findsOneWidget);
      expect(find.text('Please enter password'), findsOneWidget);
    });

    testWidgets(
        'uses TashilTextField with autofillHints, TestIds, LTR direction, and password toggle',
        (tester) async {
      await _pump(tester, _tenantLogin(), const Size(1280, 800));

      expect(find.byType(AutofillGroup), findsOneWidget);
      expect(find.byType(TashilTextField), findsNWidgets(2));

      final emailFinder =
          find.bySemanticsIdentifier(TestIds.loginEmail);
      final passwordFinder =
          find.bySemanticsIdentifier(TestIds.loginPassword);
      expect(emailFinder, findsOneWidget);
      expect(passwordFinder, findsOneWidget);

      final emailField = tester.widget<TextField>(find.descendant(
        of: emailFinder,
        matching: find.byType(TextField),
      ));
      expect(emailField.autofillHints, const [AutofillHints.email]);
      expect(emailField.textDirection, TextDirection.ltr);
      expect(emailField.autocorrect, isFalse);
      expect(emailField.enableSuggestions, isFalse);

      final passwordFieldBefore = tester.widget<TextField>(find.descendant(
        of: passwordFinder,
        matching: find.byType(TextField),
      ));
      expect(
          passwordFieldBefore.autofillHints, const [AutofillHints.password]);
      expect(passwordFieldBefore.textDirection, TextDirection.ltr);
      expect(passwordFieldBefore.obscureText, isTrue);

      await tester.tap(find.byIcon(Icons.visibility_off_rounded));
      await tester.pump();

      final passwordFieldAfter = tester.widget<TextField>(find.descendant(
        of: passwordFinder,
        matching: find.byType(TextField),
      ));
      expect(passwordFieldAfter.obscureText, isFalse);
      expect(find.byIcon(Icons.visibility_rounded), findsOneWidget);
    });

    testWidgets('language toggle switches copy and direction', (tester) async {
      await _pump(tester, _tenantLogin(), const Size(1280, 800));
      expect(find.text('English'), findsOneWidget);

      await tester.tap(find.text('English'));
      await tester.pumpAndSettle();

      expect(find.text('Welcome back'), findsOneWidget);
      expect(find.text('العربية'), findsOneWidget);
      expect(appLocaleNotifier.value.languageCode, 'en');
    });

    testWidgets('«نسيت كلمة المرور؟» opens the forgot-password page',
        (tester) async {
      await _pump(tester, _tenantLogin(), const Size(1280, 800));
      await tester.tap(find.text('نسيت كلمة المرور؟'));
      await tester.pumpAndSettle();
      expect(find.byType(ForgotPasswordScreen), findsOneWidget);
    });

    testWidgets('the Super Admin switch stays under the help line',
        (tester) async {
      var taps = 0;
      await _pump(
        tester,
        _tenantLogin(onNavigateToAdmin: () => taps++),
        const Size(1280, 800),
      );
      await tester.tap(find.textContaining('Super Admin'));
      expect(taps, 1);
    });
  });

  group('support dialog', () {
    testWidgets('«تواصل مع الدعم» opens a dialog with the support number',
        (tester) async {
      await _pump(tester, _tenantLogin(), const Size(1280, 800));

      expect(find.text('01211857725'), findsNothing);
      await tester.tap(find.text('تواصل مع الدعم'));
      await tester.pumpAndSettle();

      expect(find.byType(AuthSupportDialog), findsOneWidget);
      expect(find.text('01211857725'), findsOneWidget);
      expect(find.byKey(AuthSupportDialog.callKey), findsOneWidget);
      expect(find.byKey(AuthSupportDialog.whatsAppKey), findsOneWidget);

      await tester.tap(find.text('إغلاق'));
      await tester.pumpAndSettle();
      expect(find.byType(AuthSupportDialog), findsNothing);
    });

    testWidgets('call and WhatsApp open tel: and wa.me links', (tester) async {
      final opened = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: AuthSupportDialog(
              isArabic: true,
              openLink: (url) {
                opened.add(url);
                return true;
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('01211857725'), findsOneWidget);
      await tester.tap(find.byKey(AuthSupportDialog.callKey));
      await tester.tap(find.byKey(AuthSupportDialog.whatsAppKey));
      expect(opened, ['tel:01211857725', 'https://wa.me/201211857725']);
    });
  });

  group('brand panel', () {
    testWidgets('sample dashboard card is tagged and hidden from semantics',
        (tester) async {
      final handle = tester.ensureSemantics();
      try {
        await _pump(tester, _tenantLogin(), const Size(1280, 800));

        expect(find.text('2.48M'), findsOneWidget);
        expect(find.text('مثال'), findsOneWidget);

        final labels = <String>[];
        void walk(SemanticsNode node) {
          labels.add(node.getSemanticsData().label);
          node.visitChildren((child) {
            walk(child);
            return true;
          });
        }

        walk(tester.binding.pipelineOwner.semanticsOwner!.rootSemanticsNode!);
        final all = labels.join('|');
        expect(all, isNot(contains('2.48M')));
        expect(all, isNot(contains('مثال')));
        expect(all, contains('رؤية موحّدة لأعمالك'));
      } finally {
        handle.dispose();
      }
    });

    testWidgets('default login uses Tashil green whatever the ambient theme',
        (tester) async {
      await _pump(
        tester,
        _tenantLogin(seed: const Color(0xFF8E24AA)),
        const Size(1280, 800),
      );
      final gradient = _brandGradient(tester);
      expect(gradient.colors, [
        AuthBrandPanel.tashilGreen.onPrimaryContainer,
        AuthBrandPanel.tashilGreen.onTertiaryContainer,
      ]);
    });

    testWidgets('portal login follows the company theme', (tester) async {
      const seed = Color(0xFF8E24AA);
      await _pump(
        tester,
        _tenantLogin(seed: seed, useTenantBrand: true),
        const Size(1280, 800),
      );
      final scheme = Theme.of(tester.element(find.byType(Scaffold))).colorScheme;
      final gradient = _brandGradient(tester);
      expect(gradient.colors, [
        scheme.onPrimaryContainer,
        scheme.onTertiaryContainer,
      ]);
      expect(
        gradient.colors.first,
        isNot(AuthBrandPanel.tashilGreen.onPrimaryContainer),
      );
    });
  });

  group('routing', () {
    Future<TenantLoginScreen> pumpRoute(
      WidgetTester tester,
      String route,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      tester.binding.platformDispatcher.defaultRouteNameTestValue = route;
      addTearDown(
        tester.binding.platformDispatcher.clearDefaultRouteNameTestValue,
      );
      await tester.pumpWidget(const TashilDataSharingApp());
      await tester.pumpAndSettle();
      return tester.widget<TenantLoginScreen>(find.byType(TenantLoginScreen));
    }

    testWidgets('/portal/<slug>/login colours the panel from the company',
        (tester) async {
      final screen = await pumpRoute(tester, '/portal/unilever/login');
      expect(screen.useTenantBrand, isTrue);
      final scheme = Theme.of(tester.element(find.byType(Scaffold))).colorScheme;
      expect(_brandGradient(tester).colors.first, scheme.onPrimaryContainer);
    });

    testWidgets('the default login keeps the fixed Tashil green',
        (tester) async {
      final screen = await pumpRoute(tester, '/');
      expect(screen.useTenantBrand, isFalse);
      expect(
        _brandGradient(tester).colors.first,
        AuthBrandPanel.tashilGreen.onPrimaryContainer,
      );
    });
  });

  group('Super Admin login on the same shell', () {
    Widget admin() => MaterialApp(
          theme: AppTheme.light(seedColor: TenantBrandSeeds.adminSeed),
          home: SuperAdminLoginScreen(
            apiClient: ApiClient(tenantId: 'tenant-adeco'),
            onLoginSuccess: (_) {},
            onCancel: () {},
          ),
        );

    testWidgets('1280 splits, 390 is one column; title and portal switch stay',
        (tester) async {
      await _pump(tester, admin(), const Size(1280, 800));
      expect(find.byType(AuthBrandPanel), findsOneWidget);
      expect(find.text('بوابة أمان مدير النظام'), findsOneWidget);
      expect(find.text('بوابة الشركات'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await _pump(tester, admin(), const Size(390, 844));
      expect(find.byType(AuthBrandPanel), findsNothing);
      expect(find.text('بوابة أمان مدير النظام'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Arabic gate has no English form copy; inputs stay LTR',
        (tester) async {
      await _pump(tester, admin(), const Size(1280, 800));
      for (final english in [
        'Super Admin Security Gate',
        'Zero-Trust Gate',
        'Sign In',
        'Portal',
        'Super Admin Email',
        'Master Security Password',
        'RLS Multi-Tenant Guard',
      ]) {
        expect(find.text(english), findsNothing, reason: english);
      }
      final form = find.byKey(AuthSplitLayout.formPanelKey);
      expect(
        Directionality.of(tester.element(
            find.descendant(of: form, matching: find.text('تسجيل الدخول')))),
        TextDirection.rtl,
      );
      final email = tester.widget<TextField>(find.descendant(
          of: find.byKey(const ValueKey('super_admin_email_field')),
          matching: find.byType(TextField)));
      expect(email.textDirection, TextDirection.ltr);
    });

    testWidgets('the language toggle switches the whole form to English',
        (tester) async {
      await _pump(tester, admin(), const Size(1280, 800));
      await tester.tap(find.text('English'));
      await tester.pumpAndSettle();
      expect(appLocaleNotifier.value.languageCode, 'en');
      expect(find.text('Super Admin Security Gate'), findsOneWidget);
      expect(find.text('Sign In'), findsOneWidget);
      expect(find.text('نسيت كلمة المرور؟'), findsNothing);
      await tester.tap(find.text('Sign In'));
      await tester.pumpAndSettle();
      expect(find.text('Enter the administrator e-mail'), findsOneWidget);
    });

    testWidgets('empty email shows its own validation message',
        (tester) async {
      await _pump(tester, admin(), const Size(1280, 800));
      await tester.tap(find.text('تسجيل الدخول'));
      await tester.pumpAndSettle();
      expect(find.text('يرجى إدخال البريد الإلكتروني للمسؤول'), findsOneWidget);
    });
  });
}
