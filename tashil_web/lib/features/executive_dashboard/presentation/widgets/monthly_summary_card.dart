import 'package:flutter/material.dart';
import 'package:tashil_web/core/design/components/tashil_card.dart';
import 'package:tashil_web/core/design/components/tashil_status_tag.dart';
import 'package:tashil_web/core/network/api_client.dart';
import 'package:tashil_web/core/widgets/app_icons.dart';
import 'package:tashil_web/core/design/tokens.dart';

/// Grounded Arabic monthly narrative from the executive KPIs.
class MonthlySummaryCard extends StatelessWidget {
  final MonthlySummaryModel summary;

  const MonthlySummaryCard({super.key, required this.summary});

  /// Who wrote the narrative, in words the owner reads: never a vendor or
  /// model name.
  static String sourceLabel(String mappingSource) => switch (mappingSource) {
        'ai' => 'كتبه الذكاء الاصطناعي',
        'mock' => 'نص تجريبي',
        _ => 'محسوب من الأرقام',
      };

  @override
  Widget build(BuildContext context) {
    if (summary.narrativeAr.trim().isEmpty) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final confidence = (summary.confidence * 100).clamp(0, 100).toStringAsFixed(0);

    return Semantics(
      identifier: 'executive-monthly-summary',
      label: 'الملخص الشهري',
      child: TashilCard(
        key: const ValueKey('executive_monthly_summary'),
        padding: TashilInsets.allXl,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: TashilSpacing.sm,
              runSpacing: TashilSpacing.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Icon(AppIcons.insights, size: 20, color: cs.onSurfaceVariant),
                Text('الملخص الشهري التلقائي', style: theme.textTheme.titleMedium),
                TashilStatusTag(
                  key: const ValueKey('executive_monthly_summary_source'),
                  label: '${sourceLabel(summary.mappingSource)} · ثقة $confidence%',
                  tone: summary.mappingSource == 'mock'
                      ? TashilStatusTone.warning
                      : TashilStatusTone.neutral,
                ),
              ],
            ),
            TashilGap.lg,
            Text(
              summary.narrativeAr,
              style: theme.textTheme.bodyMedium,
            ),
            if (!summary.grounded) ...[
              TashilGap.lg,
              Text(
                'تنبيه: النص مش متطابق بالكامل مع أرقام اللوحة.',
                style: theme.textTheme.labelSmall?.copyWith(color: cs.error),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
