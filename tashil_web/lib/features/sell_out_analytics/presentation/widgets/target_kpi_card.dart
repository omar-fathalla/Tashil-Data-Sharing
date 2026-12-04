import 'package:flutter/material.dart';
import 'package:tashil_web/core/design/components/tashil_card.dart';
import 'package:tashil_web/core/design/tokens.dart';
import 'package:tashil_web/core/design/typography.dart';
import 'package:tashil_web/core/widgets/m3_section_title.dart';

/// Same height as the Sell-Out explorer KPI cards.
const double kTargetKpiCardHeight = 138.0;

/// KPI card of the Sell-Out targets pages: tinted icon + title, value and a
/// detail line, on a [TashilCard]. Keys passed as [key] / [valueKey] /
/// [subtitleKey] stay on the card, the value and the detail line.
class TargetKpiCard extends StatelessWidget {
  const TargetKpiCard({
    super.key,
    required this.title,
    required this.value,
    required this.subtitle,
    required this.icon,
    required this.color,
    this.titleTooltip,
    this.subtitleTooltip,
    this.valueKey,
    this.subtitleKey,
  });

  final String title;
  final String value;
  final String subtitle;
  final IconData icon;
  final Color color;
  final String? titleTooltip;
  final String? subtitleTooltip;
  final Key? valueKey;
  final Key? subtitleKey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    Widget withTip(String? tip, Widget child) =>
        tip == null ? child : Tooltip(message: tip, child: child);

    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: kTargetKpiCardHeight),
      child: TashilCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: TashilInsets.allSm,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.12),
                    borderRadius: TashilRadius.smallBorder,
                  ),
                  child: Icon(icon, color: color, size: 20.0),
                ),
                TashilGap.hSm,
                Expanded(
                  child: withTip(
                    titleTooltip,
                    M3SectionTitle(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
            ),
            TashilGap.sm,
            Tooltip(
              message: value,
              child: Text(
                value,
                key: valueKey,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TashilType.emphasized(
                  theme.textTheme,
                  TashilTextRole.headlineSmall,
                ).copyWith(color: scheme.onSurface),
              ),
            ),
            TashilGap.xs,
            withTip(
              subtitleTooltip,
              Text(
                subtitle,
                key: subtitleKey,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
