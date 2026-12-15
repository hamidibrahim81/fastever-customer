part of '../../home_screen.dart';

extension _HomeHeader on _HomeScreenState {
  Widget _buildHeaderQuickServices(double cardHeight) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.only(right: math.min(150.0, MediaQuery.sizeOf(context).width * .40)),
            child: const Text('Quick Services', maxLines: 1, overflow: TextOverflow.ellipsis,
              style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w800)),
          ),
          const SizedBox(height: 2),
          Padding(
            padding: EdgeInsets.only(right: math.min(150.0, MediaQuery.sizeOf(context).width * .40)),
            child: const Text('Fast on-demand delivery at your doorstep',
              maxLines: 1, overflow: TextOverflow.ellipsis,
              style: TextStyle(color: Colors.white70, fontSize: 11)),
          ),
          const SizedBox(height: 10),
          GridView.builder(
            padding: EdgeInsets.zero,
            shrinkWrap: true,
            primary: false,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              crossAxisSpacing: 10,
              mainAxisExtent: cardHeight,
            ),
            itemCount: math.min(3, services.length),
              itemBuilder: (context, index) {
                  final item = services[index];
                  return _QuickServicePulseCard(
                    key: ValueKey('quick-service-${item['key']}'),
                    index: index,
                    child: RepaintBoundary(
                      child: GestureDetector(
                        onTap: () => _handleServiceTap(
                          item['key'],
                          item['title'],
                          item['screen'],
                          requiresAuth: item['requiresAuth'] ?? false,
                        ),
                        child: Semantics(
                          button: true,
                          label: item['title'] as String,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(16),
                            child: SizedBox.expand(
                              child: Image.asset(
                                item['image'] as String,
                                fit: BoxFit.cover,
                                cacheWidth: 360,
                                excludeFromSemantics: true,
                                errorBuilder: (context, error, stackTrace) =>
                                    const ColoredBox(
                                  color: Color(0xFFF3F4F6),
                                  child: Center(
                                    child: Icon(Icons.broken_image_outlined,
                                        color: AppColors.textLight),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
          ),
        ],
      ),
    );
  }

  PreferredSizeWidget _buildHomeHeader(double quickCardHeight) => AppBar(
        automaticallyImplyLeading: false,
        toolbarHeight: 0,
        backgroundColor: const Color(0xFF092E34),
        surfaceTintColor: Colors.transparent,
        flexibleSpace: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF092E34), Color(0xFF14565C)],
            ),
            borderRadius: BorderRadius.vertical(bottom: Radius.circular(24)),
          ),
        ),
        elevation: 0,
        systemOverlayStyle: SystemUiOverlayStyle.light,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(bottom: Radius.circular(24)),
        ),
        bottom: PreferredSize(
          preferredSize: Size.fromHeight(178 + quickCardHeight + 65 + 162 + 16),
          child: Stack(
            children: [
              Padding(
            padding: const EdgeInsets.fromLTRB(0, 24, 0, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      const Icon(Icons.location_on_outlined,
                          color: Colors.white70, size: 15),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(_currentLocation,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white70, fontSize: 11)),
                      ),
                      SizedBox(width: math.min(150.0, MediaQuery.sizeOf(context).width * .40)),
                    ],
                  ),
                ),
                _buildHeaderQuickServices(quickCardHeight),
                if (services.length > 3)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                    child: _ExploreMoreAnimatedCard(
                      image: services[3]['image'],
                      onTap: () => _handleServiceTap(
                        services[3]['key'],
                        services[3]['title'],
                        services[3]['screen'],
                        requiresAuth: services[3]['requiresAuth'] ?? false,
                      ),
                    ),
                  ),
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 6, 16, 7),
                  child: Text('Explore More Services',
                    style: TextStyle(color: Colors.white, fontSize: 15,
                      fontWeight: FontWeight.w800)),
                ),
                _LoopingExploreServicesStrip(
                  services: exploreServices,
                  onServiceTap: (service) => _handleServiceTap(
                    service['key'] as String,
                    service['title'] as String,
                    service['screen'] as Widget?,
                    requiresAuth: service['requiresAuth'] as bool? ?? true,
                  ),
                ),
              ],
            ),
              ),
              const Positioned.fill(child: _HomeFestiveLayer()),
            ],
          ),
        ),
      );

}
