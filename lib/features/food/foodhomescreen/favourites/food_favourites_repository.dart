
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

// ======================================================
// FASTEVER FAVOURITES REPOSITORY
// ======================================================

class FavouriteSourceData {
  final List<DocumentSnapshot> menu;
  final Map<String, int> orderCounts;

  const FavouriteSourceData({
    required this.menu,
    required this.orderCounts,
  });
}

class _FavouriteCacheEntry {
  final FavouriteSourceData data;
  final DateTime createdAt;

  const _FavouriteCacheEntry({
    required this.data,
    required this.createdAt,
  });
}

class FoodFavouritesRepository {
  FoodFavouritesRepository._();

  static final FoodFavouritesRepository instance =
      FoodFavouritesRepository._();

  final FirebaseFirestore _firestore =
      FirebaseFirestore.instance;

  // ====================================================
  // PERFORMANCE CONFIGURATION
  // ====================================================

  static const int historyLimit = 30;

  static const int restaurantLimit = 8;

  static const int popularItemsPerRestaurant = 8;

  static const int fallbackItemsPerRestaurant = 6;

  static const int previousItemLimit = 24;

  static const int maximumCacheEntries = 6;

  static const int concurrentRequests = 4;

  static const Duration cacheDuration =
      Duration(minutes: 2);

  static const Duration requestTimeout =
      Duration(seconds: 10);

  final Map<String, _FavouriteCacheEntry> _cache = {};

  final Map<String, Future<FavouriteSourceData>>
      _pendingRequests = {};

  // ====================================================
  // CACHE KEY
  // ====================================================

  String createCacheKey({
    required String? uid,
    required double latitude,
    required double longitude,
    required List<String> restaurantIds,
  }) {
    final ids = [...restaurantIds]..sort();

    return '${uid ?? 'guest'}|'
        '${latitude.toStringAsFixed(4)}|'
        '${longitude.toStringAsFixed(4)}|'
        '${ids.join(',')}';
  }

  // ====================================================
  // READ CACHE
  // ====================================================

  FavouriteSourceData? getCached(String key) {
    final entry = _cache[key];

    if (entry == null) return null;

    final age =
        DateTime.now().difference(entry.createdAt);

    if (age >= cacheDuration) {
      _cache.remove(key);
      return null;
    }

    return entry.data;
  }

  // ====================================================
  // SAVE CACHE
  // ====================================================

  void _saveCache(
    String key,
    FavouriteSourceData data,
  ) {
    _cache.remove(key);

    while (_cache.length >= maximumCacheEntries) {
      _cache.remove(_cache.keys.first);
    }

    _cache[key] = _FavouriteCacheEntry(
      data: data,
      createdAt: DateTime.now(),
    );
  }

  // ====================================================
  // LOAD FAVOURITES
  // ====================================================

  Future<FavouriteSourceData> load({
    required String cacheKey,
    required String? uid,
    required List<String> restaurantIds,
    bool forceRefresh = false,
  }) async {
    if (!forceRefresh) {
      final cached = getCached(cacheKey);

      if (cached != null) {
        return cached;
      }
    }

    // Reuse an existing request instead of starting
    // another identical Firebase request.

    final pending = _pendingRequests[cacheKey];

    if (pending != null) {
      return pending;
    }

    final request = _loadFromFirestore(
      uid: uid,
      restaurantIds: restaurantIds,
    );

    _pendingRequests[cacheKey] = request;

    try {
      final result = await request;

      _saveCache(cacheKey, result);

      return result;
    } finally {
      _pendingRequests.remove(cacheKey);
    }
  }

  // ====================================================
  // LOAD ORDER HISTORY
  // ====================================================

  Future<Map<String, int>> _loadOrderCounts(
    String? uid,
  ) async {
    if (uid == null || uid.isEmpty) {
      return {};
    }

    final counts = <String, int>{};

    try {
      final snapshot = await _firestore
          .collection('users')
          .doc(uid)
          .collection('order_history')
          .limit(historyLimit)
          .get()
          .timeout(requestTimeout);

      for (final order in snapshot.docs) {
        final data = order.data();

        final status = (data['status'] ?? '')
            .toString()
            .toLowerCase();

        if (status.contains('cancel') ||
            status.contains('reject') ||
            status.contains('fail')) {
          continue;
        }

        final items = data['items'];

        if (items is! List) continue;

        for (final item in items) {
          if (item is! Map) continue;

          final itemId = item['id']
              ?.toString()
              .trim();

          final restaurantId = item['restaurantId']
              ?.toString()
              .trim();

          if (itemId == null ||
              itemId.isEmpty ||
              restaurantId == null ||
              restaurantId.isEmpty ||
              itemId.contains('/') ||
              restaurantId.contains('/')) {
            continue;
          }

          final key = '$restaurantId/$itemId';

          counts[key] = (counts[key] ?? 0) + 1;
        }
      }
    } catch (error) {
      debugPrint(
        '[FoodFavourites] History error: $error',
      );
    }

    return counts;
  }

  // ====================================================
  // BOUNDED PARALLEL REQUESTS
  // ====================================================

