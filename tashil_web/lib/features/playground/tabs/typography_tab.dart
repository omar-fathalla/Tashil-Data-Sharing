import 'package:flutter/material.dart';

import '../../../core/design/tokens.dart';
import '../../../core/design/typography.dart';
import 'playground_widgets.dart';

class TypographyTab extends StatelessWidget {
  const TypographyTab({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    return PlaygroundPage(
      children: [
        PlaygroundSection(
          title: 'مقياس الخطوط (Cairo)',
          caption:
              'العادي والمؤكد جنب بعض. الحجم / ارتفاع السطر لاتيني / عربي.',
          child: Column(
            children: [
              for (final role in TashilTextRole.values)
                _RoleRow(role: role, textTheme: textTheme),
            ],
          ),
        ),
        PlaygroundSection(
          title: 'الأرقام',
          caption: 'أرقام غربية جدولية: الأعمدة مش بتتهز.',
          child: Directionality(
            textDirection: TextDirection.rtl,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final v in const [
                  '1,250.50 ج.م',
                  '11,111.11 ج.م',
                  '0123456789'
                ])
                  Text(
                    v,
                    style: TashilType.tabular(
                        textTheme.titleLarge ?? const TextStyle()),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _RoleRow extends StatelessWidget {
  const _RoleRow({required this.role, required this.textTheme});

  final TashilTextRole role;
  final TextTheme textTheme;

  @override
  Widget build(BuildContext context) {
    final spec = TashilType.scale[role]!;
    final regular = TashilType.styleFor(textTheme, role);
    final emphasized = TashilType.emphasized(textTheme, role);
    final label = Theme.of(context).textTheme.labelMedium?.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        );
    return Padding(
      padding:
          const EdgeInsetsDirectional.symmetric(vertical: TashilSpacing.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: 236,
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: Text(
                '${role.name}\n${spec.size.toInt()} / ${spec.latinLineHeight.toInt()} / ${spec.arabicLineHeight.toInt()}'
                '  w${spec.weight.value} → w${spec.emphasizedWeight.value}',
                style: label,
              ),
            ),
          ),
          const SizedBox(width: TashilSpacing.lg),
          Expanded(
            child: Text(
              'تسهيل 1,250.50',
              style: regular,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: TashilSpacing.lg),
          Expanded(
            child: Text(
              'تسهيل 1,250.50',
              style: emphasized,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
