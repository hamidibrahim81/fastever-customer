
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:geolocator/geolocator.dart';

// ======================================================
// FASTEVER SMART FOOD SEARCH ENGINE
// ======================================================

typedef SearchData = Map<String, dynamic>;

// ======================================================
// SAFE FIRESTORE DATA PARSING
// ======================================================

SearchData searchData(DocumentSnapshot document) {
  final data = document.data();

  if (data is Map<String, dynamic>) {
    return data;
  }

  if (data is Map) {
    return Map<String, dynamic>.from(data);
  }

  return <String, dynamic>{};
}

double? searchNumber(dynamic value) {
  if (value == null) return null;

  final number = value is num
      ? value.toDouble()
      : double.tryParse(value.toString().trim());

  if (number == null || !number.isFinite) {
    return null;
  }

  return number;
}

String searchText(dynamic value) {
  if (value == null) return '';

  if (value is Iterable) {
    return value.map((e) => searchText(e)).join(' ');
  }

  return value.toString().trim();
}

bool searchAvailable(SearchData data) {
  final stock = searchNumber(data['stock']) ?? 0;
  final price = searchNumber(data['price']);

  return data['available'] != false &&
      stock > 0 &&
      price != null &&
      price >= 0;
}

// ======================================================
// MALAYALAM, MANGLISH AND SPELLING DICTIONARY
// ======================================================

const Map<String, String> _aliases = {
  // Malayalam food names
  'ബിരിയാണി': 'biriyani',
  'ബിരിയാനി': 'biriyani',
  'ചിക്കൻ': 'chicken',
  'കോഴി': 'chicken',
  'ബീഫ്': 'beef',
  'പൊറോട്ട': 'parotta',
  'പറോട്ട': 'parotta',
  'ഷവർമ': 'shawarma',
  'ഷവർമ്മ': 'shawarma',
  'മന്തി': 'mandi',
  'മീൻ': 'fish',
  'മുട്ട': 'egg',
  'ദോശ': 'dosa',
  'പുട്ട്': 'puttu',
  'ഇഡലി': 'idli',
  'അപ്പം': 'appam',
  'ചോറ്': 'rice',
  'ഊണ്': 'meals',
  'ഊൺ': 'meals',
  'പൊതിച്ചോറ്': 'pothichoru',
  'ചായ': 'tea',
  'കാപ്പി': 'coffee',
  'ജ്യൂസ്': 'juice',
  'ഐസ്ക്രീം': 'ice cream',
  'ബർഗർ': 'burger',
  'പിസ്സ': 'pizza',
  'അൽഫാം': 'al faham',
  'അൽ ഫാം': 'al faham',
  'ഷവായ': 'shawaya',
  'കടല': 'kadala',
  'പഴംപൊരി': 'pazham pori',
  'സമോസ': 'samosa',
  'വെജ്': 'veg',
  'നോൺ വെജ്': 'non veg',
  'ഹാഫ്': 'half',
  'ഫുൾ': 'full',
  'ക്വാർട്ടർ': 'quarter',
  'ഓഫർ': 'offer',
  'പ്രഭാതഭക്ഷണം': 'breakfast',
  'ഉച്ചഭക്ഷണം': 'lunch',
  'രാത്രിഭക്ഷണം': 'dinner',

  // Manglish
  'kozhi': 'chicken',
  'kozhy': 'chicken',
  'meen': 'fish',
  'mutta': 'egg',
  'chaya': 'tea',
  'chaaya': 'tea',
  'choru': 'rice',
  'oonu': 'meals',
  'oona': 'meals',
  'porotta': 'parotta',
  'porata': 'parotta',
  'parata': 'parotta',
  'porota': 'parotta',
  'pothichor': 'pothichoru',
  'pothichore': 'pothichoru',

  // Biriyani spelling variations
  'biryani': 'biriyani',
  'briyani': 'biriyani',
  'biriani': 'biriyani',
  'biriyani': 'biriyani',
  'biryan': 'biriyani',

  // Shawarma spelling variations
  'shawrma': 'shawarma',
  'shawerma': 'shawarma',
  'shawarmaa': 'shawarma',
  'shavarma': 'shawarma',
  'shwarma': 'shawarma',

  // Arabian food variations
  'alfam': 'al faham',
  'alfaham': 'al faham',
  'al fam': 'al faham',
  'alfaam': 'al faham',
  'mandhi': 'mandi',
  'manthi': 'mandi',
  'mandhy': 'mandi',
  'shawaya': 'shawaya',
  'shawai': 'shawaya',
  'shavaya': 'shawaya',
  'kubboos': 'kuboos',
  'khubz': 'kuboos',
  'kubus': 'kuboos',

  // Other common spelling variations
  'chiken': 'chicken',
  'chikn': 'chicken',
  'chikcen': 'chicken',
  'burgar': 'burger',
  'burgr': 'burger',
  'burgur': 'burger',
  'piza': 'pizza',
  'pizaa': 'pizza',
  'icecream': 'ice cream',
  'icecreem': 'ice cream',
  'sharja': 'sharjah',
  'sharjha': 'sharjah',
  'noodls': 'noodles',
  'noodels': 'noodles',
  'fride': 'fried',
  'fryed': 'fried',
  'vegitarian': 'vegetarian',
  'vegitables': 'vegetables',

  // Portion variations
  'qtr': 'quarter',
  'qrt': 'quarter',
  'quater': 'quarter',
  'whole': 'full',
  'familypack': 'family pack',
  'familysize': 'family size',
};

