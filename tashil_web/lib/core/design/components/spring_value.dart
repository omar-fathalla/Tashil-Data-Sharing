import 'package:flutter/widgets.dart';

import '../motion.dart';

/// Animates a single number toward [value] with a [TashilSpring] and hands the
/// current number to [builder] on every frame.
///
/// Used for shape morphs (corner radius of pressed or selected controls). The
/// value may overshoot the target with spatial springs, so callers clamp it
/// where a negative number is not valid. With "remove animations" turned on the
/// value jumps straight to the target.
class TashilSpringValue extends StatefulWidget {
  const TashilSpringValue({
    super.key,
    required this.value,
    required this.builder,
    this.spring = TashilSpring.fastSpatial,
    this.child,
  });

  final double value;
  final TashilSpring spring;
  final Widget Function(BuildContext context, double value, Widget? child)
      builder;
  final Widget? child;

  @override
  State<TashilSpringValue> createState() => _TashilSpringValueState();
}

class _TashilSpringValueState extends State<TashilSpringValue>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController.unbounded(
      vsync: this,
      value: widget.value,
    );
  }

  @override
  void didUpdateWidget(TashilSpringValue oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value == widget.value) return;
    if (TashilMotion.reduced(context)) {
      _controller.value = widget.value;
      return;
    }
    _controller.animateWith(
      widget.spring.simulate(
        from: _controller.value,
        to: widget.value,
        velocity: _controller.velocity,
      ),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _controller,
        child: widget.child,
        builder: (context, child) =>
            widget.builder(context, _controller.value, child),
      );
}
