import 'package:flutter/material.dart';

import '../../../core/design/components/tashil_button_group.dart';
import '../../../core/design/components/tashil_filter_chip_group.dart';
import '../../../core/design/components/tashil_status_tag.dart';
import '../../../core/design/tokens.dart';
import 'playground_widgets.dart';

/// Phase 1 shared components: button groups, filter chips, status tags.
class ComponentsTab extends StatefulWidget {
  const ComponentsTab({super.key});

  @override
  State<ComponentsTab> createState() => _ComponentsTabState();
}

class _ComponentsTabState extends State<ComponentsTab> {
  String _period = 'mtd';
  String _pillPeriod = 'mtd';
  String _view = 'cards';
  String _sizeXs = 'value';
  String _sizeMedium = 'value';
  String _five = 'q1';
  String _narrow = 'q1';
  bool _toggle = false;
  bool _loading = false;
  Set<String> _categories = {'drinks'};
  String _singleCategory = 'drinks';

  static const _periods = <TashilSegment<String>>[
    TashilSegment(value: 'today', label: 'اليوم'),
    TashilSegment(value: 'week', label: 'أسبوعي'),
    TashilSegment(value: 'mtd', label: 'الشهر الحالي'),
  ];

  static const _quarters = <TashilSegment<String>>[
    TashilSegment(value: 'q1', label: 'الربع الأول'),
    TashilSegment(value: 'q2', label: 'الربع الثاني'),
    TashilSegment(value: 'q3', label: 'الربع الثالث'),
    TashilSegment(value: 'q4', label: 'الربع الرابع'),
    TashilSegment(value: 'year', label: 'السنة'),
  ];

  static const _valueUnits = <TashilSegment<String>>[
    TashilSegment(value: 'value', label: 'قيمة'),
    TashilSegment(value: 'units', label: 'وحدات'),
  ];

  static const _categoryOptions = <TashilChipOption<String>>[
    TashilChipOption('drinks', 'مشروبات'),
    TashilChipOption('dairy', 'ألبان'),
    TashilChipOption('cleaning', 'منظفات'),
    TashilChipOption('oils', 'زيوت طعام'),
    TashilChipOption('snacks', 'وجبات خفيفة', icon: Icons.cookie_rounded),
    TashilChipOption('disabled', 'غير متاح', enabled: false),
  ];

  Widget _label(String text) => Padding(
        padding: const EdgeInsetsDirectional.only(bottom: TashilSpacing.xs),
        child: Text(text, style: Theme.of(context).textTheme.labelMedium),
      );

