
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

/// Shared, lazy catalogue.
/// No Firebase menu reads until search is opened.
class FoodRepository extends ChangeNotifier {
  FoodRepository._();

  static final instance = FoodRepository._();

  final _db = FirebaseFirestore.instance;

  final Map<String,
      List<QueryDocumentSnapshot<Map<String, dynamic>>>> _menus = {};

  final Map<String,
      StreamSubscription<QuerySnapshot<Map<String, dynamic>>>>
      _subscriptions = {};

  final Set<String> _pending = {};
  final Set<String> _failed = {};

  Timer? _idle;
  Timer? _publish;

  int _clients = 0;
  int _generation = 0;

  // ======================================================
  // PUBLIC GETTERS
  // ======================================================

  List<DocumentSnapshot> get foods =>
      _menus.values.expand((x) => x).toList(growable: false);

  bool get loading => _pending.isNotEmpty;

  bool get hasError => _failed.isNotEmpty;

  // ======================================================
  // REPOSITORY LIFECYCLE
  // ======================================================

  void acquire() {
    _clients++;
    _idle?.cancel();
  }

  void release() {
    if (_clients > 0) {
      _clients--;
    }

    if (_clients == 0) {
      _idle = Timer(
        const Duration(minutes: 2),
        () {
          _generation++;

          for (final subscription in _subscriptions.values) {
            unawaited(subscription.cancel());
          }

          _subscriptions.clear();
          _pending.clear();
          _failed.clear();
        },
      );
    }
  }

  // ======================================================
  // CONTROLLED UI NOTIFICATIONS
  // ======================================================

  void _changed() {
    _publish?.cancel();

    _publish = Timer(
      const Duration(milliseconds: 80),
      notifyListeners,
    );
  }

  // ======================================================
  // RESTAURANT MENU SYNCHRONIZATION
  // ======================================================

  void syncRestaurants(Iterable<String> ids) {
    final wanted = ids.toSet();

    // Remove subscriptions for restaurants that are
    // no longer required.

    for (final id in _subscriptions.keys.toList()) {
      if (!wanted.contains(id)) {
        unawaited(
          _subscriptions.remove(id)!.cancel(),
        );

        _menus.remove(id);
        _pending.remove(id);
        _failed.remove(id);
      }
    }

    // Remove outdated restaurant menu caches.

    _menus.removeWhere(
      (id, _) => !wanted.contains(id),
    );

    // Subscribe only to newly required restaurants.

    for (final id in wanted) {
      if (_subscriptions.containsKey(id)) {
        continue;
      }

      _pending.add(id);
      _failed.remove(id);

      final generation = _generation;

      _subscriptions[id] = _db
          .collection('restaurants')
          .doc(id)
          .collection('menu')
          .snapshots()
          .listen(
        (snapshot) {
          // Ignore outdated Firebase callbacks.

          if (generation != _generation ||
              !_subscriptions.containsKey(id)) {
            return;
          }

          // Store the latest restaurant menu.

          _menus[id] = snapshot.docs;

          _pending.remove(id);
          _failed.remove(id);

          _changed();
        },
        onError: (Object e) {
          if (generation != _generation) {
            return;
          }

          _pending.remove(id);
          _failed.add(id);

          _changed();
        },
      );
    }

    _changed();
  }

  // ======================================================
  // RETRY FAILED MENU REQUESTS
  // ======================================================

  void retry(Iterable<String> ids) {
    for (final id in _failed.toList()) {
      final subscription = _subscriptions.remove(id);

      if (subscription != null) {
        unawaited(subscription.cancel());
      }
    }

    syncRestaurants(ids);
  }
}
