part of '../../InstantOrderHomeScreen.dart';
class _InstaHubProductCache {
  final _entries = <String, (DateTime, List<_IndexedProduct>)>{};
  List<_IndexedProduct>? read(String key) {
    final entry = _entries[key];
    if (entry == null) return null;
    if (DateTime.now().difference(entry.$1) >= const Duration(minutes: 5)) { _entries.remove(key); return null; }
    return entry.$2;
  }
  void write(String key, List<_IndexedProduct> items) {
    _entries.remove(key);
    _entries[key] = (DateTime.now(), List.unmodifiable(items));
    while (_entries.length > 40) { _entries.remove(_entries.keys.first); }
  }
}
