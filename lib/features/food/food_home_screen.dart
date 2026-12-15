// lib/features/food/food_home_screen.dart

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:provider/provider.dart';
import 'dart:async';
import 'package:url_launcher/url_launcher.dart';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:shimmer/shimmer.dart';

import 'package:fastevergo_v1/utils/auth_guards.dart';

import 'package:fastevergo_v1/features/loading/global_loader.dart';

import '../profile/profile_screen2.dart';
import 'my_orders_screen.dart';
import '../home/home_screen.dart' show showServiceComingSoonDialog;
import '../instahub/InstantOrderHomeScreen.dart' show InstantOrderHomeScreen;
import '../instahub/MorningOrderHomeScreen.dart' show MorningOrderHomeScreen;
import 'RestaurantMenuScreen.dart';
import 'CategoryScreen.dart';
import 'offer_screen.dart';
import 'combo_screen.dart';
import 'cart/cart_provider.dart';
import 'cart/cart_bar.dart';
import 'cart_screen.dart';
import 'active_order_bottom_bar.dart';
import 'foodhomescreen/search/food_search_screen.dart';
import 'foodhomescreen/loading/food_home_initializer.dart';
import 'foodhomescreen/loading/food_home_cache.dart';
import 'foodhomescreen/category/food_category_section.dart';
import 'foodhomescreen/favourites/food_favourites_section.dart';
import 'foodhomescreen/quickcards/food_quick_cards_section.dart';
import 'foodhomescreen/posters/food_poster_section.dart';
import 'foodhomescreen/restaurants/food_restaurant_section.dart';
import 'foodhomescreen/festive/food_festive_effects.dart';

typedef ItemMap = Map<String, dynamic>;
typedef ItemList = List<ItemMap>;

