import 'package:flutter/material.dart';

import '../../../core/design/components/tashil_banner.dart';
import '../../../core/design/components/tashil_dialogs.dart';
import '../../../core/design/components/tashil_sheets.dart';
import '../../../core/design/components/tashil_states.dart';
import '../../../core/design/components/tashil_status_tag.dart';
import '../../../core/design/tokens.dart';
import 'playground_widgets.dart';

/// Phase 1 shared components: dialogs, sheets, states and banners.
class OverlaysTab extends StatefulWidget {
  const OverlaysTab({super.key});

  @override
  State<OverlaysTab> createState() => _OverlaysTabState();
}

class _OverlaysTabState extends State<OverlaysTab> {
  String _last = '—';

  void _report(Object? v) => setState(() => _last = '$v');

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PlaygroundPage(
      children: [
        PlaygroundSection(
          title: 'حوارات',
          caption: 'آخر نتيجة: $_last. العرض الأقصى 560dp، الـ Esc بيقفل، '
              'وزرار التأكيد بيقول اللي هيحصل.',
          child: Wrap(
            spacing: TashilSpacing.md,
            runSpacing: TashilSpacing.sm,
            children: [
              FilledButton.tonal(
                onPressed: () async => _report(await showTashilConfirmDialog(
                  context,
                  title: 'إرسال الطلب',
                  message: 'هيتبعت الطلب للمورد وتقدر تتابعه من الصفحة.',
                  confirmLabel: 'إرسال الطلب',
                )),
                child: const Text('تأكيد'),
              ),
              FilledButton.tonal(
                onPressed: () async => _report(await showTashilConfirmDialog(
                  context,
                  title: 'حذف الملف',
                  message: 'مش هتقدر ترجّع الملف بعد الحذف.',
                  confirmLabel: 'احذف الملف',
                  danger: true,
                )),
                child: const Text('تأكيد خطر'),
              ),
              FilledButton.tonal(
                onPressed: () async =>
                    _report(await showTashilChoiceDialog<String>(
                  context,
                  title: 'طريقة الدفع',
                  selected: 'cash',
                  choices: const [
                    TashilChoice(value: 'cash', label: 'كاش'),
                    TashilChoice(
                        value: 'visa', label: 'فيزا', subtitle: 'بطاقة بنكية'),
                    TashilChoice(value: 'credit', label: 'آجل'),
                  ],
                )),
                child: const Text('اختيار'),
              ),
              FilledButton.tonal(
                onPressed: () async => _report(await TashilFormDialog.show(
                  context,
                  title: 'صنف جديد',
                  form: const SizedBox(
                    width: 360,
                    child: TextField(
                      decoration: InputDecoration(labelText: 'اسم الصنف'),
                    ),
                  ),
                  onSubmit: () async {
                    await Future<void>.delayed(const Duration(seconds: 1));
                    return true;
                  },
                )),
                child: const Text('فورم (حفظ ثانية)'),
              ),
            ],
          ),
        ),
        PlaygroundSection(
          title: 'أوراق',
          caption: 'Bottom sheet بعرض أقصى 640dp. الـ side sheet من اليسار '
              'في العربي من 600dp، وعلى الموبايل بيبقى bottom sheet.',
          child: Wrap(
            spacing: TashilSpacing.md,
            runSpacing: TashilSpacing.sm,
            children: [
              FilledButton.tonal(
                onPressed: () => showTashilBottomSheet<void>(
                  context: context,
                  title: 'فلاتر',
                  builder: (ctx) => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text('اختار الفلاتر اللي عايزها'),
                      const SizedBox(height: TashilSpacing.lg),
                      FilledButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        child: const Text('تطبيق'),
                      ),
                    ],
                  ),
                ),
                child: const Text('Bottom sheet'),
              ),
              FilledButton.tonal(
                onPressed: () => showTashilSideSheet<void>(
                  context: context,
                  title: 'تفاصيل الصنف',
                  builder: (_) => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (var i = 0; i < 12; i++)
                        Padding(
                          padding:
                              const EdgeInsets.only(bottom: TashilSpacing.md),
                          child: Text('بيان رقم ${i + 1}',
                              style: theme.textTheme.bodyLarge),
                        ),
                    ],
                  ),
                ),
                child: const Text('Side sheet'),
              ),
            ],
          ),
        ),
        PlaygroundSection(
          title: 'حالات',
          child: Wrap(
            spacing: TashilSpacing.lg,
            runSpacing: TashilSpacing.lg,
            children: [
              _Box(
                label: 'فاضي',
                child: TashilEmptyState(
                  title: 'مفيش بيانات',
                  message: 'ارفع ملف المبيعات عشان تبدأ',
                  action: FilledButton.tonal(
                      onPressed: () {}, child: const Text('رفع ملف')),
                ),
              ),
              _Box(
                label: 'خطأ',
                child: TashilErrorState(
                  title: 'تعذر تحميل البيانات',
                  message: 'اتأكد من الاتصال وجرّب تاني',
                  onRetry: () {},
                ),
              ),
              const _Box(
                label: 'تحميل',
                child: TashilLoadingState(message: 'جاري تحميل البيانات'),
              ),
              const _Box(
                label: 'Skeleton',
                child: Padding(
                  padding: EdgeInsets.all(TashilSpacing.xl),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TashilSkeleton(width: 120, height: 20),
                      SizedBox(height: TashilSpacing.sm),
                      TashilSkeleton(width: 220),
                      SizedBox(height: TashilSpacing.sm),
                      TashilSkeleton(width: 180),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        PlaygroundSection(
          title: 'TashilBanner',
          caption: 'حالة مستمرة على الصفحة (مش snackbar).',
          child: Column(
            children: [
              for (final tone in TashilStatusTone.values
                  .where((t) => t != TashilStatusTone.neutral)) ...[
                TashilBanner(
                  tone: tone,
                  title: switch (tone) {
                    TashilStatusTone.success => 'تم الرفع',
                    TashilStatusTone.warning => 'وضع غير متصل',
                    TashilStatusTone.error => 'تعذر الاتصال بالخادم',
                    _ => 'تحديث متاح',
                  },
                  message: 'الرسالة بتقول إيه اللي حصل وإيه المطلوب بعد كده.',
                  actionLabel: 'إعادة المحاولة',
                  onAction: () {},
                  onDismiss: () {},
                ),
                const SizedBox(height: TashilSpacing.md),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _Box extends StatelessWidget {
  const _Box({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: 300,
      height: 240,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border.all(color: scheme.outlineVariant),
          borderRadius: TashilRadius.mediumBorder,
        ),
        child: Stack(
          children: [
            Positioned.fill(child: child),
            PositionedDirectional(
              top: TashilSpacing.sm,
              start: TashilSpacing.md,
              child: Text(label, style: Theme.of(context).textTheme.labelSmall),
            ),
          ],
        ),
      ),
    );
  }
}
