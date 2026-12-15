part of '../../home_screen.dart';

// ----------------------------------------------------------------------
// Home Screen Module
// ----------------------------------------------------------------------
// Location gate presentation only. No additional startup delay or GPS requests.
class _LocationFoodOrbitLoader extends StatefulWidget {
  const _LocationFoodOrbitLoader();

  @override
  State<_LocationFoodOrbitLoader> createState() => _LocationFoodOrbitLoaderState();
}

class _LocationFoodOrbitLoaderState extends State<_LocationFoodOrbitLoader>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 7),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.stop();
      _controller.value = 0;
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const gold = Color(0xFFFFB800);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text.rich(TextSpan(
                  style: TextStyle(fontSize: 30, fontWeight: FontWeight.w900,
                    fontStyle: FontStyle.italic, color: Color(0xFF171717)),
                  children: [TextSpan(text: 'FAST'),
                    TextSpan(text: 'ever', style: TextStyle(color: gold))],
                )),
                const SizedBox(height: 30),
                AnimatedBuilder(
                  animation: _controller,
                  child: const Icon(Icons.location_on_rounded, color: gold, size: 36),
                  builder: (context, child) => Transform.translate(
                    offset: Offset(0, reduceMotion ? 0 : -5 * (1 - math.cos(_controller.value * 10 * math.pi)) / 2),
                    child: child,
                  ),
                ),
                const SizedBox(height: 12),
                const Text('Finding your location', textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 23, fontWeight: FontWeight.w800,
                    color: Color(0xFF171717))),
                const SizedBox(height: 8),
                const Text('Checking available services near your location.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 14, height: 1.5, color: Color(0xFF6B7280))),
                const SizedBox(height: 24),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 240),
                  child: AspectRatio(
                    aspectRatio: 1,
                    child: RepaintBoundary(
                      child: AnimatedBuilder(
                        animation: _controller,
                        builder: (context, _) {
                          final t = _controller.value;
                          return LayoutBuilder(builder: (context, constraints) {
                            final size = constraints.maxWidth;
                            final center = size / 2;
                            final radius = size * .39;
                            final iconSize = size * .15;
                            const foods = ['\u{1F355}', '\u{1F35F}', '\u{1F964}', '\u{1F6CD}\u{FE0F}'];
                            return ExcludeSemantics(child: Stack(
                              alignment: Alignment.center,
                              children: [
                                if (!reduceMotion)
                                  for (var i = 0; i < 2; i++)
                                    Builder(builder: (_) {
                                      final phase = (t * 3 + i * .5) % 1;
                                      final diameter = size * (.32 + .62 * phase);
                                      return Container(
                                        width: diameter, height: diameter,
                                        decoration: BoxDecoration(shape: BoxShape.circle,
                                          border: Border.all(color: gold.withOpacity(.55 * (1 - phase)), width: 2)),
                                      );
                                    }),
                                for (var i = 0; i < foods.length; i++)
                                  Positioned(
                                    left: center + radius * math.cos(2 * math.pi * (t + i / 4) - math.pi / 2) - iconSize / 2,
                                    top: center + radius * math.sin(2 * math.pi * (t + i / 4) - math.pi / 2) - iconSize / 2,
                                    child: SizedBox(width: iconSize, height: iconSize,
                                      child: FittedBox(child: Text(foods[i]))),
                                  ),
                                Transform.scale(
                                  scale: reduceMotion ? 1 : 1 + .10 * math.sin(t * 10 * math.pi),
                                  child: SizedBox(width: size * .36, height: size * .36,
                                    child: const FittedBox(child: Text('\u{1F354}'))),
                                ),
                              ],
                            ));
                          });
                        },
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                const Text('Good things are getting closer...',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: Color(0xFF6B7280))),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

