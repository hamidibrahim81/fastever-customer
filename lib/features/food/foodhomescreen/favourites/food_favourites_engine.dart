
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:geolocator/geolocator.dart';

// ======================================================
// FASTEVER FAVOURITES ENGINE
// ======================================================

typedef FavouriteMap = Map<String, dynamic>;

FavouriteMap favouriteData(
  DocumentSnapshot doc,
) {
  final data = doc.data();

  if (data is Map<String, dynamic>) {
    return data;
  }

  if (data is Map) {
    return Map<String, dynamic>.from(data);
  }

  return {};
}

double favouriteDouble(
  dynamic value, {
  double fallback = 0,
}) {
  final result = value is num
      ? value.toDouble()
      : double.tryParse(
          value?.toString() ?? '',
        );

  if (result == null || !result.isFinite) {
    return fallback;
  }

  return result;
}

bool favouriteAvailable(FavouriteMap data) {
  return data['available'] != false &&
      favouriteDouble(data['stock']) > 0;
}

List<String> favouriteTags(FavouriteMap data) {
  final raw = data['tags'];

  if (raw is! List) return [];

  return raw
      .map(
        (tag) =>
            tag.toString().trim().toLowerCase(),
      )
      .where((tag) => tag.isNotEmpty)
      .toList();
}

// ======================================================
// RESTAURANT MODEL
// ======================================================

class FavouriteRestaurant {
  final String id;

  final String name;

  final double rating;

  final double distanceKm;

  final bool open;

  const FavouriteRestaurant({
    required this.id,
    required this.name,
    required this.rating,
    required this.distanceKm,
    required this.open,
  });
}

// ======================================================
// RECOMMENDATION MODEL
// ======================================================

class FavouriteRecommendation {
  final String key;

  final DocumentSnapshot item;

  final List<DocumentSnapshot> variants;

  final FavouriteRestaurant restaurant;

  final int frequency;

  final int readiness;

  final bool popular;

  final int mealPriority;

  final String label;

  const FavouriteRecommendation({
    required this.key,
    required this.item,
    required this.variants,
    required this.restaurant,
    required this.frequency,
    required this.readiness,
    required this.popular,
    required this.mealPriority,
    required this.label,
  });
}

class FavouriteResult {
  final List<FavouriteRecommendation> items;

  final bool returningCustomer;

  const FavouriteResult({
    required this.items,
    required this.returningCustomer,
  });

  static const empty = FavouriteResult(
    items: [],
    returningCustomer: false,
  );
}

// ======================================================
// ENGINE
// ======================================================

class FoodFavouritesEngine {
  static const int maximumRecommendations = 12;

  static const double maximumDistanceKm = 10;

  static final RegExp _sizeToken = RegExp(
    r'\b(?:three\s+quarters?|quarter|qtr|qrt|'
    r'half|full|whole|1\s*/\s*4|'
    r'1\s*/\s*2|3\s*/\s*4)\b',
    caseSensitive: false,
  );

  static final RegExp _spaces = RegExp(
    r'\s+',
  );

  static final RegExp _punctuation = RegExp(
    r'[()\[\]_-]+',
  );

  // ====================================================
  // ELIGIBLE RESTAURANTS
  // ====================================================

  Map<String, FavouriteRestaurant>
      prepareRestaurants({
    required Position position,
    required List<DocumentSnapshot> documents,
  }) {
    final restaurants =
        <String, FavouriteRestaurant>{};

    for (final doc in documents) {
      final data = favouriteData(doc);

      final latitude = favouriteDouble(
        data['latitude'],
        fallback: double.nan,
      );

      final longitude = favouriteDouble(
        data['longitude'],
        fallback: double.nan,
      );

      if (!latitude.isFinite ||
          !longitude.isFinite ||
          latitude.abs() > 90 ||
          longitude.abs() > 180 ||
          (latitude == 0 && longitude == 0)) {
        continue;
      }

      final distance = Geolocator.distanceBetween(
            position.latitude,
            position.longitude,
            latitude,
            longitude,
          ) /
          1000;

      if (!distance.isFinite ||
          distance > maximumDistanceKm) {
        continue;
      }

      final status = (data['status'] ?? 'open')
          .toString()
          .trim()
          .toLowerCase();

      restaurants[doc.id] = FavouriteRestaurant(
        id: doc.id,
        name: (data['name'] ?? '').toString(),
        rating: favouriteDouble(
          data['rating'],
          fallback: 4,
        ),
        distanceKm: distance,
        open: status == 'open',
      );
    }

    return restaurants;
  }

