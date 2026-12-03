import 'package:flutter/material.dart';

import '../../../../core/design/components/tashil_card.dart';
import '../../../../core/design/components/tashil_states.dart';
import '../../../../core/design/layout.dart';
import '../../../../core/design/tokens.dart';

/// One KPI: label (+ optional status tags), a big value and a muted note; skeleton while loading.
class CpfrKpiCard extends StatelessWidget {
  const CpfrKpiCard({
    super.key,
    required this.label,
    required this.value,
    required this.note,
    required this.isLoading,
    this.tags = const [],
  });

  final String label;
  final Widget value;
  final Widget note;
  final List<Widget> tags;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return TashilCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: TashilSpacing.sm,
            runSpacing: TashilSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(label, style: theme.textTheme.titleSmall),
              if (!isLoading) ...tags,
            ],
          ),
          TashilGap.md,
          if (isLoading) ...[
            const FractionallySizedBox(
              widthFactor: 0.6,
              child: TashilSkeleton(height: TashilSpacing.xxl),
            ),
            TashilGap.sm,
            const FractionallySizedBox(widthFactor: 0.4, child: TashilSkeleton()),
          ] else ...[
            value,
            TashilGap.xs,
            note,
          ],
        ],
      ),
    );
  }
}

/// Lays KPI cards out one per row (compact), two per row (medium) or all in one row (large+).
class CpfrKpiGrid extends StatelessWidget {
  const CpfrKpiGrid({super.key, required this.cards});

  final List<Widget> cards;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final perRow = box.maxWidth < TashilBreakpoint.medium.minWidth
            ? 1
            : box.maxWidth < TashilBreakpoint.large.minWidth
                ? 2
                : cards.length;
        final rows = <Widget>[];
        for (var i = 0; i < cards.length; i += perRow) {
          final chunk = cards.sublist(i, (i + perRow).clamp(0, cards.length));
          if (rows.isNotEmpty) rows.add(perRow == 1 ? TashilGap.md : TashilGap.lg);
          rows.add(Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var j = 0; j < perRow; j++) ...[
                if (j > 0) TashilGap.hLg,
                Expanded(child: j < chunk.length ? chunk[j] : const SizedBox.shrink()),
              ],
            ],
          ));
        }
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows);
      },
    );
  }
}

/// Label / value rows for the side sheets.
class CpfrDetailsList extends StatelessWidget {
  const CpfrDetailsList({super.key, required this.lines, this.footer = const []});

  final List<(String, Widget)> lines;
  final List<Widget> footer;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (label, child) in lines)
          Padding(
            padding: const EdgeInsets.only(bottom: TashilSpacing.md),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(child: Text(label, style: muted)),
                TashilGap.hMd,
                Flexible(child: Align(alignment: AlignmentDirectional.centerEnd, child: child)),
              ],
            ),
          ),
        ...footer,
      ],
    );
  }
}
