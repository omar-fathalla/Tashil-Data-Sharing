import 'package:flutter/material.dart';

import '../tokens.dart';

enum TashilCardVariant { filled, outlined, elevated }

/// Card (guide C-22) with the three M3 variants, 12dp corners and 16dp
/// padding. Pass [onTap] to make the whole card a button: it gets ink, focus
/// and button semantics.
///
/// Outlined is the default on regular backgrounds; elevated is for cards that
/// sit over images or other content.
class TashilCard extends StatelessWidget {
  const TashilCard({
    super.key,
    required this.child,
    this.variant = TashilCardVariant.outlined,
    this.padding = const EdgeInsets.all(TashilSpacing.lg),
    this.margin,
    this.onTap,
    this.clip = Clip.antiAlias,
    this.semanticsLabel,
  });

  const TashilCard.filled({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(TashilSpacing.lg),
    this.margin,
    this.onTap,
    this.clip = Clip.antiAlias,
    this.semanticsLabel,
  }) : variant = TashilCardVariant.filled;

  const TashilCard.outlined({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(TashilSpacing.lg),
    this.margin,
    this.onTap,
    this.clip = Clip.antiAlias,
    this.semanticsLabel,
  }) : variant = TashilCardVariant.outlined;

  final Widget child;
  final TashilCardVariant variant;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final VoidCallback? onTap;
  final Clip clip;

  /// Label read for a tappable card (defaults to its text content).
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget content = Padding(padding: padding, child: child);
    if (onTap != null) {
      content = Semantics(
        button: true,
        label: semanticsLabel,
        child: InkWell(onTap: onTap, child: content),
      );
    }
    return switch (variant) {
      TashilCardVariant.filled => Card.filled(
          color: scheme.surfaceContainerHighest,
          shape: TashilRadius.mediumShape,
          margin: margin,
          clipBehavior: clip,
          child: content,
        ),
      TashilCardVariant.elevated => Card(
          elevation: 1.0,
          color: scheme.surfaceContainerLow,
          shape: TashilRadius.mediumShape,
          margin: margin,
          clipBehavior: clip,
          child: content,
        ),
      TashilCardVariant.outlined => Card.outlined(
          margin: margin,
          clipBehavior: clip,
          child: content,
        ),
    };
  }
}
