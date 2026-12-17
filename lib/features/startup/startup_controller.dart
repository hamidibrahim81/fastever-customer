import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'app_update_service.dart';
import 'profile_check_service.dart';
import 'startup_cache.dart';
import 'startup_result.dart';

class StartupController extends ChangeNotifier {
  StartupController._();
  static final instance = StartupController._();
  final cache = StartupCache();
  late final updates = AppUpdateService(cache);
  late final profiles = ProfileCheckService(cache);
  UpdateRequirement? requirement;
  Future<void>? _inFlight;
  Future<StartupDestination>? _profile;
  String? _profileUid;
  bool _profilePending = false;
  bool splashFinished = false;

  Future<StartupDestination> prepareProfile({bool fresh = false}) {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (_profileUid == uid && _profile != null && (!fresh || _profilePending)) {
      return _profile!;
    }
    _profileUid = uid;
    _profilePending = true;
    late final Future<StartupDestination> task;
    task = profiles.check().timeout(const Duration(seconds: 4),
      onTimeout: () => StartupDestination.home,
    ).then((value) => value, onError: (Object e, StackTrace st) {
      debugPrint('FASTever profile check: $e');
      return StartupDestination.home;
    }).whenComplete(() {
      if (identical(_profile, task)) _profilePending = false;
    });
    _profile = task;
    return task;
  }

  void finishSplash() {
    if (splashFinished) return;
    splashFinished = true;
    notifyListeners();
  }

  Future<void> refreshUpdate() => _inFlight ??= _refreshSafely()
      .whenComplete(() => _inFlight = null);

  Future<void> _refreshSafely() async {
    try {
      final buildFuture = updates.installedBuild();
      final cacheFuture = cache.readUpdate().timeout(const Duration(seconds: 2), onTimeout: () => null);
      final serverFuture = updates.serverConfig().then<Map<String, dynamic>?>(
        (value) => value,
        onError: (Object e, StackTrace st) {
          debugPrint('FASTever server update check: $e');
          return null;
        },
      );
      final build = await buildFuture;
      final cached = await cacheFuture;
      if (build > 0 && cached != null) _publish(updates.evaluate(build, cached));
      final server = await serverFuture;
      if (build > 0 && server != null) _publish(updates.evaluate(build, server));
    } catch (e, st) {
      debugPrint('FASTever update check: $e\n$st');
    }
  }

  void _publish(UpdateRequirement? value) {
    requirement = value;
    notifyListeners();
  }
}