// ======================================================
// SEARCH TEXT NORMALIZATION
// ======================================================

final RegExp _invalidCharacters = RegExp(
  r'[^a-z0-9\u0D00-\u0D7F]+',
);

final RegExp _multipleSpaces = RegExp(r'\s+');

final RegExp _aliasPattern = RegExp(
  '(?:^|\\s)(${_aliases.keys.map(RegExp.escape).join('|')})(?=\\s|\$)',
);

String normalizeFood(String input) {
  var value = input.toLowerCase().trim();

  // Normalize common portion fractions.
  value = value.replaceAll(
    RegExp(r'\b1\s*/\s*4\b'),
    ' quarter ',
  );

  value = value.replaceAll(
    RegExp(r'\b1\s*/\s*2\b'),
    ' half ',
  );

  value = value.replaceAll(
    RegExp(r'\b3\s*/\s*4\b'),
    ' three quarter ',
  );

  value = value
      .replaceAll(_invalidCharacters, ' ')
      .replaceAll(_multipleSpaces, ' ')
      .trim();

  value = value.replaceAllMapped(
    _aliasPattern,
    (match) {
      final key = match.group(1) ?? '';
      return ' ${_aliases[key] ?? key}';
    },
  );

  return value
      .replaceAll(_multipleSpaces, ' ')
      .trim();
}

// ======================================================
// PORTION AND GROUP HANDLING
// ======================================================

final RegExp _portion = RegExp(
  r'\b(?:three\s+quarters?|quarter|qtr|qrt|half|full|whole|1\s*/\s*4|1\s*/\s*2|3\s*/\s*4)\b',
  caseSensitive: false,
);

String searchGroup(SearchData data) {
  final explicit = searchText(data['groupName']);

  if (explicit.isNotEmpty) {
    return normalizeFood(explicit);
  }

  final name = searchText(data['name']);

  final normalized = normalizeFood(
    name.replaceAll(_portion, ' '),
  );

  return normalized.isEmpty
      ? normalizeFood(name)
      : normalized;
}

int searchPortionOrder(SearchData data) {
  final explicit = searchNumber(data['sizeOrder']);

  if (explicit != null) {
    return explicit.toInt();
  }

  final text = normalizeFood(
    '${searchText(data['name'])} '
    '${searchText(data['sizeLabel'])}',
  );

  if (text.contains('three quarter')) {
    return 3;
  }

  if (RegExp(r'\bquarter\b').hasMatch(text)) {
    return 1;
  }

  if (RegExp(r'\bhalf\b').hasMatch(text)) {
    return 2;
  }

  if (RegExp(r'\bfull\b').hasMatch(text)) {
    return 4;
  }

  if (RegExp(r'\bfamily\b').hasMatch(text)) {
    return 5;
  }

  return 6;
}

// ======================================================
// BIG DEAL AND COMBO DEAL DETECTION
// ======================================================

final RegExp _bigDealPattern = RegExp(
  r'\b(?:bigdeal|bigdeals|big deal|big deals)\b',
);

final RegExp _comboDealPattern = RegExp(
  r'\b(?:combodeal|combodeals|combo deal|combo deals)\b',
);

bool searchBigDeal(SearchData data) {
  final tags = normalizeFood(
    searchText(data['tags']),
  );

  return _bigDealPattern.hasMatch(tags) ||
      data['big_deal'] == true;
}