// Portion grouping for search and popular foods.
final RegExp _sizeToken = RegExp(
  r'\b(?:three\s+quarters?|quarter|qtr|qrt|half|full|whole|1\s*/\s*4|1\s*/\s*2|3\s*/\s*4)\b',
  caseSensitive: false,
);
String _foodGroupName(ItemMap data) {
  final explicit = (data['groupName'] ?? '').toString().trim();
  final name = (data['name'] ?? '').toString();
  return (explicit.isNotEmpty ? explicit : name.replaceAll(_sizeToken, ' '))
      .replaceAll(RegExp(r'[^a-zA-Z0-9]+'), ' ').trim().toLowerCase();
}
String _foodGroupTitle(ItemMap data) {
  final explicit = (data['groupName'] ?? '').toString().trim();
  if (explicit.isNotEmpty) return explicit;
  return (data['name'] ?? '').toString().replaceAll(_sizeToken, ' ')
      .replaceAll(RegExp(r'[()\[\]_-]+'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ').trim();
}
int _foodSizeOrder(ItemMap data) {
  final explicit = int.tryParse((data['sizeOrder'] ?? '').toString());
  if (explicit != null) return explicit;
  final name = (data['name'] ?? '').toString();
  if (RegExp(r'\b(?:three\s+quarters?|3\s*/\s*4)\b', caseSensitive:false).hasMatch(name)) return 3;
  if (RegExp(r'\b(?:quarter|qtr|qrt|1\s*/\s*4)\b', caseSensitive:false).hasMatch(name)) return 1;
  if (RegExp(r'\b(?:half|1\s*/\s*2)\b', caseSensitive:false).hasMatch(name)) return 2;
  if (RegExp(r'\b(?:full|whole)\b', caseSensitive:false).hasMatch(name)) return 4;
  return 5;
}
String _foodSizeLabel(ItemMap data) {
  final explicit = (data['sizeLabel'] ?? '').toString().trim();
  if (explicit.isNotEmpty) return explicit;
  switch (_foodSizeOrder(data)) {
    case 1: return 'Quarter';
    case 2: return 'Half';
    case 3: return 'Three Quarter';
    case 4: return 'Full';
    default: return (data['name'] ?? 'Option').toString();
  }
}
bool _foodAvailable(ItemMap data) =>
    data['available'] != false && parseInt(data['stock']) > 0;
List<List<DocumentSnapshot>> _groupFoodDocs(Iterable<DocumentSnapshot> docs) {
  final groups = <String, List<DocumentSnapshot>>{};
  for (final doc in docs) {
    final data = doc.data() as ItemMap;
    final restaurant = doc.reference.parent.parent?.id ?? '';
    final key = '$restaurant|${_foodGroupName(data)}';
    groups.putIfAbsent(key, () => <DocumentSnapshot>[]).add(doc);
  }
  final result = groups.values.toList();
  for (final group in result) {
    group.sort((a,b) => _foodSizeOrder(a.data() as ItemMap)
        .compareTo(_foodSizeOrder(b.data() as ItemMap)));
  }
  return result;
}


// Safe parsing helpers
double parseDouble(dynamic value, {double defaultValue = 0.0}) {
  if (value is String) return double.tryParse(value) ?? defaultValue;
  if (value is num) return value.toDouble();
  return defaultValue;
}

int parseInt(dynamic value, {int defaultValue = 0}) {
  if (value is String) return int.tryParse(value) ?? defaultValue;
  if (value is num) return value.toInt();
  return defaultValue;
}

ItemList interleaveByRestaurant(ItemList items) {
  if (items.isEmpty) return items;

  final Map<String, ItemList> grouped = {};
  for (var item in items) {
    final resId = item['resId']?.toString() ?? 'unknown';
    grouped.putIfAbsent(resId, () => []).add(item);
  }

  final ItemList interleaved = [];
  final List<ItemList> buckets = grouped.values.toList();

  int maxCount = 0;
  for (var bucket in buckets) {
    if (bucket.length > maxCount) maxCount = bucket.length;
  }

  for (int i = 0; i < maxCount; i++) {
    for (var bucket in buckets) {
      if (i < bucket.length) {
        interleaved.add(bucket[i]);
      }
    }
  }

  return interleaved;
}

// Display ordering based on time-of-day
int _mealPriority(ItemMap item, int hour) {
  final info = '${item['name'] ?? ''} ${item['category'] ?? ''} '
          '${(item['tags'] as List?)?.join(' ') ?? ''}'
      .toLowerCase();
  bool has(List<String> words) => words.any(info.contains);

  if (hour < 11) {
    if (has([
      'dosa', 'idli', 'puttu', 'appam', 'breakfast', 'porotta',
      'parotta', 'tea', 'coffee', 'veg', 'upma', 'poori'
    ])) return 0;
    if (has(['indian', 'meals', 'rice'])) return 1;
  } else if (hour < 15) {
    if (has(['meals', 'biriyani', 'biryani', 'rice', 'indian', 'thali'])) return 0;
    if (has(['veg', 'curry', 'parotta'])) return 1;
  } else {
    if (has([
      'mandi', 'arabian', 'alfaham', 'al faham', 'al-faham',
      'shawaya', 'shawarma', 'grill', 'kebab'
    ])) return 0;
    if (has(['fried chicken', 'burger', 'chicken'])) return 1;
  }
  return 2;
}

// In-Stock items first, Sold-Out items strictly at the end
ItemList _sortPopularFoods(ItemList items) {
  final hour = DateTime.now().hour;
  final ItemList inStockItems = [];
  final ItemList outOfStockItems = [];

  for (final map in items) {
    final data = map['itemData'] as ItemMap;
    final stock = parseInt(data['stock']);
    if (stock > 0) {
      inStockItems.add(map);
    } else {
      outOfStockItems.add(map);
    }
  }

  ItemList mixRestaurants(ItemList list) {
    // Prioritize suitable meals within each restaurant, not across the
    // entire list; otherwise one restaurant can occupy a whole tier.
    final Map<String, ItemList> grouped = {};
    for (final map in list) {
      final restaurantId = map['resId']?.toString() ?? 'unknown';
      grouped.putIfAbsent(restaurantId, () => []).add(map);
    }
    for (final bucket in grouped.values) {
      bucket.sort((a, b) {
        final aData = a['itemData'] as ItemMap;
        final bData = b['itemData'] as ItemMap;
        return _mealPriority(aData, hour).compareTo(_mealPriority(bData, hour));
      });
    }
    return interleaveByRestaurant([
      for (final bucket in grouped.values) ...bucket,
    ]);
  }

  return [
    ...mixRestaurants(inStockItems),
    ...mixRestaurants(outOfStockItems),
  ];
}

int _restaurantOrders(ItemMap data) {
  for (final key in ['totalOrders', 'orderCount', 'completedOrdersCount']) {
    if (data.containsKey(key)) return parseInt(data[key]);
  }
  return 0;
}


/// Admin-controlled restaurant order. Missing ranks follow ranked restaurants.
int _restaurantDisplayOrder(ItemMap data) {
  final value = data['displayOrder'];
  if (value is num) return value.toInt() >= 1 ? value.toInt() : 2147483647;
  if (value is String) {
    final parsed = int.tryParse(value);
    if (parsed != null && parsed >= 1) return parsed;
  }
  return 2147483647;
}

int _compareRestaurantDisplayOrder(
  QueryDocumentSnapshot<dynamic> a,
  QueryDocumentSnapshot<dynamic> b,
) {
  final dataA = a.data() as ItemMap;
  final dataB = b.data() as ItemMap;
  final rank = _restaurantDisplayOrder(dataA)
      .compareTo(_restaurantDisplayOrder(dataB));
  if (rank != 0) return rank;
  final nameA = (dataA['name']?.toString() ?? '').toLowerCase();
  final nameB = (dataB['name']?.toString() ?? '').toLowerCase();
  final name = nameA.compareTo(nameB);
  return name != 0 ? name : a.id.compareTo(b.id);
}

class FoodHomeScreen extends StatefulWidget {
  // Location is provided by the main Home Screen. Never start a second GPS
  // request here: a manually selected service area must remain selected.
  final Position? selectedPosition;
  final String? selectedLocationName;

  const FoodHomeScreen({
    super.key,
    this.selectedPosition,
    this.selectedLocationName,
  });

  @override
  State<FoodHomeScreen> createState() => _FoodHomeScreenState();
}

enum GateState { locationUnavailable, allowed }

class _FoodHomeScreenState extends State<FoodHomeScreen> {
  DateTime? _lastPressed;

  late String _currentLocation;
  Position? _currentPosition;
  late GateState _gateState;



  bool _openingRestaurant = false;
  bool _restaurantsTab = false;
  final ScrollController _mainScrollController = ScrollController();
  final FoodHomeInitializer _initializer = FoodHomeInitializer();
  final FoodHomeCache _homeCache = FoodHomeCache.instance;
  bool _cacheAcquired = false;
  List<QueryDocumentSnapshot<dynamic>>? _cachedRestaurants;
  Object? _restaurantError;
  bool _restaurantTimedOut = false;

  @override
  void initState() {
    super.initState();
    _useSelectedLocation();
    _cachedRestaurants = _homeCache.hasRestaurantData
        ? _homeCache.restaurants : null;
    _initializer.start(loadEssentialData: _listenToRestaurants);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_checkNightService());
    });
  }

  static bool _nightNoticeShownThisSession = false;
  static bool _nightNoticeOpen = false;

  bool _openingNightWebsite = false;

  Future<void> _openNightServiceWebsite(BuildContext dialogContext) async {
    if (_openingNightWebsite) return;
    _openingNightWebsite = true;
    try {
      final opened = await launchUrl(
        Uri.parse('https://www.fastever.in'),
        mode: LaunchMode.externalApplication,
      );
      if (opened) {
        if (dialogContext.mounted && ModalRoute.of(dialogContext)?.isCurrent == true) {
          Navigator.of(dialogContext).pop();
        }
      } else if (mounted) {
        _showSnackBar('Unable to open the website. Please try again.');
      }
    } catch (error) {
      if (mounted) {
        _showSnackBar('Unable to open the website. Please try again.');
      }
    } finally {
      _openingNightWebsite = false;
    }
  }

  Future<void> _checkNightService() async {
    try {
      final snapshot = await FirebaseFirestore.instance
          .collection('app_settings').doc('night_service')
          .get(const GetOptions(source: Source.server))
          .timeout(const Duration(seconds: 5));
      final data = snapshot.data();
      if (!mounted || data == null || data['enabled'] != true) return;
      if (_gateState != GateState.allowed || _nightNoticeOpen ||
          ModalRoute.of(context)?.isCurrent != true) return;
      if (data['showOncePerSession'] != false &&
          _nightNoticeShownThisSession) return;
      _nightNoticeOpen = true;
      _nightNoticeShownThisSession = true;
      try {
        await showDialog<void>(
          context: context,
          builder: (dialogContext) => Dialog(
            insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
            backgroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
            clipBehavior: Clip.antiAlias,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Container(
                    width: double.infinity,
                    decoration: const BoxDecoration(gradient: LinearGradient(
                      colors: [Color(0xFF381421), Color(0xFF742C40)],
                      begin: Alignment.topLeft, end: Alignment.bottomRight,
                    )),
                    child: Column(children: [
                      Align(alignment: Alignment.centerRight, child: IconButton(
                        tooltip: 'Close', icon: const Icon(Icons.close, color: Colors.white),
                        onPressed: () => Navigator.of(dialogContext).pop(),
                      )),
                      Container(
                        width: 94, height: 94,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(shape: BoxShape.circle,
                          color: const Color(0xFF742C40),
                          border: Border.all(color: const Color(0xFFFFD68A), width: 2)),
                        child: const Text('24/7', style: TextStyle(fontSize: 29,
                          fontWeight: FontWeight.w900, color: Color(0xFFFFD68A))),
                      ),
                      const SizedBox(height: 16),
                      Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Text(
                        data['title'] is String ? data['title'] as String : "We're Open 24/7!",
                        textAlign: TextAlign.center, style: const TextStyle(fontSize: 25,
                          fontWeight: FontWeight.w800, color: Color(0xFFFFD68A)))),
                      const SizedBox(height: 8),
                      const Text('FASTever Never Sleeps', style: TextStyle(color: Colors.white, fontSize: 14)),
                      const SizedBox(height: 26),
                    ]),
                  ),
                  Padding(padding: const EdgeInsets.all(22), child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Text(data['message'] is String ? data['message'] as String : "Restaurants closed? We're still here!",
                        textAlign: TextAlign.center, style: const TextStyle(fontSize: 19,
                          fontWeight: FontWeight.w800, color: Color(0xFF381421))),
                      const SizedBox(height: 12),
                      const Text('Explore our everyday delivery services on the FASTever website. Availability may vary by area.',
                        textAlign: TextAlign.center, style: TextStyle(fontSize: 14, height: 1.5, color: Color(0xFF756970))),
                      const SizedBox(height: 18),
                      Container(padding: const EdgeInsets.all(12), decoration: BoxDecoration(
                        color: const Color(0xFFFFF5E1), borderRadius: BorderRadius.circular(12)),
                        child: const Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                          Icon(Icons.nightlight_round, color: Color(0xFF95621C), size: 20),
                          SizedBox(width: 8), Flexible(child: Text('Available Day & Night',
                            style: TextStyle(color: Color(0xFF95621C), fontWeight: FontWeight.w600))),
                        ])),
                      const SizedBox(height: 20),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(backgroundColor: const Color(0xFF742C40),
                          foregroundColor: Colors.white, minimumSize: const Size(0, 54),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                        onPressed: () => _openNightServiceWebsite(dialogContext),
                        icon: const Icon(Icons.language_rounded),
                        label: const Text('Visit Our Website'),
                      ),
                      const SizedBox(height: 8),
                      TextButton(onPressed: () => Navigator.of(dialogContext).pop(),
                        child: const Text('Not Now', style: TextStyle(color: Color(0xFF756970)))),
                    ],
                  )),
                ]),
              ),
            ),
          ),
        );
      } finally {
        _nightNoticeOpen = false;
      }
    } catch (error) {
      debugPrint('Night service announcement unavailable: $error');
    }
  }

  void _listenToRestaurants() {
    if (!mounted) return;
    if (_cacheAcquired) {
      _homeCache.retry();
      return;
    }
    _cacheAcquired = true;
    _homeCache.addListener(_onRestaurantCacheChanged);
    _homeCache.acquire();
    _onRestaurantCacheChanged();
  }

  void _onRestaurantCacheChanged() {
    if (!mounted) return;
    final next = _homeCache.hasRestaurantData
        ? _homeCache.restaurants : null;
    final error = _homeCache.restaurantError ? _homeCache.lastError : null;
    final timedOut = error is TimeoutException;
    if (identical(next, _cachedRestaurants) &&
        identical(error, _restaurantError) && timedOut == _restaurantTimedOut) {
      return;
    }
    setState(() {
      _cachedRestaurants = next;
      _restaurantError = error;
      _restaurantTimedOut = timedOut;
    });
  }

  Widget _restaurantLoadingOrError() {
    if (_restaurantError != null || _restaurantTimedOut) {
      return Padding(
        padding: const EdgeInsets.all(20),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Restaurants could not be loaded. Check your connection.'),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: _listenToRestaurants,
            child: const Text('Retry'),
          ),
        ]),
      );
    }
    return const Center(child: Padding(
      padding: EdgeInsets.all(24), child: CircularProgressIndicator(),
    ));
  }

  @override
  void didUpdateWidget(covariant FoodHomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedPosition != widget.selectedPosition ||
        oldWidget.selectedLocationName != widget.selectedLocationName) {
      _useSelectedLocation();
    }
  }

  void _useSelectedLocation() {
    _currentPosition = widget.selectedPosition;
    _currentLocation = widget.selectedLocationName?.trim().isNotEmpty == true
        ? widget.selectedLocationName!.trim()
        : (_currentPosition == null ? 'Select a service area' : 'Selected service area');
    _gateState = _currentPosition == null
        ? GateState.locationUnavailable
        : GateState.allowed;
  }

  @override
  void dispose() {
    _searchVisibility.dispose();
    _initializer.dispose();
    if (_cacheAcquired) {
      _homeCache.removeListener(_onRestaurantCacheChanged);
      _homeCache.release();
    }
    _mainScrollController.dispose();
    super.dispose();
  }

  double _calculateDistance(double lat1, double lon1, double lat2, double lon2) {
    return Geolocator.distanceBetween(lat1, lon1, lat2, lon2) / 1000;
  }

  int _calculateDeliveryTime(double distance, int prepTime) {
    return (distance * 4).round() + prepTime;
  }

  void _showSnackBar(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  void _handlePop(bool didPop, dynamic result) {
    if (didPop) return;

    if (_restaurantsTab) {
      _selectFoodTab(false);
      return;
    }

    const duration = Duration(milliseconds: 2000);
    final now = DateTime.now();

    if (_lastPressed == null || now.difference(_lastPressed!) > duration) {
      _lastPressed = now;
      _showSnackBar("Press back again to exit");
    } else {
      if (Navigator.canPop(context)) {
        Navigator.of(context).pop();
      } else {
        Navigator.of(context).pushNamedAndRemoveUntil('/home', (route) => false);
      }
    }
  }

  bool _matchesQuery(String targetText, String query) {
    if (query.isEmpty) return true;
    final cleanTarget = targetText.toLowerCase();
    final queryWords =
        query.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (queryWords.isEmpty) return true;

    for (var qWord in queryWords) {
      final targetWords =
          cleanTarget.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
      bool wordMatched = targetWords.any((tWord) => tWord.startsWith(qWord));
      if (!wordMatched) return false;
    }
    return true;
  }

  final ValueNotifier<bool> _searchVisibility = ValueNotifier<bool>(false);
  bool get _searchOpen => _searchVisibility.value;
  Future<void> _openSearch() async {
    if (_searchOpen || _currentPosition == null) return;
    _searchVisibility.value = true;
    try {
      await Navigator.push(context, MaterialPageRoute(builder: (_) => FoodSearchScreen(
        userPosition: _currentPosition!,
      )));
    } finally { if (mounted) _searchVisibility.value = false; }
  }

  Widget _buildSearchBar() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: const [
          BoxShadow(color: Color(0x22000000), blurRadius: 12, offset: Offset(0, 4)),
        ],
      ),
      child: TextField(
        readOnly: true,
        canRequestFocus: false,
        onTap: _openSearch,
        showCursor: false,
        autofocus: false,
        textInputAction: TextInputAction.search,
        cursorColor: const Color(0xFFE64A35),
        style: const TextStyle(fontSize: 15, color: Color(0xFF1A1E43), fontWeight: FontWeight.w500),
        decoration: InputDecoration(
          hintText: 'Search for "Biriyani"',
          hintStyle: const TextStyle(fontSize: 14, color: Color(0xFF777780), fontWeight: FontWeight.w400),
          prefixIcon: const Icon(Icons.search_rounded, color: Color(0xFFE64A35), size: 26),
          prefixIconConstraints: const BoxConstraints(minWidth: 52, minHeight: 52),
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: Color(0xFFE64A35), width: 1.2)),
          filled: true,
          fillColor: Colors.white,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_gateState == GateState.locationUnavailable) {
      return _buildLocationRequiredScreen();
    }
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: _handlePop,
      child: ValueListenableBuilder<bool>(
        valueListenable: _searchVisibility,
        child: _buildMainScreen(),
        builder: (_, searchOpen, child) => TickerMode(
          enabled: !searchOpen,
          child: child!,
        ),
      ),
    );
  }

  Scaffold _buildLocationRequiredScreen() {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.location_on_outlined, size: 72, color: Colors.grey),
                const SizedBox(height: 16),
                const Text('Choose a delivery area to continue',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                const Text(
                  'Select your delivery area on the main home screen. '
                  'You can select an area even when ordering from abroad.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: () => Navigator.of(context)
                      .pushNamedAndRemoveUntil('/home', (route) => false),
                  child: const Text('Choose Area on Home'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _selectFoodTab(bool restaurants) {
    setState(() => _restaurantsTab = restaurants);
    if (_mainScrollController.hasClients) {
      _mainScrollController.jumpTo(0);
    }
  }

  void _openBottomProfile() {
    if (!requireLoginGlobal("Please login to access profile")) return;
    GlobalLoader.run(
      duration: const Duration(milliseconds: 1800),
      task: () async {
        if (!mounted) return;
        Navigator.push(context, MaterialPageRoute(
          builder: (_) => const ProfileScreen2(),
        ));
      },
    );
  }

  bool _openingMyOrders = false;

  Future<void> _openMyOrders() async {
    if (!mounted || _openingMyOrders) return;
    if (!requireLoginGlobal('Please login to view your orders')) return;
    _openingMyOrders = true;
    try {
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(builder: (_) => const MyOrdersScreen()),
      );
    } catch (error) {
      debugPrint('My Orders navigation failed: $error');
      if (mounted) _showSnackBar('Unable to open My Orders. Please try again.');
    } finally {
      _openingMyOrders = false;
    }
  }

  Widget _buildFoodBottomNavigation() {
    const labels = ['Food', 'Restaurants', 'My Orders', 'Profile'];
    const icons = [Icons.restaurant_menu_rounded, Icons.storefront_rounded,
      Icons.receipt_long_rounded, Icons.person_outline_rounded];
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
        child: Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: const Color(0xFF381421),
            borderRadius: BorderRadius.circular(20),
            boxShadow: const [BoxShadow(color: Colors.black26,
              blurRadius: 12, offset: Offset(0, 4))],
          ),
          child: Row(
            children: List.generate(4, (index) {
              final selected = index == (_restaurantsTab ? 1 : 0);
              final foreground = selected ? const Color(0xFFFFD68A)
                  : const Color(0xFFE5C9D1);
              return Expanded(
                child: Semantics(
                  button: true, selected: selected, label: labels[index],
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () {
                        if (index == 0) _selectFoodTab(false);
                        if (index == 1) _selectFoodTab(true);
                        if (index == 2) _openMyOrders();
                        if (index == 3) _openBottomProfile();
                      },
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
                        decoration: BoxDecoration(
                          color: selected ? const Color(0xFF742C40) : Colors.transparent,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          Icon(icons[index], color: foreground, size: 24),
                          const SizedBox(height: 4),
                          Text(labels[index], maxLines: 1, overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: foreground, fontSize: 11,
                              fontWeight: selected ? FontWeight.w700 : FontWeight.w500)),
                        ]),
                      ),
                    ),
                  ),
                ),
              );
            }),
          ),
        ),
      ),
    );
  }

  Widget _buildMainScreen() {
    return GestureDetector(
      onTap: () => FocusScope.of(context).unfocus(),
      child: Scaffold(
        backgroundColor: Colors.white,
        bottomNavigationBar: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ActiveOrderBottomBar(),
            _buildFoodBottomNavigation(),
          ],
        ),
        body: SafeArea(
          child: FoodFestiveEffects(child: Stack(
            children: [
              CustomScrollView(
                controller: _mainScrollController,
                slivers: [
                  if (!_restaurantsTab) ...[
                    SliverToBoxAdapter(child: _buildTopSection()),
                  ],
                  ...[
                    if (!_restaurantsTab && _currentPosition != null && _cachedRestaurants != null)
                      SliverToBoxAdapter(
                        child: FoodFavouritesSection(
                          position: _currentPosition!,
                          restaurants: _cachedRestaurants!,
                          cardBuilder: (context, recommendation) => _FoodCard(
                            key: ValueKey(recommendation.item.reference.path),
                            itemDoc: recommendation.item,
                            variants: recommendation.variants,
                            restaurantName: recommendation.restaurant.name,
                            restaurantRating: recommendation.restaurant.rating,
                            isSearchCard: false,
                            restaurantClosed: !recommendation.restaurant.open,
                            recommendationLabel: recommendation.label,
                          ),
                        ),
                      ),
                    if (!_restaurantsTab)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                          child: FoodPosterSection(
                            enabled: !_restaurantsTab,
                            onPosterTap: _openPromotionalPoster,
                          ),
                        ),
                      ),
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16.0),
                        child: _buildRestaurantHeading(),
                      ),
                    ),
                    _buildNearbyRestaurants(),
                  ],
                  const SliverToBoxAdapter(child: SizedBox(height: 80)),
                ],
              ),
              const Positioned(bottom: 0, left: 0, right: 0, child: CartBar()),
            ],
          )),
        ),
      ),
    );
  }

  Widget _buildTopSection() {
    return Container(
      decoration: const BoxDecoration(
        borderRadius: BorderRadius.only(
          bottomLeft: Radius.circular(24),
          bottomRight: Radius.circular(24),
        ),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF381421), Color(0xFF742C40)],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                IconButton(
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  icon: const Icon(Icons.arrow_back, color: Colors.white),
                  onPressed: () {
                    Navigator.of(context)
                        .pushNamedAndRemoveUntil('/home', (route) => false);
                  },
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Row(
                    children: [
                      const Icon(
                        Icons.location_on,
                        color: Colors.white,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          _currentLocation,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                            color: Colors.white,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            const FoodFestiveHeader(),
            const FoodFestiveGreeting(),
            _buildServiceTabs(),
            const SizedBox(height: 10),
            _buildSearchBar(),
            ...[
              const SizedBox(height: 10),
              FoodCategorySection(onCategoryTap: _openFoodCategory),
              const SizedBox(height: 4),
              _buildFoodQuickCards(),
              const SizedBox(height: 8),
            ],
          ],
        ),
      ),
    );
  }

  // Check the same admin-controlled service status as the main Home Screen.
  bool _openingServiceTab = false;

  Future<void> _openServiceTab(int index) async {
    if (!mounted || _openingServiceTab || (index != 1 && index != 2)) return;
    _openingServiceTab = true;
    final serviceKey = index == 1 ? 'instahub' : 'morning_orders';
    final serviceTitle = index == 1 ? 'Instahub' : 'Morning Orders';
    try {
      final snapshot = await FirebaseFirestore.instance
          .collection('app_settings')
          .doc('service_status')
          .get(const GetOptions(source: Source.server))
          .timeout(const Duration(seconds: 5));
      if (!mounted) return;
      if (snapshot.data()?[serviceKey] == false) {
        await showServiceComingSoonDialog(context, serviceTitle);
        return;
      }
      final Widget destination = index == 1
          ? const InstantOrderHomeScreen()
          : const MorningOrderHomeScreen();
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(builder: (_) => destination),
      );
    } catch (error) {
      debugPrint('Service navigation failed: $error');
      if (mounted) {
        _showSnackBar('Unable to check service availability. Please try again.');
      }
    } finally {
      _openingServiceTab = false;
    }
  }

  // Visual service selector.
  Widget _buildServiceTabs() {
    const labels = ['Food', 'InstaHub', 'Morning'];
    const icons = [Icons.lunch_dining_rounded, Icons.shopping_basket_rounded,
      Icons.wb_sunny_rounded];
    return SizedBox(
      height: 84,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: List.generate(labels.length, (index) {
          final selected = index == 0;
          return Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Semantics(
                selected: selected,
                label: labels[index],
                button: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _openServiceTab(index),
                  child: CustomPaint(
                  painter: _FoodServiceTabPainter(selected: selected),
                  child: SizedBox(
                    height: selected ? 84 : 78,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(icons[index], size: 30,
                          color: const [Color(0xFFFFC16B), Color(0xFF9DD7A2),
                            Color(0xFFFFD580)][index]),
                        const SizedBox(height: 6),
                        Text(labels[index], maxLines: 1,
                          style: TextStyle(fontSize: 13,
                            fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
                            color: selected ? Colors.white : const Color(0xFFE1BFC9))),
                      ],
                    ),
                  ),
                ),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }

  // Shared navigation guard for quick cards and promotional posters.
  bool _openingQuickCard = false;

  Future<void> _openFoodQuickCard(int index) async {
    if (!mounted || _openingQuickCard || _searchOpen ||
        _openingRestaurant || index < 0 || index > 4) return;
    _openingQuickCard = true;
    try {
      final position = _currentPosition;
      final Widget destination;
      switch (index) {
        case 1:
          destination = OfferScreen(title: 'Big Deals', offerTag: 'bigdeal');
          break;
        case 2:
          destination = const ComboScreen();
          break;
        default:
          destination = AllPopularFoodsScreen(
            userPosition: position,
            under199: index == 3,
            vegetarianOnly: index == 4,
          );
      }
      Future<void>? route;
      await GlobalLoader.run<void>(
        duration: const Duration(milliseconds: 2200),
        task: () async {
          if (!mounted) return;
          // Push immediately; do not await route dismissal inside the loader.
          route = Navigator.of(context).push<void>(MaterialPageRoute<void>(
            builder: (_) => destination,
          ));
        },
      );
      await route;
    } catch (error, stack) {
      debugPrint('Quick card navigation failed: $error');
      debugPrintStack(stackTrace: stack);
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(
          content: Text('Unable to open this section. Please try again.'),
        ));
      }
    } finally {
      _openingQuickCard = false;
    }
  }

  Future<void> _openPromotionalPoster(int index) async {
    if (!mounted || _openingQuickCard || _searchOpen || _restaurantsTab) return;
    switch (index) {
      case 0:
        await _openFoodQuickCard(2); // Combo Deals
        break;
      case 1:
        await _openFoodQuickCard(1); // Offer Screen
        break;
      case 2:
        _selectFoodTab(true); // Restaurants tab
        break;
    }
  }

  Widget _buildFoodQuickCards() {
    return FoodQuickCardsSection(
      enabled: !_restaurantsTab,
      onCardTap: _openFoodQuickCard,
    );
  }

  Widget _buildTwoImageOffers() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildSectionTitle('Special Offers'),
          const Row(children: [
            Expanded(
              child: _ShakingOfferCard(
                tag: 'bigdeal',
                imageAsset: 'assets/images/bigd1.jpeg',
                offerTitle: 'Big Deals',
              ),
            ),
            SizedBox(width: 10),
            Expanded(
              child: _ShakingOfferCard(
                tag: 'combo',
                imageAsset: 'assets/images/combod1.jpeg',
                offerTitle: 'Combo Deals',
              ),
            ),
          ]),
        ],
      ),
    );
  }

  Widget _buildRestaurantHeading() {
    return const Padding(
      padding: EdgeInsets.only(top: 20, bottom: 8),
      child: Row(children: [
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Explore Restaurants', style: TextStyle(fontSize: 23, fontWeight: FontWeight.w800, color: Color(0xFF381421), letterSpacing: -0.6)),
          SizedBox(height: 4),
          Text('Discover great food near you', style: TextStyle(fontSize: 12, color: Color(0xFF756970))),
        ])),
        Icon(Icons.restaurant_rounded, color: Color(0xFF742C40), size: 27),
      ]),
    );
  }

  Widget _buildSectionTitle(String title, {VoidCallback? onViewAll}) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 16, 0, 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: Color(0xFF1A1E43),
            ),
          ),
          if (onViewAll != null)
            TextButton(onPressed: onViewAll, child: const Text("View All")),
        ],
      ),
    );
  }

  void _openFoodCategory(String name) {
    GlobalLoader.run(
      duration: const Duration(milliseconds: 1800),
      task: () async {
        if (!mounted) return;
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => CategoryScreen(
              category: name == 'Al Faham'
                  ? 'alfaham'
                  : name.toLowerCase(),
            ),
          ),
        );
      },
    );
  }

  Future<void> _openNearbyRestaurant(String restaurantId) async {
    if (!mounted || _openingRestaurant || _currentPosition == null) return;
    _openingRestaurant = true;
    final position = _currentPosition;
    final navigation = Completer<void>();
    final timeout = Timer(const Duration(seconds: 15), () {
      if (!navigation.isCompleted) navigation.complete();
    });
    try {
      GlobalLoader.run(
        duration: const Duration(milliseconds: 1800),
        task: () async {
          if (navigation.isCompleted) return;
          timeout.cancel();
          if (!mounted) {
            navigation.complete();
            return;
          }
          try {
            final route = Navigator.push(context, MaterialPageRoute(
              builder: (_) => RestaurantMenuScreen(
                restaurantId: restaurantId,
                userPosition: position,
              ),
            ));
            unawaited(route.then<void>((_) {
              if (!navigation.isCompleted) navigation.complete();
            }, onError: (Object error, StackTrace stack) {
              if (!navigation.isCompleted) navigation.completeError(error, stack);
            }));
          } catch (error, stack) {
            if (!navigation.isCompleted) navigation.completeError(error, stack);
          }
        },
      );
      await navigation.future;
    } finally {
      timeout.cancel();
      _openingRestaurant = false;
    }
  }

  Widget _buildNearbyRestaurants() {
    final position = _currentPosition;
    final restaurants = _cachedRestaurants;
    if (position == null) {
      return const SliverToBoxAdapter(
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (restaurants == null) {
      return SliverToBoxAdapter(child: _restaurantLoadingOrError());
    }
    return FoodRestaurantSection(
      restaurants: restaurants,
      position: position,
      onRestaurantTap: _openNearbyRestaurant,
    );
  }

}

// ==========================================
// ==========================================
class _AnimatedPopularFoodsBanner extends StatefulWidget {
  const _AnimatedPopularFoodsBanner();

  @override
  State<_AnimatedPopularFoodsBanner> createState() =>
      _AnimatedPopularFoodsBannerState();
}

class _AnimatedPopularFoodsBannerState extends State<_AnimatedPopularFoodsBanner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animController;
  late final Animation<double> _scaleAnimation;
  late final Animation<double> _arrowOffsetAnimation;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat(reverse: true);

    _scaleAnimation = Tween<double>(begin: 1.0, end: 1.018).animate(
      CurvedAnimation(parent: _animController, curve: Curves.easeInOut),
    );

    _arrowOffsetAnimation = Tween<double>(begin: 0.0, end: 5.0).animate(
      CurvedAnimation(parent: _animController, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _animController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
      child: AnimatedBuilder(
        animation: _animController,
        builder: (context, child) {
          return Transform.scale(
            scale: _scaleAnimation.value,
            child: child,
          );
        },
        child: Container(
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [
                Color(0xFFB71C1C),
                Color(0xFFE53935),
                Color(0xFFD32F2F),
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(16),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFFD32F2F).withOpacity(0.38),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () {
                final pos = context
                    .findAncestorStateOfType<_FoodHomeScreenState>()
                    ?._currentPosition;
                GlobalLoader.run(
                  duration: const Duration(seconds: 2),
                  task: () async {
                    if (!context.mounted) return;
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => AllPopularFoodsScreen(
                          userPosition: pos,
                        ),
                      ),
                    );
                  },
                );
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(9),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.18),
                        shape: BoxShape.circle,
                      ),
                      child: const Text(
                        "",
                        style: TextStyle(fontSize: 22),
                      ),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                'Popular Foods',
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white,
                                  letterSpacing: 0.2,
                                ),
                              ),
                              SizedBox(width: 6),
                              Icon(Icons.stars_rounded, color: Color(0xFFFFD54F), size: 18),
                            ],
                          ),
                          SizedBox(height: 2),
                          Text(
                            'Explore best-selling dishes near you',
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.white70,
                              fontWeight: FontWeight.w400,
                            ),
                          ),
                        ],
                      ),
                    ),
                    AnimatedBuilder(
                      animation: _arrowOffsetAnimation,
                      builder: (context, _) {
                        return Transform.translate(
                          offset: Offset(_arrowOffsetAnimation.value, 0),
                          child: Container(
                            padding: const EdgeInsets.all(7),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(
                              Icons.arrow_forward_ios_rounded,
                              color: Color(0xFFB71C1C),
                              size: 14,
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ==========================================
// ==========================================
class AllPopularFoodsScreen extends StatefulWidget {
  final Position? userPosition;

  final bool under199;
  final bool vegetarianOnly;

  const AllPopularFoodsScreen({super.key, this.userPosition, this.under199 = false, this.vegetarianOnly = false});

  @override
  State<AllPopularFoodsScreen> createState() => _AllPopularFoodsScreenState();
}

class _AllPopularFoodsScreenState extends State<AllPopularFoodsScreen> {
  static const int _popularPageSize = 25;
  int _popularItemsLimit = 25;
  final ScrollController _popularFoodsScrollController = ScrollController();

  // Keep the same Firestore subscriptions while more cards are appended.
  // Recreating streams in build() temporarily removes the list and resets scroll.
  late final Stream<QuerySnapshot> _popularRestaurantsStream;
  late final Stream<QuerySnapshot> _popularMenuStream;

  @override
  void initState() {
    super.initState();
    _popularRestaurantsStream =
        FirebaseFirestore.instance.collection('restaurants').snapshots();
    final menu = FirebaseFirestore.instance.collectionGroup('menu');
    _popularMenuStream = (widget.under199 || widget.vegetarianOnly
        ? menu
        : menu.where('tags', arrayContains: 'pops')).snapshots();
  }


  @override
  void dispose() {
    _popularFoodsScrollController.dispose();
    super.dispose();
  }

  String _selectedPopularFilter = "All";
  String? _selectedCategoryFilter;

  final List<String> _popularFilters = [
    "All",
    "Veg",
    "Non-Veg",
    "Under Rs.150",
    "Top Rated",
    "Fast Delivery",
  ];

  final List<String> _categoryFilters = [
    "Mandi",
    "Arabian",
    "Al Faham",
    "Shawaya",
    "Indian",
    "Breakfast",
    "Veg Specials",
    "Seafoods",
    "Fried Chicken",
    "Biriyani",
    "Shawarma",
    "Burger",
    "Meals",
    "Parotta",
    "Cakes",
    "Dosa",
    "Snacks",
    "Momos",
    "Shake",
    "Icecream",
    "Juice",
    "Chinese",
    "Tea & Coffee",
    "Grills",
    "Desserts",
  ];

  double _calculateDistance(double lat1, double lon1, double lat2, double lon2) {
    return Geolocator.distanceBetween(lat1, lon1, lat2, lon2) / 1000;
  }

  int _calculateDeliveryTime(double distance, int prepTime) {
    return (distance * 4).round() + prepTime;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      // Use the same cart bar as the Food Home Screen.
      // It listens to CartProvider and shows View Cart when items are added.
      bottomNavigationBar: const CartBar(),
      appBar: AppBar(
        backgroundColor: const Color(0xFF1A1E43),
        title: Text(
          widget.under199 ? "Under \u20B9199" : widget.vegetarianOnly ? "Veg Foods" : "All Popular Foods",
          style: const TextStyle(color: Colors.white, fontSize: 18),
        ),
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      body: widget.userPosition == null
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(20),
                child: Text(
                  'Location is not ready. Please enable location to view nearby food items.',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : Column(
              children: [
                SizedBox(
                  height: 48,
                  child: ListView.builder(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 6,
                    ),
                    itemCount: _popularFilters.length,
                    itemBuilder: (context, index) {
                      final filter = _popularFilters[index];
                      final isSelected = _selectedPopularFilter == filter;
                      return Padding(
                        padding: const EdgeInsets.only(right: 8.0),
                        child: ChoiceChip(
                          label: Text(filter),
                          selected: isSelected,
                          selectedColor: const Color(0xFF1A1E43),
                          labelStyle: TextStyle(
                            color: isSelected
                                ? Colors.white
                                : const Color(0xFF1A1E43),
                            fontWeight: FontWeight.w600,
                            fontSize: 12.5,
                          ),
                          backgroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(24),
                            side: BorderSide(
                              color: isSelected
                                  ? const Color(0xFF1A1E43)
                                  : Colors.grey.shade300,
                              width: isSelected ? 1.5 : 1.0,
                            ),
                          ),
                          onSelected: (selected) {
                            setState(() {
                              _selectedPopularFilter = filter;
                            });
                          },
                        ),
                      );
                    },
                  ),
                ),
                SizedBox(
                  height: 48,
                  child: ListView.builder(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 6,
                    ),
                    itemCount: _categoryFilters.length,
                    itemBuilder: (context, index) {
                      final category = _categoryFilters[index];
                      final isSelected = _selectedCategoryFilter == category;
                      return Padding(
                        padding: const EdgeInsets.only(right: 8.0),
                        child: ChoiceChip(
                          label: Text(category),
                          selected: isSelected,
                          selectedColor: const Color(0xFF2E7D32),
                          labelStyle: TextStyle(
                            color: isSelected ? Colors.white : Colors.black87,
                            fontWeight: FontWeight.w600,
                            fontSize: 12.5,
                          ),
                          backgroundColor: Colors.grey.shade50,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(24),
                            side: BorderSide(
                              color: isSelected
                                  ? const Color(0xFF2E7D32)
                                  : Colors.grey.shade300,
                              width: isSelected ? 1.5 : 1.0,
                            ),
                          ),
                          onSelected: (selected) {
                            setState(() {
                              _selectedCategoryFilter =
                                  selected ? category : null;
                            });
                          },
                        ),
                      );
                    },
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: StreamBuilder<QuerySnapshot>(
                    stream: _popularRestaurantsStream,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState == ConnectionState.waiting) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
                        return const Center(child: Text('No restaurants available.'));
                      }

                      final nearbyRestaurants = snapshot.data!.docs.where((doc) {
                        final data = doc.data() as ItemMap;
                        final status = (data['status'] ?? 'open').toString().trim().toLowerCase();
                        final double lat = parseDouble(data['latitude']);
                        final double lon = parseDouble(data['longitude']);
                        final double distance = _calculateDistance(
                          widget.userPosition!.latitude,
                          widget.userPosition!.longitude,
                          lat,
                          lon,
                        );
                        return lat >= -90 && lat <= 90 && lon >= -180 && lon <= 180 && !(lat == 0 && lon == 0) && distance <= 10.0 && (status == 'open' || status == 'closed');
                      }).toList();

                      if (nearbyRestaurants.isEmpty) {
                        return const Center(
                          child: Text('No open restaurants within 10 km.'),
                        );
                      }

                      return StreamBuilder<QuerySnapshot>(
                        stream: _popularMenuStream,
                        builder: (context, popularSnap) {
                          if (popularSnap.hasError) return const Center(child: Text('Unable to load food items. Please try again.'));
                          if (popularSnap.connectionState == ConnectionState.waiting) {
                            return const Center(child: CircularProgressIndicator());
                          }

                          final allItems = popularSnap.data?.docs ?? <DocumentSnapshot>[];

                          final restaurantById = <String, ItemMap>{
                            for (final doc in nearbyRestaurants)
                              doc.id: doc.data() as ItemMap,
                          };

                          final enrichedItems = allItems
                              .where((itemDoc) => itemDoc.reference.parent.parent?.parent.path == 'restaurants' && restaurantById.containsKey(
                                  itemDoc.reference.parent.parent?.id))
                              .map((itemDoc) {
                            final resId = itemDoc.reference.parent.parent!.id;
                            final resData = restaurantById[resId]!;
                            final itemData = itemDoc.data() as ItemMap;
                            return <String, dynamic>{
                              'itemDoc': itemDoc,
                              'itemData': itemData,
                              'resId': resId,
                              'resName': resData['name'] ?? 'Unknown',
                              'restaurantClosed': (resData['status'] ?? 'open').toString().trim().toLowerCase() != 'open',
                              'resRating': parseDouble(
                                resData['rating'],
                                defaultValue: 4.0,
                              ),
                              'resLat': parseDouble(resData['latitude']),
                              'resLon': parseDouble(resData['longitude']),
                              'prepTime': parseInt(resData['prepTime']),
                              'category': (itemData['category'] ?? '')
                                  .toString()
                                  .toLowerCase(),
                              'name': (itemData['name'] ?? '')
                                  .toString()
                                  .toLowerCase(),
                              'tags': (itemData['tags'] as List?)
                                      ?.map((tag) => tag.toString().toLowerCase())
                                      .toList() ??
                                  <String>[],
                            };
                          }).toList();

                          final rawFilteredItems = enrichedItems.where((map) {
                            final itemData = map['itemData'] as ItemMap;
                            final price = parseDouble(itemData['price'], defaultValue: -1);
                            if (widget.under199 && !(price > 0 && price < 199)) return false;
                            if (widget.vegetarianOnly && itemData['isVeg'] != true) return false;
                            final isVeg = itemData['isVeg'] == true;
                            final category = map['category'] as String;
                            final name = map['name'] as String;
                            final tags = map['tags'] as List<String>;

                            bool matchesGeneral = true;
                            if (_selectedPopularFilter == "Veg") {
                              matchesGeneral = isVeg;
                            } else if (_selectedPopularFilter == "Non-Veg") {
                              matchesGeneral = !isVeg;
                            } else if (_selectedPopularFilter == "Under Rs.150") {
                              matchesGeneral = price <= 150;
                            } else if (_selectedPopularFilter == "Top Rated") {
                              matchesGeneral =
                                  (map['resRating'] as double) >= 4.0;
                            } else if (_selectedPopularFilter == "Fast Delivery") {
                              final dist = _calculateDistance(
                                widget.userPosition!.latitude,
                                widget.userPosition!.longitude,
                                map['resLat'],
                                map['resLon'],
                              );
                              final deliveryTime = _calculateDeliveryTime(
                                dist,
                                map['prepTime'],
                              );
                              matchesGeneral = deliveryTime <= 30;
                            }

                            bool matchesCategory = true;
                            if (_selectedCategoryFilter != null) {
                              final targetCat = _selectedCategoryFilter!.toLowerCase();
                              matchesCategory = category.contains(targetCat) ||
                                  name.contains(targetCat) ||
                                  tags.any((t) => t.contains(targetCat)) ||
                                  (targetCat == 'al faham' &&
                                      ('$category $name ${tags.join(' ')}')
                                          .contains('alfaham'));
                            }

                            return matchesGeneral && matchesCategory;
                          }).toList();

                          final filteredItems = _sortPopularFoods(rawFilteredItems);
                          // Group by restaurant and dish, then keep portion sizes together.
                          // The card must receive every variant; otherwise ADD skips the picker.
                          final popularGroups = _groupFoodDocs(
                            filteredItems.map((entry) => entry['itemDoc'] as DocumentSnapshot),
                          );
                          final popularDataByRestaurant = <String, ItemMap>{
                            for (final entry in filteredItems)
                              (entry['resId'] as String): entry,
                          };

                          if (popularGroups.isEmpty) {
                            return const Center(
                              child: Text("No items found matching filter."),
                            );
                          }

                          return ListView(
                            controller: _popularFoodsScrollController,
                            padding: const EdgeInsets.all(16),
                            children: [
                              GridView.builder(
                                shrinkWrap: true,
                                physics: const NeverScrollableScrollPhysics(),
                                gridDelegate:
                                    const SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: 2,
                                  mainAxisSpacing: 8,
                                  crossAxisSpacing: 8,
                                  mainAxisExtent: 268,
                                ),
                                itemCount: popularGroups.length < _popularItemsLimit
                                    ? popularGroups.length
                                    : _popularItemsLimit,
                                itemBuilder: (context, index) {
                                  final group = popularGroups[index];
                                  final itemDoc = group.first;
                                  final resId = itemDoc.reference.parent.parent?.id ?? '';
                                  final dataMap = popularDataByRestaurant[resId]!;

                                  return InkWell(
                                    onTap: () {
                                      GlobalLoader.run(
                                        duration: const Duration(milliseconds: 1800),
                                        task: () async {
                                          if (context.mounted) {
                                            Navigator.push(
                                              context,
                                              MaterialPageRoute(
                                                builder: (_) => RestaurantMenuScreen(
                                                  restaurantId: dataMap['resId'],
                                                  userPosition: widget.userPosition,
                                                ),
                                              ),
                                            );
                                          }
                                        },
                                      );
                                    },
                                    child: _FoodCard(
                                      key: ValueKey(itemDoc.id),
                                      itemDoc: itemDoc,
                                      variants: group,
                                      restaurantName: dataMap['resName'],
                                      restaurantRating: dataMap['resRating'],
                                      restaurantClosed: dataMap['restaurantClosed'] == true,
                                      isSearchCard: false,
                                    ),
                                  );
                                },
                              ),
                              if (_popularItemsLimit < popularGroups.length)
                                Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 20),
                                  child: Center(
                                    child: OutlinedButton(
                                      onPressed: () {
                                        setState(() {
                                          _popularItemsLimit += _popularPageSize;
                                        });
                                      },
                                      child: Text(widget.under199 || widget.vegetarianOnly ? "Load More Food Items" : "Load More Popular Items"),
                                    ),
                                  ),
                                ),
                            ],
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
    );
  }
}

class _ShakingOfferCard extends StatefulWidget {
  final String tag;
  final String imageAsset;
  final String offerTitle;
  const _ShakingOfferCard({
    required this.tag,
    required this.imageAsset,
    required this.offerTitle,
  });
  @override
  State<_ShakingOfferCard> createState() => _ShakingOfferCardState();
}

class _ShakingOfferCardState extends State<_ShakingOfferCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _pulse;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat();
    _pulse = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween<double>(begin: 1.0, end: 1.045)
            .chain(CurveTween(curve: Curves.easeOut)),
        weight: 14,
      ),
      TweenSequenceItem(
        tween: Tween<double>(begin: 1.045, end: 1.0)
            .chain(CurveTween(curve: Curves.easeIn)),
        weight: 18,
      ),
      TweenSequenceItem(tween: ConstantTween<double>(1.0), weight: 68),
    ]).animate(_controller);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _pulse,
        builder: (context, child) => Transform.scale(
          scale: reduceMotion ? 1.0 : _pulse.value,
          child: child,
        ),
        child: AspectRatio(
          aspectRatio: 1.777,
          child: Material(
            borderRadius: BorderRadius.circular(12),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () {
                if (widget.tag == 'bigdeal') {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => OfferScreen(
                        title: widget.offerTitle,
                        offerTag: 'bigdeal',
                      ),
                    ),
                  );
                } else {
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const ComboScreen()),
                  );
                }
              },
              child: Image.asset(
                widget.imageAsset,
                fit: BoxFit.cover,
                cacheWidth: 400,
                errorBuilder: (_, __, ___) => const Center(
                  child: Icon(Icons.local_offer_outlined),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ==========================================
// EXPANDABLE RED DESCRIPTION COMPONENT
// ==========================================
class _ExpandableItemDescription extends StatefulWidget {
  final String text;
  final String? itemName;
  final int maxLines;
  final bool openDialogOnMore;

  const _ExpandableItemDescription({
    required this.text,
    this.itemName,
    this.maxLines = 2,
    this.openDialogOnMore = false,
    Key? key,
  }) : super(key: key);

  @override
  State<_ExpandableItemDescription> createState() =>
      _ExpandableItemDescriptionState();
}

class _ExpandableItemDescriptionState extends State<_ExpandableItemDescription> {
  bool _isExpanded = false;

  void _showFullDescriptionModal(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      widget.itemName ?? "Description",
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF1A1E43),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    icon: const Icon(Icons.close, size: 20, color: Colors.grey),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              const Divider(height: 20),
              Text(
                widget.text,
                style: TextStyle(
                  fontSize: 13,
                  color: Colors.red.shade700,
                  height: 1.4,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 10),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.text.trim().isEmpty) return const SizedBox.shrink();

    return LayoutBuilder(
      builder: (context, constraints) {
        final textSpan = TextSpan(
          text: widget.text,
          style: TextStyle(
            fontSize: 10.5,
            color: Colors.red.shade700,
            height: 1.2,
            fontWeight: FontWeight.w500,
          ),
        );

        final textPainter = TextPainter(
          text: textSpan,
          maxLines: widget.maxLines,
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: constraints.maxWidth);

        final bool isOverflowing = textPainter.didExceedMaxLines;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              widget.text,
              style: TextStyle(
                fontSize: 10.5,
                color: Colors.red.shade700,
                height: 1.2,
                fontWeight: FontWeight.w500,
              ),
              maxLines: _isExpanded ? null : widget.maxLines,
              overflow: _isExpanded ? TextOverflow.visible : TextOverflow.ellipsis,
            ),
            if (isOverflowing) ...[
              const SizedBox(height: 2),
              InkWell(
                onTap: () {
                  if (widget.openDialogOnMore) {
                    _showFullDescriptionModal(context);
                  } else {
                    setState(() {
                      _isExpanded = !_isExpanded;
                    });
                  }
                },
                child: Text(
                  _isExpanded ? "View Less" : "View More",
                  style: const TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color: Colors.red,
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

// ==========================================
// FOOD CARD COMPONENT
// ==========================================
class _FoodCard extends StatefulWidget {
  final DocumentSnapshot itemDoc;
  final List<DocumentSnapshot>? variants;
  final String? restaurantName;
  final double? restaurantRating;
  final bool isSearchCard;
  final String? recommendationLabel;
  final bool restaurantClosed;

  const _FoodCard({
    required this.itemDoc,
    this.variants,
    this.restaurantName,
    this.restaurantRating,
    required this.isSearchCard,
    this.recommendationLabel,
    this.restaurantClosed = false,
    Key? key,
  }) : super(key: key);

  @override
  State<_FoodCard> createState() => _FoodCardState();
}

class _FoodCardState extends State<_FoodCard> {
  late ItemMap itemData;
  late String imageUrl;
  late bool isPopular;
  int quantity = 0;
  late final CartProvider _cardCart;
  List<DocumentSnapshot> get _options => _resolvedOptions ?? widget.variants ?? [widget.itemDoc];
  bool _pickerBusy = false;
  List<DocumentSnapshot>? _resolvedOptions;
  bool get _needsFavouriteLookup => widget.recommendationLabel != null &&
      (_options.length > 1 || _sizeToken.hasMatch((itemData['name'] ?? '').toString()) ||
       (itemData['groupName'] ?? '').toString().trim().isNotEmpty ||
       (itemData['sizeLabel'] ?? '').toString().trim().isNotEmpty || itemData['sizeOrder'] != null);
  bool get _hasOptions => _options.length > 1 || _needsFavouriteLookup;

  bool _isBigDeal(ItemMap data) {
    final tags = data['tags'];
    return tags is List && tags.any((tag) =>
        ['bigdeal', 'combo_deals', 'big_deal', 'combo_deal'].contains(tag.toString().trim().toLowerCase()));
  }

  bool get _isBigDealGroup => _options.any((doc) =>
      _isBigDeal(doc.data() as ItemMap));

  void _showBigDealLimit() {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.removeCurrentSnackBar();
    messenger.showSnackBar(
      const SnackBar(
        content: Text(
          'Special Offer Limit! Only 1 quantity of this Big Deal or Combo Deal item is allowed per order.',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        behavior: SnackBarBehavior.floating,
        duration: Duration(seconds: 3),
      ),
    );
  }

  int get _totalQuantity {
    final cart = Provider.of<CartProvider>(context, listen: false);
    return _options.fold<int>(0, (sum, doc) => sum + cart.getQuantity(doc.id));
  }
  bool get _anyAvailable => _options.any((doc) => _foodAvailable(doc.data() as ItemMap));
  double get _startingPrice {
    final prices = _options.where((doc) => _foodAvailable(doc.data() as ItemMap))
        .map((doc) => parseDouble((doc.data() as ItemMap)['price'])).toList();
    if (prices.isEmpty) {
      prices.addAll(_options.map((doc) => parseDouble((doc.data() as ItemMap)['price'])));
    }
    prices.sort();
    return prices.isEmpty ? 0 : prices.first;
  }

  @override
  void initState() {
    super.initState();
    itemData = widget.itemDoc.data() as ItemMap;
    imageUrl = itemData['imageUrl'] ?? 'https://via.placeholder.com/150';
    final tags = itemData['tags'] as List?;
    isPopular = tags?.contains('pops') ?? false;

    final cart = Provider.of<CartProvider>(context, listen: false);
    _cardCart = cart;
    cart.addListener(_updateQuantityFromCart);
    quantity = _options.fold<int>(0, (sum, doc) => sum + cart.getQuantity(doc.id));
  }

  @override
  void didUpdateWidget(covariant _FoodCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.itemDoc.reference.path != widget.itemDoc.reference.path ||
        !identical(oldWidget.variants, widget.variants)) _resolvedOptions = null;
    itemData = widget.itemDoc.data() as ItemMap;
    imageUrl = (itemData['imageUrl'] ?? '').toString();
    isPopular = (itemData['tags'] as List?)?.contains('pops') ?? false;
    quantity = _totalQuantity;
  }

  @override
  void dispose() {
    _cardCart.removeListener(_updateQuantityFromCart);
    super.dispose();
  }

  void _updateQuantityFromCart() {
    final cart = Provider.of<CartProvider>(context, listen: false);
    final newQuantity = _options.fold<int>(0, (sum, doc) => sum + cart.getQuantity(doc.id));
    if (newQuantity != quantity) {
      setState(() {
        quantity = newQuantity;
      });
    }
  }

  void _changeQuantity(int newQuantity) {
    if (widget.restaurantClosed) return;
    if (!requireLoginGlobal("Please login to add items to cart")) return;

    if (newQuantity < 0) return;

    // Show the offer-limit hint before any stock/availability early return.
    // This also covers the + control in All Popular Foods.
    if (_isBigDealGroup && newQuantity > 1) {
      _showBigDealLimit();
      return;
    }

    final int stockAvailable = parseInt(itemData['stock'], defaultValue: 0);
    if (!_foodAvailable(itemData)) return;

    if (newQuantity > stockAvailable) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text("Only $stockAvailable left in stock!"),
          duration: const Duration(seconds: 2),
        ),
      );
      return;
    }

    final cart = Provider.of<CartProvider>(context, listen: false);
    final itemId = widget.itemDoc.id;
    final restaurantId = widget.itemDoc.reference.parent.parent?.id ?? '';
    final price = parseDouble(itemData['price'], defaultValue: 0.0);

    if (newQuantity == 0) {
      cart.removeItem(itemId);
    } else {
      cart.updateItem(
        id: itemId,
        name: itemData['name'] ?? 'Unknown',
        price: price,
        restaurantId: restaurantId,
        image: imageUrl,
        qty: newQuantity,
        isInstaHub: (itemData['isInstaHub'] == true),
      );
    }
  }

  Future<void> _showSizePicker() async {
    if (_pickerBusy) return;
    _pickerBusy = true;
    try {
      await _openSizePicker();
    } finally {
      _pickerBusy = false;
    }
  }

  Future<void> _openSizePicker() async {
    if (widget.restaurantClosed) return;
    if (!requireLoginGlobal('Please login to add items to cart')) return;
    if (_isBigDealGroup && _totalQuantity >= 1) {
      _showBigDealLimit();
      return;
    }
    if (_needsFavouriteLookup) {
      final original = widget.itemDoc.reference.path;
      final group = _foodGroupName(itemData);
      final diet = itemData['isVeg'] == true;
      try {
        final snapshot = await widget.itemDoc.reference.parent
            .get(const GetOptions(source: Source.server))
            .timeout(const Duration(seconds: 8));
        if (!mounted || widget.itemDoc.reference.path != original || widget.restaurantClosed) return;
        final matches = <DocumentSnapshot>[];
        for (final doc in snapshot.docs) {
          final raw = doc.data();
          if (raw is! Map<String, dynamic>) continue;
          final portion = _sizeToken.hasMatch((raw['name'] ?? '').toString()) ||
              (raw['sizeLabel'] ?? '').toString().trim().isNotEmpty || raw['sizeOrder'] != null ||
              (raw['groupName'] ?? '').toString().trim().isNotEmpty;
          if (doc.reference.path == original || (portion && group.isNotEmpty &&
              _foodGroupName(raw) == group && (raw['isVeg'] == true) == diet)) {
            matches.add(doc);
          }
        }
        matches.sort((a, b) => _foodSizeOrder(a.data() as ItemMap)
            .compareTo(_foodSizeOrder(b.data() as ItemMap)));
        setState(() {
          _resolvedOptions = matches;
          quantity = _totalQuantity;
        });
      } catch (_) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Unable to load portion sizes. Please try again.')));
        return;
      }
    }
    final options = _options;
    int selected = options.indexWhere((doc) => _foodAvailable(doc.data() as ItemMap));
    if (selected < 0) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Currently unavailable')));
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, updateSheet) {
          final chosen = options[selected];
          final chosenData = chosen.data() as ItemMap;
          return SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(child: Container(width: 40, height: 4,
                    decoration: BoxDecoration(color: Colors.black12, borderRadius: BorderRadius.circular(4)))),
                  const SizedBox(height: 18),
                  Text(_foodGroupTitle(itemData), style: const TextStyle(
                    fontSize: 21, fontWeight: FontWeight.w800, color: Color(0xFF1A1E43))),
                  const SizedBox(height: 5),
                  const Text('Customise as per your taste', style: TextStyle(color: Colors.black54)),
                  const SizedBox(height: 20),
                  const Text('Choose quantity', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                  const SizedBox(height: 8),
                  ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheetContext).height * .46),
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: options.length,
                      itemBuilder: (_, index) {
                        final doc = options[index];
                        final data = doc.data() as ItemMap;
                        final available = _foodAvailable(data);
                        return RadioListTile<int>(
                          contentPadding: EdgeInsets.zero,
                          activeColor: const Color(0xFF218447),
                          title: Text(_foodSizeLabel(data), style: TextStyle(
                            fontWeight: FontWeight.w600, color: available ? Colors.black87 : Colors.grey)),
                          subtitle: Text(available ? '\u20B9${parseDouble(data['price']).toStringAsFixed(0)}'
                              : 'Sold out'),
                          value: index,
                          groupValue: selected,
                          onChanged: available ? (value) => updateSheet(() => selected = value!) : null,
                        );
                      },
                    ),
                  ),
                  const Divider(height: 22),
                  SizedBox(width: double.infinity, height: 50,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF218447),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                      onPressed: () {
                        final cart = Provider.of<CartProvider>(context, listen: false);
                        if (_isBigDealGroup && _totalQuantity >= 1) {
                          _showBigDealLimit();
                          return;
                        }
                        final stock = parseInt(chosenData['stock']);
                        if (cart.getQuantity(chosen.id) >= stock) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Selected portion is out of stock')));
                          return;
                        }
                        cart.addItem(
                          id: chosen.id,
                          name: (chosenData['name'] ?? _foodGroupTitle(itemData)).toString(),
                          price: parseDouble(chosenData['price']),
                          restaurantId: chosen.reference.parent.parent?.id ?? '',
                          image: (chosenData['imageUrl'] ?? imageUrl).toString(),
                          qty: 1,
                        );
                        Navigator.pop(sheetContext);
                      },
                      child: Text('Add ${_foodSizeLabel(chosenData)}  -  \u20B9${parseDouble(chosenData['price']).toStringAsFixed(0)}',
                        style: const TextStyle(fontWeight: FontWeight.w800)),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildQuantitySelector({bool large = false}) {
    if (!_anyAvailable) {
      return SizedBox(
        height: large ? 46 : 30,
        child: Center(
          child: Text(
            'SOLD OUT',
            style: TextStyle(
              color: Colors.red,
              fontSize: 11,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      );
    }
    if (widget.restaurantClosed) return const SizedBox(height: 46, child: Center(child: Text("RESTAURANT CLOSED", textAlign: TextAlign.center, style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.red))));
    if (_hasOptions) {
      return SizedBox(
        height: large ? 46 : 32,
        width: large ? double.infinity : null,
        child: OutlinedButton(
          onPressed: _showSizePicker,
          style: OutlinedButton.styleFrom(
            backgroundColor: large ? const Color(0xFF742C40) : null,
            foregroundColor: large ? Colors.white : const Color(0xFF218447),
            side: BorderSide(color: large ? const Color(0xFF742C40) : const Color(0xFF218447)),
            padding: const EdgeInsets.symmetric(horizontal: 8),
          ),
          child: Text(quantity > 0 ? 'ADD MORE ($quantity)' : 'ADD  +',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: large ? 14 : 11)),
        ),
      );
    }
    return quantity > 0
        ? Container(
            height: large ? 46 : 30,
            padding: const EdgeInsets.symmetric(horizontal: 4),
            decoration: BoxDecoration(
              color: large ? const Color(0xFF742C40) : const Color.fromARGB(255, 21, 101, 192),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: large ? MainAxisSize.max : MainAxisSize.min,
              children: [
                InkWell(
                  onTap: () => _changeQuantity(quantity - 1),
                  child: SizedBox(width: large ? 40 : 16, height: large ? 46 : 16, child: Icon(Icons.remove, size: large ? 24 : 16, color: Colors.white)),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Text(
                    '$quantity',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: large ? 16 : 12,
                      color: Colors.white,
                    ),
                  ),
                ),
                InkWell(
                  onTap: () {
                    if (_isBigDealGroup && _totalQuantity >= 1) {
                      _showBigDealLimit();
                    } else {
                      _changeQuantity(quantity + 1);
                    }
                  },
                  child: SizedBox(width: large ? 40 : 16, height: large ? 46 : 16, child: Icon(Icons.add, size: large ? 24 : 16, color: Colors.white)),
                ),
              ],
            ),
          )
        : ElevatedButton(
            onPressed: () => _changeQuantity(1),
            style: ElevatedButton.styleFrom(
              backgroundColor: large ? const Color(0xFF742C40) : const Color.fromARGB(255, 82, 11, 225),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              padding: EdgeInsets.zero,
              minimumSize: Size(double.infinity, large ? 46 : 30),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text(
              large ? 'ADD  +' : 'ADD',
              style: TextStyle(fontSize: large ? 15 : 11, fontWeight: FontWeight.bold),
            ),
          );
  }

  Widget _buildFavouriteCard() {
    final soldOut = !_anyAvailable;
    final name = _hasOptions ? _foodGroupTitle(itemData) : (itemData['name']?.toString() ?? 'N/A');
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFF0E5E8)),
        boxShadow: [BoxShadow(color: const Color(0xFF381421).withOpacity(.08), blurRadius: 8, offset: const Offset(0, 3))]),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Stack(children: [
          CachedNetworkImage(imageUrl: imageUrl, height: 118, width: double.infinity, fit: BoxFit.cover,
            memCacheWidth: 360, placeholder: (_, __) => Container(height: 118, color: const Color(0xFFF5EEF0)),
            errorWidget: (_, __, ___) => const SizedBox(height: 118, child: Center(child: Icon(Icons.fastfood)))),
          if (soldOut || widget.restaurantClosed) Positioned.fill(child: Container(color: Colors.black54,
            alignment: Alignment.center, child: Text(soldOut ? 'SOLD OUT' : 'RESTAURANT CLOSED', textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12)))),
        ]),
        Expanded(child: Padding(padding: const EdgeInsets.fromLTRB(9, 7, 9, 8), child: Column(
          crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
            Text(widget.restaurantName ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: Colors.black54)),
            Row(children: [Expanded(child: Text("${_hasOptions ? 'From ' : ''}\u20B9${_startingPrice.toStringAsFixed(0)}", maxLines: 1, overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 16, color: Color(0xFF381421), fontWeight: FontWeight.w800))),
              if (widget.restaurantRating != null) ...[const Icon(Icons.star_rounded, size: 14, color: Colors.orange), Text(widget.restaurantRating!.toStringAsFixed(1), style: const TextStyle(fontSize: 11))]]),
            const Spacer(),
            _buildQuantitySelector(large: true),
          ]))),
      ]),
    );
  }

  Widget _buildPopularFoodCard() {
    final bool isSoldOut = !_anyAvailable;
    final String? description = itemData['description']?.toString();
    final String itemName = _hasOptions ? _foodGroupTitle(itemData) : (itemData['name']?.toString() ?? 'N/A');

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF381421).withOpacity(0.09),
            blurRadius: 8,
            spreadRadius: 0,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: AbsorbPointer(
        absorbing: isSoldOut,
        child: Opacity(
          opacity: isSoldOut ? 0.7 : 1.0,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Stack(
                children: [
                  ClipRRect(
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(16),
                    ),
                    child: CachedNetworkImage(
                      imageUrl: imageUrl,
                      memCacheWidth: 300,
                      memCacheHeight: 240,
                      height: 112,
                      width: double.infinity,
                      fit: BoxFit.cover,
                      placeholder: (context, url) => Shimmer.fromColors(
                        baseColor: Colors.grey.shade300,
                        highlightColor: Colors.grey.shade100,
                        child: Container(color: Colors.white, height: 112),
                      ),
                      errorWidget: (context, url, error) => const SizedBox(
                        height: 112,
                        child: Center(child: Icon(Icons.fastfood)),
                      ),
                    ),
                  ),
                  if (isSoldOut)
                    Positioned.fill(
                      child: Container(
                        decoration: const BoxDecoration(
                          color: Colors.black45,
                          borderRadius: BorderRadius.vertical(
                            top: Radius.circular(16),
                          ),
                        ),
                        child: const Center(
                          child: Text(
                            "SOLD OUT",
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (widget.recommendationLabel != null && !isSoldOut)
                    Positioned(
                      top: 6, left: 6, right: 6,
                      child: Align(alignment: Alignment.centerLeft, child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                        decoration: BoxDecoration(color: const Color(0xFF742C40), borderRadius: BorderRadius.circular(8)),
                        child: Text(widget.recommendationLabel!, maxLines: 2, overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold)),
                      )),
                    ),
                  if (widget.recommendationLabel == null && isPopular && !isSoldOut)
                    Positioned(
                      top: 6,
                      left: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.orange,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: const Text(
                          "Popular",
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(9, 6, 9, 7),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            itemName,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (widget.restaurantName != null) ...[
                            Text(
                              widget.restaurantName!,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.bold,
                                color: Colors.black54,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Flexible(child: Text(
                                "${_hasOptions ? 'From ' : ''}\u20B9${_startingPrice.toStringAsFixed(0)}",
                                style: const TextStyle(
                                  fontSize: 15,
                                  color: Color(0xFF742C40),
                                  fontWeight: FontWeight.bold,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              )),
                              if (widget.restaurantRating != null)
                                Row(
                                  children: [
                                    const Icon(
                                      Icons.star,
                                      color: Colors.orange,
                                      size: 11,
                                    ),
                                    const SizedBox(width: 2),
                                    Text(
                                      widget.restaurantRating!.toStringAsFixed(1),
                                      style: const TextStyle(
                                        fontSize: 10,
                                        color: Colors.grey,
                                      ),
                                    ),
                                  ],
                                ),
                            ],
                          ),
                          if (description != null &&
                              description.trim().isNotEmpty) ...[
                            const SizedBox(height: 2),
                            _ExpandableItemDescription(
                              text: description.trim(),
                              itemName: itemName,
                              maxLines: 1,
                              openDialogOnMore: true,
                            ),
                          ],
                        ],
                      ),
                      _buildQuantitySelector(large: true),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSearchFoodCard() {
    final String? description = itemData['description']?.toString();
    final String itemName = _hasOptions ? _foodGroupTitle(itemData) : (itemData['name']?.toString() ?? 'N/A');

    return Container(
      padding: const EdgeInsets.all(8.0),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.grey.withOpacity(0.2),
            blurRadius: 4,
            spreadRadius: 2,
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: CachedNetworkImage(
              imageUrl: imageUrl,
              memCacheWidth: 200,
              memCacheHeight: 200,
              width: 80,
              height: 80,
              fit: BoxFit.cover,
              placeholder: (context, url) => Shimmer.fromColors(
                baseColor: Colors.grey.shade300,
                highlightColor: Colors.grey.shade100,
                child: Container(color: Colors.white, width: 80, height: 80),
              ),
              errorWidget: (context, url, error) =>
                  const Icon(Icons.fastfood, size: 60),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  itemName,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  "${_hasOptions ? 'From ' : ''}\u20B9${_startingPrice.toStringAsFixed(0)}",
                  style: const TextStyle(
                    fontSize: 13,
                    color: Colors.green,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  (itemData['isVeg'] == true) ? "Veg" : "Non-Veg",
                  style: TextStyle(
                    fontSize: 11,
                    color: (itemData['isVeg'] == true)
                        ? Colors.green
                        : Colors.red,
                  ),
                ),
                if (description != null && description.trim().isNotEmpty) ...[
                  const SizedBox(height: 4),
                  _ExpandableItemDescription(
                    text: description.trim(),
                    itemName: itemName,
                    maxLines: 2,
                    openDialogOnMore: false,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 90,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (widget.restaurantName != null)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        widget.restaurantName!,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: Colors.green.shade800,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.star,
                            color: Colors.orange,
                            size: 12,
                          ),
                          const SizedBox(width: 2),
                          Text(
                            widget.restaurantRating?.toStringAsFixed(1) ??
                                'N/A',
                            style: const TextStyle(
                              fontSize: 11,
                              color: Colors.grey,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                const SizedBox(height: 10),
                _buildQuantitySelector(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.isSearchCard) {
      return _buildSearchFoodCard();
    } else {
      return widget.recommendationLabel != null ? _buildFavouriteCard() : _buildPopularFoodCard();
    }
  }
}

// ==========================================
// RESTAURANT CARD WITH AUTO-ROTATING MENU IMAGES
// ==========================================
class _FoodServiceTabPainter extends CustomPainter {
  final bool selected;
  const _FoodServiceTabPainter({required this.selected});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final path = Path()
      ..moveTo(0, h)
      ..quadraticBezierTo(w * .07, h, w * .10, h - 15)
      ..lineTo(w * .18, 15)
      ..quadraticBezierTo(w * .20, 1, w * .34, 1)
      ..lineTo(w * .66, 1)
      ..quadraticBezierTo(w * .80, 1, w * .82, 15)
      ..lineTo(w * .90, h - 15)
      ..quadraticBezierTo(w * .93, h, w, h);
    canvas.drawPath(path, Paint()..color = selected
      ? const Color(0xFF742C40) : const Color(0xFF49202D));
    canvas.drawPath(path, Paint()
      ..color = selected ? const Color(0xFFD5A2B0) : const Color(0x33FFFFFF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1);
  }

  @override
  bool shouldRepaint(covariant _FoodServiceTabPainter oldDelegate) =>
      oldDelegate.selected != selected;
}
