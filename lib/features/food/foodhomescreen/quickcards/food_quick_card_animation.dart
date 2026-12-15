
import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Shared animation configuration for all five quick-access cards.
///
/// Preserves the original animation:
/// - 2-second complete cycle
/// - Sequential card animation
/// - 6-pixel upward movement
/// - 4.5% scale increase
class FoodQuickCardAnimation {
  FoodQuickCardAnimation._();

  static const int cardCount = 5;

  static const Duration duration = Duration(seconds: 2);

  static const double movement = 6.0;

  static const double scaleIncrease = 0.045;

  static double pulseFor({
    required double value,
    required int index,
  }) {
    final phase =
        ((value - index / cardCount + 1.0) % 1.0) * cardCount;

    if (phase >= 1.0) {
      return 0.0;
    }

    return math.sin(phase * math.pi);
  }
}

/// Lightweight animated card.
///
/// This widget does not create its own AnimationController.
/// All cards receive the same animation from their parent.
class FoodQuickAnimatedCard extends StatelessWidget {
  final Animation<double> animation;
  final int index;
  final bool animationEnabled;
  final Widget child;

  const FoodQuickAnimatedCard({
    super.key,
    required this.animation,
    required this.index,
    required this.animationEnabled,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final isolatedChild = RepaintBoundary(
      child: child,
    );

    if (!animationEnabled) {
      return isolatedChild;
    }

    return AnimatedBuilder(
      animation: animation,
      child: isolatedChild,
      builder: (context, cachedChild) {
        final pulse = FoodQuickCardAnimation.pulseFor(
          value: animation.value,
          index: index,
        );

        // Avoid unnecessary transform widgets when this
        // particular card is not actively animating.
        if (pulse <= 0.0) {
          return cachedChild!;
        }

        return Transform.translate(
          offset: Offset(
            0,
            -FoodQuickCardAnimation.movement * pulse,
          ),
          child: Transform.scale(
            scale: 1.0 +
                FoodQuickCardAnimation.scaleIncrease * pulse,
            alignment: Alignment.center,
            child: cachedChild,
          ),
        );
      },
    );
  }
}
