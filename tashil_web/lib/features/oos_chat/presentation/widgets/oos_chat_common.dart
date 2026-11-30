import 'package:flutter/material.dart';

import '../../../../core/design/semantic_colors.dart';
import '../../../../core/design/tokens.dart';

/// Colour pair for a server tone / severity, resolved from theme roles only.
class OosToneColors {
  const OosToneColors({
    required this.accent,
    required this.container,
    required this.onContainer,
  });

  /// Solid colour for icons and strokes (contrast against the surface).
  final Color accent;
  final Color container;
  final Color onContainer;

  static OosToneColors neutral(ColorScheme cs) => OosToneColors(
        accent: cs.onSurfaceVariant,
        container: cs.surfaceContainerHigh,
        onContainer: cs.onSurface,
      );

  static OosToneColors forTone(BuildContext context, TashilTone tone) {
    final cs = Theme.of(context).colorScheme;
    final roles = TashilSemanticColors.of(context).rolesFor(tone, cs);
    return OosToneColors(
      accent: roles.color,
      container: roles.container,
      onContainer: roles.onContainer,
    );
  }

  /// KPI chip tones: neutral | positive | warning | critical.
  static OosToneColors forKpi(BuildContext context, String tone) =>
      switch (tone) {
        'positive' => forTone(context, TashilTone.success),
        'warning' => forTone(context, TashilTone.warning),
        'critical' => forTone(context, TashilTone.error),
        _ => neutral(Theme.of(context).colorScheme),
      };

  /// Finding severities: critical | warning | info | positive.
  static OosToneColors forSeverity(BuildContext context, String severity) =>
      switch (severity) {
        'critical' => forTone(context, TashilTone.error),
        'warning' => forTone(context, TashilTone.warning),
        'positive' => forTone(context, TashilTone.success),
        _ => forTone(context, TashilTone.info),
      };

  static IconData severityIcon(String severity) => switch (severity) {
        'critical' => Icons.error_rounded,
        'warning' => Icons.warning_amber_rounded,
        'positive' => Icons.check_circle_rounded,
        _ => Icons.info_rounded,
      };
}

/// Small read-only status label. Shapes and icons carry the meaning as well as
/// colour; this is a label, not a chip, so it is not tappable.
class OosTag extends StatelessWidget {
  const OosTag({
    super.key,
    required this.label,
    this.icon,
    this.colors,
  });

  final String label;
  final IconData? icon;
  final OosToneColors? colors;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = colors ?? OosToneColors.neutral(theme.colorScheme);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.container,
        borderRadius: TashilRadius.smallBorder,
      ),
      child: Padding(
        padding: const EdgeInsetsDirectional.symmetric(
          horizontal: TashilSpacing.sm,
          vertical: TashilSpacing.xs,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: TashilSizes.iconDense, color: c.accent),
              const SizedBox(width: TashilSpacing.xs),
            ],
            Flexible(
              child: Text(
                label,
                style:
                    theme.textTheme.labelMedium?.copyWith(color: c.onContainer),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Inline status banner for chat outcomes (insufficient data, refused, quota,
/// errors, disabled). A banner, not a snackbar: the state stays visible.
class OosBanner extends StatelessWidget {
  const OosBanner({
    super.key,
    required this.tone,
    required this.icon,
    required this.title,
    this.body,
    this.actions = const [],
    this.bannerKey,
  });

  final TashilTone tone;
  final IconData icon;
  final String title;
  final String? body;
  final List<Widget> actions;
  final Key? bannerKey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = OosToneColors.forTone(context, tone);
    return Semantics(
      container: true,
      liveRegion: true,
      child: DecoratedBox(
        key: bannerKey,
        decoration: BoxDecoration(
          color: c.container,
          borderRadius: TashilRadius.mediumBorder,
        ),
        child: Padding(
          padding: TashilSpacing.allLg,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: c.accent, size: TashilSizes.icon),
              const SizedBox(width: TashilSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.titleSmall
                          ?.copyWith(color: c.onContainer),
                    ),
                    if (body != null && body!.isNotEmpty) ...[
                      const SizedBox(height: TashilSpacing.xs),
                      Text(
                        body!,
                        style: theme.textTheme.bodyMedium
                            ?.copyWith(color: c.onContainer),
                      ),
                    ],
                    if (actions.isNotEmpty) ...[
                      const SizedBox(height: TashilSpacing.md),
                      Wrap(
                        spacing: TashilSpacing.sm,
                        runSpacing: TashilSpacing.sm,
                        children: actions,
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Section heading used inside a report.
class OosSectionTitle extends StatelessWidget {
  const OosSectionTitle(this.text, {super.key, this.icon});

  final String text;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsetsDirectional.only(
        top: TashilSpacing.xl,
        bottom: TashilSpacing.md,
      ),
      child: Row(
        children: [
          if (icon != null) ...[
            Icon(icon,
                size: TashilSizes.icon, color: theme.colorScheme.primary),
            const SizedBox(width: TashilSpacing.sm),
          ],
          Expanded(
            child: Semantics(
              header: true,
              child: Text(text, style: theme.textTheme.titleMedium),
            ),
          ),
        ],
      ),
    );
  }
}

/// `yyyy-MM-dd HH:mm` in local time. Avoids intl, whose locale data the app
/// never initializes.
String oosFormatStamp(DateTime d) {
  final local = d.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${local.year}-${two(local.month)}-${two(local.day)} '
      '${two(local.hour)}:${two(local.minute)}';
}
