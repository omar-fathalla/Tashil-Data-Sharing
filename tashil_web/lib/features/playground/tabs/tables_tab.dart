import 'package:flutter/material.dart';

import '../../../core/design/components/tashil_data_table.dart';
import '../../../core/design/components/tashil_money_text.dart';
import '../../../core/design/components/tashil_states.dart';
import '../../../core/design/components/tashil_status_tag.dart';
import '../../../core/design/tokens.dart';
import 'playground_widgets.dart';

/// Phase 1 shared components: report table, data cells and money text.
class TablesTab extends StatefulWidget {
  const TablesTab({super.key});

  @override
  State<TablesTab> createState() => _TablesTabState();
}

class _TablesTabState extends State<TablesTab> {
  bool _ascending = false;
  bool _compact = false;

  static const _rows = <(String, double, double, TashilStatusTone, String)>[
    ('زيت عباد الشمس 1 لتر', 125400, 18, TashilStatusTone.success, 'متوفر'),
    ('سكر أبيض 1 كجم', 98200.5, 7, TashilStatusTone.warning, 'تحت الحد'),
    ('أرز مصري 5 كجم', -4300, 0, TashilStatusTone.error, 'نفد'),
    ('شاي 100 كيس', 22150, 42, TashilStatusTone.success, 'متوفر'),
  ];

  @override
  Widget build(BuildContext context) {
    final sorted = [
      ..._rows
    ]..sort((a, b) => _ascending ? a.$2.compareTo(b.$2) : b.$2.compareTo(a.$2));
    return PlaygroundPage(
      children: [
        PlaygroundSection(
          title: 'TashilDataTable + TashilTableCells',
          caption: 'للتقارير بس، في scroll أفقي. الأرقام جدولية ومابتلفش، '
              'والخسارة بعلامة − (واللون زيادة). الترتيب بالضغط على الإيراد.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('كثافة مدمجة (36dp)'),
                value: _compact,
                onChanged: (v) => setState(() => _compact = v),
              ),
              TashilDataTable(
                title: 'مبيعات الأسبوع',
                subtitle: 'بالجنيه المصري',
                density: _compact
                    ? TashilTableDensity.compact
                    : TashilTableDensity.comfortable,
                sortColumnIndex: 1,
                sortAscending: _ascending,
                columns: [
                  TashilTableCells.column('الصنف'),
                  TashilTableCells.column(
                    'الإيراد',
                    numeric: true,
                    onSort: (_, asc) => setState(() => _ascending = asc),
                  ),
                  TashilTableCells.column('الكمية', numeric: true),
                  TashilTableCells.column('الحالة'),
                ],
                rows: [
                  for (final r in sorted)
                    DataRow(cells: [
                      TashilTableCells.text(r.$1),
                      TashilTableCells.money(r.$2, negativeIsError: true),
                      TashilTableCells.number('${r.$3}'),
                      TashilTableCells.status(r.$5, tone: r.$4),
                    ]),
                ],
              ),
            ],
          ),
        ),
        PlaygroundSection(
          title: 'حالة فاضي / تحميل',
          caption: 'اختيارية: من غيرها الجدول الفاضي بيعرض الهيدر زي ما كان.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TashilDataTable(
                title: 'مرتجعات',
                columns: [TashilTableCells.column('الصنف')],
                rows: const [],
                emptyState: const TashilEmptyState(
                  title: 'مفيش مرتجعات',
                  message: 'أي مرتجع جديد هيظهر هنا.',
                ),
              ),
              const SizedBox(height: TashilSpacing.lg),
              TashilDataTable(
                title: 'جاري التحميل',
                isLoading: true,
                columns: [TashilTableCells.column('الصنف')],
                rows: const [],
              ),
            ],
          ),
        ),
        PlaygroundSection(
          title: 'TashilMoneyText',
          caption: 'مبلغ بأرقام جدولية على سطر واحد. من القروش: '
              'TashilMoneyText.fromPiastres.',
          child: Wrap(
            spacing: TashilSpacing.xl,
            runSpacing: TashilSpacing.md,
            children: [
              const TashilMoneyText(14500),
              const TashilMoneyText(14500.5, showDecimals: true),
              const TashilMoneyText(-2500, negativeIsError: true),
              const TashilMoneyText(2500000, display: TashilMoneyStyle.compact),
              TashilMoneyText.fromPiastres(1234550),
            ],
          ),
        ),
      ],
    );
  }
}
