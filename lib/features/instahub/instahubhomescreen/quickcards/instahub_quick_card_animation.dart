
import 'dart:math' as math;
import 'package:flutter/material.dart';

class InstaHubQuickCardAnimation extends StatelessWidget {
  final Animation<double> animation;
  final int index;
  final bool enabled;
  final Widget child;

  const InstaHubQuickCardAnimation({
    super.key,
    required this.animation,
    required this.index,
    required this.child,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    if (!enabled) {
      return child;
    }

    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, child) {
        final phase =
            animation.value * 2 * math.pi -
            index * 0.65;

        final wave = (math.sin(phase) + 1) / 2;

        final offsetY = -6.0 * wave;
        final scale = 1.0 + (0.045 * wave);

        return Transform.translate(
          offset: Offset(0, offsetY),
          child: Transform.scale(
            scale: scale,
            alignment: Alignment.center,
            child: child,
          ),
        );
      },
    );
  }
}
