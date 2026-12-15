part of '../../InstantOrderHomeScreen.dart';
class _TopSellingSection extends StatelessWidget {
  final _InstantOrderHomeScreenState source;
  const _TopSellingSection({required this.source});
  @override Widget build(BuildContext context) => _IndexedCategorySection(source: source, title: 'Top Selling', tag: 'top_sell');
}
