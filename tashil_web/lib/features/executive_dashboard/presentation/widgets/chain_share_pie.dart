import 'package:tashil_web/core/widgets/app_icons.dart';
import 'package:flutter/material.dart';
import 'package:tashil_web/core/utils/shared_display_prefix.dart';
import 'package:tashil_web/core/utils/arabic_plural.dart';
import 'package:tashil_web/core/widgets/m3_chip_surface.dart';
import 'package:tashil_web/core/widgets/m3_section_title.dart';
import 'package:tashil_web/core/widgets/m3_status_tag.dart';
import '../../../../core/theme/m3_shape.dart';
import '../../../../core/theme/m3_status_colors.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/utils/currency_formatter.dart';
import 'package:tashil_web/core/design/tokens.dart';
import 'package:tashil_web/core/design/components/tashil_card.dart';

/// ChainSharePie renders market share distribution across retailer chains.
class ChainSharePie extends StatelessWidget {
  final List<ChainShareItem> chainShares;

  const ChainSharePie({super.key, required this.chainShares});

  static const List<Color> _chainColors = M3StatusColors.chainPalette;

  static Color colorForChain(String chainCode, [int fallbackIndex = -1]) {
    final clean = chainCode.trim().toLowerCase();
    switch (clean) {
      case 'fathalla':
        return M3StatusColors.chainFathalla;
      case 'gomla':
        return M3StatusColors.chainGomla;
      case 'beet-elgomla':
      case 'beet_elgomla':
      case 'beet elgomla':
        return M3StatusColors.chainBeetElGomla;
      case 'carrefour':
        return M3StatusColors.chainCarrefour;
      case 'spinneys':
        return M3StatusColors.chainSpinneys;
      case 'metro':
        return M3StatusColors.chainMetro;
      case 'seoudi':
      case 'chain-1080314':
      case 'el-wakala':
      case 'wakala':
      case 'الوكالة':
        return M3StatusColors.chainSeoudi;
      case 'kazyon':
        return M3StatusColors.chainKazyon;
      default:
        if (fallbackIndex >= 0) {
          return _chainColors[fallbackIndex % _chainColors.length];
        }
        final hash = clean.codeUnits.fold<int>(0, (acc, c) => acc + c);
        // Offset by 3 so custom chains don't collide with Fathalla/Gomla/Beet El Gomla
        return _chainColors[3 + (hash % (_chainColors.length - 3))];
    }
  }

  static String labelForChain(String chainCode) {
    final clean = chainCode.trim().toLowerCase();
    switch (clean) {
      case 'fathalla':
        return 'أسواق فتح الله (Fathalla Market)';
      case 'gomla':
        return 'جملة ماركت (Gomla Market)';
      case 'beet-elgomla':
      case 'beet_elgomla':
      case 'beet elgomla':
        return 'بيت الجملة (Beet El Gomla)';
      case 'carrefour':
        return 'كارفور (Carrefour)';
      case 'spinneys':
        return 'سبينيس (Spinneys)';
      case 'metro':
        return 'مترو ماركت (Metro)';
      case 'seoudi':
        return 'سعودي ماركت (Seoudi)';
      case 'chain-1080314':
      case 'el-wakala':
      case 'wakala':
      case 'الوكالة':
      case 'الوكاله':
        return 'الوكالة (El Wakala)';
      default:
        return ApiClient.getRetailChainDisplayName(chainCode);
    }
  }

