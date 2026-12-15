import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'food_poster_animation.dart';

class FoodPosterSection extends StatefulWidget {
  final Future<void> Function(int index) onPosterTap;
  final bool enabled;

  const FoodPosterSection({
    super.key,
    required this.onPosterTap,
    this.enabled = true,
  });

  @override
  State<FoodPosterSection> createState() =>
      _FoodPosterSectionState();
}

class _FoodPosterSectionState
    extends State<FoodPosterSection>
    with
        SingleTickerProviderStateMixin,
        WidgetsBindingObserver {

  // Existing poster images.
  static const List<String> _assets = [
    'assets/images/pco.jpeg',
    'assets/images/pws.jpeg',
    'assets/images/per.jpeg',
  ];

  static const List<String> _labels = [
    'Combo Deals',
    'Offer Zone',
    'Restaurants',
  ];

  static const double _aspectRatio = 1074 / 330;
  static const double _borderRadius = 14;

  late final FoodPosterAnimation _animation;

  final GlobalKey _visibilityKey = GlobalKey();

  final Set<String> _preloadedImages = {};

  ScrollPosition? _scrollPosition;

  bool _appActive = true;
  bool _tickerEnabled = true;
  bool _routeActive = true;
  bool _visible = false;
  bool _opening = false;
  bool _disposed = false;
  bool _visibilityCheckScheduled = false;

  int _decodeWidth = 1074;

  bool get _canAnimate =>
      !_disposed &&
      mounted &&
      widget.enabled &&
      _appActive &&
      _tickerEnabled &&
      _routeActive &&
      _visible &&
      !_opening;

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addObserver(this);

    final lifecycle =
        WidgetsBinding.instance.lifecycleState;

    _appActive =
        lifecycle == null ||
        lifecycle == AppLifecycleState.resumed;

    _animation = FoodPosterAnimation(
      vsync: this,
    );

    _animation.addListener(_onPosterChanged);

    _scheduleVisibilityCheck();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    _tickerEnabled = TickerMode.of(context);

    _routeActive =
        ModalRoute.of(context)?.isCurrent ?? true;

    _animation.setReduceMotion(
      MediaQuery.of(context).disableAnimations,
    );

    _attachScrollPosition();

    _scheduleVisibilityCheck();

    _syncAnimation();
  }

  @override
  void didUpdateWidget(
    covariant FoodPosterSection oldWidget,
  ) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.enabled != widget.enabled) {
      _scheduleVisibilityCheck();
      _syncAnimation();
    }
  }

  // ==========================================
  // SCROLL POSITION MANAGEMENT
  // ==========================================

  void _attachScrollPosition() {
    final newPosition =
        Scrollable.maybeOf(context)?.position;

    if (identical(_scrollPosition, newPosition)) {
      return;
    }

    _scrollPosition?.removeListener(_onScroll);

    _scrollPosition = newPosition;

    _scrollPosition?.addListener(_onScroll);
  }

  void _onScroll() {
    _scheduleVisibilityCheck();
  }

  // ==========================================
  // VISIBILITY MANAGEMENT
  // ==========================================

  void _scheduleVisibilityCheck() {
    if (_disposed || _visibilityCheckScheduled) {
      return;
    }

    _visibilityCheckScheduled = true;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _visibilityCheckScheduled = false;

      if (!mounted || _disposed) return;

      _checkVisibility();
    });
  }

  // Corrected RenderAbstractViewport type handling.
  void _checkVisibility() {
    if (!mounted || _disposed) return;

    final posterContext =
        _visibilityKey.currentContext;

    final renderObject =
        posterContext?.findRenderObject();

    if (renderObject is! RenderBox ||
        !renderObject.attached ||
        !renderObject.hasSize) {
      _updateVisibility(false);
      return;
    }

    final viewport =
        RenderAbstractViewport.maybeOf(renderObject);

    // Explicit RenderBox conversion fixes the
    // attached, hasSize and size compilation errors.
    if (viewport is RenderBox) {
      final RenderBox viewportBox =
          viewport as RenderBox;

      if (viewportBox.attached &&
          viewportBox.hasSize) {

        final posterRect = MatrixUtils.transformRect(
          renderObject.getTransformTo(viewportBox),
          Offset.zero & renderObject.size,
        );

        final viewportRect =
            Offset.zero & viewportBox.size;

        final intersection =
            posterRect.intersect(viewportRect);

        final visible =
            !intersection.isEmpty &&
            intersection.height >=
                renderObject.size.height * 0.15;

        _updateVisibility(visible);
        return;
      }
    }

    // Fallback for layouts without a RenderBox
    // scroll viewport.
    final screenSize = MediaQuery.sizeOf(context);

    final offset =
        renderObject.localToGlobal(Offset.zero);

    final posterRect =
        offset & renderObject.size;

    final screenRect =
        Offset.zero & screenSize;

    final intersection =
        posterRect.intersect(screenRect);

    _updateVisibility(
      !intersection.isEmpty &&
          intersection.height >=
              renderObject.size.height * 0.15,
    );
  }

  void _updateVisibility(bool visible) {
    if (_visible == visible) return;

    _visible = visible;

    _syncAnimation();

    if (_visible) {
      _prepareNextPoster();
    }
  }

  void _syncAnimation() {
    if (_disposed) return;

    _animation.setEnabled(_canAnimate);
  }

  // ==========================================
  // IMAGE LOADING AND CACHE OPTIMIZATION
  // ==========================================

  ImageProvider _imageProvider(int index) {
    return ResizeImage.resizeIfNeeded(
      _decodeWidth,
      null,
      AssetImage(_assets[index]),
    );
  }

  void _updateDecodeWidth(double logicalWidth) {
    if (!logicalWidth.isFinite ||
        logicalWidth <= 0) {
      return;
    }

    final pixelRatio =
        MediaQuery.devicePixelRatioOf(context);

    final requestedWidth =
        (logicalWidth * pixelRatio)
            .ceil()
            .clamp(320, 1074)
            .toInt();

    if (_decodeWidth == requestedWidth) return;

    _decodeWidth = requestedWidth;

    _preloadedImages.clear();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _disposed) return;

      _prepareNextPoster();
    });
  }

  // Preload only the upcoming poster.
  Future<void> _prepareNextPoster() async {
    if (!mounted ||
        _disposed ||
        !_visible ||
        !_appActive ||
        !_routeActive ||
        _opening ||
        !widget.enabled) {
      return;
    }

    final nextIndex = _animation.nextIndex;

    final cacheKey =
        '${_assets[nextIndex]}:$_decodeWidth';

    if (!_preloadedImages.add(cacheKey)) return;

    try {
      await precacheImage(
        _imageProvider(nextIndex),
        context,
        onError: (error, stackTrace) {
          _preloadedImages.remove(cacheKey);
        },
      );
    } catch (_) {
      _preloadedImages.remove(cacheKey);
    }
  }

  void _onPosterChanged() {
    if (!mounted || _disposed) return;

    // Rebuild the section only when the
    // displayed poster changes.
    setState(() {});

    _prepareNextPoster();
  }

  // ==========================================
  // POSTER NAVIGATION
  // ==========================================

  Future<void> _handlePosterTap() async {
    if (_disposed ||
        !mounted ||
        _opening ||
        !widget.enabled ||
        _animation.isAnimating) {
      return;
    }

    final selectedIndex =
        _animation.currentIndex;

    _opening = true;

    _syncAnimation();

    try {
      // Index 0: Combo Deals.
      // Index 1: Offer Screen.
      // Index 2: Restaurants section.
      await widget.onPosterTap(selectedIndex);

    } catch (error, stackTrace) {
      debugPrint(
        'Food poster navigation error: $error',
      );

      debugPrintStack(
        stackTrace: stackTrace,
      );

      if (mounted && !_disposed) {
        ScaffoldMessenger.maybeOf(context)
            ?.showSnackBar(
          const SnackBar(
            content: Text(
              'Unable to open this section. '
              'Please try again.',
            ),
          ),
        );
      }
    } finally {
      _opening = false;

      if (mounted && !_disposed) {
        _routeActive =
            ModalRoute.of(context)?.isCurrent ?? true;

        _scheduleVisibilityCheck();

        _syncAnimation();
      }
    }
  }

  // ==========================================
  // APPLICATION LIFECYCLE
  // ==========================================

  @override
  void didChangeAppLifecycleState(
    AppLifecycleState state,
  ) {
    if (_disposed) return;

    _appActive =
        state == AppLifecycleState.resumed;

    _syncAnimation();

    if (_appActive) {
      _scheduleVisibilityCheck();
      _prepareNextPoster();
    }
  }

  @override
  void didChangeMetrics() {
    _scheduleVisibilityCheck();
  }

  // ==========================================
  // POSTER IMAGE UI
  // ==========================================

  Widget _buildPosterImage(int index) {
    return RepaintBoundary(
      child: Image(
        key: ValueKey(
          '${_assets[index]}:$_decodeWidth',
        ),
        image: _imageProvider(index),
        fit: BoxFit.cover,
        width: double.infinity,
        height: double.infinity,
        gaplessPlayback: true,
        excludeFromSemantics: true,
        filterQuality: FilterQuality.low,
        errorBuilder: (
          context,
          error,
          stackTrace,
        ) {
          return ColoredBox(
            color: Colors.white,
            child: Center(
              child: Text(
                _labels[index],
                style: const TextStyle(
                  color: Color(0xFF381421),
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  // ==========================================
  // CINEMATIC 3D TRANSITION
  // ==========================================

  Widget _buildAnimatedPanel({
    required Widget child,
    required double offset,
    required double angle,
  }) {
    return FractionalTranslation(
      translation: Offset(offset, 0),
      child: Transform(
        alignment: Alignment.center,
        transform: Matrix4.identity()
          ..setEntry(3, 2, 0.001)
          ..rotateY(angle),
        child: child,
      ),
    );
  }

  Widget _buildPosterAnimation() {
    final currentIndex =
        _animation.currentIndex;

    final nextIndex =
        _animation.nextIndex;

    // Create image widgets outside AnimatedBuilder
    // so they are reused during animation frames.
    final currentPoster =
        _buildPosterImage(currentIndex);

    final nextPoster =
        _buildPosterImage(nextIndex);

    return AnimatedBuilder(
      animation: _animation.controller,
      child: currentPoster,
      builder: (context, child) {
        final progress = _animation.progress;

        if (progress == 0) {
          return child!;
        }

        return Stack(
          fit: StackFit.expand,
          clipBehavior: Clip.hardEdge,
          children: [
            _buildAnimatedPanel(
              child: nextPoster,
              offset: 1 - progress,
              angle: -0.12 * (1 - progress),
            ),
            _buildAnimatedPanel(
              child: child!,
              offset: -progress,
              angle: 0.12 * progress,
            ),
          ],
        );
      },
    );
  }

  // ==========================================
  // MAIN POSTER SECTION
  // ==========================================

  @override
  Widget build(BuildContext context) {
    _scheduleVisibilityCheck();

    return LayoutBuilder(
      builder: (context, constraints) {
        _updateDecodeWidth(
          constraints.maxWidth,
        );

        return RepaintBoundary(
          child: ClipRRect(
            key: _visibilityKey,
            borderRadius: BorderRadius.circular(
              _borderRadius,
            ),
            child: AspectRatio(
              aspectRatio: _aspectRatio,
              child: ColoredBox(
                color: Colors.white,
                child: Semantics(
                  button: true,
                  label: _labels[
                    _animation.currentIndex
                  ],
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _handlePosterTap,
                    child: _buildPosterAnimation(),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  // ==========================================
  // MEMORY AND RESOURCE CLEANUP
  // ==========================================

  @override
  void dispose() {
    _disposed = true;

    WidgetsBinding.instance.removeObserver(this);

    _scrollPosition?.removeListener(_onScroll);
    _scrollPosition = null;

    _animation.removeListener(_onPosterChanged);
    _animation.dispose();

    _preloadedImages.clear();

    super.dispose();
  }
}