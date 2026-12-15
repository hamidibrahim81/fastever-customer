import 'package:fastevergo_v1/features/food/address/address_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:geolocator/geolocator.dart';
import 'package:geocoding/geocoding.dart';
import 'package:provider/provider.dart';
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';

import 'order_confirmation_screen.dart';
import 'cart/cart_provider.dart';
import 'cart/AddressFlow.dart';
import 'cart/ManageAddressScreen.dart';

// ===============================================
// HELPER FUNCTIONS
// ===============================================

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

// ===============================================
// DATA MODEL: Delivery Settings
// ===============================================

class DeliverySettings {
  final double baseFee;
  final int baseKm;
  final int maxDistance;
  final double perKmFee;
  final double platformFee;

  DeliverySettings({
    required this.baseFee,
    required this.baseKm,
    required this.maxDistance,
    required this.perKmFee,
    required this.platformFee,
  });

  factory DeliverySettings.fromFirestore(Map<String, dynamic> data) {
    return DeliverySettings(
      baseFee: parseDouble(data['baseFee']),
      baseKm: parseInt(data['baseKm']),
      maxDistance: parseInt(data['maxDistance']),
      perKmFee: parseDouble(data['perKmFee']),
      platformFee: parseDouble(data['platformFee']),
    );
  }
}

class FeeBreakdown {
  final double deliveryCharge;
  final double platformFee;
  final double totalFee;
  final double maxDistanceKm;
  final bool isDeliveryAvailable;

  FeeBreakdown({
    required this.deliveryCharge,
    required this.platformFee,
    required this.totalFee,
    required this.maxDistanceKm,
    this.isDeliveryAvailable = true,
  });

  static FeeBreakdown get zero => FeeBreakdown(
        deliveryCharge: 0.0,
        platformFee: 0.0,
        totalFee: 0.0,
        maxDistanceKm: 0.0,
        isDeliveryAvailable: true,
      );

  static FeeBreakdown outOfRange(double maxDist) => FeeBreakdown(
        deliveryCharge: 0.0,
        platformFee: 0.0,
        totalFee: 0.0,
        maxDistanceKm: maxDist,
        isDeliveryAvailable: false,
      );
}

// ===============================================
// CartScreen Widget
// ===============================================

class CartScreen extends StatefulWidget {
  final Position? userPosition;

  const CartScreen({super.key, this.userPosition});

  @override
  State<CartScreen> createState() => _CartScreenState();
}

class _CartScreenState extends State<CartScreen> {
  static const _ink = Color(0xFF103D32);
  static const _yellow = Color(0xFFFFC400);
  static const _surface = Color(0xFFF5F7F6);
  String _money(num amount) => '\u20B9${amount.toStringAsFixed(2)}';

  final _auth = FirebaseAuth.instance;
  final _firestore = FirebaseFirestore.instance;

  String selectedAddress = "Loading address...";
  String selectedPayment = "COD";
  String? appliedCoupon;
  double discountAmount = 0;

  double _tipAmount = 0;
  final TextEditingController _customTipController = TextEditingController();
  bool _isCustomTip = false;

  Position? currentPosition;
  Position? currentDeliveryPosition;

  DeliverySettings? _deliverySettings;

  Future<FeeBreakdown> _cachedFeesFuture =
      Future.value(FeeBreakdown.zero);

  CartProvider? _cartProvider;
  bool _isListenerAdded = false;

  final TextEditingController _couponController =
      TextEditingController();

  final TextEditingController _instructionController =
      TextEditingController();

  bool _isCheckingStock = false;
  bool _isPlacingOrder = false;
  bool _initialPriceRefreshStarted = false;

  // Prevent overlapping price refresh requests.
  bool _isRefreshingPrices = false;

  // Prevent rapid repeated taps while the latest offer tags are checked.
  final Set<String> _pendingQuantityChecks = <String>{};

  bool _hasOneQuantityOfferTag(Map<String, dynamic> data) {
    final tags = data['tags'];
    if (tags is! Iterable) return false;
    return tags.any((tag) {
      final value = tag.toString().trim().toLowerCase();
      return value == 'bigdeal' || value == 'combo_deals';
    });
  }

  Future<void> _increaseCartQuantity(CartItem item) async {
    if (_isPlacingOrder || _isCheckingStock) return;
    final key = '${item.restaurantId}/${item.id}';
    if (!_pendingQuantityChecks.add(key)) return;
    try {
      // Always check the current tags, not a stale value from the cart.
      final doc = await _firestore
          .collection('restaurants')
          .doc(item.restaurantId)
          .collection('menu')
          .doc(item.id)
          .get();
      if (!mounted) return;
      if (!doc.exists || doc.data() == null) {
        _showSnackBar('This item is no longer available.');
        return;
      }
      final data = doc.data()!;
      final cart = _cartProvider;
      if (cart == null) return;
      final currentQuantity = cart.getQuantity(item.id);
      if (currentQuantity <= 0) return;
      if (_hasOneQuantityOfferTag(data) && currentQuantity >= 1) {
        _showSnackBar(
          'Special Offer Limit! Only 1 quantity of this Big Deal or Combo Deal item is allowed per order.',
          color: Colors.deepOrange,
        );
        return;
      }
      final stock = parseInt(data['stock']);
      if (currentQuantity >= stock) {
        _showSnackBar('Only $stock left in stock!');
        return;
      }
      if (_isPlacingOrder || _isCheckingStock) return;
      cart.addItem(
        id: item.id,
        name: item.name,
        price: item.price,
        restaurantId: item.restaurantId,
        image: item.image,
        isInstaHub: item.isInstaHub,
      );
    } catch (e) {
      debugPrint('Cart quantity validation failed: $e');
      if (mounted) {
        _showSnackBar('Unable to verify this item. Please try again.');
      }
    } finally {
      _pendingQuantityChecks.remove(key);
    }
  }


