part of '../../InstantOrderHomeScreen.dart';
class _IndexedCategorySection extends StatefulWidget {
  final _InstantOrderHomeScreenState source;
  final String title, tag;
  const _IndexedCategorySection({super.key, required this.source, required this.title, required this.tag});
  @override State<_IndexedCategorySection> createState() => _IndexedCategorySectionState();
}
class _IndexedCategorySectionState extends State<_IndexedCategorySection> {
  String? _key;
  Future<List<_IndexedProduct>>? _future;
  @override Widget build(BuildContext context) {
    final source = widget.source;
    final shops = source._shops.where((s) => source._visible(s.data()) && source._open(s.data())).map((s) => s.id).toList()..sort();
    final key = '${shops.join("/")}:${widget.tag}';
    if (_key != key) { _key = key; _future = source._indexedRepository.preview(shops, widget.tag); }
    return FutureBuilder<List<_IndexedProduct>>(future: _future, builder: (context, snap) {
      if (source._loadingShops || snap.connectionState == ConnectionState.waiting) return const SizedBox(height: 80, child: Center(child: CircularProgressIndicator()));
      if (snap.hasError) return TextButton(onPressed: () => setState(() { _key = null; }), child: Text('Retry ${widget.title}'));
      final items = (snap.data ?? []).map((p) => source._product(p.doc)).where(source._eligibleProduct).toList();
      items.sort((a,b) => (_stock(b)>0?1:0).compareTo(_stock(a)>0?1:0));
      return source._renderSection(widget.title, widget.tag, items.take(12).toList());
    });
  }
}
