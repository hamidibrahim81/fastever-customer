import 'dart:async';
import 'package:flutter/foundation.dart' show mapEquals;
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:geolocator/geolocator.dart';
import 'package:geocoding/geocoding.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:shimmer/shimmer.dart';

// IMPORT GLOBAL AUTH GUARD
import 'package:fastevergo_v1/utils/auth_guards.dart';

// IMPORT GLOBAL LOADER
import 'package:fastevergo_v1/features/loading/global_loader.dart';

import '../food/food_home_screen.dart';
import '../food/foodhomescreen/loading/food_home_transition.dart';
import '../food/track_order_screen.dart'; // Adjust only if your tracking file has a different name.
import '../food/combo_screen.dart';
import '../food/offer_screen.dart';
import '../instahub/InstantOrderHomeScreen.dart';
import '../instahub/MorningOrderHomeScreen.dart';
import '../auth/login_screen.dart';
import '../home_services/home_services_screen.dart';
import '../laundry/LaundryServiceForm.dart';
import '../car_wash/CarWashingCentresScreen.dart';
import '../book_time/book_time_screens.dart';
import '../takearide/takeridescreen.dart';
import '../pharmacy/pharmacy_order_screen.dart';
import '../lab_test/labs_list_screen.dart';
import '../profile/profile_screen2.dart';
import '../cake/cake_screen.dart';

part 'home_support/widgets/quick_services_section.dart';
part 'home_support/widgets/other_services_card.dart';
part 'home_support/widgets/explore_services_section.dart';
part 'home_support/widgets/home_location_loader.dart';
part 'home_support/widgets/active_order_tracking_bar.dart';
part 'home_support/widgets/home_offer_banner.dart';
part 'home_support/widgets/home_combo_banner.dart';
part 'home_support/widgets/home_festive_effects.dart';
part 'home_support/controllers/home_location_controller.dart';
part 'home_support/controllers/home_controller.dart';
part 'home_support/services/home_notification_service.dart';
part 'home_support/services/home_firebase_service.dart';
part 'home_support/services/home_cache_service.dart';
part 'home_support/widgets/home_bottom_navigation.dart';
part 'home_support/widgets/home_header.dart';

final RouteObserver<PageRoute> routeObserver = RouteObserver<PageRoute>();

