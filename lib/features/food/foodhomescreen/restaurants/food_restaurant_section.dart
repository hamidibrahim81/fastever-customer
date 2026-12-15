import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:geolocator/geolocator.dart';
import 'food_restaurant_model.dart';
import 'food_restaurant_card.dart';

class FoodRestaurantSection extends StatefulWidget {
  final List<DocumentSnapshot> restaurants;
  final Position position;
  final Future<void> Function(String id) onRestaurantTap;
  const FoodRestaurantSection({super.key, required this.restaurants,
    required this.position, required this.onRestaurantTap});
  @override
  State<FoodRestaurantSection> createState() => _FoodRestaurantSectionState();
}
class _FoodRestaurantSectionState extends State<FoodRestaurantSection> {
  late List<FoodRestaurantModel> _items;
  int _limit = 10;
  bool _opening = false;
  void _prepare() { _items = FoodRestaurantModel.prepare(widget.restaurants, widget.position); }
  @override
  void initState() { super.initState(); _prepare(); }
  @override
  void didUpdateWidget(covariant FoodRestaurantSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.restaurants, widget.restaurants) ||
        oldWidget.position.latitude != widget.position.latitude ||
        oldWidget.position.longitude != widget.position.longitude) { _prepare(); }
  }
  Future<void> _open(String id) async {
    if (_opening) return;
    _opening = true;
    try { await widget.onRestaurantTap(id); }
    catch (e) { if (mounted) ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      const SnackBar(content: Text('Unable to open restaurant. Please try again.'))); }
    finally { _opening = false; }
  }
  @override
  Widget build(BuildContext context) {
    if (_items.isEmpty) return const SliverToBoxAdapter(child: Center(child: Text('No nearby restaurants found.')));
    final count = _items.length < _limit ? _items.length : _limit;
    final more = count < _items.length;
    final indices = {for (var i = 0; i < count; i++) _items[i].id: i};
    return SliverList(delegate: SliverChildBuilderDelegate((context, index) {
      if (index == count) return Padding(padding: const EdgeInsets.symmetric(vertical: 16),
        child: Center(child: OutlinedButton(onPressed: () => setState(() => _limit += 10),
          child: const Text('Load More Restaurants'))));
      final item = _items[index];
      return FoodRestaurantCard(key: ValueKey(item.id), restaurant: item, onTap: () => _open(item.id));
    }, childCount: count + (more ? 1 : 0), addAutomaticKeepAlives: false,
      findChildIndexCallback: (key) => key is ValueKey<String> ? indices[key.value] : null));
  }
}
