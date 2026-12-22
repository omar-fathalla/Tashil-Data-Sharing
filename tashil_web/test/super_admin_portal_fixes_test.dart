import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/core/design/components/tashil_status_tag.dart';
import 'package:tashil_web/core/network/api_client.dart';
import 'package:tashil_web/core/network/password_reset.dart';
import 'package:tashil_web/core/theme/app_theme.dart';
import 'package:tashil_web/core/theme/m3_color_roles.dart';
import 'package:tashil_web/features/super_admin/presentation/screens/super_admin_screen.dart';
import 'package:tashil_web/features/super_admin/presentation/widgets/audit_logs_panel.dart';

class _AuditApi extends ApiClient {
  _AuditApi() : super(tenantId: 'system');

  @override
  Future<List<AuditLogEntryModel>> getAuditLogs({String? actionFilter}) async =>
      const [
        AuditLogEntryModel(
          logId: 'l1',
          tenantId: 'adeco',
          actorEmail: 'kam@adeco.com',
          actorRole: 'chain_kam',
          action: 'INGEST_UPLOAD',
          resource: 'sell_out_dec.xlsx',
          details: 'رفع ملف مبيعات ديسمبر',
          status: 'SUCCESS',
          createdAt: '2026-12-02T10:05:00Z',
        ),
        AuditLogEntryModel(
          logId: 'l2',
          tenantId: 'pepsi',
          actorEmail: 'field@pepsi.com',
          actorRole: 'field_supervisor',
          action: 'AUTH_LOGIN',
          resource: 'login',
          details: 'محاولة دخول بكلمة مرور خاطئة',
          status: 'FAILED',
          createdAt: '2026-12-02T11:00:00Z',
        ),
      ];
}

/// Server stub for the admin reset (TDS-30: no local fallback password any more).
class _ResetApi extends ApiClient {
  _ResetApi({this.fail = false}) : super(tenantId: 'tenant-adeco');
  final bool fail;

  @override
  Future<String> adminResetTenantPassword(String tenantId,
      {String? newPassword}) async {
    if (fail) {
      throw const PasswordWriteException('server refused the reset',
          statusCode: 500);
    }
    return 'Srv!Temp-9x2';
  }
}

Future<void> _pumpAdmin(WidgetTester tester, ApiClient api,
    {Size size = const Size(1280, 800)}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.light(seedColor: TenantBrandSeeds.adminSeed),
    home: SuperAdminScreen(apiClient: api, onLogout: () {}),
  ));
  await tester.pumpAndSettle();
}

