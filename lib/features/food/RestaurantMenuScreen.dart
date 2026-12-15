import 'dart:async';

import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:provider/provider.dart';
import 'package:geolocator/geolocator.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:shimmer/shimmer.dart';

import 'package:fastevergo_v1/utils/auth_guards.dart';

import 'cart/cart_provider.dart';
import 'cart/cart_bar.dart';
import 'active_order_bottom_bar.dart';

// ======================================================
// FASTEVER PREMIUM RESTAURANT MENU
// ======================================================

const Color _navy = Color(0xFF1A1E43);
const Color _navyLight = Color(0xFF343B70);
const Color _pageBg = Color(0xFFF8F9FC);
const Color _softGrey = Color(0xFFF1F3F7);
const Color _green = Color(0xFF218447);
const Color _muted = Color(0xFF81879A);

double parseDouble(
  dynamic value, {
  double defaultValue = 0.0,
}) {
  if (value is num) return value.toDouble();
  if (value is String) {
    return double.tryParse(value.trim()) ?? defaultValue;
  }
  return defaultValue;
}

num parseNum(
  dynamic value, {
  num defaultValue = 0,
}) {
  if (value is num) return value;
  if (value is String) {
    return num.tryParse(value.trim()) ?? defaultValue;
  }
  return defaultValue;
}

int parseInt(
  dynamic value, {
  int defaultValue = 0,
}) {
  if (value is num) return value.toInt();
  if (value is String) {
    return int.tryParse(value.trim()) ?? defaultValue;
  }
  return defaultValue;
}

// ======================================================
// AUTOMATIC DISH GROUPING + PORTION SIZE ORDER
// Optional Firestore: groupName, groupOrder, sizeOrder
// ======================================================

String _cleanDishName(String name) {
  return name.toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
      .trim()
      .replaceAll(RegExp(r'\s+'), ' ');
}

// Only remove a size when it is a standalone token.
// Avoid matching "half" inside another word.
final RegExp _portionPattern = RegExp(
  r'\b(?:quarter|qtr|qrt|1\s*[/\\]\s*4|half|1\s*[/\\]\s*2|three\s*quarter|three\s*quarters|3\s*[/\\]\s*4|full|whole)\b',
  caseSensitive: false,
);

String _dishGroup(Map<String, dynamic> item) {
  final explicit = (item['groupName'] ?? '').toString().trim();
  if (explicit.isNotEmpty) return _cleanDishName(explicit);
  final raw = (item['name'] ?? '').toString().toLowerCase();
  final withoutPortion = raw.replaceAll(_portionPattern, ' ');
  final cleaned = _cleanDishName(withoutPortion);
  return cleaned.isEmpty ? _cleanDishName(raw) : cleaned;
}

int _dishSizeOrder(Map<String, dynamic> item) {
  final explicit = item['sizeOrder'];
  if (explicit != null && explicit.toString().trim().isNotEmpty) {
    final parsed = int.tryParse(explicit.toString());
    if (parsed != null) return parsed;
  }
  final name = (item['name'] ?? '').toString().toLowerCase();
  if (RegExp(r'\b(?:quarter|qtr|qrt|1\s*[/\\]\s*4)\b').hasMatch(name)) return 1;
  if (RegExp(r'\b(?:half|1\s*[/\\]\s*2)\b').hasMatch(name)) return 2;
  if (RegExp(r'\b(?:three\s*quarters?|3\s*[/\\]\s*4)\b').hasMatch(name)) return 3;
  if (RegExp(r'\b(?:full|whole)\b').hasMatch(name)) return 4;
  return 5;
}

int? _dishGroupOrder(Map<String, dynamic> item) {
  final value = item['groupOrder'];
  if (value == null || value.toString().trim().isEmpty) return null;
  return int.tryParse(value.toString());
}


// A display entry is either a single menu document or a family of portions.
class _MenuDisplayEntry {
  final String title;
  final List<QueryDocumentSnapshot<Map<String, dynamic>>> variants;
  const _MenuDisplayEntry(this.title, this.variants);
  bool get hasOptions => variants.length > 1;
}

String _portionLabel(Map<String, dynamic> item) {
  final explicit = (item['sizeLabel'] ?? '').toString().trim();
  if (explicit.isNotEmpty) return explicit;
  final name = (item['name'] ?? '').toString();
  if (RegExp(r'\b(?:three\s*quarters?|3\s*[/\\]\s*4)\b', caseSensitive: false).hasMatch(name)) return 'Three Quarter';
  if (RegExp(r'\b(?:quarter|qtr|qrt|1\s*[/\\]\s*4)\b', caseSensitive: false).hasMatch(name)) return 'Quarter';
  if (RegExp(r'\b(?:half|1\s*[/\\]\s*2)\b', caseSensitive: false).hasMatch(name)) return 'Half';
  if (RegExp(r'\b(?:full|whole)\b', caseSensitive: false).hasMatch(name)) return 'Full';
  return name;
}

bool _variantAvailable(Map<String, dynamic> item) =>
    item['available'] != false && parseInt(item['stock']) > 0;

bool _hasPortion(Map<String, dynamic> item) =>
    item['sizeOrder'] != null ||
    (item['sizeLabel'] ?? '').toString().trim().isNotEmpty ||
    RegExp(r'(?:\(|\s)(?:quarter|qtr|qrt|half|full|whole|1/4|1/2|3/4)\)?\s*$', caseSensitive: false)
        .hasMatch((item['name'] ?? '').toString().trim());

