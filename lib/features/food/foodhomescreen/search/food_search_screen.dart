
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:geolocator/geolocator.dart';
import 'package:provider/provider.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shimmer/shimmer.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'package:fastevergo_v1/utils/auth_guards.dart';

import '../../cart/cart_provider.dart';
import '../../cart_screen.dart';
import '../../active_order_bottom_bar.dart';
import '../../RestaurantMenuScreen.dart';

import 'food_repository.dart';
import 'food_search_engine.dart';

// ======================================================
// FASTEVER SMART FOOD SEARCH
// ======================================================

const Color _primary = Color(0xFF381421);
const Color _primaryLight = Color(0xFF742C40);
const Color _background = Color(0xFFF8F8FA);
const Color _green = Color(0xFF218447);
const Color _muted = Color(0xFF777780);
const Color _border = Color(0xFFEAEAEF);

// ======================================================
// MAIN SEARCH SCREEN
// ======================================================

class FoodSearchScreen extends StatefulWidget {
  final Position userPosition;
  final String initialQuery;

  const FoodSearchScreen({
    super.key,
    required this.userPosition,
    this.initialQuery = '',
  });

  @override
  State<FoodSearchScreen> createState() =>
      _FoodSearchScreenState();
}

class _FoodSearchScreenState
    extends State<FoodSearchScreen> {
  final FoodRepository _repository =
      FoodRepository.instance;

  final FoodSearchEngine _engine =
      FoodSearchEngine();

  final TextEditingController _searchController =
      TextEditingController();

  final FocusNode _focusNode = FocusNode();

  final ScrollController _scrollController =
      ScrollController();

  StreamSubscription<
      QuerySnapshot<Map<String, dynamic>>>?
      _restaurantSubscription;

  Timer? _debounce;
  Timer? _initialTimeout;
  Timer? _indexDebounce;
  Timer? _startupTimer;
  bool _indexDirty = true;

  bool _restaurantLoading = true;
  bool _restaurantError = false;
  bool _timedOut = false;
  bool _submitted = false;
  bool _openingRestaurant = false;
  bool _openingCart = false;
  bool _disposed = false;

  String _query = '';
  String _selectedTab = 'All';
  String _selectedFilter = '';
  String _selectedSort = 'Relevance';

  int _visibleFoodCount = 25;
  int _visibleRestaurantCount = 15;

  static const int _pageSize = 25;

  static const String _recentSearchKey =
      'fastever_recent_food_searches_v1';

  Map<String, SearchRestaurant> _restaurants = {};

  List<List<SearchDish>> _foodResults = [];

  List<SearchRestaurant> _restaurantResults = [];

  List<String> _suggestions = [];

  List<String> _recentSearches = [];

  static const List<String> _trendingSearches = [
    'Biriyani',
    'Mandi',
    'Shawarma',
    'Al Faham',
    'Burger',
    'Fried Chicken',
    'Parotta',
    'Ice Cream',
  ];

  static const Map<String, String> _quickFilters = {
    'Under \u20B9199': 'under 199',
    'Best Deals': 'best deals',
    'Pure Veg': 'pure veg',
    'Fast Delivery': 'fast delivery',
    'Near Me': 'near me',
    'Top Rated': 'top rated',
    'Non-Veg': 'non veg',
    'Big Deals': 'big deals',
    'Combo Deals': 'combo deals',
  };

  bool get _isLoading =>
      _restaurantLoading ||
      _repository.loading;

  bool get _hasError =>
      _restaurantError ||
      _repository.hasError ||
      _timedOut;

  bool get _hasSearch =>
      _query.trim().isNotEmpty ||
      _selectedFilter.isNotEmpty;

  bool get _showSuggestions =>
      !_submitted &&
      _query.trim().isNotEmpty &&
      _suggestions.isNotEmpty;

  // ====================================================
  // INITIALIZATION
  // ====================================================

  @override
  void initState() {
    super.initState();

    _query = widget.initialQuery.trim();

    _searchController.text = _query;

    _submitted = _query.isNotEmpty;

    _repository.acquire();

    _repository.addListener(
      _onRepositoryChanged,
    );

    unawaited(_loadRecentSearches());

    // Allow the search interface to render before
    // starting Firebase catalogue loading.

    WidgetsBinding.instance.addPostFrameCallback(
      (_) {
        if (!mounted) return;

        if (_query.isEmpty) {
          _focusNode.requestFocus();
        }

        // Keep initial keyboard and route animation separate from catalogue work.
        _startupTimer = Timer(const Duration(milliseconds: 350), () {
          if (!mounted || _disposed) return;
          _listenToRestaurants();
        });
      },
    );
  }

  @override
  void didUpdateWidget(
    covariant FoodSearchScreen oldWidget,
  ) {
    super.didUpdateWidget(oldWidget);

    final oldPosition = oldWidget.userPosition;
    final newPosition = widget.userPosition;

    if (oldPosition.latitude !=
            newPosition.latitude ||
        oldPosition.longitude !=
            newPosition.longitude) {
      _listenToRestaurants();
    }
  }

  // ====================================================
  // FIREBASE RESTAURANT LISTENER
  // ====================================================

  int _restaurantGeneration = 0;

  void _listenToRestaurants() {
    _startupTimer?.cancel();
    final generation = ++_restaurantGeneration;

    final previous = _restaurantSubscription;

    if (previous != null) {
      unawaited(previous.cancel());
    }

    _initialTimeout?.cancel();

    if (mounted) {
      setState(() {
        _restaurantLoading = true;
        _restaurantError = false;
        _timedOut = false;
      });
    }

    _initialTimeout = Timer(
      const Duration(seconds: 15),
      () {
        if (!mounted ||
            generation != _restaurantGeneration) {
          return;
        }

        if (_isLoading) {
          setState(() {
            _timedOut = true;
          });
        }
      },
    );

    _restaurantSubscription =
        FirebaseFirestore.instance
            .collection('restaurants')
            .snapshots()
            .listen(
      (snapshot) {
        if (!mounted ||
            generation != _restaurantGeneration) {
          return;
        }

        final next =
            <String, SearchRestaurant>{};

        for (final doc in snapshot.docs) {
          try {
            final restaurant = SearchRestaurant(
              doc,
              widget.userPosition,
            );

            if (restaurant.eligible) {
              next[doc.id] = restaurant;
            }
          } catch (error) {
            debugPrint(
              'FASTever search restaurant error: '
              '$error',
            );
          }
        }

        _restaurants = next;

        _restaurantLoading = false;
        _restaurantError = false;

        _repository.syncRestaurants(
          _restaurants.keys,
        );

        _onRepositoryChanged();
      },
      onError: (Object error) {
        if (!mounted ||
            generation != _restaurantGeneration) {
          return;
        }

        debugPrint(
          'FASTever restaurant search error: '
          '$error',
        );

        setState(() {
          _restaurantLoading = false;
          _restaurantError = true;
        });
      },
    );
  }

  // ====================================================
  // REPOSITORY UPDATES
  // ====================================================

  void _onRepositoryChanged() {
    if (!mounted || _disposed) return;

    _indexDirty = true;
    // Combine rapid Firebase menu updates.
    _indexDebounce?.cancel();

    _indexDebounce = Timer(
      const Duration(milliseconds: 180),
      () {
        if (!mounted || _disposed) return;

        _rebuildIndex();
      },
    );
  }

  void _rebuildIndex() {
    if (!mounted || _disposed) return;

    try {
      _indexDirty = true;

      if (!_isLoading) {
        _initialTimeout?.cancel();
        _timedOut = false;
      }

      _calculateResults(
        resetPagination: false,
      );
    } catch (error, stackTrace) {
      debugPrint(
        'FASTever search indexing error: $error',
      );

      debugPrintStack(
        stackTrace: stackTrace,
      );

      if (mounted) {
        setState(() {
          _restaurantError = true;
        });
      }
    }
  }

  // ====================================================
  // RECENT SEARCHES
  // ====================================================

  Future<void> _loadRecentSearches() async {
    try {
      final preferences =
          await SharedPreferences.getInstance();

      final saved = preferences.getStringList(
            _recentSearchKey,
          ) ??
          [];

      if (!mounted) return;

      setState(() {
        _recentSearches =
            saved.take(8).toList();
      });
    } catch (error) {
      debugPrint(
        'Recent search loading error: $error',
      );
    }
  }

  Future<void> _persistRecentSearches() async {
    try {
      final preferences =
          await SharedPreferences.getInstance();

      await preferences.setStringList(
        _recentSearchKey,
        List<String>.from(_recentSearches),
      );
    } catch (error) {
      debugPrint(
        'Recent search saving error: $error',
      );
    }
  }

  void _saveRecentSearch(String value) {
    final text = value.trim();

    if (text.isEmpty) return;

    final normalized = normalizeFood(text);

    _recentSearches.removeWhere(
      (item) =>
          normalizeFood(item) == normalized,
    );

    _recentSearches.insert(0, text);

    if (_recentSearches.length > 8) {
      _recentSearches =
          _recentSearches.take(8).toList();
    }

    unawaited(_persistRecentSearches());
  }

  void _clearRecentSearches() {
    setState(() {
      _recentSearches.clear();
    });

    unawaited(_persistRecentSearches());
  }

  void _removeRecentSearch(String value) {
    setState(() {
      _recentSearches.remove(value);
    });

    unawaited(_persistRecentSearches());
  }

  // ====================================================
  // SEARCH INPUT
  // ====================================================

  void _onSearchChanged(String value) {
    _debounce?.cancel();

    _query = value.trim();

    setState(() {
      _submitted = false;

      if (_query.isEmpty) {
        _suggestions = [];
      }
    });

    if (_query.isEmpty) {
      _calculateResults();
      return;
    }

    // Prevent searching on every keyboard event.

    _debounce = Timer(
      const Duration(milliseconds: 350),
      () {
        if (!mounted) return;

        _calculateResults();
      },
    );
  }

  void _submitSearch(String value) {
    _debounce?.cancel();

    final text = value.trim();

    _query = text;

    _searchController.value =
        TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(
        offset: text.length,
      ),
    );

    _submitted = true;

    _focusNode.unfocus();

    if (text.isNotEmpty) {
      _saveRecentSearch(text);
    }

    _calculateResults();
  }

  void _clearSearch() {
    _debounce?.cancel();

    _searchController.clear();

    _query = '';
    _selectedFilter = '';
    _selectedSort = 'Relevance';
    _selectedTab = 'All';

    _submitted = false;

    _suggestions = [];

    _calculateResults();

    _focusNode.requestFocus();
  }

  // ====================================================
  // SEARCH FILTERS
  // ====================================================

  void _applyFilter(String filter) {
    _debounce?.cancel();

    _selectedFilter =
        _selectedFilter == filter
            ? ''
            : filter;

    _submitted = true;

    _focusNode.unfocus();

    _calculateResults();
  }

  void _changeTab(String tab) {
    if (_selectedTab == tab) return;

    setState(() {
      _selectedTab = tab;
      _submitted = true;
      _visibleFoodCount = _pageSize;
      _visibleRestaurantCount = 15;
    });

    _scrollToTop();
  }

  void _scrollToTop() {
    if (!_scrollController.hasClients) {
      return;
    }

    _scrollController.jumpTo(0);
  }

  // ====================================================
  // CALCULATE SEARCH RESULTS
  // ====================================================

  void _calculateResults({
    bool resetPagination = true,
  }) {
    if (!mounted || _disposed) return;

    if (_hasSearch && _indexDirty) {
      try {
        _engine.rebuild(_repository.foods, _restaurants);
        _indexDirty = false;
      } catch (error) {
        debugPrint("FASTever search indexing error: $error");
        setState(() => _restaurantError = true);
        return;
      }
    }

    final query = SearchQuery(
      _query,
      filter: _selectedFilter,
      sort: _selectedSort,
    );

    final foods = _hasSearch
        ? _engine.search(query)
        : <List<SearchDish>>[];

    final restaurants =
        <SearchRestaurant>[];

    final restaurantScores =
        <String, int>{};

    if (_hasSearch && !query.foodOnly) {
      for (final restaurant
          in _restaurants.values) {
        if (!query.restaurantOK(
          restaurant,
        )) {
          continue;
        }

        final score = searchRank(
          restaurant.normalizedName,
          '${restaurant.normalizedName} '
          '${restaurant.cuisine}',
          query.text,
        );

        if (score > 0) {
          restaurants.add(restaurant);

          restaurantScores[
            restaurant.doc.id
          ] = score;
        }
      }

      restaurants.sort((first, second) {
        final availability =
            (second.open ? 1 : 0)
                .compareTo(
          first.open ? 1 : 0,
        );

        if (availability != 0) {
          return availability;
        }

        final score =
            (restaurantScores[
                        second.doc.id] ??
                    0)
                .compareTo(
          restaurantScores[
                  first.doc.id] ??
              0,
        );

        if (score != 0) {
          return score;
        }

        if (query.near) {
          final distance =
              (first.distance ??
                      double.infinity)
                  .compareTo(
            second.distance ??
                double.infinity,
          );

          if (distance != 0) {
            return distance;
          }
        }

        if (query.fast) {
          final time =
              (first.minutes ?? 99999)
                  .compareTo(
            second.minutes ?? 99999,
          );

          if (time != 0) {
            return time;
          }
        }

        final rating =
            (second.rating ?? 0)
                .compareTo(
          first.rating ?? 0,
        );

        if (rating != 0) {
          return rating;
        }

        return first.name.compareTo(
          second.name,
        );
      });
    }

    final suggestions =
        _submitted || _query.isEmpty
            ? <String>[]
            : _engine.suggestions(_query);

    setState(() {
      _foodResults = foods;

      _restaurantResults = restaurants;

      _suggestions = suggestions;

      if (resetPagination) {
        _visibleFoodCount = _pageSize;
        _visibleRestaurantCount = 15;
      }
    });

    if (resetPagination) {
      _scrollToTop();
    }
  }

  // ====================================================
  // PAGINATION
  // ====================================================

  void _loadMoreFood() {
    if (_visibleFoodCount >=
        _foodResults.length) {
      return;
    }

    setState(() {
      _visibleFoodCount += _pageSize;
    });
  }

  void _loadMoreRestaurants() {
    if (_visibleRestaurantCount >=
        _restaurantResults.length) {
      return;
    }

    setState(() {
      _visibleRestaurantCount += 15;
    });
  }

  // ====================================================
  // RETRY
  // ====================================================

  void _retry() {
    _timedOut = false;

    if (_restaurantError ||
        _restaurantLoading) {
      _listenToRestaurants();
    } else {
      _repository.retry(
        _restaurants.keys,
      );

      _rebuildIndex();
    }
  }

  // ====================================================
  // RESTAURANT NAVIGATION
  // ====================================================

  Future<void> _openRestaurant(
    SearchRestaurant restaurant,
  ) async {
    if (_openingRestaurant) return;

    _openingRestaurant = true;

    _focusNode.unfocus();

    if (_query.isNotEmpty) {
      _saveRecentSearch(_query);
    }

    try {
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) =>
              RestaurantMenuScreen(
            restaurantId:
                restaurant.doc.id,
            restaurantName:
                restaurant.name,
            userPosition:
                widget.userPosition,
          ),
        ),
      );
    } finally {
      _openingRestaurant = false;
    }
  }

  // ====================================================
  // CART NAVIGATION
  // ====================================================

  Future<void> _openCart() async {
    if (_openingCart) return;

    if (!requireLoginGlobal(
      'Please login to view your cart.',
    )) {
      return;
    }

    _openingCart = true;

    _focusNode.unfocus();

    try {
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => CartScreen(
            userPosition:
                widget.userPosition,
          ),
        ),
      );
    } finally {
      _openingCart = false;
    }
  }

  // ====================================================
  // SORT OPTIONS
  // ====================================================

  Future<void> _showSortOptions() async {
    _focusNode.unfocus();

    final selected =
        await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius:
            BorderRadius.vertical(
          top: Radius.circular(24),
        ),
      ),
      builder: (sheetContext) {
        return SafeArea(
          child: Column(
            mainAxisSize:
                MainAxisSize.min,
            children: [
              const SizedBox(height: 12),

              Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey.shade300,
                  borderRadius:
                      BorderRadius.circular(4),
                ),
              ),

              const Padding(
                padding: EdgeInsets.all(18),
                child: Text(
                  'Sort results',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight:
                        FontWeight.w800,
                    color: _primary,
                  ),
                ),
              ),

              for (final option in [
                'Relevance',
                'Price low to high',
                'Price high to low',
              ])
                ListTile(
                  title: Text(option),
                  trailing: Icon(
                    _selectedSort == option
                        ? Icons
                            .radio_button_checked
                        : Icons
                            .radio_button_off,
                    color: _primaryLight,
                  ),
                  onTap: () {
                    Navigator.pop(
                      sheetContext,
                      option,
                    );
                  },
                ),

              const SizedBox(height: 12),
            ],
          ),
        );
      },
    );

    if (!mounted || selected == null) {
      return;
    }

    _selectedSort = selected;

    _calculateResults();
  }

  // ====================================================
  // DISPOSE
  // ====================================================

  @override
  void dispose() {
    _disposed = true;
    _startupTimer?.cancel();

    _restaurantGeneration++;

    _debounce?.cancel();
    _initialTimeout?.cancel();
    _indexDebounce?.cancel();

    _restaurantSubscription?.cancel();

    _repository.removeListener(
      _onRepositoryChanged,
    );

    _repository.release();

    _searchController.dispose();
    _focusNode.dispose();
    _scrollController.dispose();

    super.dispose();
  }

  // ====================================================
  // MAIN BUILD
  // ====================================================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _background,

      resizeToAvoidBottomInset: true,

      bottomNavigationBar:
          MediaQuery.viewInsetsOf(context)
                      .bottom >
                  0
              ? null
              : Column(
                  mainAxisSize:
                      MainAxisSize.min,
                  children: [
                    const ActiveOrderBottomBar(),

                    _SearchCartBar(
                      onPressed: _openCart,
                    ),
                  ],
                ),

      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _buildSearchHeader(),

            if (_hasSearch)
              _buildResultsTabs(),

            if (_hasSearch)
              _buildFilterBar(),

            if (_isLoading &&
                !_timedOut)
              const LinearProgressIndicator(
                minHeight: 2,
                color: _primaryLight,
                backgroundColor:
                    Color(0xFFF0E5E9),
              ),

            Expanded(
              child: CustomScrollView(
                controller:
                    _scrollController,

                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior
                        .onDrag,

                slivers: [
                  if (!_hasSearch)
                    ..._buildDiscoverySlivers()
                  else
                    ..._buildResultSlivers(),

                  const SliverToBoxAdapter(
                    child:
                        SizedBox(height: 24),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ====================================================
  // SEARCH HEADER
  // ====================================================

  Widget _buildSearchHeader() {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(
        6,
        10,
        14,
        12,
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Back',
            onPressed: () {
              _focusNode.unfocus();

              Navigator.maybePop(context);
            },
            icon: const Icon(
              Icons.arrow_back_rounded,
              color: _primary,
              size: 25,
            ),
          ),

          Expanded(
            child: Container(
              height: 52,
              decoration: BoxDecoration(
                color: const Color(
                  0xFFF7F7F9,
                ),
                borderRadius:
                    BorderRadius.circular(15),
                border: Border.all(
                  color: _border,
                ),
              ),
              child: Row(
                children: [
                  const SizedBox(width: 13),

                  const Icon(
                    Icons.search_rounded,
                    color: _primaryLight,
                    size: 24,
                  ),

                  const SizedBox(width: 10),

                  Expanded(
                    child: TextField(
                      controller:
                          _searchController,

                      focusNode: _focusNode,

                      textInputAction:
                          TextInputAction.search,

                      autocorrect: false,

                      maxLength: 120,

                      onChanged:
                          _onSearchChanged,

                      onSubmitted:
                          _submitSearch,

                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight:
                            FontWeight.w600,
                        color: _primary,
                      ),

                      decoration:
                          const InputDecoration(
                        hintText:
                            'Search food or restaurants',
                        hintStyle: TextStyle(
                          fontSize: 13,
                          color: _muted,
                          fontWeight:
                              FontWeight.w400,
                        ),
                        border:
                            InputBorder.none,
                        counterText: '',
                        isDense: true,
                        contentPadding:
                            EdgeInsets.zero,
                      ),
                    ),
                  ),

                  if (_query.isNotEmpty)
                    IconButton(
                      tooltip: 'Clear search',
                      onPressed: _clearSearch,
                      icon: const Icon(
                        Icons.close_rounded,
                        color: _muted,
                        size: 20,
                      ),
                    )
                  else
                    const SizedBox(width: 12),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ====================================================
  // RESULTS TABS
  // ====================================================

  Widget _buildResultsTabs() {
    final tabs = <String, int>{
      'All':
          _foodResults.length +
              _restaurantResults.length,

      'Food Items':
          _foodResults.length,

      'Restaurants':
          _restaurantResults.length,
    };

    return Container(
      color: Colors.white,
      child: Row(
        children: tabs.entries.map((entry) {
          final selected =
              _selectedTab == entry.key;

          return Expanded(
            child: InkWell(
              onTap: () =>
                  _changeTab(entry.key),

              child: Container(
                padding:
                    const EdgeInsets.symmetric(
                  vertical: 14,
                  horizontal: 4,
                ),

                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color: selected
                          ? _primaryLight
                          : Colors.transparent,
                      width: 3,
                    ),
                  ),
                ),

                child: Text(
                  '${entry.key} '
                  '(${entry.value})',

                  textAlign: TextAlign.center,

                  maxLines: 1,

                  overflow:
                      TextOverflow.ellipsis,

                  style: TextStyle(
                    color: selected
                        ? _primaryLight
                        : _muted,

                    fontSize: 12,

                    fontWeight: selected
                        ? FontWeight.w800
                        : FontWeight.w500,
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  // ====================================================
  // FILTER BAR
  // ====================================================

  Widget _buildFilterBar() {
    return Container(
      height: 59,
      color: Colors.white,

      child: ListView(
        scrollDirection: Axis.horizontal,

        padding:
            const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 10,
        ),

        children: [
          _filterChip(
            label: 'Sort',
            icon: Icons.swap_vert_rounded,
            selected:
                _selectedSort != 'Relevance',
            onTap: _showSortOptions,
          ),

          const SizedBox(width: 8),

          for (final entry
              in _quickFilters.entries) ...[
            _filterChip(
              label: entry.key,
              selected:
                  _selectedFilter ==
                      entry.value,
              onTap: () =>
                  _applyFilter(entry.value),
            ),

            const SizedBox(width: 8),
          ],
        ],
      ),
    );
  }

  Widget _filterChip({
    required String label,
    required bool selected,
    required VoidCallback onTap,
    IconData? icon,
  }) {
    return Material(
      color: selected
          ? _primaryLight
          : Colors.white,

      borderRadius:
          BorderRadius.circular(11),

      child: InkWell(
        borderRadius:
            BorderRadius.circular(11),

        onTap: onTap,

        child: Container(
          padding:
              const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 8,
          ),

          decoration: BoxDecoration(
            borderRadius:
                BorderRadius.circular(11),

            border: Border.all(
              color: selected
                  ? _primaryLight
                  : _border,
            ),
          ),

          child: Row(
            mainAxisSize: MainAxisSize.min,

            children: [
              if (icon != null) ...[
                Icon(
                  icon,
                  size: 16,
                  color: selected
                      ? Colors.white
                      : _primary,
                ),

                const SizedBox(width: 5),
              ],

              Text(
                label,

                style: TextStyle(
                  fontSize: 12,

                  fontWeight:
                      FontWeight.w600,

                  color: selected
                      ? Colors.white
                      : _primary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ====================================================
  // DISCOVERY UI BEFORE SEARCHING
  // ====================================================

  List<Widget> _buildDiscoverySlivers() {
    return [
      if (_recentSearches.isNotEmpty)
        SliverToBoxAdapter(
          child: _buildRecentSearches(),
        ),

      SliverToBoxAdapter(
        child: _buildTrendingSearches(),
      ),

      SliverToBoxAdapter(
        child: _buildQuickFilters(),
      ),

      if (_hasError)
        SliverToBoxAdapter(
          child: _buildErrorCard(),
        ),

      SliverToBoxAdapter(
        child: _buildSearchTips(),
      ),
    ];
  }

  Widget _sectionHeading(
    String title, {
    String? action,
    VoidCallback? onAction,
  }) {
    return Row(
      children: [
        Expanded(
          child: Text(
            title,

            style: const TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w800,
              color: _primary,
              letterSpacing: -0.4,
            ),
          ),
        ),

        if (action != null)
          TextButton(
            onPressed: onAction,

            child: Text(
              action,

              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: _primaryLight,
              ),
            ),
          ),
      ],
    );
  }

  // ====================================================
  // RECENT SEARCH UI
  // ====================================================

  Widget _buildRecentSearches() {
    return Container(
      color: Colors.white,

      margin:
          const EdgeInsets.only(top: 8),

      padding:
          const EdgeInsets.fromLTRB(
        18,
        10,
        18,
        16,
      ),

      child: Column(
        crossAxisAlignment:
            CrossAxisAlignment.start,

        children: [
          _sectionHeading(
            'Recent searches',
            action: 'Clear all',
            onAction: _clearRecentSearches,
          ),

          const SizedBox(height: 8),

          Wrap(
            spacing: 8,
            runSpacing: 8,

            children: _recentSearches.map(
              (value) {
                return InputChip(
                  avatar: const Icon(
                    Icons.history_rounded,
                    size: 16,
                    color: _muted,
                  ),

                  label: Text(value),

                  labelStyle:
                      const TextStyle(
                    fontSize: 12,
                    color: _primary,
                  ),

                  backgroundColor:
                      const Color(0xFFF8F8FA),

                  side: const BorderSide(
                    color: _border,
                  ),

                  onPressed: () =>
                      _submitSearch(value),

                  onDeleted: () =>
                      _removeRecentSearch(
                    value,
                  ),

                  deleteIcon: const Icon(
                    Icons.close_rounded,
                    size: 15,
                  ),
                );
              },
            ).toList(),
          ),
        ],
      ),
    );
  }

  // ====================================================
  // TRENDING SEARCH UI
  // ====================================================

  Widget _buildTrendingSearches() {
    return Container(
      color: Colors.white,

      margin:
          const EdgeInsets.only(top: 8),

      padding: const EdgeInsets.all(18),

      child: Column(
        crossAxisAlignment:
            CrossAxisAlignment.start,

        children: [
          _sectionHeading(
            'Trending searches',
          ),

          const SizedBox(height: 6),

          const Text(
            'Find something delicious today',
            style: TextStyle(
              fontSize: 12,
              color: _muted,
            ),
          ),

          const SizedBox(height: 16),

          Wrap(
            spacing: 9,
            runSpacing: 10,

            children:
                _trendingSearches.map(
              (value) {
                return Material(
                  color: const Color(
                    0xFFF9F3F5,
                  ),

                  borderRadius:
                      BorderRadius.circular(12),

                  child: InkWell(
                    borderRadius:
                        BorderRadius.circular(12),

                    onTap: () =>
                        _submitSearch(value),

                    child: Padding(
                      padding:
                          const EdgeInsets.symmetric(
                        horizontal: 13,
                        vertical: 11,
                      ),

                      child: Row(
                        mainAxisSize:
                            MainAxisSize.min,

                        children: [
                          const Icon(
                            Icons
                                .trending_up_rounded,
                            color:
                                _primaryLight,
                            size: 17,
                          ),

                          const SizedBox(
                            width: 7,
                          ),

                          Text(
                            value,

                            style:
                                const TextStyle(
                              fontSize: 13,
                              fontWeight:
                                  FontWeight.w600,
                              color: _primary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ).toList(),
          ),
        ],
      ),
    );
  }

  // ====================================================
  // QUICK FILTER UI
  // ====================================================

  Widget _buildQuickFilters() {
    final icons = <IconData>[
      Icons.currency_rupee_rounded,
      Icons.local_offer_outlined,
      Icons.eco_outlined,
      Icons.delivery_dining_rounded,
      Icons.near_me_outlined,
      Icons.star_outline_rounded,
    ];

    final entries =
        _quickFilters.entries.take(6).toList();

    return Container(
      color: Colors.white,

      margin:
          const EdgeInsets.only(top: 8),

      padding: const EdgeInsets.all(18),

      child: Column(
        crossAxisAlignment:
            CrossAxisAlignment.start,

        children: [
          _sectionHeading('Quick filters'),

          const SizedBox(height: 14),

          LayoutBuilder(
            builder: (context, constraints) {
              final width =
                  (constraints.maxWidth - 20) /
                      3;

              return Wrap(
                spacing: 10,
                runSpacing: 10,

                children: List.generate(
                  entries.length,
                  (index) {
                    final entry =
                        entries[index];

                    return SizedBox(
                      width: width,

                      child: Material(
                        color: const Color(
                          0xFFF8F8FA,
                        ),

                        borderRadius:
                            BorderRadius.circular(
                          14,
                        ),

                        child: InkWell(
                          borderRadius:
                              BorderRadius.circular(
                            14,
                          ),

                          onTap: () =>
                              _applyFilter(
                            entry.value,
                          ),

                          child: Container(
                            padding:
                                const EdgeInsets
                                    .symmetric(
                              vertical: 16,
                              horizontal: 5,
                            ),

                            decoration:
                                BoxDecoration(
                              borderRadius:
                                  BorderRadius
                                      .circular(
                                14,
                              ),

                              border: Border.all(
                                color: _border,
                              ),
                            ),

                            child: Column(
                              children: [
                                Icon(
                                  icons[index],
                                  color: index == 2
                                      ? _green
                                      : _primaryLight,
                                  size: 25,
                                ),

                                const SizedBox(
                                  height: 9,
                                ),

                                Text(
                                  entry.key,

                                  maxLines: 1,

                                  overflow:
                                      TextOverflow
                                          .ellipsis,

                                  textAlign:
                                      TextAlign
                                          .center,

                                  style:
                                      const TextStyle(
                                    fontSize: 11,
                                    fontWeight:
                                        FontWeight
                                            .w700,
                                    color: _primary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  // ====================================================
  // SMART SEARCH EXAMPLES
  // ====================================================

  Widget _buildSearchTips() {
    const examples = [
      'Chicken under 100',
      'Veg breakfast',
      'Half alfaham',
      'à´¬àµ€à´«àµ à´ªàµŠà´±àµ‹à´Ÿàµà´Ÿ',
      'Shawarma near me',
    ];

    return Container(
      margin: const EdgeInsets.all(16),

      padding: const EdgeInsets.all(18),

      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [
            _primary,
            _primaryLight,
          ],
        ),

        borderRadius:
            BorderRadius.circular(18),
      ),

      child: Column(
        crossAxisAlignment:
            CrossAxisAlignment.start,

        children: [
          const Row(
            children: [
              Icon(
                Icons.auto_awesome_rounded,
                color: Colors.white,
                size: 20,
              ),

              SizedBox(width: 9),

              Expanded(
                child: Text(
                  'Search your way',

                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight:
                        FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 8),

          const Text(
            'Try English, Malayalam or Manglish. '
            'Search by food, price or preference.',

            style: TextStyle(
              color: Colors.white70,
              fontSize: 12,
              height: 1.5,
            ),
          ),

          const SizedBox(height: 14),

          Wrap(
            spacing: 7,
            runSpacing: 8,

            children: examples.map((value) {
              return InkWell(
                borderRadius:
                    BorderRadius.circular(9),

                onTap: () =>
                    _submitSearch(value),

                child: Container(
                  padding:
                      const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),

                  decoration: BoxDecoration(
                    color: Colors.white
                        .withOpacity(0.12),

                    borderRadius:
                        BorderRadius.circular(9),
                  ),

                  child: Text(
                    value,

                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  // ====================================================
  // SEARCH SUGGESTIONS
  // ====================================================

  Widget _buildSuggestions() {
    return Container(
      color: Colors.white,

      padding:
          const EdgeInsets.fromLTRB(
        12,
        8,
        12,
        10,
      ),

      child: Column(
        children: [
          for (final suggestion
              in _suggestions)
            ListTile(
              dense: true,

              contentPadding:
                  const EdgeInsets.symmetric(
                horizontal: 6,
              ),

              leading: const Icon(
                Icons.search_rounded,
                color: _muted,
                size: 20,
              ),

              title: _HighlightedText(
                text: suggestion,
                words:
                    _engine.highlightWords(
                  _query,
                ),

                style: const TextStyle(
                  fontSize: 14,
                  color: _primary,
                  fontWeight: FontWeight.w500,
                ),
              ),

              trailing: const Icon(
                Icons.north_west_rounded,
                color: _muted,
                size: 17,
              ),

              onTap: () =>
                  _submitSearch(suggestion),
            ),

          const Divider(height: 1),

          ListTile(
            leading: const Icon(
              Icons.manage_search_rounded,
              color: _primaryLight,
            ),

            title: Text(
              'See all results for "$_query"',

              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: _primaryLight,
              ),
            ),

            onTap: () =>
                _submitSearch(_query),
          ),
        ],
      ),
    );
  }

  // ====================================================
  // SEARCH RESULT SLIVERS
  // ====================================================

  List<Widget> _buildResultSlivers() {
    final showFood =
        _selectedTab != 'Restaurants';

    final showRestaurants =
        _selectedTab != 'Food Items';

    final hasVisibleResults =
        (showFood &&
                _foodResults.isNotEmpty) ||
            (showRestaurants &&
                _restaurantResults.isNotEmpty);

    final highlightWords =
        _engine.highlightWords(_query);

    final slivers = <Widget>[];

    if (_showSuggestions) {
      slivers.add(
        SliverToBoxAdapter(
          child: _buildSuggestions(),
        ),
      );
    }

    if (_hasError) {
      slivers.add(
        SliverToBoxAdapter(
          child: _buildErrorCard(),
        ),
      );
    }

    if (!hasVisibleResults) {
      if (_isLoading && !_timedOut) {
        slivers.add(
          _buildLoadingSliver(),
        );
      } else if (!_hasError) {
        slivers.add(
          SliverToBoxAdapter(
            child: _buildEmptyResults(),
          ),
        );
      }

      return slivers;
    }

    if (showRestaurants &&
        _restaurantResults.isNotEmpty) {
      final count =
          _selectedTab == 'All'
              ? _restaurantResults.length
                  .clamp(0, 3)
                  .toInt()
              : _restaurantResults.length
                  .clamp(
                    0,
                    _visibleRestaurantCount,
                  )
                  .toInt();

      slivers.add(
        SliverToBoxAdapter(
          child: _resultHeading(
            'Restaurants',
            _restaurantResults.length,
          ),
        ),
      );

      slivers.add(
        SliverPadding(
          padding:
              const EdgeInsets.symmetric(
            horizontal: 14,
          ),

          sliver: SliverList(
            delegate:
                SliverChildBuilderDelegate(
              (context, index) {
                final restaurant =
                    _restaurantResults[index];

                return _SearchRestaurantCard(
                  key: ValueKey(
                    restaurant.doc.id,
                  ),

                  restaurant: restaurant,

                  highlightWords:
                      highlightWords,

                  onTap: () =>
                      _openRestaurant(
                    restaurant,
                  ),
                );
              },

              childCount: count,
            ),
          ),
        ),
      );

      if (count <
          _restaurantResults.length) {
        slivers.add(
          SliverToBoxAdapter(
            child: _buildLoadMoreButton(
              label: _selectedTab == 'All'
                  ? 'View all restaurants'
                  : 'Load more restaurants',

              onTap: _selectedTab == 'All'
                  ? () => _changeTab(
                        'Restaurants',
                      )
                  : _loadMoreRestaurants,
            ),
          ),
        );
      }
    }

    if (showFood &&
        _foodResults.isNotEmpty) {
      final count = _foodResults.length
          .clamp(0, _visibleFoodCount)
          .toInt();

      slivers.add(
        SliverToBoxAdapter(
          child: _resultHeading(
            'Food items',
            _foodResults.length,
          ),
        ),
      );

      slivers.add(
        SliverPadding(
          padding:
              const EdgeInsets.symmetric(
            horizontal: 14,
          ),

          sliver: SliverList(
            delegate:
                SliverChildBuilderDelegate(
              (context, index) {
                final group =
                    _foodResults[index];

                return RepaintBoundary(
                  key: ValueKey(
                    '${group.first.restaurant.doc.id}'
                    '/${group.first.group}',
                  ),

                  child: _SearchFoodCard(
                    items: group,
                    allPortions: () => _engine.index.where((d) => d.restaurant.doc.id == group.first.restaurant.doc.id && d.group == group.first.group && d.data['isVeg'] == group.first.data['isVeg'] && d.portionOrder < 6).toList(),

                    highlightWords:
                        highlightWords,

                    onRestaurantTap: () =>
                        _openRestaurant(
                      group.first.restaurant,
                    ),

                    onItemAdded: () {
                      if (_query.isNotEmpty) {
                        _saveRecentSearch(
                          _query,
                        );
                      }
                    },
                  ),
                );
              },

              childCount: count,
            ),
          ),
        ),
      );

      if (count < _foodResults.length) {
        slivers.add(
          SliverToBoxAdapter(
            child: _buildLoadMoreButton(
              label:
                  'Load more food items',

              onTap: _loadMoreFood,
            ),
          ),
        );
      }

      slivers.add(
        SliverToBoxAdapter(
          child: Padding(
            padding:
                const EdgeInsets.all(16),

            child: Text(
              'Showing $count of '
              '${_foodResults.length} food results',

              textAlign: TextAlign.center,

              style: const TextStyle(
                fontSize: 12,
                color: _muted,
              ),
            ),
          ),
        ),
      );
    }

    return slivers;
  }

  Widget _resultHeading(
    String title,
    int count,
  ) {
    return Padding(
      padding:
          const EdgeInsets.fromLTRB(
        18,
        20,
        18,
        12,
      ),

      child: Row(
        children: [
          Expanded(
            child: Text(
              title,

              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: _primary,
              ),
            ),
          ),

          Text(
            '$count results',

            style: const TextStyle(
              fontSize: 12,
              color: _muted,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLoadMoreButton({
    required String label,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding:
          const EdgeInsets.fromLTRB(
        18,
        8,
        18,
        8,
      ),

      child: OutlinedButton(
        onPressed: onTap,

        style: OutlinedButton.styleFrom(
          foregroundColor: _primaryLight,

          side: const BorderSide(
            color: _primaryLight,
          ),

          padding:
              const EdgeInsets.symmetric(
            vertical: 14,
          ),

          shape: RoundedRectangleBorder(
            borderRadius:
                BorderRadius.circular(12),
          ),
        ),

        child: Row(
          mainAxisAlignment:
              MainAxisAlignment.center,

          children: [
            Text(
              label,

              style: const TextStyle(
                fontWeight: FontWeight.w700,
              ),
            ),

            const SizedBox(width: 8),

            const Icon(
              Icons.expand_more_rounded,
              size: 20,
            ),
          ],
        ),
      ),
    );
  }

  // ====================================================
  // EMPTY RESULTS
  // ====================================================

  Widget _buildEmptyResults() {
    return Padding(
      padding:
          const EdgeInsets.symmetric(
        horizontal: 25,
        vertical: 48,
      ),

      child: Column(
        children: [
          Container(
            width: 86,
            height: 86,

            decoration: const BoxDecoration(
              color: Color(0xFFF2E7EB),
              shape: BoxShape.circle,
            ),

            child: const Icon(
              Icons.search_off_rounded,
              color: _primaryLight,
              size: 43,
            ),
          ),

          const SizedBox(height: 20),

          const Text(
            'No results found',

            style: TextStyle(
              fontSize: 21,
              fontWeight: FontWeight.w800,
              color: _primary,
            ),
          ),

          const SizedBox(height: 9),

          const Text(
            'Try another food name, '
            'a different spelling or remove '
            'some filters.',

            textAlign: TextAlign.center,

            style: TextStyle(
              fontSize: 13,
              color: _muted,
              height: 1.5,
            ),
          ),

          const SizedBox(height: 18),

          if (_selectedFilter.isNotEmpty)
            OutlinedButton(
              onPressed: () {
                _selectedFilter = '';

                _calculateResults();
              },

              child: const Text(
                'Remove filter',
              ),
            ),

          TextButton(
            onPressed: _clearSearch,

            child: const Text(
              'Try another search',
            ),
          ),
        ],
      ),
    );
  }

  // ====================================================
  // ERROR STATE
  // ====================================================

  Widget _buildErrorCard() {
    return Container(
      margin: const EdgeInsets.all(14),

      padding: const EdgeInsets.all(14),

      decoration: BoxDecoration(
        color: const Color(0xFFFFF4E8),

        borderRadius:
            BorderRadius.circular(13),
      ),

      child: Row(
        children: [
          const Icon(
            Icons.wifi_off_rounded,
            color: Colors.deepOrange,
          ),

          const SizedBox(width: 10),

          Expanded(
            child: Text(
              _timedOut
                  ? 'Search is taking longer '
                      'than expected.'
                  : 'Some search data could '
                      'not be loaded.',

              style: const TextStyle(
                fontSize: 12,
                color: Color(0xFF8C4B20),
              ),
            ),
          ),

          TextButton(
            onPressed: _retry,

            child: const Text(
              'Retry',

              style: TextStyle(
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ====================================================
  // SHIMMER LOADING
  // ====================================================

  Widget _buildLoadingSliver() {
    return SliverPadding(
      padding: const EdgeInsets.all(14),

      sliver: SliverList(
        delegate: SliverChildBuilderDelegate(
          (context, index) {
            return Shimmer.fromColors(
              baseColor:
                  Colors.grey.shade200,

              highlightColor:
                  Colors.grey.shade100,

              child: Container(
                height: 146,

                margin:
                    const EdgeInsets.only(
                  bottom: 12,
                ),

                decoration: BoxDecoration(
                  color: Colors.white,

                  borderRadius:
                      BorderRadius.circular(
                    16,
                  ),
                ),
              ),
            );
          },

          childCount: 4,
        ),
      ),
    );
  }
}

// ======================================================
// SEARCH RESULT FOOD CARD
// ======================================================

class _SearchFoodCard extends StatefulWidget {
  final List<SearchDish> items;
  final List<SearchDish> Function() allPortions;

  final List<String> highlightWords;

  final VoidCallback onRestaurantTap;

  final VoidCallback onItemAdded;

  const _SearchFoodCard({
    super.key,
    required this.items,
    required this.allPortions,
    required this.highlightWords,
    required this.onRestaurantTap,
    required this.onItemAdded,
  });

  @override
  State<_SearchFoodCard> createState() =>
      _SearchFoodCardState();
}

class _SearchFoodCardState
    extends State<_SearchFoodCard> {
  String? _selectedId;

  bool _busy = false;
  bool _pickerOpen = false;

  SearchDish get _selected {
    for (final item in widget.items) {
      if (item.uniqueKey == _selectedId) {
        return item;
      }
    }

    return widget.items.first;
  }

  @override
  void initState() {
    super.initState();

    _selectedId =
        widget.items.first.uniqueKey;
  }

  @override
  void didUpdateWidget(
    covariant _SearchFoodCard oldWidget,
  ) {
    super.didUpdateWidget(oldWidget);

    final exists = widget.items.any(
      (item) =>
          item.uniqueKey == _selectedId,
    );

    if (!exists) {
      _selectedId =
          widget.items.first.uniqueKey;
    }
  }

  String _imageUrl(SearchData data) {
    return searchText(
      data['imageUrl'] ??
          data['imageURL'] ??
          data['image'] ??
          '',
    );
  }

  String _portionLabel(SearchDish dish) {
    final explicit =
        searchText(dish.data['sizeLabel']);

    if (explicit.isNotEmpty) {
      return explicit;
    }

    switch (dish.portionOrder) {
      case 1:
        return 'Quarter';

      case 2:
        return 'Half';

      case 3:
        return '3/4';

      case 4:
        return 'Full';

      case 5:
        return 'Family';

      default:
        return dish.displayName;
    }
  }

  void _message(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),

          behavior:
              SnackBarBehavior.floating,

          duration:
              const Duration(seconds: 2),
        ),
      );
  }

  Future<void> _pickOrAdd() async {
    if (_busy || _pickerOpen) return;
    final options = widget.allPortions()
      ..sort((a, b) => a.portionOrder.compareTo(b.portionOrder));
    if (options.length < 2) {
      await _addItem();
      return;
    }
    int selected = options.indexWhere((d) => d.uniqueKey == _selected.uniqueKey && d.available);
    if (selected < 0) selected = options.indexWhere((d) => d.available);
    if (selected < 0) return;
    _pickerOpen = true;
    SearchDish? choice;
    try {
      choice = await showModalBottomSheet<SearchDish>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: Colors.transparent,
        builder: (sheetContext) => StatefulBuilder(
          builder: (sheetContext, update) => SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.all(20),
              decoration: const BoxDecoration(color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
              child: Column(mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start, children: [
                Center(child: Container(width: 42, height: 5,
                  decoration: BoxDecoration(color: Colors.black12, borderRadius: BorderRadius.circular(8)))),
                const SizedBox(height: 16),
                Text(_selected.group, style: const TextStyle(fontSize: 14, color: _muted)),
                const Text('Customise as per your taste', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: _primary)),
                const Divider(height: 28),
                const Text('Quantity', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                ConstrainedBox(constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheetContext).height * .42),
                  child: ListView.builder(shrinkWrap: true, itemCount: options.length,
                    itemBuilder: (_, i) => RadioListTile<int>(
                      value: i, groupValue: selected, activeColor: _green,
                      onChanged: options[i].available ? (v) { if (v != null) update(() => selected = v); } : null,
                      title: Text(_portionLabel(options[i])),
                      subtitle: options[i].available ? null : const Text('Sold out'),
                      secondary: Text('\u20B9${options[i].price.toStringAsFixed(0)}'),
                      controlAffinity: ListTileControlAffinity.trailing,
                    ))),
                const SizedBox(height: 16),
                Row(children: [
                  Expanded(child: Text('\u20B9${options[selected].price.toStringAsFixed(0)}', style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w900))),
                  Expanded(flex: 2, child: ElevatedButton(
                    style: ElevatedButton.styleFrom(backgroundColor: _green, foregroundColor: Colors.white),
                    onPressed: () => Navigator.pop(sheetContext, options[selected]),
                    child: const Text('Add Item to Cart'))),
                ]),
              ]),
            ),
          ),
        ),
      );
    } finally { _pickerOpen = false; }
    if (!mounted || choice == null) return;
    setState(() => _selectedId = choice!.uniqueKey);
    await _addItem(chosen: choice);
  }

  // ====================================================
  // VALIDATED ADD TO CART
  // ====================================================

  Future<void> _addItem({SearchDish? chosen}) async {
    if (_busy) return;

    if (!requireLoginGlobal(
      'Please login to add food to your cart.',
    )) {
      return;
    }

    final uid =
        FirebaseAuth.instance.currentUser?.uid;

    if (uid == null) return;

    final dish = chosen ?? _selected;

    final cart = context.read<CartProvider>();

    if (!dish.available) {
      _message(
        'This item is currently unavailable.',
      );

      return;
    }

    final existingQuantity =
        cart.getQuantity(dish.doc.id);

    if (dish.hasOffer &&
        existingQuantity >= 1) {
      _message(
        'Special Offer Limit! Only 1 quantity '
        'of this Big Deal or Combo Deal item '
        'is allowed per order.',
      );

      return;
    }

    if (existingQuantity >= dish.stock) {
      _message(
        'Only ${dish.stock.toInt()} left '
        'in stock.',
      );

      return;
    }

    setState(() => _busy = true);

    try {
      // Validate current stock, price and offer
      // restrictions before increasing quantity.

      final latest =
          await dish.doc.reference
              .get(
                const GetOptions(
                  source: Source.server,
                ),
              )
              .timeout(
                const Duration(seconds: 10),
              );

      if (!mounted ||
          FirebaseAuth.instance.currentUser
                  ?.uid !=
              uid) {
        return;
      }

      if (!latest.exists) {
        _message(
          'This item is no longer available.',
        );

        return;
      }

      final data = searchData(latest);

      if (!searchAvailable(data)) {
        _message(
          'This item is currently sold out.',
        );

        return;
      }

      final restaurantDoc =
          await dish.restaurant.doc.reference
              .get(
                const GetOptions(
                  source: Source.server,
                ),
              )
              .timeout(
                const Duration(seconds: 10),
              );

      if (!mounted ||
          FirebaseAuth.instance.currentUser
                  ?.uid !=
              uid) {
        return;
      }

      final restaurantData =
          searchData(restaurantDoc);

      final restaurantOpen =
          restaurantDoc.exists &&
              searchText(
                    restaurantData['status'] ??
                        'open',
                  ).toLowerCase() ==
                  'open';

      if (!restaurantOpen) {
        _message(
          'This restaurant is currently closed.',
        );

        return;
      }

      final quantity =
          cart.getQuantity(dish.doc.id);

      final stock =
          searchNumber(data['stock']) ?? 0;

      final price =
          searchNumber(data['price']);

      if (price == null ||
          !price.isFinite ||
          price < 0) {
        _message(
          'Unable to verify the item price.',
        );

        return;
      }

      if (searchOffer(data) &&
          quantity >= 1) {
        _message(
          'Only 1 quantity is allowed for '
          'Big Deal and Combo Deal items.',
        );

        return;
      }

      if (quantity >= stock) {
        _message(
          'Only ${stock.toInt()} left '
          'in stock.',
        );

        return;
      }

      // Existing cart keys are preserved.
      // Checkout expects the actual menu document ID.

      final existing =
          cart.items[dish.doc.id];

      if (existing != null &&
          (existing.restaurantId !=
                  dish.restaurant.doc.id ||
              existing.isInstaHub)) {
        _message(
          'Unable to add this item because '
          'another cart item uses the same ID.',
        );

        return;
      }

      final latestName =
          searchText(data['name']);

      final name = latestName.isEmpty
          ? dish.displayName
          : latestName;

      final image = _imageUrl(data);

      if (existing != null &&
          (existing.price - price).abs() >
              0.001) {
        final updated =
            await cart.updateItemPrice(
          id: dish.doc.id,
          price: price,
        );

        if (!mounted ||
            FirebaseAuth.instance.currentUser
                    ?.uid !=
                uid) {
          return;
        }

        if (!updated) {
          _message(
            'Unable to update the item price.',
          );

          return;
        }
      }

      await cart.addItem(
        id: dish.doc.id,

        name: name,

        price: price,

        restaurantId:
            dish.restaurant.doc.id,

        image: image.isEmpty
            ? null
            : image,

        qty: 1,

        isInstaHub: false,
      );

      if (!mounted) return;

      widget.onItemAdded();
    } catch (error) {
      debugPrint(
        'Search add to cart error: $error',
      );

      _message(
        'Unable to verify or add this item. '
        'Please try again.',
      );
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  // ====================================================
  // REDUCE QUANTITY
  // ====================================================

  Future<void> _reduceItem() async {
    if (_busy) return;

    final dish = _selected;

    final cart =
        context.read<CartProvider>();

    final existing =
        cart.items[dish.doc.id];

    if (existing == null ||
        existing.restaurantId !=
            dish.restaurant.doc.id ||
        existing.isInstaHub) {
      return;
    }

    setState(() => _busy = true);

    try {
      await cart.reduceQuantity(
        dish.doc.id,
      );
    } catch (error) {
      _message(
        'Unable to update the cart.',
      );
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  // ====================================================
  // FOOD CARD BUILD
  // ====================================================

  @override
  Widget build(BuildContext context) {
    final dish = _selected;

    final restaurant = dish.restaurant;

    final image = _imageUrl(dish.data);

    final description =
        searchText(dish.data['description']);

    final isVeg =
        dish.data['isVeg'] == true;

    final isNonVeg =
        dish.data['isVeg'] == false;

    final hasVariants =
        widget.items.length > 1;

    return Container(
      margin:
          const EdgeInsets.only(bottom: 12),

      padding: const EdgeInsets.all(13),

      decoration: BoxDecoration(
        color: Colors.white,

        borderRadius:
            BorderRadius.circular(17),

        border: Border.all(
          color: _border,
        ),
      ),

      child: Column(
        crossAxisAlignment:
            CrossAxisAlignment.start,

        children: [
          InkWell(
            onTap: widget.onRestaurantTap,

            child: Row(
              children: [
                const Icon(
                  Icons.storefront_outlined,
                  size: 15,
                  color: _muted,
                ),

                const SizedBox(width: 6),

                Expanded(
                  child: Text(
                    restaurant.name,

                    maxLines: 1,

                    overflow:
                        TextOverflow.ellipsis,

                    style: const TextStyle(
                      fontSize: 12,
                      color: _muted,
                      fontWeight:
                          FontWeight.w600,
                    ),
                  ),
                ),

                const Icon(
                  Icons.chevron_right_rounded,
                  size: 19,
                  color: _muted,
                ),
              ],
            ),
          ),

          const SizedBox(height: 11),

          Row(
            crossAxisAlignment:
                CrossAxisAlignment.start,

            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment:
                      CrossAxisAlignment.start,

                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 5,

                      crossAxisAlignment:
                          WrapCrossAlignment
                              .center,

                      children: [
                        if (isVeg || isNonVeg)
                          _DietIndicator(
                            isVeg: isVeg,
                          ),

                        if (dish.bigDeal)
                          _offerLabel(
                            'BIG DEAL',
                          ),

                        if (dish.comboDeal)
                          _offerLabel(
                            'COMBO DEAL',
                          ),
                      ],
                    ),

                    const SizedBox(height: 6),

                    _HighlightedText(
                      text: dish.displayName,

                      words:
                          widget.highlightWords,

                      maxLines: 2,

                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight:
                            FontWeight.w800,
                        color: _primary,
                        height: 1.25,
                      ),
                    ),

                    const SizedBox(height: 8),

                    Text(
                      '\u20B9'
                      '${dish.price.toStringAsFixed(
                        dish.price ==
                                dish.price
                                    .roundToDouble()
                            ? 0
                            : 2,
                      )}',

                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight:
                            FontWeight.w800,
                        color: _primary,
                      ),
                    ),

                    const SizedBox(height: 7),

                    Wrap(
                      spacing: 9,
                      runSpacing: 6,

                      children: [
                        if (restaurant.rating !=
                            null)
                          _smallInfo(
                            Icons.star_rounded,

                            restaurant.rating!
                                .toStringAsFixed(
                              1,
                            ),

                            color: _green,
                          ),

                        if (restaurant.minutes !=
                            null)
                          _smallInfo(
                            Icons.schedule_rounded,

                            '~${restaurant.minutes} min',
                          ),

                        if (restaurant.distance !=
                            null)
                          _smallInfo(
                            Icons.location_on_outlined,

                            '${restaurant.distance!.toStringAsFixed(1)} km',
                          ),
                      ],
                    ),

                    if (description.isNotEmpty)
                      Padding(
                        padding:
                            const EdgeInsets.only(
                          top: 8,
                        ),

                        child: Text(
                          description,

                          maxLines: 2,

                          overflow:
                              TextOverflow.ellipsis,

                          style: const TextStyle(
                            fontSize: 11,
                            color: _muted,
                            height: 1.4,
                          ),
                        ),
                      ),

                    if (!restaurant.open)
                      const Padding(
                        padding:
                            EdgeInsets.only(
                          top: 8,
                        ),

                        child: Text(
                          'Restaurant closed',

                          style: TextStyle(
                            color: Colors.red,
                            fontSize: 11,
                            fontWeight:
                                FontWeight.w700,
                          ),
                        ),
                      ),
                  ],
                ),
              ),

              const SizedBox(width: 12),

              SizedBox(
                width: 112,

                child: Column(
                  children: [
                    Stack(
                      children: [
                        _SearchImage(
                          url: image,
                          width: 112,
                          height: 105,
                          radius: 12,
                        ),

                        if (!dish.available)
                          Positioned.fill(
                            child: Container(
                              alignment:
                                  Alignment.center,

                              decoration:
                                  BoxDecoration(
                                color: Colors.black
                                    .withOpacity(
                                  0.48,
                                ),

                                borderRadius:
                                    BorderRadius
                                        .circular(
                                  12,
                                ),
                              ),

                              child: Text(
                                restaurant.open
                                    ? 'SOLD OUT'
                                    : 'CLOSED',

                                style:
                                    const TextStyle(
                                  color: Colors.white,
                                  fontSize: 11,
                                  fontWeight:
                                      FontWeight.w800,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),

                    const SizedBox(height: 7),

                    _buildCartControls(dish),

                    if (hasVariants)
                      const Padding(
                        padding:
                            EdgeInsets.only(
                          top: 4,
                        ),

                        child: Text(
                          'Customisable',

                          style: TextStyle(
                            fontSize: 9,
                            color: _muted,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),


        ],
      ),
    );
  }

  // ====================================================
  // OFFER LABEL
  // ====================================================

  Widget _offerLabel(String text) {
    return Container(
      padding:
          const EdgeInsets.symmetric(
        horizontal: 7,
        vertical: 4,
      ),

      decoration: BoxDecoration(
        color: const Color(0xFFFFEFE1),

        borderRadius:
            BorderRadius.circular(5),
      ),

      child: Text(
        text,

        style: const TextStyle(
          fontSize: 9,
          fontWeight: FontWeight.w800,
          color: Colors.deepOrange,
        ),
      ),
    );
  }

  Widget _smallInfo(
    IconData icon,
    String text, {
    Color color = _muted,
  }) {
    return Row(
      mainAxisSize: MainAxisSize.min,

      children: [
        Icon(
          icon,
          size: 14,
          color: color,
        ),

        const SizedBox(width: 3),

        Text(
          text,

          style: TextStyle(
            fontSize: 10,
            color: color,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }

  // ====================================================
  // OPTIMIZED CART CONTROLS
  // ====================================================

  Widget _buildCartControls(
    SearchDish dish,
  ) {
    return Selector<CartProvider, int>(
      selector: (_, cart) {
        final item =
            cart.items[dish.doc.id];

        if (item == null ||
            item.restaurantId !=
                dish.restaurant.doc.id ||
            item.isInstaHub) {
          return 0;
        }

        return item.quantity;
      },

      builder: (context, quantity, _) {
        if (_busy) {
          return Container(
            height: 37,

            alignment: Alignment.center,

            decoration: BoxDecoration(
              color: const Color(
                0xFFF1F8F3,
              ),

              borderRadius:
                  BorderRadius.circular(9),

              border: Border.all(
                color: _green,
              ),
            ),

            child: const SizedBox(
              width: 17,
              height: 17,

              child:
                  CircularProgressIndicator(
                strokeWidth: 2,
                color: _green,
              ),
            ),
          );
        }

        if (quantity > 0) {
          return Container(
            height: 37,

            decoration: BoxDecoration(
              color: const Color(
                0xFFF1F8F3,
              ),

              borderRadius:
                  BorderRadius.circular(9),

              border: Border.all(
                color: _green,
              ),
            ),

            child: Row(
              children: [
                Expanded(
                  child: InkWell(
                    onTap: _reduceItem,

                    child: const Center(
                      child: Icon(
                        Icons.remove_rounded,
                        color: _green,
                        size: 19,
                      ),
                    ),
                  ),
                ),

                Text(
                  '$quantity',

                  style: const TextStyle(
                    color: _green,
                    fontSize: 14,
                    fontWeight:
                        FontWeight.w800,
                  ),
                ),

                Expanded(
                  child: InkWell(
                    onTap: _pickOrAdd,

                    child: const Center(
                      child: Icon(
                        Icons.add_rounded,
                        color: _green,
                        size: 19,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        }

        return SizedBox(
          width: double.infinity,
          height: 37,

          child: OutlinedButton(
            onPressed: dish.available
                ? _pickOrAdd
                : null,

            style: OutlinedButton.styleFrom(
              foregroundColor: _green,

              backgroundColor:
                  const Color(0xFFF1F8F3),

              disabledBackgroundColor:
                  const Color(0xFFF2F2F2),

              side: BorderSide(
                color: dish.available
                    ? _green
                    : Colors.grey.shade300,
              ),

              padding: EdgeInsets.zero,

              shape: RoundedRectangleBorder(
                borderRadius:
                    BorderRadius.circular(9),
              ),
            ),

            child: Text(
              dish.available
                  ? 'ADD +'
                  : 'Unavailable',

              style: TextStyle(
                fontSize: dish.available
                    ? 13
                    : 10,

                fontWeight:
                    FontWeight.w800,
              ),
            ),
          ),
        );
      },
    );
  }
}

// ======================================================
// RESTAURANT RESULT CARD
// ======================================================

class _SearchRestaurantCard
    extends StatelessWidget {
  final SearchRestaurant restaurant;

  final List<String> highlightWords;

  final VoidCallback onTap;

  const _SearchRestaurantCard({
    super.key,
    required this.restaurant,
    required this.highlightWords,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final data = searchData(restaurant.doc);

    final image = searchText(
      data['imageUrl'] ??
          data['imageURL'] ??
          data['image'],
    );

    final cuisine =
        searchText(data['cuisine']);

    return Container(
      margin:
          const EdgeInsets.only(bottom: 10),

      child: Material(
        color: Colors.white,

        borderRadius:
            BorderRadius.circular(15),

        child: InkWell(
          onTap: onTap,

          borderRadius:
              BorderRadius.circular(15),

          child: Container(
            padding: const EdgeInsets.all(11),

            decoration: BoxDecoration(
              borderRadius:
                  BorderRadius.circular(15),

              border: Border.all(
                color: _border,
              ),
            ),

            child: Row(
              children: [
                _SearchImage(
                  url: image,
                  width: 80,
                  height: 80,
                  radius: 11,
                ),

                const SizedBox(width: 12),

                Expanded(
                  child: Column(
                    crossAxisAlignment:
                        CrossAxisAlignment.start,

                    children: [
                      _HighlightedText(
                        text: restaurant.name,

                        words: highlightWords,

                        maxLines: 2,

                        style:
                            const TextStyle(
                          fontSize: 15,
                          fontWeight:
                              FontWeight.w800,
                          color: _primary,
                        ),
                      ),

                      if (cuisine.isNotEmpty)
                        Padding(
                          padding:
                              const EdgeInsets.only(
                            top: 4,
                          ),

                          child: Text(
                            cuisine,

                            maxLines: 1,

                            overflow:
                                TextOverflow
                                    .ellipsis,

                            style:
                                const TextStyle(
                              fontSize: 11,
                              color: _muted,
                            ),
                          ),
                        ),

                      const SizedBox(height: 7),

                      Wrap(
                        spacing: 9,
                        runSpacing: 5,

                        children: [
                          if (restaurant.rating !=
                              null)
                            Text(
                              '\u2605 '
                              '${restaurant.rating!.toStringAsFixed(1)}',

                              style:
                                  const TextStyle(
                                fontSize: 12,
                                fontWeight:
                                    FontWeight.w700,
                                color: _green,
                              ),
                            ),

                          if (restaurant.distance !=
                              null)
                            Text(
                              '${restaurant.distance!.toStringAsFixed(1)} km',

                              style:
                                  const TextStyle(
                                fontSize: 11,
                                color: _muted,
                              ),
                            ),

                          if (restaurant.minutes !=
                              null)
                            Text(
                              '~${restaurant.minutes} min',

                              style:
                                  const TextStyle(
                                fontSize: 11,
                                color: _muted,
                              ),
                            ),
                        ],
                      ),

                      const SizedBox(height: 5),

                      Text(
                        restaurant.open
                            ? 'Accepting orders'
                            : 'Currently closed',

                        style: TextStyle(
                          fontSize: 10,

                          color: restaurant.open
                              ? _green
                              : Colors.red,

                          fontWeight:
                              FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),

                const Icon(
                  Icons.chevron_right_rounded,
                  color: _muted,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ======================================================
// OPTIMIZED NETWORK IMAGE
// ======================================================

class _SearchImage extends StatelessWidget {
  final String url;
  final double width;
  final double height;
  final double radius;

  const _SearchImage({
    required this.url,
    required this.width,
    required this.height,
    required this.radius,
  });

  Widget _placeholder() {
    return Container(
      width: width,
      height: height,

      color: const Color(0xFFF1EDF0),

      alignment: Alignment.center,

      child: const Icon(
        Icons.restaurant_rounded,
        color: Color(0xFFC0A9B2),
        size: 30,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final uri = Uri.tryParse(url);

    final valid = uri != null &&
        (uri.scheme == 'http' ||
            uri.scheme == 'https') &&
        uri.host.isNotEmpty;

    final pixelRatio =
        MediaQuery.devicePixelRatioOf(
      context,
    );

    final cacheWidth =
        (width * pixelRatio)
            .round()
            .clamp(80, 480)
            .toInt();

    return ClipRRect(
      borderRadius:
          BorderRadius.circular(radius),

      child: valid
          ? CachedNetworkImage(
              imageUrl: url,

              width: width,
              height: height,

              fit: BoxFit.cover,

              memCacheWidth: cacheWidth,

              maxWidthDiskCache: 600,

              fadeInDuration:
                  const Duration(
                milliseconds: 150,
              ),

              fadeOutDuration:
                  Duration.zero,

              placeholder: (_, __) =>
                  _placeholder(),

              errorWidget: (_, __, ___) =>
                  _placeholder(),
            )
          : _placeholder(),
    );
  }
}

// ======================================================
// VEG / NON-VEG INDICATOR
// ======================================================

class _DietIndicator
    extends StatelessWidget {
  final bool isVeg;

  const _DietIndicator({
    required this.isVeg,
  });

  @override
  Widget build(BuildContext context) {
    final color = isVeg
        ? _green
        : const Color(0xFFC62828);

    return Container(
      width: 14,
      height: 14,

      alignment: Alignment.center,

      decoration: BoxDecoration(
        border: Border.all(
          color: color,
          width: 1.3,
        ),

        borderRadius:
            BorderRadius.circular(3),
      ),

      child: Container(
        width: 7,
        height: 7,

        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
        ),
      ),
    );
  }
}

// ======================================================
// SEARCH WORD HIGHLIGHTING
// ======================================================

class _HighlightedText
    extends StatelessWidget {
  final String text;

  final List<String> words;

  final TextStyle style;

  final int? maxLines;

  const _HighlightedText({
    required this.text,
    required this.words,
    required this.style,
    this.maxLines,
  });

  @override
  Widget build(BuildContext context) {
    final validWords = words
        .where(
          (word) => word.trim().isNotEmpty,
        )
        .toSet()
        .toList();

    if (validWords.isEmpty) {
      return Text(
        text,
        style: style,
        maxLines: maxLines,

        overflow: maxLines != null
            ? TextOverflow.ellipsis
            : TextOverflow.clip,
      );
    }

    validWords.sort(
      (first, second) =>
          second.length.compareTo(
        first.length,
      ),
    );

    final pattern = RegExp(
      validWords
          .map(RegExp.escape)
          .join('|'),

      caseSensitive: false,
    );

    final spans = <TextSpan>[];

    var previousEnd = 0;

    for (final match
        in pattern.allMatches(text)) {
      if (match.start > previousEnd) {
        spans.add(
          TextSpan(
            text: text.substring(
              previousEnd,
              match.start,
            ),
          ),
        );
      }

      spans.add(
        TextSpan(
          text: match.group(0),

          style: const TextStyle(
            fontWeight: FontWeight.w800,
            color: _primaryLight,
            backgroundColor:
                Color(0xFFF6E6EC),
          ),
        ),
      );

      previousEnd = match.end;
    }

    if (previousEnd < text.length) {
      spans.add(
        TextSpan(
          text: text.substring(previousEnd),
        ),
      );
    }

    return Text.rich(
      TextSpan(
        style: style,
        children: spans,
      ),

      maxLines: maxLines,

      overflow: maxLines != null
          ? TextOverflow.ellipsis
          : TextOverflow.clip,
    );
  }
}

// ======================================================
// SEARCH CART BOTTOM BAR
// ======================================================

class _SearchCartBar
    extends StatelessWidget {
  final VoidCallback onPressed;

  const _SearchCartBar({
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return Consumer<CartProvider>(
      builder: (context, cart, _) {
        if (cart.isEmpty) {
          return const SizedBox.shrink();
        }

        return SafeArea(
          top: false,

          child: Container(
            margin:
                const EdgeInsets.fromLTRB(
              12,
              6,
              12,
              8,
            ),

            padding:
                const EdgeInsets.symmetric(
              horizontal: 15,
              vertical: 11,
            ),

            decoration: BoxDecoration(
              color: _green,

              borderRadius:
                  BorderRadius.circular(14),

              boxShadow: [
                BoxShadow(
                  color: Colors.black
                      .withOpacity(0.08),

                  blurRadius: 8,

                  offset: const Offset(0, 3),
                ),
              ],
            ),

            child: Row(
              children: [
                const Icon(
                  Icons.shopping_bag_outlined,
                  color: Colors.white,
                  size: 25,
                ),

                const SizedBox(width: 10),

                Expanded(
                  child: Column(
                    crossAxisAlignment:
                        CrossAxisAlignment.start,

                    mainAxisSize:
                        MainAxisSize.min,

                    children: [
                      Text(
                        '${cart.totalItems} '
                        '${cart.totalItems == 1 ? 'item' : 'items'}',

                        style:
                            const TextStyle(
                          fontSize: 12,
                          color: Colors.white70,
                          fontWeight:
                              FontWeight.w500,
                        ),
                      ),

                      const SizedBox(height: 3),

                      Text(
                        '\u20B9'
                        '${cart.totalAmount.toStringAsFixed(2)}',

                        style:
                            const TextStyle(
                          fontSize: 17,
                          color: Colors.white,
                          fontWeight:
                              FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),

                InkWell(
                  onTap: onPressed,

                  borderRadius:
                      BorderRadius.circular(9),

                  child: const Padding(
                    padding:
                        EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 10,
                    ),

                    child: Row(
                      children: [
                        Text(
                          'View Cart',

                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                            fontWeight:
                                FontWeight.w800,
                          ),
                        ),

                        SizedBox(width: 6),

                        Icon(
                          Icons.arrow_forward_rounded,
                          color: Colors.white,
                          size: 19,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
