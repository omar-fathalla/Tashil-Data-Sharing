import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:tashil_web/core/network/api_client.dart';
import 'package:tashil_web/core/network/password_reset.dart';
import 'package:tashil_web/core/theme/app_theme.dart';
import 'package:tashil_web/features/auth/presentation/screens/forgot_password_screen.dart';
import 'package:tashil_web/features/auth/presentation/screens/reset_password_screen.dart';
import 'package:tashil_web/features/auth/presentation/screens/super_admin_login_screen.dart';
import 'package:tashil_web/main.dart' show appLocaleNotifier;

class _FakeApi extends ApiClient {
  _FakeApi({this.forgotError, this.resetError}) : super(tenantId: 'company');

  final Object? forgotError;
  final PasswordResetException? resetError;
  final List<String> forgotEmails = [];
  final List<String> forgotTenants = [];
  String? resetToken;
  String? resetPasswordValue;

  @override
  Future<String> forgotPassword({required String tenantId, required String email}) async {
    if (forgotError != null) throw forgotError!;
    forgotTenants.add(tenantId);
    forgotEmails.add(email);
    return 'ok';
  }

  @override
  Future<PasswordResetResult> resetPassword({
    required String token,
    required String newPassword,
  }) async {
    resetToken = token;
    resetPasswordValue = newPassword;
    if (resetError != null) throw resetError!;
    return const PasswordResetResult(message: 'ok', portal: 'adeco');
  }
}

