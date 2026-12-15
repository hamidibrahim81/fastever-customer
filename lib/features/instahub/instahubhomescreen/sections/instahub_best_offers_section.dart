part of '../../InstantOrderHomeScreen.dart';
class _BestOffersSection extends StatelessWidget {
  final _InstantOrderHomeScreenState source;
  const _BestOffersSection({required this.source});
  @override Widget build(BuildContext context) => _IndexedCategorySection(source: source, title: 'Best Offers', tag: 'best_offer');
}
