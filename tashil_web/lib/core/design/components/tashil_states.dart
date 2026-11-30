import 'package:flutter/material.dart';

import '../tokens.dart';

/// Centered empty state: icon, title, optional message and action
/// (guide 5.6: say what is missing and what to do next).
class TashilEmptyState extends StatelessWidget {
  const TashilEmptyState({
    super.key,
    required this.title,
    this.message,
    this.icon = Icons.inbox_rounded,
    this.action,
  });

  final String title;
  final String? message;
  final IconData icon;

  /// The one next step ("رفع ملف"), when there is one.
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return _CenteredState(
      icon: icon,
      iconColor: Theme.of(context).colorScheme.onSurfaceVariant,
      title: title,
      message: message,
      action: action,
    );
  }
}

/// Full-section error with an optional retry.
class TashilErrorState extends StatelessWidget {
  const TashilErrorState({
    super.key,
    required this.title,
    this.message,
    this.onRetry,
    this.retryLabel = 'إعادة المحاولة',
  });

  final String title;
  final String? message;
  final VoidCallback? onRetry;
  final String retryLabel;

  @override
  Widget build(BuildContext context) {
    return _CenteredState(
      icon: Icons.error_rounded,
      iconColor: Theme.of(context).colorScheme.error,
      title: title,
      message: message,
      announce: true,
      action: onRetry == null
          ? null
          : FilledButton.tonalIcon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded),
              label: Text(retryLabel),
            ),
    );
  }
}

class _CenteredState extends StatelessWidget {
  const _CenteredState({
    required this.icon,
    required this.iconColor,
    required this.title,
    this.message,
    this.action,
    this.announce = false,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final String? message;
  final Widget? action;
  final bool announce;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(TashilSpacing.xl),
        child: Semantics(
          container: true,
          liveRegion: announce,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ExcludeSemantics(
                child: Icon(icon, size: 48.0, color: iconColor),
              ),
              const SizedBox(height: TashilSpacing.lg),
              Text(
                title,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium,
              ),
              if (message != null) ...[
                const SizedBox(height: TashilSpacing.sm),
                Text(
                  message!,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium,
                ),
              ],
              if (action != null) ...[
                const SizedBox(height: TashilSpacing.lg),
                action!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Loading state: linear (inline, top of a section) or circular (centered).
/// Announces [message] (or "جارٍ التحميل") to screen readers.
class TashilLoadingState extends StatelessWidget {
  const TashilLoadingState({super.key, this.message, this.linear = false});

  final String? message;
  final bool linear;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final label = message ?? 'جارٍ التحميل';
    if (linear) {
      return Semantics(
        label: label,
        liveRegion: true,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const LinearProgressIndicator(),
            if (message != null)
              Padding(
                padding: const EdgeInsets.only(top: TashilSpacing.sm),
                child: Text(message!, style: theme.textTheme.bodySmall),
              ),
          ],
        ),
      );
    }
    return Center(
      child: Semantics(
        label: label,
        liveRegion: true,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            if (message != null) ...[
              const SizedBox(height: TashilSpacing.lg),
              Text(
                message!,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Placeholder block shown in place of a value while it loads, so a stale
/// number is never displayed. Static on purpose: no shimmer to tune for
/// reduced motion.
class TashilSkeleton extends StatelessWidget {
  const TashilSkeleton({
    super.key,
    this.width,
    this.height = 16.0,
    this.borderRadius = TashilRadius.smallBorder,
  });

  final double? width;
  final double height;
  final BorderRadius borderRadius;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'جارٍ التحميل',
      child: Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          borderRadius: borderRadius,
        ),
      ),
    );
  }
}
