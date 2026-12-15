part of '../../home_screen.dart';

// ----------------------------------------------------------------------
          // 1. Popular Offers Banner (STRICTLY "bigdeal" with In-Place Cross-Fade)
// ----------------------------------------------------------------------
class PopularOffersBannerCard extends StatefulWidget {
  final String offerTag;
  const PopularOffersBannerCard({super.key, this.offerTag = 'bigdeal'});

  @override
  State<PopularOffersBannerCard> createState() =>
      _PopularOffersBannerCardState();
}

class _PopularOffersBannerCardState extends State<PopularOffersBannerCard> {
  int _currentIndex = 0;
  Timer? _timer;
  int _rotatingCount = 0;
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _menuStream;

  @override
  void initState() {
    super.initState();
    _menuStream = FirebaseFirestore.instance
        .collectionGroup('menu')
        .where('tags', arrayContains: widget.offerTag)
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
            return tags.contains(widget.offerTag);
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
        final data = currentDoc.data() as Map<String, dynamic>;
        final String name = data['name'] ?? 'Big Deal';
        final double price = parseDouble(data['price']);
        final double originalPrice = parseDouble(
          data['mrp'] ?? data['originalPrice'],
        );
        final String imageUrl = (data['imageUrl'] ?? data['image'] ?? '')
            .toString();

        String discountBadge = "BIG DEAL";
        if (originalPrice > price && originalPrice > 0) {
          final int percent = (((originalPrice - price) / originalPrice) * 100)
              .round();
          if (percent > 0) discountBadge = "$percent% OFF";
        }

        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: GestureDetector(
            onTap: () {
              if (!requireLoginGlobal("Please login to view offers")) return;
              GlobalLoader.run(
                duration: const Duration(milliseconds: 1800),
                task: () async {
                  if (mounted) {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => OfferScreen(
                          title: "Today's Big Deals",
                          offerTag: 'bigdeal',
                        ),
                      ),
                    );
                  }
                },
              );
            },
            child: Container(
              height: 165,
              decoration: BoxDecoration(
                color: const Color(0xFF1A1E43),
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
                                    Container(color: const Color(0xFF1A1E43)),
                                errorWidget: (_, __, ___) =>
                                    Container(color: const Color(0xFF1A1E43)),
                              )
                            : Container(
                                key: const ValueKey<String>('empty_image'),
                                color: const Color(0xFF1A1E43),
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
                              color: AppColors.accent,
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
                              if (originalPrice > price) ...[
                                const SizedBox(width: 8),
                                Text(
                                  "Rs. ${originalPrice.toInt()}",
                                  style: TextStyle(
                                    color: Colors.white.withOpacity(0.6),
                                    fontSize: 12,
                                    decoration: TextDecoration.lineThrough,
                                  ),
                                ),
                              ],
                              const Spacer(),
                              const Text(
                                "View Deals >",
                                style: TextStyle(
                                  color: AppColors.accent,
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