bool searchComboDeal(SearchData data) {
  final tags = normalizeFood(
    searchText(data['tags']),
  );

  return _comboDealPattern.hasMatch(tags) ||
      data['combo_deal'] == true;
}

bool searchOffer(SearchData data) {
  return searchBigDeal(data) ||
      searchComboDeal(data);
}

// ======================================================
// RESTAURANT SEARCH MODEL
// ======================================================

class SearchRestaurant {
  SearchRestaurant(
    this.doc,
    Position position,
  ) {
    final data = searchData(doc);

    name = searchText(data['name']);

    if (name.isEmpty) {
      name = 'Restaurant';
    }

    normalizedName = normalizeFood(name);

    cuisine = normalizeFood(
      searchText(data['cuisine']),
    );

    final rawRating = searchNumber(data['rating']);

    rating = rawRating != null &&
            rawRating >= 0 &&
            rawRating <= 5
        ? rawRating
        : null;

    open = searchText(
          data['status'] ?? 'open',
        ).toLowerCase() ==
        'open';

    final latitude = searchNumber(data['latitude']);
    final longitude = searchNumber(data['longitude']);

    final validUserPosition =
        position.latitude.isFinite &&
        position.longitude.isFinite &&
        position.latitude.abs() <= 90 &&
        position.longitude.abs() <= 180;

    final validRestaurantPosition =
        latitude != null &&
        longitude != null &&
        latitude.abs() <= 90 &&
        longitude.abs() <= 180 &&
        (latitude != 0 || longitude != 0);

    if (validUserPosition &&
        validRestaurantPosition) {
      final calculatedDistance =
          Geolocator.distanceBetween(
                position.latitude,
                position.longitude,
                latitude!,
                longitude!,
              ) /
              1000;

      if (calculatedDistance.isFinite) {
        distance = calculatedDistance;
      }
    }

    // Use a provided preparation time when available.
    // Do not display a fabricated ETA when data is missing.
    final preparationTime =
        searchNumber(data['prepTime']);

    if (distance != null &&
        preparationTime != null &&
        preparationTime >= 0) {
      minutes =
          (distance! * 4).round() +
          preparationTime.round();
    }
  }

  final DocumentSnapshot doc;

  late final String name;
  late final String normalizedName;
  late final String cuisine;

  late final double? rating;
  late final bool open;

  double? distance;
  int? minutes;

  // Existing search eligibility assumption.
  static const double maxSearchDistanceKm = 10;

  bool get eligible =>
      distance != null &&
      distance! <= maxSearchDistanceKm;
}

// ======================================================
// INDEXED FOOD MODEL
// ======================================================

class SearchDish {
  SearchDish(
    this.doc,
    this.restaurant,
  ) : data = searchData(doc) {
    displayName = searchText(data['name']);

    name = normalizeFood(displayName);

    group = searchGroup(data);

    portionOrder = searchPortionOrder(data);

    price =
        searchNumber(data['price']) ??
        double.infinity;

    stock =
        searchNumber(data['stock']) ?? 0;

    available =
        restaurant.open &&
        searchAvailable(data);

    bigDeal = searchBigDeal(data);

    comboDeal = searchComboDeal(data);

    final tags = searchText(data['tags']);

    final keywords = searchText(data['keywords']);

    final category = searchText(data['category']);

    final description =
        searchText(data['description']);

    final ingredients =
        searchText(data['ingredients']);

    final sizeLabel =
        searchText(data['sizeLabel']);

    final groupName =
        searchText(data['groupName']);

    final mealType =
        searchText(data['mealType']);

    final mealKeywords = _inferMealKeywords(
      normalizeFood(
        '$displayName $tags $keywords $category',
      ),
    );

    words = normalizeFood(
      '$displayName '
      '$tags '
      '$keywords '
      '$category '
      '$description '
      '$ingredients '
      '$sizeLabel '
      '$groupName '
      '$mealType '
      '$mealKeywords '
      '${restaurant.name} '
      '${restaurant.cuisine}',
    );

    nameTokens = name
        .split(' ')
        .where((word) => word.isNotEmpty)
        .toSet();

    wordTokens = words
        .split(' ')
        .where((word) => word.isNotEmpty)
        .toSet();
  }

  final DocumentSnapshot doc;
  final SearchRestaurant restaurant;
  final SearchData data;

  late final String displayName;
  late final String name;
  late final String words;
  late final String group;

  late final Set<String> nameTokens;
  late final Set<String> wordTokens;

  late final double price;
  late final double stock;

  late final int portionOrder;

