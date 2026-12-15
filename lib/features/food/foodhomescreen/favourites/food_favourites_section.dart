
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shimmer/shimmer.dart';

import 'food_favourites_repository.dart';
import 'food_favourites_engine.dart';

// ======================================================
// EXISTING FOOD CARD BUILDER
// ======================================================

typedef FavouriteCardBuilder = Widget Function(
  BuildContext context,
  FavouriteRecommendation recommendation,
);

// ======================================================
// FASTEVER FAVOURITES SECTION
// ======================================================

class FoodFavouritesSection extends StatefulWidget {
  final Position position;

  final List<DocumentSnapshot> restaurants;

  final FavouriteCardBuilder cardBuilder;

  const FoodFavouritesSection({
    super.key,
    required this.position,
    required this.restaurants,
    required this.cardBuilder,
  });

  @override
  State<FoodFavouritesSection> createState() =>
      _FoodFavouritesSectionState();
}

class _FoodFavouritesSectionState
    extends State<FoodFavouritesSection>
    with WidgetsBindingObserver {
  final FoodFavouritesRepository _repository =
      FoodFavouritesRepository.instance;

  final FoodFavouritesEngine _engine =
      FoodFavouritesEngine();

  final ScrollController _scrollController =
      ScrollController();

  StreamSubscription<User?>? _authSubscription;

  final Map<
      String,
      StreamSubscription<DocumentSnapshot>>
      _itemSubscriptions = {};

  final Map<String, DocumentSnapshot>
      _liveDocuments = {};

  Map<String, FavouriteRestaurant>
      _eligibleRestaurants = {};

  Map<String, int> _orderCounts = {};

  FavouriteResult _result =
      FavouriteResult.empty;

  Timer? _startupTimer;

  Timer? _reloadTimer;

  Timer? _liveUpdateTimer;

  Timer? _refreshTimer;

  String? _uid;

  String? _cacheKey;

  bool _loading = true;

  bool _hasError = false;

  bool _disposed = false;

  bool _appActive = true;

  bool _tickerEnabled = true;

  bool _requestRunning = false;

  bool _hasLoaded = false;

  int _generation = 0;

  static const Duration _startupDelay =
      Duration(milliseconds: 350);

  static const Duration _updateDebounce =
      Duration(milliseconds: 250);

  static const Duration _refreshInterval =
      Duration(minutes: 2);

  bool get _active =>
      mounted &&
      !_disposed &&
      _appActive &&
      _tickerEnabled;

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

    _uid = FirebaseAuth.instance.currentUser?.uid;

    _authSubscription = FirebaseAuth.instance
        .authStateChanges()
        .listen(_handleAuthChange);

    // Allow the main Food Home UI to render first.

    WidgetsBinding.instance.addPostFrameCallback(
      (_) {
        if (!mounted || _disposed) return;

        _scheduleInitialLoad();
      },
    );
  }

  // ====================================================
  // PARENT TICKER / SCREEN STATE
  // ====================================================

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    final enabled = TickerMode.of(context);

    if (_tickerEnabled == enabled) return;

    _tickerEnabled = enabled;

    if (!_active) {
      _pauseUpdates();
    } else {
      _resumeUpdates();
    }
  }

  // ====================================================
  // AUTHENTICATION CHANGES
  // ====================================================

  void _handleAuthChange(User? user) {
    if (!mounted || _disposed) return;

    final nextUid = user?.uid;

    if (_uid == nextUid) return;

    _uid = nextUid;

    _generation++;

    _requestRunning = false;

    _hasLoaded = false;

    _cacheKey = null;

    _cancelItemSubscriptions();

    _liveDocuments.clear();

    _orderCounts = {};

    setState(() {
      _result = FavouriteResult.empty;

      _loading = true;

      _hasError = false;
    });

    _scheduleInitialLoad();
  }

  // ====================================================
  // LOCATION / RESTAURANT CHANGES
  // ====================================================

  @override
  void didUpdateWidget(
    covariant FoodFavouritesSection oldWidget,
  ) {
    super.didUpdateWidget(oldWidget);

    final locationChanged =
        oldWidget.position.latitude !=
                widget.position.latitude ||
            oldWidget.position.longitude !=
                widget.position.longitude;

    final restaurantsChanged = !identical(
      oldWidget.restaurants,
      widget.restaurants,
    );

    if (locationChanged) {
      _generation++;

      _requestRunning = false;

      _hasLoaded = false;

      _cacheKey = null;

      _cancelItemSubscriptions();

      _liveDocuments.clear();

      _result = FavouriteResult.empty;

      _loading = true;

      _hasError = false;

      _scheduleInitialLoad();

      return;
    }

    if (restaurantsChanged) {
      _reloadTimer?.cancel();

      _reloadTimer = Timer(
        _updateDebounce,
        () {
          if (!_active) return;

          _loadRecommendations();
        },
      );
    }
  }

  // ====================================================
  // SCHEDULE STARTUP
  // ====================================================

  void _scheduleInitialLoad() {
    _startupTimer?.cancel();

    if (!_active) return;

    _startupTimer = Timer(
      _startupDelay,
      () {
        if (!_active) return;

        unawaited(_loadRecommendations());
      },
    );
  }

  // ====================================================
  // LOAD RECOMMENDATIONS
  // ====================================================

  Future<void> _loadRecommendations({
    bool forceRefresh = false,
  }) async {
    if (!_active || _requestRunning) return;

    _requestRunning = true;

    final generation = ++_generation;

    try {
      final restaurants =
          _engine.prepareRestaurants(
        position: widget.position,
        documents: widget.restaurants,
      );

      final restaurantIds =
          _engine.restaurantPriority(
        restaurants,
      );

      final cacheKey =
          _repository.createCacheKey(
        uid: _uid,
        latitude: widget.position.latitude,
        longitude: widget.position.longitude,
        restaurantIds: restaurantIds,
      );

      _eligibleRestaurants = restaurants;

      final previousKey = _cacheKey;

      _cacheKey = cacheKey;

      if (restaurantIds.isEmpty) {
        _cancelItemSubscriptions();

        _liveDocuments.clear();

        if (!mounted ||
            generation != _generation) {
          return;
        }

        setState(() {
          _result = FavouriteResult.empty;

          _loading = false;

          _hasError = false;

          _hasLoaded = true;
        });

        return;
      }

      // Restaurant status or rating can change
      // without requiring a new menu download.

      if (!forceRefresh &&
          _hasLoaded &&
          previousKey == cacheKey &&
          _liveDocuments.isNotEmpty) {
        _rebuildRecommendations();

        _syncItemSubscriptions();

        _startRefreshTimer();

        return;
      }

      final cached = forceRefresh
          ? null
          : _repository.getCached(cacheKey);

      if (cached != null) {
        _applySourceData(cached);

        _syncItemSubscriptions();

        _startRefreshTimer();

        return;
      }

      // Do not replace existing visible cards
      // with a loader during background refresh.

      if (_result.items.isEmpty &&
          mounted &&
          !_loading) {
        setState(() {
          _loading = true;

          _hasError = false;
        });
      }

      final data = await _repository.load(
        cacheKey: cacheKey,
        uid: _uid,
        restaurantIds: restaurantIds,
        forceRefresh: forceRefresh,
      );

      if (!mounted ||
          _disposed ||
          generation != _generation) {
        return;
      }

      _applySourceData(data);

      if (_active) {
        _syncItemSubscriptions();

        _startRefreshTimer();
      }
    } catch (error) {
      if (!mounted ||
          _disposed ||
          generation != _generation) {
        return;
      }

      debugPrint(
        '[FoodFavouritesSection] $error',
      );

      setState(() {
        _loading = false;

        _hasError = _result.items.isEmpty;
      });
    } finally {
      if (generation == _generation) {
        _requestRunning = false;
      }
    }
  }

  // ====================================================
  // APPLY SOURCE DATA
  // ====================================================

  void _applySourceData(
    FavouriteSourceData data,
  ) {
    if (!mounted || _disposed) return;

    _orderCounts = data.orderCounts;

    _liveDocuments.clear();

    for (final doc in data.menu) {
      _liveDocuments[doc.reference.path] = doc;
    }

    _rebuildRecommendations();
  }

  // ====================================================
  // CALCULATE OUTSIDE BUILD METHOD
  // ====================================================

  void _rebuildRecommendations() {
    if (!mounted || _disposed) return;

    final next = _engine.buildRecommendations(
      documents: _liveDocuments.values.toList(),
      orderCounts: _orderCounts,
      restaurants: _eligibleRestaurants,
    );

    setState(() {
      _result = next;

      _loading = false;

      _hasError = false;

      _hasLoaded = true;
    });
  }

  // ====================================================
  // LIVE UPDATES FOR SELECTED ITEMS ONLY
  // ====================================================

  void _syncItemSubscriptions() {
    if (!_active) return;

    final selected =
        <String, DocumentSnapshot>{};

    for (final recommendation in _result.items) {
      for (final variant
          in recommendation.variants) {
        selected[variant.reference.path] =
            variant;
      }
    }

    // Remove listeners for items that are no
    // longer displayed.

    final removed = _itemSubscriptions.keys
        .where(
          (path) => !selected.containsKey(path),
        )
        .toList();

    for (final path in removed) {
      final subscription =
          _itemSubscriptions.remove(path);

      if (subscription != null) {
        unawaited(subscription.cancel());
      }
    }

    // Listen only to the visible recommendation
    // groups and their loaded variants.

    for (final entry in selected.entries) {
      if (_itemSubscriptions.containsKey(
        entry.key,
      )) {
        continue;
      }

      final path = entry.key;

      final generation = _generation;

      final subscription = entry.value.reference
          .snapshots()
          .listen(
        (snapshot) {
          if (!_active ||
              !_itemSubscriptions.containsKey(
                path,
              )) {
            return;
          }

          final previous = _liveDocuments[path];

          if (!snapshot.exists) {
            _liveDocuments.remove(path);

            _scheduleLiveUpdate();

            return;
          }

          if (previous != null &&
              _sameRelevantData(
                previous,
                snapshot,
              )) {
            return;
          }

          _liveDocuments[path] = snapshot;

          _scheduleLiveUpdate();
        },
        onError: (Object error) {
          debugPrint(
            '[FoodFavourites] Live item error '
            '$generation: $error',
          );
        },
      );

      _itemSubscriptions[path] = subscription;
    }
  }

  // ====================================================
  // IGNORE IDENTICAL LIVE SNAPSHOTS
  // ====================================================

  bool _sameRelevantData(
    DocumentSnapshot previous,
    DocumentSnapshot next,
  ) {
    final a = favouriteData(previous);

    final b = favouriteData(next);

    const fields = [
      'name',
      'price',
      'stock',
      'available',
      'image',
      'imageUrl',
      'description',
      'rating',
      'isVeg',
      'groupName',
      'sizeOrder',
      'sizeLabel',
      'category',
      'selling_price',
      'mrp',
      'popularity',
    ];

    for (final field in fields) {
      if (a[field] != b[field]) {
        return false;
      }
    }

    return favouriteTags(a).join('|') ==
        favouriteTags(b).join('|');
  }

  // ====================================================
  // BATCH LIVE UPDATES
  // ====================================================

  void _scheduleLiveUpdate() {
    _liveUpdateTimer?.cancel();

    _liveUpdateTimer = Timer(
      _updateDebounce,
      () {
        if (!_active) return;

        _rebuildRecommendations();

        _syncItemSubscriptions();
      },
    );
  }

  // ====================================================
  // PERIODIC BACKGROUND REFRESH
  // ====================================================

  void _startRefreshTimer() {
    if (!_active) return;

    if (_refreshTimer?.isActive == true) {
      return;
    }

    _refreshTimer = Timer.periodic(
      _refreshInterval,
      (_) {
        if (!_active) return;

        unawaited(
          _loadRecommendations(
            forceRefresh: true,
          ),
        );
      },
    );
  }

  // ====================================================
  // PAUSE / RESUME
  // ====================================================

  void _pauseUpdates() {
    _startupTimer?.cancel();

    _reloadTimer?.cancel();

    _liveUpdateTimer?.cancel();

    _refreshTimer?.cancel();

    _refreshTimer = null;

    _cancelItemSubscriptions();
  }

  void _resumeUpdates() {
    if (!_active) return;

    if (!_hasLoaded) {
      _scheduleInitialLoad();

      return;
    }

    _syncItemSubscriptions();

    _startRefreshTimer();

    unawaited(
      _loadRecommendations(
        forceRefresh: true,
      ),
    );
  }

  @override
  void didChangeAppLifecycleState(
    AppLifecycleState state,
  ) {
    _appActive =
        state == AppLifecycleState.resumed;

    if (!_appActive) {
      _pauseUpdates();
    } else {
      _resumeUpdates();
    }
  }

  // ====================================================
  // CANCEL ITEM LISTENERS
  // ====================================================

  void _cancelItemSubscriptions() {
    for (final subscription
        in _itemSubscriptions.values) {
      unawaited(subscription.cancel());
    }

    _itemSubscriptions.clear();
  }

  // ====================================================
  // ORIGINAL FAVOURITES HEADING
  // ====================================================

  Widget _buildHeading({
    required bool returning,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: 16,
      ),
      child: Row(
        children: [
          const Icon(
            Icons.favorite_rounded,
            color: Color(0xFF742C40),
            size: 26,
          ),

          const SizedBox(width: 9),

          Expanded(
            child: Column(
              crossAxisAlignment:
                  CrossAxisAlignment.start,
              children: [
                Text(
                  returning
                      ? 'Your Favourites'
                      : 'Picked For You',
                  style: const TextStyle(
                    fontSize: 23,
                    fontWeight: FontWeight.w900,
                    color: Color(0xFF381421),
                  ),
                ),

                const Text(
                  'Made for your cravings',
                  style: TextStyle(
                    fontSize: 12,
                    color: Colors.black54,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ====================================================
  // LIGHTWEIGHT LOADING PLACEHOLDER
  // ====================================================

  Widget _buildLoading() {
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment:
            CrossAxisAlignment.start,
        children: [
          _buildHeading(returning: false),

          const SizedBox(height: 8),

          SizedBox(
            height: 256,
            child: Shimmer.fromColors(
              enabled: _active,
              baseColor: Colors.grey.shade200,
              highlightColor: Colors.grey.shade100,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                physics:
                    const NeverScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(
                  16,
                  2,
                  16,
                  8,
                ),
                itemCount: 3,
                separatorBuilder: (_, __) =>
                    const SizedBox(width: 10),
                itemBuilder: (_, __) {
                  return Container(
                    width: 168,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius:
                          BorderRadius.circular(14),
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ====================================================
  // ERROR / RETRY
  // ====================================================

  Widget _buildError() {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment:
            CrossAxisAlignment.start,
        children: [
          const Text(
            'Unable to load recommendations.',
            style: TextStyle(
              color: Colors.black54,
            ),
          ),

          TextButton(
            onPressed: () {
              unawaited(
                _loadRecommendations(
                  forceRefresh: true,
                ),
              );
            },
            child: const Text('Try again'),
          ),
        ],
      ),
    );
  }

  // ====================================================
  // ORIGINAL RECOMMENDATION ROW
  // ====================================================

  Widget _buildRecommendations() {
    final items = _result.items;

    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment:
            CrossAxisAlignment.start,
        children: [
          _buildHeading(
            returning:
                _result.returningCustomer,
          ),

          const SizedBox(height: 8),

          SizedBox(
            height: 256,
            child: ListView.separated(
              controller: _scrollController,

              scrollDirection: Axis.horizontal,

              padding: const EdgeInsets.fromLTRB(
                16,
                2,
                16,
                8,
              ),

              itemCount: items.length,

              cacheExtent: 178,

              addAutomaticKeepAlives: false,

              addRepaintBoundaries: true,

              separatorBuilder: (_, __) =>
                  const SizedBox(width: 10),

              itemBuilder: (context, index) {
                final recommendation = items[index];

                return SizedBox(
                  key: ValueKey(
                    recommendation.key,
                  ),

                  width: 168,

                  child: widget.cardBuilder(
                    context,
                    recommendation,
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  // ====================================================
  // BUILD
  // ====================================================

  @override
  Widget build(BuildContext context) {
    // No Firebase queries.
    // No recommendation sorting.
    // No distance calculations.
    // No order history processing.

    if (_loading && _result.items.isEmpty) {
      return _buildLoading();
    }

    if (_hasError && _result.items.isEmpty) {
      return _buildError();
    }

    if (_result.items.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Text(
          'No recommended food items within '
          'your delivery area yet.',
        ),
      );
    }

    return _buildRecommendations();
  }

  // ====================================================
  // DISPOSE
  // ====================================================

  @override
  void dispose() {
    _disposed = true;

    _generation++;

    WidgetsBinding.instance.removeObserver(this);

    _startupTimer?.cancel();

    _reloadTimer?.cancel();

    _liveUpdateTimer?.cancel();

    _refreshTimer?.cancel();

    final auth = _authSubscription;

    if (auth != null) {
      unawaited(auth.cancel());
    }

    _cancelItemSubscriptions();

    _liveDocuments.clear();

    _scrollController.dispose();

    super.dispose();
  }
}
