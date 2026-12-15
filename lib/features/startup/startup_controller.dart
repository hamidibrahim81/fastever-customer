import 'dart:async';
import 'package:flutter/foundation.dart';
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
  bool splashFinished = false;
  Future<StartupDestination> prepareProfile({bool fresh = false}) {
    if (fresh) _profile = null;
    return _profile ??= profiles.check().timeout(const Duration(seconds: 4), onTimeout: () => StartupDestination.home);
  }
  void finishSplash() { splashFinished = true; notifyListeners(); }
  Future<void> refreshUpdate() => _inFlight ??= _refresh().whenComplete(() => _inFlight = null);
  void _publish(UpdateRequirement? value) { requirement = value; notifyListeners(); }
  Future<void> _refresh() async {
    final buildFuture = updates.installedBuild();
    final cacheFuture = cache.readUpdate().timeout(const Duration(seconds: 2), onTimeout: () => null);
    // Attach error handling immediately, even while local checks run.
    final serverFuture = updates.serverConfig().then<Map<String, dynamic>?>((v) => v, onError: (Object e, StackTrace st) { debugPrint('Startup update check: $e'); return null; });
    final build = await buildFuture;
    final cached = await cacheFuture;
    if (build > 0 && cached != null) _publish(updates.evaluate(build, cached));
    final server = await serverFuture;
    if (build > 0 && server != null) _publish(updates.evaluate(build, server));
  }
}
