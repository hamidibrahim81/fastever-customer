part of '../../home_screen.dart';

extension _HomeLocationController on _HomeScreenState {
  Future<void> _loadServiceLocations() async {
    if (_serviceLocationsLoaded) return;
    try {
      final snap = await FirebaseFirestore.instance
          .collection('service_areas')
          .get()
          .timeout(const Duration(seconds: 10));
      _serviceLocations = snap.docs.map((d) {
        final data = d.data();
        return _ServiceLocation(
          name: data['name']?.toString() ?? '',
          latitude: parseDouble(data['latitude']),
          longitude: parseDouble(data['longitude']),
          radiusKm: parseDouble(data['radiusKm']),
        );
      }).where((area) =>
          area.latitude.isFinite && area.longitude.isFinite &&
          area.latitude >= -90 && area.latitude <= 90 &&
          area.longitude >= -180 && area.longitude <= 180 &&
          area.radiusKm.isFinite && area.radiusKm > 0).toList();
      _serviceLocationsLoaded = true;
      _serviceAreaLoadFailed = false;
    } catch (e) {
      _serviceAreaLoadFailed = true;
      debugPrint('Error compiling perimeter maps: $e');
    }
  }

  bool _isInsideAnyServiceLocation(Position pos) {
    const bufferKm = 0.05;
    for (final loc in _serviceLocations) {
      final distanceKm =
          Geolocator.distanceBetween(
            pos.latitude,
            pos.longitude,
            loc.latitude,
            loc.longitude,
          ) /
          1000;
      if (distanceKm <= loc.radiusKm + bufferKm) return true;
    }
    return false;
  }

  Future<void> _initGate() async {
    if (_gateInitializing || !mounted) return;
    _gateInitializing = true;
    final generation = ++_locationGeneration;
    // An explicit re-check switches back to the customer's actual GPS.
    _manualAreaSelected = false;
    try {
      _updateHome(() {
        _gateState = GateState.loading;
        _isLoadingLocation = true;
      });

      Position? position;
      await Future.wait<void>([
        _loadServiceLocations(),
        () async {
          if (await _ensureLocationAvailable()) {
            position = await Geolocator.getCurrentPosition(
              locationSettings: const LocationSettings(
                accuracy: LocationAccuracy.high,
                timeLimit: Duration(seconds: 12),
              ),
            );
          }
        }(),
      ]);
      if (!mounted || generation != _locationGeneration) return;
      if (!_serviceLocationsLoaded || position == null) {
        _updateHome(() => _gateState = GateState.locationOffOrDenied);
        return;
      }
      if (!mounted || generation != _locationGeneration ||
          _manualAreaSelected) return;
      _handlePositionUpdate(position!, isManual: false);

      await _positionStreamSubscription?.cancel();
      if (!mounted || generation != _locationGeneration ||
          _manualAreaSelected) return;
      _positionStreamSubscription = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 100,
        ),
      ).listen((Position updated) {
        if (mounted && !_manualAreaSelected &&
            generation == _locationGeneration) {
          _handlePositionUpdate(updated, isManual: false);
        }
      }, onError: (Object error, StackTrace stackTrace) {
        debugPrint('Position stream failed: $error');
      });
    } catch (e) {
      debugPrint('Fresh location detection failed: $e');
      if (mounted && generation == _locationGeneration &&
          !_manualAreaSelected) {
        _updateHome(() => _gateState = GateState.locationOffOrDenied);
      }
    } finally {
      _gateInitializing = false;
      if (mounted && generation == _locationGeneration && _isLoadingLocation) {
        _updateHome(() => _isLoadingLocation = false);
      }
    }
  }

  Future<void> _handlePositionUpdate(
    Position position, {
    required bool isManual,
  }) async {
    if (!mounted || (_manualAreaSelected && !isManual)) return;
    if (!isManual && _currentPosition != null) {
      final dist = Geolocator.distanceBetween(
        _currentPosition!.latitude,
        _currentPosition!.longitude,
        position.latitude,
        position.longitude,
      );
      // Re-evaluate even with little movement if the previous fix was poor.
      if (dist < 50 &&
          position.accuracy >= _currentPosition!.accuracy &&
          _gateState != GateState.loading) return;
    }
    _resolvePlaceName(position);
    final inside = _isInsideAnyServiceLocation(position);
    _updateHome(() {
      _currentPosition = position;
      _gateState = inside ? GateState.allowed : GateState.outOfArea;
    });
  }

  Future<bool> _ensureLocationAvailable() async {
    bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      try {
        await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.low,
            timeLimit: Duration(seconds: 2),
          ),
        );
      } catch (_) {}
      serviceEnabled = await Geolocator.isLocationServiceEnabled();
    }
    if (!serviceEnabled) return false;

    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    return permission != LocationPermission.denied &&
        permission != LocationPermission.deniedForever;
  }

  Future<void> _resolvePlaceName(Position position) async {
    final requestId = ++_geocodeRequestId;
    try {
      final placemarks = await placemarkFromCoordinates(
        position.latitude,
        position.longitude,
      ).timeout(const Duration(seconds: 5));
      if (mounted && requestId == _geocodeRequestId && placemarks.isNotEmpty) {
        final place = placemarks.first;
        _updateHome(
          () => _currentLocation =
              "${place.locality ?? place.subLocality ?? 'Unknown Segment'}, ${place.administrativeArea ?? ''}",
        );
      }
    } catch (_) {
      if (mounted && requestId == _geocodeRequestId) {
        _updateHome(() => _currentLocation = "Active Deployment Zone");
      }
    }
  }

  void _selectManualLocation(_ServiceLocation location) {
    // Preserve remote/abroad customer ordering through a chosen service area.
    _manualAreaSelected = true;
    _locationGeneration++;
    _geocodeRequestId++;
    _positionStreamSubscription?.cancel();
    Position manualPosition = Position(
      latitude: location.latitude,
      longitude: location.longitude,
      timestamp: DateTime.now(),
      accuracy: 0,
      altitude: 0,
      heading: 0,
      speed: 0,
      speedAccuracy: 0,
      altitudeAccuracy: 0,
      headingAccuracy: 0,
    );
    _updateHome(() {
      _currentPosition = manualPosition;
      _currentLocation = "${location.name} (Override)";
      _gateState = GateState.allowed;
      _isLoadingLocation = false;
    });
  }

}
