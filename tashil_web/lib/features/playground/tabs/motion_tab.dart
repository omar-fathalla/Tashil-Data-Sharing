import 'package:flutter/material.dart';

import '../../../core/design/motion.dart';
import '../../../core/design/tokens.dart';
import 'playground_widgets.dart';

class MotionTab extends StatelessWidget {
  const MotionTab({super.key});

  static const _springNames = <String>[
    'fastSpatial',
    'defaultSpatial',
    'slowSpatial',
    'fastEffects',
    'defaultEffects',
    'slowEffects',
    'standardFastSpatial',
    'standardDefaultSpatial',
    'standardSlowSpatial',
  ];
  static const _easingNames = <String>[
    'emphasized',
    'emphasizedDecelerate',
    'emphasizedAccelerate',
    'standard',
    'standardDecelerate',
    'standardAccelerate',
  ];

  @override
  Widget build(BuildContext context) {
    return PlaygroundPage(
      children: [
        PlaygroundSection(
          title: 'Springs (TashilSpring)',
          caption:
              'اضغط على الصف. الـ Spatial ممكن يعدّي الهدف شوية، الـ Effects لأ. '
              'لو إعداد "إيقاف الحركة" شغال الحركة بتتخطى.',
          child: Column(
            children: [
              for (var i = 0; i < TashilSpring.all.length; i++)
                _SpringRow(name: _springNames[i], spring: TashilSpring.all[i]),
            ],
          ),
        ),
        PlaygroundSection(
          title: 'Easing (TashilEasing)',
          child: Column(
            children: [
              for (var i = 0; i < TashilEasing.all.length; i++)
                _EasingRow(name: _easingNames[i], easing: TashilEasing.all[i]),
            ],
          ),
        ),
      ],
    );
  }
}

const double _maxTrackWidth = 320;
const double _labelWidth = 240;
const double _knob = 32;

/// Label + animated track. Side by side when there is room, stacked on narrow
/// windows so the track never overflows.
class _DemoRow extends StatelessWidget {
  const _DemoRow({
    required this.onTap,
    required this.label,
    required this.trackBuilder,
  });

  final VoidCallback onTap;
  final String label;
  final Widget Function(double track) trackBuilder;

  @override
  Widget build(BuildContext context) {
    final labelWidget = Directionality(
      textDirection: TextDirection.ltr,
      child: Text(label, style: Theme.of(context).textTheme.labelMedium),
    );
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding:
            const EdgeInsetsDirectional.symmetric(vertical: TashilSpacing.sm),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final sideBySide =
                constraints.maxWidth >= _labelWidth + TashilSpacing.lg + 200;
            if (sideBySide) {
              final track =
                  (constraints.maxWidth - _labelWidth - TashilSpacing.lg)
                      .clamp(0.0, _maxTrackWidth);
              return Row(
                children: [
                  SizedBox(width: _labelWidth, child: labelWidget),
                  const SizedBox(width: TashilSpacing.lg),
                  trackBuilder(track),
                ],
              );
            }
            final track = constraints.maxWidth.clamp(0.0, _maxTrackWidth);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                labelWidget,
                const SizedBox(height: TashilSpacing.xs),
                trackBuilder(track),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _SpringRow extends StatefulWidget {
  const _SpringRow({required this.name, required this.spring});

  final String name;
  final TashilSpring spring;

  @override
  State<_SpringRow> createState() => _SpringRowState();
}

class _SpringRowState extends State<_SpringRow>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller =
      AnimationController.unbounded(vsync: this);
  double _target = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _toggle() {
    _target = _target == 0 ? 1 : 0;
    if (TashilMotion.reduced(context)) {
      _controller.value = _target;
      return;
    }
    _controller.animateWith(
      widget.spring.simulate(
        from: _controller.value,
        to: _target,
        velocity: _controller.velocity,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    final effects = !widget.spring.overshoots;
    return _DemoRow(
      onTap: _toggle,
      label: '${widget.name}\n'
          '\u03B6 ${widget.spring.dampingRatio}  k ${widget.spring.stiffness.toInt()}  '
          '${widget.spring.duration.inMilliseconds}ms',
      trackBuilder: (track) => SizedBox(
        width: track,
        height: _knob,
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            final t = _controller.value;
            return Stack(
              children: [
                PositionedDirectional(
                  start: t * (track - _knob),
                  child: Opacity(
                    opacity: effects ? t.clamp(0.15, 1.0) : 1,
                    child: Container(
                      width: _knob,
                      height: _knob,
                      decoration: BoxDecoration(
                        color: color,
                        borderRadius: TashilRadius.mediumBorder,
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _EasingRow extends StatefulWidget {
  const _EasingRow({required this.name, required this.easing});

  final String name;
  final TashilEasing easing;

  @override
  State<_EasingRow> createState() => _EasingRowState();
}

class _EasingRowState extends State<_EasingRow>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller =
      AnimationController(vsync: this, value: 0);
  bool _forward = true;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _toggle() {
    final duration = TashilMotion.scaled(context, widget.easing.duration);
    if (duration == Duration.zero) {
      _controller.value = _forward ? 1 : 0;
    } else {
      _controller.animateTo(
        _forward ? 1 : 0,
        duration: duration,
        curve: widget.easing.curve,
      );
    }
    _forward = !_forward;
  }

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.tertiary;
    return _DemoRow(
      onTap: _toggle,
      label: '${widget.name}\n${widget.easing.duration.inMilliseconds}ms',
      trackBuilder: (track) => SizedBox(
        width: track,
        height: _knob,
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) => Stack(
            children: [
              PositionedDirectional(
                start: _controller.value * (track - _knob),
                child: Container(
                  width: _knob,
                  height: _knob,
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: TashilRadius.fullBorder,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
