
import 'package:flutter/material.dart';
import 'instahub_quick_card_animation.dart';

class InstaHubQuickCardsSection extends StatefulWidget {
  final Future<void> Function(int index) onCardTap;
  final bool enabled;
  final String assetDirectory;

  const InstaHubQuickCardsSection({
    super.key,
    required this.onCardTap,
    this.enabled = true,
    this.assetDirectory = 'assets/images',
  });

  @override
  State<InstaHubQuickCardsSection> createState() =>
      _InstaHubQuickCardsSectionState();
}

class _InstaHubQuickCardsSectionState
    extends State<InstaHubQuickCardsSection>
    with SingleTickerProviderStateMixin,
        WidgetsBindingObserver {

  late final AnimationController _controller;

  bool _appActive = true;
  bool _tickerEnabled = true;
  bool _reduceMotion = false;
  bool _openingCard = false;
  bool _scrolling = false;

  static const List<String> _images = [
    'cg.jpeg',
    'ioz.jpeg',
    'its.jpeg',
    'i99.jpeg',
    'i299.jpeg',
  ];

  static const List<String> _labels = [
    'Categories',
    'Offer Zone',
    'Top Selling',
    'Under ₹99',
    'Under ₹299',
  ];

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addObserver(this);

    _appActive =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState ==
            AppLifecycleState.resumed;

    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2000),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    _tickerEnabled = TickerMode.of(context);

    _reduceMotion =
        MediaQuery.maybeOf(context)?.disableAnimations ??
        false;

    _syncAnimation();
  }

  @override
  void didUpdateWidget(
    covariant InstaHubQuickCardsSection oldWidget,
  ) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.enabled != widget.enabled) {
      _syncAnimation();
    }
  }

  @override
  void didChangeAppLifecycleState(
    AppLifecycleState state,
  ) {
    _appActive = state == AppLifecycleState.resumed;
    _syncAnimation();
  }

  void _syncAnimation() {
    if (!mounted) return;

    final shouldAnimate =
        widget.enabled &&
        _appActive &&
        _tickerEnabled &&
        !_reduceMotion &&
        !_openingCard &&
        !_scrolling;

    if (shouldAnimate) {
      if (!_controller.isAnimating) {
        _controller.repeat();
      }
    } else {
      if (_controller.isAnimating) {
        _controller.stop();
      }
    }
  }

  Future<void> _handleCardTap(int index) async {
    if (!mounted ||
        !widget.enabled ||
        _openingCard ||
        index < 0 ||
        index >= _images.length) {
      return;
    }

    _openingCard = true;
    _syncAnimation();

    try {
      await widget.onCardTap(index);
    } catch (error, stackTrace) {
      debugPrint(
        'InstaHub quick card navigation error: $error',
      );

      debugPrintStack(stackTrace: stackTrace);

      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(
            content: Text(
              'Unable to open this section. Please try again.',
            ),
          ),
        );
      }
    } finally {
      _openingCard = false;

      if (mounted) {
        _syncAnimation();
      }
    }
  }

  bool _handleScrollNotification(
    ScrollNotification notification,
  ) {
    if (notification.depth != 0) {
      return false;
    }

    if (notification is ScrollStartNotification) {
      _scrolling = true;
      _syncAnimation();
    } else if (notification is ScrollEndNotification) {
      _scrolling = false;
      _syncAnimation();
    }

    return false;
  }

  Widget _buildCard({
    required int index,
    required double width,
    required double height,
  }) {
    final assetPath =
        '${widget.assetDirectory}/${_images[index]}';

    final pixelRatio =
        MediaQuery.devicePixelRatioOf(context);

    final decodeWidth =
        (width * pixelRatio).round().clamp(120, 350).toInt();

    final decodeHeight =
        (height * pixelRatio).round().clamp(170, 500).toInt();

    return RepaintBoundary(
      child: InstaHubQuickCardAnimation(
        animation: _controller,
        index: index,
        enabled: !_reduceMotion && widget.enabled,
        child: Semantics(
          button: true,
          label: _labels[index],
          child: Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: widget.enabled
                  ? () => _handleCardTap(index)
                  : null,
              child: Container(
                width: width,
                height: height,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.09),
                      blurRadius: 7,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: Image.asset(
                    assetPath,
                    width: width,
                    height: height,
                    fit: BoxFit.cover,
                    cacheWidth: decodeWidth,
                    cacheHeight: decodeHeight,
                    filterQuality: FilterQuality.medium,
                    excludeFromSemantics: true,
                    errorBuilder: (
                      context,
                      error,
                      stackTrace,
                    ) {
                      return _buildFallbackCard(
                        index,
                        width,
                        height,
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFallbackCard(
    int index,
    double width,
    double height,
  ) {
    const icons = [
      Icons.category_rounded,
      Icons.local_offer_rounded,
      Icons.trending_up_rounded,
      Icons.shopping_bag_rounded,
      Icons.shopping_cart_rounded,
    ];

    const colors = [
      Color(0xFF103D32),
      Color(0xFFA52535),
      Color(0xFF805329),
      Color(0xFF345579),
      Color(0xFF367343),
    ];

    return Container(
      width: width,
      height: height,
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: colors[index],
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            icons[index],
            color: Colors.white,
            size: 30,
          ),
          const SizedBox(height: 9),
          Text(
            _labels[index],
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const horizontalPadding = 16.0;
        const spacing = 10.0;

        final availableWidth =
            constraints.maxWidth.isFinite
                ? constraints.maxWidth
                : MediaQuery.sizeOf(context).width;

        final usableWidth =
            availableWidth - horizontalPadding * 2;

        final cardWidth =
            ((usableWidth - spacing * 3) / 3.5)
                .clamp(48.0, 104.0)
                .toDouble();

        final cardHeight =
            (cardWidth / 0.70)
                .clamp(68.0, 148.0)
                .toDouble();

        return SizedBox(
          height: cardHeight + 24,
          child: NotificationListener<ScrollNotification>(
            onNotification: _handleScrollNotification,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.symmetric(
                horizontal: horizontalPadding,
                vertical: 12,
              ),
              itemCount: _images.length,
              addAutomaticKeepAlives: false,
              addRepaintBoundaries: false,
              separatorBuilder: (context, index) {
                return const SizedBox(width: spacing);
              },
              itemBuilder: (context, index) {
                return _buildCard(
                  index: index,
                  width: cardWidth,
                  height: cardHeight,
                );
              },
            ),
          ),
        );
      },
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    super.dispose();
  }
}
