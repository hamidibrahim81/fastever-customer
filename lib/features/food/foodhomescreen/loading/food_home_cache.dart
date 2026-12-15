
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

// ======================================================
// FASTEVER FOOD HOME CACHE
// ======================================================

class FoodHomeCache extends ChangeNotifier {
  FoodHomeCache._();

  static final FoodHomeCache instance =
      FoodHomeCache._();

  // ====================================================
  // CACHE CONFIGURATION
  // ====================================================

  static const Duration _cacheRetention =
      Duration(minutes: 5);

  static const Duration _requestTimeout =
      Duration(seconds: 15);

  // ====================================================
  // FIREBASE
  // ====================================================

  final FirebaseFirestore _firestore =
      FirebaseFirestore.instance;

  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>?
      _restaurantSubscription;

  Timer? _idleTimer;

  Timer? _timeoutTimer;

  // ====================================================
  // RESTAURANT CACHE
  // ====================================================

  List<QueryDocumentSnapshot<Map<String, dynamic>>>
      _restaurants = const [];

  bool _hasRestaurantData = false;

  bool _restaurantLoading = false;

  bool _restaurantError = false;

  bool _fromCache = false;

  Object? _lastError;

  DateTime? _lastUpdated;

  int _consumers = 0;

  int _generation = 0;

  // ====================================================
  // PUBLIC GETTERS
  // ====================================================

  List<QueryDocumentSnapshot<Map<String, dynamic>>>
      get restaurants => _restaurants;

  bool get hasRestaurantData =>
      _hasRestaurantData;

  bool get restaurantLoading =>
      _restaurantLoading;

  bool get restaurantError =>
      _restaurantError;

  bool get fromCache => _fromCache;

  Object? get lastError => _lastError;

  DateTime? get lastUpdated => _lastUpdated;

  int get restaurantCount =>
      _restaurants.length;

  int get activeConsumers => _consumers;

  bool get isListening =>
      _restaurantSubscription != null;

  bool get hasServerConfirmedData =>
      _hasRestaurantData && !_fromCache;

  // ====================================================
  // ACQUIRE CACHE
  // ====================================================

  void acquire() {
    _consumers++;

    _idleTimer?.cancel();

    _idleTimer = null;

    // Reuse the existing listener instead of
    // creating another Firebase subscription.

    if (_restaurantSubscription == null) {
      _startRestaurantListener();
    }
  }

  // ====================================================
  // RELEASE CACHE
  // ====================================================

  void release() {
    if (_consumers <= 0) return;

    _consumers--;

    if (_consumers > 0) return;

    _idleTimer?.cancel();

    // Keep the cache available briefly when
    // navigating between screens.

    _idleTimer = Timer(
      _cacheRetention,
      () {
        if (_consumers == 0) {
          _stopRestaurantListener(
            clearData: true,
          );
        }
      },
    );
  }

  // ====================================================
  // START RESTAURANT LISTENER
  // ====================================================

  void _startRestaurantListener() {
    if (_restaurantSubscription != null) {
      return;
    }

    final generation = ++_generation;

    _restaurantLoading = true;

    _restaurantError = false;

    _lastError = null;

    _startTimeout(generation);

    notifyListeners();

    try {
      _restaurantSubscription = _firestore
          .collection('restaurants')
          .snapshots(
            includeMetadataChanges: true,
          )
          .listen(
        (snapshot) {
          if (generation != _generation) {
            return;
          }

          _handleRestaurantSnapshot(
            snapshot,
          );
        },
        onError: (
          Object error,
          StackTrace stackTrace,
        ) {
          if (generation != _generation) {
            return;
          }

          _handleError(error);

          _cancelSubscription();
        },
        onDone: () {
          if (generation != _generation) {
            return;
          }

          _restaurantSubscription = null;

          _timeoutTimer?.cancel();

          _restaurantLoading = false;

          _restaurantError = true;

          _lastError = StateError(
            'Restaurant listener closed.',
          );

          notifyListeners();
        },
        cancelOnError: true,
      );
    } catch (error) {
      _handleError(error);

      _cancelSubscription();
    }
  }

  // ====================================================
  // HANDLE FIREBASE SNAPSHOT
  // ====================================================

