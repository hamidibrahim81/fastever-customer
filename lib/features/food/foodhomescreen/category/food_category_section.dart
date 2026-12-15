
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lottie/lottie.dart';

import 'food_category_list.dart';

// ======================================================
// FASTEVER FOOD CATEGORY SECTION
// ======================================================

class FoodCategorySection extends StatefulWidget {
  final ValueChanged<String> onCategoryTap;

  const FoodCategorySection({
    super.key,
    required this.onCategoryTap,
  });

  @override
  State<FoodCategorySection> createState() =>
      _FoodCategorySectionState();
}

class _FoodCategorySectionState
    extends State<FoodCategorySection>
    with WidgetsBindingObserver {
  bool _expanded = false;

  bool _appActive = true;

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addObserver(this);

    final lifecycle =
        WidgetsBinding.instance.lifecycleState;

    _appActive = lifecycle == null ||
        lifecycle == AppLifecycleState.resumed;
  }

  // ====================================================
  // EXPAND / COLLAPSE
  // ====================================================

  void _toggleCategories() {
    if (!mounted) return;

    // Rebuild only this category section.
    // FoodHomeScreen does not rebuild.

    setState(() {
      _expanded = !_expanded;
    });
  }

  // ====================================================
  // APPLICATION LIFECYCLE
  // ====================================================

  @override
  void didChangeAppLifecycleState(
    AppLifecycleState state,
  ) {
    final active =
        state == AppLifecycleState.resumed;

    if (!mounted || active == _appActive) {
      return;
    }

    setState(() {
      _appActive = active;
    });
  }

  // ====================================================
  // CATEGORY HEADING
  // ====================================================

  Widget _buildHeading() {
    return Semantics(
      button: true,
      label: _expanded
          ? 'Hide food categories'
          : 'Show food categories',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _toggleCategories,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final sideWidth =
                (constraints.maxWidth * 0.23)
                    .clamp(52.0, 104.0)
                    .toDouble();

            return Row(
              children: [
                _CategoryMascot(
                  asset:
                      'assets/animations/burger.json',
                  width: sideWidth,
                ),

                Expanded(
                  child: RepaintBoundary(
                    child: _PremiumCategoryHeading(
                      expanded: _expanded,
                    ),
                  ),
                ),

                _CategoryMascot(
                  asset:
                      'assets/animations/pizza.json',
                  width: sideWidth,
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  // ====================================================
  // BUILD
  // ====================================================

  @override
  Widget build(BuildContext context) {
    final parentTickerEnabled =
        TickerMode.of(context);

    return TickerMode(
      enabled: parentTickerEnabled && _appActive,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildHeading(),

          if (_expanded) ...[
            const SizedBox(height: 4),

            ClipRRect(
              borderRadius:
                  BorderRadius.circular(14),
              child: RepaintBoundary(
                child: FoodCategoryList(
                  onCategoryTap:
                      widget.onCategoryTap,
                ),
              ),
            ),

            const SizedBox(height: 8),
          ],
        ],
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);

    super.dispose();
  }
}

// ======================================================
// BURGER AND PIZZA MASCOTS
// ======================================================

class _CategoryMascot extends StatelessWidget {
  final String asset;

  final double width;

  const _CategoryMascot({
    required this.asset,
    required this.width,
  });

  @override
  Widget build(BuildContext context) {
    final animate =
        TickerMode.of(context) &&
        !MediaQuery.of(context).disableAnimations;

    return SizedBox(
      width: width,
      height: 130,
      child: RepaintBoundary(
        child: Lottie.asset(
          asset,
          fit: BoxFit.contain,
          animate: animate,
          repeat: true,
          errorBuilder: (
            context,
            error,
            stackTrace,
          ) {
            return const SizedBox.shrink();
          },
        ),
      ),
    );
  }
}

// ======================================================
// ORIGINAL PREMIUM CATEGORY ANIMATION
// ======================================================

class _PremiumCategoryHeading
    extends StatefulWidget {
  final bool expanded;

  const _PremiumCategoryHeading({
    required this.expanded,
  });

  @override
  State<_PremiumCategoryHeading> createState() =>
      _PremiumCategoryHeadingState();
}

class _PremiumCategoryHeadingState
    extends State<_PremiumCategoryHeading>
    with SingleTickerProviderStateMixin {
  late final AnimationController _motion;

  // Original animation colours.
  static const List<Color> _palette = [
    Color(0xFFFFE4A3),
    Color(0xFFFFF8E8),
    Color(0xFFFFB9A1),
    Color(0xFFFF9CBD),
    Color(0xFFFFE4A3),
  ];

  // Original text shadows.
  static const List<Shadow> _categoryShadows = [
    Shadow(
      color: Color(0xFF9C6046),
      offset: Offset(0, 3),
    ),
    Shadow(
      color: Color(0xAA210713),
      blurRadius: 10,
      offset: Offset(0, 5),
    ),
  ];

  // Original category text style.
  static const TextStyle _categoryStyle =
      TextStyle(
    fontSize: 48,
    fontWeight: FontWeight.w900,
    letterSpacing: -0.8,
    shadows: _categoryShadows,
  );

  // Original Click Here / Order Now style.
  static const TextStyle _actionStyle =
      TextStyle(
    fontSize: 30,
    fontWeight: FontWeight.w800,
    color: Color(0xFFFFF8E8),
    shadows: [
      Shadow(
        color: Color(0x99FFB9A1),
        blurRadius: 12,
      ),
    ],
  );

  static const Widget _clickHereText = Text(
    'Click Here',
    style: _actionStyle,
  );

  static const Widget _orderNowText = Text(
    'Order Now',
    style: _actionStyle,
  );

  // ====================================================
  // ANIMATION INITIALIZATION
  // ====================================================

  @override
  void initState() {
    super.initState();

    _motion = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 8),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    final reduced =
        MediaQuery.of(context).disableAnimations;

    final enabled = TickerMode.of(context);

    if (reduced || !enabled) {
      if (_motion.isAnimating) {
        _motion.stop();
      }
    } else if (!_motion.isAnimating) {
      _motion.repeat();
    }
  }

  // ====================================================
  // ORIGINAL ANIMATED LETTERS
  // ====================================================

  Widget _buildLetter(
    int index,
    double t,
    bool reduced,
  ) {
    final wave = reduced
        ? 0.0
        : math.sin(
            2 *
                math.pi *
                (t / 2 - index * .075),
          );

    final lift = math.max(0.0, wave);

    final c = reduced
        ? 0.0
        : ((t * 1.5 + index * .45) % 4);

    final color = Color.lerp(
      _palette[c.floor()],
      _palette[c.floor() + 1],
      c % 1,
    )!;

    return Transform.translate(
      offset: Offset(0, -6 * lift),
      child: Transform.scale(
        scale: 1 + .10 * lift,
        child: Text(
          'Category'[index],
          style: _categoryStyle.copyWith(
            color: color,
          ),
        ),
      ),
    );
  }

  // ====================================================
  // ORIGINAL CLICK HERE / ORDER NOW ANIMATION
  // ====================================================

  Widget _buildActionText(
    double t,
    double envelope,
    double angle,
  ) {
    return SizedBox(
      height: 39,
      width: 220,
      child: Center(
        child: Opacity(
          opacity: envelope,
          child: Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()
              ..setEntry(3, 2, .002)
              ..rotateX(angle),
            child: Transform.scale(
              scale: .85 + .15 * envelope,
              child: t % 4 < 2
                  ? _clickHereText
                  : _orderNowText,
            ),
          ),
        ),
      ),
    );
  }

  // ====================================================
  // BUILD ORIGINAL ANIMATION
  // ====================================================

  @override
  Widget build(BuildContext context) {
    final reduced =
        MediaQuery.of(context).disableAnimations;

    return SizedBox(
      height: 138,
      child: AnimatedBuilder(
        animation: _motion,

        // The arrow widget is reused between
        // animation frames.

        child: Icon(
          widget.expanded
              ? Icons.keyboard_arrow_up_rounded
              : Icons.keyboard_arrow_down_rounded,
          color: const Color(0xFFFFE4A3),
          size: 28,
        ),

        builder: (context, arrow) {
          final t =
              reduced ? 0.0 : _motion.value * 8;

          final phase = (t % 2) / 2;

          final envelope = reduced
              ? 1.0
              : math.min(
                  1.0,
                  math.min(
                    phase * 6,
                    (1 - phase) * 6,
                  ),
                );

          final angle = reduced
              ? 0.0
              : (phase < 0.5 ? -1 : 1) *
                  (1 - envelope) *
                  1.2;

          return FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: List.generate(
                    8,
                    (index) => _buildLetter(
                      index,
                      t,
                      reduced,
                    ),
                  ),
                ),

                _buildActionText(
                  t,
                  envelope,
                  angle,
                ),

                Transform.translate(
                  offset: Offset(
                    0,
                    reduced
                        ? 0
                        : 3 *
                            math.sin(
                              t * 2 * math.pi,
                            ),
                  ),
                  child: arrow,
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  @override
  void dispose() {
    _motion.dispose();

    super.dispose();
  }
}