  late final bool available;
  late final bool bigDeal;
  late final bool comboDeal;

  bool get hasOffer => bigDeal || comboDeal;

  String get uniqueKey => doc.reference.path;
}

// ======================================================
// MEAL TYPE KEYWORDS
// ======================================================

String _inferMealKeywords(String text) {
  final result = <String>[];

  final breakfastPattern = RegExp(
    r'\b(?:breakfast|dosa|idli|idly|puttu|appam|idiyappam|upma|poori|puri|pathiri)\b',
  );

  final lunchPattern = RegExp(
    r'\b(?:lunch|biriyani|mandi|meals|pothichoru|rice|sadhya|sadya)\b',
  );

  final dinnerPattern = RegExp(
    r'\b(?:dinner|mandi|shawarma|burger|pizza|shawaya|parotta|biriyani|al faham|grill)\b',
  );

  final snackPattern = RegExp(
    r'\b(?:snack|snacks|samosa|pazham pori|cutlet|puffs|vada|roll|sandwich)\b',
  );

  if (breakfastPattern.hasMatch(text)) {
    result.add('breakfast morning');
  }

  if (lunchPattern.hasMatch(text)) {
    result.add('lunch afternoon');
  }

  if (dinnerPattern.hasMatch(text)) {
    result.add('dinner evening');
  }

  if (snackPattern.hasMatch(text)) {
    result.add('snacks evening');
  }

  return result.join(' ');
}

// ======================================================
// NATURAL LANGUAGE SEARCH QUERY
// ======================================================

class SearchQuery {
  SearchQuery(
    String raw, {
    String filter = '',
    this.sort = 'Relevance',
  }) {
    var input = '$raw $filter'
        .toLowerCase()
        .trim();

    void take(
      RegExp pattern,
      void Function(Match) action,
    ) {
      final match = pattern.firstMatch(input);

      if (match != null) {
        action(match);

        input = input.replaceAll(
          pattern,
          ' ',
        );
      }
    }

    // --------------------------------------------------
    // Price range: 100-200, 100 to 200
    // --------------------------------------------------

    take(
      RegExp(
        r'₹?\s*(\d+(?:\.\d+)?)\s*(?:-|–|—|to)\s*₹?\s*(\d+(?:\.\d+)?)',
      ),
      (match) {
        final first = double.parse(match.group(1)!);

        final second = double.parse(match.group(2)!);

        min = first <= second ? first : second;

        max = first <= second ? second : first;
      },
    );

    // --------------------------------------------------
    // Maximum price
    // --------------------------------------------------

    take(
      RegExp(
        r'\b(?:under|below|upto|up to|less than|within|maximum|max)\s*(?:rs\.?|₹)?\s*(\d+(?:\.\d+)?)',
      ),
      (match) {
        final value = double.parse(match.group(1)!);

        if (max == null || value < max!) {
          max = value;
        }
      },
    );

    // --------------------------------------------------
    // Minimum price
    // --------------------------------------------------

    take(
      RegExp(
        r'\b(?:above|over|more than|minimum|min)\s*(?:rs\.?|₹)?\s*(\d+(?:\.\d+)?)',
      ),
      (match) {
        final value = double.parse(match.group(1)!);

        if (min == null || value > min!) {
          min = value;
        }
      },
    );

    // Default budget threshold for "cheap".
    take(
      RegExp(
        r'\b(?:cheap|budget|affordable|low cost)\b',
      ),
      (_) {
        max ??= 150;
      },
    );

    // --------------------------------------------------
    // Vegetarian and non-vegetarian filters
    // --------------------------------------------------

    take(
      RegExp(
        r'\b(?:non[\s-]?veg|non[\s-]?vegetarian|nonveg)\b',
      ),
      (_) {
        veg = false;
      },
    );

    take(
      RegExp(
        r'\b(?:pure veg|veg|vegetarian)\b',
      ),
      (_) {
        veg ??= true;
      },
    );

    // Malayalam diet filters.
    take(
      RegExp(r'നോൺ വെജ്'),
      (_) {
        veg = false;
      },
    );

    take(
      RegExp(r'വെജ്'),
      (_) {
        veg ??= true;
      },
    );

    // --------------------------------------------------
    // Nearby restaurant filter
    // --------------------------------------------------

    take(
      RegExp(
        r'\b(?:near me|nearby|nearest|closest)\b',
      ),
      (_) {
        near = true;
      },
    );

    // --------------------------------------------------
    // Fast delivery filter
    // --------------------------------------------------

    take(
      RegExp(
        r'\b(?:fast delivery|quick delivery|express delivery)\b',
      ),
      (_) {
        fast = true;
      },
    );

    // --------------------------------------------------
    // Restaurant rating
    // --------------------------------------------------

    take(
      RegExp(
        r'\b([1-5](?:\.\d+)?)\s*\+\s*(?:rating|stars?)',
      ),
      (match) {
        minimumRating = double.parse(
          match.group(1)!,
        );

        rated = true;
      },
    );

    take(
      RegExp(
        r'\b(?:top rated|highly rated|best rated|4 star)\b',
      ),
      (_) {
        rated = true;
        minimumRating ??= 4;
      },
    );

    // --------------------------------------------------
    // Offer filters
    // --------------------------------------------------

    take(
      RegExp(
        r'\b(?:big[\s_-]?deals?)\b',
      ),
      (_) {
        offer = 'big';
      },
    );

    take(
      RegExp(
        r'\b(?:combo[\s_-]?deals?)\b',
      ),
      (_) {
        offer = 'combo';
      },
    );

    take(
      RegExp(
        r'\b(?:offers?|best deals|discounts?)\b',
      ),
      (_) {
        offer ??= 'any';
      },
    );

    take(
      RegExp(r'ഓഫർ'),
      (_) {
        offer ??= 'any';
      },
    );

    // --------------------------------------------------
    // Remove conversational filler words
    // --------------------------------------------------

    input = input.replaceAll(
      RegExp(
        r'\b(?:show me|find me|i want|give me|looking for|please|available food|food items)\b',
      ),
      ' ',
    );

    text = normalizeFood(input);

    tokens = text
        .split(' ')
        .where((token) => token.isNotEmpty)
        .toList(growable: false);
  }

