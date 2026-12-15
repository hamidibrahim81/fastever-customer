
import 'dart:async';

import 'package:flutter/material.dart';

// ======================================================
// FASTEVER FOOD CATEGORY LIST
// ======================================================

class FoodCategoryList extends StatefulWidget {
  final ValueChanged<String> onCategoryTap;

  const FoodCategoryList({
    super.key,
    required this.onCategoryTap,
  });

  @override
  State<FoodCategoryList> createState() =>
      _FoodCategoryListState();
}

class _FoodCategoryListState
    extends State<FoodCategoryList>
    with WidgetsBindingObserver {
  // ====================================================
  // ORIGINAL CATEGORY CONFIGURATION
  // ====================================================

  static const double _itemWidth = 100;

  static const double _listHeight = 107;

  static const Duration _autoScrollInterval =
      Duration(milliseconds: 2300);

  static const Duration _scrollDuration =
      Duration(milliseconds: 1900);

  static const Duration _resumeDuration =
      Duration(seconds: 3);

  // ====================================================
  // ORIGINAL 25 CATEGORY ITEMS
  // ====================================================

  static const List<(String, String)> _categories = [
    (
      'Mandi',
      'assets/images/mnd.jpeg',
    ),
    (
      'Arabian',
      'assets/images/arabian.jpeg',
    ),
    (
      'Al Faham',
      'assets/images/alfaham.jpeg',
    ),
    (
      'Shawaya',
      'assets/images/shawaya.jpeg',
    ),
    (
      'Indian',
      'assets/images/indian.jpeg',
    ),
    (
      'Breakfast',
      'assets/images/breakfast.jpeg',
    ),
    (
      'Veg Specials',
      'assets/images/vegspecials.jpeg',
    ),
    (
      'Seafoods',
      'assets/images/seafoods.jpeg',
    ),
    (
      'Fried Chicken',
      'assets/images/fried.png',
    ),
    (
      'Biriyani',
      'assets/images/biriyani.jpeg',
    ),
    (
      'Shawarma',
      'assets/images/shawarma.jpeg',
    ),
    (
      'Burger',
      'assets/images/burger.jpeg',
    ),
    (
      'Meals',
      'assets/images/meals.jpeg',
    ),
    (
      'Parotta',
      'assets/images/parotta.jpeg',
    ),
    (
      'Cakes',
      'assets/images/cakes.jpeg',
    ),
    (
      'Dosa',
      'assets/images/dosa.jpeg',
    ),
    (
      'Snacks',
      'assets/images/snacks.png',
    ),
    (
      'Momos',
      'assets/images/momos.jpeg',
    ),
    (
      'Shake',
      'assets/images/shake.jpeg',
    ),
    (
      'Icecream',
      'assets/images/icecream.jpeg',
    ),
    (
      'Juice',
      'assets/images/juice.jpeg',
    ),
    (
      'Chinese',
      'assets/images/chinese.jpeg',
    ),
    (
      'Tea & Coffee',
      'assets/images/tea.png',
    ),
    (
      'Grills',
      'assets/images/grills.png',
    ),
    (
      'Desserts',
      'assets/images/desserts.png',
    ),
  ];

  // ====================================================
  // SCROLL CONTROLLER
  // ====================================================

  late final ScrollController _scrollController;

  Timer? _autoScrollTimer;

  Timer? _resumeTimer;

  bool _pausedByTouch = false;

  bool _appActive = true;

  bool _tickerEnabled = true;

  bool _isAnimating = false;

  bool _reduceMotion = false;

  bool _disposed = false;

  final Set<int> _activePointers = {};

  double get _cycleWidth =>
      _categories.length * _itemWidth;

  bool get _canAutoScroll =>
      !_disposed &&
      mounted &&
      _appActive &&
      _tickerEnabled &&
      !_reduceMotion &&
      !_pausedByTouch &&
      _activePointers.isEmpty;

  // ====================================================
  // INITIALIZATION
  // ====================================================

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addObserver(this);

    final lifecycle =
        WidgetsBinding.instance.lifecycleState;

    _appActive = lifecycle == null ||
        lifecycle == AppLifecycleState.resumed;

    _scrollController = ScrollController(
      initialScrollOffset:
          _categories.length * _itemWidth,
    );
  }

  // ====================================================
  // ANIMATION / ROUTE STATE
  // ====================================================

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    _tickerEnabled = TickerMode.of(context);

    _reduceMotion =
        MediaQuery.of(context).disableAnimations;

    _syncAutoScroll();
  }

  // ====================================================
  // START OR STOP AUTOMATIC SCROLLING
  // ====================================================

  void _syncAutoScroll() {
    if (!_canAutoScroll) {
      _stopAutoScroll();
      return;
    }

    _startAutoScroll();
  }

  void _startAutoScroll() {
    if (!_canAutoScroll) return;

    // Prevent duplicate timers.

    if (_autoScrollTimer?.isActive == true) {
      return;
    }

    _autoScrollTimer = Timer.periodic(
      _autoScrollInterval,
      (_) {
        unawaited(_moveLeft());
      },
    );
  }

  void _stopAutoScroll() {
    _autoScrollTimer?.cancel();

    _autoScrollTimer = null;
  }

  // ====================================================
  // TOUCH START
  // ====================================================

  void _handleTouchStart(int pointer) {
    if (_disposed) return;

    _activePointers.add(pointer);

    _pausedByTouch = true;

    _resumeTimer?.cancel();

    _resumeTimer = null;

    _stopAutoScroll();

    // No setState required.
    // These variables only control scrolling.
  }

  // ====================================================
  // TOUCH END
  // ====================================================

  void _handleTouchEnd(int pointer) {
    if (_disposed) return;

    _activePointers.remove(pointer);

    if (_activePointers.isNotEmpty) {
      return;
    }

    _resumeTimer?.cancel();

    _resumeTimer = Timer(
      _resumeDuration,
      () {
        if (!mounted || _disposed) return;

        if (_activePointers.isNotEmpty) {
          return;
        }

        _pausedByTouch = false;

        _resumeTimer = null;

        // Resume after the original
        // three-second touch pause.

        _syncAutoScroll();

        unawaited(_moveLeft());
      },
    );
  }

  // ====================================================
  // AUTOMATIC SCROLLING
  // ====================================================

  Future<void> _moveLeft() async {
    if (!_canAutoScroll ||
        _isAnimating ||
        !_scrollController.hasClients) {
      return;
    }

    final position =
        _scrollController.position;

    if (!position.hasContentDimensions) {
      return;
    }

    // Do not interrupt an active manual scroll
    // or the user's remaining scroll momentum.

    if (position.isScrollingNotifier.value) {
      return;
    }

    var offset = _scrollController.offset;

    if (!offset.isFinite) {
      return;
    }

    // Preserve the original looping behavior.

    if (offset >= 2 * _cycleWidth) {
      offset -= _cycleWidth;

      _scrollController.jumpTo(offset);
    }

    if (offset < position.minScrollExtent) {
      offset = position.minScrollExtent;
    }

    final target = (offset + _itemWidth)
        .clamp(
          position.minScrollExtent,
          position.maxScrollExtent,
        )
        .toDouble();

    if ((target - offset).abs() < 0.5) {
      return;
    }

    _isAnimating = true;

    try {
      await _scrollController.animateTo(
        target,
        duration: _scrollDuration,
        curve: Curves.linear,
      );
    } catch (error) {
      if (!_disposed && mounted) {
        debugPrint(
          '[FoodCategoryList] '
          'Auto scroll error: $error',
        );
      }
    } finally {
      _isAnimating = false;
    }
  }

  // ====================================================
  // APPLICATION LIFECYCLE
  // ====================================================

  @override
  void didChangeAppLifecycleState(
    AppLifecycleState state,
  ) {
    _appActive =
        state == AppLifecycleState.resumed;

    if (!_appActive) {
      _stopAutoScroll();

      _resumeTimer?.cancel();

      _resumeTimer = null;

      _activePointers.clear();

      _pausedByTouch = false;
    } else {
      _syncAutoScroll();
    }
  }

  // ====================================================
  // CATEGORY ITEM
  // ====================================================

  Widget _buildCategoryItem(
    BuildContext context,
    int index,
  ) {
    final (name, imagePath) =
        _categories[index % _categories.length];

    return _FoodCategoryItem(
      name: name,
      imagePath: imagePath,
      onTap: () {
        if (_disposed || !mounted) return;

        widget.onCategoryTap(name);
      },
    );
  }

  // ====================================================
  // ORIGINAL CATEGORY LIST UI
  // ====================================================

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        const Column(
          children: [
            SizedBox(
              height: 33,
              width: double.infinity,
              child: ColoredBox(
                color: Colors.white,
              ),
            ),
            SizedBox(
              height: 74,
              width: double.infinity,
              child: ColoredBox(
                color: Colors.white,
              ),
            ),
          ],
        ),

        SizedBox(
          height: _listHeight,
          child: Listener(
            onPointerDown: (event) {
              _handleTouchStart(event.pointer);
            },

            onPointerUp: (event) {
              _handleTouchEnd(event.pointer);
            },

            onPointerCancel: (event) {
              _handleTouchEnd(event.pointer);
            },

            child: ListView.builder(
              controller: _scrollController,

              scrollDirection: Axis.horizontal,

              physics:
                  const BouncingScrollPhysics(),

              itemCount: _categories.length * 4,

              itemExtent: _itemWidth,

              // Lazy construction and limited
              // preparation of upcoming items.

              cacheExtent: 200,

              addAutomaticKeepAlives: false,

              addRepaintBoundaries: true,

              itemBuilder: _buildCategoryItem,
            ),
          ),
        ),
      ],
    );
  }

  // ====================================================
  // DISPOSE
  // ====================================================

  @override
  void dispose() {
    _disposed = true;

    WidgetsBinding.instance.removeObserver(this);

    _stopAutoScroll();

    _resumeTimer?.cancel();

    _resumeTimer = null;

    _activePointers.clear();

    _scrollController.dispose();

    super.dispose();
  }
}

