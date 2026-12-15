part of '../../InstantOrderHomeScreen.dart';

class InstaHubAllProductsScreen extends StatefulWidget {
  final _InstantOrderHomeScreenState source;
  const InstaHubAllProductsScreen({super.key, required this.source});
  @override
  State<InstaHubAllProductsScreen> createState() => _InstaHubAllProductsScreenState();
}

class _InstaHubAllProductsScreenState extends State<InstaHubAllProductsScreen> {
  final _search = TextEditingController();
  Timer? _debounce;
  String _query = '', _category = 'all', _sort = 'default';
  bool _offers = false, _inStock = false;
  int _limit = 25;
  static const _navy = Color(0xFF172D49);
  @override
  void dispose() { _debounce?.cancel(); _search.dispose(); super.dispose(); }
  void _change(VoidCallback action) => setState(() { action(); _limit = 25; });
  List<Map<String, dynamic>> _products() {
    final source = widget.source;
    final ids = source._shops.where((s) => source._visible(s.data()) && source._open(s.data())).map((s) => s.id).toSet();
    final items = source._cachedDocs.map(source._product).where((p) {
      if (!ids.contains(p['shopId']) || !source._matchesTag(p, _category)) return false;
      if (_inStock && _stock(p) == 0) return false;
      final v = _displayVariant(p);
      if (_offers && !(_number(v['mrp']) > _number(v['selling_price']) && _number(v['selling_price']) > 0)) return false;
      return '${p['name']} ${p['category']} ${source._tags(p).join(' ')} ${_variants(p).map(_label).join(' ')}'.toLowerCase().contains(_query);
    }).toList();
    items.sort((a,b) {
      final stock = (_stock(b)>0 ? 1:0).compareTo(_stock(a)>0 ? 1:0);
      if (stock != 0) return stock;
      final x = _number(_displayVariant(a)['selling_price']);
      final y = _number(_displayVariant(b)['selling_price']);
      final order = _sort == 'low' ? x.compareTo(y) : _sort == 'high' ? y.compareTo(x) : 0;
      return order != 0 ? order : '${a['name']}'.compareTo('${b['name']}');
    });
    return items;
  }
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.white,
    appBar: AppBar(backgroundColor: _navy, foregroundColor: Colors.white, title: const Text('Explore InstaHub', style: TextStyle(fontWeight: FontWeight.w800))),
    body: SafeArea(child: Stack(children: [ValueListenableBuilder<int>(valueListenable: widget.source._catalogRevision, builder: (_, __, ___) {
      final products = _products();
      final source = widget.source;
      return CustomScrollView(slivers: [
        SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.all(14), child: Column(children: [
          TextField(controller: _search, onChanged: (v) { _debounce?.cancel(); _debounce = Timer(const Duration(milliseconds: 350), () { if (mounted) _change(() => _query = v.trim().toLowerCase()); }); }, decoration: InputDecoration(hintText: 'Search all products...', prefixIcon: const Icon(Icons.search), filled: true, fillColor: const Color(0xFFF4F5F7), border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none))),
          const SizedBox(height: 10),
          SizedBox(height: 42, child: ListView(scrollDirection: Axis.horizontal, children: [
            ChoiceChip(label: const Text('All'), selected: _category == 'all', onSelected: (_) => _change(() => _category = 'all')),
            for (final c in source.categories) Padding(padding: const EdgeInsets.only(left: 6), child: ChoiceChip(label: Text('${c['name']}'), selected: _category == c['tag'], onSelected: (_) => _change(() => _category = '${c['tag']}'))),
          ])),
          Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            FilterChip(label: const Text('Offers'), selected: _offers, onSelected: (v) => _change(() => _offers = v)),
            FilterChip(label: const Text('In stock'), selected: _inStock, onSelected: (v) => _change(() => _inStock = v)),
            DropdownButton<String>(value: _sort, items: const [DropdownMenuItem(value: 'default', child: Text('Sort')), DropdownMenuItem(value: 'low', child: Text('Price: low first')), DropdownMenuItem(value: 'high', child: Text('Price: high first'))], onChanged: (v) { if (v != null) _change(() => _sort = v); }),
          ]),
          Align(alignment: Alignment.centerLeft, child: Text('${products.length} products', style: const TextStyle(fontWeight: FontWeight.w700))),
        ]))),
        if (source._loadingShops || source._isLoadingItems) const SliverToBoxAdapter(child: LinearProgressIndicator(color: _navy)),
        if (source._shopError != null || source._itemError != null) SliverToBoxAdapter(child: TextButton(onPressed: source._listenData, child: const Text('Some products could not load. Retry'))),
        if (products.isEmpty && !source._loadingShops && !source._isLoadingItems) const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.all(32), child: Center(child: Text('No products found')))),
        SliverPadding(padding: const EdgeInsets.symmetric(horizontal: 14), sliver: SliverGrid(delegate: SliverChildBuilderDelegate((_, i) { final p = products[i]; return _HomeItemCard(key: ValueKey('${p['shopId']}/${p['id']}'), item: p); }, childCount: products.length < _limit ? products.length : _limit), gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, mainAxisExtent: 270, crossAxisSpacing: 10, mainAxisSpacing: 10))),
        if (products.length > _limit) SliverToBoxAdapter(child: Center(child: OutlinedButton(onPressed: () => setState(() => _limit += 25), child: const Text('Load More Products')))),
        const SliverToBoxAdapter(child: SizedBox(height: 130)),
      ]);
    }), widget.source._buildFloatingCartBar()])),
  );
}