  late final String text;
  late final List<String> tokens;

  final String sort;

  double? min;
  double? max;
  double? minimumRating;

  bool? veg;

  bool near = false;
  bool fast = false;
  bool rated = false;

  String? offer;

  static const double nearbyDistanceKm = 5;

  static const int fastDeliveryMinutes = 30;

  bool get foodOnly =>
      min != null ||
      max != null ||
      veg != null ||
      offer != null;

  // ====================================================
  // RESTAURANT FILTER
  // ====================================================

  bool restaurantOK(SearchRestaurant restaurant) {
    if (!restaurant.eligible) {
      return false;
    }

    if (near) {
      if (restaurant.distance == null ||
          restaurant.distance! >
              nearbyDistanceKm) {
        return false;
      }
    }

    if (fast) {
      if (restaurant.minutes == null ||
          restaurant.minutes! >
              fastDeliveryMinutes) {
        return false;
      }
    }

    if (rated) {
      if ((restaurant.rating ?? 0) <
          (minimumRating ?? 4)) {
        return false;
      }
    }

    return true;
  }

  // ====================================================
  // FOOD FILTER
  // ====================================================

  bool accepts(SearchDish dish) {
    if (!restaurantOK(dish.restaurant)) {
      return false;
    }

    if (!dish.price.isFinite ||
        dish.price < 0) {
      return false;
    }

    if (min != null && dish.price < min!) {
      return false;
    }

    if (max != null && dish.price > max!) {
      return false;
    }

    if (veg != null &&
        dish.data['isVeg'] != veg) {
      return false;
    }

    if (offer == 'big' && !dish.bigDeal) {
      return false;
    }

    if (offer == 'combo' && !dish.comboDeal) {
      return false;
    }

    if (offer == 'any' && !dish.hasOffer) {
      return false;
    }

    return true;
  }
}

// ======================================================
// LIGHTWEIGHT SPELLING CORRECTION
// ======================================================

int _editDistance(
  String first,
  String second,
) {
  if (first == second) {
    return 0;
  }

  if (first.isEmpty) {
    return second.length;
  }

  if (second.isEmpty) {
    return first.length;
  }

  var previous = List<int>.generate(
    second.length + 1,
    (index) => index,
  );

  for (var i = 0; i < first.length; i++) {
    final current = <int>[i + 1];

    for (var j = 0; j < second.length; j++) {
      final substitution = previous[j] +
          (first[i] == second[j] ? 0 : 1);

      final deletion = previous[j + 1] + 1;

      final insertion = current[j] + 1;

      var minimum = substitution;

      if (deletion < minimum) {
        minimum = deletion;
      }

      if (insertion < minimum) {
        minimum = insertion;
      }

      current.add(minimum);
    }

    previous = current;
  }

  return previous.last;
}

