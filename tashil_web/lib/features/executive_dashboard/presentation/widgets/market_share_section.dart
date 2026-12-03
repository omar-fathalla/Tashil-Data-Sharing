import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals, visibleForTesting;
import 'package:flutter/material.dart';
import 'package:tashil_web/core/widgets/m3_chip_surface.dart';
import 'package:tashil_web/core/widgets/m3_section_title.dart';
import 'package:tashil_web/core/utils/arabic_plural.dart';
import 'package:tashil_web/core/widgets/m3_status_tag.dart';
import 'package:tashil_web/core/widgets/m3_tonal_surface.dart';
import 'package:flutter/rendering.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/theme/m3_shape.dart';
import '../../../../core/theme/m3_status_colors.dart';
import '../../../../core/widgets/app_icons.dart';
import '../../../../core/widgets/m3_equal_height_grid.dart';
import 'package:tashil_web/core/design/components/tashil_kpi_card.dart';
import '../../../../core/widgets/m3_table_surface.dart';
import '../../../cpfr_replenishment/domain/cpfr_models.dart';
import 'package:tashil_web/core/design/tokens.dart';
import 'package:tashil_web/core/design/components/tashil_card.dart';

/// Market Share + Sell In vs Sell Out overview, shown above the existing
/// Executive Dashboard sections.
///
/// Every number here comes from real backend data:
/// * Share per SKU / per Category: the executive summary
///   (`category_contributions` + `pareto_skus`, sourced from
///   `tashil_analytics.sell_out_facts`, own-brand vs other suppliers).
/// * Sell In vs Sell Out: the CPFR reconciliation report
///   (`sell_in_records` joined with `sell_out_facts`).
/// Pieces without a real data source render an honest empty state.
class MarketShareSection extends StatelessWidget {
  const MarketShareSection({
    super.key,
    required this.kpis,
    required this.cpfr,
    required this.cpfrLoading,
    this.cpfrError,
    required this.periodMonths,
    required this.year,
  });

  final ExecutiveKPIsModel kpis;
  final CPFRDashboardModel? cpfr;
  final bool cpfrLoading;
  final String? cpfrError;

  /// Months (1-12) covered by the selected period.
  final Set<int> periodMonths;
  final int year;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final wide = c.maxWidth >= 900;
        final months = _matchedMonths(cpfr, year, periodMonths);
        final sku = _SkuShareCard(kpis: kpis);
        final stock = _StockCard(
          cpfr: cpfr,
          loading: cpfrLoading,
          error: cpfrError,
          kpis: kpis,
        );
        final cat = _CategoryShareCard(kpis: kpis);
        final bars = _MonthlyBarsCard(
          months: months,
          loading: cpfrLoading && cpfr == null,
          error: cpfrError,
          fill: wide,
        );
        // F6: below 1600dp an even split leaves the 6-column stock table
        // cramped (~380dp at 1431), so row A gives it 7/12 of the width.
        final rowAFlex = c.maxWidth < 1600 ? const [5, 7] : const [1, 1];
        Widget row(
          Widget a,
          Widget b,
          Key key, {
          List<int> flex = const [1, 1],
        }) =>
            wide
                ? _EqualHeightRow(
                    key: key,
                    spacing: TashilSpacing.xl,
                    textDirection: Directionality.of(context),
                    flex: flex,
                    children: [a, b],
                  )
                : Column(
                    key: key,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [a, TashilGap.xl, b],
                  );
        return Column(
          key: const ValueKey('market_share_section'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Row A: share by SKU (start) + stock by SKU (end).
            row(sku, stock, const ValueKey('exec_row_a'), flex: rowAFlex),
            if (months.isNotEmpty) ...[
              TashilGap.xl,
              _SellInOutTiles(months: months, year: year),
            ],
            TashilGap.xl,
            // Row B: share by category (start) + monthly Sell-In vs Sell-Out (end).
            row(cat, bars, const ValueKey('exec_row_b')),
            // Standard 24dp section gap before the trend chart (was 32).
            TashilGap.xl,
          ],
        );
      },
    );
  }
}

/// Only months that have BOTH real Sell In and real Sell Out are compared.
List<ReconciliationMonthModel> _matchedMonths(
  CPFRDashboardModel? cpfr,
  int year,
  Set<int> periodMonths,
) =>
    (cpfr?.monthlyReconciliation ?? const <ReconciliationMonthModel>[])
        .where(
          (m) =>
              m.year == year &&
              periodMonths.contains(m.monthNum) &&
              m.hasActualSellOut &&
              m.sellInUnits > 0 &&
              m.sellOutUnits > 0,
        )
        .toList()
      ..sort((a, b) => a.monthNum.compareTo(b.monthNum));

String _fmtInt(num v) {
  final s = v.round().abs().toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return '${v < 0 ? '-' : ''}$b';
}

/// Signed unit count for RTL text: '+' / U+2212 MINUS SIGN stay on the left
/// of the digits ("−45,080", "+10,000") because the whole value sits in an
/// LRI…PDI isolate; a bare '-' in Arabic text renders as "45,080-".
@visibleForTesting
String formatSignedUnits(num v) {
  final sign = v > 0 ? '+' : (v < 0 ? '\u2212' : '');
  return '\u2066$sign${_fmtInt(v.abs())}\u2069';
}

/// Arabic month names (index = month number); the dashboard is Arabic-only.
const _monthsAr = [
  '',
  'يناير',
  'فبراير',
  'مارس',
  'أبريل',
  'مايو',
  'يونيو',
  'يوليو',
  'أغسطس',
  'سبتمبر',
  'أكتوبر',
  'نوفمبر',
  'ديسمبر',
];

String _monthAr(int n) => n >= 1 && n <= 12 ? _monthsAr[n] : '$n';

String _pct(double v) => '${v.toStringAsFixed(v >= 10 || v == 0 ? 0 : 1)}%';

/// Largest-remainder rounding so [shares] (non-negative weights) become
/// integer percents that always sum to 100 (or all zeros when empty).
@visibleForTesting
List<int> roundSharePercents(List<double> shares) {
  if (shares.isEmpty) return const [];
  final total = shares.fold<double>(0, (a, b) => a + b);
  if (total <= 0) return List<int>.filled(shares.length, 0);
  final exact = [for (final s in shares) s / total * 100.0];
  final floors = [for (final e in exact) e.floor()];
  var left = 100 - floors.fold<int>(0, (a, b) => a + b);
  final remainders = [
    for (var i = 0; i < exact.length; i++) exact[i] - floors[i],
  ];
  final order = List<int>.generate(exact.length, (i) => i)
    ..sort((a, b) {
      final byRemainder = remainders[b].compareTo(remainders[a]);
      if (byRemainder != 0) return byRemainder;
      return a.compareTo(b);
    });
  final out = List<int>.from(floors);
  for (var k = 0; k < left && k < order.length; k++) {
    out[order[k]] += 1;
  }
  return out;
}

