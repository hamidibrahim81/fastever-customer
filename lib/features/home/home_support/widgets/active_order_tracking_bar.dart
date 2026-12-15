part of '../../home_screen.dart';

// Active order tracking shortcut on the main FASTever home screen.
// Reads only the signed-in customer's master order_status documents.
class _ActiveOrderTrackingBar extends StatefulWidget {
  const _ActiveOrderTrackingBar();

  @override
  State<_ActiveOrderTrackingBar> createState() => _ActiveOrderTrackingBarState();
}

class _ActiveOrderTrackingBarState extends State<_ActiveOrderTrackingBar> {
  OverlayEntry? _miniEntry;
  Timer? _miniTimer;
  String? _miniOrderId;
  bool _miniVisible = false;
  Map<String, dynamic>? _miniData;

  @override
  void dispose() {
    _miniTimer?.cancel();
    _miniEntry?.remove();
    _miniEntry?.dispose();
    super.dispose();
  }

  void _dismissMini() {
    if (WidgetsBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _dismissMini();
      });
      return;
    }
    _miniTimer?.cancel();
    _miniTimer = null;
    _miniEntry?.remove();
    _miniEntry?.dispose();
    _miniEntry = null;
    if (mounted && _miniVisible) setState(() => _miniVisible = false);
  }

  void _showMiniIfNew(String id, Map<String, dynamic> data) {
    // Only announce a newly placed order; old active orders retain the bar.
    final created = _created(data);
    if (DateTime.now().difference(created).inSeconds > 90 ||
        DateTime.now().isBefore(created)) return;
    if (_miniOrderId == id) {
      _miniData = data;
      // A Firestore StreamBuilder can run during the build phase.
      // Defer overlay updates until the frame is complete.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _miniOrderId == id && _miniEntry != null) {
          _miniEntry!.markNeedsBuild();
        }
      });
      return;
    }
    _miniOrderId = id;
    _miniData = data;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _miniOrderId != id) return;
      _miniTimer?.cancel();
      _miniEntry?.remove();
      _miniEntry?.dispose();
      _miniVisible = true;
      _miniEntry = OverlayEntry(builder: (overlayContext) {
        final latest = _miniData ?? data;
        final status = _status(latest);
        final name = _partnerField(latest, false);
        final phone = _partnerField(latest, true);
        final assigned = _isPartnerAssigned(latest, name);
        return Positioned.fill(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Material(
                elevation: 18,
                color: const Color(0xFF111827),
                borderRadius: BorderRadius.circular(22),
                clipBehavior: Clip.antiAlias,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 22),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Align(
                      alignment: Alignment.topRight,
                      child: IconButton(
                        tooltip: 'Minimize to bottom tracking bar',
                        onPressed: _dismissMini,
                        icon: const Icon(Icons.close_rounded, color: Colors.white),
                      ),
                    ),
                    const Icon(Icons.delivery_dining_rounded,
                        color: Color(0xFFFFB800), size: 48),
                    const SizedBox(height: 8),
                    const Text('Your active order',
                        style: TextStyle(color: Colors.white, fontSize: 19,
                            fontWeight: FontWeight.w900)),
                    const SizedBox(height: 8),
                    Text(_label(status), textAlign: TextAlign.center,
                        style: const TextStyle(color: Color(0xFFFFB800),
                            fontSize: 15, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 10),
                    Text(assigned && name.isNotEmpty
                        ? 'Delivery partner: $name'
                        : 'Waiting for delivery partner assignment',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white70, fontSize: 13)),
                    const SizedBox(height: 18),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: () {
                          _dismissMini();
                          _openTracking(id);
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFFFB800),
                          foregroundColor: const Color(0xFF111827),
                          padding: const EdgeInsets.symmetric(vertical: 13),
                        ),
                        icon: const Icon(Icons.location_on_rounded),
                        label: const Text('Track Order',
                            style: TextStyle(fontWeight: FontWeight.w800)),
                      ),
                    ),
                    if (assigned && phone.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: () => _callPartner(phone),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white,
                            side: const BorderSide(color: Color(0xFF16A34A)),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                          ),
                          icon: const Icon(Icons.call_rounded,
                              color: Color(0xFF4ADE80)),
                          label: const Text('Call Delivery Partner'),
                        ),
                      ),
                    ],
                  ]),
                ),
              ),
            ),
          ),
        );
      });
      Overlay.of(context).insert(_miniEntry!);
      if (mounted) setState(() {});
      _miniTimer = Timer(const Duration(seconds: 5), _dismissMini);
    });
  }


  static const _finished = <String>{
    'delivered', 'cancelled', 'canceled', 'rejected', 'failed',
    'refunded', 'completed',
  };

  static String _status(Map<String, dynamic> data) =>
      (data['status'] ?? 'pending').toString().trim().toLowerCase();

  static DateTime _created(Map<String, dynamic> data) {
    final value = data['timestamp'];
    if (value is Timestamp) return value.toDate();
    final fallback = data['createdAt'];
    if (fallback is Timestamp) return fallback.toDate();
    return DateTime.tryParse(fallback?.toString() ?? '') ??
        DateTime.fromMillisecondsSinceEpoch(0);
  }

  static String _label(String status) {
    switch (status) {
      case 'pending': return 'Order placed';
      case 'accepted': case 'confirmed': return 'Order confirmed';
      case 'preparing': case 'preparation': return 'Preparing your order';
      case 'ready': return 'Ready for pickup';
      case 'partner_accepted': case 'assigned': return 'Delivery partner assigned';
      case 'arrived_at_pickup': return 'Partner at restaurant';
      case 'picked': case 'picked_up': case 'out_for_delivery':
      case 'on_the_way': return 'On the way to you';
      default: return status.replaceAll('_', ' ');
    }
  }

  static String _value(dynamic value) => value == null ? '' : value.toString().trim();

  static Map<String, dynamic> _map(dynamic value) =>
      value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};

  static String _partnerField(Map<String, dynamic> data, bool phone) {
    final partner = _map(data['deliveryPartner']);
    final delivery = _map(data['deliveryOrder']);
    final nested = _map(delivery['deliveryPartner']);
    final keys = phone
        ? <String>['driverPhone', 'deliveryPartnerPhone', 'partnerPhone', 'phone', 'phoneNumber', 'mobile']
        : <String>['driverName', 'deliveryPartnerName', 'partnerName', 'name', 'fullName'];
    for (final source in [data, partner, delivery, nested]) {
      for (final key in keys) {
        final value = _value(source[key]);
        if (value.isNotEmpty && value.toLowerCase() != 'null' &&
            value.toLowerCase() != 'unassigned') return value;
      }
    }
    return '';
  }

  static bool _isPartnerAssigned(Map<String, dynamic> data, String name) {
    final partnerId = _value(data['deliveryPartnerId']);
    final driverId = _value(data['driverId']);
    return (partnerId.isNotEmpty && partnerId.toLowerCase() != 'null') ||
        (driverId.isNotEmpty && driverId.toLowerCase() != 'null') ||
        (name.isNotEmpty && name.toLowerCase() != 'delivery partner');
  }

  void _openTracking(String id) {
    if (!mounted) return;
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => TrackOrderScreen(orderId: id),
    ));
  }

  Future<void> _callPartner(String phone) async {
    final number = phone.replaceAll(RegExp(r'[^0-9+]'), '');
    if (number.isEmpty) return;
    try {
      await launchUrl(Uri(scheme: 'tel', path: number));
    } catch (e) {
      debugPrint('Unable to open phone dialer: $e');
    }
  }

  String? _streamUid;
  Stream<QuerySnapshot<Map<String, dynamic>>>? _orderStream;

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      _streamUid = null;
      _orderStream = null;
      return const SizedBox.shrink();
    }
    if (_streamUid != user.uid) {
      _streamUid = user.uid;
      _orderStream = FirebaseFirestore.instance.collection('order_status')
          .where('userId', isEqualTo: user.uid).snapshots();
    }
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _orderStream,
      builder: (context, snapshot) {
        if (!snapshot.hasData || snapshot.hasError) {
          return const SizedBox.shrink();
        }
        final active = snapshot.data!.docs.where((doc) {
          final status = _status(doc.data());
          return !_finished.contains(status);
        }).toList()
          ..sort((a, b) => _created(b.data()).compareTo(_created(a.data())));
        if (active.isEmpty) return const SizedBox.shrink();
        final order = active.first;
        final status = _status(order.data());
        final orderId = order.id;
        final partnerName = _partnerField(order.data(), false);
        final partnerPhone = _partnerField(order.data(), true);
        _showMiniIfNew(orderId, order.data());
        if (_miniVisible) return const SizedBox.shrink();
        final assigned = _isPartnerAssigned(order.data(), partnerName);
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 5, 12, 10),
            child: Material(
              color: const Color(0xFF111827),
              elevation: 8,
              borderRadius: BorderRadius.circular(17),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => _openTracking(orderId),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                  child: Row(
                    children: [
                      const Icon(Icons.delivery_dining_rounded,
                          color: Color(0xFFFFB800), size: 29),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(_label(status),
                                maxLines: 1, overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: Colors.white,
                                    fontSize: 14, fontWeight: FontWeight.w800)),
                            const SizedBox(height: 3),
                            Text(assigned && partnerName.isNotEmpty
                                ? 'Partner: $partnerName'
                                : active.length > 1
                                    ? '${active.length} active orders ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬ÃƒÂ¢Ã¢â‚¬Å¾Ã‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â¦ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â· Tap to track latest'
                                    : 'Tap to track your delivery',
                                maxLines: 1, overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: Colors.white70,
                                    fontSize: 11)),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (assigned && partnerPhone.isNotEmpty) ...[
                        IconButton(
                          tooltip: 'Call delivery partner',
                          onPressed: () => _callPartner(partnerPhone),
                          icon: const Icon(Icons.call_rounded, color: Colors.white),
                          style: IconButton.styleFrom(
                            backgroundColor: const Color(0xFF16A34A),
                          ),
                        ),
                        const SizedBox(width: 6),
                      ],
                      TextButton(
                        onPressed: () => _openTracking(orderId),
                        style: TextButton.styleFrom(
                          foregroundColor: const Color(0xFFFFB800),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                        ),
                        child: const Text('Track Order',
                            style: TextStyle(fontWeight: FontWeight.w800,
                                fontSize: 12)),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