bool _similarWord(
  String query,
  String candidate,
) {
  if (query.length < 4 ||
      candidate.length < 4) {
    return false;
  }

  if (query.length > 32 ||
      candidate.length > 32) {
    return false;
  }

  final allowedDistance =
      query.length >= 8 ? 2 : 1;

  if ((query.length - candidate.length).abs() >
      allowedDistance) {
    return false;
  }

  return _editDistance(
        query,
        candidate,
      ) <=
      allowedDistance;
}

// ======================================================
// SEARCH RESULT RANKING
// ======================================================

int _rankIndexed({
  required String name,
  required String words,
  required Set<String> nameTokens,
  required Set<String> wordTokens,
  required String query,
  required List<String> queryTokens,
}) {
  if (query.isEmpty) {
    return 1;
  }

  if (name == query) {
    return 1000;
  }

  if (name.startsWith(query)) {
    return 900;
  }

  if (name.contains(query)) {
    return 800;
  }

  var score = 0;

  for (final token in queryTokens) {
    if (nameTokens.contains(token)) {
      score += 100;
      continue;
    }

    if (nameTokens.any(
      (word) => word.startsWith(token),
    )) {
      score += 80;
      continue;
    }

    if (wordTokens.contains(token)) {
      score += 60;
      continue;
    }

    if (wordTokens.any(
      (word) => word.startsWith(token),
    )) {
      score += 40;
      continue;
    }

    // Prefer spelling matches in food names.
    if (nameTokens.any(
      (word) => _similarWord(token, word),
    )) {
      score += 25;
      continue;
    }

    if (wordTokens.any(
      (word) => _similarWord(token, word),
    )) {
      score += 10;
      continue;
    }

    // Every meaningful search word must match.
    return 0;
  }

  if (words.contains(query)) {
    score += 30;
  }

  return score.clamp(1, 799).toInt();
}

// Public ranking function used by restaurant search.

int searchRank(
  String name,
  String words,
  String query,
) {
  final normalizedName = normalizeFood(name);

  final normalizedWords = normalizeFood(words);

  final normalizedQuery = normalizeFood(query);

  return _rankIndexed(
    name: normalizedName,
    words: normalizedWords,
    nameTokens: normalizedName
        .split(' ')
        .where((word) => word.isNotEmpty)
        .toSet(),
    wordTokens: normalizedWords
        .split(' ')
        .where((word) => word.isNotEmpty)
        .toSet(),
    query: normalizedQuery,
    queryTokens: normalizedQuery
        .split(' ')
        .where((word) => word.isNotEmpty)
        .toList(growable: false),
  );
}

// ======================================================
// INTERNAL SEARCH RESULT MODEL
// ======================================================

class _RankedGroup {
  _RankedGroup({
    required this.items,
    required this.score,
    required this.available,
    required this.sortPrice,
  });

  final List<SearchDish> items;

  final int score;

  final bool available;

  final double sortPrice;

  String get restaurantId =>
      items.first.restaurant.doc.id;

  String get uniqueKey =>
      items.first.uniqueKey;
}

// ======================================================
// MAIN FOOD SEARCH ENGINE
// ======================================================

class FoodSearchEngine {
  List<SearchDish> index = [];

  final Map<String, String> _suggestionNames = {};

  final Map<String, List<List<SearchDish>>>
      _resultCache = {};

  static const int _maxCachedQueries = 12;

  // ====================================================
  // REBUILD INDEX ONLY WHEN CATALOGUE CHANGES
  // ====================================================

  void rebuild(
    List<DocumentSnapshot> documents,
    Map<String, SearchRestaurant> restaurants,
  ) {
    final nextIndex = <SearchDish>[];

    final seen = <String>{};

    _suggestionNames.clear();

    for (final document in documents) {
      if (!document.exists) {
        continue;
      }

      final parent = document.reference.parent.parent;

      if (parent == null) {
        continue;
      }

      // Exclude InstaHub and other collection groups.
      if (parent.parent.id != 'restaurants') {
        continue;
      }

      final restaurant = restaurants[parent.id];

      if (restaurant == null ||
          !restaurant.eligible) {
        continue;
      }

      final path = document.reference.path;

      if (!seen.add(path)) {
        continue;
      }

      final dish = SearchDish(
        document,
        restaurant,
      );

      if (dish.name.isEmpty ||
          !dish.price.isFinite ||
          dish.price < 0) {
        continue;
      }

      nextIndex.add(dish);

      _suggestionNames.putIfAbsent(
        dish.name,
        () => dish.displayName,
      );
    }

    for (final restaurant in restaurants.values) {
      if (restaurant.eligible) {
        _suggestionNames.putIfAbsent(
          restaurant.normalizedName,
          () => restaurant.name,
        );
      }
    }

    index = nextIndex;

    // Cached results must not survive stock or price changes.
    _resultCache.clear();
  }