// Shared Coming Soon UI for unavailable services.
// Firestore service_status values remain unchanged: false means unavailable.
Future<void> showServiceComingSoonDialog(
  BuildContext context,
  String serviceTitle,
) {
  final title = serviceTitle.trim().isEmpty
      ? 'This service'
      : serviceTitle.trim();
  return showDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (dialogContext) => Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 390),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(28),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.15),
              blurRadius: 32,
              offset: const Offset(0, 12),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(20, 25, 20, 23),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFFFFD65A), Color(0xFFFFB800)],
                  ),
                ),
                child: Column(
                  children: [
                    Container(
                      width: 80,
                      height: 80,
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.9),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.rocket_launch_rounded,
                        color: Color(0xFF171717),
                        size: 40,
                      ),
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'COMING SOON',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Color(0xFF171717),
                        fontWeight: FontWeight.w900,
                        fontSize: 23,
                        letterSpacing: 1.5,
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 23, 24, 25),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Color(0xFF111827),
                        fontSize: 21,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 11),
                    Text(
                      'Something exciting is on the way! '
                      '$title will be available on FASTever soon. '
                      'Stay tuned for a faster, easier experience.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Color(0xFF64748B),
                        fontSize: 14,
                        height: 1.55,
                      ),
                    ),
                    const SizedBox(height: 23),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton(
                        onPressed: () => Navigator.of(dialogContext).pop(),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF111827),
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: const Text(
                          'Got it!',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

// ----------------------------------------------------------------------
// Premium Color Palette Tokens
// ----------------------------------------------------------------------
class AppColors {
  static const Color primary = Color(0xFF111827); // Deep Premium Slate/Black
  static const Color accent = Color(0xFFFF4D6D); // Vibrant Modern Pink/Red
  static const Color background = Color(
    0xFFE6EFEE,
  ); // Soft Mist Teal Background
  static const Color cardBg = Colors.white; // Card Surfaces
  static const Color success = Color(0xFF16A34A); // Trust Green
  static const Color offer = Color(0xFFF97316); // High-conversion Orange
  static const Color textDark = Color(0xFF1F2937); // Deep Text Accent
  static const Color textLight = Color(0xFF6B7280); // Secondary Subtitles
}

double parseDouble(dynamic value, {double defaultValue = 0.0}) {
  if (value is String) return double.tryParse(value) ?? defaultValue;
  if (value is num) return value.toDouble();
  return defaultValue;
}

class _ServiceLocation {
  final String name;
  final double latitude;
  final double longitude;
  final double radiusKm;

  _ServiceLocation({
    required this.name,
    required this.latitude,
    required this.longitude,
    required this.radiusKm,
  });
}

enum GateState { loading, locationOffOrDenied, outOfArea, allowed }

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>?
  _statusSubscription;
  StreamSubscription<String>? _tokenSubscription;

  GateState _gateState = GateState.loading;
  String _currentLocation = "Detecting Location Node...";
  bool _isLoadingLocation = true;
  Position? _currentPosition;
  StreamSubscription<Position>? _positionStreamSubscription;
  List<_ServiceLocation> _serviceLocations = [];
  bool _serviceLocationsLoaded = false;
  bool _gateInitializing = false;
  // A manually chosen service area is intentional (including remote orders).
  // GPS updates must never silently override it.
  bool _manualAreaSelected = false;
  int _locationGeneration = 0;
  bool _serviceAreaLoadFailed = false;
  int _geocodeRequestId = 0;
  Map<String, dynamic> _serviceStatuses = {};

  final ScrollController _homeScrollController = ScrollController();

  DateTime? _lastBackPressedAt;
  bool _exitDialogOpen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initGate();
    _setupTokenListener();
    _subscribeToTopics();
    _listenToServiceStatuses();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _positionStreamSubscription?.cancel();
    _statusSubscription?.cancel();
    _tokenSubscription?.cancel();
    _geocodeRequestId++;
    _locationGeneration++;
    _homeScrollController.dispose();
    super.dispose();
  }

  bool _openingFoodHome = false;

  void _updateHome(VoidCallback change) {
    if (mounted) setState(change);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (!_manualAreaSelected) {
        _positionStreamSubscription?.resume();
        if (_gateState == GateState.locationOffOrDenied ||
            _serviceAreaLoadFailed) {
          _initGate();
        }
      }
    } else if (state == AppLifecycleState.paused) {
      _positionStreamSubscription?.pause();
    }
  }

  List<Map<String, dynamic>> get services => [
    {
      'key': 'food_delivery',
      'title': 'Food Delivery',
      'subtitle': 'Hot meals from restaurants',
      'tag': '20 min',
      'image': 'assets/instahub/s1.jpeg',
      'screen': FoodHomeScreen(
        selectedPosition: _currentPosition,
        selectedLocationName: _currentLocation,
      ),
      'requiresAuth': false,
    },
    {
      'key': 'instahub',
      'title': 'Instahub',
      'subtitle': 'Groceries delivered instantly',
      'tag': '10 min',
      'image': 'assets/instahub/s2.jpeg',
      'screen': const InstantOrderHomeScreen(),
      'requiresAuth': false,
    },
    {
      'key': 'morning_orders',
      'title': 'Morning Orders',
      'subtitle': 'Daily fresh essentials',
      'tag': 'Before 7 AM',
      'image': 'assets/instahub/s6.jpeg',
      'screen': const MorningOrderHomeScreen(),
      'requiresAuth': false,
    },
    {
      'key': 'other_services',
      'title': 'Other Services',
      'subtitle': 'Home care & premium hubs',
      'tag': 'Explore',
      'image': 'assets/instahub/s9.jpeg',
      'screen': const OtherServicesScreen(),
      'requiresAuth': false,
    },
  ];

  List<Map<String, dynamic>> get exploreServices => [
    {
      'key': 'book_time',
      'title': 'Turf Booking',
      'image': 'assets/instahub/turff.jpeg',
      'screen': const TurfDirectoryScreen(),
      'requiresAuth': true,
    },
    {
      'key': 'car_wash',
      'title': 'Car Wash',
      'image': 'assets/instahub/carwash.jpeg',
      'screen': const CarWashingCentresScreen(),
      'requiresAuth': true,
    },
    {
      'key': 'lab_test',
      'title': 'Lab Test',
      'image': 'assets/instahub/lab.jpeg',
      'screen': LabsListScreen(),
      'requiresAuth': true,
    },
    {
      'key': 'laundry',
      'title': 'Laundry',
      'image': 'assets/instahub/laundry.jpeg',
      'screen': const LaundryServiceForm(),
      'requiresAuth': true,
    },
    {
      'key': 'cakes_bakery',
      'title': 'Cakes & Gifts',
      'image': 'assets/instahub/cakesss.jpeg',
      'screen': const CakeScreen(),
      'requiresAuth': true,
    },
    {
      'key': 'home_service',
      'title': 'Home Service',
      'image': 'assets/instahub/home.jpeg',
      'screen': const HomeServicesScreen(),
      'requiresAuth': true,
    },
    {
      'key': 'pharmacy',
      'title': 'Pharmacy',
      'image': 'assets/instahub/pharmacy.jpeg',
      'screen': const PharmacyOrderScreen(),
      'requiresAuth': true,
    },
  ];

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _handleHomeBackPress();
      },
      child: _buildHomeForGateState(),
    );
  }

  Widget _buildHomeForGateState() {
    switch (_gateState) {
      case GateState.loading:
        return const _LocationFoodOrbitLoader();
      case GateState.locationOffOrDenied:
        return _buildLocationRequiredScreen();
      case GateState.outOfArea:
        return _buildComingSoonScreen();
      case GateState.allowed:
        return _buildMainContent();
    }
  }

  Scaffold _buildLocationRequiredScreen() {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.03),
                      blurRadius: 20,
                    ),
                  ],
                ),
                child: const Icon(
                  Icons.location_off_rounded,
                  size: 80,
                  color: AppColors.accent,
                ),
              ),
              const SizedBox(height: 32),
              const Text(
                "Location Access Required",
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                  color: AppColors.primary,
                  letterSpacing: -0.5,
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                "FASTever needs your location to find nearby stores, services, and delivery options.",
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.textLight, fontSize: 14),
              ),
              const SizedBox(height: 40),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 18),
                  ),
                  onPressed: () async {
                    final permission = await Geolocator.checkPermission();
                    if (permission == LocationPermission.deniedForever) {
                      await Geolocator.openAppSettings();
                    } else {
                      await Geolocator.openLocationSettings();
                    }
                    if (mounted && !_manualAreaSelected) _initGate();
                  },
                  child: const Text(
                    "Enable Location",
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Scaffold _buildComingSoonScreen() {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 20),
              const Text(
                "Coming Soon\nTo Your Area",
                style: TextStyle(
                  fontSize: 32,
                  fontWeight: FontWeight.bold,
                  color: AppColors.primary,
                  height: 1.1,
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                "Your current location is outside our service area right now.",
                style: TextStyle(color: AppColors.textLight, fontSize: 15),
              ),
              const SizedBox(height: 32),
              if (_serviceLocations.isNotEmpty) ...[
                const Text(
                  "Select an available area:",
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                    color: AppColors.primary,
                    letterSpacing: 0.5,
                  ),
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: ListView.separated(
                    itemCount: _serviceLocations.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (context, idx) {
                      final loc = _serviceLocations[idx];
                      return Container(
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: Colors.black.withOpacity(0.04),
                          ),
                        ),
                        child: ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 4,
                          ),
                          title: Text(
                            loc.name,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              color: AppColors.primary,
                            ),
                          ),
                          subtitle: Text(
                            "Service within ${loc.radiusKm} KM",
                            style: const TextStyle(fontSize: 12),
                          ),
                          trailing: const Icon(
                            Icons.arrow_forward_ios_rounded,
                            size: 14,
                            color: AppColors.primary,
                          ),
                          onTap: () => _selectManualLocation(loc),
                        ),
                      );
                    },
                  ),
                ),
              ],
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Center(
                  child: TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.accent,
                    ),
                    onPressed: _initGate,
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: const Text(
                      "Re-check My Location",
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMainContent() {
    final quickCardHeight = ((MediaQuery.sizeOf(context).width - 52) / 3 / 0.70)
        .clamp(112.0, 148.0)
        .toDouble();
    final header = _buildHomeHeader(quickCardHeight);
    return Scaffold(
      backgroundColor: AppColors.background,
      bottomNavigationBar: _buildBottomNavigation(),
      drawer: Drawer(
        backgroundColor: Colors.white,
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            DrawerHeader(
              decoration: const BoxDecoration(color: AppColors.primary),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.end,
                children: const [
                  Icon(Icons.layers_sharp, color: AppColors.accent, size: 40),
                  SizedBox(height: 12),
                  Text(
                    'FASTever',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                      letterSpacing: -0.5,
                    ),
                  ),
                  Text(
                    'Everyday Services @ Doorstep',
                    style: TextStyle(color: Colors.white54, fontSize: 12),
                  ),
                ],
              ),
            ),
            ListTile(
              leading: const Icon(Icons.home_rounded, color: AppColors.primary),
              title: const Text(
                'Home',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              onTap: () => Navigator.pop(context),
            ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.privacy_tip_outlined),
              title: const Text('Privacy Policy'),
              onTap: () =>
                  _launchURL('https://sites.google.com/view/fastever-privacy'),
            ),
            ListTile(
              leading: const Icon(Icons.description_outlined),
              title: const Text('Terms & Conditions'),
              onTap: () => _launchURL(
                'https://sites.google.com/view/fastever-termsconditions/home',
              ),
            ),
            const Divider(height: 1),
            if (_isLoggedIn) ...[
              ListTile(
                leading: const Icon(
                  Icons.delete_outline_rounded,
                  color: Colors.redAccent,
                ),
                title: const Text(
                  'Delete Account',
                  style: TextStyle(
                    color: Colors.redAccent,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                onTap: _deleteAccount,
              ),
              ListTile(
                leading: const Icon(Icons.logout_rounded),
                title: const Text('Logout'),
                onTap: _logout,
              ),
            ] else ...[
              ListTile(
                leading: const Icon(
                  Icons.login_rounded,
                  color: AppColors.success,
                ),
                title: const Text(
                  'Login / Register',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: AppColors.primary,
                  ),
                ),
                onTap: () {
                  Navigator.pop(context);
                  _goToLogin();
                },
              ),
            ],
          ],
        ),
      ),
      body: CustomScrollView(
        controller: _homeScrollController,
        physics: const BouncingScrollPhysics(),
        slivers: [
          // Scroll the entire existing header with the home content.
          SliverToBoxAdapter(
            child: SizedBox(
              height:
                  header.preferredSize.height +
                  MediaQuery.paddingOf(context).top,
              child: header,
            ),
          ),
          // CAKE BANNER (NOW CHECKING service_status['cakes_bakery'])
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              child: InkWell(
                onTap: () {
                  _handleServiceTap(
                    'cakes_bakery',
                    'Cakes & Gifts',
                    const CakeScreen(),
                    requiresAuth: true,
                  );
                },
                borderRadius: BorderRadius.circular(20),
                child: Container(
                  width: double.infinity,
                  height: 130,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(20),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.15),
                        blurRadius: 12,
                        offset: const Offset(0, 5),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(20),
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: Image.asset(
                            'assets/instahub/todaycakegift1.jpeg',
                            fit: BoxFit.cover,
                            errorBuilder: (context, error, stackTrace) =>
                                Container(color: const Color(0xFF111827)),
                          ),
                        ),
                        Positioned.fill(
                          child: Container(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: [
                                  Colors.black.withOpacity(0.75),
                                  Colors.black.withOpacity(0.3),
                                ],
                                begin: Alignment.centerLeft,
                                end: Alignment.centerRight,
                              ),
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 16,
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: const [
                                    Text(
                                      "Custom Cakes & Gifts",
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 18,
                                        letterSpacing: -0.5,
                                      ),
                                    ),
                                    SizedBox(height: 4),
                                    Text(
                                      "Order fresh birthday & celebration cakes instantly",
                                      style: TextStyle(
                                        color: Colors.white70,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.all(10),
                                decoration: const BoxDecoration(
                                  color: AppColors.accent,
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  Icons.arrow_forward_rounded,
                                  color: Colors.white,
                                  size: 18,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),

          // SECTION LABEL: TRENDING CAROUSEL MODULES
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 32, 24, 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    "Popular Today",
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: AppColors.primary,
                      letterSpacing: -0.5,
                    ),
                  ),
                  GestureDetector(
                    onTap: () => _handleServiceTap(
                      'food_delivery',
                      'Food Delivery',
                      FoodHomeScreen(
                        selectedPosition: _currentPosition,
                        selectedLocationName: _currentLocation,
                      ),
                      requiresAuth: false,
                    ),
                    child: const Text(
                      "View All",
                      style: TextStyle(
                        color: AppColors.accent,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          // ==================================================================
          // 1. POPULAR TODAY: BIG DEALS CROSS-FADE SHOWCASE CARD
          // ==================================================================
          SliverToBoxAdapter(
            child: const PopularOffersBannerCard(offerTag: 'bigdeal'),
          ),

          const SliverToBoxAdapter(child: SizedBox(height: 16)),

          // ==================================================================
          // 2. POPULAR TODAY: MEGA COMBO DEALS CROSS-FADE SHOWCASE CARD
          // ==================================================================
          SliverToBoxAdapter(child: const PopularComboDealsBannerCard()),

          // DYNAMIC HELP & CUSTOMER SERVICE DESK FOOTER
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 40, 20, 48),
              child: Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: AppColors.primary,
                  borderRadius: BorderRadius.circular(24),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.primary.withOpacity(0.1),
                      blurRadius: 20,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: const [
                          Text(
                            "Need Help?",
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                            ),
                          ),
                          SizedBox(height: 4),
                          Text(
                            "Our support team is active 24/7.",
                            style: TextStyle(
                              color: Colors.white60,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.accent,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                      ),
                      onPressed: _showSupportBottomSheet,
                      child: const Text(
                        "Support",
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------
// Unified Other Services View (STRICTLY REQUIRES LOGIN)
// ---------------------------------------------------------------------
class OtherServicesScreen extends StatefulWidget {
  const OtherServicesScreen({super.key});

  @override
  State<OtherServicesScreen> createState() => _OtherServicesScreenState();
}

class _OtherServicesScreenState extends State<OtherServicesScreen> {
  Map<String, dynamic> _serviceStatuses = {};
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>?
  _statusSubscription;

  @override
  void dispose() {
    _statusSubscription?.cancel();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _listenToServiceStatuses();
  }

  void _listenToServiceStatuses() {
    _statusSubscription = FirebaseFirestore.instance
        .collection('app_settings')
        .doc('service_status')
        .snapshots()
        .listen((snapshot) {
          if (snapshot.exists && snapshot.data() != null) {
            if (mounted) {
              setState(() {
                _serviceStatuses = snapshot.data()!;
              });
            }
          }
        });
  }

  void _handleServiceTap(
    String serviceKey,
    String serviceTitle,
    Widget? screen,
  ) {
    if (!requireLoginGlobal("Please login to access $serviceTitle")) {
      return;
    }

    final isAvailable = _serviceStatuses[serviceKey] != false;

    if (!isAvailable) {
      _showMaintenanceDialog(serviceTitle);
      return;
    }

    if (screen != null) {
      GlobalLoader.run(
        duration: const Duration(milliseconds: 1800),
        task: () async {
          if (mounted) {
            Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
          }
        },
      );
    } else {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text("$serviceTitle coming soon!")));
    }
  }

  void _showMaintenanceDialog(String serviceTitle) {
    showServiceComingSoonDialog(context, serviceTitle);
  }

  @override
  Widget build(BuildContext context) {
    final List<Map<String, dynamic>> allServices = [
      {
        'key': 'home_service',
        'title': 'Home Service',
        'image': 'assets/instahub/homee.jpeg',
        'screen': const HomeServicesScreen(),
      },
      {
        'key': 'laundry',
        'title': 'Laundry',
        'image': 'assets/instahub/laundryy.jpeg',
        'screen': const LaundryServiceForm(),
      },
      {
        'key': 'car_wash',
        'title': 'Car Wash',
        'image': 'assets/instahub/carwashh.jpeg',
        'screen': const CarWashingCentresScreen(),
      },
      {
        'key': 'book_time',
        'title': 'Book Your Time',
        'image': 'assets/instahub/bookyy.jpeg',
        'screen': const BookTimeHubScreen(),
      },
      {
        'key': 'take_ride',
        'title': 'Take Ride',
        'image': 'assets/instahub/ridey.jpeg',
        'screen': const TakeRideScreen(),
      },
      {
        'key': 'pharmacy',
        'title': 'Pharmacy',
        'image': 'assets/instahub/pharmacyy.jpeg',
        'screen': const PharmacyOrderScreen(),
      },
      {
        'key': 'lab_test',
        'title': 'Lab Test',
        'image': 'assets/instahub/labyy.jpeg',
        'screen': LabsListScreen(),
      },
      {
        'key': 'cakes_bakery',
        'title': 'Cakes & Gifts',
        'image': 'assets/instahub/cakess.jpeg',
        'screen': const CakeScreen(),
      },
    ];

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.primary,
        elevation: 6,
        shadowColor: Colors.black.withOpacity(0.3),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(bottom: Radius.circular(24)),
        ),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_rounded, color: Colors.white),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          "All Services",
          style: TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.bold,
            fontSize: 20,
          ),
        ),
        centerTitle: true,
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20.0),
          child: GridView.builder(
            physics: const BouncingScrollPhysics(),
            itemCount: allServices.length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 16,
              crossAxisSpacing: 16,
              childAspectRatio: 0.88,
            ),
            itemBuilder: (context, index) {
              final item = allServices[index];
              return GestureDetector(
                onTap: () => _handleServiceTap(
                  item['key'],
                  item['title'],
                  item['screen'],
                ),
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(24),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.02),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                    border: Border.all(color: Colors.black.withOpacity(0.03)),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 7,
                          child: SizedBox(
                            width: double.infinity,
                            height: double.infinity,
                            child: Image.asset(
                              item['image'],
                              fit: BoxFit.cover,
                              errorBuilder: (context, error, stackTrace) =>
                                  Container(
                                    color: AppColors.primary.withOpacity(0.05),
                                    child: const Icon(
                                      Icons.cake_outlined,
                                      size: 36,
                                      color: AppColors.accent,
                                    ),
                                  ),
                            ),
                          ),
                        ),
                        Expanded(
                          flex: 3,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  item['title'],
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13,
                                    color: AppColors.primary,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 2),
                                const Text(
                                  "Tap to order",
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: AppColors.textLight,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