void main() {
  group('SuperAdminScreen', () {
    testWidgets('is RTL and keeps «تسجيل الخروج» on the header action line',
        (tester) async {
      await _pumpAdmin(tester, ApiClient(tenantId: 'tenant-adeco'));
      final title = find.text('بوابة مدير النظام');
      expect(Directionality.of(tester.element(title)), TextDirection.rtl);

      final logout =
          tester.getRect(find.byKey(const ValueKey('super_admin_sign_out')));
      final refresh =
          tester.getRect(find.byKey(const ValueKey('super_admin_refresh')));
      expect(logout.center.dy, moreOrLessEquals(refresh.center.dy, epsilon: 1));
      // RTL: the last action sits furthest to the left.
      expect(logout.right, lessThanOrEqualTo(refresh.left));
      expect(tester.takeException(), isNull);
    });

    testWidgets('delete confirmation uses formal Arabic', (tester) async {
      await _pumpAdmin(tester, ApiClient(tenantId: 'tenant-adeco'));
      final delete = find.text('حذف').first;
      await tester.ensureVisible(delete);
      await tester.pumpAndSettle();
      await tester.tap(delete);
      await tester.pumpAndSettle();
      expect(find.textContaining('سيتم حذف شركة'), findsOneWidget);
      expect(find.textContaining('لا يمكن التراجع عن هذا الإجراء'),
          findsOneWidget);
      expect(find.textContaining('هتتحذف'), findsNothing);
      expect(find.textContaining('يتقفل'), findsNothing);
    });

    testWidgets(
        'wizard: Arabic colour names, pinned confirm button, LTR temp password',
        (tester) async {
      await _pumpAdmin(tester, ApiClient(tenantId: 'tenant-adeco'));
      await tester.tap(find.byKey(const ValueKey('super_admin_new_company')));
      await tester.pumpAndSettle();

      for (final english in [
        'Adeco Green',
        'Unilever Teal',
        'Pepsi Crimson',
        'Juhayna Emerald',
        'Royal Indigo',
        'Warm Amber',
      ]) {
        expect(find.text(english), findsNothing, reason: english);
      }
      expect(find.text('أخضر'), findsOneWidget);
      expect(find.text('كهرماني'), findsOneWidget);
      expect(find.textContaining('(Upload)'), findsNothing);

      // The actions stay inside an 800px-tall window without scrolling.
      final create = tester.getRect(find.text('إنشاء البوابة'));
      expect(create.bottom, lessThanOrEqualTo(800));

      await tester.enterText(
          find.widgetWithText(TextFormField, 'اسم المؤسسة / الشركة *'),
          'شركة جهينة');
      await tester.enterText(
          find.widgetWithText(TextFormField, 'معرف الرابط الفريد (Slug) *'),
          'juhayna');
      await tester.enterText(
          find.widgetWithText(
              TextFormField, 'البريد الإلكتروني لمسؤول الشركة *'),
          'admin@juhayna.com');
      await tester.tap(find.text('إنشاء البوابة'));
      await tester.pumpAndSettle();

      final box = find.byKey(const ValueKey('super_admin_temp_password'));
      expect(box, findsOneWidget);
      final value =
          find.descendant(of: box, matching: find.byType(SelectableText));
      expect(Directionality.of(tester.element(value)), TextDirection.ltr);
    });

    testWidgets('reset password shows the new password in an LTR box',
        (tester) async {
      await _pumpAdmin(tester, _ResetApi());
      final reset = find.text('كلمة مرور جديدة').first;
      await tester.ensureVisible(reset);
      await tester.pumpAndSettle();
      await tester.tap(reset);
      await tester.pumpAndSettle();
      await tester.tap(find.text('توليد كلمة مرور'));
      await tester.pumpAndSettle();

      final box = find.byKey(const ValueKey('super_admin_new_password'));
      expect(box, findsOneWidget);
      final value =
          find.descendant(of: box, matching: find.byType(SelectableText));
      expect(Directionality.of(tester.element(value)), TextDirection.ltr);
      // The admin e-mail inside the Arabic sentence is isolated.
      expect(find.textContaining('\u2066'), findsWidgets);
    });

    testWidgets('failed reset shows the server error and no password (TDS-30)',
        (tester) async {
      await _pumpAdmin(tester, _ResetApi(fail: true));
      final reset = find.text('كلمة مرور جديدة').first;
      await tester.ensureVisible(reset);
      await tester.pumpAndSettle();
      await tester.tap(reset);
      await tester.pumpAndSettle();
      await tester.tap(find.text('توليد كلمة مرور'));
      await tester.pumpAndSettle();

      expect(
          find.byKey(const ValueKey('super_admin_new_password')), findsNothing);
      expect(find.text('server refused the reset'), findsOneWidget);
      expect(find.text('تم إعادة تعيين كلمة المرور بنجاح'), findsNothing);
      expect(find.textContaining('Tsh!Reset2026'), findsNothing);
      // The generate button stays available to retry.
      expect(find.text('توليد كلمة مرور'), findsOneWidget);
    });
  });

  group('AuditLogsPanel', () {
    Future<void> pumpPanel(WidgetTester tester, Size size) async {
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light(),
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: AuditLogsPanel(apiClient: _AuditApi()),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('desktop: table with Arabic status, action and role tags',
        (tester) async {
      await pumpPanel(tester, const Size(1280, 900));
      expect(find.byKey(const ValueKey('audit_logs_table')), findsOneWidget);
      for (final english in [
        'SUCCESS',
        'FAILED',
        'Chain KAM',
        'Field Supervisor',
        'Vendor Admin',
      ]) {
        expect(find.textContaining(english), findsNothing, reason: english);
      }
      final tags = tester
          .widgetList<TashilStatusTag>(find.byType(TashilStatusTag))
          .map((t) => (t.label, t.tone))
          .toList();
      expect(tags, contains(('ناجحة', TashilStatusTone.success)));
      expect(tags, contains(('فاشلة', TashilStatusTone.error)));
      expect(tags, contains(('رفع ملف', TashilStatusTone.info)));
      expect(find.textContaining('مدير حسابات السلاسل'), findsOneWidget);
      expect(find.textContaining('مشرف ميداني'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('mobile: one card per entry, no overflow', (tester) async {
      await pumpPanel(tester, const Size(390, 1600));
      expect(find.byKey(const ValueKey('audit_logs_table')), findsNothing);
      expect(find.byKey(const ValueKey('audit_log_card_1')), findsOneWidget);
      expect(find.byKey(const ValueKey('audit_log_card_2')), findsOneWidget);
      expect(find.text('فاشلة'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    test('labels map codes to Arabic', () {
      expect(AuditLogLabels.status('success').$1, 'ناجحة');
      expect(AuditLogLabels.status('DENIED').$1, 'مرفوضة');
      expect(AuditLogLabels.action('TENANT_DELETE').$1, 'حذف');
      expect(AuditLogLabels.role('field_supervisor'), 'مشرف ميداني');
      expect(AuditLogLabels.timestamp('not a date'), 'not a date');
    });
  });
}
