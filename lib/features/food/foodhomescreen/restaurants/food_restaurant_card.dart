import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:shimmer/shimmer.dart';
import 'food_restaurant_model.dart';
import 'food_restaurant_repository.dart';

class FoodRestaurantCard extends StatefulWidget {
  final FoodRestaurantModel restaurant;
  final Future<void> Function() onTap;
  const FoodRestaurantCard({super.key, required this.restaurant, required this.onTap});
  @override
  State<FoodRestaurantCard> createState() => _FoodRestaurantCardState();
}
class _FoodRestaurantCardState extends State<FoodRestaurantCard> with WidgetsBindingObserver {
  final _repository = FoodRestaurantRepository.instance;
  List<String> _imageUrls = [];
  int _currentImageIndex = 0;
  Timer? _rotationTimer;
  ScrollPosition? _scroll;
  bool _isLoadingImages = true, _failed = false, _loading = false;
  bool _active = true, _routeActive = true, _ticker = true, _visible = false;
  bool _scheduled = false, _opening = false, _reduceMotion = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final state = WidgetsBinding.instance.lifecycleState;
    _active = state == null || state == AppLifecycleState.resumed;
    final cached = _repository.cached(widget.restaurant.id);
    if (cached != null) { _imageUrls = cached; _isLoadingImages = false; }
    _scheduleCheck();
  }
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _ticker = TickerMode.of(context);
    _routeActive = ModalRoute.of(context)?.isCurrent ?? true;
    _reduceMotion = MediaQuery.of(context).disableAnimations;
    final next = Scrollable.maybeOf(context)?.position;
    if (!identical(next, _scroll)) {
      _scroll?.removeListener(_scheduleCheck); _scroll = next;
      _scroll?.addListener(_scheduleCheck);
    }
    _scheduleCheck();
  }
  void _scheduleCheck() {
    if (_scheduled || !mounted) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (!mounted) return;
      final object = context.findRenderObject();
      bool visible = false;
      if (object is RenderBox && object.attached && object.hasSize) {
        final RenderObject? viewport = RenderAbstractViewport.maybeOf(object);
        if (viewport is RenderBox && viewport.attached && viewport.hasSize) {
          final rect = MatrixUtils.transformRect(object.getTransformTo(viewport), Offset.zero & object.size);
          final intersection = rect.intersect(Offset.zero & viewport.size);
          visible = !intersection.isEmpty && intersection.height >= object.size.height * .15;
        }
      }
      if (_visible != visible) setState(() => _visible = visible);
      if (_canRun && _isLoadingImages && !_loading) _load();
      _syncRotation();
    });
  }
  bool get _canRun => mounted && _active && _routeActive && _ticker && _visible && !_opening;
  Future<void> _load() async {
    if (_loading || !mounted) return;
    _loading = true;
    setState(() { _isLoadingImages = true; _failed = false; });
    try {
      final urls = await _repository.load(widget.restaurant.id);
      if (!mounted) return;
      setState(() { _imageUrls = urls; _currentImageIndex = 0; _isLoadingImages = false; });
    } catch (_) {
      if (mounted) setState(() { _failed = true; _isLoadingImages = false; });
    } finally { _loading = false; if (mounted) _syncRotation(); }
  }
  void _syncRotation() {
    if (!_canRun || _reduceMotion || _imageUrls.length <= 1) {
      _rotationTimer?.cancel(); _rotationTimer = null; return;
    }
    _rotationTimer ??= Timer.periodic(const Duration(milliseconds: 3500), (_) {
      if (!_canRun) { _syncRotation(); return; }
      setState(() => _currentImageIndex = (_currentImageIndex + 1) % _imageUrls.length);
    });
  }
  Future<void> _open() async {
    if (_opening) return;
    _opening = true; _syncRotation();
    try { await widget.onTap(); }
    finally { _opening = false; if (mounted) _scheduleCheck(); }
  }
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _active = state == AppLifecycleState.resumed;
    _syncRotation(); _scheduleCheck();
  }
  @override
  void didChangeMetrics() => _scheduleCheck();
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _scroll?.removeListener(_scheduleCheck);
    _rotationTimer?.cancel(); super.dispose();
  }
  Widget _detail(IconData icon, String label) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, size: 16, color: const Color(0xFF742C40)),
      const SizedBox(width: 4),
      Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF51464B))),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    _scheduleCheck();
    return TickerMode(enabled: _canRun, child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(22),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF381421).withOpacity(0.09),
              blurRadius: 16,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(22),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: _open,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Stack(
                    children: [
                      _isLoadingImages
                          ? Shimmer.fromColors(
                              baseColor: Colors.grey.shade200,
                              highlightColor: Colors.grey.shade50,
                              child: Container(
                                height: 172,
                                color: Colors.white,
                              ),
                            )
                          : AnimatedSwitcher(
                              duration: const Duration(milliseconds: 650),
                              switchInCurve: Curves.easeIn,
                              switchOutCurve: Curves.easeOut,
                              transitionBuilder: (child, animation) {
                                return FadeTransition(opacity: animation, child: child);
                              },
                              child: _imageUrls.isNotEmpty
                                  ? CachedNetworkImage(
                                      key: ValueKey<String>(
                                        _imageUrls[_currentImageIndex],
                                      ),
                                      imageUrl: _imageUrls[_currentImageIndex],
                                      memCacheWidth: 600,
                                      
                                      height: 172,
                                      width: double.infinity,
                                      fit: BoxFit.cover,
                                      placeholder: (context, url) =>
                                          Shimmer.fromColors(
                                        baseColor: Colors.grey.shade200,
                                        highlightColor: Colors.grey.shade50,
                                        child: Container(
                                          height: 172,
                                          color: Colors.white,
                                        ),
                                      ),
                                      errorWidget: (context, url, error) {
                                        return Container(
                                          height: 172,
                                          color: Colors.grey[100],
                                          child: const Center(
                                            child: Icon(
                                              Icons.broken_image,
                                              color: Colors.grey,
                                            ),
                                          ),
                                        );
                                      },
                                    )
                                  : Container(
                                      key: const ValueKey<String>('placeholder'),
                                      height: 172,
                                      width: double.infinity,
                                      color: Colors.grey[100],
                                      child: Center(
                                        child: Text(
                                          _failed ? 'Unable to load images' : 'No images available',
                                          style: TextStyle(
                                            color: Colors.grey,
                                            fontSize: 12,
                                          ),
                                        ),
                                      ),
                                    ),
                            ),
                      if (_failed)
                        Positioned(bottom: 8, left: 8, child: TextButton(
                          onPressed: _load, child: const Text('Retry'))),
                      Positioned.fill(
                        child: IgnorePointer(child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Colors.transparent,
                                Colors.black.withOpacity(0.04),
                              ],
                            ),
                          ),
                        )),
                      ),
                      if (!widget.restaurant.isOpen)
                        Positioned.fill(child: IgnorePointer(child: ColoredBox(
                          color: Colors.black54,
                          child: Center(child: Text('RESTAURANT CLOSED',
                            style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16))),
                        ))),
                      if (_imageUrls.length > 1)
                        Positioned(
                          bottom: 8,
                          right: 10,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                            decoration: BoxDecoration(
                              color: Colors.black.withOpacity(0.45),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: List.generate(
                                _imageUrls.length > 5 ? 5 : _imageUrls.length,
                                (idx) => Container(
                                  margin: const EdgeInsets.symmetric(horizontal: 2),
                                  width: _currentImageIndex % (_imageUrls.length > 5 ? 5 : _imageUrls.length) == idx ? 6 : 4,
                                  height: _currentImageIndex % (_imageUrls.length > 5 ? 5 : _imageUrls.length) == idx ? 6 : 4,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: _currentImageIndex % (_imageUrls.length > 5 ? 5 : _imageUrls.length) == idx
                                        ? Colors.white
                                        : Colors.white54,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Expanded(child: Text(widget.restaurant.name, maxLines: 2, overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: Color(0xFF381421), letterSpacing: -0.4))),
                        const SizedBox(width: 8),
                        Container(padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                          decoration: BoxDecoration(color: const Color(0xFF237B48), borderRadius: BorderRadius.circular(9)),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            const Icon(Icons.star_rounded, size: 15, color: Colors.white),
                            const SizedBox(width: 3),
                            Text(widget.restaurant.rating.toStringAsFixed(1), style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700)),
                          ])),
                      ]),
                      if (widget.restaurant.cuisine.trim().isNotEmpty) ...[
                        const SizedBox(height: 5),
                        Text(widget.restaurant.cuisine, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: Color(0xFF756970))),
                      ],
                      const Divider(height: 20, color: Color(0xFFEEE7E9)),
                      Row(children: [
                        Expanded(child: Wrap(spacing: 12, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                          _detail(Icons.access_time_rounded, '${widget.restaurant.deliveryTime} mins'),
                          _detail(Icons.location_on_outlined, '${widget.restaurant.distance.toStringAsFixed(1)} km'),
                        ])),
                        const SizedBox(width: 8),
                        Container(width: 36, height: 36, decoration: const BoxDecoration(color: Color(0xFF742C40), shape: BoxShape.circle),
                          child: const Icon(Icons.arrow_outward_rounded, color: Colors.white, size: 19)),
                      ]),
                    ]),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ));
  }
}