  // ====================================================
  // RESTAURANT QUERY PRIORITY
  // ====================================================

  List<String> restaurantPriority(
    Map<String, FavouriteRestaurant> restaurants,
  ) {
    final values = restaurants.values.toList();

    values.sort((a, b) {
      if (a.open != b.open) {
        return a.open ? -1 : 1;
      }

      final distance =
          a.distanceKm.compareTo(b.distanceKm);

      if (distance != 0) return distance;

      return b.rating.compareTo(a.rating);
    });

    return values.map((item) => item.id).toList();
  }

  // ====================================================
  // PORTION GROUPING
  // ====================================================

  String _groupName(FavouriteMap data) {
    final explicit =
        (data['groupName'] ?? '').toString().trim();

    final name = explicit.isNotEmpty
        ? explicit
        : (data['name'] ?? '')
            .toString()
            .replaceAll(_sizeToken, ' ');

    return name
        .replaceAll(_punctuation, ' ')
        .replaceAll(_spaces, ' ')
        .trim()
        .toLowerCase();
  }

  int _sizeOrder(FavouriteMap data) {
    final explicit = int.tryParse(
      (data['sizeOrder'] ?? '').toString(),
    );

    if (explicit != null) return explicit;

    final name = (data['name'] ?? '')
        .toString()
        .toLowerCase();

    // Check three-quarter before quarter.

    if (name.contains('three quarter') ||
        name.contains('3/4')) {
      return 3;
    }

    if (name.contains('quarter') ||
        name.contains('qtr') ||
        name.contains('qrt') ||
        name.contains('1/4')) {
      return 1;
    }

    if (name.contains('half') ||
        name.contains('1/2')) {
      return 2;
    }

    if (name.contains('full') ||
        name.contains('whole')) {
      return 4;
    }

    return 5;
  }

  // ====================================================
  // MEAL PRIORITY
  // ====================================================

  int _mealPriority(
    FavouriteMap data,
    int hour,
  ) {
    final info = (
      '${data['name'] ?? ''} '
      '${data['category'] ?? ''} '
      '${favouriteTags(data).join(' ')}'
    ).toLowerCase();

    bool has(List<String> words) {
      return words.any(info.contains);
    }

    if (hour < 11) {
      if (has([
        'dosa',
        'idli',
        'puttu',
        'appam',
        'breakfast',
        'porotta',
        'parotta',
        'tea',
        'coffee',
        'veg',
        'upma',
        'poori',
      ])) {
        return 0;
      }

      if (has([
        'indian',
        'meals',
        'rice',
      ])) {
        return 1;
      }
    } else if (hour < 15) {
      if (has([
        'meals',
        'biriyani',
        'biryani',
        'rice',
        'indian',
        'thali',
      ])) {
        return 0;
      }

      if (has([
        'veg',
        'curry',
        'parotta',
      ])) {
        return 1;
      }
    } else {
      if (has([
        'mandi',
        'arabian',
        'alfaham',
        'al faham',
        'al-faham',
        'shawaya',
        'shawarma',
        'grill',
        'kebab',
      ])) {
        return 0;
      }

      if (has([
        'fried chicken',
        'burger',
        'chicken',
      ])) {
        return 1;
      }
    }

    return 2;
  }

  // ====================================================
  // RECOMMENDATION LABELS
  // ====================================================

  String _createLabel(
    int frequency,
    Set<String> tags,
  ) {
    const tagNames = {
      'pops': 'Popular',
      'bigdeal': 'Big Deal',
      'big_deal': 'Big Deal',
      'combodeal': 'Combo Deal',
      'combo': 'Combo Deal',
      'combo_deal': 'Combo Deal',
      'combo_deals': 'Combo Deal',
    };

    final labels = <String>{
      if (frequency > 0) 'Your favourite',

      ...tags.map(
        (tag) => tagNames[tag] ?? tag,
      ),
    };

    if (labels.isEmpty) {
      return 'Try this';
    }

    return labels.join(' \u2022 ');
  }

