import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';

class FoodRestaurantRepository {
  FoodRestaurantRepository._();
  static final instance = FoodRestaurantRepository._();
  static const cacheDuration = Duration(minutes: 5);
  final _cache = <String, _Preview>{};
  final _pending = <String, Future<List<String>>>{};
  List<String>? cached(String id) {
    final entry = _cache[id];
    if (entry == null) return null;
    if (DateTime.now().difference(entry.time) >= cacheDuration) {
      _cache.remove(id); return null;
    }
    return entry.urls;
  }
  Future<List<String>> load(String id) {
    final hit = cached(id);
    if (hit != null) return Future.value(hit);
    return _pending.putIfAbsent(id, () async {
      try {
        final snapshot = await FirebaseFirestore.instance.collection('restaurants')
          .doc(id).collection('menu').limit(5).get().timeout(const Duration(seconds: 10));
        final urls = List<String>.unmodifiable(snapshot.docs.map((d) =>
          d.data()['imageUrl']?.toString().trim() ?? '').where((s) => s.isNotEmpty));
        _cache.remove(id);
        _cache[id] = _Preview(urls, DateTime.now());
        while (_cache.length > 60) { _cache.remove(_cache.keys.first); }
        return urls;
      } finally { _pending.remove(id); }
    });
  }
}
class _Preview {
  final List<String> urls;
  final DateTime time;
  _Preview(this.urls, this.time);
}
