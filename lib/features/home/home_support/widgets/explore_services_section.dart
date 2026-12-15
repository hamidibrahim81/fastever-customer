part of '../../home_screen.dart';

// ----------------------------------------------------------------------
// Seamlessly looping, lightweight Explore More Services strip.
// The static cards are built once; only their composited position animates.
// No Firestore requests, timers or setState calls are made per frame.
// ----------------------------------------------------------------------
class _LoopingExploreServicesStrip extends StatefulWidget {
  final List<Map<String, dynamic>> services;
  final void Function(Map<String, dynamic> service) onServiceTap;

  const _LoopingExploreServicesStrip({
    required this.services,
    required this.onServiceTap,
  });

  @override
  State<_LoopingExploreServicesStrip> createState() =>
      _LoopingExploreServicesStripState();
}

class _LoopingExploreServicesStripState
    extends State<_LoopingExploreServicesStrip>
    with WidgetsBindingObserver {
  static const double _cardWidth = 135;
  static const double _cardMargin = 6;
  static const double _itemWidth = _cardWidth + _cardMargin * 2;
  static const Duration _holdDuration = Duration(seconds: 2);
  static const Duration _slideDuration = Duration(milliseconds: 450);
  static const Duration _resumeDelay = Duration(seconds: 3);

  late final ScrollController _scrollController;
  Timer? _resumeTimer;
  int _generation = 0;
  bool _fingerDown = false;
  bool _appResumed = true;
  bool _reduceMotion = false;
  bool _userScrolling = false;

  double get _cycleWidth => widget.services.length * _itemWidth;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scrollController = ScrollController(initialScrollOffset: _cycleWidth);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _centerCurrentCard();
        _resumeAnimation();
      }
    });
  }

  double _wrap(double offset) {
    if (_cycleWidth <= 0) return 0;
    return ((offset % _cycleWidth) + _cycleWidth) % _cycleWidth;
  }

  double _centerOffset(ScrollPosition position, int index) =>
      (index * _itemWidth + _itemWidth / 2 - position.viewportDimension / 2)
          .clamp(0.0, position.maxScrollExtent).toDouble();

  void _centerCurrentCard() {
    if (!_scrollController.hasClients || widget.services.isEmpty) return;
    final position = _scrollController.position;
    _scrollController.jumpTo(_centerOffset(position, widget.services.length));
  }

  bool get _canSlide => mounted && _appResumed && !_reduceMotion &&
      !_fingerDown && !_userScrolling && widget.services.length >= 2 &&
      _scrollController.hasClients;

  void _pause() {
    _generation++;
    _resumeTimer?.cancel();
    _resumeTimer = null;
  }

  void _scheduleResume() => _resumeAnimation(delay: _resumeDelay);

  void _resumeAnimation({Duration delay = _holdDuration}) {
    _pause();
    if (!_canSlide) return;
    final generation = _generation;
    _resumeTimer = Timer(delay, () async {
      _resumeTimer = null;
      if (!_canSlide || generation != _generation) return;
      final position = _scrollController.position;
      final nearest = ((position.pixels + position.viewportDimension / 2
          - _itemWidth / 2) / _itemWidth).round();
      final count = widget.services.length;
      final middle = count + ((nearest % count) + count) % count;
      final equivalent = position.pixels + (middle - nearest) * _itemWidth;
      if ((equivalent - position.pixels).abs() > 0.5) {
        _scrollController.jumpTo(equivalent.clamp(0.0, position.maxScrollExtent).toDouble());
      }
      final target = _centerOffset(position, middle + 1);
      await _scrollController.animateTo(target,
          duration: _slideDuration, curve: Curves.easeInOutCubic);
      if (_canSlide && generation == _generation) _resumeAnimation();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context) || !TickerMode.of(context);
    if (_reduceMotion) {
      _pause();
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _resumeTimer == null) _resumeAnimation();
      });
    }
  }

  @override
  void didUpdateWidget(covariant _LoopingExploreServicesStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.services.length != widget.services.length) {
      _pause();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scrollController.hasClients) return;
        _centerCurrentCard();
        _resumeAnimation();
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appResumed = state == AppLifecycleState.resumed;
    if (!_appResumed) {
      _pause();
    } else if (!_fingerDown && !_userScrolling) {
      _resumeAnimation();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _resumeTimer?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  Widget _card(Map<String, dynamic> service, int index) {
    return Padding(
      key: ValueKey('explore-$index-${service['key']}'),
      padding: const EdgeInsets.symmetric(horizontal: _cardMargin),
      child: SizedBox(
        width: _cardWidth,
        child: AnimatedBuilder(
          animation: _scrollController,
          builder: (context, child) {
            final position = _scrollController.hasClients ? _scrollController.position : null;
            final distance = position != null && position.hasViewportDimension
                ? ((index * _itemWidth + _itemWidth / 2 - position.pixels
                    - position.viewportDimension / 2).abs() / _itemWidth).clamp(0.0, 1.0).toDouble()
                : 1.0;
            final focus = 1.0 - distance;
            return Center(
              child: Transform.scale(
                scale: _reduceMotion ? 1.0 : 0.85 + 0.30 * focus,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.24 * focus),
                      blurRadius: 9 * focus, offset: Offset(0, 4 * focus))],
                  ),
                  child: child,
                ),
              ),
            );
          },
          child: SizedBox(
            width: _cardWidth,
            height: 85,
            child: RepaintBoundary(child: Material(
            color: const Color(0xFF1C6268),
            borderRadius: BorderRadius.circular(16),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => widget.onServiceTap(service),
              child: Semantics(
                label: service['title'] as String,
                image: true,
                child: SizedBox.expand(
                  child: Image.asset(
                    service['image'] as String,
                    fit: BoxFit.fill,
                    cacheWidth: 350,
                    errorBuilder: (context, error, stackTrace) =>
                        const ColoredBox(color: Color(0xFF1C6268)),
                  ),
                ),
              ),
            ),
          ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.services.isEmpty) return const SizedBox.shrink();
    final count = widget.services.length;
    return SizedBox(
      height: 112,
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) {
          _fingerDown = true;
          _pause();
        },
        onPointerUp: (_) {
          _fingerDown = false;
          if (!_userScrolling) _scheduleResume();
        },
        onPointerCancel: (_) {
          _fingerDown = false;
          if (!_userScrolling) _scheduleResume();
        },
        child: NotificationListener<ScrollNotification>(
          onNotification: (notification) {
            if (notification is ScrollStartNotification &&
                notification.dragDetails != null) {
              _userScrolling = true;
              _pause();
            } else if (notification is ScrollEndNotification &&
                _userScrolling) {
              _userScrolling = false;
              if (!_fingerDown) _scheduleResume();
            }
            return false;
          },
          child: ListView.builder(
            controller: _scrollController,
            scrollDirection: Axis.horizontal,
            physics: const ClampingScrollPhysics(),
            padding: EdgeInsets.zero,
            itemCount: count * 3,
            itemExtent: _itemWidth,
            itemBuilder: (context, index) =>
                _card(widget.services[index % count], index),
          ),
        ),
      ),
    );
  }
}