  // ====================================================
  // CACHE KEY
  // ====================================================

  String _cacheKey(SearchQuery query) {
    return [
      query.text,
      query.min,
      query.max,
      query.veg,
      query.near,
      query.fast,
      query.rated,
      query.minimumRating,
      query.offer,
      query.sort,
    ].join('|');
  }

  // ====================================================
  // FOOD SEARCH
  // ====================================================

  List<List<SearchDish>> search(
    SearchQuery query,
  ) {
    final cacheKey = _cacheKey(query);

    final cached = _resultCache[cacheKey];

    if (cached != null) {
      return cached;
    }

    final scores = <SearchDish, int>{};

    final groups =
        <String, List<SearchDish>>{};

    for (final dish in index) {
      if (!query.accepts(dish)) {
        continue;
      }

      final rank = _rankIndexed(
        name: dish.name,
        words: dish.words,
        nameTokens: dish.nameTokens,
        wordTokens: dish.wordTokens,
        query: query.text,
        queryTokens: query.tokens,
      );

      if (rank <= 0) {
        continue;
      }

      scores[dish] = rank;

      final groupName = dish.group.isEmpty
          ? dish.name
          : dish.group;

      final key =
          '${dish.restaurant.doc.id}|$groupName';

      groups.putIfAbsent(
        key,
        () => <SearchDish>[],
      ).add(dish);
    }

    final rankedGroups = <_RankedGroup>[];

    for (final group in groups.values) {
      // Available portions first, then portion order.
      group.sort((first, second) {
        final availability =
            (second.available ? 1 : 0)
                .compareTo(
          first.available ? 1 : 0,
        );

        if (availability != 0) {
          return availability;
        }

        final portion = first.portionOrder
            .compareTo(second.portionOrder);

        if (portion != 0) {
          return portion;
        }

        final price = first.price.compareTo(
          second.price,
        );

        if (price != 0) {
          return price;
        }

        return first.uniqueKey.compareTo(
          second.uniqueKey,
        );
      });

      final availableItems = group
          .where((dish) => dish.available)
          .toList(growable: false);

      final isAvailable =
          availableItems.isNotEmpty;

      final relevantItems = isAvailable
          ? availableItems
          : group;

      var bestScore = 0;

      var lowestPrice =
          double.infinity;

      var highestPrice = 0.0;

      for (final dish in relevantItems) {
        final score = scores[dish] ?? 0;

        if (score > bestScore) {
          bestScore = score;
        }

        if (dish.price < lowestPrice) {
          lowestPrice = dish.price;
        }

        if (dish.price > highestPrice) {
          highestPrice = dish.price;
        }
      }

      rankedGroups.add(
        _RankedGroup(
          items: group,
          score: bestScore,
          available: isAvailable,
          sortPrice:
              query.sort == 'Price high to low'
                  ? highestPrice
                  : lowestPrice,
        ),
      );
    }

    // ==================================================
    // FINAL GROUP SORTING
    // ==================================================

    rankedGroups.sort((first, second) {
      // Fully sold-out and closed restaurant groups
      // must always appear after available groups.

      final availability =
          (second.available ? 1 : 0)
              .compareTo(
        first.available ? 1 : 0,
      );

      if (availability != 0) {
        return availability;
      }

      if (query.sort == 'Price low to high') {
        final comparison =
            first.sortPrice.compareTo(
          second.sortPrice,
        );

        if (comparison != 0) {
          return comparison;
        }
      }

      if (query.sort == 'Price high to low') {
        final comparison =
            second.sortPrice.compareTo(
          first.sortPrice,
        );

        if (comparison != 0) {
          return comparison;
        }
      }

      final relevance =
          second.score.compareTo(first.score);

      if (relevance != 0) {
        return relevance;
      }

      if (query.near) {
        final firstDistance =
            first.items.first.restaurant.distance ??
                double.infinity;

        final secondDistance =
            second.items.first.restaurant.distance ??
                double.infinity;

        final distanceComparison =
            firstDistance.compareTo(secondDistance);

        if (distanceComparison != 0) {
          return distanceComparison;
        }
      }

      if (query.fast) {
        final firstMinutes =
            first.items.first.restaurant.minutes ??
                99999;

        final secondMinutes =
            second.items.first.restaurant.minutes ??
                99999;

        final timeComparison =
            firstMinutes.compareTo(secondMinutes);

        if (timeComparison != 0) {
          return timeComparison;
        }
      }

      final firstRating =
          first.items.first.restaurant.rating ?? 0;

      final secondRating =
          second.items.first.restaurant.rating ?? 0;

      final ratingComparison =
          secondRating.compareTo(firstRating);

      if (ratingComparison != 0) {
        return ratingComparison;
      }

      return first.uniqueKey.compareTo(
        second.uniqueKey,
      );
    });

    // Interleave restaurants only when relevance sorting
    // is active. Do not break explicit price/distance sorts.

    final orderedGroups =
        query.sort == 'Relevance' &&
                !query.near &&
                !query.fast
            ? _interleaveRestaurants(rankedGroups)
            : rankedGroups;

    final result = List<List<SearchDish>>.unmodifiable(
      orderedGroups.map(
        (group) =>
            List<SearchDish>.unmodifiable(group.items),
      ),
    );

    if (_resultCache.length >= _maxCachedQueries) {
      _resultCache.remove(
        _resultCache.keys.first,
      );
    }

    _resultCache[cacheKey] = result;

    return result;
  }

