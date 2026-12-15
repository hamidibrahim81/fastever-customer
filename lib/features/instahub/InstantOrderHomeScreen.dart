import 'dart:math' as math;
import 'package:geolocator/geolocator.dart';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'dart:async';
import 'package:fastevergo_v1/features/profile/profile_screen2.dart';
//  IMPORT GLOBAL AUTH GUARD
import 'package:fastevergo_v1/utils/auth_guards.dart';
//  IMPORT NOTIFICATION SCREEN FOR NAVIGATION
import 'package:fastevergo_v1/features/notification/NotificationScreen.dart';
//  IMPORT GLOBAL LOADER
import 'package:fastevergo_v1/features/loading/global_loader.dart';
// CORRECTED INSTAHUB IMPORTS
import 'instahub_cart_provider.dart';
import '../food/food_home_screen.dart';
import 'instahub_cart_bar.dart';
import 'package:fastevergo_v1/features/instahub/MorningOrderHomeScreen.dart';
import 'request/request_item_list_screen.dart';
import 'package:lottie/lottie.dart';
import 'package:carousel_slider/carousel_slider.dart';
import 'instahubhomescreen/quickcards/instahub_quick_cards_section.dart';

part 'instahubhomescreen/explore/instahub_explore_animation.dart';
part 'instahubhomescreen/festive/instahub_festive_effects.dart';
part 'instahubhomescreen/explore/instahub_all_products_screen.dart';
part 'instahubhomescreen/data/instahub_product_model.dart';
part 'instahubhomescreen/data/instahub_product_cache.dart';
part 'instahubhomescreen/data/instahub_product_repository.dart';
part 'instahubhomescreen/sections/instahub_best_offers_section.dart';
part 'instahubhomescreen/sections/instahub_top_selling_section.dart';
part 'instahubhomescreen/sections/instahub_category_section.dart';

class InstantOrderHomeScreen extends StatefulWidget {
  final Position? selectedPosition;
  final String? selectedLocationName;
  const InstantOrderHomeScreen({super.key, this.selectedPosition, this.selectedLocationName});

  @override
  State<InstantOrderHomeScreen> createState() => _InstantOrderHomeScreenState();
}

class _InstantOrderHomeScreenState extends State<InstantOrderHomeScreen> {
  final ValueNotifier<int> _catalogRevision = ValueNotifier<int>(0);
  void _notifyCatalog() { _catalogRevision.value++; }
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  final ScrollController _scrollController = ScrollController();
  String _searchQuery = '';
  DateTime? _lastPressed;

  List<QueryDocumentSnapshot<Map<String, dynamic>>> _shops = [];
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _shopSub;
  final Map<String, StreamSubscription<QuerySnapshot<Map<String, dynamic>>>> _menus = {};
  final Map<String, List<DocumentSnapshot<Map<String, dynamic>>>> _menuCache = {};
  final Set<String> _pending = {};
  final Set<String> _failed = {};
  bool _loadingShops = true;
  String? _shopError;
  String? _itemError;
  String? _selectedShop;
  int _shopLimit = 10;
  int _productLimit = 25;
  Timer? _searchDebounce;