Future<void> _pump(WidgetTester tester, Widget screen, {Size size = const Size(1280, 900)}) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(theme: AppTheme.light(), home: screen));
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  setUp(() => appLocaleNotifier.value = const Locale('ar'));

  group('ForgotPasswordScreen', () {
    Widget screen(_FakeApi api, {VoidCallback? onBack}) => ForgotPasswordScreen(
          apiClient: api,
          tenantSlug: 'adeco',
          onBackToLogin: onBack ?? () {},
        );

    testWidgets('stage 1 shows the designed texts and validates the email', (tester) async {
      final api = _FakeApi();
      await _pump(tester, screen(api));

      expect(find.text('نسيت كلمة المرور؟'), findsOneWidget);
      expect(find.text('إرسال رابط الاستعادة'), findsOneWidget);
      expect(find.text('لن نطلب منك كلمة المرور الحالية أبداً.'), findsOneWidget);
      // The 01..05 step labels from the design are not part of the app.
      expect(find.text('01'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('forgot_submit')));
      await tester.pumpAndSettle();
      expect(find.text('يرجى إدخال البريد الإلكتروني'), findsOneWidget);

      await tester.enterText(find.byKey(const ValueKey('forgot_email_field')), 'nope');
      await tester.tap(find.byKey(const ValueKey('forgot_submit')));
      await tester.pumpAndSettle();
      expect(find.text('صيغة البريد الإلكتروني غير صحيحة'), findsOneWidget);
      expect(api.forgotEmails, isEmpty);
    });

    testWidgets('request goes to the neutral check-inbox stage with the typed email',
        (tester) async {
      final api = _FakeApi();
      await _pump(tester, screen(api));

      await tester.enterText(
        find.byKey(const ValueKey('forgot_email_field')),
        ' user@company.com ',
      );
      await tester.tap(find.byKey(const ValueKey('forgot_submit')));
      await tester.pumpAndSettle();

      expect(api.forgotEmails, ['user@company.com']);
      expect(api.forgotTenants, ['adeco']);
      expect(find.text('تحقق من بريدك الإلكتروني'), findsOneWidget);
      expect(
        find.text('إذا كان البريد مسجلاً لدينا، فستصلك رسالة تحتوي على رابط الاستعادة.'),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('inbox_email_pill')),
          matching: find.text('user@company.com'),
        ),
        findsOneWidget,
      );
      expect(find.text('الرابط صالح لمدة 30 دقيقة'), findsOneWidget);
      await tester.pump(const Duration(seconds: 61));
    });

    testWidgets('resend is locked for 60 seconds, then sends again', (tester) async {
      final api = _FakeApi();
      await _pump(tester, screen(api));
      await tester.enterText(
        find.byKey(const ValueKey('forgot_email_field')),
        'user@company.com',
      );
      await tester.tap(find.byKey(const ValueKey('forgot_submit')));
      await tester.pumpAndSettle(const Duration(milliseconds: 10));

      expect(find.text('إعادة الإرسال بعد 60 ثانية'), findsOneWidget);
      expect(find.byKey(const ValueKey('inbox_resend')), findsNothing);

      await tester.pump(const Duration(seconds: 30));
      expect(find.text('إعادة الإرسال بعد 30 ثانية'), findsOneWidget);

      await tester.pump(const Duration(seconds: 30));
      await tester.pump();
      expect(find.byKey(const ValueKey('inbox_resend')), findsOneWidget);
      expect(find.text('إعادة إرسال الرابط'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('inbox_resend')));
      await tester.pump();
      await tester.pump();
      expect(api.forgotEmails, ['user@company.com', 'user@company.com']);
      expect(find.text('إعادة الإرسال بعد 60 ثانية'), findsOneWidget);
      await tester.pump(const Duration(seconds: 61));
    });

    testWidgets('a server error (rate limit) shows a banner and stays on stage 1',
        (tester) async {
      final api = _FakeApi(forgotError: Exception('محاولات كثيرة. حاول لاحقاً'));
      await _pump(tester, screen(api));
      await tester.enterText(
        find.byKey(const ValueKey('forgot_email_field')),
        'user@company.com',
      );
      await tester.tap(find.byKey(const ValueKey('forgot_submit')));
      await tester.pumpAndSettle();

      expect(find.text('محاولات كثيرة. حاول لاحقاً'), findsOneWidget);
      expect(find.text('تحقق من بريدك الإلكتروني'), findsNothing);
    });

    testWidgets('back to login calls the callback', (tester) async {
      var back = 0;
      await _pump(tester, screen(_FakeApi(), onBack: () => back++));
      await tester.tap(find.byKey(const ValueKey('forgot_back_to_login')));
      expect(back, 1);
    });

    testWidgets('English mode mirrors to LTR with English copy', (tester) async {
      appLocaleNotifier.value = const Locale('en');
      await _pump(tester, screen(_FakeApi()));
      expect(find.text('Forgot your password?'), findsOneWidget);
      expect(find.text('Send recovery link'), findsOneWidget);
      final dir = Directionality.of(tester.element(find.byKey(const ValueKey('auth_card'))));
      expect(dir, TextDirection.ltr);
    });

    testWidgets('mobile: card has no border and the top bar shrinks to 64', (tester) async {
      await _pump(tester, screen(_FakeApi()), size: const Size(390, 844));
      expect(tester.getSize(find.byKey(const ValueKey('auth_top_bar'))).height, 64);
      final card = tester.widget<Container>(find.byKey(const ValueKey('auth_card')));
      expect((card.decoration! as BoxDecoration).border, isNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets('desktop card is 520 wide with a 24 radius', (tester) async {
      await _pump(tester, screen(_FakeApi()));
      expect(tester.getSize(find.byKey(const ValueKey('auth_card'))).width, 520);
      final card = tester.widget<Container>(find.byKey(const ValueKey('auth_card')));
      expect(
        (card.decoration! as BoxDecoration).borderRadius,
        BorderRadius.circular(24),
      );
    });
  });

  group('ResetPasswordScreen', () {
    Widget screen(_FakeApi api, {String token = 'tok123', ValueChanged<String>? onLogin}) =>
        ResetPasswordScreen(
          apiClient: api,
          token: token,
          portal: '',
          onGoToLogin: onLogin ?? (_) {},
        );

    Future<void> fill(WidgetTester tester, String pw, String confirm) async {
      await tester.enterText(find.byKey(const ValueKey('reset_password_field')), pw);
      await tester.enterText(find.byKey(const ValueKey('reset_confirm_field')), confirm);
      await tester.pump();
    }

    testWidgets('form shows designed texts, eyes toggle visibility, rules tick live',
        (tester) async {
      await _pump(tester, screen(_FakeApi()));
      expect(find.text('أنشئ كلمة مرور جديدة'), findsOneWidget);
      expect(find.text('حفظ كلمة المرور الجديدة'), findsOneWidget);

      EditableText input(String key) => tester.widget<EditableText>(
            find.descendant(
              of: find.byKey(ValueKey(key)),
              matching: find.byType(EditableText),
            ),
          );
      expect(input('reset_password_field').obscureText, isTrue);
      await tester.tap(find.byKey(const ValueKey('reset_password_eye')));
      await tester.pump();
      expect(input('reset_password_field').obscureText, isFalse);
      expect(input('reset_confirm_field').obscureText, isTrue);
      await tester.tap(find.byKey(const ValueKey('reset_confirm_eye')));
      await tester.pump();
      expect(input('reset_confirm_field').obscureText, isFalse);

      Icon ruleIcon(String key) => tester.widget<Icon>(
            find.descendant(of: find.byKey(ValueKey(key)), matching: find.byType(Icon)),
          );
      expect(ruleIcon('rule_length').icon, Icons.fiber_manual_record_rounded);
      await fill(tester, 'abcdefgh', '');
      expect(ruleIcon('rule_length').icon, Icons.check_circle_rounded);
      expect(ruleIcon('rule_letter_number').icon, Icons.fiber_manual_record_rounded);
      await fill(tester, 'abcdefg1', '');
      expect(ruleIcon('rule_letter_number').icon, Icons.check_circle_rounded);
    });

    testWidgets('weak passwords and a mismatch are blocked client-side', (tester) async {
      final api = _FakeApi();
      await _pump(tester, screen(api));

      for (final weak in ['abc1', 'abcdefgh', '12345678']) {
        await fill(tester, weak, weak);
        await tester.tap(find.byKey(const ValueKey('reset_submit')));
        await tester.pumpAndSettle();
        expect(
          find.text('كلمة المرور يجب أن تضم 8 أحرف على الأقل وتتضمن حرفاً ورقماً'),
          findsOneWidget,
          reason: weak,
        );
      }
      await fill(tester, 'abcdefg1', 'abcdefg2');
      await tester.tap(find.byKey(const ValueKey('reset_submit')));
      await tester.pumpAndSettle();
      expect(find.text('كلمتا المرور غير متطابقتين'), findsOneWidget);
      expect(api.resetToken, isNull);
    });

    testWidgets('success stage signs out other devices and goes to the portal login',
        (tester) async {
      final api = _FakeApi();
      String? portal;
      await _pump(tester, screen(api, onLogin: (p) => portal = p));
      await fill(tester, 'abcdefg1', 'abcdefg1');
      await tester.tap(find.byKey(const ValueKey('reset_submit')));
      await tester.pumpAndSettle();

      expect(api.resetToken, 'tok123');
      expect(api.resetPasswordValue, 'abcdefg1');
      expect(find.text('تم تغيير كلمة المرور'), findsOneWidget);
      expect(find.text('تم تأمين حسابك بنجاح'), findsOneWidget);
      expect(find.text('تم تسجيل خروجك من جميع الأجهزة الأخرى'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('reset_success_login')));
      expect(portal, 'adeco');
    });

    for (final code in ['token_invalid', 'token_expired']) {
      testWidgets('$code from the server shows the invalid-link state', (tester) async {
        final api = _FakeApi(resetError: PasswordResetException(code, 'x'));
        await _pump(tester, screen(api));
        await fill(tester, 'abcdefg1', 'abcdefg1');
        await tester.tap(find.byKey(const ValueKey('reset_submit')));
        await tester.pumpAndSettle();

        expect(find.text('الرابط غير صالح أو منتهي الصلاحية'), findsOneWidget);
        expect(find.text('طلب رابط جديد'), findsOneWidget);
        expect(find.byKey(const ValueKey('reset_password_field')), findsNothing);
      });
    }

    testWidgets('a link without a token is invalid straight away; request new link opens stage 1',
        (tester) async {
      await _pump(tester, screen(_FakeApi(), token: ''));
      expect(find.text('الرابط غير صالح أو منتهي الصلاحية'), findsOneWidget);
      expect(find.text('اطلب رابطاً جديداً لاستعادة كلمة المرور.'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('reset_request_new_link')));
      await tester.pumpAndSettle();
      expect(find.byType(ForgotPasswordScreen), findsOneWidget);
    });

    testWidgets('a non-link server error (rate limit) stays on the form with a banner',
        (tester) async {
      final api = _FakeApi(
        resetError: const PasswordResetException('rate_limited', 'محاولات كثيرة'),
      );
      await _pump(tester, screen(api));
      await fill(tester, 'abcdefg1', 'abcdefg1');
      await tester.tap(find.byKey(const ValueKey('reset_submit')));
      await tester.pumpAndSettle();
      expect(find.text('محاولات كثيرة'), findsOneWidget);
      expect(find.byKey(const ValueKey('reset_password_field')), findsOneWidget);
    });

    testWidgets('mobile layout has no overflow in every stage', (tester) async {
      await _pump(tester, screen(_FakeApi()), size: const Size(390, 700));
      expect(tester.takeException(), isNull);
      await fill(tester, 'abcdefg1', 'abcdefg1');
      await tester.ensureVisible(find.byKey(const ValueKey('reset_submit')));
      await tester.tap(find.byKey(const ValueKey('reset_submit')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('Super Admin login has the same forgot-password flow (portal admin)',
      (tester) async {
    final api = _FakeApi();
    await _pump(
      tester,
      SuperAdminLoginScreen(apiClient: api, onLoginSuccess: (_) {}, onCancel: () {}),
    );
    await tester.enterText(
      find.byKey(const ValueKey('super_admin_email_field')),
      'support@sw-point.com',
    );
    await tester.ensureVisible(find.byKey(const ValueKey('super_admin_forgot_password')));
    await tester.tap(find.byKey(const ValueKey('super_admin_forgot_password')));
    await tester.pumpAndSettle();

    expect(find.byType(ForgotPasswordScreen), findsOneWidget);
    expect(
      tester.widget<TextFormField>(find.byKey(const ValueKey('forgot_email_field'))).controller!.text,
      'support@sw-point.com',
    );
    await tester.tap(find.byKey(const ValueKey('forgot_submit')));
    await tester.pumpAndSettle(const Duration(milliseconds: 10));
    expect(api.forgotTenants, ['admin']);
    await tester.pump(const Duration(seconds: 61));
  });

  test('PasswordPolicy mirrors the backend rules', () {
    expect(PasswordPolicy.isValid('abcdefg1'), isTrue);
    expect(PasswordPolicy.isValid('abcdefgh'), isFalse);
    expect(PasswordPolicy.isValid('12345678'), isFalse);
    expect(PasswordPolicy.isValid('a1'), isFalse);
    expect(PasswordPolicy.isValid('كلمةمرور1'), isTrue);
  });
}