  // ====================================================
  // BUILD RECOMMENDATIONS
  // ====================================================

  FavouriteResult buildRecommendations({
    required List<DocumentSnapshot> documents,
    required Map<String, int> orderCounts,
    required Map<String, FavouriteRestaurant>
        restaurants,
    int? hour,
  }) {
    if (documents.isEmpty ||
        restaurants.isEmpty) {
      return FavouriteResult.empty;
    }

    final currentHour =
        hour ?? DateTime.now().hour;

    final groups =
        <String, List<DocumentSnapshot>>{};

    final parsed = <String, FavouriteMap>{};

    final sizes = <String, int>{};

    final seen = <String>{};

    // Parse and group each document only once.

    for (final doc in documents) {
      if (!doc.exists) continue;

      final path = doc.reference.path;

      if (!seen.add(path)) continue;

      final parent = doc.reference.parent.parent;

      if (parent == null ||
          parent.parent.path != 'restaurants') {
        continue;
      }

      final restaurantId = parent.id;

      if (!restaurants.containsKey(
        restaurantId,
      )) {
        continue;
      }

      final data = favouriteData(doc);

      if (data.isEmpty) continue;

      final groupName = _groupName(data);

      final key = '$restaurantId|'
          '${groupName.isEmpty ? doc.id : groupName}';

      parsed[path] = data;

      sizes[path] = _sizeOrder(data);

      groups
          .putIfAbsent(key, () => [])
          .add(doc);
    }

    final ranked =
        <FavouriteRecommendation>[];

    // Calculate ranking values once per group.

    for (final entry in groups.entries) {
      final variants = entry.value;

      if (variants.isEmpty) continue;

      variants.sort((a, b) {
        return sizes[a.reference.path]!
            .compareTo(
          sizes[b.reference.path]!,
        );
      });

      final restaurantId =
          variants.first.reference.parent.parent!.id;

      final restaurant =
          restaurants[restaurantId];

      if (restaurant == null) continue;

      int frequency = 0;

      bool available = false;

      DocumentSnapshot? firstAvailable;

      final tags = <String>{};

      for (final doc in variants) {
        final data = parsed[doc.reference.path]!;

        frequency +=
            orderCounts['$restaurantId/${doc.id}'] ??
                0;

        tags.addAll(favouriteTags(data));

        if (favouriteAvailable(data)) {
          available = true;

          firstAvailable ??= doc;
        }
      }

      final item =
          firstAvailable ?? variants.first;

      final readiness = !available
          ? 0
          : restaurant.open
              ? 2
              : 1;

      final popular = tags.contains('pops');

      final meal = _mealPriority(
        parsed[variants.first.reference.path]!,
        currentHour,
      );

      ranked.add(
        FavouriteRecommendation(
          key: entry.key,
          item: item,
          variants: List.unmodifiable(variants),
          restaurant: restaurant,
          frequency: frequency,
          readiness: readiness,
          popular: popular,
          mealPriority: meal,
          label: _createLabel(
            frequency,
            tags,
          ),
        ),
      );
    }

    // Sorting now compares precomputed values.
    // No repeated document parsing or tag extraction.

    ranked.sort((a, b) {
      final readiness =
          b.readiness.compareTo(a.readiness);

      if (readiness != 0) return readiness;

      final history =
          b.frequency.compareTo(a.frequency);

      if (history != 0) return history;

      if (a.popular != b.popular) {
        return a.popular ? -1 : 1;
      }

      final meal =
          a.mealPriority.compareTo(b.mealPriority);

      if (meal != 0) return meal;

      return a.item.reference.path.compareTo(
        b.item.reference.path,
      );
    });

    final visible = ranked
        .take(maximumRecommendations)
        .toList(growable: false);

    return FavouriteResult(
      items: List.unmodifiable(visible),
      returningCustomer: visible.any(
        (item) => item.frequency > 0,
      ),
    );
  }
}