  void _handleRestaurantSnapshot(
    QuerySnapshot<Map<String, dynamic>> snapshot,
  ) {
    final nextRestaurants =
        List<QueryDocumentSnapshot<Map<String, dynamic>>>
            .unmodifiable(snapshot.docs);

    final nextFromCache =
        snapshot.metadata.isFromCache;

    final dataChanged =
        !_hasRestaurantData ||
        snapshot.docChanges.isNotEmpty;

    final stateChanged =
        _restaurantLoading ||
        _restaurantError ||
        _fromCache != nextFromCache;

    if (dataChanged) {
      _restaurants = nextRestaurants;

      _lastUpdated = DateTime.now();
    }

    _hasRestaurantData = true;

    _fromCache = nextFromCache;

    _restaurantLoading = false;

    _restaurantError = false;

    _lastError = null;

    _timeoutTimer?.cancel();

    // Avoid notifying the UI when nothing
    // meaningful has changed.

    if (dataChanged || stateChanged) {
      notifyListeners();
    }
  }

  // ====================================================
  // REQUEST TIMEOUT
  // ====================================================

  void _startTimeout(int generation) {
    _timeoutTimer?.cancel();

    _timeoutTimer = Timer(
      _requestTimeout,
      () {
        if (generation != _generation) {
          return;
        }

        if (!_restaurantLoading) {
          return;
        }

        _restaurantLoading = false;

        _restaurantError = true;

        _lastError = TimeoutException(
          'Restaurant data is taking too long.',
          _requestTimeout,
        );

        // Existing cached data is preserved.
        // The listener may still recover later.

        notifyListeners();
      },
    );
  }

  // ====================================================
  // HANDLE ERROR
  // ====================================================

  void _handleError(Object error) {
    _timeoutTimer?.cancel();

    _restaurantLoading = false;

    _restaurantError = true;

    _lastError = error;

    debugPrint(
      '[FoodHomeCache] Restaurant error: '
      '$error',
    );

    // Do not remove previously loaded data
    // because of a temporary network error.

    notifyListeners();
  }

  // ====================================================
  // FIND RESTAURANT BY ID
  // ====================================================

  QueryDocumentSnapshot<Map<String, dynamic>>?
      getRestaurantById(String restaurantId) {
    for (final restaurant in _restaurants) {
      if (restaurant.id == restaurantId) {
        return restaurant;
      }
    }

    return null;
  }

  // ====================================================
  // RETRY RESTAURANT LOADING
  // ====================================================

  void retry() {
    if (_consumers <= 0) return;

    _generation++;

    _cancelSubscription();

    _timeoutTimer?.cancel();

    _restaurantError = false;

    _lastError = null;

    _startRestaurantListener();
  }

  // ====================================================
  // CANCEL FIREBASE SUBSCRIPTION
  // ====================================================

  void _cancelSubscription() {
    final subscription =
        _restaurantSubscription;

    _restaurantSubscription = null;

    if (subscription != null) {
      unawaited(
        _cancelSafely(subscription),
      );
    }
  }

  Future<void> _cancelSafely(
    StreamSubscription<
        QuerySnapshot<Map<String, dynamic>>>
        subscription,
  ) async {
    try {
      await subscription.cancel();
    } catch (error) {
      debugPrint(
        '[FoodHomeCache] Cancel error: '
        '$error',
      );
    }
  }

  // ====================================================
  // STOP RESTAURANT LISTENER
  // ====================================================

  void _stopRestaurantListener({
    bool clearData = false,
  }) {
    _generation++;

    _timeoutTimer?.cancel();

    _timeoutTimer = null;

    _idleTimer?.cancel();

    _idleTimer = null;

    _cancelSubscription();

    _restaurantLoading = false;

    _restaurantError = false;

    _lastError = null;

    if (clearData) {
      _restaurants = const [];

      _hasRestaurantData = false;

      _fromCache = false;

      _lastUpdated = null;
    }

    notifyListeners();
  }

  // ====================================================
  // CLEAR UNUSED CACHE
  // ====================================================

  void clearUnusedCache() {
    // Never clear the cache while an active
    // screen is using it.

    if (_consumers > 0) return;

    _stopRestaurantListener(
      clearData: true,
    );
  }

  // ====================================================
  // APPLICATION LEVEL SHUTDOWN
  // ====================================================

  // This singleton is shared across screens.
  // Individual screens should call release(),
  // not dispose().

  @override
  void dispose() {
    _generation++;

    _idleTimer?.cancel();

    _timeoutTimer?.cancel();

    _cancelSubscription();

    _restaurants = const [];

    _consumers = 0;

    super.dispose();
  }
}