  // ===============================================
  // CART PRICE REFRESH + STOCK VALIDATION
  // ===============================================

  /// Checks the latest menu documents for every cart item.
  ///
  /// The current menu price is read from the Firestore field `price`.
  /// Updated prices are saved into the customer's Firestore cart.
  ///
  /// If any price changes, checkout is stopped so the customer can
  /// review the updated total before trying again.
  Future<bool> _refreshCartPricesAndCheckStock() async {
    final cart = _cartProvider;

    if (cart == null || cart.isEmpty) {
      return false;
    }

    if (_isRefreshingPrices) {
      return false;
    }

    final uid = _auth.currentUser?.uid;

    if (uid == null) {
      _showSnackBar(
        "Please login again to continue.",
        color: Colors.red,
      );
      return false;
    }

    _isRefreshingPrices = true;

    if (mounted) {
      setState(() => _isCheckingStock = true);
    }

    try {
      // Take a snapshot so the list remains stable during the reads.
      final cartItems = cart.items.values.toList();

      if (cartItems.isEmpty) {
        return false;
      }

      // Fetch all menu documents concurrently instead of sequentially.
      final futures = cartItems.map((item) {
        return _firestore
            .collection('restaurants')
            .doc(item.restaurantId)
            .collection('menu')
            .doc(item.id)
            .get();
      }).toList();

      final documents = await Future.wait(futures);

      if (!mounted || _auth.currentUser?.uid != uid) {
        return false;
      }

      final updatedPrices = <String, double>{};
      final unavailableItems = <String>[];
      final outOfStockItems = <String>[];
      final offerLimitItems = <String>[];

      for (int i = 0; i < cartItems.length; i++) {
        final item = cartItems[i];
        final doc = documents[i];

        // A deleted or unavailable menu item must not be ordered.
        if (!doc.exists || doc.data() == null) {
          unavailableItems.add(item.name);
          continue;
        }

        final data = doc.data()!;

        if (_hasOneQuantityOfferTag(data) && item.quantity > 1) {
          offerLimitItems.add(item.name);
        }

        // Do not silently replace a price with zero if the price
        // field is missing or invalid.
        if (!data.containsKey('price')) {
          unavailableItems.add(item.name);
          continue;
        }

        final dynamic rawPrice = data['price'];

        final double? currentPrice = rawPrice is num
            ? rawPrice.toDouble()
            : double.tryParse(rawPrice?.toString() ?? '');

        if (currentPrice == null ||
            !currentPrice.isFinite ||
            currentPrice < 0) {
          unavailableItems.add(item.name);
          continue;
        }

        // Check the latest stock.
        final int currentStock = parseInt(data['stock']);

        if (item.quantity > currentStock) {
          outOfStockItems.add(
            "${item.name} (only $currentStock left)",
          );
        }

        // Compare current Firestore price with the saved cart price.
        if ((item.price - currentPrice).abs() > 0.001) {
          updatedPrices[item.id] = currentPrice;
        }
      }

      if (!mounted || _auth.currentUser?.uid != uid) {
        return false;
      }

      // Update all changed prices in the cart provider and Firestore.
      bool priceChanged = false;

      if (updatedPrices.isNotEmpty) {
        final success = await cart.updateItemPrices(updatedPrices);

        if (!success) {
          _showSnackBar(
            "Unable to refresh item prices. Please try again.",
            color: Colors.red,
          );
          return false;
        }

        priceChanged = true;

        // A previous coupon discount may no longer be correct
        // after the cart subtotal changes.
        if (mounted) {
          setState(() {
            appliedCoupon = null;
            discountAmount = 0;
            _couponController.clear();
          });
        }

        final changedNames = cartItems
            .where((item) => updatedPrices.containsKey(item.id))
            .map((item) => item.name)
            .toList();

        _showSnackBar(
          "Item prices have changed: ${changedNames.join(', ')}. Please review your updated total.",
          color: _ink,
        );
      }

      if (unavailableItems.isNotEmpty) {
        _showSnackBar(
          "Some items are no longer available: ${unavailableItems.join(', ')}. Please remove them from your cart.",
          color: Colors.red,
        );
        return false;
      }

      if (offerLimitItems.isNotEmpty) {
        _showSnackBar(
          'Only 1 quantity is allowed for Big Deal and Combo Deal items: ${offerLimitItems.join(', ')}. Please reduce the quantity to 1.',
          color: Colors.deepOrange,
        );
        return false;
      }

      if (outOfStockItems.isNotEmpty) {
        _showSnackBar(
          "Insufficient stock: ${outOfStockItems.join(', ')}",
          color: Colors.red,
        );
        return false;
      }

      // Important: if prices changed during checkout, stop here.
      // The customer must review the new total and tap Place Order again.
      if (priceChanged) {
        return false;
      }

      return true;
    } catch (e, stackTrace) {
      debugPrint("Cart price/stock validation error: $e");
      debugPrintStack(stackTrace: stackTrace);

      if (mounted) {
        _showSnackBar(
          "Unable to verify item prices and stock. Please try again.",
          color: Colors.red,
        );
      }

      return false;
    } finally {
      _isRefreshingPrices = false;

      if (mounted) {
        setState(() => _isCheckingStock = false);
      }
    }
  }

