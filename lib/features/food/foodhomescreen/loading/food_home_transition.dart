
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:fastevergo_v1/features/loading/global_loader.dart';

class FoodHomeTransition extends StatefulWidget {
  final Widget child;

  const FoodHomeTransition({
    super.key,
    required this.child,
  });

  @override
  State<FoodHomeTransition> createState() =>
      _FoodHomeTransitionState();
}

class _FoodHomeTransitionState
    extends State<FoodHomeTransition> {
  Timer? _timer;
  bool _loading = true;

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;

      _timer = Timer(const Duration(milliseconds: 2500), () {
        if (mounted) {
          setState(() => _loading = false);
        }
      });
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        TickerMode(
          enabled: !_loading,
          child: ExcludeFocus(
            excluding: _loading,
            child: Offstage(
              offstage: _loading,
              child: widget.child,
            ),
          ),
        ),

        if (_loading)
          const Positioned.fill(
            child: Material(
              color: Colors.white,
              child: FoodOrbitLoader(),
            ),
          ),
      ],
    );
  }
}