  double? _distance(Map<String, dynamic> data) {
    final p = widget.selectedPosition;
    final lat = double.tryParse('${data['latitude']}');
    final lng = double.tryParse('${data['longitude']}');
    if (p == null || lat == null || lng == null || !lat.isFinite || !lng.isFinite || lat.abs() > 90 || lng.abs() > 180) return null;
    return Geolocator.distanceBetween(p.latitude, p.longitude, lat, lng) / 1000;
  }
  bool _open(Map<String, dynamic> d) => d['active'] != false && (d['status'] == null || '${d['status']}'.trim().isEmpty ? d['isOpen'] == true : '${d['status']}'.trim().toLowerCase() == 'open');
  bool _visible(Map<String, dynamic> d) {
    final distance = _distance(d);
    return d['active'] != false && '${d['status']}'.trim().toLowerCase() != 'off' && (widget.selectedPosition == null || (distance != null && distance <= 10));
  }
  final _indexedRepository = _InstaHubProductRepository();
  bool _catalogRequested = false;
  void _ensureCatalog() {
    if (_catalogRequested || !mounted) return;
    _catalogRequested = true;
    setState(_refreshMenus);
  }
  void _refreshMenus() {
    if (!_catalogRequested) { _isLoadingItems = false; return; }
    final ids = _shops.where((s) => _visible(s.data()) && _open(s.data())).map((s) => s.id).toSet();
    for (final id in _menus.keys.toList()) {
      if (!ids.contains(id)) {
        _menus.remove(id)?.cancel();
        _menuCache.remove(id); _pending.remove(id); _failed.remove(id);
      }
    }
    for (final id in ids) {
      if (_menus.containsKey(id)) continue;
      _pending.add(id);
      _menus[id] = FirebaseFirestore.instance.collection('instahubstores').doc(id).collection('menu').snapshots().listen((snap) {
        if (!mounted || !_menus.containsKey(id)) return;
        setState(() { _menuCache[id] = snap.docs; _pending.remove(id); _failed.remove(id); _syncMenus(); });
      }, onError: (Object e) {
        if (!mounted || !_menus.containsKey(id)) return;
        setState(() { _pending.remove(id); _failed.add(id); _syncMenus(); });
      });
    }
    _syncMenus();
  }
  final Map<String, List<Map<String, dynamic>>> _sectionCache = {};
  void _syncMenus() {
    _sectionCache.clear();
    _cachedDocs = _menuCache.values.expand((v) => v).toList();
    _isLoadingItems = _pending.isNotEmpty;
    _itemError = _failed.isEmpty ? null : 'Unable to load some shop menus';
    _notifyCatalog();
  }
  void _listenData() {
    _shopSub?.cancel();
    for (final sub in _menus.values) { sub.cancel(); }
    _sectionCache.clear();
    _menus.clear(); _menuCache.clear(); _pending.clear(); _failed.clear();
    setState(() { _cachedDocs = []; _loadingShops = true; _isLoadingItems = true; _shopError = null; _itemError = null; });
    _notifyCatalog();
    _shopSub = FirebaseFirestore.instance.collection('instahubstores').snapshots().listen((snap) {
      if (!mounted) return;
      setState(() { _shops = snap.docs; _loadingShops = false; _shopError = null; _refreshMenus(); });
    }, onError: (Object e) { if (mounted) setState(() { _loadingShops = false; _isLoadingItems = false; _shopError = 'Unable to load shops'; _notifyCatalog(); }); });
  }
  @override
  void didUpdateWidget(covariant InstantOrderHomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedPosition != widget.selectedPosition) _refreshMenus();
  }
  Map<String, dynamic> _product(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data() ?? {};
    final shop = doc.reference.parent.parent!.id;
    return {...d, 'id': doc.id, 'shopId': shop, 'image': d['imageUrl'] ?? d['image'] ?? d['remoteImageUrl'] ?? '', 'name': d['name'] ?? d['productName'] ?? ''};
  }
  List<String> _tags(Map<String, dynamic> d) => [if (d['tags'] is List) ...List.from(d['tags']).map((e) => e.toString()), if (d['tag'] is List) ...List.from(d['tag']).map((e) => e.toString())];
  bool _eligibleProduct(Map<String, dynamic> d) {
    final id = '${d['shopId'] ?? ''}';
    if (_selectedShop != null && id != _selectedShop) return false;
    return _shops.any((shop) => shop.id == id && _visible(shop.data()) && _open(shop.data()));
  }
  void _selectFilter(String tag) => setState(() { _selectedFilterTag = tag; _productLimit = 25; _shopLimit = 10; });
  void _leaveShop() => setState(() { _selectedShop = null; _selectedFilterTag = 'all'; _productLimit = 25; });
  bool _matchesTag(Map<String, dynamic> d, String tag) {
    final tags = _tags(d);
    if (tag == 'under99' || tag == 'under299') {
      final price = _number(_displayVariant(d)['selling_price']);
      return price > 0 && price < (tag == 'under99' ? 99 : 299);
    }
    return tag == 'all' || tag == 'all_products' || (tag != 'best_offer' && tag != 'top_sell' && (tags.contains(tag) || d['category'] == tag)) ||
      (tag == 'top_sell' && tags.contains('tpsg')) ||
      (tag == 'best_offer' && tags.contains('btor'));
  }


  // Selected filter: 'all', 'top_sell', 'best_offer', or a specific category tag
  String _selectedFilterTag = 'all';

  // Live product cache; pagination is local.
  List<DocumentSnapshot<Map<String, dynamic>>> _cachedDocs = [];
  bool _isLoadingItems = true;


  // Slate-navy top background container
  static const Color _headerBgColor = Color(0xFFA52535);
  static const Color _accentColor = Color(0xFFF5E2B6);
  static const Color _bgColor = Color(0xFFFFFBF3);

  final List<Map<String, dynamic>> categories = [
    {
      "name": "Fruits & Vegetables",
      "image": "assets/icons/fv.jpeg",
      "tag": "fv",
    },
    {"name": "Dairy & Eggs", "image": "assets/icons/de.jpeg", "tag": "de"},
    {"name": "Meat & Seafood", "image": "assets/icons/ms.jpeg", "tag": "ms"},
    {"name": "Grocery & Staples", "image": "assets/icons/gs.jpeg", "tag": "gs"},
    {"name": "Bakery & Snacks", "image": "assets/icons/bs.jpeg", "tag": "bs"},
    {"name": "Beverages", "image": "assets/icons/b.jpeg", "tag": "b"},
    {
      "name": "Household Essentials",
      "image": "assets/icons/he.jpeg",
      "tag": "he",
    },
    {"name": "Baby & Kids", "image": "assets/icons/bk.jpeg", "tag": "bk"},
    {"name": "Pet Care", "image": "assets/icons/pc.jpeg", "tag": "pc"},
  ];

  @override
  void initState() {
    super.initState();
    _searchController.addListener(_onSearchChanged);
    _listenData();
  }

  @override
  void dispose() {
    _searchController.removeListener(_onSearchChanged);
    _searchController.dispose();
    _searchFocusNode.dispose();
    _scrollController.dispose();
    _shopSub?.cancel();
    for (final sub in _menus.values) { sub.cancel(); }
    _searchDebounce?.cancel();
    _catalogRevision.dispose();
    super.dispose();
  }

  void _onSearchChanged() {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 350), () {
      if (mounted && _searchController.text.trim().isNotEmpty) _ensureCatalog();
      if (mounted) setState(() { _searchQuery = _searchController.text.trim().toLowerCase(); _productLimit = 25; _shopLimit = 10; });
    });
  }

  void _handlePop(bool didPop, dynamic result) {
    if (didPop) return;
    if (_searchQuery.isNotEmpty) {
      setState(() {
        _searchController.clear();
        _searchQuery = "";
      });
      return;
    }
    if (_selectedFilterTag != 'all') { setState(() { _selectedShop = null; _selectedFilterTag = 'all'; _productLimit = 25; }); return; }
    const duration = Duration(milliseconds: 2000);
    final now = DateTime.now();
    if (_lastPressed == null || now.difference(_lastPressed!) > duration) {
      _lastPressed = now;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            "Press back again to return to home",
            style: GoogleFonts.inter(),
          ),
          backgroundColor: Colors.black,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      );
    } else {
      GlobalLoader.run(
        duration: const Duration(milliseconds: 1800),
        task: () async {
          if (!mounted) return;
          Navigator.of(
            context,
          ).pushNamedAndRemoveUntil('/home', (route) => false);
        },
      );
    }
  }

  List<DocumentSnapshot<Map<String, dynamic>>> _getFilteredCachedDocs() {
    final docs = _cachedDocs.where((doc) {
      final d = _product(doc);
      return _eligibleProduct(d) && _matchesTag(d, _selectedFilterTag);
    }).toList();
    docs.sort((a,b) { final x = a.data()!; final y = b.data()!; final stock = (_stock(y)>0 ? 1:0).compareTo(_stock(x)>0 ? 1:0); return stock != 0 ? stock : '${x['name']}'.compareTo('${y['name']}'); });
    return docs;
  }

  bool _navigating = false;
  Future<void> _openPage(Widget page) async {
    if (!mounted || _navigating) return;
    _ensureCatalog();
    _navigating = true;
    FocusScope.of(context).unfocus();
    try {
      await GlobalLoader.run(duration: const Duration(milliseconds: 2200), task: () async {
        if (!mounted) return;
        unawaited(Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => page)));
      });
    } finally { _navigating = false; }
  }

  Future<void> _openQuickCard(int index) async {
    if (!mounted || index < 0 || index > 4) return;
    const filters = ['all', 'best_offer', 'top_sell', 'under99', 'under299'];
    const titles = ['Categories', 'Offer Zone', 'Top Selling', 'Under \u20B999', 'Under \u20B9299'];
    await _openPage(_InstaHubQuickBrowseScreen(
      source: this, title: titles[index], filter: filters[index],
      categoriesOnly: index == 0,
    ));
  }

  Widget _serviceSelector() {
    const labels = ['Food', 'InstaHub', 'Morning'];
    const icons = [Icons.lunch_dining_rounded, Icons.shopping_basket_rounded,
      Icons.wb_sunny_rounded];
    return SizedBox(
      height: 84,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: List.generate(labels.length, (index) {
          final selected = index == 1;
          return Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Semantics(
                selected: selected,
                label: labels[index],
                button: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () { if (index == 0) { _openPage(FoodHomeScreen(selectedPosition: widget.selectedPosition, selectedLocationName: widget.selectedLocationName)); } else if (index == 2) { _openPage(const MorningOrderHomeScreen()); } },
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
                            color: selected ? Colors.white : const Color(0xFFE2EAF5))),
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

  Widget _header() {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: const BoxDecoration(
        borderRadius: BorderRadius.only(
          bottomLeft: Radius.circular(24),
          bottomRight: Radius.circular(24),
        ),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF103D32), Color(0xFF205345)],
        ),
      ),
      child: Stack(children: [
        const Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: _FestiveSnowPainter()))),
        Padding(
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
                          widget.selectedLocationName ?? 'Choose delivery area',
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
            _serviceSelector(),
            const SizedBox(height: 10),
            _buildSearchBar(),
            const SizedBox(height: 8),
            if (_searchQuery.isEmpty && _selectedFilterTag == 'all') ...[
              InstaHubExploreAnimation(onTap: () => _openPage(InstaHubAllProductsScreen(source: this))),
              InstaHubQuickCardsSection(
                onCardTap: _openQuickCard,
                assetDirectory: 'assets/images',
              ),
            ],
            const SizedBox(height: 8),
          ],
        ),
      ),
      ]),
    );
  }

  void _returnToInstaHub() {
    _searchDebounce?.cancel();
    _searchController.clear();
    _searchDebounce?.cancel();
    FocusScope.of(context).unfocus();
    setState(() { _searchQuery = ''; _selectedShop = null; _selectedFilterTag = 'all'; _productLimit = 25; });
    if (_scrollController.hasClients) _scrollController.jumpTo(0);
  }

  bool _cartSheetOpen = false;
  Future<void> _openBottomCart() async {
    if (!mounted || _cartSheetOpen || _navigating) return;
    FocusScope.of(context).unfocus();
    _cartSheetOpen = true;
    try {
      await showModalBottomSheet<void>(context: context, builder: (context) => SafeArea(
        child: Padding(padding: const EdgeInsets.all(16), child: Consumer<InstahubCartProvider>(
          builder: (context, cart, _) => Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('InstaHub Cart', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            const SizedBox(height: 16),
            if (cart.isNotEmpty) const InstahubCartBar() else const Padding(
              padding: EdgeInsets.all(20), child: Text('Your cart is empty')),
          ]),
        )),
      ));
    } finally { _cartSheetOpen = false; }
  }

  Widget _buildInstaHubBottomNavigation() {
    const labels = ['InstaHub', 'Cart', 'Profile'];
    const icons = [Icons.shopping_basket_rounded,
      Icons.shopping_cart_outlined, Icons.person_outline_rounded];
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
        child: Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: const Color(0xFF103D32),
            borderRadius: BorderRadius.circular(20),
            boxShadow: const [BoxShadow(color: Colors.black26,
              blurRadius: 12, offset: Offset(0, 4))],
          ),
          child: Row(
            children: List.generate(3, (index) {
              final selected = index == 0;
              final foreground = selected ? const Color(0xFFFFD68A)
                  : const Color(0xFFF5E2B6);
              return Expanded(
                child: Semantics(
                  button: true, selected: selected, label: labels[index],
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () {
                        if (index == 0) _returnToInstaHub();
                        if (index == 1) _openBottomCart();
                        if (index == 2 && requireLoginGlobal("Please login to access profile")) {
                          _openPage(const ProfileScreen2());
                        }
                      },
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
                        decoration: BoxDecoration(
                          color: selected ? const Color(0xFF205345) : Colors.transparent,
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

  Widget _shopStrip() {
    final shops = _shops.where((s) => _visible(s.data())).toList();
    if (shops.isEmpty) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Padding(padding: EdgeInsets.fromLTRB(16,20,16,10), child: Text('Shop by store', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800))),
      SizedBox(height: 108, child: ListView.separated(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), itemCount: shops.length, separatorBuilder: (_, __) => const SizedBox(width: 10), itemBuilder: (_, i) {
        final shop = shops[i]; final d = shop.data(); final open = _open(d);
        return SizedBox(width: 152, child: Material(color: Colors.white, borderRadius: BorderRadius.circular(18), child: InkWell(borderRadius: BorderRadius.circular(18), onTap: open ? () { setState(() { _selectedShop = shop.id; _selectedFilterTag = 'all_products'; _productLimit = 25; }); } : null, child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Icon(Icons.storefront_rounded, color: _headerBgColor), const SizedBox(height: 6), Text('${d['name'] ?? 'Local store'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800)),
          Text(open ? 'Browse products' : 'Currently closed', style: TextStyle(fontSize: 11, color: open ? _headerBgColor : Colors.red.shade700)),
        ])))));
      })),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final home = _searchQuery.isEmpty && _selectedFilterTag == 'all';
    return PopScope(canPop: false, onPopInvokedWithResult: _handlePop, child: Scaffold(
      backgroundColor: _bgColor,
      bottomNavigationBar: _buildInstaHubBottomNavigation(),
      body: SafeArea(child: Stack(children: [CustomScrollView(controller: _scrollController, slivers: [
        SliverToBoxAdapter(child: _header()),
        if (home) ...[
          const SliverToBoxAdapter(child: _InstaHubAds()),
          SliverToBoxAdapter(child: _BestOffersSection(source: this)),
          SliverToBoxAdapter(child: _TopSellingSection(source: this)),
          if (_loadingShops || _isLoadingItems) const SliverToBoxAdapter(child: LinearProgressIndicator(color: _headerBgColor)),
          if (_shopError != null || _itemError != null) SliverToBoxAdapter(child: TextButton(onPressed: _listenData, child: const Text('Unable to load all products - Retry'))),
          SliverList(delegate: SliverChildBuilderDelegate((_, i) => _IndexedCategorySection(key: ValueKey(categories[i]['tag']), source: this, title: categories[i]['name'].toString(), tag: categories[i]['tag'].toString()), childCount: categories.length)),
        ] else ...[
          SliverToBoxAdapter(child: Row(children: [TextButton.icon(onPressed: () { _searchController.clear(); setState(() { _searchQuery = ''; _selectedShop = null; _selectedFilterTag = 'all'; _productLimit = 25; }); }, icon: const Icon(Icons.arrow_back), label: const Text('All products')), Expanded(child: Text(_searchQuery.isNotEmpty ? 'Search results' : _categoryTitle(_selectedFilterTag), style: const TextStyle(fontWeight: FontWeight.bold)))])),
          ..._productSlivers(),
        ],
        const SliverToBoxAdapter(child: SizedBox(height: 130)),
      ]), const Positioned.fill(child: _InstaHubFestiveEffects()), _buildFloatingCartBar(), const Positioned(left: 0, right: 0, bottom: 0, child: _ChristmasBottomAnimation())]))));
  }

  String _categoryTitle(String tag) => tag == 'best_offer' ? 'Best Offers' : tag == 'top_sell' ? 'Top Selling' : categories.firstWhere((c) => c['tag'] == tag, orElse: () => {'name': 'All Products'})['name'].toString();
  void _browse(String tag) {
    _ensureCatalog();
    setState(() { _selectedFilterTag = tag; _productLimit = 25; });
    if (_scrollController.hasClients) _scrollController.jumpTo(0);
  }
  Widget _categoryTile(Map<String, dynamic> c, {bool large = false}) {
    const colors = [Color(0xFFFFE8D4), Color(0xFFFFF0C9), Color(0xFFFBE2DF), Color(0xFFF0E7FD), Color(0xFFFFE5C5), Color(0xFFE5EFFB), Color(0xFFE8F0E1), Color(0xFFFCE6F0), Color(0xFFEDE9DF)];
    final index = categories.indexOf(c);
    return Material(color: colors[index < 0 ? 0 : index], borderRadius: BorderRadius.circular(18), clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: () => _browse(c['tag'].toString()), child: Padding(padding: const EdgeInsets.all(10), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(c['name'].toString(), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: large ? 17 : 12, fontWeight: FontWeight.w800, color: const Color(0xFF242424))),
        const SizedBox(height: 5), Expanded(child: Align(alignment: Alignment.bottomRight, child: ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.asset(c['image'].toString(), cacheWidth: 360, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const Icon(Icons.shopping_basket_outlined, size: 40))))),
      ]))));
  }
  Widget _categoryStrip() => Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Column(children: [
    SizedBox(height: 190, child: Row(children: [Expanded(flex: 5, child: _categoryTile(categories[0], large: true)), const SizedBox(width: 10), Expanded(flex: 4, child: Column(children: [Expanded(child: _categoryTile(categories[1])), const SizedBox(height: 10), Expanded(child: _categoryTile(categories[2]))]))])),
    const SizedBox(height: 10),
    for (int start = 3; start < categories.length; start += 3) ...[
      SizedBox(height: 120, child: Row(children: [for (int i = start; i < start + 3 && i < categories.length; i++) ...[if (i > start) const SizedBox(width: 10), Expanded(child: _categoryTile(categories[i]))]])),
      const SizedBox(height: 10),
    ],
  ]));
  Widget _renderSection(String title, String tag, List<Map<String,dynamic>> items) {
    if (items.isEmpty) return const SizedBox.shrink();
    final rows = tag == 'best_offer' || tag == 'top_sell' || items.length == 1 ? 1 : 2;
    return Column(children: [
      Padding(padding: const EdgeInsets.fromLTRB(16,20,12,8), child: Row(children: [
        Expanded(child: Text(title, style: GoogleFonts.inter(fontSize: 20, fontWeight: FontWeight.w800))),
        TextButton(onPressed: () => _openPage(_InstaHubQuickBrowseScreen(source: this, title: title, filter: tag, categoriesOnly: false)), child: const Text('See All >')),
      ])),
      SizedBox(height: rows * 260.0 + (rows - 1) * 10.0,
        child: GridView.builder(scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          addAutomaticKeepAlives: false,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: rows, mainAxisExtent: 144, mainAxisSpacing: 10, crossAxisSpacing: 10),
          itemCount: items.length,
          itemBuilder: (_, i) => _HomeItemCard(key: ValueKey("${items[i]['shopId']}/${items[i]['id']}"), item: items[i]),
        )),
    ]);
  }

  List<Widget> _productSlivers() {
    final query = _searchQuery.trim().toLowerCase();
    final docs = query.isEmpty ? _getFilteredCachedDocs() : _cachedDocs.where((doc) {
      final d = _product(doc);
      return _eligibleProduct(d) && "${d['name']} ${d['category']} ${d['weight']} ${_tags(d).join(' ')}".toLowerCase().contains(query);
    }).toList();
    if (query.isNotEmpty) docs.sort((a,b) => (_stock(_product(b)) > 0 ? 1 : 0).compareTo(_stock(_product(a)) > 0 ? 1 : 0));
    if (docs.isEmpty) return [SliverToBoxAdapter(child: SizedBox(height: 180, child: Center(child: _loadingShops || _isLoadingItems ? const CircularProgressIndicator(color: _headerBgColor) : _shopError != null || _itemError != null ? TextButton(onPressed: _listenData, child: const Text('Retry loading products')) : const Text('No products found'))))];
    return [SliverPadding(padding: const EdgeInsets.all(16), sliver: SliverGrid(delegate: SliverChildBuilderDelegate((context, i) => _HomeItemCard(key: ValueKey(docs[i].reference.path), item: _product(docs[i])), childCount: docs.length < _productLimit ? docs.length : _productLimit), gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 200, mainAxisExtent: 260, crossAxisSpacing: 10, mainAxisSpacing: 10))),
      if (docs.length > _productLimit) SliverToBoxAdapter(child: Center(child: OutlinedButton(onPressed: () => setState(() => _productLimit += 25), child: const Text('Load More Products'))))];
  }

  Widget _buildMorningBanner() {
    return Row(
      children: [
        _buildQuickActionCard(
          title: "Morning",
          subtitle: "Delivery",
          icon: Icons.wb_sunny_rounded,
          colors: [const Color(0xFF175746), const Color(0xFF36836A)],
          onTap: () {
            GlobalLoader.run(
              duration: const Duration(milliseconds: 1800),
              task: () async {
                if (!mounted) return;
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const MorningOrderHomeScreen(),
                  ),
                );
              },
            );
          },
        ),
        const SizedBox(width: 16),
        _buildQuickActionCard(
          title: "Request",
          subtitle: "Any Item",
          icon: Icons.shopping_basket_rounded,
          colors: [const Color(0xFFA52535), const Color(0xFFC63C42)],
          onTap: () {
            if (!requireLoginGlobal("Please login to request items")) return;
            GlobalLoader.run(
              duration: const Duration(milliseconds: 1800),
              task: () async {
                if (!mounted) return;
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const RequestItemListScreen(),
                  ),
                );
              },
            );
          },
        ),
      ],
    );
  }

  Widget _buildQuickActionCard({
    required String title,
    required String subtitle,
    required IconData icon,
    required List<Color> colors,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          height: 116,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: colors,
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(22),
            boxShadow: [
              BoxShadow(
                color: colors.first.withOpacity(0.3),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: Colors.white, size: 24),
              const Spacer(),
              Text(
                title,
                style: GoogleFonts.inter(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                subtitle,
                style: GoogleFonts.montserrat(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.w900,
                  height: 1,
                ),
              ),
            ],
          ),
        ),
      ),
    );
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
        controller: _searchController,
        focusNode: _searchFocusNode,
        autofocus: false,
        textInputAction: TextInputAction.search,
        cursorColor: const Color(0xFFA52535),
        style: const TextStyle(fontSize: 15, color: Color(0xFF1A1E43), fontWeight: FontWeight.w500),
        decoration: InputDecoration(
          hintText: 'Search for "Groceries"',
          hintStyle: const TextStyle(fontSize: 14, color: Color(0xFF777780), fontWeight: FontWeight.w400),
          prefixIcon: const Icon(Icons.search_rounded, color: Color(0xFFA52535), size: 26),
          suffixIcon: _searchQuery.isNotEmpty ? IconButton(onPressed: () { _searchController.clear(); setState(() => _searchQuery = ''); }, icon: const Icon(Icons.clear_rounded)) : null,
          prefixIconConstraints: const BoxConstraints(minWidth: 52, minHeight: 52),
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: Color(0xFFA52535), width: 1.2)),
          filled: true,
          fillColor: Colors.white,
        ),
      ),
    );
  }

  Widget _buildFloatingCartBar() {
    return Consumer<InstahubCartProvider>(
      builder: (context, cart, _) => AnimatedPositioned(
        duration: const Duration(milliseconds: 600),
        curve: Curves.elasticOut,
        bottom: cart.isNotEmpty ? 24 : -120,
        left: 16,
        right: 16,
        child: const InstahubCartBar(),
      ),
    );
  }
}

