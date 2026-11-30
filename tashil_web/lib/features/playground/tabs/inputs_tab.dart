import 'package:flutter/material.dart';

import '../../../core/design/components/tashil_card.dart';
import '../../../core/design/components/tashil_date_field.dart';
import '../../../core/design/components/tashil_search_field.dart';
import '../../../core/design/components/tashil_text_field.dart';
import '../../../core/design/tokens.dart';
import 'playground_widgets.dart';

/// Phase 1 shared components: text fields, search, date field and cards.
class InputsTab extends StatefulWidget {
  const InputsTab({super.key});

  @override
  State<InputsTab> createState() => _InputsTabState();
}

class _InputsTabState extends State<InputsTab> {
  final _formKey = GlobalKey<FormState>();
  DateTime? _date = DateTime(2026, 3, 15);
  String _lastSearch = '—';
  int _tapped = 0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PlaygroundPage(
      children: [
        PlaygroundSection(
          title: 'TashilTextField + TashilFormColumn',
          caption: 'Outlined بتسمية دايمًا. الخطأ بيحل محل النص المساعد '
              'ومعاه أيقونة. المطلوب بنجمة. من 600dp الفورم 560dp بالكتير.',
          child: Form(
            key: _formKey,
            child: TashilFormColumn(
              children: [
                const TashilRequiredFieldsNote(),
                TashilTextField(
                  label: 'اسم الصنف',
                  required: true,
                  helper: 'زي ما بيظهر على الفاتورة',
                  validator: (v) =>
                      (v ?? '').trim().isEmpty ? 'اكتب اسم الصنف' : null,
                ),
                const TashilTextField(
                  label: 'السعر',
                  suffixText: 'ج.م',
                  keyboardType: TextInputType.number,
                  normalizeDigits: true,
                  helper: 'بيقبل أرقام عربي وبيحوّلها',
                ),
                const TashilTextField(
                  label: 'كود الصنف',
                  readOnly: true,
                  initialValue: 'SKU-10042',
                ),
                const TashilTextField(
                  label: 'ملاحظات',
                  maxLines: 4,
                  hint: 'لحد 4 سطور',
                ),
                const TashilTextField(
                  label: 'الباركود',
                  errorText: 'الباركود لازم يكون 13 رقم',
                  initialValue: '12345',
                ),
                const TashilTextField(
                  label: 'غير منطبق دلوقتي',
                  enabled: false,
                ),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: FilledButton(
                    onPressed: () => _formKey.currentState!.validate(),
                    child: const Text('تحقق'),
                  ),
                ),
              ],
            ),
          ),
        ),
        PlaygroundSection(
          title: 'TashilSearchField',
          caption: 'Enter بيشغّل البحث (قارئ الباركود). آخر بحث: $_lastSearch',
          child: TashilFormColumn(
            children: [
              TashilSearchField(
                hintText: 'ابحث بالاسم أو الباركود',
                onSubmitted: (v) => setState(() => _lastSearch = v),
              ),
            ],
          ),
        ),
        PlaygroundSection(
          title: 'TashilDateField',
          caption: 'اكتب يوم/شهر/سنة (أرقام عربي بتتقبل) أو افتح التقويم. '
              'القيمة الحالية: ${_date == null ? '—' : TashilDateField.format(_date!)}',
          child: TashilFormColumn(
            children: [
              TashilDateField(
                label: 'من تاريخ',
                value: _date,
                firstDate: DateTime(2020),
                lastDate: DateTime(2030, 12, 31),
                onChanged: (d) => setState(() => _date = d),
              ),
            ],
          ),
        ),
        PlaygroundSection(
          title: 'TashilCard',
          caption: 'filled / outlined / elevated، 12dp و16dp. مع onTap بتبقى '
              'زرار كامل. ضغطات: $_tapped',
          child: Wrap(
            spacing: TashilSpacing.lg,
            runSpacing: TashilSpacing.lg,
            children: [
              for (final (name, variant) in [
                ('filled', TashilCardVariant.filled),
                ('outlined', TashilCardVariant.outlined),
                ('elevated', TashilCardVariant.elevated),
              ])
                SizedBox(
                  width: 260,
                  child: TashilCard(
                    variant: variant,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(name, style: theme.textTheme.titleMedium),
                        const SizedBox(height: TashilSpacing.sm),
                        Text('محتوى البطاقة',
                            style: theme.textTheme.bodyMedium),
                      ],
                    ),
                  ),
                ),
              SizedBox(
                width: 260,
                child: TashilCard(
                  onTap: () => setState(() => _tapped++),
                  semanticsLabel: 'بطاقة قابلة للضغط',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('قابلة للضغط', style: theme.textTheme.titleMedium),
                      const SizedBox(height: TashilSpacing.sm),
                      Text('اضغط على أي مكان',
                          style: theme.textTheme.bodyMedium),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
