import 'package:flutter/material.dart';

import '../../../core/design/tokens.dart';
import 'playground_widgets.dart';

class SpacingShapeTab extends StatelessWidget {
  const SpacingShapeTab({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = theme.colorScheme;
    final label = theme.textTheme.labelMedium;
    const spacing = <(String, double)>[
      ('xs', TashilSpacing.xs),
      ('sm', TashilSpacing.sm),
      ('md', TashilSpacing.md),
      ('lg', TashilSpacing.lg),
      ('xl', TashilSpacing.xl),
      ('xxl', TashilSpacing.xxl),
    ];
    const radii = <(String, double)>[
      ('none', TashilRadius.none),
      ('extraSmall', TashilRadius.extraSmall),
      ('small', TashilRadius.small),
      ('medium', TashilRadius.medium),
      ('large', TashilRadius.large),
      ('extraLarge', TashilRadius.extraLarge),
      ('full', TashilRadius.full),
    ];
    const sizes = <(String, double)>[
      ('minTouch', TashilSizes.minTouch),
      ('minPointer', TashilSizes.minPointer),
      ('targetGap', TashilSizes.targetGap),
      ('thumbnail', TashilSizes.thumbnail),
      ('navRailCollapsed', TashilSizes.navRailCollapsed),
      ('navRailExtended', TashilSizes.navRailExtended),
    ];
    return PlaygroundPage(
      children: [
        PlaygroundSection(
          title: 'TashilSpacing (شبكة 4dp)',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final t in spacing)
                Padding(
                  padding: const EdgeInsetsDirectional.only(
                      bottom: TashilSpacing.sm),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 120,
                        child: Directionality(
                          textDirection: TextDirection.ltr,
                          child:
                              Text('${t.$1}  ${t.$2.toInt()}dp', style: label),
                        ),
                      ),
                      const SizedBox(width: TashilSpacing.lg),
                      Container(
                        width: t.$2,
                        height: TashilSpacing.lg,
                        color: s.primary,
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        PlaygroundSection(
          title: 'TashilRadius',
          child: Wrap(
            spacing: TashilSpacing.lg,
            runSpacing: TashilSpacing.lg,
            children: [
              for (final t in radii)
                Column(
                  children: [
                    Container(
                      width: 96,
                      height: 72,
                      decoration: BoxDecoration(
                        color: s.secondaryContainer,
                        borderRadius: BorderRadius.all(Radius.circular(t.$2)),
                      ),
                    ),
                    const SizedBox(height: TashilSpacing.xs),
                    Directionality(
                      textDirection: TextDirection.ltr,
                      child: Text('${t.$1} ${t.$2.toInt()}', style: label),
                    ),
                  ],
                ),
            ],
          ),
        ),
        PlaygroundSection(
          title: 'TashilSizes',
          child: Wrap(
            spacing: TashilSpacing.lg,
            runSpacing: TashilSpacing.lg,
            children: [
              for (final t in sizes)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: t.$2.clamp(8, 240).toDouble(),
                      height: TashilSpacing.xl,
                      color: s.tertiaryContainer,
                    ),
                    const SizedBox(height: TashilSpacing.xs),
                    Directionality(
                      textDirection: TextDirection.ltr,
                      child: Text('${t.$1} ${t.$2.toInt()}', style: label),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ],
    );
  }
}