  /// Retained stock-check method.
  /// It also verifies current prices before allowing checkout.
  Future<bool> _isStockAvailable() async {
    return _refreshCartPricesAndCheckStock();
  }

  // ===============================================
  // INITIALIZATION
  // ===============================================

  @override
  void initState() {
    super.initState();

    final user = _auth.currentUser;

    if (user != null) {
      _loadSavedAddress(user.uid);
    } else {
      selectedAddress = "No address saved yet";
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    if (!_isListenerAdded) {
      _cartProvider = Provider.of<CartProvider>(
        context,
        listen: false,
      );

      _cartProvider!.addListener(_onCartChange);
      _isListenerAdded = true;

      _cachedFeesFuture = _calculateTotalFees();

      // Refresh prices when the cart screen is first opened.
      if (!_initialPriceRefreshStarted) {
        _initialPriceRefreshStarted = true;

        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;

          unawaited(_refreshCartPricesAndCheckStock());
        });
      }
    }
  }

  void _onCartChange() {
    if (!mounted) return;

    setState(() {
      _cachedFeesFuture = _calculateTotalFees();
    });
  }

  @override
  void dispose() {
    _cartScroll.dispose();
    _moreBelow.dispose();
    if (_isListenerAdded && _cartProvider != null) {
      _cartProvider!.removeListener(_onCartChange);
    }

    _couponController.dispose();
    _instructionController.dispose();
    _customTipController.dispose();

    super.dispose();
  }

  // ===============================================
  // LOCATION
  // ===============================================

  Future<void> _initUserLocation() async {
    if (currentPosition != null) return;

    try {
      final bool serviceEnabled =
          await Geolocator.isLocationServiceEnabled();

      if (!serviceEnabled) {
        throw Exception("Location services are disabled.");
      }

      LocationPermission permission =
          await Geolocator.checkPermission();

      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        throw Exception("Location permission is denied.");
      }

      final Position pos = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
      );

      if (mounted) {
        setState(() => currentPosition = pos);
      }
    } catch (e) {
      debugPrint("Error getting device location: $e");
    }
  }

  // ===============================================
  // DELIVERY SETTINGS
  // ===============================================

  Future<void> _loadDeliverySettings() async {
    if (_deliverySettings != null) return;

    try {
      final doc = await _firestore
          .collection('deliverySettings')
          .doc('instahub')
          .get();

      if (doc.exists && doc.data() != null) {
        final settings =
            DeliverySettings.fromFirestore(doc.data()!);

        if (mounted) {
          setState(() {
            _deliverySettings = settings;
          });
        } else {
          _deliverySettings = settings;
        }
      }
    } catch (e) {
      debugPrint("Error loading delivery settings: $e");
    }
  }

  double _calculateDeliveryCharge(double distanceKm) {
    final settings = _deliverySettings!;

    const double geoCorrectionFee = 3.0;

    if (distanceKm > settings.maxDistance) {
      return 0.0;
    }

    double deliveryCharge = 0.0;

    if (distanceKm <= settings.baseKm) {
      deliveryCharge = settings.baseFee;
    } else {
      deliveryCharge = settings.baseFee +
          ((distanceKm - settings.baseKm) *
              settings.perKmFee);
    }

    return deliveryCharge + geoCorrectionFee;
  }

  // ===============================================
  // SAVED ADDRESS
  // ===============================================

  Future<void> _loadSavedAddress(String uid) async {
    try {
      final doc = await _firestore
          .collection("users")
          .doc(uid)
          .collection("profile")
          .doc("address")
          .get();

      if (!mounted) return;

      if (doc.exists && doc.data() != null) {
        final data = doc.data()!;

        final double savedLat =
            parseDouble(data['latitude']);

        final double savedLon =
            parseDouble(data['longitude']);

        final String fullAddress =
            "${data['name'] ?? ''}\n"
            "${data['phone'] ?? ''}\n"
            "${data['address'] ?? ''}\n"
            "${data['landmark'] ?? ''}";

        setState(() {
          selectedAddress = fullAddress.trim().isEmpty
              ? "No address saved yet"
              : fullAddress.trim();

          if (savedLat != 0.0 && savedLon != 0.0) {
            currentDeliveryPosition = Position(
              latitude: savedLat,
              longitude: savedLon,
              timestamp: DateTime.now(),
              accuracy: 1,
              altitude: 0,
              heading: 0,
              speed: 0,
              speedAccuracy: 0,
              altitudeAccuracy: 1,
              headingAccuracy: 1,
            );

            _cachedFeesFuture = _calculateTotalFees();
          }
        });

        return;
      }

      // Fallback to the most recent order address.
      final lastOrderQuery = await _firestore
          .collection("orders")
          .where("userId", isEqualTo: uid)
          .orderBy("timestamp", descending: true)
          .limit(1)
          .get();

      if (!mounted) return;

      if (lastOrderQuery.docs.isNotEmpty) {
        final orderData =
            lastOrderQuery.docs.first.data();

        final double oLat = parseDouble(
          orderData['deliveryLatitude'] ??
              orderData['latitude'],
        );

        final double oLon = parseDouble(
          orderData['deliveryLongitude'] ??
              orderData['longitude'],
        );

        final String oAddr =
            (orderData['address'] ?? '').toString();

        if (oAddr.isNotEmpty) {
          setState(() {
            selectedAddress = oAddr;

            if (oLat != 0.0 && oLon != 0.0) {
              currentDeliveryPosition = Position(
                latitude: oLat,
                longitude: oLon,
                timestamp: DateTime.now(),
                accuracy: 1,
                altitude: 0,
                heading: 0,
                speed: 0,
                speedAccuracy: 0,
                altitudeAccuracy: 1,
                headingAccuracy: 1,
              );

              _cachedFeesFuture = _calculateTotalFees();
            }
          });

          return;
        }
      }

      setState(() {
        selectedAddress = "No address saved yet";
      });
    } catch (e) {
      debugPrint("Error loading saved address: $e");

      if (mounted) {
        setState(() {
          selectedAddress = "No address saved yet";
        });
      }
    }
  }

  // ===============================================
  // DISTANCE CALCULATION - PARALLEL READS
  // ===============================================

  Future<Map<String, double>> _getDistancesForCart(
    CartProvider cartProvider,
    Position userPos,
  ) async {
    final restaurantIds = cartProvider.items.values
        .map((item) => item.restaurantId)
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList();

    double maxDistanceKm = 0.0;

    if (restaurantIds.isEmpty) {
      return {'maxDistanceKm': 0.0};
    }

    // Fetch restaurant documents concurrently.
    final documents = await Future.wait(
      restaurantIds.map(
        (rId) => _firestore
            .collection('restaurants')
            .doc(rId)
            .get(),
      ),
    );

    for (final doc in documents) {
      if (!doc.exists || doc.data() == null) continue;

      final data = doc.data()!;

      final double rlat = parseDouble(data['latitude']);
      final double rlon = parseDouble(data['longitude']);

      if (rlat == 0.0 || rlon == 0.0) continue;

      final double distanceInMeters =
          Geolocator.distanceBetween(
        userPos.latitude,
        userPos.longitude,
        rlat,
        rlon,
      );

      final double distanceKm =
          distanceInMeters / 1000.0;

      if (distanceKm > maxDistanceKm) {
        maxDistanceKm = distanceKm;
      }
    }

    return {'maxDistanceKm': maxDistanceKm};
  }

  // ===============================================
  // TOTAL DELIVERY FEE
  // ===============================================

  Future<FeeBreakdown> _calculateTotalFees() async {
    await _loadDeliverySettings();

    if (!mounted) return FeeBreakdown.zero;

    if (_deliverySettings == null) {
      return FeeBreakdown.zero;
    }

    final cartProvider = _cartProvider;

    if (cartProvider == null || cartProvider.items.isEmpty) {
      return FeeBreakdown.zero;
    }

    Position? userPos =
        currentDeliveryPosition ?? widget.userPosition;

    if (userPos == null) {
      await _initUserLocation();

      if (!mounted) return FeeBreakdown.zero;

      userPos = currentPosition;
    }

    if (userPos == null) {
      return FeeBreakdown.zero;
    }

    final distances = await _getDistancesForCart(
      cartProvider,
      userPos,
    );

    if (!mounted) return FeeBreakdown.zero;

    final maxDistanceKm =
        distances['maxDistanceKm'] ?? 0.0;

    final settings = _deliverySettings!;

    if (maxDistanceKm > settings.maxDistance) {
      return FeeBreakdown.outOfRange(maxDistanceKm);
    }

    final double deliveryCharge =
        _calculateDeliveryCharge(maxDistanceKm);

    return FeeBreakdown(
      deliveryCharge: deliveryCharge,
      platformFee: settings.platformFee,
      totalFee: deliveryCharge + settings.platformFee,
      maxDistanceKm: maxDistanceKm,
    );
  }

  // ===============================================
  // CHECKOUT
  // ===============================================

  Future<void> _navigateToOrderConfirmation(
    double subtotal,
    double discount,
    double totalFees,
  ) async {
    if (_isPlacingOrder || _isCheckingStock) return;
    if (_isCustomTip && (double.tryParse(_customTipController.text.trim()) ?? 0) > 1000) {
      _showSnackBar("Maximum custom tip is \u20B91,000.");
      return;
    }

    final cartProvider = _cartProvider;

    if (cartProvider == null || cartProvider.isEmpty) {
      _showSnackBar(
        "Your cart is empty.",
        color: Colors.red,
      );
      return;
    }

    setState(() {
      _isPlacingOrder = true;
    });

    try {
      // Verify current prices and stock immediately before checkout.
      final bool stockAndPriceOk =
          await _isStockAvailable();

      if (!mounted || !stockAndPriceOk) return;

      final double? deliveryLat =
          currentDeliveryPosition?.latitude;

      final double? deliveryLon =
          currentDeliveryPosition?.longitude;

      if (deliveryLat == null ||
          deliveryLon == null ||
          (deliveryLat == 0.0 && deliveryLon == 0.0)) {
        _showSnackBar(
          "Please select a precise delivery location.",
          color: Colors.red,
        );
        return;
      }

      // Recalculate fees using the current cart and address.
      final breakdown = await _calculateTotalFees();

      if (!mounted) return;

      setState(() {
        _cachedFeesFuture = Future.value(breakdown);
      });

      if (!breakdown.isDeliveryAvailable) {
        _showSnackBar(
          "Delivery unavailable for this distance.",
          color: Colors.red,
        );
        return;
      }

      // Read the latest cart state after all asynchronous checks.
      final latestItems = cartProvider.items.values.toList();

      if (latestItems.isEmpty) {
        _showSnackBar(
          "Your cart is empty.",
          color: Colors.red,
        );
        return;
      }

      final double latestSubtotal =
          cartProvider.totalAmount;

      final double latestDiscount =
          discountAmount.clamp(0.0, latestSubtotal).toDouble();

      final List<Map<String, dynamic>> cartItems =
          latestItems.map((item) {
        return {
          "name": item.name,
          "price": item.price,
          "quantity": item.quantity,
          "id": item.id,
          "image": item.image,
          "restaurantId": item.restaurantId,
        };
      }).toList();

      final double latestTotal =
          latestSubtotal +
          breakdown.totalFee +
          _tipAmount -
          latestDiscount;

      if (!mounted) return;

      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => OrderConfirmationScreen(
            items: cartItems,
            subtotal: latestSubtotal,
            discount: latestDiscount,
            total: latestTotal,
            address: selectedAddress,
            payment: selectedPayment,
            deliveryFee: breakdown.deliveryCharge,
            platformFee: breakdown.platformFee,
            appliedCouponCode: appliedCoupon,
            deliveryLatitude: deliveryLat,
            deliveryLongitude: deliveryLon,
            deliveryInstructions: _checkoutDeliveryInstructions(),
          ),
        ),
      );
    } catch (e, stackTrace) {
      debugPrint("Checkout error: $e");
      debugPrintStack(stackTrace: stackTrace);

      if (mounted) {
        _showSnackBar(
          "Unable to continue checkout. Please try again.",
          color: Colors.red,
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isPlacingOrder = false;
        });
      }
    }
  }

  // ===============================================
  // ADDRESS SELECTION
  // ===============================================

  Future<void> _showAddressSelectionScreen() async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => const ManageAddressScreen(),
      ),
    );

    if (!mounted) return;

    if (result != null && result is Map<String, dynamic>) {
      final double newLat = parseDouble(result['lat']);
      final double newLon = parseDouble(result['lng']);

      if (newLat == 0.0 && newLon == 0.0) {
        _showSnackBar(
          "Please select a valid delivery location.",
          color: Colors.red,
        );
        return;
      }

      final String fullAddress =
          "${result['recipient_name'] ?? ''}\n"
          "${result['phone'] ?? ''}\n"
          "${result['house_no'] ?? ''}, "
          "${result['street_area'] ?? ''}\n"
          "${result['landmark'] ?? ''}\n"
          "${result['full_display_address'] ?? ''}"
              .trim();

      setState(() {
        selectedAddress = fullAddress;

        currentDeliveryPosition = Position(
          latitude: newLat,
          longitude: newLon,
          timestamp: DateTime.now(),
          accuracy: 1,
          altitude: 0,
          heading: 0,
          speed: 0,
          speedAccuracy: 0,
          altitudeAccuracy: 1,
          headingAccuracy: 1,
        );

        _cachedFeesFuture = _calculateTotalFees();
      });

      // Persist the selected address for future sessions.
      final user = _auth.currentUser;

      if (user != null) {
        try {
          await _firestore
              .collection("users")
              .doc(user.uid)
              .collection("profile")
              .doc("address")
              .set({
            'name': result['recipient_name'] ?? '',
            'phone': result['phone'] ?? '',
            'address':
                "${result['house_no'] ?? ''}, "
                "${result['street_area'] ?? ''}".trim(),
            'landmark':
                "${result['landmark'] ?? ''} "
                "${result['full_display_address'] ?? ''}".trim(),
            'latitude': newLat,
            'longitude': newLon,
            'updatedAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));
        } catch (e) {
          debugPrint("Error saving address: $e");
        }
      }
    }
  }

  // ===============================================
  // SNACKBAR
  // ===============================================

  void _showSnackBar(
    String message, {
    Color color = Colors.red,
  }) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: color,
      ),
    );
  }

  // ===============================================
  // COUPON
  // ===============================================

  Future<void> _applyCoupon(double subtotal) async {
    final code = _couponController.text.trim();

    if (code.isEmpty) return;

    try {
      final snapshot = await _firestore
          .collection('coupons')
          .where('name', isEqualTo: code)
          .limit(1)
          .get();

      if (!mounted) return;

      if (snapshot.docs.isEmpty) {
        _showSnackBar('Invalid coupon');
        return;
      }

      final data = snapshot.docs.first.data();

      final double value = parseDouble(data['value']);

      final double calculatedDiscount =
          data['type'] == 'percentage'
              ? subtotal * (value / 100.0)
              : value;

      setState(() {
        appliedCoupon = code;

        // Discount cannot exceed the current subtotal.
        discountAmount = calculatedDiscount
            .clamp(0.0, subtotal)
            .toDouble();
      });

      _showSnackBar(
        "Coupon applied!",
        color: Colors.green,
      );
    } catch (e) {
      debugPrint("Coupon error: $e");

      _showSnackBar('Error applying coupon');
    }
  }

  // ===============================================
  // BUILD
  // ===============================================

  final ScrollController _cartScroll = ScrollController();
  final ValueNotifier<bool> _moreBelow = ValueNotifier<bool>(false);

  void _updateScrollHint() {
    if (!mounted || !_cartScroll.hasClients) return;
    final position = _cartScroll.position;
    if (!position.hasContentDimensions) return;
    _moreBelow.value = position.extentAfter > 24;
  }

  void _scrollForMore() {
    if (!_cartScroll.hasClients) return;
    final position = _cartScroll.position;
    final target = (position.pixels + position.viewportDimension * 0.75)
        .clamp(0.0, position.maxScrollExtent).toDouble();
    _cartScroll.animateTo(target,
        duration: const Duration(milliseconds: 350), curve: Curves.easeOutCubic);
  }

  Widget _guidance(String message, IconData icon) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(children: [
        Icon(icon, size: 17, color: _ink),
        const SizedBox(width: 8),
        Expanded(child: Text(message, style: const TextStyle(fontSize: 12, color: _ink))),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(
        textTheme: ThemeData(platform: theme.platform).textTheme,
        primaryTextTheme: ThemeData(platform: theme.platform).primaryTextTheme,
      ),
      child: FutureBuilder<FeeBreakdown>(
      future: _cachedFeesFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState ==
                ConnectionState.waiting &&
            !snapshot.hasData && !_isCheckingStock) {
          return const Scaffold(
            body: Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                CircularProgressIndicator(color: _ink),
                SizedBox(height: 12),
                Text("Calculating delivery charges..."),
              ]),
            ),
          );
        }

        return Scaffold(
          backgroundColor: _surface,
          appBar: AppBar(
            backgroundColor: Colors.white,
            elevation: 0,
            leading: IconButton(
              icon: const Icon(
                Icons.arrow_back_ios_new_rounded,
                color: Colors.black,
              ),
              onPressed: () => Navigator.pop(context),
            ),
            title: const Text(
              "My Cart",
              style: TextStyle(
                color: Colors.black,
                fontWeight: FontWeight.bold,
              ),
            ),
            centerTitle: true,
          ),
          body: Consumer<CartProvider>(
            builder: (context, cart, child) {
              if (cart.isEmpty) {
                return _buildEmptyCart();
              }

              final breakdown =
                  snapshot.data ?? FeeBreakdown.zero;

              WidgetsBinding.instance.addPostFrameCallback((_) => _updateScrollHint());
              return NotificationListener<ScrollMetricsNotification>(
                onNotification: (_) {
                  WidgetsBinding.instance.addPostFrameCallback((_) => _updateScrollHint());
                  return false;
                },
                child: NotificationListener<ScrollNotification>(
                  onNotification: (_) {
                    WidgetsBinding.instance.addPostFrameCallback((_) => _updateScrollHint());
                    return false;
                  },
                  child: SingleChildScrollView(
                controller: _cartScroll,
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16.0,
                ),
                child: Column(
                  crossAxisAlignment:
                      CrossAxisAlignment.stretch,
                  children: [
                    if (!breakdown.isDeliveryAvailable)
                      _buildOutOfRangeWarning(
                        breakdown.maxDistanceKm,
                      ),
                    _guidance('Review your items, delivery address and payment before ordering.', Icons.info_outline),
                    OutlinedButton.icon(
                      onPressed: _isPlacingOrder || _isCheckingStock ? null : _showAddressSelectionScreen,
                      icon: const Icon(Icons.location_on_outlined, color: _ink),
                      label: Text(currentDeliveryPosition == null ? 'Select delivery address' : 'Change delivery address', style: const TextStyle(color: _ink)),
                    ),
                    _buildSectionTitle("Cart Items"),
                    _buildCartItems(
                      cart.items.values.toList(),
                    ),
                    const SizedBox(height: 24),
                    _buildSectionTitle(
                      "Delivery Instructions",
                    ),
                    _buildInstructionsField(),
                    const SizedBox(height: 24),
                    _buildSectionTitle("Tip Your Delivery Partner"),
                    _buildTipSelector(),
                    const SizedBox(height: 24),
                    _buildSectionTitle("Order Summary"),
                    _buildTotals(
                      cart.totalAmount,
                      breakdown,
                    ),
                    const SizedBox(height: 24),
                    _buildSectionTitle("Delivery Address"),
                    _guidance("Check your address and phone number before ordering.", Icons.location_on_outlined),
                    _buildAddressCard(),
                    const SizedBox(height: 24),
                    _buildSectionTitle("Apply Coupon"),
                    _guidance("Have a coupon code? Enter it below.", Icons.local_offer_outlined),
                    _buildCouponSection(cart.totalAmount),
                    const SizedBox(height: 24),
                    _buildSectionTitle("Payment Method"),
                    _buildPaymentCard(),
                    _guidance("Pay when your order arrives.", Icons.payments_outlined),
                    const SizedBox(height: 24),
                  ],
                ),
              )));
            },
          ),
          bottomNavigationBar: _buildBottomCheckout(
            snapshot.connectionState == ConnectionState.done && !snapshot.hasError
                ? snapshot.data : null),
        );
      },
    ));
  }

  // ===============================================
  // UI COMPONENTS
  // ===============================================

  Widget _buildEmptyCart() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.shopping_cart_outlined,
            size: 80,
            color: Colors.grey.shade300,
          ),
          const SizedBox(height: 16),
          const Text(
            "Your cart is empty",
            style: TextStyle(
              fontSize: 18,
              color: Colors.grey,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.only(
        bottom: 12.0,
        top: 8.0,
      ),
      child: Text(
        title,
        style: const TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w800,
          color: _ink,
        ),
      ),
    );
  }

  Widget _buildCartItems(List<CartItem> items) {
    final cart = _cartProvider;

    if (cart == null) {
      return const SizedBox.shrink();
    }

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(
          color: const Color(0xFFE4EAE6),
        ),
      ),
      child: ListView.separated(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: items.length,
        separatorBuilder: (context, index) {
          return Divider(
            height: 1,
            color: const Color(0xFFE4EAE6),
          );
        },
        itemBuilder: (context, index) {
          final item = items[index];

          return ListTile(
            contentPadding: const EdgeInsets.all(12),
            leading: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.network(
                item.image ?? "",
                width: 60,
                height: 60,
                cacheWidth: 180,
                cacheHeight: 180,
                fit: BoxFit.cover,
                errorBuilder: (c, e, s) {
                  return Container(
                    width: 60,
                    height: 60,
                    color: const Color(0xFFE4EAE6),
                    child: const Icon(Icons.fastfood),
                  );
                },
              ),
            ),
            title: Text(
              item.name,
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 15,
              ),
            ),
            subtitle: Text(
              _money(item.price),
              style: TextStyle(
                color: Colors.grey.shade600,
                fontSize: 13,
              ),
            ),
            trailing: Container(
              decoration: BoxDecoration(
                color: const Color(0xFFFFF8DE),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: const Icon(
                      Icons.remove,
                      size: 18,
                      color: _ink,
                    ),
                    onPressed: _isPlacingOrder ||
                            _isCheckingStock
                        ? null
                        : () => cart.reduceQuantity(item.id),
                  ),
                  Text(
                    "${item.quantity}",
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      color: _ink,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(
                      Icons.add,
                      size: 18,
                      color: _ink,
                    ),
                    onPressed: _isPlacingOrder ||
                            _isCheckingStock
                        ? null
                        : () => _increaseCartQuantity(item),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildInstructionsField() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: Colors.grey.shade200,
        ),
      ),
      child: TextField(
        controller: _instructionController,
        maxLines: 2,
        decoration: const InputDecoration(
          hintText:
              "Add a note for the delivery partner...",
          contentPadding: EdgeInsets.all(12),
          border: InputBorder.none,
          hintStyle: TextStyle(fontSize: 13),
        ),
      ),
    );
  }

  // Tip is voluntary and is not included in the delivery/platform fee.
  // The existing confirmation constructor has no separate tipAmount field,
  // so the tip is included in the final total and explicitly recorded in
  // deliveryInstructions until the confirmation/order model is upgraded.
  String _checkoutDeliveryInstructions() {
    final note = _instructionController.text.trim();
    if (_tipAmount <= 0) return note;
    final tipNote = 'Delivery partner tip: \u20B9${_tipAmount.toStringAsFixed(2)}';
    return note.isEmpty ? tipNote : '$note\n$tipNote';
  }

  void _selectTip(double amount) {
    if (_isPlacingOrder || _isCheckingStock) return;
    setState(() {
      _tipAmount = _tipAmount == amount && !_isCustomTip ? 0 : amount;
      _isCustomTip = false;
      _customTipController.clear();
    });
  }

  void _selectCustomTip() {
    if (_isPlacingOrder || _isCheckingStock) return;
    setState(() {
      _isCustomTip = !_isCustomTip;
      _tipAmount = 0;
      if (!_isCustomTip) _customTipController.clear();
    });
  }

  void _updateCustomTip(String value) {
    final amount = double.tryParse(value.trim());
    setState(() {
      _tipAmount = amount != null && amount.isFinite && amount > 0
          ? amount.clamp(0.0, 1000.0).toDouble()
          : 0;
    });
  }

  Widget _buildTipSelector() {
    const amounts = [10.0, 20.0, 30.0, 50.0];
    final disabled = _isPlacingOrder || _isCheckingStock;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF8DE),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFF2E4B0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Say thanks with a tip',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          Text('Optional - you can choose no tip',
              style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final amount in amounts)
                ChoiceChip(
                  label: Text('\u20B9${amount.toStringAsFixed(0)}'),
                  selected: !_isCustomTip && _tipAmount == amount,
                  onSelected: disabled ? null : (_) => _selectTip(amount),
                  selectedColor: _yellow,
                  backgroundColor: Colors.white,
                  labelStyle: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ChoiceChip(
                label: const Text('Custom'),
                selected: _isCustomTip,
                onSelected: disabled ? null : (_) => _selectCustomTip(),
                selectedColor: _yellow,
                backgroundColor: Colors.white,
              ),
            ],
          ),
          if (_isCustomTip) ...[
            const SizedBox(height: 12),
            TextField(
              controller: _customTipController,
              enabled: !disabled,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
               inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
              onChanged: _updateCustomTip,
              decoration: InputDecoration(
                labelText: 'Custom tip amount',
                prefixText: '\u20B9 ',
                helperText: 'Maximum \u20B91,000',
                errorText: (double.tryParse(_customTipController.text) ?? 0) > 1000
                    ? 'Maximum allowed tip is \u20B91,000'
                    : null,
                border: const OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ],
          if (_tipAmount > 0) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(child: Text('Added tip: \u20B9${_tipAmount.toStringAsFixed(2)}',
                    style: const TextStyle(fontWeight: FontWeight.w600))),
                TextButton(
                  onPressed: disabled ? null : () => setState(() {
                    _tipAmount = 0;
                    _isCustomTip = false;
                    _customTipController.clear();
                  }),
                  child: const Text('Remove'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildTotals(
    double subtotal,
    FeeBreakdown breakdown,
  ) {
    final total =
        subtotal + breakdown.totalFee + _tipAmount - discountAmount;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(15),
      ),
      child: Column(
        children: [
          _buildPriceRow("Subtotal", subtotal),
          _buildPriceRow(
            "Delivery Fee",
            breakdown.deliveryCharge,
          ),
          _buildPriceRow(
            "Platform Fee",
            breakdown.platformFee,
          ),
          if (_tipAmount > 0)
            _buildPriceRow("Delivery Partner Tip", _tipAmount, color: Colors.green),
          if (discountAmount > 0)
            _buildPriceRow(
              "Discount",
              -discountAmount,
              color: Colors.green,
            ),
          const Divider(height: 24),
          _buildPriceRow(
            "Total Amount",
            total,
            isBold: true,
            fontSize: 18,
          ),
        ],
      ),
    );
  }

  Widget _buildPriceRow(
    String label,
    double val, {
    bool isBold = false,
    double fontSize = 14,
    Color? color,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment:
            MainAxisAlignment.spaceBetween,
        children: [
          Expanded(child: Text(
            label,
            style: TextStyle(
              fontSize: fontSize,
              fontWeight: isBold
                  ? FontWeight.bold
                  : FontWeight.normal,
            ),
          )),
          const SizedBox(width: 12),
          Text(
            _money(val),
            style: TextStyle(
              fontSize: fontSize,
              fontWeight: isBold
                  ? FontWeight.bold
                  : FontWeight.normal,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAddressCard() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(
          color: Colors.grey.shade200,
        ),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.location_on,
            color: _ink,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              selectedAddress,
              maxLines: 5,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13),
            ),
          ),
          const SizedBox(width: 8),
          ElevatedButton.icon(
            onPressed: _isPlacingOrder || _isCheckingStock
                ? null
                : _showAddressSelectionScreen,
            style: ElevatedButton.styleFrom(
              backgroundColor: _yellow,
              foregroundColor: _ink,
              elevation: 0,
              minimumSize: const Size(0, 44),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            icon: const Icon(Icons.edit_outlined, size: 15),
            label: Text(
              currentDeliveryPosition == null ? 'Select' : 'Change',
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCouponSection(double subtotal) {
    return Row(
      children: [
        Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: 12,
            ),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: Colors.grey.shade200,
              ),
            ),
            child: TextField(
              controller: _couponController,
              decoration: const InputDecoration(
                hintText: "Enter Coupon Code",
                border: InputBorder.none,
                hintStyle: TextStyle(fontSize: 13),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        ElevatedButton(
          onPressed: _isPlacingOrder
              ? null
              : () => _applyCoupon(subtotal),
          style: ElevatedButton.styleFrom(
            backgroundColor: _ink,
            foregroundColor: Colors.white,
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          child: const Text(
            "Apply",
            style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPaymentCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF8DE),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(
          color: const Color(0xFFF2E4B0),
        ),
      ),
      child: Row(
        children: const [
          Icon(
            Icons.payments_outlined,
            color: _ink,
          ),
          SizedBox(width: 12),
          Text(
            "Cash on Delivery",
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: _ink,
            ),
          ),
          Spacer(),
          Icon(
            Icons.check_circle,
            color: _ink,
            size: 20,
          ),
        ],
      ),
    );
  }

  Widget _buildBottomCheckout(FeeBreakdown? breakdown) {
    final cart = context.watch<CartProvider>();

    if (cart.isEmpty) {
      return const SizedBox.shrink();
    }

    final total =
        (breakdown?.totalFee ?? 0) +
        cart.totalAmount +
        _tipAmount -
        discountAmount;

    final bool canCheckout =
        breakdown?.isDeliveryAvailable == true &&
        currentDeliveryPosition != null &&
        !_isCheckingStock &&
        !_isPlacingOrder;

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.05),
            blurRadius: 10,
            offset: const Offset(0, -5),
          ),
        ],
      ),
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ValueListenableBuilder<bool>(
              valueListenable: _moreBelow,
              builder: (context, more, _) => more && MediaQuery.viewInsetsOf(context).bottom == 0
                  ? TextButton.icon(onPressed: _scrollForMore,
                      icon: const Icon(Icons.keyboard_arrow_down_rounded, color: _ink),
                      label: const Text('Scroll for more options', style: TextStyle(color: _ink)))
                  : const SizedBox.shrink(),
            ),
            if (_isCheckingStock || _isPlacingOrder)
              _guidance('Checking your order. Please wait.', Icons.info_outline)
            else if (currentDeliveryPosition == null)
              _guidance('Select your delivery address to continue.', Icons.location_on_outlined)
            else if (breakdown == null)
              _guidance('Calculating delivery charges...', Icons.info_outline)
            else if (!breakdown.isDeliveryAvailable)
              TextButton(onPressed: _showAddressSelectionScreen, child: const Text('Change delivery address')),
            ElevatedButton(
          onPressed: currentDeliveryPosition == null && !_isPlacingOrder && !_isCheckingStock
              ? _showAddressSelectionScreen
              : canCheckout
              ? () => _navigateToOrderConfirmation(
                    cart.totalAmount,
                    discountAmount,
                    breakdown!.totalFee,
                  )
              : null,
          style: ElevatedButton.styleFrom(
            backgroundColor: _yellow,
            foregroundColor: _ink,
            minimumSize: const Size(
              double.infinity,
              55,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(15),
            ),
            elevation: 0,
          ),
          child: _isCheckingStock || _isPlacingOrder
              ? const SizedBox(
                  height: 20,
                  width: 20,
                  child: CircularProgressIndicator(
                    color: Colors.white,
                    strokeWidth: 2,
                  ),
                )
              : Text(
                  currentDeliveryPosition == null
                      ? "Select Address"
                      : breakdown == null ? "Calculating total..." : !breakdown.isDeliveryAvailable ? "Delivery unavailable" : "Place Order  ${_money(total)}",
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
        ),
          ],
        ),
      ),
    );
  }

  Widget _buildOutOfRangeWarning(double dist) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.red.shade50,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: Colors.red.shade100,
        ),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.error_outline,
            color: Colors.red,
            size: 20,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              "Out of range (${dist.toStringAsFixed(1)}km). "
              "We only deliver up to "
              "${_deliverySettings?.maxDistance ?? 0}km.",
              style: const TextStyle(
                color: Colors.red,
                fontSize: 12,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
