
part of '../../home_screen.dart';

extension _HomeLocationController on _HomeScreenState {
  Future<void> _loadServiceLocations() async {
    if (_serviceLocationsLoaded || !mounted) return;

    try {
      final snap = await FirebaseFirestore.instance
          .collection('service_areas')
          .get()
          .timeout(const Duration(seconds: 5));

      if (!mounted) return;

      _serviceLocations = snap.docs.map((d) {
        final data = d.data();

        return _ServiceLocation(
          name: data['name']?.toString() ?? '',
          latitude: parseDouble(data['latitude']),
          longitude: parseDouble(data['longitude']),
          radiusKm: parseDouble(data['radiusKm']),
        );
      }).where((area) =>
          area.latitude.isFinite &&
          area.longitude.isFinite &&
          area.latitude >= -90 &&
          area.latitude <= 90 &&
          area.longitude >= -180 &&
          area.longitude <= 180 &&
          area.radiusKm.isFinite &&
          area.radiusKm > 0).toList();

      _serviceLocationsLoaded = true;
      _serviceAreaLoadFailed = false;
    } catch (e) {
      if (!mounted) return;

      _serviceAreaLoadFailed = true;
      debugPrint('Service area loading failed: $e');
    }
  }

  bool _isInsideAnyServiceLocation(Position pos) {
    const bufferKm = 0.05;

    for (final loc in _serviceLocations) {
      final distanceKm = Geolocator.distanceBetween(
        pos.latitude,
        pos.longitude,
        loc.latitude,
        loc.longitude,
      ) / 1000;

      if (distanceKm <= loc.radiusKm + bufferKm) {
        return true;
      }
    }

    return false;
  }

  bool _isValidPosition(Position position) {
    return position.latitude.isFinite &&
        position.longitude.isFinite &&
        position.latitude >= -90 &&
        position.latitude <= 90 &&
        position.longitude >= -180 &&
        position.longitude <= 180;
  }

  bool _isUsableCachedPosition(Position position) {
    if (!_isValidPosition(position)) return false;

    final age = DateTime.now()
        .difference(position.timestamp);

    return !age.isNegative &&
        age <= const Duration(minutes: 2) &&
        position.accuracy.isFinite &&
        position.accuracy >= 0 &&
        position.accuracy <= 100;
  }

