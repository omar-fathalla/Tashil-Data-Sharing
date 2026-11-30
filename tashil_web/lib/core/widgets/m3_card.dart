import 'package:flutter/material.dart';

import '../design/components/tashil_card.dart';
import '../theme/m3_spacing.dart';

enum M3CardVariant { filled, outlined, elevated }

/// M3 card with the three spec variants. Kept for existing callers; renders a
/// [TashilCard] (same 12dp corners and 16dp default padding as before).
class M3Card extends StatelessWidget {
  const M3Card({
    super.key,
    required this.child,
    this.variant = M3CardVariant.outlined,
    this.padding = M3Spacing.pSm,
    this.onTap,
    this.clip = Clip.antiAlias,
  });

  const M3Card.filled({
    super.key,
    required this.child,
    this.padding = M3Spacing.pSm,
    this.onTap,
    this.clip = Clip.antiAlias,
  }) : variant = M3CardVariant.filled;

  const M3Card.outlined({
    super.key,
    required this.child,
    this.padding = M3Spacing.pSm,
    this.onTap,
    this.clip = Clip.antiAlias,
  }) : variant = M3CardVariant.outlined;

  final Widget child;
  final M3CardVariant variant;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Clip clip;

  @override
  Widget build(BuildContext context) => TashilCard(
        variant: switch (variant) {
          M3CardVariant.filled => TashilCardVariant.filled,
          M3CardVariant.outlined => TashilCardVariant.outlined,
          M3CardVariant.elevated => TashilCardVariant.elevated,
        },
        padding: padding,
        onTap: onTap,
        clip: clip,
        child: child,
      );
}
