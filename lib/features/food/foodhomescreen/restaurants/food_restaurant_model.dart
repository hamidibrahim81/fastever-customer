import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:geolocator/geolocator.dart';

class FoodRestaurantModel {
  final String id, name, cuisine;
  final bool isOpen;
  final double rating, distance;
  final int deliveryTime, displayOrder;
  const FoodRestaurantModel({required this.id, required this.name,
    required this.cuisine, required this.rating, required this.distance,
    required this.deliveryTime, required this.displayOrder, this.isOpen = true});

  static double _number(dynamic value, [double fallback = 0]) {
    final n = double.tryParse(value.toString());
    return n != null && n.isFinite ? n : fallback;
  }
  static int _integer(dynamic value, [int fallback = 0]) {
    if (value is num && value.isFinite) return value.toInt();
    return int.tryParse(value.toString()) ?? fallback;
  }
  static List<FoodRestaurantModel> prepare(
      List<DocumentSnapshot> docs, Position position) {
    final result = <FoodRestaurantModel>[];
    for (final doc in docs) {
      final data = doc.data();
      if (data is! Map<String, dynamic>) continue;
      final status = (data['status'] ?? 'open').toString().trim().toLowerCase();
      if (status != 'open' && status != 'closed') continue;
      final lat = _number(data['latitude'], double.nan);
      final lon = _number(data['longitude'], double.nan);
      if (!lat.isFinite || !lon.isFinite || lat.abs() > 90 || lon.abs() > 180 || (lat == 0 && lon == 0)) continue;
      final distance = Geolocator.distanceBetween(position.latitude, position.longitude, lat, lon) / 1000;
      if (!distance.isFinite) continue;
      final rank = _integer(data['displayOrder']);
      result.add(FoodRestaurantModel(id: doc.id, name: data['name']?.toString() ?? 'Unknown',
        cuisine: data['cuisine'] is String ? data['cuisine'] as String : '',
        rating: _number(data['rating'], 4), distance: distance,
        deliveryTime: (distance * 4).round() + _integer(data['prepTime']),
        isOpen: status == 'open', displayOrder: rank >= 1 ? rank : 2147483647));
    }
    result.sort((a,b) { final rank = a.displayOrder.compareTo(b.displayOrder);
      if (rank != 0) return rank;
      final name = a.name.toLowerCase().compareTo(b.name.toLowerCase());
      return name != 0 ? name : a.id.compareTo(b.id); });
    return List.unmodifiable(result);
  }
}
