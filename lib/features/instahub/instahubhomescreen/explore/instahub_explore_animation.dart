part of '../../InstantOrderHomeScreen.dart';

class InstaHubExploreAnimation extends StatefulWidget {
  final VoidCallback onTap;
  const InstaHubExploreAnimation({super.key, required this.onTap});
  @override
  State<InstaHubExploreAnimation> createState() => _InstaHubExploreAnimationState();
}

class _InstaHubExploreAnimationState extends State<InstaHubExploreAnimation>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _animation;
  bool _foreground = true;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _animation = AnimationController(vsync: this, duration: const Duration(milliseconds: 3600));
  }
  @override
  void didChangeDependencies() { super.didChangeDependencies(); _sync(); }
  void _sync() {
    final enabled = _foreground && TickerMode.of(context) && !MediaQuery.of(context).disableAnimations;
    if (enabled && !_animation.isAnimating) { _animation.repeat(); }
    if (!enabled) { _animation.stop(); _animation.value = 0; }
  }
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (mounted) { _sync(); setState(() {}); }
  }
  @override
  void dispose() { WidgetsBinding.instance.removeObserver(this); _animation.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) {
    final animate = _foreground && TickerMode.of(context) && !MediaQuery.of(context).disableAnimations;
    return Semantics(
      button: true,
      label: 'Explore InstaHub',
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: widget.onTap,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: 120,
                child: Row(children: [
                  RepaintBoundary(child: Lottie.asset(
                    'assets/animations/instahub2.json',
                    width: 112, height: 120, fit: BoxFit.contain,
                    animate: animate,
                    errorBuilder: (_, __, ___) => const SizedBox(width: 112, height: 120),
                  )),
                  const SizedBox(width: 30),
                  Expanded(child: RepaintBoundary(child: Align(
                    alignment: Alignment.centerLeft,
                    child: FittedBox(fit: BoxFit.scaleDown, child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _animatedWord('Explore', const Color(0xFFFFFAEE), 0),
                        _animatedWord('InstaHub', const Color(0xFFF4D58A), 0.12),
                      ],
                    )),
                  ))),
                  const SizedBox(width: 8),
                ]),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _animatedWord(String word, Color color, double delay) {
    final style = GoogleFonts.montserrat(
      fontSize: 46, fontWeight: FontWeight.w800,
      height: 1.12, letterSpacing: -0.8, color: color,
    );
    const palette = <Color>[
      Color(0xFFFFFAEE), Color(0xFFFFD36A),
      Color(0xFFFF8290), Color(0xFF9EF0C2),
    ];
    return AnimatedBuilder(
      animation: _animation,
      builder: (_, __) => Row(
        mainAxisSize: MainAxisSize.min,
        children: List.generate(word.length, (i) {
          final phase = (_animation.value - delay - i * 0.055) % 1.0;
          final position = phase * palette.length;
          final index = position.floor() % palette.length;
          final fraction = position - position.floor();
          final animatedColor = Color.lerp(
            palette[index], palette[(index + 1) % palette.length],
            Curves.easeInOut.transform(fraction),
          );
          return Text(word[i], style: style.copyWith(
            color: _animation.isAnimating ? animatedColor : color,
          ));
        }),
      ),
    );
  }
}
