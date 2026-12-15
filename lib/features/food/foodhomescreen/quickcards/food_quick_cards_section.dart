
import 'package:flutter/material.dart';

import 'food_quick_card_animation.dart';

class FoodQuickCardsSection extends StatefulWidget {
  final Future<void> Function(int index) onCardTap;

  /// Allows Food Home to pause animations when this
  /// section is not required.
  final bool enabled;

  const FoodQuickCardsSection({
    super.key,
    required this.onCardTap,
    this.enabled = true,
  });

  @override
  State<FoodQuickCardsSection> createState() =>
      _FoodQuickCardsSectionState();
}

class _FoodQuickCardsSectionState
    extends State<FoodQuickCardsSection>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  // ---------------------------------------------------------
  // ORIGINAL CARD ASSETS
  // ---------------------------------------------------------

  static const List<String> _assets = [
    'assets/images/pf.jpeg',
    'assets/images/oz.jpeg',
    'assets/images/cd.jpeg',
    'assets/images/u1.jpeg',
    'assets/images/veg.jpeg',
  ];

  static const List<String> _labels = [
    'Popular Foods',
    'Offer Zone',
    'Combo Deals',
    'Under 199',
    'Veg',
  ];

  // ---------------------------------------------------------
  // ORIGINAL UI CONFIGURATION
  // ---------------------------------------------------------

  static const double _spacing = 10.0;

  static const double _borderRadius = 16.0;

  static const EdgeInsets _listPadding =
      EdgeInsets.fromLTRB(3, 10, 3, 6);

  // ---------------------------------------------------------
  // CONTROLLERS
  // ---------------------------------------------------------

  late final AnimationController _animationController;

  final ScrollController _scrollController =
      ScrollController();

  // ---------------------------------------------------------
  // STATE
  // ---------------------------------------------------------

  bool _appActive = true;

  bool _tickerEnabled = true;

  bool _reduceMotion = false;

  bool _openingCard = false;

  bool _disposed = false;

  bool get _canAnimate =>
      !_disposed &&
      _appActive &&
      _tickerEnabled &&
      !_reduceMotion &&
      widget.enabled &&
      !_openingCard;

  // ---------------------------------------------------------
  // INITIALIZATION
  // ---------------------------------------------------------

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addObserver(this);

    final lifecycleState =
        WidgetsBinding.instance.lifecycleState;

    _appActive =
        lifecycleState == null ||
        lifecycleState == AppLifecycleState.resumed;

    // Only ONE animation controller for all five cards.
    _animationController = AnimationController(
      vsync: this,
      duration: FoodQuickCardAnimation.duration,
    );
  }

  // ---------------------------------------------------------
  // DEPENDENCY CHANGES
  // ---------------------------------------------------------

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    _tickerEnabled = TickerMode.of(context);

    _reduceMotion =
        MediaQuery.disableAnimationsOf(context);

    _syncAnimation();
  }

  @override
  void didUpdateWidget(
    covariant FoodQuickCardsSection oldWidget,
  ) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.enabled != widget.enabled) {
      _syncAnimation();
    }
  }

  // ---------------------------------------------------------
  // APPLICATION LIFECYCLE
  // ---------------------------------------------------------

  @override
  void didChangeAppLifecycleState(
    AppLifecycleState state,
  ) {
    if (!mounted || _disposed) {
      return;
    }

    _appActive = state == AppLifecycleState.resumed;

    _syncAnimation();
  }

  // ---------------------------------------------------------
  // ANIMATION MANAGEMENT
  // ---------------------------------------------------------

  void _syncAnimation() {
    if (_disposed) {
      return;
    }

    if (_canAnimate) {
      if (!_animationController.isAnimating) {
        _animationController.repeat();
      }
    } else {
      if (_animationController.isAnimating) {
        _animationController.stop(
          canceled: false,
        );
      }
    }
  }

  // ---------------------------------------------------------
  // SAFE CARD NAVIGATION
  // ---------------------------------------------------------

  Future<void> _handleCardTap(int index) async {
    if (!mounted ||
        _disposed ||
        _openingCard ||
        !widget.enabled) {
      return;
    }

    if (index < 0 || index >= _assets.length) {
      return;
    }

    // Prevent duplicate navigation caused by rapid taps.
    _openingCard = true;

    // Pause animation while opening another screen.
    _syncAnimation();

    try {
      await widget.onCardTap(index);
    } catch (error, stackTrace) {
      debugPrint(
        'FoodQuickCardsSection navigation error: $error',
      );

      debugPrintStack(
        stackTrace: stackTrace,
      );

      if (mounted && !_disposed) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(
            content: Text(
              'Unable to open this section. Please try again.',
            ),
            duration: Duration(seconds: 2),
          ),
        );
      }
    } finally {
      _openingCard = false;

      if (mounted && !_disposed) {
        _syncAnimation();
      }
    }
  }

  // ---------------------------------------------------------
  // IMAGE ERROR FALLBACK
  // ---------------------------------------------------------

  Widget _buildImageFallback() {
    return const ColoredBox(
      color: Color(0xFFF3F4F6),
      child: Center(
        child: Icon(
          Icons.broken_image_outlined,
          color: Colors.grey,
        ),
      ),
    );
  }

  // ---------------------------------------------------------
  // INDIVIDUAL CARD
  // ---------------------------------------------------------

  Widget _buildCard({
    required int index,
    required double cardWidth,
  }) {
    return SizedBox(
      key: ValueKey(_assets[index]),
      width: cardWidth,
      child: FoodQuickAnimatedCard(
        animation: _animationController,
        index: index,
        animationEnabled:
            !_reduceMotion && widget.enabled,
        child: Semantics(
          button: true,
          label: _labels[index],
          child: GestureDetector(
            onTap: () => _handleCardTap(index),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(
                _borderRadius,
              ),
              child: Image.asset(
                _assets[index],

                // Preserve the original image appearance.
                fit: BoxFit.cover,

                // Preserve the existing decode size.
                cacheWidth: 360,

                // Prevent image flickering on rebuild.
                gaplessPlayback: true,

                excludeFromSemantics: true,

                errorBuilder: (
                  context,
                  error,
                  stackTrace,
                ) {
                  return _buildImageFallback();
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------
  // MAIN UI
  // ---------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Original responsive card width.
          final cardWidth =
              ((constraints.maxWidth - _spacing * 3) / 3.5)
                  .clamp(48.0, 104.0)
                  .toDouble();

          // Original responsive card height.
          final cardHeight =
              (cardWidth / 0.70)
                  .clamp(68.0, 148.0)
                  .toDouble();

          return SizedBox(
            height: cardHeight + 16,
            child: ListView.separated(
              controller: _scrollController,

              scrollDirection: Axis.horizontal,

              physics: const BouncingScrollPhysics(),

              padding: _listPadding,

              itemCount: _assets.length,

              // Keep a small cache for adjacent cards.
              cacheExtent: cardWidth + _spacing,

              // No unnecessary keep-alive requests.
              addAutomaticKeepAlives: false,

              // Individual card content already has
              // its own RepaintBoundary.
              addRepaintBoundaries: false,

              separatorBuilder: (_, __) {
                return const SizedBox(
                  width: _spacing,
                );
              },

              itemBuilder: (context, index) {
                return _buildCard(
                  index: index,
                  cardWidth: cardWidth,
                );
              },
            ),
          );
        },
      ),
    );
  }

  // ---------------------------------------------------------
  // SAFE CLEANUP
  // ---------------------------------------------------------

  @override
  void dispose() {
    _disposed = true;

    WidgetsBinding.instance.removeObserver(this);

    _animationController.stop();

    _animationController.dispose();

    _scrollController.dispose();

    super.dispose();
  }
}