  @override
  Widget build(BuildContext context) {
    return PlaygroundPage(
      children: [
        PlaygroundSection(
          title: 'TashilConnectedButtonGroup',
          caption: 'بديل SegmentedButton: اختيار واحد من 2 إلى 5. '
              'الضغط والاختيار بيغيّروا الزوايا بـ fastSpatial. '
              'الشكل الافتراضي من الدليل (زوايا داخلية 8dp)، '
              'والتطبيق دلوقتي بيستخدم pill (قاعدة F1: كل عنصر 40dp دايري بالكامل).',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _label('connected (شكل الدليل)'),
              TashilConnectedButtonGroup<String>(
                segments: _periods,
                selected: _period,
                onChanged: (v) => setState(() => _period = v),
              ),
              const SizedBox(height: TashilSpacing.lg),
              _label('pill (اللي بيستخدمه التطبيق دلوقتي)'),
              TashilConnectedButtonGroup<String>(
                segments: _periods,
                selected: _pillPeriod,
                shape: TashilConnectedShape.pill,
                onChanged: (v) => setState(() => _pillPeriod = v),
              ),
              const SizedBox(height: TashilSpacing.lg),
              _label('أيقونات + بدون علامة الصح'),
              TashilConnectedButtonGroup<String>(
                segments: const [
                  TashilSegment(
                      value: 'cards',
                      label: 'كروت',
                      icon: Icons.view_agenda_rounded),
                  TashilSegment(
                      value: 'matrix',
                      label: 'مصفوفة',
                      icon: Icons.grid_view_rounded),
                ],
                selected: _view,
                showCheckmark: false,
                onChanged: (v) => setState(() => _view = v),
              ),
              const SizedBox(height: TashilSpacing.lg),
              _label('XS 32dp'),
              TashilConnectedButtonGroup<String>(
                size: TashilButtonSize.xs,
                segments: _valueUnits,
                selected: _sizeXs,
                onChanged: (v) => setState(() => _sizeXs = v),
              ),
              const SizedBox(height: TashilSpacing.lg),
              _label('M 56dp'),
              TashilConnectedButtonGroup<String>(
                size: TashilButtonSize.medium,
                segments: _valueUnits,
                selected: _sizeMedium,
                onChanged: (v) => setState(() => _sizeMedium = v),
              ),
              const SizedBox(height: TashilSpacing.lg),
              _label('5 اختيارات (آخر حد في الدليل) + اختيار معطّل'),
              TashilConnectedButtonGroup<String>(
                segments: [
                  ..._quarters.take(4),
                  const TashilSegment(
                      value: 'year', label: 'السنة', enabled: false),
                ],
                selected: _five,
                onChanged: (v) => setState(() => _five = v),
              ),
              const SizedBox(height: TashilSpacing.lg),
              _label(
                  'في مساحة ضيقة (240dp): بيلف لصف تاني بدل ما يعمل overflow'),
              SizedBox(
                width: 240,
                child: TashilConnectedButtonGroup<String>(
                  segments: _quarters,
                  selected: _narrow,
                  onChanged: (v) => setState(() => _narrow = v),
                ),
              ),
            ],
          ),
        ),
        PlaygroundSection(
          title: 'TashilButtonGroup (standard)',
          caption: 'أفعال مرتبطة في صف، 12dp بينهم. الزرار المضغوط بيتحوّل '
              'من pill لـ 8dp. مفيش قائمة overflow على compact (بيلف).',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TashilButtonGroup(items: [
                TashilButtonItem(
                    label: 'حفظ',
                    kind: TashilButtonKind.filled,
                    onPressed: () {}),
                TashilButtonItem(
                    label: 'تصدير',
                    icon: Icons.download_rounded,
                    onPressed: () {}),
                TashilButtonItem(
                    label: 'تحديث',
                    kind: TashilButtonKind.outlined,
                    icon: Icons.refresh_rounded,
                    onPressed: () {}),
                TashilButtonItem(
                    label: 'إلغاء',
                    kind: TashilButtonKind.text,
                    onPressed: () {}),
                TashilButtonItem(
                    label: 'حذف',
                    kind: TashilButtonKind.danger,
                    icon: Icons.delete_rounded,
                    onPressed: () {}),
              ]),
              const SizedBox(height: TashilSpacing.lg),
              TashilButtonGroup(items: [
                TashilButtonItem(
                  label: _toggle ? 'مفعّل' : 'غير مفعّل',
                  icon: Icons.filter_alt_rounded,
                  selected: _toggle,
                  onPressed: () => setState(() => _toggle = !_toggle),
                ),
                TashilButtonItem(
                  label: _loading ? 'جاري الرفع' : 'رفع ملف',
                  icon: Icons.upload_rounded,
                  isLoading: _loading,
                  onPressed: () {
                    setState(() => _loading = true);
                    Future<void>.delayed(const Duration(seconds: 2), () {
                      if (mounted) setState(() => _loading = false);
                    });
                  },
                ),
              ]),
              const SizedBox(height: TashilSpacing.lg),
              _label('XS و M'),
              TashilButtonGroup(size: TashilButtonSize.xs, items: [
                TashilButtonItem(label: 'صغير', onPressed: () {}),
                TashilButtonItem(label: 'صغير 2', onPressed: () {}),
              ]),
              const SizedBox(height: TashilSpacing.md),
              TashilButtonGroup(size: TashilButtonSize.medium, items: [
                TashilButtonItem(
                    label: 'كبير',
                    kind: TashilButtonKind.filled,
                    onPressed: () {}),
                TashilButtonItem(label: 'كبير 2', onPressed: () {}),
              ]),
            ],
          ),
        ),
        PlaygroundSection(
          title: 'TashilFilterChipGroup',
          caption: 'FilterChip فقط (ChoiceChip ممنوع). 8dp بين الشرايح، '
              'التسمية بتتقص من الحافة بدون fade، والمجموعة بتلف.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _label('اختيار متعدد'),
              TashilFilterChipGroup<String>(
                options: _categoryOptions,
                selected: _categories,
                onChanged: (v) => setState(() => _categories = v),
              ),
              const SizedBox(height: TashilSpacing.lg),
              _label('اختيار واحد (لما الاختيارات أكتر من 5)'),
              TashilFilterChipGroup<String>(
                options: _categoryOptions.take(5).toList(),
                selected: {_singleCategory},
                singleSelect: true,
                onChanged: (v) => setState(() => _singleCategory = v.first),
              ),
            ],
          ),
        ),
        const PlaygroundSection(
          title: 'TashilStatusTag',
          caption: 'حالة للعرض بس: مش بتتداس، فمش شريحة. pill من غير إطار. '
              'الألوان من TashilSemanticColors وتعدّي 4.5:1.',
          child: _StatusTags(),
        ),
      ],
    );
  }
}

class _StatusTags extends StatelessWidget {
  const _StatusTags();

  static const _labels = <TashilStatusTone, (String, IconData)>{
    TashilStatusTone.neutral: ('مسودة', Icons.edit_note_rounded),
    TashilStatusTone.success: ('متاح', Icons.check_circle_rounded),
    TashilStatusTone.warning: ('مخزون منخفض', Icons.warning_rounded),
    TashilStatusTone.info: ('جاري المراجعة', Icons.info_rounded),
    TashilStatusTone.error: ('نفاد', Icons.error_rounded),
  };

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final dense in [true, false]) ...[
          Wrap(
            spacing: TashilSpacing.sm,
            runSpacing: TashilSpacing.sm,
            children: [
              for (final e in _labels.entries)
                TashilStatusTag(label: e.value.$1, tone: e.key, dense: dense),
            ],
          ),
          const SizedBox(height: TashilSpacing.md),
        ],
        Wrap(
          spacing: TashilSpacing.sm,
          runSpacing: TashilSpacing.sm,
          children: [
            for (final e in _labels.entries)
              TashilStatusTag(
                label: e.value.$1,
                tone: e.key,
                icon: e.value.$2,
              ),
          ],
        ),
      ],
    );
  }
}
