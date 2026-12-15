part of '../../InstantOrderHomeScreen.dart';
class _InstaHubProductRepository {
  final _cache = _InstaHubProductCache();
  final _pending = <String, Future<List<_IndexedProduct>>>{};
  Future<List<_IndexedProduct>> preview(List<String> shops, String tag) async {
    final key = '${shops.join("/")}:$tag';
    final cached = _cache.read(key);
    if (cached != null) return cached;
    final existing = _pending[key];
    if (existing != null) return existing;
    final future = _fetch(shops, tag);
    _pending[key] = future;
    try { final result = await future; _cache.write(key, result); return result; }
    finally { _pending.remove(key); }
  }
  List<Query<Map<String,dynamic>>> queries(String shop, String tag) {
    final menu = FirebaseFirestore.instance.collection('instahubstores').doc(shop).collection('menu');
    final value = tag == 'best_offer' ? 'btor' : tag == 'top_sell' ? 'tpsg' : tag;
    return [menu.where('tags', arrayContains: value), if (tag != 'best_offer' && tag != 'top_sell') menu.where('category', isEqualTo: value)];
  }
  Future<List<_IndexedProduct>> _fetch(List<String> shops, String tag) async {
    final items = <String,_IndexedProduct>{};
    for (final shop in shops) {
      for (final query in queries(shop, tag)) {
        final snap = await query.limit(12).get().timeout(const Duration(seconds: 12));
        for (final doc in snap.docs) { items[doc.reference.path] = _IndexedProduct(doc); }
      }
      if (items.length >= 12) break;
    }
    return items.values.toList(growable: false);
  }
}