  /// Splits a combined bilingual string like `'أسواق فتح الله (Fathalla Market)'`
  /// or `'Fathalla (أسواق فتح الله)'` or `'بروكتر آند جامبل (حساب 2) (P&G)'`
  /// into an Arabic line (`ar`) and an English line (`en`).
  static ({String ar, String? en}) splitBilingualLabel(String raw) {
    final trimmed = raw.trim();
    if (trimmed.endsWith(')')) {
      final lastOpen = trimmed.lastIndexOf('(');
      if (lastOpen > 0) {
        final first = trimmed.substring(0, lastOpen).trim();
        final second = trimmed
            .substring(lastOpen + 1, trimmed.length - 1)
            .trim();
        final arabicRegex = RegExp(r'[\u0600-\u06FF]');
        final latinRegex = RegExp(r'[A-Za-z]');
        final firstHasAr = arabicRegex.hasMatch(first);
        final secondHasAr = arabicRegex.hasMatch(second);
        final firstHasEn = latinRegex.hasMatch(first);
        final secondHasEn = latinRegex.hasMatch(second);

        if (firstHasAr && !secondHasAr && secondHasEn) {
          return (ar: first, en: second);
        }
        if (secondHasAr && !firstHasAr && firstHasEn) {
          return (ar: second, en: first);
        }
      }
    }
    return (ar: trimmed, en: null);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final displayNames = displayNamesWithoutSharedPrefix(
      chainShares.map((c) => c.displayName),
    );
    String labelOf(ChainShareItem item) =>
        displayNames[item.displayName] ?? item.displayName;

    return TashilCard.outlined(padding: TashilInsets.allXl, child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [M3SectionTitle('حصة كل سلسلة من المبيعات')],
                  ),
                ),
                const SizedBox(width: TashilSpacing.sm),
                M3StatusTag(
                  label: countActiveChains(chainShares.length),
                  icon: AppIcons.filterList,
                ),
                const SizedBox(width: 6.0),
                Icon(
                  AppIcons.pieChart,
                  size: 20.0,
                  color: colorScheme.onSurfaceVariant,
                ),
              ],
            ),
            const SizedBox(height: TashilSpacing.xs),
            Text(
              'توزيع Sell-Out (قيمة ووحدات) حسب السلسلة',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            TashilGap.xl,
            // Stacked Bar Representation
            if (chainShares.isNotEmpty)
              ClipRRect(
                borderRadius: M3Shape.radiusSm,
                child: SizedBox(
                  height: 14.0,
                  child: Row(
                    children: chainShares.asMap().entries.map((entry) {
                      final idx = entry.key;
                      final item = entry.value;
                      final color = colorForChain(item.retailerChain, idx);

                      return Expanded(
                        flex: (item.marketShare * 10).round().clamp(1, 1000),
                        child: Tooltip(
                          message:
                              '${labelOf(item)}: ${item.marketShare.toStringAsFixed(1)}%',
                          child: Container(color: color),
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ),
            TashilGap.xl,
            // Detailed Chain Breakdown List
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: chainShares.length,
              separatorBuilder: (_, __) => const Divider(height: 16.0),
              itemBuilder: (context, index) {
                final item = chainShares[index];
                final color = colorForChain(item.retailerChain, index);
                final rawLabel =
                    (item.displayName.trim().isNotEmpty &&
                        item.displayName.trim().toLowerCase() !=
                            item.retailerChain.trim().toLowerCase())
                    ? labelOf(item)
                    : labelForChain(item.retailerChain);
                final parts = splitBilingualLabel(rawLabel);

                return Row(
                  children: [
                    CircleAvatar(radius: 6.0, backgroundColor: color),
                    TashilGap.lg,
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            parts.ar,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          if (parts.en != null) ...[
                            const SizedBox(height: 1.0),
                            Text(
                              parts.en!,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                          const SizedBox(height: 2.0),
                          Text(
                            '${CurrencyFormatter.formatUnits(item.totalUnits)} وحدة',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          CurrencyFormatter.formatCompactEGP(item.totalRevenue),
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 2.0),
                        // Short % chip + description (Errors / Pricing / Pareto).
                        Column(
                          key: ValueKey(
                              'chain_share_chip_${item.retailerChain}'),
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            M3ChipSurface(
                              color: colorScheme.surfaceContainerLowest,
                              borderColor: colorScheme.outlineVariant,
                              child: Text(
                                '${item.marketShare.toStringAsFixed(1)}%',
                                maxLines: 1,
                                softWrap: false,
                                overflow: TextOverflow.clip,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: colorScheme.onSurface,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                            const SizedBox(height: 2.0),
                            Text(
                              'حصة السلسلة',
                              maxLines: 2,
                              overflow: TextOverflow.clip,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ],
        ));
  }
}
