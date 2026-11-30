import 'package:flutter/material.dart';

import '../tokens.dart';
import 'tashil_status_tag.dart';

/// Inline message that stays on the page until the cause is gone or the user
/// dismisses it (guide 5.6: a persistent state, unlike a snackbar).
///
/// The tone sets the container colours and the default icon; the icon and the
/// words, not the colour, carry the meaning. Announced politely to screen
/// readers.
class TashilBanner extends StatelessWidget {
  const TashilBanner({
    super.key,
    required this.message,
    this.title,
    this.tone = TashilStatusTone.info,
    this.icon,
    this.actionLabel,
    this.onAction,
    this.onDismiss,
  });

  final String message;
  final String? title;
  final TashilStatusTone tone;
  final IconData? icon;
  final String? actionLabel;
  final VoidCallback? onAction;
  final VoidCallback? onDismiss;

  static IconData defaultIcon(TashilStatusTone tone) => switch (tone) {
        TashilStatusTone.success => Icons.check_circle_rounded,
        TashilStatusTone.warning => Icons.warning_rounded,
        TashilStatusTone.error => Icons.error_rounded,
        TashilStatusTone.info || TashilStatusTone.neutral => Icons.info_rounded,
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (background, foreground) = TashilStatusTag.colorsFor(context, tone);
    return Semantics(
      container: true,
      liveRegion: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: background,
          borderRadius: TashilRadius.mediumBorder,
        ),
        child: Padding(
          padding: const EdgeInsetsDirectional.symmetric(
            horizontal: TashilSpacing.lg,
            vertical: TashilSpacing.md,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ExcludeSemantics(
                child: Icon(
                  icon ?? defaultIcon(tone),
                  color: foreground,
                  size: 24.0,
                ),
              ),
              const SizedBox(width: TashilSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (title != null)
                      Text(
                        title!,
                        style: theme.textTheme.titleSmall
                            ?.copyWith(color: foreground),
                      ),
                    Text(
                      message,
                      style: theme.textTheme.bodyMedium
                          ?.copyWith(color: foreground),
                    ),
                  ],
                ),
              ),
              if (actionLabel != null && onAction != null)
                TextButton(
                  onPressed: onAction,
                  style: TextButton.styleFrom(foregroundColor: foreground),
                  child: Text(actionLabel!),
                ),
              if (onDismiss != null)
                IconButton(
                  tooltip: 'إغلاق',
                  onPressed: onDismiss,
                  color: foreground,
                  icon: const Icon(Icons.close_rounded),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
