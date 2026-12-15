import 'dart:async';
import 'package:flutter/material.dart';

class FoodPosterAnimation extends ChangeNotifier {
  static const int posterCount = 3;

  static const Duration holdDuration =
      Duration(seconds: 2);

  static const Duration transitionDuration =
      Duration(milliseconds: 800);

  late final AnimationController controller;

  Timer? _holdTimer;

  int _currentIndex = 0;

  bool _enabled = false;
  bool _reduceMotion = false;
  bool _disposed = false;

  FoodPosterAnimation({
    required TickerProvider vsync,
  }) {
    controller = AnimationController(
      vsync: vsync,
      duration: transitionDuration,
    );

    controller.addStatusListener(_onStatus);
  }

  int get currentIndex => _currentIndex;

  int get nextIndex =>
      (_currentIndex + 1) % posterCount;

  bool get isAnimating => controller.isAnimating;

  double get progress =>
      Curves.easeInOutCubic.transform(controller.value);

  void setEnabled(bool enabled) {
    if (_disposed || _enabled == enabled) return;

    _enabled = enabled;

    if (enabled) {
      _schedule();
    } else {
      _cancelTimer();

      if (controller.isAnimating) {
        controller.stop();
        controller.reset();
      }
    }
  }

  void setReduceMotion(bool value) {
    if (_disposed || _reduceMotion == value) return;

    _reduceMotion = value;

    if (value && controller.isAnimating) {
      controller.stop();
      controller.reset();
    }

    _schedule();
  }

  void _cancelTimer() {
    _holdTimer?.cancel();
    _holdTimer = null;
  }

  void _schedule() {
    _cancelTimer();

    if (_disposed ||
        !_enabled ||
        controller.isAnimating) {
      return;
    }

    _holdTimer = Timer(holdDuration, () {
      _holdTimer = null;

      if (_disposed || !_enabled) return;

      if (_reduceMotion) {
        _advance();
      } else {
        controller.forward(from: 0);
      }
    });
  }

  void _onStatus(AnimationStatus status) {
    if (_disposed) return;

    if (status == AnimationStatus.completed) {
      _advance();
    }
  }

  void _advance() {
    if (_disposed) return;

    _currentIndex = nextIndex;

    controller.reset();

    notifyListeners();

    _schedule();
  }

  void restartHold() {
    if (_disposed) return;

    _schedule();
  }

  @override
  void dispose() {
    _disposed = true;
    _enabled = false;

    _cancelTimer();

    controller.removeStatusListener(_onStatus);
    controller.dispose();

    super.dispose();
  }
}