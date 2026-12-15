import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Decorative only. No assets, network requests or gesture interception.
class FoodFestiveEffects extends StatefulWidget {
  final Widget child;
  const FoodFestiveEffects({super.key, required this.child});
  @override
  State<FoodFestiveEffects> createState() => _FoodFestiveEffectsState();
}

class _FoodFestiveEffectsState extends State<FoodFestiveEffects>
    with SingleTickerProviderStateMixin {
  late final AnimationController _clock = AnimationController(
    vsync: this, duration: const Duration(seconds: 24));
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context) || !TickerMode.of(context)) {
      _clock.stop();
    } else if (!_clock.isAnimating) {
      _clock.repeat();
    }
  }
  @override
  void dispose() { _clock.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      widget.child,
      Positioned.fill(child: IgnorePointer(child: RepaintBoundary(
        child: CustomPaint(painter: _SnowPainter(_clock)),
      ))),
      Positioned(right: 4, bottom: 94, width: 64, height: 88,
        child: IgnorePointer(child: RepaintBoundary(
          child: CustomPaint(painter: _TreePainter(_clock)),
        ))),
    ],
  );
}

const _gold = Color(0xFFFFD478);
const _lights = [Color(0xFFFF6868), _gold, Color(0xFF71E5A2), Color(0xFF83CFFF)];

class _SnowPainter extends CustomPainter {
  final Animation<double> clock;
  final List<List<double>> flakes = List.generate(38, (i) {
    final r = math.Random(732 + i);
    return [r.nextDouble(), r.nextDouble(), r.nextDouble(), r.nextDouble()];
  });
  _SnowPainter(this.clock) : super(repaint: clock);
  @override
  void paint(Canvas canvas, Size size) {
    final t = clock.value;
    final p = Paint();
    for (var i = 0; i < flakes.length; i++) {
      final f = flakes[i];
      final x = f[0] * size.width + 9 * math.sin(2 * math.pi * (t * 2 + f[1]));
      final y = ((f[1] + t * (1 + i % 3)) % 1) * size.height;
      final radius = 1.1 + f[2] * 2.0;
      final center = Offset(x, y);
      p.color = const Color(0xFF90B4C5).withOpacity(.27);
      canvas.drawCircle(center, radius + .65, p);
      p.color = Colors.white.withOpacity(.78);
      canvas.drawCircle(center, radius, p);
      if (i % 7 == 0) {
        final a = .25 + .45 * (1 + math.sin(2 * math.pi * (t * 5 + f[3]))) / 2;
        _star(canvas, Offset(x, (y + 45) % math.max(1.0, size.height)), 4, _gold.withOpacity(a));
      }
    }
  }
  @override
  bool shouldRepaint(covariant _SnowPainter oldDelegate) => oldDelegate.clock != clock;
}

void _star(Canvas c, Offset o, double r, Color color) {
  final path = Path();
  for (var i = 0; i < 10; i++) {
    final a = -math.pi / 2 + i * math.pi / 5;
    final d = i.isEven ? r : r * .42;
    final x = o.dx + math.cos(a) * d, y = o.dy + math.sin(a) * d;
    if (i == 0) { path.moveTo(x, y); } else { path.lineTo(x, y); }
  }
  c.drawPath(path..close(), Paint()..color = color);
}

