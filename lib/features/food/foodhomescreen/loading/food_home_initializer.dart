
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

// ======================================================
// FASTEVER FOOD HOME INITIALIZER
// ======================================================

enum FoodHomeStartupPhase {
  idle,
  firstFrame,
  loading,
  ready,
  failed,
  disposed,
}

typedef FoodHomeStartupTask = FutureOr<void> Function();

class FoodHomeInitializer extends ChangeNotifier {
  FoodHomeStartupPhase _phase =
      FoodHomeStartupPhase.idle;

  bool _disposed = false;
  bool _started = false;

  int _generation = 0;

  Object? _lastError;

  final Set<Timer> _timers = {};

  // ====================================================
  // PUBLIC STATE
  // ====================================================

  FoodHomeStartupPhase get phase => _phase;

  bool get isDisposed => _disposed;

  bool get isStarted => _started;

  bool get isReady =>
      _phase == FoodHomeStartupPhase.ready;

  bool get isLoading =>
      _phase == FoodHomeStartupPhase.firstFrame ||
      _phase == FoodHomeStartupPhase.loading;

  bool get hasError =>
      _phase == FoodHomeStartupPhase.failed;

  Object? get lastError => _lastError;

  // ====================================================
  // SAFE STATE UPDATE
  // ====================================================

  void _updatePhase(
    FoodHomeStartupPhase phase,
  ) {
    if (_disposed) return;

    if (_phase == phase) return;

    _phase = phase;

    notifyListeners();
  }

  bool _isActive(int generation) {
    return !_disposed &&
        generation == _generation;
  }

  // ====================================================
  // INITIAL STARTUP
  // ====================================================

  void start({
    required FoodHomeStartupTask loadEssentialData,
    FoodHomeStartupTask? loadSecondaryData,
    FoodHomeStartupTask? onReady,
    void Function(Object, StackTrace)? onError,
    Duration timeout = const Duration(seconds: 15),
  }) {
    if (_disposed || _started) return;

    _started = true;

    _lastError = null;

    final generation = ++_generation;

    _updatePhase(
      FoodHomeStartupPhase.firstFrame,
    );

    // Allow Flutter to render the initial UI
    // before starting data loading.

    SchedulerBinding.instance.addPostFrameCallback(
      (_) {
        if (!_isActive(generation)) return;

        unawaited(
          _runStartup(
            generation: generation,
            loadEssentialData: loadEssentialData,
            loadSecondaryData: loadSecondaryData,
            onReady: onReady,
            onError: onError,
            timeout: timeout,
          ),
        );
      },
    );

    SchedulerBinding.instance.ensureVisualUpdate();
  }

  // ====================================================
  // STARTUP EXECUTION
  // ====================================================

  Future<void> _runStartup({
    required int generation,
    required FoodHomeStartupTask loadEssentialData,
    FoodHomeStartupTask? loadSecondaryData,
    FoodHomeStartupTask? onReady,
    void Function(Object, StackTrace)? onError,
    required Duration timeout,
  }) async {
    if (!_isActive(generation)) return;

    _updatePhase(
      FoodHomeStartupPhase.loading,
    );

    try {
      // Start essential operations first.

      await Future<void>.sync(
        loadEssentialData,
      ).timeout(timeout);

      if (!_isActive(generation)) return;

      _updatePhase(
        FoodHomeStartupPhase.ready,
      );

      if (onReady != null) {
        await Future<void>.sync(onReady);
      }

      if (!_isActive(generation)) return;

      // Secondary operations must not block
      // the initial screen readiness.

      if (loadSecondaryData != null) {
        runAfterFrame(
          loadSecondaryData,
          onError: onError,
        );
      }
    } catch (error, stackTrace) {
      if (!_isActive(generation)) return;

      _lastError = error;

      _updatePhase(
        FoodHomeStartupPhase.failed,
      );

      debugPrint(
        '[FoodHomeInitializer] Startup failed: '
        '$error',
      );

      if (onError != null) {
        onError(error, stackTrace);
      }
    }
  }

  // ====================================================
  // RUN TASK AFTER FRAME
  // ====================================================

  void runAfterFrame(
    FoodHomeStartupTask task, {
    void Function(Object, StackTrace)? onError,
  }) {
    if (_disposed) return;

    final generation = _generation;

    SchedulerBinding.instance.addPostFrameCallback(
      (_) {
        if (!_isActive(generation)) return;

        unawaited(
          _executeTask(
            task,
            generation,
            onError,
          ),
        );
      },
    );

    SchedulerBinding.instance.ensureVisualUpdate();
  }

  // ====================================================
  // OPTIONAL DELAYED TASK
  // ====================================================

  void schedule({
    required Duration delay,
    required FoodHomeStartupTask task,
    void Function(Object, StackTrace)? onError,
  }) {
    if (_disposed) return;

    final generation = _generation;

    late final Timer timer;

    timer = Timer(
      delay,
      () {
        _timers.remove(timer);

        if (!_isActive(generation)) return;

        unawaited(
          _executeTask(
            task,
            generation,
            onError,
          ),
        );
      },
    );

    _timers.add(timer);
  }

  // ====================================================
  // SAFE TASK EXECUTION
  // ====================================================

  Future<void> _executeTask(
    FoodHomeStartupTask task,
    int generation,
    void Function(Object, StackTrace)? onError,
  ) async {
    if (!_isActive(generation)) return;

    try {
      await Future<void>.sync(task);
    } catch (error, stackTrace) {
      if (!_isActive(generation)) return;

      debugPrint(
        '[FoodHomeInitializer] Task failed: '
        '$error',
      );

      if (onError != null) {
        onError(error, stackTrace);
      }
    }
  }

  // ====================================================
  // CANCEL SCHEDULED TASKS
  // ====================================================

  void cancelPendingTasks() {
    _generation++;

    for (final timer in _timers) {
      timer.cancel();
    }

    _timers.clear();
  }

  // ====================================================
  // RETRY INITIALIZATION
  // ====================================================

  void retry({
    required FoodHomeStartupTask loadEssentialData,
    FoodHomeStartupTask? loadSecondaryData,
    FoodHomeStartupTask? onReady,
    void Function(Object, StackTrace)? onError,
    Duration timeout = const Duration(seconds: 15),
  }) {
    if (_disposed) return;

    cancelPendingTasks();

    _started = false;

    _lastError = null;

    _updatePhase(
      FoodHomeStartupPhase.idle,
    );

    start(
      loadEssentialData: loadEssentialData,
      loadSecondaryData: loadSecondaryData,
      onReady: onReady,
      onError: onError,
      timeout: timeout,
    );
  }

  // ====================================================
  // DISPOSE
  // ====================================================

  @override
  void dispose() {
    if (_disposed) return;

    _disposed = true;

    cancelPendingTasks();

    _phase = FoodHomeStartupPhase.disposed;

    super.dispose();
  }
}
