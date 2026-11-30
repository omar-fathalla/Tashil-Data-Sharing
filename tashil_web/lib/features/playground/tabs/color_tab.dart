import 'package:flutter/material.dart';

import '../../../core/design/semantic_colors.dart';
import 'playground_widgets.dart';

class ColorTab extends StatelessWidget {
  const ColorTab({super.key});

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final semantic = TashilSemanticColors.of(context);
    final pairs = <(String, Color, Color)>[
      ('primary', s.primary, s.onPrimary),
      ('primaryContainer', s.primaryContainer, s.onPrimaryContainer),
      ('secondary', s.secondary, s.onSecondary),
      ('secondaryContainer', s.secondaryContainer, s.onSecondaryContainer),
      ('tertiary', s.tertiary, s.onTertiary),
      ('tertiaryContainer', s.tertiaryContainer, s.onTertiaryContainer),
      ('error', s.error, s.onError),
      ('errorContainer', s.errorContainer, s.onErrorContainer),
      ('surface', s.surface, s.onSurface),
      ('surfaceVariant text', s.surface, s.onSurfaceVariant),
      ('inverseSurface', s.inverseSurface, s.onInverseSurface),
    ];
    final surfaces = <(String, Color)>[
      ('surfaceContainerLowest', s.surfaceContainerLowest),
      ('surfaceContainerLow', s.surfaceContainerLow),
      ('surfaceContainer', s.surfaceContainer),
      ('surfaceContainerHigh', s.surfaceContainerHigh),
      ('surfaceContainerHighest', s.surfaceContainerHighest),
      ('outline', s.outline),
      ('outlineVariant', s.outlineVariant),
    ];
    return PlaygroundPage(
      children: [
        PlaygroundSection(
          title: 'أدوار ColorScheme',
          caption: 'كل خلفية مع لون الـ on بتاعها بس. الرقم هو نسبة التباين.',
          child: Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final p in pairs)
                ColorRoleTile(name: p.$1, color: p.$2, onColor: p.$3),
            ],
          ),
        ),
        PlaygroundSection(
          title: 'مستويات السطح',
          child: Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final p in surfaces)
                ColorRoleTile(name: p.$1, color: p.$2, onColor: s.onSurface),
            ],
          ),
        ),
        PlaygroundSection(
          title: 'الألوان الدلالية (TashilSemanticColors)',
          caption: 'نجاح وتحذير ومعلومة، ثابتين مش بيتبعوا لون الـ tenant.',
          child: Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final tone in TashilTone.values) ...[
                for (final (suffix, bg, fg) in [
                  (
                    '',
                    semantic.rolesFor(tone, s).color,
                    semantic.rolesFor(tone, s).onColor
                  ),
                  (
                    'Container',
                    semantic.rolesFor(tone, s).container,
                    semantic.rolesFor(tone, s).onContainer,
                  ),
                ])
                  ColorRoleTile(
                      name: '${tone.name}$suffix', color: bg, onColor: fg),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