  Future<Position?> _getFastStartupPosition(
    int generation,
  ) async {
    try {
      final available = await _ensureLocationAvailable();

      if (!available ||
          !mounted ||
          generation != _locationGeneration ||
          _manualAreaSelected) {
        return null;
      }

      // Reuse a recent and reasonably accurate GPS fix.
      try {
        final cached =
            await Geolocator.getLastKnownPosition()
                .timeout(const Duration(milliseconds: 700));

        if (cached != null &&
            _isUsableCachedPosition(cached)) {
          return cached;
        }
      } catch (_) {
        // Continue with fresh GPS.
      }

      if (!mounted ||
          generation != _locationGeneration ||
          _manualAreaSelected) {
        return null;
      }

      // Fresh GPS with a strict timeout.
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 5),
        ),
      ).timeout(const Duration(seconds: 5));

      return _isValidPosition(position)
          ? position
          : null;
    } catch (e) {
      debugPrint('Startup GPS failed: $e');
      return null;
    }
  }

  Future<void> _initGate() async {
    if (_gateInitializing || !mounted) return;

    _gateInitializing = true;

    final generation = ++_locationGeneration;

    _manualAreaSelected = false;

    try {
      _updateHome(() {
        _gateState = GateState.loading;
        _isLoadingLocation = true;
      });

      Position? position;

      // Load GPS and service areas in parallel.
      // The entire startup operation has a hard deadline.
      await Future.wait<void>([
        _loadServiceLocations(),

        () async {
          position = await _getFastStartupPosition(
            generation,
          );
        }(),
      ]).timeout(const Duration(seconds: 8));

      if (!mounted ||
          generation != _locationGeneration ||
          _manualAreaSelected) {
        return;
      }

      final resolvedPosition = position;

      if (!_serviceLocationsLoaded ||
          resolvedPosition == null) {
        _updateHome(() {
          _gateState = GateState.locationOffOrDenied;
          _isLoadingLocation = false;
        });

        return;
      }

      // Show the result immediately.
      await _handlePositionUpdate(
        resolvedPosition,
        isManual: false,
      );

      if (!mounted ||
          generation != _locationGeneration ||
          _manualAreaSelected) {
        return;
      }

      // Never keep the loader visible while starting
      // background GPS tracking.
      _updateHome(() {
        _isLoadingLocation = false;
      });

      _startBackgroundLocationTracking(generation);

    } catch (e) {
      debugPrint('Location initialization failed: $e');

      if (mounted &&
          generation == _locationGeneration &&
          !_manualAreaSelected) {
        // Invalidate unfinished GPS requests.
        _locationGeneration++;

        _updateHome(() {
          _gateState = GateState.locationOffOrDenied;
          _isLoadingLocation = false;
        });
      }
    } finally {
      _gateInitializing = false;

      if (mounted &&
          generation == _locationGeneration &&
          _isLoadingLocation) {
        _updateHome(() {
          _isLoadingLocation = false;

          if (_gateState == GateState.loading) {
            _gateState = GateState.locationOffOrDenied;
          }
        });
      }
    }
  }

  Future<void> _startBackgroundLocationTracking(
    int generation,
  ) async {
    try {
      final oldSubscription =
          _positionStreamSubscription;

      _positionStreamSubscription = null;

      if (oldSubscription != null) {
        try {
          await oldSubscription.cancel().timeout(
            const Duration(seconds: 1),
          );
        } catch (_) {}
      }

      if (!mounted ||
          generation != _locationGeneration ||
          _manualAreaSelected) {
        return;
      }

      _positionStreamSubscription =
          Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 100,
        ),
      ).listen(
        (Position updated) {
          if (!mounted ||
              _manualAreaSelected ||
              generation != _locationGeneration ||
              !_isValidPosition(updated)) {
            return;
          }

          _handlePositionUpdate(
            updated,
            isManual: false,
          );
        },
        onError: (Object error, StackTrace stackTrace) {
          debugPrint('Position stream failed: $error');
        },
      );
    } catch (e) {
      debugPrint('Background GPS setup failed: $e');
    }
  }

  Future<void> _handlePositionUpdate(
    Position position, {
    required bool isManual,
  }) async {
    if (!mounted ||
        !_isValidPosition(position) ||
        (_manualAreaSelected && !isManual)) {
      return;
    }

    if (!_serviceLocationsLoaded) return;

    if (!isManual && _currentPosition != null) {
      final distance = Geolocator.distanceBetween(
        _currentPosition!.latitude,
        _currentPosition!.longitude,
        position.latitude,
        position.longitude,
      );

      if (distance < 50 &&
          position.accuracy >=
              _currentPosition!.accuracy &&
          _gateState != GateState.loading) {
        return;
      }
    }

    final inside =
        _isInsideAnyServiceLocation(position);

    // Update serviceability before address lookup.
    _updateHome(() {
      _currentPosition = position;

      _gateState = inside
          ? GateState.allowed
          : GateState.outOfArea;

      _isLoadingLocation = false;
    });

    // Reverse geocoding runs in the background.
    _resolvePlaceName(position);
  }

  Future<bool> _ensureLocationAvailable() async {
    try {
      final serviceEnabled =
          await Geolocator.isLocationServiceEnabled()
              .timeout(const Duration(seconds: 2));

      if (!serviceEnabled || !mounted) {
        return false;
      }

      LocationPermission permission =
          await Geolocator.checkPermission()
              .timeout(const Duration(seconds: 2));

      if (!mounted) return false;

      if (permission == LocationPermission.denied) {
        permission =
            await Geolocator.requestPermission();
      }

      return permission == LocationPermission.always ||
          permission == LocationPermission.whileInUse;

    } catch (e) {
      debugPrint('Location permission check failed: $e');
      return false;
    }
  }

  Future<void> _resolvePlaceName(
    Position position,
  ) async {
    final requestId = ++_geocodeRequestId;

    try {
      final placemarks =
          await placemarkFromCoordinates(
        position.latitude,
        position.longitude,
      ).timeout(const Duration(seconds: 4));

      if (!mounted ||
          requestId != _geocodeRequestId ||
          placemarks.isEmpty) {
        return;
      }

      final place = placemarks.first;

      final locality = place.locality ??
          place.subLocality ??
          place.subAdministrativeArea ??
          'Current location';

      final state = place.administrativeArea ?? '';

      _updateHome(() {
        _currentLocation = state.isEmpty
            ? locality
            : '$locality, $state';
      });

    } catch (_) {
      if (mounted &&
          requestId == _geocodeRequestId) {
        _updateHome(() {
          _currentLocation = 'Current location';
        });
      }
    }
  }

  void _selectManualLocation(
    _ServiceLocation location,
  ) {
    if (!mounted) return;

    _manualAreaSelected = true;

    _locationGeneration++;
    _geocodeRequestId++;

    final subscription =
        _positionStreamSubscription;

    _positionStreamSubscription = null;

    if (subscription != null) {
      subscription.cancel().catchError(
        (Object error) {
          debugPrint('GPS cancellation failed: $error');
        },
      );
    }

    final manualPosition = Position(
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
      _currentLocation = '${location.name} (Override)';
      _gateState = GateState.allowed;
      _isLoadingLocation = false;
    });
  }
}