/// SKU / own-other / competitor shares of [marketTotalRevenue], as integer
/// percents that sum to 100. Green («هذا الصنف») is the SKU's own share.
@visibleForTesting
({int self, int ownOther, int competitors}) skuSegmentPercents({
  required double skuRevenue,
  required double ownCategoryRevenue,
  required double marketTotalRevenue,
}) {
  if (marketTotalRevenue <= 0) {
    return (self: 0, ownOther: 0, competitors: 0);
  }
  final self = (skuRevenue / marketTotalRevenue).clamp(0.0, 1.0);
  final own = (ownCategoryRevenue / marketTotalRevenue).clamp(self, 1.0);
  final pcts = roundSharePercents([self, own - self, 1.0 - own]);
  return (self: pcts[0], ownOther: pcts[1], competitors: pcts[2]);
}

class _CardHeader extends StatelessWidget {
  const _CardHeader({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.count,
    this.unit = '',
    this.countLabel,
    this.badgeKey,
  });
  final IconData icon;
  final String title;
  final String subtitle;
  final int count;

  /// Count unit shown in the neutral tag, e.g. "أصناف" → "6 أصناف".
  final String unit;

  /// Optional count + Arabic counted noun (e.g. [countSku]: "6 أصناف",
  /// "86 صنفًا"); takes precedence over [unit].
  final String Function(int)? countLabel;
  final Key? badgeKey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 20.0, color: cs.onSurfaceVariant),
            TashilGap.sm,
            Flexible(
              child: M3SectionTitle(title, overflow: TextOverflow.ellipsis),
            ),
            TashilGap.sm,
            // Neutral count tag (not an error-red badge).
            M3StatusTag(
              key: badgeKey,
              label: countLabel != null
                  ? countLabel!(count)
                  : (unit.isEmpty ? '$count' : '$count $unit'),
              icon: AppIcons.filterList,
            ),
          ],
        ),
        TashilGap.xs,
        Text(
          subtitle,
          style: theme.textTheme.bodySmall?.copyWith(
            color: cs.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _EmptyNote extends StatelessWidget {
  const _EmptyNote(this.text, {this.keyName});
  final String text;
  final String? keyName;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      key: keyName == null ? null : ValueKey<String>(keyName!),
      padding: TashilInsets.allXxl,
      child: Column(
        children: [
          Icon(
            AppIcons.empty,
            size: 32.0,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          TashilGap.lg,
          Text(
            text,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend(this.items);
  final List<(Color, String)> items;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Wrap(
      spacing: TashilSpacing.md,
      runSpacing: TashilSpacing.xs,
      children: [
        for (final (c, l) in items)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              M3TonalSurface(
                color: c,
                borderRadius: M3Shape.radiusXs,
                width: 10.0,
                height: 10.0,
                child: const SizedBox.shrink(),
              ),
              TashilGap.xs,
              Text(l, style: theme.textTheme.labelSmall),
            ],
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Share per SKU: each top own SKU's share of its category's market revenue,
// split into this SKU / our other SKUs in the category / competitors.
// ---------------------------------------------------------------------------
class _SkuShareCard extends StatelessWidget {
  const _SkuShareCard({required this.kpis});
  final ExecutiveKPIsModel kpis;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final cats = {for (final c in kpis.categoryContributions) c.category: c};
    final rows = <({
      ParetoSkuItemModel sku,
      int self,
      int ownOther,
      int comp,
    })>[];
    final skus = [...kpis.paretoSkus]
      ..sort((a, b) => b.totalRevenue.compareTo(a.totalRevenue));
    for (final s in skus) {
      final c = cats[s.category];
      if (c == null || c.marketTotalRevenue <= 0) continue;
      final pct = skuSegmentPercents(
        skuRevenue: s.totalRevenue,
        ownCategoryRevenue: c.totalRevenue,
        marketTotalRevenue: c.marketTotalRevenue,
      );
      rows.add((
        sku: s,
        self: pct.self,
        ownOther: pct.ownOther,
        comp: pct.competitors,
      ));
      if (rows.length == 6) break;
    }
    return TashilCard.outlined(key: const ValueKey('share_per_sku_card'), padding: TashilInsets.allXl, child: _FillColumn(
          textDirection: Directionality.of(context),
          children: [
            _CardHeader(
              icon: AppIcons.analytics,
              title: 'الحصة حسب الصنف',
              subtitle: 'حصة أهم الأصناف من مبيعات الفئة',
              count: rows.length,
              countLabel: countSku,
              badgeKey: const ValueKey('share_per_sku_badge'),
            ),
            TashilGap.lg,
            _Legend([
              (cs.primary, 'هذا الصنف'),
              (cs.tertiaryContainer, 'أصنافنا الأخرى'),
              (cs.surfaceContainerHighest, 'المنافسون'),
            ]),
            TashilGap.lg,
            if (rows.isEmpty)
              const _EmptyNote(
                'لا توجد بيانات حصة للأصناف في هذه الفترة',
                keyName: 'share_per_sku_empty',
              )
            else
              _GrowingColumn(
                children: [
                  for (var i = 0; i < rows.length; i++)
                    _SkuRow(
                      title: Tooltip(
                        message: rows[i].sku.skuName,
                        child: Text(
                          rows[i].sku.skuName,
                          maxLines: 3,
                          overflow: TextOverflow.clip,
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: cs.onSurface,
                          ),
                        ),
                      ),
                      category: Text(
                        rows[i].sku.category,
                        maxLines: 3,
                        overflow: TextOverflow.clip,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      bar: _SkuShareStackedBar(
                        key: ValueKey('sku_share_bar_$i'),
                        selfPct: rows[i].self,
                        ownOtherPct: rows[i].ownOther,
                        competitorsPct: rows[i].comp,
                      ),
                    ),
                ],
              ),
          ],
        ));
  }
}

/// Stacked share bar: every non-zero segment keeps a visible «N%» label.
/// Wide segments paint the label inside the fill; narrow ones get a callout
/// beside the bar so green «هذا الصنف» is never clipped away.
class _SkuShareStackedBar extends StatelessWidget {
  const _SkuShareStackedBar({
    super.key,
    required this.selfPct,
    required this.ownOtherPct,
    required this.competitorsPct,
  });

  final int selfPct;
  final int ownOtherPct;
  final int competitorsPct;

  /// Minimum paint width before an in-segment label is readable.
  static const double minInsideWidth = 28.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final segs = <({int pct, Color bg, Color fg, String key})>[
      (pct: selfPct, bg: cs.primary, fg: cs.onPrimary, key: 'self'),
      (
        pct: ownOtherPct,
        bg: cs.tertiaryContainer,
        fg: cs.onTertiaryContainer,
        key: 'own_other',
      ),
      (
        pct: competitorsPct,
        bg: cs.surfaceContainerHighest,
        fg: cs.onSurfaceVariant,
        key: 'competitors',
      ),
    ].where((s) => s.pct > 0).toList();

    if (segs.isEmpty) return const SizedBox.shrink();

    return LayoutBuilder(
      builder: (context, constraints) {
        final labelStyle = theme.textTheme.labelSmall;
        // Reserve space for side callouts before measuring segment widths so
        // the in-bar vs outside decision matches the painted bar.
        const calloutSlot = 52.0;
        final maybeNarrow = segs.any(
          (s) => constraints.maxWidth * s.pct / 100.0 < minInsideWidth,
        );
        final barW = maybeNarrow
            ? math.max(0.0, constraints.maxWidth - calloutSlot)
            : constraints.maxWidth;
        final narrowKeys = {
          for (final s in segs)
            if (barW * s.pct / 100.0 < minInsideWidth) s.key,
        };
        final needsOutside = narrowKeys.isNotEmpty;

        final fill = ClipRRect(
          borderRadius: M3Shape.radiusSm,
          child: Row(
            children: [
              for (final s in segs)
                Expanded(
                  flex: s.pct,
                  child: ColoredBox(
                    color: s.bg,
                    child: Align(
                      alignment: Alignment.center,
                      child: !narrowKeys.contains(s.key)
                          ? Text(
                              '${s.pct}%',
                              key: ValueKey('sku_share_pct_${s.key}_in'),
                              maxLines: 1,
                              softWrap: false,
                              overflow: TextOverflow.visible,
                              style: labelStyle?.copyWith(color: s.fg),
                            )
                          : null,
                    ),
                  ),
                ),
            ],
          ),
        );

        if (!needsOutside) return fill;

        final callouts = [
          for (final s in segs)
            if (narrowKeys.contains(s.key))
              Text(
                '${s.pct}%',
                key: ValueKey('sku_share_pct_${s.key}_out'),
                maxLines: 1,
                softWrap: false,
                style: labelStyle?.copyWith(
                  color: s.bg,
                  fontWeight: FontWeight.w700,
                ),
              ),
        ];

        return Row(
          children: [
            Expanded(child: fill),
            const SizedBox(width: TashilSpacing.xs),
            SizedBox(
              width: calloutSlot - 4,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < callouts.length; i++) ...[
                      if (i > 0) const SizedBox(width: TashilSpacing.xs),
                      callouts[i],
                    ],
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Share per Category: our share of each category's total market revenue.
// ---------------------------------------------------------------------------
class _CategoryShareCard extends StatelessWidget {
  const _CategoryShareCard({required this.kpis});
  final ExecutiveKPIsModel kpis;

  @override
  Widget build(BuildContext context) {
    final cats = kpis.categoryContributions
        .where((c) => c.marketTotalRevenue > 0)
        .toList()
      ..sort((a, b) => b.totalRevenue.compareTo(a.totalRevenue));
    final top = cats.take(4).toList();
    return TashilCard.outlined(key: const ValueKey('share_per_category_card'), padding: TashilInsets.allXl, child: _FillColumn(
          textDirection: Directionality.of(context),
          children: [
            _CardHeader(
              icon: AppIcons.donutChart,
              title: 'الحصة حسب الفئة',
              subtitle: 'حصتنا في كل فئة',
              count: top.length,
              unit: 'فئات',
              badgeKey: const ValueKey('share_per_category_badge'),
            ),
            TashilGap.lg,
            if (top.isEmpty)
              const _EmptyNote(
                'لا توجد بيانات للفئات في هذه الفترة',
                keyName: 'share_per_category_empty',
              )
            else
              _GrowingGrid(
                spacing: TashilSpacing.md,
                twoColumnMinWidth: 420.0,
                textDirection: Directionality.of(context),
                children: [for (final cat in top) _CategoryTile(cat: cat)],
              ),
          ],
        ));
  }
}

class _CategoryTile extends StatelessWidget {
  const _CategoryTile({required this.cat});
  final CategoryContributionModel cat;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final acc = M3StatusColors.of(context).accents;
    final ours = cat.tenantCategorySharePct.clamp(0.0, 100.0);
    final competitors = <Widget>[
      if (cat.topCompetitors.isEmpty)
        Text(
          'المنافسون ${_pct(100.0 - ours)}',
          style: theme.textTheme.labelSmall?.copyWith(
            color: cs.onSurfaceVariant,
          ),
        )
      else
        for (final (i, c) in cat.topCompetitors.take(3).indexed)
          Row(
            key: ValueKey('category_competitor_${cat.category}_$i'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 5.0),
                child: CircleAvatar(
                  radius: 4.0,
                  backgroundColor: _competitorShade(
                    acc,
                    Theme.of(context).colorScheme,
                    i,
                  ),
                ),
              ),
              const SizedBox(width: TashilSpacing.xs),
              Expanded(
                child: Text(
                  c.name,
                  maxLines: 3,
                  overflow: TextOverflow.clip,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ),
              Text(_pct(c.sharePct), style: theme.textTheme.labelSmall),
            ],
          ),
    ];
    return Card.filled(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: TashilInsets.allXl,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              cat.category,
              key: ValueKey('category_tile_name_${cat.category}'),
              maxLines: 3,
              overflow: TextOverflow.clip,
              style: theme.textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.w500,
              ),
            ),
            TashilGap.xs,
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 64,
                  height: 64,
                  child: _Donut(
                    key: ValueKey('category_donut_${cat.category}'),
                    value: ours / 100.0,
                    label: _pct(ours),
                  ),
                ),
                const SizedBox(width: TashilSpacing.lg),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (cat.tenantRank > 0)
                        Text(
                          'المرتبة ${cat.tenantRank}${cat.supplierCount > 0 ? ' من ${cat.supplierCount}' : ''}',
                          key: ValueKey('category_rank_${cat.category}'),
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: cat.tenantRank == 1
                                ? acc.tealDeep
                                : cs.onSurface,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      TashilGap.xs,
                      _CompetitorBar(cat: cat, ours: ours),
                    ],
                  ),
                ),
              ],
            ),
            TashilGap.xs,
            ...competitors,
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Sell In vs Sell Out (CPFR reconciliation report).
// ---------------------------------------------------------------------------
class _SellInOutTiles extends StatelessWidget {
  const _SellInOutTiles({required this.months, required this.year});
  final List<ReconciliationMonthModel> months;
  final int year;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final sellIn = months.fold<int>(0, (a, m) => a + m.sellInUnits);
    final sellOut = months.fold<int>(0, (a, m) => a + m.sellOutUnits);
    final net = sellIn - sellOut;
    final through = sellIn > 0 ? sellOut / sellIn * 100.0 : 0.0;
    final acc = M3StatusColors.of(context).accents;
    final cs = theme.colorScheme;
    final monthLabel = months.map((m) => _monthAr(m.monthNum)).join('، ');

    final tiles = [
      TashilKpiCard(
        key: const ValueKey('kpi_card_exec_sellin'),
        title: '\u2068Sell-In\u2069',
        value: _fmtInt(sellIn),
        detail: 'وحدة',
        icon: AppIcons.sellIn,
        iconColor: cs.primary,
      ),
      TashilKpiCard(
        key: const ValueKey('kpi_card_exec_cpfr_sellout'),
        title: '\u2068Sell-Out\u2069',
        value: _fmtInt(sellOut),
        detail: 'وحدة',
        icon: AppIcons.units,
        iconColor: cs.tertiary,
      ),
      TashilKpiCard(
        key: const ValueKey('kpi_net_accumulation'),
        title: 'تراكم المخزون',
        value: formatSignedUnits(net),
        detail: 'وحدة',
        icon: AppIcons.cpfr,
        iconColor: acc.cautionStrong,
      ),
      TashilKpiCard(
        key: const ValueKey('kpi_sell_through'),
        title: 'نسبة التصريف',
        value: _pct(through),
        detail: 'Sell-Out من Sell-In',
        icon: AppIcons.discount,
        iconColor: acc.tealBase,
      ),
    ];

    return Column(
      key: const ValueKey('sell_in_vs_out_section'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const M3SectionTitle('\u2068Sell-In\u2069 مقابل \u2068Sell-Out\u2069'),
        Text(
          'الأصناف والشهور المتطابقة: $monthLabel $year',
          style: theme.textTheme.bodySmall?.copyWith(
            color: cs.onSurfaceVariant,
          ),
        ),
        TashilGap.lg,
        LayoutBuilder(
          builder: (context, c) {
            // Same 960/580 breakpoints as Sell-Out / the Dashboard KPI row.
            final columns = c.maxWidth >= 960 ? 4 : (c.maxWidth >= 580 ? 2 : 1);
            return M3EqualHeightGrid(
              key: const ValueKey('exec_sellinout_kpi_grid'),
              columns: columns,
              spacing: TashilSpacing.lg,
              runSpacing: TashilSpacing.lg,
              children: tiles,
            );
          },
        ),
      ],
    );
  }
}

class _StockCard extends StatelessWidget {
  const _StockCard({
    required this.cpfr,
    required this.loading,
    required this.error,
    required this.kpis,
  });
  final CPFRDashboardModel? cpfr;
  final bool loading;
  final String? error;
  final ExecutiveKPIsModel kpis;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    // SKU category: from the executive Pareto SKUs (barcode / item code).
    final catBy = <String, String>{
      for (final p in kpis.paretoSkus) ...{
        if (p.barcode.isNotEmpty) p.barcode: p.category,
        if (p.itemCode.isNotEmpty) p.itemCode: p.category,
      },
    };
    // Aggregate per SKU (the report can list a SKU per branch/region).
    final bySku = <String,
        ({
      String name,
      String category,
      int sIn,
      int sOut,
      int stock,
      String status,
    })>{};
    for (final i
        in cpfr?.inventoryAndPoItems ?? const <SKUBranchInventoryModel>[]) {
      final k = i.barcode.isNotEmpty ? i.barcode : i.itemCode;
      final p = bySku[k];
      bySku[k] = (
        name: i.skuName,
        category: catBy[i.barcode] ?? catBy[i.itemCode] ?? i.departmentAr,
        sIn: (p?.sIn ?? 0) + i.sellInUnits,
        sOut: (p?.sOut ?? 0) + i.sellOutUnits,
        stock: (p?.stock ?? 0) + i.estimatedStockUnits,
        status: _worse(p?.status, i.stockStatus),
      );
    }
    final rows = bySku.values.where((r) => r.sIn > 0).toList()
      ..sort((a, b) => b.sIn.compareTo(a.sIn));
    final top = rows.take(8).toList();
    final label = theme.textTheme.labelSmall?.copyWith(
      color: cs.onSurfaceVariant,
      fontWeight: FontWeight.w500,
    );
    final cell = theme.textTheme.bodySmall?.copyWith(
      color: cs.onSurface,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    // F2: numeric cells and their headings share one alignment (centred,
    // the owner's table rule) and the same 4dp horizontal padding, so each
    // heading sits exactly over its numbers at any column width.
    const numPad = EdgeInsets.symmetric(horizontal: TashilSpacing.xs);
    Widget num(String v) => Padding(
          padding: numPad,
          child: Text(
            v,
            style: cell,
            textAlign: TextAlign.center,
            maxLines: 3,
            overflow: TextOverflow.clip,
          ),
        );
    return Card.outlined(
      key: const ValueKey('stock_per_sku_table'),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: TashilInsets.allXl,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _CardHeader(
              icon: AppIcons.units,
              title: 'المخزون حسب الصنف',
              subtitle: 'منذ بداية العام (وحدة) · الحالة من تقرير CPFR',
              count: top.length,
              countLabel: countSku,
              badgeKey: const ValueKey('stock_per_sku_badge'),
            ),
            TashilGap.lg,
            if (loading && cpfr == null)
              const LinearProgressIndicator(year2023: false)
            else if (cpfr == null && error != null)
              const _EmptyNote(
                'تعذّر تحميل بيانات المخزون',
                keyName: 'stock_per_sku_empty',
              )
            else if (top.isEmpty)
              const _EmptyNote(
                'لا توجد بيانات مخزون لهذه الفترة',
                keyName: 'stock_per_sku_empty',
              )
            else
              // Sell-Out / Errors symmetry: full-width table on a tonal
              // surface so rows stay readable at wide shells; status cells
              // keep a 4dp start-edge strip matching the chip colour.
              Container(
                key: const ValueKey('stock_table_tonal_surface'),
                width: double.infinity,
                decoration: BoxDecoration(
                  color: M3TableSurface.color(cs),
                  borderRadius: M3Shape.radiusLg,
                  border: Border.all(
                    color: cs.outlineVariant.withValues(alpha: 0.5),
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                padding: const EdgeInsets.symmetric(
                  horizontal: TashilSpacing.sm,
                  vertical: TashilSpacing.sm,
                ),
                child: Table(
                  columnWidths: const {
                    // SKU names get the most room (up to 3 lines + tooltip).
                    // Status uses flex, not IntrinsicColumnWidth, so the 6
                    // columns fit the live 1280+sidebar table width (~500–900dp)
                    // without a horizontal scroll.
                    0: FlexColumnWidth(3.6),
                    1: FlexColumnWidth(1.1),
                    2: FlexColumnWidth(1.1),
                    3: FlexColumnWidth(1.1),
                    4: FlexColumnWidth(1.4),
                    5: FlexColumnWidth(2.0),
                  },
                  defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                  children: [
                    TableRow(
                      children: [
                        for (final (i, h) in const [
                          'الصنف',
                          'Sell-In',
                          'Sell-Out',
                          'الفرق',
                          'نسبة التصريف',
                          'الحالة',
                        ].indexed)
                          // Headers and cells centered in every column
                          // (including الصنف), wrap ≤3.
                          Padding(
                            padding: const EdgeInsets.only(
                              left: TashilSpacing.xs,
                              right: TashilSpacing.xs,
                              bottom: TashilSpacing.sm,
                            ),
                            child: Text(
                              h,
                              key: ValueKey('stock_head_$i'),
                              style: label,
                              maxLines: 2,
                              textAlign: TextAlign.center,
                            ),
                          ),
                      ],
                    ),
                    for (final (rowIndex, r) in top.indexed)
                      TableRow(
                        decoration: ShapeDecoration(
                          shape: Border(
                            top: BorderSide(color: cs.outlineVariant),
                          ),
                        ),
                        children: [
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: TashilSpacing.sm,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Tooltip(
                                  message: r.name,
                                  child: Text(
                                    r.name,
                                    key: const ValueKey('stock_sku_name'),
                                    maxLines: 3,
                                    overflow: TextOverflow.clip,
                                    textAlign: TextAlign.center,
                                    style: theme.textTheme.titleSmall?.copyWith(
                                      color: cs.onSurface,
                                    ),
                                  ),
                                ),
                                if (r.category.isNotEmpty)
                                  Text(
                                    r.category,
                                    maxLines: 3,
                                    overflow: TextOverflow.clip,
                                    textAlign: TextAlign.center,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: cs.onSurfaceVariant,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          num(_fmtInt(r.sIn)),
                          num(_fmtInt(r.sOut)),
                          num(formatSignedUnits(r.sIn - r.sOut)),
                          num(_pct(r.sIn > 0 ? r.sOut / r.sIn * 100.0 : 0.0)),
                          Padding(
                            padding: numPad,
                            child: Align(
                              alignment: Alignment.center,
                              child: _StatusChip(
                                key: ValueKey('stock_row_status_strip_$rowIndex'),
                                status: r.status,
                                showTonalStrip: true,
                              ),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  static const _rank = {
    'overstock': 3,
    'urgent_replenishment': 2,
    'optimal': 1,
  };
  static String _worse(String? a, String b) =>
      a == null ? b : ((_rank[a] ?? 0) >= (_rank[b] ?? 0) ? a : b);
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({
    super.key,
    required this.status,
    this.showTonalStrip = false,
  });
  final String status;

  /// When true, paint a 4dp start-edge strip (Errors / Sell-Out row accent).
  final bool showTonalStrip;
  @override
  Widget build(BuildContext context) {
    // Short chip + description underneath (OOS / TM / Errors finishing pass).
    // Long phrases stay out of the 32dp chip so they never clip mid-word.
    // «يحتاج إعادة توريد» keeps description only — no redundant «تموين» chip.
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final statusColors = M3StatusColors.of(context);
    final (String? short, String description, Color bg, Color fg) =
        switch (status) {
      'optimal' => (
          'سليم',
          'مخزون متوازن',
          statusColors.successContainer,
          statusColors.onSuccessContainer,
        ),
      'overstock' => (
          'زائد',
          'مخزون زائد',
          cs.errorContainer,
          cs.onErrorContainer,
        ),
      'urgent_replenishment' => (
          null,
          'يحتاج إعادة توريد',
          cs.tertiaryContainer,
          cs.onTertiaryContainer,
        ),
      _ => (
          status.isEmpty ? '—' : status,
          status.isEmpty ? 'حالة غير معروفة' : status,
          cs.surfaceContainerLowest,
          cs.onSurfaceVariant,
        ),
    };
    final column = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (short != null) ...[
          M3ChipSurface(
            color: bg,
            child: Text(
              short,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.clip,
              textAlign: TextAlign.center,
              style: theme.textTheme.labelLarge?.copyWith(
                color: fg,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: TashilSpacing.xs),
        ],
        Text(
          description,
          maxLines: 3,
          softWrap: true,
          overflow: TextOverflow.clip,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(
            color: short == null ? fg : cs.onSurfaceVariant,
            fontWeight: short == null ? FontWeight.w700 : null,
          ),
        ),
      ],
    );
    if (!showTonalStrip) return column;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: BorderDirectional(
          start: BorderSide(color: bg, width: 4.0),
        ),
      ),
      child: Padding(
        padding: const EdgeInsetsDirectional.only(start: TashilSpacing.sm),
        child: column,
      ),
    );
  }
}

class _MonthlyBarsCard extends StatelessWidget {
  const _MonthlyBarsCard({
    required this.months,
    required this.loading,
    required this.error,
    this.fill = false,
  });
  final List<ReconciliationMonthModel> months;
  final bool loading;
  final String? error;

  /// When true (wide row), the plot area grows to fill the card's height.
  final bool fill;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final maxV = months.fold<int>(
      1,
      (a, m) =>
          [a, m.sellInUnits, m.sellOutUnits].reduce((x, y) => x > y ? x : y),
    );
    const chartH = 180.0;
    final header = _CardHeader(
      icon: AppIcons.barChart,
      title: '\u2068Sell-In\u2069 مقابل \u2068Sell-Out\u2069 شهرياً',
      subtitle: 'بالوحدات · إيقاع الأعمدة تقريبي للعرض',
      count: months.length,
      unit: 'شهور',
      badgeKey: const ValueKey('sell_in_vs_out_badge'),
    );
    return Card.outlined(
      key: const ValueKey('sell_in_vs_out_chart'),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: TashilInsets.allXl,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            header,
            TashilGap.lg,
            if (loading)
              const LinearProgressIndicator(year2023: false)
            else if (months.isEmpty)
              _EmptyNote(
                error != null
                    ? 'تعذّر تحميل بيانات Sell-In/Sell-Out'
                    : 'لا توجد شهور بها بيانات Sell-In وSell-Out معًا',
                keyName: 'sell_in_vs_out_empty',
              )
            else ...[
              // Sell-Out is the hero series; Sell-In is the neutral reference.
              _Legend([(cs.primary, 'Sell-Out'), (cs.outline, 'Sell-In')]),
              TashilGap.xl,
              _plotArea(
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (final m in months)
                      Expanded(
                        child: Tooltip(
                          message:
                              '${_monthAr(m.monthNum)}: \u2068Sell-In\u2069 ${_fmtInt(m.sellInUnits)} · \u2068Sell-Out\u2069 ${_fmtInt(m.sellOutUnits)}',
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  _bar(
                                    m.sellOutUnits / maxV * chartH,
                                    cs.primary,
                                  ),
                                  const SizedBox(width: 3.0),
                                  _bar(
                                    m.sellInUnits / maxV * chartH,
                                    cs.outline,
                                  ),
                                ],
                              ),
                              TashilGap.xs,
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  _monthAr(m.monthNum),
                                  maxLines: 1,
                                  softWrap: false,
                                  style: theme.textTheme.labelSmall,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
                chartH + 20.0,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _plotArea(Widget plot, double minH) => fill
      ? Expanded(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: minH),
            child: plot,
          ),
        )
      : SizedBox(height: minH, child: plot);

  Widget _bar(double h, Color c) => M3TonalSurface(
        color: c,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(4.0)),
        width: 16.0,
        height: h.clamp(2.0, 180.0),
        child: const SizedBox.shrink(),
      );
}

/// Grey shades for the named competitors (strongest first); MD3 theme roles only.
/// The 3rd shade uses `outline` (≈ 4.2:1 on surface); `competitorSurface`
/// (≈ 1.4:1) is reserved for tracks/backgrounds, never for a visible mark.
Color _competitorShade(M3AccentRoles acc, ColorScheme cs, int i) =>
    [acc.competitorStrong, acc.competitor, cs.outline][i.clamp(0, 2)];

/// Category share bar: ours, then the top 3 named competitors, then everyone else.
class _CompetitorBar extends StatelessWidget {
  const _CompetitorBar({required this.cat, required this.ours});
  final CategoryContributionModel cat;
  final double ours;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final acc = M3StatusColors.of(context).accents;
    final named = cat.topCompetitors.take(3).toList();
    final namedSum = named.fold<double>(0, (a, c) => a + c.sharePct);
    final rest = (100.0 - ours - namedSum).clamp(0.0, 100.0);
    int f(double v) => (v * 10).round();
    final segs = <(double, Color)>[
      (ours, cs.primary),
      for (final (i, c) in named.indexed)
        (c.sharePct, _competitorShade(acc, Theme.of(context).colorScheme, i)),
      (rest, cs.surfaceContainerHighest),
    ].where((e) => f(e.$1) > 0).toList();
    return ClipRRect(
      borderRadius: M3Shape.radiusSm,
      child: SizedBox(
        height: 6.0,
        child: Row(
          children: [
            for (final e in segs)
              Expanded(
                flex: f(e.$1),
                child: ColoredBox(color: e.$2),
              ),
          ],
        ),
      ),
    );
  }
}

/// Donut whose stroke and percent grow with the tile, staying the compact
/// 64dp look when the tile is not stretched.
class _Donut extends StatelessWidget {
  const _Donut({super.key, required this.value, required this.label});
  final double value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final acc = M3StatusColors.of(context).accents;
    return LayoutBuilder(
      builder: (context, c) {
        final s = c.biggest.shortestSide;
        final stroke = (s * 0.11).clamp(7.0, 14.0);
        final style = s >= 112
            ? theme.textTheme.titleLarge
            : s >= 88
                ? theme.textTheme.titleMedium
                : theme.textTheme.labelLarge;
        return Stack(
          alignment: Alignment.center,
          children: [
            SizedBox.expand(
              child: CircularProgressIndicator(
                year2023: false,
                value: value,
                strokeWidth: stroke,
                backgroundColor: acc.competitorSurface,
              ),
            ),
            Text(label, style: style),
          ],
        );
      },
    );
  }
}

/// Side-by-side cards that share the height of the taller card.
class _EqualHeightRow extends MultiChildRenderObjectWidget {
  const _EqualHeightRow({
    super.key,
    required this.spacing,
    required this.textDirection,
    this.flex = const [1, 1],
    required super.children,
  });

  final double spacing;
  final TextDirection textDirection;

  /// Width share per child (missing entries count as 1).
  final List<int> flex;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderEqualHeightRow(
        spacing: spacing,
        textDirection: textDirection,
        flex: flex,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderEqualHeightRow renderObject,
  ) {
    renderObject
      ..spacing = spacing
      ..textDirection = textDirection
      ..flex = flex;
  }
}

/// Column whose last child absorbs any height beyond the children's natural size.
class _FillColumn extends MultiChildRenderObjectWidget {
  const _FillColumn({required this.textDirection, required super.children});

  final TextDirection textDirection;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderFillColumn(textDirection: textDirection);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderFillColumn renderObject,
  ) {
    renderObject.textDirection = textDirection;
  }
}

/// Vertical list that shares extra height across its children.
class _GrowingColumn extends MultiChildRenderObjectWidget {
  const _GrowingColumn({required super.children});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderGrowingColumn();
}

/// Category tile grid. Two columns from [twoColumnMinWidth], one below that.
class _GrowingGrid extends MultiChildRenderObjectWidget {
  const _GrowingGrid({
    required this.spacing,
    required this.twoColumnMinWidth,
    required this.textDirection,
    required super.children,
  });

  final double spacing;
  final double twoColumnMinWidth;
  final TextDirection textDirection;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderGrowingGrid(
        spacing: spacing,
        twoColumnMinWidth: twoColumnMinWidth,
        textDirection: textDirection,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderGrowingGrid renderObject,
  ) {
    renderObject
      ..spacing = spacing
      ..twoColumnMinWidth = twoColumnMinWidth
      ..textDirection = textDirection;
  }
}

/// One SKU share row. Extra height thickens the bar, then the padding.
class _SkuRow extends MultiChildRenderObjectWidget {
  _SkuRow({
    required Widget title,
    required Widget category,
    required Widget bar,
  }) : super(children: [title, category, bar]);

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderSkuRow();
}

/// Category tile: donut on the start side, copy beside it. Extra height
/// enlarges the donut (capped) and centers both in the tile.
// ignore: unused_element
class _ShareTile extends MultiChildRenderObjectWidget {
  _ShareTile({
    required Widget donut,
    required Widget details,
    required this.textDirection,
  }) : super(children: [donut, details]);

  final TextDirection textDirection;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderShareTile(textDirection: textDirection);

  @override
  void updateRenderObject(BuildContext context, _RenderShareTile renderObject) {
    renderObject.textDirection = textDirection;
  }
}

class _OffsetParentData extends ContainerBoxParentData<RenderBox> {}

mixin _OffsetChildren
    on ContainerRenderObjectMixin<RenderBox, _OffsetParentData> {
  void setupOffsetParentData(RenderBox child) {
    if (child.parentData is! _OffsetParentData) {
      child.parentData = _OffsetParentData();
    }
  }

  List<RenderBox> offsetChildren() {
    final out = <RenderBox>[];
    var child = firstChild;
    while (child != null) {
      out.add(child);
      child = (child.parentData! as _OffsetParentData).nextSibling;
    }
    return out;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    var child = firstChild;
    while (child != null) {
      final pd = child.parentData! as _OffsetParentData;
      context.paintChild(child, offset + pd.offset);
      child = pd.nextSibling;
    }
  }

  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    var child = lastChild;
    while (child != null) {
      final current = child;
      final pd = current.parentData! as _OffsetParentData;
      final hit = result.addWithPaintOffset(
        offset: pd.offset,
        position: position,
        hitTest: (BoxHitTestResult result, Offset transformed) =>
            current.hitTest(result, position: transformed),
      );
      if (hit) return true;
      child = pd.previousSibling;
    }
    return false;
  }
}

class _RenderEqualHeightRow extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _OffsetParentData>,
        _OffsetChildren {
  _RenderEqualHeightRow({
    required double spacing,
    required TextDirection textDirection,
    List<int> flex = const [1, 1],
  })  : _spacing = spacing,
        _textDirection = textDirection,
        _flex = flex;

  List<int> _flex;
  List<int> get flex => _flex;
  set flex(List<int> value) {
    if (listEquals(value, _flex)) return;
    _flex = value;
    markNeedsLayout();
  }

  double _spacing;
  double get spacing => _spacing;
  set spacing(double value) {
    if (value == _spacing) return;
    _spacing = value;
    markNeedsLayout();
  }

  TextDirection _textDirection;
  TextDirection get textDirection => _textDirection;
  set textDirection(TextDirection value) {
    if (value == _textDirection) return;
    _textDirection = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) => setupOffsetParentData(child);

  int _flexAt(int i) => i < _flex.length && _flex[i] > 0 ? _flex[i] : 1;

  /// Width of child [i] (logical order) for a row [width] wide.
  double _childWidth(double width, int i) {
    final n = childCount;
    if (n == 0) return 0;
    var total = 0;
    for (var k = 0; k < n; k++) {
      total += _flexAt(k);
    }
    return math.max(0.0, (width - spacing * (n - 1)) * _flexAt(i) / total);
  }

  @override
  double computeMinIntrinsicHeight(double width) =>
      computeMaxIntrinsicHeight(width);

  @override
  double computeMaxIntrinsicHeight(double width) {
    var maxH = 0.0;
    var i = 0;
    for (final child in offsetChildren()) {
      maxH = math.max(
        maxH,
        child.getMaxIntrinsicHeight(_childWidth(width, i++)),
      );
    }
    return maxH;
  }

  @override
  double computeMinIntrinsicWidth(double height) => 0;

  @override
  double computeMaxIntrinsicWidth(double height) => 0;

  @override
  void performLayout() {
    final width = constraints.maxWidth;
    final kids = offsetChildren();
    final n = kids.length;
    final widths = [for (var i = 0; i < n; i++) _childWidth(width, i)];
    var maxH = 0.0;
    for (var i = 0; i < n; i++) {
      maxH = math.max(maxH, kids[i].getMaxIntrinsicHeight(widths[i]));
    }
    final rtl = textDirection == TextDirection.rtl;
    var x = 0.0;
    for (var v = 0; v < n; v++) {
      // Visual slot v (left to right) holds logical child i.
      final i = rtl ? n - 1 - v : v;
      final child = kids[i];
      child.layout(
        BoxConstraints.tightFor(width: widths[i], height: maxH),
        parentUsesSize: true,
      );
      (child.parentData! as _OffsetParentData).offset = Offset(x, 0);
      x += widths[i] + spacing;
    }
    size = constraints.constrain(Size(width.isFinite ? width : 0, maxH));
  }
}

class _RenderFillColumn extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _OffsetParentData>,
        _OffsetChildren {
  _RenderFillColumn({required TextDirection textDirection})
      : _textDirection = textDirection;

  TextDirection _textDirection;
  TextDirection get textDirection => _textDirection;
  set textDirection(TextDirection value) {
    if (value == _textDirection) return;
    _textDirection = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) => setupOffsetParentData(child);

  @override
  double computeMinIntrinsicHeight(double width) =>
      computeMaxIntrinsicHeight(width);

  @override
  double computeMaxIntrinsicHeight(double width) {
    var h = 0.0;
    for (final child in offsetChildren()) {
      h += child.getMaxIntrinsicHeight(width);
    }
    return h;
  }

  @override
  double computeMinIntrinsicWidth(double height) => 0;

  @override
  double computeMaxIntrinsicWidth(double height) => 0;

  @override
  void performLayout() {
    final width = constraints.hasBoundedWidth ? constraints.maxWidth : 0.0;
    final kids = offsetChildren();
    if (kids.isEmpty) {
      size = constraints.constrain(Size(width, 0));
      return;
    }
    final flex = kids.last;
    var y = 0.0;
    for (final child in kids.sublist(0, kids.length - 1)) {
      child.layout(BoxConstraints(maxWidth: width), parentUsesSize: true);
      final x =
          textDirection == TextDirection.rtl ? width - child.size.width : 0.0;
      (child.parentData! as _OffsetParentData).offset = Offset(x, y);
      y += child.size.height;
    }
    final flexNatural = flex.getMaxIntrinsicHeight(width);
    final flexH = constraints.hasBoundedHeight
        ? math.max(flexNatural, constraints.maxHeight - y)
        : flexNatural;
    flex.layout(
      BoxConstraints.tightFor(width: width, height: flexH),
      parentUsesSize: true,
    );
    (flex.parentData! as _OffsetParentData).offset = Offset(0, y);
    size = constraints.constrain(Size(width, y + flex.size.height));
  }
}

class _RenderGrowingColumn extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _OffsetParentData>,
        _OffsetChildren {
  @override
  void setupParentData(RenderBox child) => setupOffsetParentData(child);

  @override
  double computeMinIntrinsicHeight(double width) =>
      computeMaxIntrinsicHeight(width);

  @override
  double computeMaxIntrinsicHeight(double width) {
    var h = 0.0;
    for (final child in offsetChildren()) {
      h += child.getMaxIntrinsicHeight(width);
    }
    return h;
  }

  @override
  double computeMinIntrinsicWidth(double height) => 0;

  @override
  double computeMaxIntrinsicWidth(double height) => 0;

  @override
  void performLayout() {
    final width = constraints.hasBoundedWidth ? constraints.maxWidth : 0.0;
    final kids = offsetChildren();
    final naturals = [
      for (final child in kids) child.getMaxIntrinsicHeight(width),
    ];
    final natural = naturals.fold<double>(0, (a, b) => a + b);
    final avail = constraints.hasBoundedHeight
        ? math.max(constraints.maxHeight, natural)
        : natural;
    final extra = kids.isEmpty ? 0.0 : (avail - natural) / kids.length;
    var y = 0.0;
    for (var i = 0; i < kids.length; i++) {
      final h = naturals[i] + extra;
      kids[i].layout(
        BoxConstraints.tightFor(width: width, height: h),
        parentUsesSize: true,
      );
      (kids[i].parentData! as _OffsetParentData).offset = Offset(0, y);
      y += h;
    }
    size = constraints.constrain(Size(width, y));
  }
}

class _RenderGrowingGrid extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _OffsetParentData>,
        _OffsetChildren {
  _RenderGrowingGrid({
    required double spacing,
    required double twoColumnMinWidth,
    required TextDirection textDirection,
  })  : _spacing = spacing,
        _twoColumnMinWidth = twoColumnMinWidth,
        _textDirection = textDirection;

  double _spacing;
  double get spacing => _spacing;
  set spacing(double value) {
    if (value == _spacing) return;
    _spacing = value;
    markNeedsLayout();
  }

  double _twoColumnMinWidth;
  double get twoColumnMinWidth => _twoColumnMinWidth;
  set twoColumnMinWidth(double value) {
    if (value == _twoColumnMinWidth) return;
    _twoColumnMinWidth = value;
    markNeedsLayout();
  }

  TextDirection _textDirection;
  TextDirection get textDirection => _textDirection;
  set textDirection(TextDirection value) {
    if (value == _textDirection) return;
    _textDirection = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) => setupOffsetParentData(child);

  int _columns(double width, int n) {
    if (n <= 1 || !width.isFinite || width < twoColumnMinWidth) return 1;
    return 2;
  }

  double _heightFor(double width, List<RenderBox> kids, int cols) {
    if (kids.isEmpty) return 0;
    final cellW = cols <= 1 ? width : (width - spacing * (cols - 1)) / cols;
    final rows = (kids.length + cols - 1) ~/ cols;
    final rowH = List<double>.filled(rows, 0);
    for (var i = 0; i < kids.length; i++) {
      final r = i ~/ cols;
      rowH[r] = math.max(rowH[r], kids[i].getMaxIntrinsicHeight(cellW));
    }
    return rowH.fold<double>(0, (a, b) => a + b) + spacing * (rows - 1);
  }

  @override
  double computeMinIntrinsicHeight(double width) =>
      computeMaxIntrinsicHeight(width);

  @override
  double computeMaxIntrinsicHeight(double width) {
    final kids = offsetChildren();
    return _heightFor(width, kids, _columns(width, kids.length));
  }

  @override
  double computeMinIntrinsicWidth(double height) => 0;

  @override
  double computeMaxIntrinsicWidth(double height) => 0;

  @override
  void performLayout() {
    final width = constraints.hasBoundedWidth ? constraints.maxWidth : 0.0;
    final kids = offsetChildren();
    final cols = _columns(width, kids.length);
    final natural = _heightFor(width, kids, cols);
    final avail = constraints.hasBoundedHeight
        ? math.max(constraints.maxHeight, natural)
        : natural;
    if (kids.isEmpty) {
      size = constraints.constrain(Size(width, 0));
      return;
    }
    final cellW = cols <= 1 ? width : (width - spacing * (cols - 1)) / cols;
    final rows = (kids.length + cols - 1) ~/ cols;
    final rowH = List<double>.filled(rows, 0);
    for (var i = 0; i < kids.length; i++) {
      rowH[i ~/ cols] = math.max(
        rowH[i ~/ cols],
        kids[i].getMaxIntrinsicHeight(cellW),
      );
    }
    final extra = (avail - natural) / rows;
    var y = 0.0;
    for (var r = 0; r < rows; r++) {
      final h = rowH[r] + extra;
      for (var c = 0; c < cols; c++) {
        final i = r * cols + c;
        if (i >= kids.length) break;
        kids[i].layout(
          BoxConstraints.tightFor(width: cellW, height: h),
          parentUsesSize: true,
        );
        final x = textDirection == TextDirection.rtl
            ? width - (c + 1) * cellW - c * spacing
            : c * (cellW + spacing);
        (kids[i].parentData! as _OffsetParentData).offset = Offset(x, y);
      }
      y += h;
      if (r != rows - 1) y += spacing;
    }
    size = constraints.constrain(Size(width, y));
  }
}

class _RenderSkuRow extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _OffsetParentData>,
        _OffsetChildren {
  static const double _vPad = 6.0;
  static const double _gap = 4.0;
  static const double _barH = 18.0;
  static const double _barExtraMax = 18.0;

  @override
  void setupParentData(RenderBox child) => setupOffsetParentData(child);

  List<RenderBox>? _parts() {
    final kids = offsetChildren();
    if (kids.length != 3) return null;
    return kids;
  }

  @override
  double computeMinIntrinsicHeight(double width) =>
      computeMaxIntrinsicHeight(width);

  @override
  double computeMaxIntrinsicHeight(double width) {
    final kids = _parts();
    if (kids == null) return 0;
    return _vPad * 2 +
        kids[0].getMaxIntrinsicHeight(width) +
        kids[1].getMaxIntrinsicHeight(width) +
        _gap +
        _barH;
  }

  @override
  double computeMinIntrinsicWidth(double height) => 0;

  @override
  double computeMaxIntrinsicWidth(double height) => 0;

  @override
  void performLayout() {
    final width = constraints.hasBoundedWidth ? constraints.maxWidth : 0.0;
    final kids = _parts();
    if (kids == null) {
      size = constraints.constrain(Size(width, 0));
      return;
    }
    final loose = BoxConstraints(minWidth: width, maxWidth: width);
    kids[0].layout(loose, parentUsesSize: true);
    kids[1].layout(loose, parentUsesSize: true);
    final natural =
        _vPad * 2 + kids[0].size.height + kids[1].size.height + _gap + _barH;
    final used = constraints.hasBoundedHeight
        ? math.max(constraints.maxHeight, natural)
        : natural;
    final extra = math.max(0.0, used - natural);
    final barExtra = math.min(_barExtraMax, extra);
    final vPad = _vPad + (extra - barExtra) / 2;
    final barH = _barH + barExtra;
    kids[2].layout(
      BoxConstraints.tightFor(width: width, height: barH),
      parentUsesSize: true,
    );
    var y = vPad;
    (kids[0].parentData! as _OffsetParentData).offset = Offset(0, y);
    y += kids[0].size.height;
    (kids[1].parentData! as _OffsetParentData).offset = Offset(0, y);
    y += kids[1].size.height + _gap;
    (kids[2].parentData! as _OffsetParentData).offset = Offset(0, y);
    size = constraints.constrain(Size(width, used));
  }
}

class _RenderShareTile extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _OffsetParentData>,
        _OffsetChildren {
  _RenderShareTile({required TextDirection textDirection})
      : _textDirection = textDirection;

  static const double _minDonut = 64.0;
  static const double _maxDonut = 148.0;
  static const double _gap = 16.0;
  static const double _pad = 16.0;

  TextDirection _textDirection;
  TextDirection get textDirection => _textDirection;
  set textDirection(TextDirection value) {
    if (value == _textDirection) return;
    _textDirection = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) => setupOffsetParentData(child);

  List<RenderBox>? _parts() {
    final kids = offsetChildren();
    if (kids.length != 2) return null;
    return kids;
  }

  double _textWidth(double width, double donut, double pad) =>
      math.max(0.0, width - pad * 2 - _gap - donut);

  @override
  double computeMinIntrinsicHeight(double width) =>
      computeMaxIntrinsicHeight(width);

  @override
  double computeMaxIntrinsicHeight(double width) {
    final kids = _parts();
    if (kids == null) return 0;
    final textH = kids[1].getMaxIntrinsicHeight(
      _textWidth(width, _minDonut, _pad),
    );
    return math.max(_minDonut, textH) + _pad * 2;
  }

  @override
  double computeMinIntrinsicWidth(double height) => 0;

  @override
  double computeMaxIntrinsicWidth(double height) => 0;

  @override
  void performLayout() {
    final width = constraints.hasBoundedWidth ? constraints.maxWidth : 0.0;
    final kids = _parts();
    if (kids == null) {
      size = constraints.constrain(Size(width, 0));
      return;
    }
    final natural = getMaxIntrinsicHeight(width);
    final used = constraints.hasBoundedHeight
        ? math.max(constraints.maxHeight, natural)
        : natural;
    // Only the height added to match the sibling card enlarges the donut.
    // A tall competitor list keeps the compact 64dp ring.
    final extra = math.max(0.0, used - natural);
    final donut = (_minDonut + extra).clamp(_minDonut, _maxDonut);
    final textW = _textWidth(width, donut, _pad);
    kids[1].layout(
      BoxConstraints(minWidth: textW, maxWidth: textW),
      parentUsesSize: true,
    );
    kids[0].layout(
      BoxConstraints.tightFor(width: donut, height: donut),
      parentUsesSize: true,
    );
    final contentH = math.max(0.0, used - _pad * 2);
    final donutY = _pad + math.max(0.0, (contentH - donut) / 2);
    final textY = _pad + math.max(0.0, (contentH - kids[1].size.height) / 2);
    final rtl = textDirection == TextDirection.rtl;
    final donutX = rtl ? width - _pad - donut : _pad;
    final textX = rtl ? _pad : _pad + donut + _gap;
    (kids[0].parentData! as _OffsetParentData).offset = Offset(donutX, donutY);
    (kids[1].parentData! as _OffsetParentData).offset = Offset(textX, textY);
    size = constraints.constrain(Size(width, used));
  }
}
