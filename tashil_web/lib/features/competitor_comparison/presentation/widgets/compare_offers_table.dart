import 'package:flutter/material.dart';

import '../../../../core/design/components/tashil_data_table.dart';
import '../../../../core/design/components/tashil_states.dart';
import '../../../../core/design/components/tashil_status_tag.dart';
import '../../../../core/design/typography.dart';
import '../../domain/unit_index_models.dart';
import 'compare_index_tables.dart';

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
      density: TashilTableDensity.compact,
      columnSpacing: compareTableColumnSpacing,
      horizontalMargin: compareTableMargin,
      rowMaxHeight: compareRowMaxHeight,
      columns: [
        TashilTableCells.column('الصنف'),
        TashilTableCells.column('النوع'),
        TashilTableCells.column('الحجم'),
        TashilTableCells.column('المباع', numeric: true, tooltip: 'الكمية المباعة'),
        TashilTableCells.column('السعر', numeric: true, tooltip: 'سعر العبوة وسعر الوحدة والخصم عن العبوة الفردية'),
        TashilTableCells.column('في المؤشر'),
      ],
      rows: [
        for (final o in offers)
          DataRow(
            key: ValueKey('compare_offer_${o.barcode}'),
            cells: [
              TashilTableCells.text(
                o.name.isEmpty ? o.barcode : o.name,
                maxWidth: compareNameMaxWidth,
                below: o.category.isEmpty ? null : _Muted(o.category),
              ),
              TashilTableCells.text(compareKindLabel(o.kind)),
              TashilTableCells.text(o.size.isEmpty ? compareNoValue : o.size, maxWidth: 140),
              TashilTableCells.number(compareQtyText(o.units)),
              _priceCell(o, unitOf[o.barcode] ?? ''),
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

  /// Pack price, then price per kg / L, then the discount against the single pack.
  DataCell _priceCell(UnitIndexOffer o, String unit) => DataCell(
        Builder(builder: (context) {
          final base = DefaultTextStyle.of(context).style;
          final style = TashilType.tabular(base);
          final muted = style.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Text(comparePriceText(o.packPrice), maxLines: 1, softWrap: false, style: style),
              if (o.unitPrice != null) Text(compareUnitPriceText(o.unitPrice, unit), maxLines: 1, softWrap: false, style: muted),
              if (o.discountPct != null)
                Text('خصم ${comparePctText(o.discountPct)}', maxLines: 1, softWrap: false, style: muted),
            ],
          );
        }),
      );
}

class _Muted extends StatelessWidget {
  const _Muted(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
      );
}
