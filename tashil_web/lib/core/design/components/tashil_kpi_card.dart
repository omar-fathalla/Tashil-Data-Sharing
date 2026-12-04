import 'package:flutter/material.dart';

import '../tokens.dart';
import '../typography.dart';
import 'tashil_card.dart';
import 'tashil_states.dart';

/// Summary KPI on a [TashilCard]: icon + title, a big value and one muted
/// detail line, with a skeleton while loading.
///
/// The value never wraps; when it is wider than the card it scales down
/// instead of being cut. Pass the keys pages and tests already address
/// ([valueKey], [detailKey]) so swapping card types keeps them.
class TashilKpiCard extends StatelessWidget {
  const TashilKpiCard({
    super.key,
    required this.title,
    required this.value,
    this.detail,
    this.icon,
    this.iconColor,
    this.isLoading = false,
    this.detailMaxLines = 2,
    this.tooltip,
    this.titleKey,
    this.valueKey,
    this.detailKey,
  });

  final String title;
  final String value;
  final String? detail;
  final IconData? icon;

  /// Icon colour; defaults to `onSurfaceVariant`. Colour never carries the
  /// meaning on its own: the title and detail say it in words.
  final Color? iconColor;
  final bool isLoading;
  final int detailMaxLines;

  /// Full wording shown on hover when the detail line is shortened.
  final String? tooltip;
  final Key? titleKey;
  final Key? valueKey;
  final Key? detailKey;

  /// Every KPI card is at least this tall, so KPI rows line up across pages
  /// whether a card has one detail line, two, or none.
  static const double minHeight = 138.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted =
        theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final card = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: minHeight),
      child: TashilCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                if (icon != null) ...[
                  Icon(icon,
                      size: 20.0, color: iconColor ?? scheme.onSurfaceVariant),
                  TashilGap.hSm,
                ],
                Expanded(
                  child: Text(
                    title,
                    key: titleKey,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall,
                  ),
                ),
              ],
            ),
            TashilGap.md,
            if (isLoading) ...[
              const FractionallySizedBox(
                widthFactor: 0.6,
                child: TashilSkeleton(height: TashilSpacing.xxl),
              ),
              TashilGap.sm,
              const FractionallySizedBox(
                  widthFactor: 0.4, child: TashilSkeleton()),
            ] else ...[
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  value,
                  key: valueKey,
                  maxLines: 1,
                  softWrap: false,
                  style: TashilType.tabular(
                    TashilType.emphasized(
                        theme.textTheme, TashilTextRole.headlineSmall),
                  ),
                ),
              ),
              if (detail != null && detail!.isNotEmpty) ...[
                TashilGap.xs,
                Text(
                  detail!,
                  key: detailKey,
                  maxLines: detailMaxLines,
                  overflow: TextOverflow.ellipsis,
                  style: muted,
                ),
              ],
            ],
          ],
        ),
      ),
    );
    if (tooltip == null || tooltip!.isEmpty) return card;
    return Tooltip(message: tooltip, child: card);
  }
}
