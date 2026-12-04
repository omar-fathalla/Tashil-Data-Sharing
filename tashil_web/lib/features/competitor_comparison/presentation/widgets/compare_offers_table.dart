import 'package:flutter/material.dart';

import '../../../../core/design/components/tashil_data_table.dart';
import '../../../../core/design/components/tashil_states.dart';
import '../../../../core/design/components/tashil_status_tag.dart';
import '../../domain/unit_index_models.dart';

/// «العروض والشرنك» tab: Adeco multipacks / shrink packs (normalized and counted in the
/// index) and mixed bundles (shown here only), with the discount against the single pack.
class CompareOffersTable extends StatelessWidget {
  const CompareOffersTable({super.key, required this.report, required this.isLoading, this.emptyAction});

  final UnitIndexReport report;
  final bool isLoading;
  final Widget? emptyAction;

  @override
  Widget build(BuildContext context) {
    final offers = report.result.offers;
    final unitOf = {
      for (final c in report.result.categories)
        for (final s in c.skus) s.barcode: s.unit,
    };
    return TashilDataTable(
      key: const ValueKey('compare_offers_table'),
      title: 'العروض والشرنك',
      subtitle: isLoading
          ? 'جارٍ التحميل'
          : 'العبوات المضاعفة والشرنك بتتحسب في المؤشر بسعر الوحدة. العروض المجمّعة من أصناف مختلفة بتظهر هنا بس',
      semanticsLabel: 'جدول عروض أدكو',
      isLoading: isLoading,
      emptyState: TashilEmptyState(
        key: const ValueKey('compare_offers_empty'),
        icon: Icons.local_offer_rounded,
        title: 'مفيش عروض',
        message: 'مفيش عبوات مضاعفة أو عروض مجمّعة لأدكو في الفترة دي',
        action: emptyAction,
      ),
      columns: [
        TashilTableCells.column('الصنف'),
        TashilTableCells.column('التصنيف'),
        TashilTableCells.column('النوع'),
        TashilTableCells.column('الحجم'),
        TashilTableCells.column('الكمية المباعة', numeric: true),
        TashilTableCells.column('سعر العبوة', numeric: true),
        TashilTableCells.column('سعر الوحدة', numeric: true),
        TashilTableCells.column('سعر الوحدة للعبوة الفردية', numeric: true),
        TashilTableCells.column('الخصم', numeric: true),
        TashilTableCells.column('في المؤشر'),
      ],
      rows: [
        for (final o in offers)
          DataRow(
            key: ValueKey('compare_offer_${o.barcode}'),
            cells: [
              TashilTableCells.text(o.name.isEmpty ? o.barcode : o.name),
              TashilTableCells.text(o.category),
              TashilTableCells.text(compareKindLabel(o.kind)),
              TashilTableCells.text(o.size.isEmpty ? compareNoValue : o.size),
              TashilTableCells.number(compareQtyText(o.units)),
              TashilTableCells.number(comparePriceText(o.packPrice)),
              TashilTableCells.number(compareUnitPriceText(o.unitPrice, unitOf[o.barcode] ?? '')),
              TashilTableCells.number(compareUnitPriceText(o.singleUnitPrice, unitOf[o.barcode] ?? '')),
              TashilTableCells.number(comparePctText(o.discountPct)),
              o.inIndex
                  ? TashilTableCells.status('في المؤشر ${compareIndexText(o.index)}', tone: TashilStatusTone.success)
                  : TashilTableCells.status(
                      o.kind == 'bundle' ? 'في العروض بس' : compareStatusLabel(o.status),
                      tone: TashilStatusTone.neutral,
                    ),
            ],
          ),
      ],
    );
  }
}