  Future<List<T>> _runBatches<T>(
    List<Future<T> Function()> tasks,
  ) async {
    final results = <T>[];

    for (
      int start = 0;
      start < tasks.length;
      start += concurrentRequests
    ) {
      final end =
          start + concurrentRequests > tasks.length
              ? tasks.length
              : start + concurrentRequests;

      final batch = tasks.sublist(start, end);

      final values = await Future.wait(
        batch.map((task) => task()),
      );

      results.addAll(values);
    }

    return results;
  }

  // ====================================================
  // FETCH PREVIOUSLY ORDERED ITEMS
  // ====================================================

  Future<List<DocumentSnapshot>>
      _loadPreviousItems({
    required Map<String, int> counts,
    required Set<String> eligibleRestaurants,
  }) async {
    final entries = counts.entries.where((entry) {
      final parts = entry.key.split('/');

      return parts.length == 2 &&
          eligibleRestaurants.contains(parts.first);
    }).toList();

    entries.sort(
      (a, b) => b.value.compareTo(a.value),
    );

    final tasks =
        <Future<DocumentSnapshot?> Function()>[];

    for (final entry
        in entries.take(previousItemLimit)) {
      final parts = entry.key.split('/');

      tasks.add(() async {
        try {
          final doc = await _firestore
              .collection('restaurants')
              .doc(parts[0])
              .collection('menu')
              .doc(parts[1])
              .get()
              .timeout(requestTimeout);

          return doc.exists ? doc : null;
        } catch (error) {
          debugPrint(
            '[FoodFavourites] Item error: $error',
          );

          return null;
        }
      });
    }

    final results = await _runBatches(tasks);

    return results
        .whereType<DocumentSnapshot>()
        .toList();
  }

  // ====================================================
  // FETCH LIMITED POPULAR ITEMS
  // ====================================================

  Future<List<DocumentSnapshot>>
      _loadRestaurantRecommendations(
    String restaurantId,
  ) async {
    final collection = _firestore
        .collection('restaurants')
        .doc(restaurantId)
        .collection('menu');

    try {
      final popular = await collection
          .where(
            'tags',
            arrayContains: 'pops',
          )
          .limit(popularItemsPerRestaurant)
          .get()
          .timeout(requestTimeout);

      if (popular.docs.length >=
          fallbackItemsPerRestaurant) {
        return popular.docs;
      }

      final fallback = await collection
          .limit(fallbackItemsPerRestaurant)
          .get()
          .timeout(requestTimeout);

      final unique =
          <String, DocumentSnapshot>{};

      for (final doc in popular.docs) {
        unique[doc.reference.path] = doc;
      }

      for (final doc in fallback.docs) {
        unique[doc.reference.path] = doc;
      }

      return unique.values.toList();
    } catch (error) {
      debugPrint(
        '[FoodFavourites] Restaurant '
        '$restaurantId: $error',
      );

      // Try a simple fallback query.

      try {
        final fallback = await collection
            .limit(fallbackItemsPerRestaurant)
            .get()
            .timeout(requestTimeout);

        return fallback.docs;
      } catch (_) {
        return [];
      }
    }
  }

  // ====================================================
  // COMPLETE DATA LOADING
  // ====================================================

  Future<FavouriteSourceData> _loadFromFirestore({
    required String? uid,
    required List<String> restaurantIds,
  }) async {
    if (restaurantIds.isEmpty) {
      return const FavouriteSourceData(
        menu: [],
        orderCounts: {},
      );
    }

    final eligible = restaurantIds.toSet();

    // Start fallback recommendations independently
    // of order history loading.

    final fallbackFuture = _runBatches(
      restaurantIds
          .take(restaurantLimit)
          .map(
            (id) => () =>
                _loadRestaurantRecommendations(id),
          )
          .toList(),
    );

    final counts = await _loadOrderCounts(uid);

    final previousFuture = _loadPreviousItems(
      counts: counts,
      eligibleRestaurants: eligible,
    );

    final fallback = await fallbackFuture;

    final previous = await previousFuture;

    final unique =
        <String, DocumentSnapshot>{};

    for (final docs in fallback) {
      for (final doc in docs) {
        unique[doc.reference.path] = doc;
      }
    }

    for (final doc in previous) {
      unique[doc.reference.path] = doc;
    }

    return FavouriteSourceData(
      menu: List.unmodifiable(unique.values),
      orderCounts: Map.unmodifiable(counts),
    );
  }

  // ====================================================
  // REFRESH SELECTED FOOD DOCUMENTS
  // ====================================================

  Future<List<DocumentSnapshot>>
      refreshSelectedItems(
    List<DocumentSnapshot> documents,
  ) async {
    final unique =
        <String, DocumentSnapshot>{};

    for (final doc in documents) {
      unique[doc.reference.path] = doc;
    }

    final tasks = unique.values.map(
      (doc) => () async {
        try {
          final updated = await doc.reference
              .get()
              .timeout(requestTimeout);

          return updated.exists ? updated : null;
        } catch (_) {
          return doc;
        }
      },
    ).toList();

    final results = await _runBatches(tasks);

    return results
        .whereType<DocumentSnapshot>()
        .toList();
  }

  // ====================================================
  // CACHE CLEANUP
  // ====================================================

  void invalidate(String key) {
    _cache.remove(key);
  }

  void clearExpiredCache() {
    final now = DateTime.now();

    _cache.removeWhere(
      (_, entry) =>
          now.difference(entry.createdAt) >=
          cacheDuration,
    );
  }

  void clearCache() {
    _cache.clear();
  }
}