double _number(dynamic v) { final n = double.tryParse('$v'); return n != null && n.isFinite && n >= 0 ? n : 0; }
List<Map<String, dynamic>> _variants(Map<String, dynamic> item) {
  final raw = item['variants'];
  if (raw is List && raw.isNotEmpty) {
    return raw.whereType<Map>().map((v) => Map<String, dynamic>.from(v)).toList();
  }
  return [{'id': '', 'label': item['weight'] ?? 'Standard', 'mrp': item['mrp'] ?? item['price'], 'selling_price': item['selling_price'] ?? item['offerPrice'] ?? item['offerSalePrice'] ?? item['price'] ?? item['mrp'], 'stock': item['stock'] ?? item['stockLevels'], 'available': item['available']}];
}
int _variantStock(Map<String, dynamic> v) => v['available'] == false || _number(v['selling_price']) <= 0 ? 0 : _number(v['stock']).toInt();
int _stock(Map<String, dynamic> item) => item['available'] == false ? 0 : _variants(item).fold<int>(0, (sum, v) => sum + _variantStock(v));
Map<String, dynamic> _displayVariant(Map<String, dynamic> item) {
  final variants = _variants(item);
  final available = variants.where((v) => _variantStock(v) > 0).toList();
  final list = available.isEmpty ? variants : available;
  list.sort((a,b) => _number(a['selling_price']).compareTo(_number(b['selling_price'])));
  return list.isEmpty ? {} : list.first;
}
String _label(Map<String, dynamic> v) => '${v['label'] ?? '${v['amount'] ?? ''} ${v['unit'] ?? ''}'}'.trim();
String _cartId(Map<String, dynamic> item, Map<String, dynamic> v) => '${item['shopId']}/${item['id']}${(v['id'] ?? '').toString().isEmpty ? '' : '/${v['id']}'}';
class _ProductAdd extends StatelessWidget {
  final Map<String, dynamic> item;
  const _ProductAdd({required this.item});
  @override
  Widget build(BuildContext context) {
    final variants = _variants(item);
    if (_stock(item) == 0) return const Text('OUT OF STOCK', style: TextStyle(color: Colors.red, fontSize: 11));
    if (item['variants'] is! List || (item['variants'] as List).isEmpty) return _VariantCounter(item: item, variant: variants.first);
    return Consumer<InstahubCartProvider>(builder: (context, cart, _) {
      final qty = variants.fold<int>(0, (sum, v) => sum + (cart.getItem(_cartId(item,v))?.quantity ?? 0));
      return SizedBox(height: 40, width: double.infinity, child: ElevatedButton(style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFA52535), foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(horizontal: 4)), onPressed: () {
        if (!requireLoginGlobal('Please login to add items')) return;
        showModalBottomSheet<void>(context: context, isScrollControlled: true, builder: (context) => SafeArea(child: Padding(padding: const EdgeInsets.all(16), child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [Text('${item['name']}', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)), const Text('Choose weight or size'), const SizedBox(height: 12), Flexible(child: ListView(shrinkWrap: true, children: variants.map((v) => ListTile(title: Text(_label(v)), subtitle: Text('\u20B9${_number(v['selling_price']).toStringAsFixed(2)}  |  Stock: ${_variantStock(v)}'), trailing: SizedBox(width: 110, child: _variantStock(v) == 0 ? const Text('Unavailable') : _VariantCounter(item: item, variant: v)))).toList())), const SizedBox(height: 8), SizedBox(width: double.infinity, child: ElevatedButton(onPressed: () => Navigator.pop(context), child: const Text('Done')))]))));
      }, child: Text(qty > 0 ? '$qty added - Sizes' : 'ADD / Sizes', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold))));
    });
  }
}
class _VariantCounter extends StatelessWidget {
  final Map<String, dynamic> item, variant;
  const _VariantCounter({required this.item, required this.variant});
  @override
  Widget build(BuildContext context) => Consumer<InstahubCartProvider>(builder: (context, cart, _) {
    final id = _cartId(item, variant);
    final qty = cart.getItem(id)?.quantity ?? 0;
    void update(int n) {
      if (n <= 0) { cart.removeItem(id); return; }
      if (n > qty && (!requireLoginGlobal('Please login to add items') || n > _variantStock(variant))) {
        if (n > _variantStock(variant)) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Available stock limit reached')));
        return;
      }
      cart.updateItem(id: id, name: '${item['name']}${_label(variant) == 'Standard' ? '' : ' (${_label(variant)})'}', price: _number(variant['selling_price']), restaurantId: '${item['shopId']}', image: '${item['image'] ?? ''}', quantity: n);
    }
    return _JumboQuantitySelector(quantity: qty, onAdd: () => update(qty+1), onRemove: () => cart.removeItem(id), onUpdate: update);
  });
}

