import 'package:flutter/material.dart';

import '../design/components/tashil_states.dart';
import '../theme/m3_shape.dart';
import 'app_icons.dart';

/// Centered empty state (icon, title, optional message + action).
/// Kept for existing callers; renders a [TashilEmptyState].
class M3EmptyState extends StatelessWidget {
  const M3EmptyState({
    super.key,
    required this.title,
    this.message,
    this.icon = AppIcons.empty,
    this.action,
  });

  final String title;
  final String? message;
  final IconData icon;
  final Widget? action;

  @override
  Widget build(BuildContext context) => TashilEmptyState(
        title: title,
        message: message,
        icon: icon,
        action: action,
      );
}

/// Loading state: linear (inline/top of section) or circular (centered).
class M3LoadingState extends StatelessWidget {
  const M3LoadingState({super.key, this.message, this.linear = false});

  final String? message;
  final bool linear;

  @override
  Widget build(BuildContext context) =>
      TashilLoadingState(message: message, linear: linear);
}

/// Skeleton placeholder shown in place of a value while it loads, so stale
/// numbers are never displayed.
class M3SkeletonBox extends StatelessWidget {
  const M3SkeletonBox(
      {super.key, this.width, this.height = 16.0, this.borderRadius});

  final double? width;
  final double height;
  final BorderRadius? borderRadius;

  @override
  Widget build(BuildContext context) => TashilSkeleton(
        width: width,
        height: height,
        borderRadius: borderRadius ?? M3Shape.radiusSm,
      );
}

/// Full-section error state with optional retry.
class M3ErrorState extends StatelessWidget {
  const M3ErrorState({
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
  Widget build(BuildContext context) => TashilErrorState(
        title: title,
        message: message,
        onRetry: onRetry,
        retryLabel: retryLabel,
      );
}

/// Inline M3 [MaterialBanner] for connection / server errors.
/// Replaces the old ServerDisconnectedCard.
class M3ErrorBanner extends StatelessWidget {
  const M3ErrorBanner({
    super.key,
    this.title = 'تعذر الاتصال بالخادم',
    this.message,
    this.technicalDetails,
    this.onRetry,
    this.onDismiss,
    this.retryLabel = 'إعادة المحاولة',
    this.icon = AppIcons.cloudOff,
  });

  final String title;
  final String? message;
  final String? technicalDetails;
  final VoidCallback? onRetry;
  final VoidCallback? onDismiss;
  final String retryLabel;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final actions = <Widget>[
      if (onDismiss != null)
        TextButton(onPressed: onDismiss, child: const Text('إغلاق')),
      if (onRetry != null)
        TextButton(onPressed: onRetry, child: Text(retryLabel)),
    ];
    return MaterialBanner(
      backgroundColor: cs.errorContainer,
      leading: Icon(icon, color: cs.onErrorContainer),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title,
              style: theme.textTheme.titleSmall
                  ?.copyWith(color: cs.onErrorContainer)),
          if (message != null)
            Text(message!,
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: cs.onErrorContainer)),
          if (technicalDetails != null)
            Text(technicalDetails!,
                style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.onErrorContainer, fontFamily: 'monospace')),
        ],
      ),
      actions: actions.isEmpty ? const [SizedBox.shrink()] : actions,
    );
  }
}