String _groupDisplayTitle(Map<String, dynamic> item) {
  final explicit = (item['groupName'] ?? '').toString().trim();
  if (explicit.isNotEmpty) return explicit;
  final name = (item['name'] ?? '').toString().trim();
  return name.replaceAll(_portionPattern, ' ')
      .replaceAll(RegExp(r'[()\[\]\-_]+'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ').trim();
}

class RestaurantMenuScreen extends StatefulWidget {
  final String restaurantId;
  final String? restaurantName;
  final Position? userPosition;

  const RestaurantMenuScreen({
    super.key,
    required this.restaurantId,
    this.restaurantName,
    this.userPosition,
  });

  @override
  State<RestaurantMenuScreen> createState() =>
      _RestaurantMenuScreenState();
}

class _RestaurantMenuScreenState
    extends State<RestaurantMenuScreen> {
  late Stream<DocumentSnapshot<Map<String, dynamic>>>
      _restaurantStream;

  final List<QueryDocumentSnapshot<Map<String, dynamic>>>
      _allMenuItems = [];

  List<QueryDocumentSnapshot<Map<String, dynamic>>>
      _processedMenuItems = [];

  List<String> _categories = ['all'];

  bool _isLoadingMenu = true;
  bool _isLoadingMore = false;
  bool _isLoadingCategories = true;
  bool _showScrollTop = false;

  String? _menuError;
  String? _categoryError;


  static const int _documentLimit = 40;
  int _visibleEntryCount = _documentLimit;

  String _selectedCategory = 'all';
  String _selectedDietFilter = 'all';
  String _selectedSort = 'default';

  final TextEditingController _menuSearchController = TextEditingController();
  Timer? _menuSearchDebounce;
  String _menuSearchQuery = '';

  void _onMenuSearchChanged(String value) {
    _menuSearchDebounce?.cancel();
    _menuSearchDebounce = Timer(const Duration(milliseconds: 180), () {
      if (!mounted) return;
      setState(() {
        _menuSearchQuery = value.trim().toLowerCase();
        _visibleEntryCount = _documentLimit;
      });
    });
  }

  int _requestGeneration = 0;

  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();

    _scrollController.addListener(_handleScroll);

    _initializeRestaurant();
  }

  void _handleScroll() {
    if (!_scrollController.hasClients) return;

    final shouldShow = _scrollController.offset > 500;

    if (shouldShow != _showScrollTop && mounted) {
      setState(() {
        _showScrollTop = shouldShow;
      });
    }
  }

  void _initializeRestaurant() {
    _restaurantStream = FirebaseFirestore.instance
        .collection('restaurants')
        .doc(widget.restaurantId)
        .snapshots();

    _loadInitialMenuData();
  }

  @override
  void didUpdateWidget(covariant RestaurantMenuScreen oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.restaurantId != widget.restaurantId) {
      _requestGeneration++;
      _menuSearchDebounce?.cancel();
      _menuSearchController.clear();
      _menuSearchQuery = '';

      _selectedCategory = 'all';
      _selectedDietFilter = 'all';
      _selectedSort = 'default';
      _categories = ['all'];

      _initializeRestaurant();
    }
  }

  @override
  void dispose() {
    _requestGeneration++;
    _menuSearchDebounce?.cancel();
    _menuSearchController.dispose();
    _scrollController.removeListener(_handleScroll);
    _scrollController.dispose();
    super.dispose();
  }

  // ======================================================
  // DYNAMIC CATEGORY EXTRACTION
  // ======================================================

  List<String> _extractCategories(Map<String, dynamic> data) {
    final Map<String, String> categories = {};

    void addValue(dynamic value) {
      if (value == null) return;

      if (value is Iterable) {
        for (final entry in value) {
          addValue(entry);
        }
        return;
      }

      if (value is! String) return;

      final category = value.trim();

      if (category.isEmpty ||
          category.toLowerCase() == 'all') {
        return;
      }

      categories.putIfAbsent(
        category.toLowerCase(),
        () => category,
      );
    }

    addValue(data['tags']);
    addValue(data['category']);

    return categories.values.toList();
  }

  // Load each restaurant's menu once. The complete set is needed so
  // Quarter, Half and Full never split across different document pages.
  // Only the first 40 GROUPS are rendered; Load More reveals the next 40.
  Future<void> _loadRestaurantCategories() async {
    final generation = _requestGeneration;
    final restaurantId = widget.restaurantId;
    if (!mounted) return;
    setState(() {
      _isLoadingCategories = true;
      _isLoadingMenu = true;
      _categoryError = null;
      _menuError = null;
      _categories = ['all'];
    });
    try {
      final snapshot = await FirebaseFirestore.instance
          .collection('restaurants').doc(restaurantId)
          .collection('menu').get();
      if (!mounted || generation != _requestGeneration) return;
      final uniqueCategories = <String, String>{};
      for (final doc in snapshot.docs) {
        for (final category in _extractCategories(doc.data())) {
          uniqueCategories.putIfAbsent(category.toLowerCase(), () => category);
        }
      }
      final sorted = uniqueCategories.values.toList()
        ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
      setState(() {
        _allMenuItems..clear()..addAll(snapshot.docs);
        _categories = ['all', ...sorted];
        _isLoadingCategories = false;
        _isLoadingMenu = false;
        _isLoadingMore = false;
        _visibleEntryCount = _documentLimit;
        if (!_categories.any((c) => c.toLowerCase() == _selectedCategory.toLowerCase())) {
          _selectedCategory = 'all';
        }
      });
      _applyFiltersAndSort();
    } catch (error) {
      debugPrint('FASTever menu load error: $error');
      if (!mounted || generation != _requestGeneration) return;
      setState(() {
        _isLoadingCategories = false;
        _isLoadingMenu = false;
        _isLoadingMore = false;
        _menuError = 'Unable to load dishes. Please try again.';
        _categoryError = 'Categories unavailable';
      });
    }
  }

  // ======================================================
  // FILTER AND SORT
  // ======================================================

  void _applyFiltersAndSort() {
    final tempItems =
        List<QueryDocumentSnapshot<Map<String, dynamic>>>.from(
      _allMenuItems,
    );

    if (_selectedCategory != 'all') {
      tempItems.removeWhere((doc) {
        final categories = _extractCategories(doc.data());

        return !categories.any(
          (category) =>
              category.toLowerCase() ==
              _selectedCategory.toLowerCase(),
        );
      });
    }

    if (_selectedDietFilter == 'veg') {
      tempItems.removeWhere(
        (doc) => doc.data()['isVeg'] != true,
      );
    } else if (_selectedDietFilter == 'non-veg') {
      tempItems.removeWhere(
        (doc) => doc.data()['isVeg'] != false,
      );
    }

    // Group first, then sort sizes within each group.
    // A stable group key ensures different dishes never interleave.
    final groupMembers = <String, List<QueryDocumentSnapshot<Map<String, dynamic>>>>{};
    for (final doc in tempItems) {
      groupMembers.putIfAbsent(_dishGroup(doc.data()), () => []).add(doc);
    }

    final groupKeys = groupMembers.keys.toList();
    int compareMenuItems(
      QueryDocumentSnapshot<Map<String, dynamic>> a,
      QueryDocumentSnapshot<Map<String, dynamic>> b,
    ) {
      final ad = a.data();
      final bd = b.data();
      int comparison = 0;
      switch (_selectedSort) {
        case 'price_asc':
          comparison = parseDouble(ad['price']).compareTo(parseDouble(bd['price']));
          break;
        case 'price_desc':
          comparison = parseDouble(bd['price']).compareTo(parseDouble(ad['price']));
          break;
        case 'rating':
          comparison = parseNum(bd['rating']).compareTo(parseNum(ad['rating']));
          break;
        case 'popularity':
          comparison = parseNum(bd['popularity']).compareTo(parseNum(ad['popularity']));
          break;
      }
      if (comparison != 0) return comparison;
      comparison = _dishSizeOrder(ad).compareTo(_dishSizeOrder(bd));
      if (comparison != 0) return comparison;
      comparison = (ad['name'] ?? '').toString().toLowerCase()
          .compareTo((bd['name'] ?? '').toString().toLowerCase());
      return comparison != 0 ? comparison : a.id.compareTo(b.id);
    }

    for (final members in groupMembers.values) {
      // Preserve portion sequence by default. Selected price/rating sorts
      // apply *within* a dish group without mixing different dishes.
      members.sort(compareMenuItems);
    }

    // Groups with at least one in-stock dish appear before fully sold-out groups.
    bool groupAvailable(String key) => groupMembers[key]!.any(
      (doc) => _variantAvailable(doc.data()),
    );

    groupKeys.sort((a, b) {
      final availability = (groupAvailable(b) ? 1 : 0)
          .compareTo(groupAvailable(a) ? 1 : 0);
      if (availability != 0) return availability;

      final aOrder = groupMembers[a]!
          .map((doc) => _dishGroupOrder(doc.data()))
          .whereType<int>().toList();
      final bOrder = groupMembers[b]!
          .map((doc) => _dishGroupOrder(doc.data()))
          .whereType<int>().toList();
      final ao = aOrder.isEmpty ? null : (aOrder..sort()).first;
      final bo = bOrder.isEmpty ? null : (bOrder..sort()).first;
      if (ao != null && bo != null && ao != bo) return ao.compareTo(bo);
      if (ao != null && bo == null) return -1;
      if (ao == null && bo != null) return 1;

      if (_selectedSort != 'default') {
        final sortedA = groupMembers[a]!;
        final sortedB = groupMembers[b]!;
        final comparison = compareMenuItems(sortedA.first, sortedB.first);
        if (comparison != 0) return comparison;
      }
      return a.compareTo(b);
    });

    final result = <QueryDocumentSnapshot<Map<String, dynamic>>>[];
    for (final key in groupKeys) {
      result.addAll(groupMembers[key]!);
    }

    if (!mounted) return;
    setState(() => _processedMenuItems = result);
  }

  // ======================================================
  // GROUP-AWARE DISPLAY PAGINATION
  // ======================================================
  Future<void> _loadInitialMenuData() async {
    if (!mounted) return;
    setState(() {
      _allMenuItems.clear();
      _processedMenuItems.clear();
      _visibleEntryCount = _documentLimit;
      _menuError = null;
      _isLoadingMenu = true;
    });
    await _loadRestaurantCategories();
  }

  Future<void> _loadMoreMenuData() async {
    if (!mounted || _isLoadingMore) return;
    setState(() => _visibleEntryCount += _documentLimit);
  }

  // ======================================================
  // DISTANCE
  // ======================================================

  String _getDistance(double resLat, double resLon) {
    if (widget.userPosition == null) {
      return 'Detecting...';
    }

    if (resLat == 0 && resLon == 0) {
      return 'Unavailable';
    }

    final distanceInMeters = Geolocator.distanceBetween(
      widget.userPosition!.latitude,
      widget.userPosition!.longitude,
      resLat,
      resLon,
    );

    return '${(distanceInMeters / 1000).toStringAsFixed(1)} km';
  }

  // ======================================================
  // MAIN BUILD
  // ======================================================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _pageBg,
      bottomNavigationBar: const Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ActiveOrderBottomBar(),
          CartBar(),
        ],
      ),
      body: StreamBuilder<
          DocumentSnapshot<Map<String, dynamic>>>(
        stream: _restaurantStream,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return _buildEmptyState(
              'Unable to load restaurant details.',
            );
          }

          if (!snapshot.hasData) {
            return _buildShimmerHeader();
          }

          final data = snapshot.data!.data() ?? {};
          final status = (data['status'] ?? 'open').toString().trim().toLowerCase();
          if (!snapshot.data!.exists || (status != 'open' && status != 'closed')) {
            return SafeArea(child: Column(children: [
              Align(alignment: Alignment.centerLeft, child: BackButton(onPressed: () => Navigator.maybePop(context))),
              Expanded(child: _buildEmptyState('Restaurant unavailable.')),
            ]));
          }

          final name = (data['name'] ??
                  widget.restaurantName ??
                  'Unnamed Restaurant')
              .toString();

          final image =
              (data['imageUrl'] ?? data['imageURL'] ?? '')
                  .toString();

          final rating =
              (data['rating'] ?? '0.0').toString();

          final cuisine =
              (data['cuisine'] ?? '').toString();

          final lat = parseDouble(data['latitude']);
          final lon = parseDouble(data['longitude']);

          final isRestaurantOpen = status == 'open';

          return Stack(
            children: [
              NestedScrollView(
                controller: _scrollController,
                headerSliverBuilder: (
                  context,
                  innerBoxIsScrolled,
                ) =>
                    [
                  _buildPremiumAppBar(
                    image,
                    isRestaurantOpen,
                  ),
                  SliverToBoxAdapter(
                    child: _buildRestaurantInfo(
                      name: name,
                      rating: rating,
                      cuisine: cuisine,
                      lat: lat,
                      lon: lon,
                      isOpen: isRestaurantOpen,
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: _buildFiltersSection(),
                  ),
                ],
                body: _buildMenuBody(isRestaurantOpen),
              ),

              // SCROLL TO TOP
              Positioned(
                right: 16,
                bottom: 20,
                child: AnimatedScale(
                  duration: const Duration(milliseconds: 220),
                  scale: _showScrollTop ? 1 : 0,
                  child: AnimatedOpacity(
                    duration: const Duration(milliseconds: 220),
                    opacity: _showScrollTop ? 1 : 0,
                    child: IgnorePointer(
                      ignoring: !_showScrollTop,
                      child: FloatingActionButton.small(
                        heroTag: 'fastever_scroll_top',
                        backgroundColor: _navy,
                        foregroundColor: Colors.white,
                        elevation: 4,
                        onPressed: () {
                          if (_scrollController.hasClients) {
                            _scrollController.animateTo(
                              0,
                              duration: const Duration(
                                milliseconds: 450,
                              ),
                              curve: Curves.easeOutCubic,
                            );
                          }
                        },
                        child: const Icon(
                          Icons.keyboard_arrow_up_rounded,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  // ======================================================
  // PREMIUM RESTAURANT APP BAR
  // ======================================================

  Widget _buildPremiumAppBar(
    String image,
    bool isRestaurantOpen,
  ) {
    return SliverAppBar(
      expandedHeight: 235,
      pinned: true,
      stretch: true,
      elevation: 0,
      backgroundColor: _navy,
      foregroundColor: Colors.white,
      leading: Padding(
        padding: const EdgeInsets.all(8),
        child: Material(
          color: Colors.black.withOpacity(0.28),
          shape: const CircleBorder(),
          child: IconButton(
            padding: EdgeInsets.zero,
            icon: const Icon(
              Icons.arrow_back_ios_new_rounded,
              size: 19,
            ),
            onPressed: () => Navigator.maybePop(context),
          ),
        ),
      ),
      flexibleSpace: FlexibleSpaceBar(
        stretchModes: const [
          StretchMode.zoomBackground,
        ],
        background: Stack(
          fit: StackFit.expand,
          children: [
            if (image.startsWith('http'))
              CachedNetworkImage(
                imageUrl: image,
                fit: BoxFit.cover,
                memCacheWidth: 800,
                placeholder: (_, __) => _buildImageShimmer(),
                errorWidget: (_, __, ___) =>
                    _buildRestaurantPlaceholder(),
              )
            else
              _buildRestaurantPlaceholder(),

            if (!isRestaurantOpen)
              Container(
                color: Colors.black.withOpacity(0.45),
              ),

            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0x66000000),
                    Colors.transparent,
                    Color(0x990A102B),
                  ],
                  stops: [0, 0.42, 1],
                ),
              ),
            ),

            Positioned(
              bottom: 18,
              left: 20,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.92),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      isRestaurantOpen
                          ? Icons.circle
                          : Icons.access_time_rounded,
                      size: 9,
                      color: isRestaurantOpen
                          ? _green
                          : Colors.red,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      isRestaurantOpen
                          ? 'ACCEPTING ORDERS'
                          : 'CURRENTLY CLOSED',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.6,
                        color: isRestaurantOpen
                            ? _green
                            : Colors.red,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ======================================================
  // RESTAURANT DETAILS
  // ======================================================

  Widget _buildRestaurantInfo({
    required String name,
    required String rating,
    required String cuisine,
    required double lat,
    required double lon,
    required bool isOpen,
  }) {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            name,
            style: const TextStyle(
              fontSize: 27,
              fontWeight: FontWeight.w800,
              color: _navy,
              letterSpacing: -0.8,
              height: 1.1,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 9,
            runSpacing: 9,
            children: [
              _buildInfoPill(
                icon: Icons.star_rounded,
                text: rating,
                iconColor: _green,
                textColor: _green,
                background: const Color(0xFFE9F6ED),
              ),
              _buildInfoPill(
                icon: Icons.location_on_rounded,
                text: _getDistance(lat, lon),
                iconColor: _navy,
                textColor: _navy,
                background: _softGrey,
              ),
              if (cuisine.trim().isNotEmpty)
                _buildInfoPill(
                  icon: Icons.restaurant_menu_rounded,
                  text: cuisine,
                  iconColor: _muted,
                  textColor: _navy,
                  background: _softGrey,
                ),
            ],
          ),
          const SizedBox(height: 15),
          Row(
            children: [
              Container(
                height: 3,
                width: 28,
                decoration: BoxDecoration(
                  color: _green,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              const SizedBox(width: 9),
              const Expanded(
                child: Text(
                  'Fresh food, delivered with FASTever',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: _muted,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildInfoPill({
    required IconData icon,
    required String text,
    required Color iconColor,
    required Color textColor,
    required Color background,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 11,
        vertical: 8,
      ),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: iconColor),
          const SizedBox(width: 5),
          Text(
            text,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: textColor,
            ),
          ),
        ],
      ),
    );
  }

  // ======================================================
  // PREMIUM FILTERS AND CATEGORIES
  // ======================================================

  Widget _buildFiltersSection() {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 17),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Divider(
            height: 16,
            color: Color(0xFFF0F1F5),
          ),
          const SizedBox(height: 8),

          Row(
            children: [
              const Expanded(
                child: Text(
                  'Explore Menu',
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                    color: _navy,
                    letterSpacing: -0.4,
                  ),
                ),
              ),
              PopupMenuButton<String>(
                tooltip: 'Sort menu',
                onSelected: (value) {
                  setState(() {
                    _selectedSort = value;
                  });
                  _applyFiltersAndSort();
                },
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(15),
                ),
                itemBuilder: (context) => const [
                  PopupMenuItem(
                    value: 'default',
                    child: Text('Default Sorting'),
                  ),
                  PopupMenuItem(
                    value: 'price_asc',
                    child: Text('Price: Low to High'),
                  ),
                  PopupMenuItem(
                    value: 'price_desc',
                    child: Text('Price: High to Low'),
                  ),
                  PopupMenuItem(
                    value: 'rating',
                    child: Text('Highest Rated'),
                  ),
                  PopupMenuItem(
                    value: 'popularity',
                    child: Text('Most Popular'),
                  ),
                ],
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 13,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    color: _softGrey,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Row(
                    children: [
                      Icon(
                        Icons.tune_rounded,
                        size: 17,
                        color: _navy,
                      ),
                      SizedBox(width: 6),
                      Text(
                        'Sort',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                          color: _navy,
                        ),
                      ),
                      SizedBox(width: 3),
                      Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 17,
                        color: _navy,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 15),

          TextField(
            controller: _menuSearchController,
            onChanged: _onMenuSearchChanged,
            textInputAction: TextInputAction.search,
            style: const TextStyle(fontSize: 14, color: _navy),
            decoration: InputDecoration(
              hintText: 'Search dishes in this restaurant',
              hintStyle: const TextStyle(fontSize: 13, color: _muted),
              prefixIcon: const Icon(Icons.search_rounded, color: _navy),
              suffixIcon: ValueListenableBuilder<TextEditingValue>(
                valueListenable: _menuSearchController,
                builder: (context, value, child) => value.text.isEmpty
                    ? const SizedBox.shrink()
                    : IconButton(
                        tooltip: 'Clear search',
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () {
                          _menuSearchController.clear();
                          _menuSearchDebounce?.cancel();
                          setState(() {
                            _menuSearchQuery = '';
                            _visibleEntryCount = _documentLimit;
                          });
                        },
                      ),
              ),
              filled: true,
              fillColor: _softGrey,
              contentPadding: const EdgeInsets.symmetric(vertical: 13),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 15),

          // DIET FILTERS
          Row(
            children: [
              _buildDietChip(
                label: 'All',
                value: 'all',
              ),
              const SizedBox(width: 9),
              _buildDietChip(
                label: 'Veg',
                value: 'veg',
                dotColor: _green,
              ),
              const SizedBox(width: 9),
              _buildDietChip(
                label: 'Non-Veg',
                value: 'non-veg',
                dotColor: const Color(0xFFE34D4D),
              ),
            ],
          ),

          const SizedBox(height: 19),

          // DYNAMIC CATEGORY HEADER
          Row(
            children: [
              const Text(
                'CATEGORIES',
                style: TextStyle(
                  fontSize: 11,
                  letterSpacing: 1.3,
                  fontWeight: FontWeight.w800,
                  color: _muted,
                ),
              ),
              const Spacer(),
              if (!_isLoadingCategories)
                Text(
                  '${_categories.length - 1} types',
                  style: const TextStyle(
                    fontSize: 11,
                    color: _muted,
                    fontWeight: FontWeight.w500,
                  ),
                ),
            ],
          ),

          const SizedBox(height: 12),

          SizedBox(
            height: 41,
            child: _isLoadingCategories
                ? _buildCategoryShimmer()
                : ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: _categories.length,
                    separatorBuilder: (_, __) =>
                        const SizedBox(width: 8),
                    itemBuilder: (context, index) {
                      final category = _categories[index];

                      final selected =
                          _selectedCategory.toLowerCase() ==
                              category.toLowerCase();

                      return _buildCategoryChip(
                        category: category,
                        selected: selected,
                      );
                    },
                  ),
          ),

          if (_categoryError != null) ...[
            const SizedBox(height: 8),
            InkWell(
              onTap: _loadRestaurantCategories,
              child: const Text(
                'Categories unavailable. Tap to retry.',
                style: TextStyle(
                  color: Colors.red,
                  fontSize: 11,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDietChip({
    required String label,
    required String value,
    Color? dotColor,
  }) {
    final selected = _selectedDietFilter == value;

    return InkWell(
      borderRadius: BorderRadius.circular(11),
      onTap: () {
        setState(() {
          _selectedDietFilter = value;
        });
        _applyFiltersAndSort();
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
        padding: const EdgeInsets.symmetric(
          horizontal: 15,
          vertical: 10,
        ),
        decoration: BoxDecoration(
          color: selected ? _navy : _softGrey,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(
            color: selected ? _navy : Colors.transparent,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (dotColor != null) ...[
              Icon(
                Icons.circle,
                size: 8,
                color: dotColor,
              ),
              const SizedBox(width: 6),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: selected ? Colors.white : _navy,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCategoryChip({
    required String category,
    required bool selected,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(22),
      onTap: () {
        setState(() {
          _selectedCategory = category;
        });
        _applyFiltersAndSort();
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 10,
        ),
        decoration: BoxDecoration(
          color: selected ? _navy : Colors.white,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(
            color: selected
                ? _navy
                : const Color(0xFFE2E5ED),
          ),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: _navy.withOpacity(0.16),
                    blurRadius: 9,
                    offset: const Offset(0, 3),
                  ),
                ]
              : [],
        ),
        child: Center(
          child: Text(
            category == 'all' ? 'All Items' : category,
            style: TextStyle(
              fontSize: 12,
              fontWeight: selected
                  ? FontWeight.w800
                  : FontWeight.w600,
              color: selected ? Colors.white : _navy,
            ),
          ),
        ),
      ),
    );
  }

  // ======================================================
  // MENU BODY
  // ======================================================

  List<_MenuDisplayEntry> _buildDisplayEntries() {
    // Group only actual portion variants. Unrelated dishes remain separate.
    final grouped = <String, List<QueryDocumentSnapshot<Map<String, dynamic>>>>{};
    for (final doc in _processedMenuItems) {
      final key = _hasPortion(doc.data())
          ? '${_dishGroup(doc.data())}|${doc.data()['isVeg'] == true ? 'veg' : 'nonveg'}'
          : 'single:${doc.id}';
      grouped.putIfAbsent(key, () => []).add(doc);
    }
    final entries = <_MenuDisplayEntry>[];
    for (final docs in grouped.values) {
      docs.sort((a, b) {
        final size = _dishSizeOrder(a.data()).compareTo(_dishSizeOrder(b.data()));
        return size != 0 ? size : a.id.compareTo(b.id);
      });
      final title = docs.length > 1
          ? _groupDisplayTitle(docs.first.data())
          : (docs.first.data()['name'] ?? 'Unnamed Item').toString();
      entries.add(_MenuDisplayEntry(title, docs));
    }
    if (_menuSearchQuery.isEmpty) return entries;
    final terms = _menuSearchQuery.split(RegExp(r'\s+'));
    return entries.where((entry) {
      final searchable = [
        entry.title,
        for (final doc in entry.variants) ...[
          (doc.data()['name'] ?? '').toString(),
          (doc.data()['description'] ?? '').toString(),
          (doc.data()['keywords'] ?? '').toString(),
          (doc.data()['category'] ?? '').toString(),
          _portionLabel(doc.data()),
        ],
      ].join(' ').toLowerCase();
      return terms.every(searchable.contains);
    }).toList(growable: false);
  }

  Widget _buildMenuBody(bool isOpen) {
    if (_isLoadingMenu) return _buildShimmerLoading();
    if (_menuError != null && _allMenuItems.isEmpty) return _buildRetryState();
    if (_processedMenuItems.isEmpty && _menuError == null) {
      return _buildEmptyState('No dishes match your filters.');
    }
    final entries = _buildDisplayEntries();
    if (entries.isEmpty && _menuSearchQuery.isNotEmpty) {
      return _buildEmptyState('No dishes found. Try another search.');
    }
    final visibleEntries = entries.take(_visibleEntryCount).toList();
    final hasMoreEntries = entries.length > visibleEntries.length;
    return ListView.builder(
      key: PageStorageKey('premium_menu_${widget.restaurantId}'),
      padding: const EdgeInsets.fromLTRB(12, 14, 12, 100),
      itemCount: visibleEntries.length + (hasMoreEntries ? 1 : 0),
      itemBuilder: (context, index) {
        if (index == visibleEntries.length) return _buildLoadMoreButton();
        final entry = visibleEntries[index];
        if (entry.hasOptions) {
          return _buildVariantGroupCard(entry, isOpen);
        }
        final doc = entry.variants.single;
        return Selector<CartProvider, int>(
          key: ValueKey(doc.id),
          selector: (_, cart) => cart.getQuantity(doc.id),
          builder: (context, qty, _) => _buildPremiumMenuCard(
            itemId: doc.id,
            item: doc.data(),
            qty: qty,
            isOpen: isOpen,
          ),
        );
      },
    );
  }

  Widget _buildVariantGroupCard(_MenuDisplayEntry entry, bool isOpen) {
    final docs = entry.variants;
    final available = docs.where((d) => _variantAvailable(d.data())).toList();
    final hasStock = available.isNotEmpty;
    final representative = hasStock ? available.first.data() : docs.first.data();
    final imageUrl = (representative['imageUrl'] ?? '').toString();
    final prices = (hasStock ? available : docs)
        .map((d) => parseDouble(d.data()['price'])).toList()..sort();
    final isVeg = representative['isVeg'] == true;
    final description = (representative['description'] ?? '').toString().trim();
    return Container(
      margin: const EdgeInsets.only(bottom: 13),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFEDF0F4)),
        boxShadow: [BoxShadow(color: _navy.withOpacity(0.035), blurRadius: 18, offset: const Offset(0, 5))],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                _buildVegIcon(isVeg),
                const SizedBox(width: 7),
                Text(isVeg ? 'VEG' : 'NON-VEG', style: TextStyle(color: isVeg ? _green : const Color(0xFFE34D4D), fontSize: 9, fontWeight: FontWeight.w800)),
              ]),
              const SizedBox(height: 10),
              Text(entry.title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _navy)),
              const SizedBox(height: 7),
              Text('From \u20B9${prices.first.toStringAsFixed(0)}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: _green)),
              const SizedBox(height: 6),
              Text('${docs.length} sizes available to choose', style: const TextStyle(fontSize: 11, color: _muted)),
              if (description.isNotEmpty) ...[
                const SizedBox(height: 8),
                _ExpandableItemDescription(text: description, maxLines: 2),
              ],
              if (!hasStock) ...[
                const SizedBox(height: 7),
                const Text('Currently unavailable', style: TextStyle(color: Colors.red, fontSize: 11)),
              ],
            ],
          )),
          const SizedBox(width: 13),
          SizedBox(width: 116, child: Column(children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: imageUrl.startsWith('http')
                  ? CachedNetworkImage(imageUrl: imageUrl, width: 116, height: 116, fit: BoxFit.cover,
                      memCacheWidth: 250, memCacheHeight: 250,
                      placeholder: (_, __) => _buildItemImageShimmer(),
                      errorWidget: (_, __, ___) => _buildItemImagePlaceholder())
                  : _buildItemImagePlaceholder(),
            ),
            const SizedBox(height: 9),
            SizedBox(width: 116, height: 38, child: ElevatedButton(
              onPressed: isOpen && hasStock ? () => _showVariantPicker(entry) : null,
              style: ElevatedButton.styleFrom(backgroundColor: _navy, foregroundColor: Colors.white,
                padding: EdgeInsets.zero, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11))),
              child: Text(!isOpen ? 'RESTAURANT CLOSED' : hasStock ? 'ADD' : 'SOLD OUT', textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w800)),
            )),
            const SizedBox(height: 3),
            const Text('Customisable', style: TextStyle(fontSize: 10, color: _muted)),
          ])),
        ],
      ),
    );
  }

  Future<bool> _canOrderNow() async {
    try {
      final doc = await FirebaseFirestore.instance.collection('restaurants')
          .doc(widget.restaurantId).get(const GetOptions(source: Source.server))
          .timeout(const Duration(seconds: 8));
      if (!mounted) return false;
      if (doc.exists && (doc.data()?['status'] ?? 'open').toString().trim().toLowerCase() == 'open') return true;
    } catch (_) {}
    if (mounted) ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      const SnackBar(content: Text('Restaurant closed or unavailable. Please try again.')));
    return false;
  }

  Future<void> _showVariantPicker(_MenuDisplayEntry entry) async {
    final docs = entry.variants;
    int selected = docs.indexWhere((d) => _variantAvailable(d.data()));
    if (selected < 0) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) {
          final chosen = docs[selected];
          final chosenData = chosen.data();
          final price = parseDouble(chosenData['price']);
          final cart = sheetContext.watch<CartProvider>();
          final inCart = cart.getQuantity(chosen.id);
          final stock = parseInt(chosenData['stock']);
          final bigDealInGroup = docs.where((d) => _isBigDeal(d.data()))
              .fold<int>(0, (total, d) => total + cart.getQuantity(d.id));
          return Container(
            padding: EdgeInsets.fromLTRB(20, 12, 20, 20 + MediaQuery.viewInsetsOf(sheetContext).bottom),
            decoration: const BoxDecoration(color: _pageBg,
              borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Center(child: Container(width: 42, height: 5,
                decoration: BoxDecoration(color: Colors.black12, borderRadius: BorderRadius.circular(8)))),
              const SizedBox(height: 17),
              Row(children: [
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(entry.title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: _muted)),
                  const SizedBox(height: 5),
                  const Text('Customise as per your taste', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 20, color: _navy)),
                ])),
                IconButton(onPressed: () => Navigator.pop(sheetContext), icon: const Icon(Icons.close_rounded)),
              ]),
              const Divider(height: 28),
              const Text('Quantity', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: _navy)),
              const SizedBox(height: 10),
              Flexible(child: SingleChildScrollView(child: Container(
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
                child: Column(children: [
                  for (int i = 0; i < docs.length; i++) ...[
                    if (i > 0) const Divider(height: 1, indent: 16, endIndent: 16),
                    RadioListTile<int>(
                      value: i,
                      groupValue: selected,
                      activeColor: _green,
                      onChanged: !_variantAvailable(docs[i].data())
                          ? null : (value) { if (value != null) setSheetState(() => selected = value); },
                      title: Text(_portionLabel(docs[i].data()), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                      subtitle: !_variantAvailable(docs[i].data())
                          ? const Text('Sold out', style: TextStyle(fontSize: 11, color: Colors.red)) : null,
                      secondary: Text('\u20B9${parseDouble(docs[i].data()['price']).toStringAsFixed(0)}',
                        style: const TextStyle(fontWeight: FontWeight.w700, color: _navy)),
                      controlAffinity: ListTileControlAffinity.trailing,
                    ),
                  ],
                ]),
              ))),
              const SizedBox(height: 16),
              Row(children: [
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('\u20B9${price.toStringAsFixed(0)}', style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w900, color: _navy)),
                  Text('${_portionLabel(chosenData)} selected', style: const TextStyle(color: _muted, fontSize: 11)),
                ])),
                Expanded(flex: 2, child: SizedBox(height: 48, child: ElevatedButton(
                  style: ElevatedButton.styleFrom(backgroundColor: _green, foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                  onPressed: !_variantAvailable(chosenData) ? null : () async {
                    if (_isBigDeal(chosenData) && bigDealInGroup >= 1) {
                      Navigator.pop(sheetContext);
                      _showBigDealLimitHint();
                      return;
                    }
                    if (inCart >= stock) return;
                    if (!requireLoginGlobal('Please login to add items to cart')) return;
                    if (!await _canOrderNow() || !sheetContext.mounted) return;
                    cart.addItem(
                      id: chosen.id,
                      name: (chosenData['name'] ?? entry.title).toString(),
                      price: price,
                      restaurantId: widget.restaurantId,
                      image: (chosenData['imageUrl'] ?? '').toString(),
                      qty: 1,
                    );
                    Navigator.pop(sheetContext);
                  },
                  child: Text(_isBigDeal(chosenData) && bigDealInGroup >= 1 ? 'Limit: 1 per order' : inCart >= stock ? 'Maximum quantity reached' : 'Add Item to Cart',
                    textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w800)),
                ))),
              ]),
            ]),
          );
        },
      ),
    );
  }

  // ======================================================
  // PREMIUM FOOD CARD
  // ======================================================

  Widget _buildPremiumMenuCard({
    required String itemId,
    required Map<String, dynamic> item,
    required int qty,
    required bool isOpen,
  }) {
    final imageUrl =
        (item['imageUrl'] ?? '').toString();

    final name =
        (item['name'] ?? 'Unnamed Item').toString();

    final price = parseDouble(item['price']);

    final stock = parseInt(
      item['stock'],
      defaultValue: 0,
    );

    final isOutOfStock = stock <= 0 || item['available'] == false;
    final isVeg = item['isVeg'] == true;

    final description =
        (item['description'] ?? '').toString().trim();

    final rating = parseDouble(item['rating']);

    return Container(
      margin: const EdgeInsets.only(bottom: 13),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: const Color(0xFFEDF0F4),
        ),
        boxShadow: [
          BoxShadow(
            color: _navy.withOpacity(0.035),
            blurRadius: 18,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Opacity(
              opacity: isOutOfStock ? 0.60 : 1,
              child: Column(
                crossAxisAlignment:
                    CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      _buildVegIcon(isVeg),
                      const SizedBox(width: 7),
                      Text(
                        isVeg ? 'VEG' : 'NON-VEG',
                        style: TextStyle(
                          color: isVeg
                              ? _green
                              : const Color(0xFFE34D4D),
                          fontSize: 9,
                          letterSpacing: 0.7,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    name,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: _navy,
                      height: 1.3,
                      letterSpacing: -0.25,
                    ),
                  ),
                  const SizedBox(height: 7),
                  Text(
                    '\u20B9${price.toStringAsFixed(0)}',
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: _green,
                    ),
                  ),
                  if (rating > 0) ...[
                    const SizedBox(height: 7),
                    Row(
                      children: [
                        const Icon(
                          Icons.star_rounded,
                          color: Color(0xFFE9A23B),
                          size: 15,
                        ),
                        const SizedBox(width: 3),
                        Text(
                          rating.toStringAsFixed(1),
                          style: const TextStyle(
                            fontSize: 11,
                            color: _navy,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ],
                  if (description.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    _ExpandableItemDescription(
                      key: ValueKey(
                        'premium_description_$itemId',
                      ),
                      text: description,
                      maxLines: 2,
                    ),
                  ],
                  if (isOutOfStock) ...[
                    const SizedBox(height: 9),
                    const Text(
                      'Currently unavailable',
                      style: TextStyle(
                        fontSize: 11,
                        color: Color(0xFFE34D4D),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),

          const SizedBox(width: 13),

          SizedBox(
            width: 116,
            child: Column(
              children: [
                Stack(
                  children: [
                    ClipRRect(
                      borderRadius:
                          BorderRadius.circular(16),
                      child: ColorFiltered(
                        colorFilter: isOutOfStock
                            ? const ColorFilter.mode(
                                Colors.grey,
                                BlendMode.saturation,
                              )
                            : const ColorFilter.mode(
                                Colors.transparent,
                                BlendMode.multiply,
                              ),
                        child: imageUrl.startsWith('http')
                            ? CachedNetworkImage(
                                imageUrl: imageUrl,
                                width: 116,
                                height: 116,
                                fit: BoxFit.cover,
                                memCacheWidth: 250,
                                memCacheHeight: 250,
                                placeholder: (_, __) =>
                                    _buildItemImageShimmer(),
                                errorWidget: (_, __, ___) =>
                                    _buildItemImagePlaceholder(),
                              )
                            : _buildItemImagePlaceholder(),
                      ),
                    ),

                    if (isOutOfStock || !isOpen)
                      Positioned.fill(
                        child: Container(
                          decoration: BoxDecoration(
                            color: Colors.black.withOpacity(0.58),
                            borderRadius:
                                BorderRadius.circular(16),
                          ),
                          child: Center(
                            child: Text(
                              !isOpen ? 'RESTAURANT CLOSED' : 'SOLD OUT',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w900,
                                fontSize: 11,
                                letterSpacing: 0.7,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),

                if (!isOutOfStock && isOpen) ...[
                  const SizedBox(height: 9),
                  _buildPremiumCartButton(
                    itemId: itemId,
                    name: name,
                    price: price,
                    imageUrl: imageUrl,
                    qty: qty,
                    stock: stock,
                    isBigDeal: _isBigDeal(item),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildVegIcon(bool isVeg) {
    final color =
        isVeg ? _green : const Color(0xFFE34D4D);

    return Container(
      width: 17,
      height: 17,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        border: Border.all(
          color: color,
          width: 1.5,
        ),
        borderRadius: BorderRadius.circular(4),
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
        ),
      ),
    );
  }

  bool _isBigDeal(Map<String, dynamic> item) {
    final tags = item['tags'];
    if (tags is Iterable) {
      return tags.any((tag) => tag.toString().trim().toLowerCase() == 'bigdeal');
    }
    return tags?.toString().trim().toLowerCase() == 'bigdeal';
  }

  void _showBigDealLimitHint() {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(const SnackBar(
      content: Text('Special Offer Limit! Only 1 quantity of this Big Deal item is allowed per order.'),
      duration: Duration(seconds: 3),
      behavior: SnackBarBehavior.floating,
    ));
  }

  // ======================================================
  // PREMIUM CART BUTTON
  // ======================================================

  Widget _buildPremiumCartButton({
    required String itemId,
    required String name,
    required double price,
    required String imageUrl,
    required int qty,
    required int stock,
    required bool isBigDeal,
  }) {
    final cart =
        Provider.of<CartProvider>(context, listen: false);

    if (qty > 0) {
      return Container(
        width: 116,
        height: 38,
        decoration: BoxDecoration(
          color: _navy,
          borderRadius: BorderRadius.circular(11),
          boxShadow: [
            BoxShadow(
              color: _navy.withOpacity(0.16),
              blurRadius: 7,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Row(
          children: [
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(11),
                onTap: () {
                  if (!requireLoginGlobal(
                    'Please login to update cart',
                  )) {
                    return;
                  }

                  cart.reduceQuantity(itemId);
                },
                child: const SizedBox.expand(
                  child: Icon(
                    Icons.remove_rounded,
                    color: Colors.white,
                    size: 19,
                  ),
                ),
              ),
            ),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 160),
              child: Text(
                '$qty',
                key: ValueKey(qty),
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
            ),
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(11),
                onTap: () async {
                        if (isBigDeal) {
                          _showBigDealLimitHint();
                          return;
                        }
                        if (qty >= stock) return;
                        if (!requireLoginGlobal(
                          'Please login to update cart',
                        )) {
                          return;
                        }

                        if (!await _canOrderNow()) return;
                        cart.addItem(
                          id: itemId,
                          name: name,
                          price: price,
                          restaurantId: widget.restaurantId,
                          image: imageUrl,
                          qty: 1,
                        );
                      },
                child: SizedBox.expand(
                  child: Icon(
                    Icons.add_rounded,
                    color: qty >= stock && !isBigDeal
                        ? Colors.white38
                        : Colors.white,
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
      width: 116,
      height: 38,
      child: ElevatedButton(
        onPressed: () async {
          if (!requireLoginGlobal(
            'Please login to add items to cart',
          )) {
            return;
          }

          if (!await _canOrderNow()) return;
          cart.addItem(
            id: itemId,
            name: name,
            price: price,
            restaurantId: widget.restaurantId,
            image: imageUrl,
            qty: 1,
          );
        },
        style: ElevatedButton.styleFrom(
          backgroundColor: _navy,
          foregroundColor: Colors.white,
          elevation: 0,
          padding: EdgeInsets.zero,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(11),
          ),
        ),
        child: const Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.add_rounded,
              size: 18,
            ),
            SizedBox(width: 3),
            Text(
              'ADD',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w900,
                letterSpacing: 0.6,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ======================================================
  // LOAD MORE
  // ======================================================

  Widget _buildLoadMoreButton() {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: 16,
        vertical: 22,
      ),
      child: Center(
        child: _isLoadingMore
            ? const CircularProgressIndicator(
                strokeWidth: 2.5,
                color: _navy,
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_menuError != null) ...[
                    Text(
                      _menuError!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.red,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  OutlinedButton.icon(
                    onPressed: _loadMoreMenuData,
                    icon: const Icon(
                      Icons.expand_more_rounded,
                      size: 20,
                    ),
                    label: Text(
                      _menuError != null
                          ? 'Retry Loading'
                          : 'Load More Dishes',
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: _navy,
                      side: const BorderSide(
                        color: Color(0xFFD9DDE9),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 22,
                        vertical: 13,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius:
                            BorderRadius.circular(13),
                      ),
                      textStyle: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  // ======================================================
  // EMPTY / ERROR / CLOSED STATES
  // ======================================================

  Widget _buildRetryState() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.wifi_off_rounded,
            size: 46,
            color: _muted,
          ),
          const SizedBox(height: 14),
          Text(
            _menuError ?? 'Unable to load menu',
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: _muted,
              fontSize: 14,
            ),
          ),
          const SizedBox(height: 14),
          ElevatedButton(
            onPressed: _loadInitialMenuData,
            style: ElevatedButton.styleFrom(
              backgroundColor: _navy,
              foregroundColor: Colors.white,
            ),
            child: const Text('Try Again'),
          ),
        ],
      ),
    );
  }

  Widget _buildClosedOverlayMessage() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(30),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(22),
              decoration: const BoxDecoration(
                color: _softGrey,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.storefront_rounded,
                size: 46,
                color: _navy,
              ),
            ),
            const SizedBox(height: 18),
            const Text(
              'Restaurant is Closed',
              style: TextStyle(
                fontSize: 21,
                fontWeight: FontWeight.w800,
                color: _navy,
              ),
            ),
            const SizedBox(height: 9),
            const Text(
              'This restaurant is not accepting orders right now. Please check back later.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                color: _muted,
                height: 1.5,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState(String message) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(30),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.restaurant_menu_rounded,
              size: 48,
              color: _muted,
            ),
            const SizedBox(height: 14),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 14,
                color: _muted,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ======================================================
  // LOADING AND IMAGE PLACEHOLDERS
  // ======================================================

  Widget _buildShimmerHeader() {
    return const Center(
      child: CircularProgressIndicator(
        color: _navy,
      ),
    );
  }

  Widget _buildImageShimmer() {
    return Shimmer.fromColors(
      baseColor: Colors.grey.shade300,
      highlightColor: Colors.grey.shade100,
      child: Container(color: Colors.white),
    );
  }

  Widget _buildRestaurantPlaceholder() {
    return Container(
      color: _navyLight,
      child: const Center(
        child: Icon(
          Icons.restaurant_rounded,
          size: 55,
          color: Colors.white70,
        ),
      ),
    );
  }

  Widget _buildItemImagePlaceholder() {
    return Container(
      height: 116,
      width: 116,
      color: _softGrey,
      child: const Icon(
        Icons.fastfood_rounded,
        size: 40,
        color: _muted,
      ),
    );
  }

  Widget _buildItemImageShimmer() {
    return Shimmer.fromColors(
      baseColor: Colors.grey.shade200,
      highlightColor: Colors.grey.shade50,
      child: Container(
        height: 116,
        width: 116,
        color: Colors.white,
      ),
    );
  }

  Widget _buildCategoryShimmer() {
    return ListView.separated(
      scrollDirection: Axis.horizontal,
      itemCount: 4,
      separatorBuilder: (_, __) =>
          const SizedBox(width: 9),
      itemBuilder: (_, index) {
        return Shimmer.fromColors(
          baseColor: Colors.grey.shade200,
          highlightColor: Colors.grey.shade50,
          child: Container(
            width: index == 0 ? 85 : 100,
            height: 39,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(22),
            ),
          ),
        );
      },
    );
  }

  Widget _buildShimmerLoading() {
    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: 5,
      itemBuilder: (_, __) {
        return Container(
          margin: const EdgeInsets.only(bottom: 13),
          child: Shimmer.fromColors(
            baseColor: Colors.grey.shade200,
            highlightColor: Colors.grey.shade50,
            child: Container(
              height: 155,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
              ),
            ),
          ),
        );
      },
    );
  }
}

// ======================================================
// EXPANDABLE ITEM DESCRIPTION
// ======================================================

class _ExpandableItemDescription extends StatefulWidget {
  final String text;
  final int maxLines;

  const _ExpandableItemDescription({
    super.key,
    required this.text,
    this.maxLines = 2,
  });

  @override
  State<_ExpandableItemDescription> createState() =>
      _ExpandableItemDescriptionState();
}

class _ExpandableItemDescriptionState
    extends State<_ExpandableItemDescription> {
  bool _isExpanded = false;

  @override
  void didUpdateWidget(
    covariant _ExpandableItemDescription oldWidget,
  ) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.text != widget.text) {
      _isExpanded = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.text.trim().isEmpty) {
      return const SizedBox.shrink();
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        const textStyle = TextStyle(
          fontSize: 11,
          color: Color(0xFF8A90A1),
          height: 1.45,
          fontWeight: FontWeight.w500,
        );

        final textPainter = TextPainter(
          text: TextSpan(
            text: widget.text,
            style: textStyle,
          ),
          maxLines: widget.maxLines,
          textDirection: Directionality.of(context),
        )..layout(maxWidth: constraints.maxWidth);

        final isOverflowing =
            textPainter.didExceedMaxLines;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              widget.text,
              style: textStyle,
              maxLines: _isExpanded
                  ? null
                  : widget.maxLines,
              overflow: _isExpanded
                  ? TextOverflow.visible
                  : TextOverflow.ellipsis,
            ),
            if (isOverflowing) ...[
              const SizedBox(height: 4),
              InkWell(
                onTap: () {
                  setState(() {
                    _isExpanded = !_isExpanded;
                  });
                },
                child: Text(
                  _isExpanded ? 'View Less' : 'Read More',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: _navy,
                  ),
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}