class _HomeItemCard extends StatelessWidget {
  final Map<String, dynamic> item;
  final bool isBigDeal;

  const _HomeItemCard({super.key, required this.item, this.isBigDeal = false});

  @override
  Widget build(BuildContext context) {
    final rawMrp = _displayVariant(item)["mrp"] ?? 0;
    final rawOffer =
        _displayVariant(item)["selling_price"] ?? 0;

    final double mrp = rawMrp is num
        ? rawMrp.toDouble()
        : double.tryParse(rawMrp.toString()) ?? 0.0;
    final double sellingPrice = rawOffer is num
        ? rawOffer.toDouble()
        : double.tryParse(rawOffer.toString()) ?? mrp;

    final bool hasDiscount = mrp > sellingPrice && sellingPrice > 0;
    final int discountPercent = hasDiscount
        ? (((mrp - sellingPrice) / mrp) * 100).round()
        : 0;


    

    return Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFFE9E2D4)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.04),
                blurRadius: 8,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Stack(
                  children: [
                    Container(
                      margin: const EdgeInsets.all(8),
                      width: double.infinity,
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFF9ED),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(16),
                        child: CachedNetworkImage(
                            imageUrl: '${item['image'] ?? item['remoteImageUrl'] ?? ''}',
                            memCacheWidth: 480,
                            fit: BoxFit.contain,
                            width: double.infinity,
                            height: double.infinity,
                            placeholder: (_, __) =>
                                Container(color: Colors.grey.shade100),
                            errorWidget: (context, url, error) => const Center(
                              child: Icon(
                                Icons.image_not_supported_outlined,
                                color: Colors.grey,
                              ),
                            ),
                        ),
                      ),
                    ),
                    if (hasDiscount)
                      Positioned(
                        top: 14,
                        left: 14,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF5E2B6),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            "$discountPercent% OFF",
                            style: GoogleFonts.montserrat(
                              fontSize: 9,
                              fontWeight: FontWeight.w900,
                              color: Colors.black87,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      (item['name'] ?? item['productName'] ?? '').toString(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                        height: 1.2,
                      ),
                    ),
                    Text(_label(_displayVariant(item)), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10, color: Colors.grey)),
                    const SizedBox(height: 4),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text(
                          "${_variants(item).length > 1 ? 'From ' : ''}\u20B9${sellingPrice.toStringAsFixed(sellingPrice % 1 == 0 ? 0 : 2)}",
                          style: GoogleFonts.montserrat(
                            fontWeight: FontWeight.w900,
                            fontSize: 16,
                            color: const Color(0xFF121212),
                          ),
                        ),
                        if (hasDiscount) ...[
                          const SizedBox(width: 6),
                          Text(
                            "\u20B9${mrp.toStringAsFixed(mrp % 1 == 0 ? 0 : 2)}",
                            style: GoogleFonts.inter(
                              decoration: TextDecoration.lineThrough,
                              fontSize: 11,
                              color: Colors.grey.shade500,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 8),
                    _ProductAdd(item: item),
                  ],
                ),
              ),
            ],
          ),
        );
  }
}

