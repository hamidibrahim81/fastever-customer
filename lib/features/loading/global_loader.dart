import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';

class GlobalLoader {
  static final ValueNotifier<bool> _isLoading = ValueNotifier<bool>(false);
  static int _activeRuns = 0;
  static bool _manualLoading = false;

  static void _sync() {
    _isLoading.value = _manualLoading || _activeRuns > 0;
  }

  static Future<T?> run<T>({
    Duration duration = const Duration(milliseconds: 1800),
    Future<T> Function()? task,
  }) async {
    _activeRuns++;
    _sync();
    try {
      T? result;
      await Future.wait<void>([
        Future<void>.delayed(duration),
        if (task != null) Future<void>.sync(() async {
          result = await task();
        }),
      ]);
      return result;
    } finally {
      _activeRuns--;
      _sync();
    }
  }

  static void show() {
    _manualLoading = true;
    _sync();
  }

  static void hide() {
    _manualLoading = false;
    _sync();
  }

  static Widget wrapper(BuildContext context, Widget? child) {
    return Stack(
      children: [
        if (child != null) child,
        ValueListenableBuilder<bool>(
          valueListenable: _isLoading,
          builder: (context, loading, _) {
            if (!loading) return const SizedBox.shrink();
            return const Positioned.fill(
              child: AbsorbPointer(
                child: Material(
                  type: MaterialType.canvas,
                  color: Colors.white,
                  child: FoodOrbitLoader(),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

const Color _brandColor = Color(0xFFFFC400);

class FoodOrbitLoader extends StatefulWidget {
  final String title;
  final String message;
  final String footer;
  final IconData icon;

  const FoodOrbitLoader({
    super.key,
    this.title = 'Getting things ready',
    this.message = 'Good things are getting closer.',
    this.footer = 'Just a moment...',
    this.icon = Icons.delivery_dining_rounded,
  });

  @override
  State<FoodOrbitLoader> createState() => _FoodOrbitLoaderState();
}

class _FoodOrbitLoaderState extends State<FoodOrbitLoader>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final _RunningFoodPainter _painter;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 720),
    );
    _painter = _RunningFoodPainter(_controller);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.maybeOf(context)?.disableAnimations ?? false) {
      _controller.stop();
      _controller.value = 0;
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Colors.white,
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final height = constraints.hasBoundedHeight
                ? constraints.maxHeight : 0.0;
            return SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: height),
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text.rich(
                          TextSpan(children: [
                            TextSpan(text: 'FAST', style: TextStyle(color: Color(0xFF171717))),
                            TextSpan(text: 'ever', style: TextStyle(color: _brandColor)),
                          ]),
                          style: TextStyle(fontSize: 30, fontWeight: FontWeight.w900,
                            fontStyle: FontStyle.italic, letterSpacing: -1.5),
                        ),
                        const SizedBox(height: 32),
                        Text(widget.title, textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 23, fontWeight: FontWeight.w800,
                            color: Color(0xFF171717))),
                        const SizedBox(height: 10),
                        Text(widget.message, textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 14, color: Color(0xFF777777), height: 1.5)),
                        const SizedBox(height: 20),
                        ExcludeSemantics(
                          child: RepaintBoundary(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 320),
                              child: AspectRatio(
                                aspectRatio: 320 / 190,
                                child: CustomPaint(painter: _painter),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(widget.footer, textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 12, color: Color(0xFF888888))),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

// Paint only the characters; the surrounding UI never rebuilds per frame.
class _RunningFoodPainter extends CustomPainter {
  final Animation<double> animation;
  final Paint _brush = Paint()..isAntiAlias = true;
  _RunningFoodPainter(this.animation) : super(repaint: animation);

  void _fill(Canvas c, Path path, Color color) {
    c.drawPath(path, _brush..color = color..style = PaintingStyle.fill);
  }
  void _oval(Canvas c, Rect rect, Color color) {
    c.drawOval(rect, _brush..color = color..style = PaintingStyle.fill);
  }
  void _round(Canvas c, Rect rect, double radius, Color color) {
    c.drawRRect(RRect.fromRectAndRadius(rect, Radius.circular(radius)),
      _brush..color = color..style = PaintingStyle.fill);
  }
  void _line(Canvas c, List<Offset> points, Color color, double width) {
    final path = Path()..addPolygon(points, false);
    c.drawPath(path, _brush..color = color..style = PaintingStyle.stroke
      ..strokeWidth = width..strokeCap = StrokeCap.round..strokeJoin = StrokeJoin.round);
  }
  void _circle(Canvas c, Offset center, double radius, Color color) {
    c.drawCircle(center, radius, _brush..color = color..style = PaintingStyle.fill);
  }

  static const _dark = Color(0xFF34241C);
  static const _limb = Color(0xFFA56A37);
  static const _hand = Color(0xFFF7BD69);

  void _leg(Canvas c, double x, double y, double swing) {
    c.save();
    c.translate(x, y);
    c.rotate(swing);
    _line(c, const [Offset.zero, Offset(-7, 18), Offset(5, 32)], _limb, 6);
    _line(c, const [Offset(4, 32), Offset(17, 32)], _dark, 8);
    c.restore();
  }

  void _arm(Canvas c, double x, double y, double swing) {
    c.save();
    c.translate(x, y);
    c.rotate(swing);
    _line(c, const [Offset.zero, Offset(13, 13), Offset(25, 1)], _limb, 6);
    _circle(c, const Offset(25, 1), 5, _hand);
    c.restore();
  }

  void _face(Canvas c, double x, double y) {
    _oval(c, Rect.fromCenter(center: Offset(x, y), width: 7, height: 11), _dark);
    _oval(c, Rect.fromCenter(center: Offset(x + 15, y - 2), width: 6, height: 9), _dark);
    final smile = Path()..moveTo(x + 3, y + 8)..quadraticBezierTo(x + 10, y + 15, x + 16, y + 7);
    c.drawPath(smile, _brush..color = _dark..style = PaintingStyle.stroke
      ..strokeWidth = 2.5..strokeCap = StrokeCap.round);
  }

  void _burger(Canvas c) {
    _round(c, const Rect.fromLTWH(-43, 16, 85, 20), 10, const Color(0xFFDF943E));
    _round(c, const Rect.fromLTWH(-46, 4, 90, 15), 7, const Color(0xFF713C25));
    _fill(c, Path()..addPolygon(const [Offset(-46, 3), Offset(-31,-4), Offset(-16,3),
      Offset(0,-4), Offset(17,3), Offset(44,-4), Offset(44,7), Offset(-46,7)], true), const Color(0xFF66A740));
    _fill(c, Path()..addPolygon(const [Offset(-43,-6), Offset(42,-6), Offset(23,8), Offset(7,-2), Offset(-19,4)], true), const Color(0xFFFFCF36));
    final bun = Path()..moveTo(-46,-9)..cubicTo(-46,-58,44,-58,44,-9)
      ..quadraticBezierTo(44,-3,37,-3)..lineTo(-39,-3)..quadraticBezierTo(-46,-3,-46,-9)..close();
    _fill(c, bun, const Color(0xFFF2AD50));
    for (final seed in const [Offset(-28,-33), Offset(-6,-43), Offset(15,-36), Offset(28,-28)]) {
      _line(c, [seed, seed + const Offset(5,-2)], const Color(0xFFFFF0BF), 3);
    }
    _face(c, 20, -19);
  }

  void _pizza(Canvas c) {
    final crust = Path()..moveTo(-41,-39)..quadraticBezierTo(-4,-64,38,-44)
      ..lineTo(8,37)..quadraticBezierTo(4,45,-2,36)..close();
    _fill(c, crust, const Color(0xFFDFA04B));
    _fill(c, Path()..moveTo(-30,-36)..quadraticBezierTo(0,-53,28,-39)..lineTo(4,29)..close(), const Color(0xFFFFDA65));
    final edge = Path()..moveTo(-40,-39)..quadraticBezierTo(-4,-64,38,-44);
    c.drawPath(edge, _brush..color = const Color(0xFFBB7431)..style = PaintingStyle.stroke
      ..strokeWidth = 12..strokeCap = StrokeCap.round);
    for (final topping in const [Offset(-12,-33), Offset(15,-35), Offset(0,12)]) {
      _circle(c, topping, 6, const Color(0xFFD65036));
    }
    _face(c, 10, -15);
  }

  void _runner(Canvas c, double x, double phase, bool pizza) {
    final swing = math.sin(phase) * 0.72;
    final bounce = -6 * math.sin(phase).abs();
    _oval(c, Rect.fromCenter(center: Offset(x, 157), width: 76, height: 9), const Color(0xFFEEEEEE));
    c.save();
    c.translate(x, 79 + bounce);
    _leg(c, -8, 32, -swing);
    _arm(c, -22, 0, -swing - 1.4);
    _leg(c, 8, 32, swing);
    if (pizza) { _pizza(c); } else { _burger(c); }
    _arm(c, 12, 8, swing);
    c.restore();
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final scale = math.min(size.width / 320, size.height / 190);
    canvas.save();
    canvas.translate((size.width - 320 * scale) / 2, (size.height - 190 * scale) / 2);
    canvas.scale(scale);
    final t = animation.value;
    final phase = t * 2 * math.pi;
    // Speed lines move backwards; the characters stay in place.
    for (final x in const [12.0, 151.0]) {
      final shift = 12 - 24 * t;
      final color = _brandColor.withOpacity(0.65 * math.sin(math.pi * t));
      for (int i = 0; i < 3; i++) {
        final start = Offset(x + shift + (i == 1 ? -4 : 4), 65 + i * 14.0);
        _line(canvas, [start, start + Offset(i == 1 ? 21 : 13, 0)], color, 2.5);
      }
    }
    _runner(canvas, 87, phase, false);
    _runner(canvas, 229, phase + math.pi, true);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _RunningFoodPainter oldDelegate) =>
      oldDelegate.animation != animation;
}
