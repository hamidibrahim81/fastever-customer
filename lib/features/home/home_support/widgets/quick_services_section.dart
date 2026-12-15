part of '../../home_screen.dart';

// ----------------------------------------------------------------------
// Quick Services: a distinct, subtle lift-and-pulse on each card every 2s.
// Stagger the three cards inside one 2s cycle, rather than shaking them.
// Animation only repaints each card's transform and respects reduced motion.
// ----------------------------------------------------------------------
class _QuickServicePulseCard extends StatefulWidget {
  final int index;
  final Widget child;

  const _QuickServicePulseCard({
    required this.index,
    required this.child,
    super.key,
  });

  @override
  State<_QuickServicePulseCard> createState() => _QuickServicePulseCardState();
}

class _QuickServicePulseCardState extends State<_QuickServicePulseCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseController;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat();
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (reduceMotion) return widget.child;

    return AnimatedBuilder(
      animation: _pulseController,
      child: RepaintBoundary(child: widget.child),
      builder: (context, child) {
        // Each card animates for ~0.67s in sequence within the 2s cycle.
        final phase = ((_pulseController.value - widget.index / 3 + 1) % 1) * 3;
        final pulse = phase < 1 ? math.sin(phase * math.pi) : 0.0;
        return Transform.translate(
          offset: Offset(0, -6.0 * pulse),
          child: Transform.scale(
            scale: 1.0 + 0.045 * pulse,
            child: child,
          ),
        );
      },
    );
  }
}