class _JumboQuantitySelector extends StatelessWidget {
  final int quantity;
  final VoidCallback onAdd;
  final VoidCallback onRemove;
  final Function(int) onUpdate;

  const _JumboQuantitySelector({
    required this.quantity,
    required this.onAdd,
    required this.onRemove,
    required this.onUpdate,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 250),
      child: quantity == 0
          ? InkWell(
              key: const ValueKey('add_btn'),
              onTap: onAdd,
              borderRadius: BorderRadius.circular(12),
              child: Container(
                width: double.infinity,
                height: 40,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFFA52535), Color(0xFFC63C42)],
                  ),
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.orange.withOpacity(0.25),
                      blurRadius: 6,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: Center(
                  child: Text(
                    "ADD",
                    style: GoogleFonts.montserrat(
                      color: Colors.white,
                      fontWeight: FontWeight.w900,
                      fontSize: 13,
                    ),
                  ),
                ),
              ),
            )
          : Container(
              key: const ValueKey('counter_btn'),
              height: 40,
              decoration: BoxDecoration(
                color: const Color(0xFF1A1A1A),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: InkWell(
                      onTap: () =>
                          quantity > 1 ? onUpdate(quantity - 1) : onRemove(),
                      child: const Center(
                        child: Icon(
                          Icons.remove_rounded,
                          color: Colors.white,
                          size: 20,
                        ),
                      ),
                    ),
                  ),
                  Text(
                    '$quantity',
                    style: GoogleFonts.montserrat(
                      color: Colors.white,
                      fontWeight: FontWeight.w900,
                      fontSize: 15,
                    ),
                  ),
                  Expanded(
                    child: InkWell(
                      onTap: onAdd,
                      child: const Center(
                        child: Icon(
                          Icons.add_rounded,
                          color: Colors.white,
                          size: 20,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}

class _SearchAddButton extends StatelessWidget {
  final Map<String, dynamic> item;
  const _SearchAddButton({required this.item});
  @override
  Widget build(BuildContext context) => _ProductAdd(item: item);
}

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
      ? const Color(0xFFA52535) : const Color(0xFF205345));
    canvas.drawPath(path, Paint()
      ..color = selected ? const Color(0xFFF4D58A) : const Color(0xFF548477)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1);
  }

  @override
  bool shouldRepaint(covariant _FoodServiceTabPainter oldDelegate) =>
      oldDelegate.selected != selected;
}

// Static festive decoration: no additional animation controller or asset.
class _FestiveSnowPainter extends CustomPainter {
  const _FestiveSnowPainter();
  @override
  void paint(Canvas canvas, Size size) {
    final random = math.Random(25);
    final paint = Paint()..color = Colors.white.withOpacity(.18);
    for (var i = 0; i < 65; i++) {
      final x = random.nextDouble() * size.width;
      final y = random.nextDouble() * size.height;
      canvas.drawCircle(Offset(x, y), 1 + random.nextDouble() * 1.6, paint);
    }
  }
  @override
  bool shouldRepaint(covariant _FestiveSnowPainter oldDelegate) => false;
}


// Quick-card destinations reuse the live catalog and existing cart widgets.
class _InstaHubQuickBrowseScreen extends StatefulWidget {
  final _InstantOrderHomeScreenState source;
  final String title, filter;
  final bool categoriesOnly;
  const _InstaHubQuickBrowseScreen({required this.source, required this.title,
    required this.filter, required this.categoriesOnly});
  @override
  State<_InstaHubQuickBrowseScreen> createState() => _InstaHubQuickBrowseScreenState();
}

class _InstaHubQuickBrowseScreenState extends State<_InstaHubQuickBrowseScreen> {
  String? _category;
  String _query = '';
  int _limit = 25;
  Timer? _debounce;
  @override
  void dispose() { _debounce?.cancel(); super.dispose(); }
  @override
  Widget build(BuildContext context) {
    final source = widget.source;
    final chooseCategory = widget.categoriesOnly && _category == null;
    return Scaffold(
      backgroundColor: const Color(0xFFFFFBF3),
      appBar: AppBar(backgroundColor: const Color(0xFF103D32), foregroundColor: Colors.white,
        title: Text(widget.title),
        leading: BackButton(onPressed: () {
          if (widget.categoriesOnly && _category != null) {
            _debounce?.cancel();
            setState(() { _category = null; _query = ''; _limit = 25; });
          } else { Navigator.of(context).pop(); }
        })),
      body: SafeArea(child: Stack(children: [
        ValueListenableBuilder<int>(valueListenable: source._catalogRevision,
          builder: (context, revision, child) {
            if (chooseCategory) {
              return GridView.builder(padding: const EdgeInsets.fromLTRB(16,16,16,130),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, crossAxisSpacing: 10, mainAxisSpacing: 10, mainAxisExtent: 145),
                itemCount: source.categories.length,
                itemBuilder: (context, i) {
                  final c = source.categories[i];
                  return Card(color: const [Color(0xFFE4F2D9), Color(0xFFF8EBCF), Color(0xFFF9DEDB), Color(0xFFF3E6CD), Color(0xFFFBE7CF), Color(0xFFDFECE7), Color(0xFFE2EAF7), Color(0xFFF4E1EE), Color(0xFFE8E4D7)][i % 9], elevation: 0, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)), clipBehavior: Clip.antiAlias, child: InkWell(onTap: () => setState(() { _category = '${c['tag']}'; _limit = 25; }),
                    child: Column(children: [Expanded(child: Image.asset('${c['image']}', fit: BoxFit.contain, cacheWidth: 300, errorBuilder: (_, __, ___) => const Icon(Icons.category))),
                      Padding(padding: const EdgeInsets.all(8), child: Text('${c['name']}', textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.bold)))])));
                });
            }
            final ids = source._shops.where((s) => source._visible(s.data()) && source._open(s.data())).map((s) => s.id).toSet();
            final items = source._cachedDocs.map(source._product).where((p) => ids.contains(p['shopId']) && source._matchesTag(p, widget.filter) && source._matchesTag(p, _category ?? 'all') && '${p['name']} ${p['category']} ${source._tags(p).join(' ')}'.toLowerCase().contains(_query)).toList();
            items.sort((a,b) { final stock = (_stock(b)>0 ? 1:0).compareTo(_stock(a)>0 ? 1:0); return stock != 0 ? stock : '${a['name']}'.compareTo('${b['name']}'); });
            return CustomScrollView(key: ValueKey(_category), slivers: [
              SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.all(16), child: TextField(onChanged: (value) { _debounce?.cancel(); _debounce = Timer(const Duration(milliseconds:350), () { if (mounted) setState(() { _query = value.trim().toLowerCase(); _limit = 25; }); }); }, decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search products', border: OutlineInputBorder())))),
              if (source._loadingShops || source._isLoadingItems) const SliverToBoxAdapter(child: LinearProgressIndicator()),
              if (source._shopError != null || source._itemError != null) SliverToBoxAdapter(child: TextButton(onPressed: source._listenData, child: const Text('Retry loading products'))),
              if (items.isEmpty && !source._loadingShops && !source._isLoadingItems) const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.all(32), child: Center(child: Text('No products found')))),
              SliverPadding(padding: const EdgeInsets.symmetric(horizontal: 16), sliver: SliverGrid(gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, mainAxisExtent: 270, crossAxisSpacing: 10, mainAxisSpacing: 10), delegate: SliverChildBuilderDelegate((_, i) => _HomeItemCard(key: ValueKey("${items[i]['shopId']}/${items[i]['id']}"), item: items[i]), childCount: math.min(_limit, items.length)))),
              if (items.length > _limit) SliverToBoxAdapter(child: Center(child: OutlinedButton(onPressed: () => setState(() => _limit += 25), child: const Text('Load More Products')))),
              const SliverToBoxAdapter(child: SizedBox(height: 130)),
            ]);
          }),
        source._buildFloatingCartBar(),
      ])),
    );
  }
}

