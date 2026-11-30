import 'package:flutter/material.dart';

import '../../../core/design/tokens.dart';

String hexOf(Color c) =>
    '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

/// Scrollable page body with the standard 24dp margin used by every tab.
class PlaygroundPage extends StatelessWidget {
  const PlaygroundPage({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsetsDirectional.all(TashilSpacing.xl),
      children: [
        for (final child in children) ...[
          child,
          const SizedBox(height: TashilSpacing.xl),
        ],
      ],
    );
  }
}

class PlaygroundSection extends StatelessWidget {
  const PlaygroundSection({
    super.key,
    required this.title,
    this.caption,
    required this.child,
  });

  final String title;
  final String? caption;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: theme.textTheme.titleLarge),
        if (caption != null) ...[
          const SizedBox(height: TashilSpacing.xs),
          Text(
            caption!,
            style: theme.textTheme.bodyMedium
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ],
        const SizedBox(height: TashilSpacing.md),
        child,
      ],
    );
  }
}

/// A colour chip showing its role name, hex and the contrast ratio against the
/// colour that is drawn on it.
class ColorRoleTile extends StatelessWidget {
  const ColorRoleTile({
    super.key,
    required this.name,
    required this.color,
    required this.onColor,
  });

  final String name;
  final Color color;
  final Color onColor;

  @override
  Widget build(BuildContext context) {
    final ratio = TashilContrast.ratio(color, onColor);
    final style =
        Theme.of(context).textTheme.labelMedium?.copyWith(color: onColor);
    return Container(
      width: 168,
      height: 72,
      padding: const EdgeInsetsDirectional.all(TashilSpacing.sm),
      decoration: BoxDecoration(
        color: color,
        borderRadius: TashilRadius.mediumBorder,
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(name,
              style: style, maxLines: 1, overflow: TextOverflow.ellipsis),
          Directionality(
            textDirection: TextDirection.ltr,
            child: Text(
              '${hexOf(color)}  ${ratio.toStringAsFixed(1)}:1',
              style: style,
            ),
          ),
        ],
      ),
    );
  }
}
