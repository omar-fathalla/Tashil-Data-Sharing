import 'package:flutter/material.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/utils/arabic_plural.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/utils/shared_display_prefix.dart';
import '../../../../core/widgets/app_icons.dart';
import '../../../../core/widgets/m3_equal_height_grid.dart';
import 'package:tashil_web/core/design/components/tashil_kpi_card.dart';
import 'package:tashil_web/core/design/tokens.dart';

/// Executive summary KPIs on [TashilKpiCard].
class BentoKpiGrid extends StatelessWidget {
  final ExecutiveKPIsModel kpis;

  const BentoKpiGrid({super.key, required this.kpis});

  /// Shown on the detail line when there is no last-year data to compare.
  static const String noLastYearLabel = 'لا توجد بيانات للعام السابق';

  /// Shown when no OOS source covers the selected period.
  static const String noOosDataLabel = 'مفيش بيانات نفاد للفترة دي';

  static bool _oosEmpty(ExecutiveKPIsModel kpis) => !kpis.oosAvailable;

  static String _formatSignedPct(double pct) =>
      CurrencyFormatter.formatSignedPct(pct);

  /// One-line YoY/MoM detail. When last-year data is missing, the value is
  /// «—» and the explanation sits on the same detail line (Sell-Out 138px).
  /// Never advertise a fake +0.0% YoY when the prior year is empty.
  static String _yearDetail({
    required bool yoyAvailable,
    required double momPct,
    required double yoyPct,
  }) {
    if (!yoyAvailable) {
      return '— · $noLastYearLabel';
    }
    return '${_formatSignedPct(momPct)} شهر · ${_formatSignedPct(yoyPct)} مقارنة بالعام السابق';
  }

  static String _shortChainNameAr(ChainShareItem item) {
    switch (item.retailerChain.toLowerCase().trim()) {
      case 'fathalla':
        return 'أسواق فتح الله';
      case 'gomla':
        return 'جملة ماركت';
      case 'carrefour':
        return 'كارفور';
      case 'spinneys':
        return 'سبينيس';
      default:
        final raw = item.displayName.trim();
        if (raw.isNotEmpty) {
          return raw.split('(').first.trim();
        }
        return item.retailerChain;
    }
  }

  String _buildActiveBranchesSubtitle() {
    final activeChains = kpis.chainShares
        .where((c) => c.totalRevenue > 0 || c.totalUnits > 0)
        .toList();
    if (activeChains.isNotEmpty) {
      final names = stripSharedLeadingPrefix(
        activeChains.map(_shortChainNameAr).toList(),
      );
      if (names.length == 1) {
        return names.first;
      }
      // Short enough for the 4-up live 1280 card: just the unique names.
      return names.join(' • ');
    }
    if (kpis.activeStoresCount == 0) {
      return 'لا توجد فروع نشطة في هذه الفترة';
    }
    return 'الفروع النشطة في الفترة المحددة';
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        // Same breakpoints as Sell-Out `_buildFourCardResponsiveLayout`
        // (960 / 580). At the live 1280+sidebar shell the content after
        // 24dp page padding is ~982dp, which is 4 columns there and 2
        // columns at a 1024+sidebar shell (~726dp).
        final columns = constraints.maxWidth >= 960
            ? 4
            : (constraints.maxWidth >= 580 ? 2 : 1);
        return M3EqualHeightGrid(
          key: const ValueKey('exec_kpi_grid'),
          columns: columns,
          spacing: TashilSpacing.lg,
          runSpacing: TashilSpacing.lg,
          children: [
            TashilKpiCard(
              key: const ValueKey('kpi_card_exec_sellout'),
              valueKey: const ValueKey('kpi_value_exec_sellout'),
              detailKey: const ValueKey('kpi_subtitle_exec_sellout'),
              title: 'إجمالي Sell-Out',
              value: CurrencyFormatter.formatCompactEGP(kpis.totalRevenue),
              detail: _yearDetail(
                yoyAvailable: kpis.yoyAvailable,
                momPct: kpis.revenueMomPct,
                yoyPct: kpis.revenueYoyPct,
              ),
              icon: AppIcons.money,
              iconColor: colorScheme.primary,
            ),
            TashilKpiCard(
              key: const ValueKey('kpi_card_exec_units'),
              valueKey: const ValueKey('kpi_value_exec_units'),
              detailKey: const ValueKey('kpi_subtitle_exec_units'),
              title: 'إجمالي الوحدات المباعة',
              value: CurrencyFormatter.formatCompactUnits(kpis.totalUnitsSold),
              detail: _yearDetail(
                yoyAvailable: kpis.yoyAvailable,
                momPct: kpis.unitsMomPct,
                yoyPct: kpis.unitsYoyPct,
              ),
              icon: AppIcons.units,
              iconColor: colorScheme.tertiary,
            ),
            TashilKpiCard(
              key: const ValueKey('kpi_card_exec_stores'),
              valueKey: const ValueKey('kpi_value_exec_stores'),
              detailKey: const ValueKey('kpi_subtitle_exec_stores'),
              title: 'الفروع النشطة',
              value: countBranches(kpis.activeStoresCount),
              detail: _buildActiveBranchesSubtitle(),
              icon: AppIcons.store,
              iconColor: colorScheme.secondary,
            ),
            TashilKpiCard(
              key: const ValueKey('kpi_card_exec_oos'),
              valueKey: const ValueKey('kpi_value_exec_oos'),
              detailKey: const ValueKey('kpi_subtitle_exec_oos'),
              title: 'نسبة النفاد',
              // No OOS source for the period → «—», never a fabricated
              // 0.0% / 100.0% OSA.
              value: _oosEmpty(kpis)
                  ? '—'
                  : '${kpis.oosRatePct.toStringAsFixed(1)}%',
              detail: _oosEmpty(kpis)
                  ? noOosDataLabel
                  : 'التوفر على الرف ${kpis.osaRatePct.toStringAsFixed(1)}% · نفاد المخزون ${kpis.oosRatePct.toStringAsFixed(1)}%',
              icon: AppIcons.warning,
              iconColor: colorScheme.error,
            ),
          ],
        );
      },
    );
  }
}
