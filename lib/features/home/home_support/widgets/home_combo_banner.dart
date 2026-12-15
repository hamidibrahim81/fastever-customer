part of '../../home_screen.dart';

// ----------------------------------------------------------------------
          // 2. Popular Combo Deals Banner (STRICTLY "combo_deals" with In-Place Cross-Fade)
// ----------------------------------------------------------------------
class PopularComboDealsBannerCard extends StatefulWidget {
  const PopularComboDealsBannerCard({super.key});

  @override
  State<PopularComboDealsBannerCard> createState() =>
      _PopularComboDealsBannerCardState();
}

class _PopularComboDealsBannerCardState
    extends State<PopularComboDealsBannerCard> {
  int _currentIndex = 0;
  Timer? _timer;
  int _rotatingCount = 0;
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _menuStream;

  @override
  void initState() {
    super.initState();
    _menuStream = FirebaseFirestore.instance
        .collectionGroup('menu')
        .where('tags', arrayContains: 'combo_deals')
        .limit(15)
        .snapshots();
  }

  void _startTimer(int itemCount) {
    if (itemCount == _rotatingCount) return;
    _rotatingCount = itemCount;
    _timer?.cancel();
    if (itemCount <= 1) return;
    _timer = Timer.periodic(const Duration(seconds: 4), (timer) {
      if (mounted && TickerMode.of(context)) {
        setState(() {
          _currentIndex = (_currentIndex + 1) % itemCount;
        });
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot>(
      stream: _menuStream,
      builder: (context, snapshot) {
        if (snapshot.hasError) return const SizedBox.shrink();

        if (snapshot.connectionState == ConnectionState.waiting) {
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Shimmer.fromColors(
              baseColor: Colors.grey.shade200,
              highlightColor: Colors.grey.shade50,
              child: Container(
                height: 165,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(24),
                ),
              ),
            ),
          );
        }

        final docs = (snapshot.data?.docs ?? []).where((d) {
          final data = d.data() as Map<String, dynamic>;
          final tags = data['tags'];
          if (tags is List) {
            return tags.contains('combo_deals');
          }
          return false;
        }).toList();

        if (docs.isEmpty) {
          _startTimer(0);
          return const SizedBox.shrink();
        }

        if (_currentIndex >= docs.length) {
          _currentIndex = 0;
        }

        _startTimer(docs.length);

        final currentDoc = docs[_currentIndex];
        final item = currentDoc.data() as Map<String, dynamic>;
        final String name = item['name'] ?? item['title'] ?? 'Combo Deal';
        final double price = parseDouble(item['price']);
        final double mrp = parseDouble(
          item['mrp'] ?? item['promoOfferPrice'] ?? price,
        );
        final String imageUrl = (item['imageUrl'] ?? item['image'] ?? '')
            .toString();

        String discountBadge = "MEGA COMBO";
        if (mrp > price && mrp > 0) {
          final int percent = (((mrp - price) / mrp) * 100).round();
          if (percent > 0) discountBadge = "$percent% OFF";
        }

        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: GestureDetector(
            onTap: () {
              if (!requireLoginGlobal("Please login to view combo deals")) {
                return;
              }
              GlobalLoader.run(
                duration: const Duration(milliseconds: 1800),
                task: () async {
                  if (mounted) {
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const ComboScreen()),
                    );
                  }
                },
              );
            },
            child: Container(
              height: 165,
              decoration: BoxDecoration(
                color: AppColors.primary,
                borderRadius: BorderRadius.circular(24),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.08),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(24),
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 600),
                        transitionBuilder: (child, animation) {
                          return FadeTransition(
                            opacity: animation,
                            child: child,
                          );
                        },
                        child: imageUrl.isNotEmpty
                            ? CachedNetworkImage(
                                key: ValueKey<String>(imageUrl),
                                imageUrl: imageUrl,
                                memCacheWidth: _HomeCacheService.wideImageWidth,
                                fit: BoxFit.cover,
                                width: double.infinity,
                                height: double.infinity,
                                placeholder: (_, __) =>
                                    Container(color: AppColors.primary),
                                errorWidget: (_, __, ___) =>
                                    Container(color: AppColors.primary),
                              )
                            : Container(
                                key: const ValueKey<String>('empty_combo_img'),
                                color: AppColors.primary,
                              ),
                      ),
                    ),
                    Positioned.fill(
                      child: Container(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.transparent,
                              Colors.black.withOpacity(0.85),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.offer,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              discountBadge,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w900,
                                fontSize: 10,
                                letterSpacing: 0.5,
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          AnimatedSwitcher(
                            duration: const Duration(milliseconds: 400),
                            child: Text(
                              name,
                              key: ValueKey<String>(name),
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                                letterSpacing: -0.3,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              Text(
                                "Rs. ${price.toInt()}",
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 15,
                                ),
                              ),
                              if (mrp > price) ...[
                                const SizedBox(width: 8),
                                Text(
                                  "Rs. ${mrp.toInt()}",
                                  style: TextStyle(
                                    color: Colors.white.withOpacity(0.6),
                                    fontSize: 12,
                                    decoration: TextDecoration.lineThrough,
                                  ),
                                ),
                              ],
                              const Spacer(),
                              const Text(
                                "Order Combo >",
                                style: TextStyle(
                                  color: AppColors.offer,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

