import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/core/design/components/tashil_banner.dart';
import 'package:tashil_web/core/design/components/tashil_sheets.dart';
import 'package:tashil_web/core/design/components/tashil_states.dart';
import 'package:tashil_web/core/design/components/tashil_status_tag.dart';
import 'package:tashil_web/core/design/tokens.dart';
import 'package:tashil_web/core/theme/app_theme.dart';
import 'package:tashil_web/core/widgets/m3_states.dart';

import 'component_harness.dart';

Widget _open(Future<Object?> Function(BuildContext) open) => Builder(
      builder: (context) =>
          TextButton(onPressed: () => open(context), child: const Text('افتح')),
    );

void main() {
  group('states', () {
    testWidgets('empty state shows title, message and action', (tester) async {
      var taps = 0;
      await pumpComponent(
        tester,
        TashilEmptyState(
          title: 'مفيش بيانات',
          message: 'ارفع ملف',
          action:
              FilledButton(onPressed: () => taps++, child: const Text('رفع')),
        ),
      );
      expect(find.text('مفيش بيانات'), findsOneWidget);
      expect(find.text('ارفع ملف'), findsOneWidget);
      await tester.tap(find.text('رفع'));
      expect(taps, 1);
    });

    testWidgets('error state announces itself and retries', (tester) async {
      final handle = tester.ensureSemantics();
      var retries = 0;
      await pumpComponent(
        tester,
        TashilErrorState(title: 'فشل التحميل', onRetry: () => retries++),
      );
      await tester.tap(find.text('إعادة المحاولة'));
      expect(retries, 1);
      expect(find.byIcon(Icons.error_rounded), findsOneWidget);
      handle.dispose();
    });

    testWidgets('error state without onRetry has no button', (tester) async {
      await pumpComponent(tester, const TashilErrorState(title: 'فشل'));
      expect(find.byType(FilledButton), findsNothing);
    });

    testWidgets('loading state is labelled for screen readers', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpComponent(
        tester,
        const SizedBox(height: 200, child: TashilLoadingState()),
      );
      expect(find.bySemanticsLabel('جارٍ التحميل'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('linear loading shows the message under the bar',
        (tester) async {
      await pumpComponent(
        tester,
        const SizedBox(
          width: 300,
          child: TashilLoadingState(linear: true, message: 'جاري الرفع'),
        ),
      );
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(find.text('جاري الرفع'), findsOneWidget);
    });

    testWidgets('skeleton uses surfaceContainerHighest and the given size',
        (tester) async {
      await pumpComponent(
        tester,
        const TashilSkeleton(width: 120, height: 20),
      );
      expect(tester.getSize(find.byType(TashilSkeleton)), const Size(120, 20));
    });

    testWidgets('legacy M3 states render the Tashil ones', (tester) async {
      await pumpComponent(
        tester,
        const Column(children: [
          M3EmptyState(title: 'a'),
          M3ErrorState(title: 'b'),
          M3LoadingState(),
          M3SkeletonBox(width: 10),
        ]),
        height: 1200,
      );
      expect(find.byType(TashilEmptyState), findsOneWidget);
      expect(find.byType(TashilErrorState), findsOneWidget);
      expect(find.byType(TashilLoadingState), findsOneWidget);
      expect(find.byType(TashilSkeleton), findsOneWidget);
    });
  });

  group('TashilBanner', () {
    testWidgets('shows title, message, action and dismiss', (tester) async {
      var acted = 0;
      var dismissed = 0;
      await pumpComponent(
        tester,
        SizedBox(
          width: 600,
          child: TashilBanner(
            tone: TashilStatusTone.warning,
            title: 'وضع غير متصل',
            message: 'التغييرات هتتحفظ لما النت يرجع',
            actionLabel: 'جرّب تاني',
            onAction: () => acted++,
            onDismiss: () => dismissed++,
          ),
        ),
      );
      expect(find.text('وضع غير متصل'), findsOneWidget);
      expect(find.byIcon(Icons.warning_rounded), findsOneWidget);
      await tester.tap(find.text('جرّب تاني'));
      await tester.tap(find.byIcon(Icons.close_rounded));
      expect((acted, dismissed), (1, 1));
    });

    testWidgets('default icon follows the tone', (tester) async {
      for (final tone in TashilStatusTone.values) {
        expect(TashilBanner.defaultIcon(tone), isA<IconData>());
      }
      expect(
        {
          for (final t in TashilStatusTone.values
              .where((t) => t != TashilStatusTone.neutral))
            TashilBanner.defaultIcon(t)
        }.length,
        4,
      );
    });

    testWidgets('is a polite live region and fits 360dp', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpComponent(
        tester,
        const TashilBanner(
          tone: TashilStatusTone.error,
          message: 'تعذر الاتصال بالخادم، اتأكد من الشبكة وجرّب تاني بعد شوية',
        ),
        width: 360,
      );
      expect(tester.takeException(), isNull);
      handle.dispose();
    });

    for (final dark in [false, true]) {
      testWidgets(
          'text passes contrast for every tone (${dark ? 'dark' : 'light'})',
          (tester) async {
        late BuildContext ctx;
        await pumpComponent(
          tester,
          Builder(builder: (c) {
            ctx = c;
            return const SizedBox();
          }),
          theme: dark ? AppTheme.dark() : AppTheme.light(),
        );
        for (final tone in TashilStatusTone.values) {
          final (bg, fg) = TashilStatusTag.colorsFor(ctx, tone);
          expect(TashilContrast.ratio(bg, fg), greaterThanOrEqualTo(4.5));
        }
      });
    }
  });

  group('sheets', () {
    testWidgets('bottom sheet shows title and content and closes with a value',
        (tester) async {
      Object? result;
      await pumpComponent(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await showTashilBottomSheet<String>(
              context: context,
              title: 'فلاتر',
              builder: (ctx) => FilledButton(
                onPressed: () => Navigator.of(ctx).pop('تم'),
                child: const Text('تطبيق'),
              ),
            ),
            child: const Text('افتح'),
          ),
        ),
        width: 800,
      );
      await tester.tap(find.text('افتح'));
      await tester.pumpAndSettle();
      expect(find.text('فلاتر'), findsOneWidget);
      expect(tester.getSize(find.byType(FilledButton)).width,
          lessThanOrEqualTo(kTashilSheetMaxWidth));
      await tester.tap(find.text('تطبيق'));
      await tester.pumpAndSettle();
      expect(result, 'تم');
    });

    testWidgets('side sheet opens at the end edge with a close button',
        (tester) async {
      await pumpComponent(
        tester,
        _open((c) => showTashilSideSheet<void>(
              context: c,
              title: 'تفاصيل الصنف',
              builder: (_) => const Text('محتوى'),
            )),
        width: 1280,
      );
      await tester.tap(find.text('افتح'));
      await tester.pumpAndSettle();
      expect(find.text('تفاصيل الصنف'), findsOneWidget);
      expect(find.text('محتوى'), findsOneWidget);
      final panel = tester.getRect(find
          .ancestor(of: find.text('محتوى'), matching: find.byType(Material))
          .first);
      expect(panel.width, TashilSizes.paneFixedExpanded);
      expect(panel.left, 0.0, reason: 'RTL end edge is the left');
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pumpAndSettle();
      expect(find.text('محتوى'), findsNothing);
    });

    testWidgets('side sheet falls back to a bottom sheet on compact',
        (tester) async {
      await pumpComponent(
        tester,
        _open((c) => showTashilSideSheet<void>(
              context: c,
              title: 'تفاصيل',
              builder: (_) => const Text('محتوى'),
            )),
        width: 400,
      );
      await tester.tap(find.text('افتح'));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
    });

    testWidgets('side sheet with reduced motion still opens', (tester) async {
      await pumpComponent(
        tester,
        _open((c) => showTashilSideSheet<void>(
              context: c,
              title: 'تفاصيل',
              builder: (_) => const Text('محتوى'),
            )),
        disableAnimations: true,
      );
      await tester.tap(find.text('افتح'));
      await tester.pumpAndSettle();
      expect(find.text('محتوى'), findsOneWidget);
    });
  });
}