class _TreePainter extends CustomPainter {
  final Animation<double> clock;
  _TreePainter(this.clock) : super(repaint: clock);
  @override
  void paint(Canvas c, Size size) {
    c.save(); c.scale(size.width / 64, size.height / 88);
    final p = Paint();
    c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(27, 70, 10, 12), const Radius.circular(2)), p..color = const Color(0xFF815139));
    for (var i = 2; i >= 0; i--) {
      final y = 12.0 + i * 17;
      final w = 15.0 + i * 7;
      final path = Path()..moveTo(32, y)..lineTo(32-w, y+29)..quadraticBezierTo(32, y+35, 32+w, y+29)..close();
      c.drawPath(path, p..color = [const Color(0xFF368F62), const Color(0xFF24734D), const Color(0xFF12583D)][i]);
    }
    for (var i = 0; i < 13; i++) {
      final row = i ~/ 4;
      final x = 20.0 + (i % 4) * 8 + (row.isEven ? 0 : 2);
      final y = 33.0 + row * 12;
      final a = .35 + .65 * (1 + math.sin(2 * math.pi * (clock.value * 8 + i * .17))) / 2;
      final color = _lights[i % 4];
      c.drawCircle(Offset(x,y), 4, p..color = color.withOpacity(a * .22));
      c.drawCircle(Offset(x,y), 2, p..color = color.withOpacity(a));
    }
    _star(c, const Offset(32, 12), 9, _gold);
    for (var i = 0; i < 2; i++) {
      final x = 10.0 + i * 35;
      c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x, 75, 12, 10), const Radius.circular(2)), p..color = i == 0 ? const Color(0xFFB92E42) : _gold);
      c.drawRect(Rect.fromLTWH(x+5,75,2,10), p..color = Colors.white70);
    }
    c.restore();
  }
  @override
  bool shouldRepaint(covariant _TreePainter oldDelegate) => oldDelegate.clock != clock;
}

/// Small animated header decoration, sharing the screen's TickerMode.
class FoodFestiveGreeting extends StatelessWidget {
  const FoodFestiveGreeting({super.key});
  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.symmetric(vertical: 5),
    child: Row(children: [
      Icon(Icons.notifications_active_rounded, color: _gold, size: 19),
      SizedBox(width: 8),
      Expanded(child: Text('Christmas & New Year 2027', textAlign: TextAlign.center,
        style: TextStyle(color: _gold, fontSize: 13, fontWeight: FontWeight.w800))),
      SizedBox(width: 8), Icon(Icons.auto_awesome, color: _gold, size: 19),
    ]),
  );
}

/// Header lights and gently swinging bells use the same screen clock.
class FoodFestiveHeader extends StatelessWidget {
  const FoodFestiveHeader({super.key});
  @override
  Widget build(BuildContext context) {
    final state = context.findAncestorStateOfType<_FoodFestiveEffectsState>();
    if (state == null) return const SizedBox(height: 26);
    return SizedBox(height: 26, width: double.infinity, child: IgnorePointer(
      child: RepaintBoundary(child: CustomPaint(painter: _HeaderPainter(state._clock))),
    ));
  }
}
class _HeaderPainter extends CustomPainter {
  final Animation<double> clock;
  _HeaderPainter(this.clock) : super(repaint: clock);
  @override
  void paint(Canvas c, Size s) {
    final p = Paint();
    final wire = Path()..moveTo(0, 2)..quadraticBezierTo(s.width/2, 19, s.width, 2);
    c.drawPath(wire, p..color = _gold.withOpacity(.55)..style = PaintingStyle.stroke..strokeWidth = 1);
    p.style = PaintingStyle.fill;
    for (var i = 0; i < 14; i++) {
      final u = (i+.5)/14;
      final o = Offset(s.width*u, 2+34*u*(1-u)+3);
      final a = .4+.6*(1+math.sin(2*math.pi*(clock.value*6+i*.13)))/2;
      final color = _lights[i%4];
      c.drawCircle(o, 5, p..color = color.withOpacity(a*.2));
      c.drawOval(Rect.fromCenter(center:o,width:5,height:8), p..color = color.withOpacity(a));
    }
    for (final x in [8.0, s.width-8]) {
      c.save(); c.translate(x, 3); c.rotate(.18*math.sin(2*math.pi*clock.value*8));
      final bell = Path()..moveTo(0,2)..quadraticBezierTo(-5,2,-5,10)..lineTo(-8,15)..lineTo(8,15)..lineTo(5,10)..quadraticBezierTo(5,2,0,2)..close();
      c.drawPath(bell,p..color = _gold); c.drawCircle(const Offset(0,17),2,p); c.restore();
    }
  }
  @override
  bool shouldRepaint(covariant _HeaderPainter oldDelegate) => oldDelegate.clock != clock;
}