// Reuses the existing carousel_slider dependency. No additional package needed.
class _InstaHubAds extends StatefulWidget {
  const _InstaHubAds();
  @override
  State<_InstaHubAds> createState() => _InstaHubAdsState();
}
class _InstaHubAdsState extends State<_InstaHubAds> with WidgetsBindingObserver {
  bool _active = true;
  int _index = 0;
  static const _assets = ['assets/images/iad1.jpeg', 'assets/images/iad2.jpeg', 'assets/images/iad3.jpeg'];
  @override
  void initState() { super.initState(); WidgetsBinding.instance.addObserver(this); }
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (mounted) setState(() => _active = state == AppLifecycleState.resumed);
  }
  @override
  void dispose() { WidgetsBinding.instance.removeObserver(this); super.dispose(); }
  @override
  Widget build(BuildContext context) {
    final animate = _active && TickerMode.of(context) && !MediaQuery.of(context).disableAnimations;
    return Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 8), child: Column(children: [
      ClipRRect(borderRadius: BorderRadius.circular(16), child: CarouselSlider.builder(
        itemCount: _assets.length,
        options: CarouselOptions(aspectRatio: 1074 / 330, viewportFraction: 1,
          autoPlay: animate, enableInfiniteScroll: true,
          autoPlayInterval: const Duration(seconds: 2), autoPlayAnimationDuration: const Duration(milliseconds: 800),
          autoPlayCurve: Curves.easeInOutCubic, onPageChanged: (index, reason) { if (mounted) setState(() => _index = index); }),
        itemBuilder: (context, index, realIndex) => RepaintBoundary(child: SizedBox.expand(child: Image.asset(_assets[index], fit: BoxFit.cover, cacheWidth: 1074,
          errorBuilder: (_, __, ___) => const ColoredBox(color: Color(0xFF103D32), child: Center(child: Text('Festive Favourites', style: TextStyle(color: Color(0xFFF4D58A), fontWeight: FontWeight.bold))))))),
      )),
      const SizedBox(height: 8),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: List.generate(3, (i) => AnimatedContainer(duration: const Duration(milliseconds: 180), margin: const EdgeInsets.symmetric(horizontal: 3), width: i == _index ? 16 : 6, height: 6, decoration: BoxDecoration(color: i == _index ? const Color(0xFF103D32) : const Color(0xFFD6CBB7), borderRadius: BorderRadius.circular(6))))),
    ]));
  }
}