// ======================================================
// ORIGINAL FOOD CATEGORY CARD UI
// ======================================================

class _FoodCategoryItem extends StatelessWidget {
  final String name;

  final String imagePath;

  final VoidCallback onTap;

  const _FoodCategoryItem({
    required this.name,
    required this.imagePath,
    required this.onTap,
  });

  static const TextStyle _nameStyle = TextStyle(
    fontSize: 11,
    fontWeight: FontWeight.bold,
    color: Colors.black87,
  );

  static const BoxDecoration _imageDecoration =
      BoxDecoration(
    shape: BoxShape.circle,
    color: Colors.white,
    border: Border.fromBorderSide(
      BorderSide(
        color: Colors.white,
        width: 2.5,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.only(
          top: 5,
          right: 7,
        ),
        child: Column(
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: _imageDecoration,
              child: ClipOval(
                child: Image.asset(
                  imagePath,
                  fit: BoxFit.cover,

                  // Preserve the original
                  // image decoding dimensions.

                  cacheWidth: 128,
                  cacheHeight: 128,

                  errorBuilder: (
                    context,
                    error,
                    stackTrace,
                  ) {
                    return const Icon(
                      Icons.restaurant_menu_rounded,
                      color: Color(0xFF1A1E43),
                    );
                  },
                ),
              ),
            ),

            const SizedBox(height: 5),

            Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: _nameStyle,
            ),
          ],
        ),
      ),
    );
  }
}