  // ====================================================
  // RESTAURANT INTERLEAVING
  // ====================================================

  List<_RankedGroup> _interleaveRestaurants(
    List<_RankedGroup> sorted,
  ) {
    if (sorted.length < 2) {
      return sorted;
    }

    final output = <_RankedGroup>[];

    var start = 0;

    while (start < sorted.length) {
      var end = start + 1;

      // Only mix groups with identical relevance and
      // availability. Never promote sold-out results.

      while (end < sorted.length &&
          sorted[end].score == sorted[start].score &&
          sorted[end].available ==
              sorted[start].available) {
        end++;
      }

      final restaurantBuckets =
          <String, List<_RankedGroup>>{};

      for (var i = start; i < end; i++) {
        final group = sorted[i];

        restaurantBuckets.putIfAbsent(
          group.restaurantId,
          () => <_RankedGroup>[],
        ).add(group);
      }

      var maximumLength = 0;

      for (final bucket
          in restaurantBuckets.values) {
        if (bucket.length > maximumLength) {
          maximumLength = bucket.length;
        }
      }

      for (var row = 0;
          row < maximumLength;
          row++) {
        for (final bucket
            in restaurantBuckets.values) {
          if (row < bucket.length) {
            output.add(bucket[row]);
          }
        }
      }

      start = end;
    }

    return output;
  }

  // ====================================================
  // LIVE SEARCH SUGGESTIONS
  // ====================================================

  List<String> suggestions(String raw) {
    final query = normalizeFood(raw);

    if (query.isEmpty) {
      return const [];
    }

    final matches = <MapEntry<String, int>>[];

    for (final entry
        in _suggestionNames.entries) {
      final rank = searchRank(
        entry.key,
        entry.key,
        query,
      );

      if (rank > 0) {
        matches.add(
          MapEntry(entry.value, rank),
        );
      }
    }

    matches.sort((first, second) {
      final rank =
          second.value.compareTo(first.value);

      if (rank != 0) {
        return rank;
      }

      final length = first.key.length.compareTo(
        second.key.length,
      );

      if (length != 0) {
        return length;
      }

      return first.key.compareTo(second.key);
    });

    final result = <String>{};

    for (final match in matches) {
      result.add(match.key);

      if (result.length >= 6) {
        break;
      }
    }

    // Add useful natural-language suggestions.
    if (result.isNotEmpty) {
      final first = result.first;

      result.add('$first under 150');

      result.add('$first near me');
    }

    return result.take(8).toList(
          growable: false,
        );
  }

  // ====================================================
  // OPTIONAL SEARCH HIGHLIGHT SUPPORT
  // ====================================================

  List<String> highlightWords(String raw) {
    final query = SearchQuery(raw);

    return query.tokens
        .where((word) => word.length >= 2)
        .toSet()
        .toList(growable: false);
  }

  // ====================================================
  // CLEAR SEARCH RESULT CACHE
  // ====================================================

  void clearCache() {
    _resultCache.clear();
  }
}
