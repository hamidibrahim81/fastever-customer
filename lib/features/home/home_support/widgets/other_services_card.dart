part of '../../home_screen.dart';

// ----------------------------------------------------------------------
// Lightweight discovery card: one entrance and a brief shake every 2 seconds.
// Animation rebuilds only the card transform, not the HomeScreen/Firestore UI.
// ----------------------------------------------------------------------
class _ExploreMoreAnimatedCard extends StatefulWidget {
  final String image;
  final VoidCallback onTap;

  const _ExploreMoreAnimatedCard({required this.image, required this.onTap});

  @override
  State<_ExploreMoreAnimatedCard> createState() =>
      _ExploreMoreAnimatedCardState();
}

class _ExploreMoreAnimatedCardState extends State<_ExploreMoreAnimatedCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _shakeController;

  @override
  void initState() {
    super.initState();
    _shakeController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat();
  }

  @override
  void dispose() {
    _shakeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: reduceMotion ? 1 : 0, end: 1),
      duration: const Duration(milliseconds: 1450),
      curve: Curves.easeOutCubic,
      builder: (context, progress, child) => Opacity(
        opacity: progress,
        child: Transform.translate(
          offset: Offset(0, (1 - progress) * 36),
          child: child,
        ),
      ),
      child: AnimatedBuilder(
        animation: _shakeController,
        builder: (context, child) {
          // Small movement for the first 0.3 seconds of each 2-second cycle.
          final phase = _shakeController.value;
          final shake = reduceMotion || phase >= 0.15
              ? 0.0
              : math.sin(phase / 0.15 * math.pi) *
                  math.sin(phase / 0.15 * 6 * math.pi) * 3.0;
          return Transform.translate(offset: Offset(shake, 0), child: child);
        },
        child: RepaintBoundary(
          child: Material(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: widget.onTap,
              child: SizedBox(
                height: 150,
                width: double.infinity,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Image.asset(
                      widget.image,
                      cacheWidth: _HomeCacheService.wideImageWidth,
                      fit: BoxFit.cover,
                      excludeFromSemantics: true,
                      errorBuilder: (context, error, stackTrace) =>
                          const ColoredBox(color: Color(0xFF111827)),
                    ),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [Colors.black.withOpacity(0.75),
                            Colors.black.withOpacity(0.3)],
                          begin: Alignment.centerLeft,
                          end: Alignment.centerRight,
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                      child: Row(
                        children: [
                          const Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text('Other Services', style: TextStyle(
                                  color: Colors.white, fontWeight: FontWeight.bold,
                                  fontSize: 18, letterSpacing: -0.5)),
                                SizedBox(height: 4),
                                Text('Home Services, Laundry, Pharmacy & more.',
                                  style: TextStyle(color: Colors.white70,
                                    fontSize: 12, fontWeight: FontWeight.w500)),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          Semantics(
                            label: 'Explore Now',
                            child: Container(
                              padding: const EdgeInsets.all(10),
                              decoration: const BoxDecoration(
                                color: AppColors.accent, shape: BoxShape.circle),
                              child: const Icon(Icons.arrow_forward_rounded,
                                color: Colors.white, size: 18),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

