part of '../../home_screen.dart';

// Seasonal decoration only: no layout, navigation or network changes.
class _HomeFestiveLayer extends StatefulWidget {
  const _HomeFestiveLayer();

  @override
  State<_HomeFestiveLayer> createState() => _HomeFestiveLayerState();
}

class _HomeFestiveLayerState extends State<_HomeFestiveLayer>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _animation;
  bool _reduceMotion = false;
  bool _resumed = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _animation = AnimationController(vsync: this,
      duration: const Duration(seconds: 12));
  }

  void _syncAnimation() {
    if (_resumed && !_reduceMotion) {
      if (!_animation.isAnimating) _animation.repeat();
    } else {
      _animation.stop();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context) || !TickerMode.of(context);
    _syncAnimation();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _resumed = state == AppLifecycleState.resumed;
    _syncAnimation();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ExcludeSemantics(child: RepaintBoundary(
      child: CustomPaint(painter: _HomeFestivePainter(_animation)),
    )),
  );
}

class _HomeFestivePainter extends CustomPainter {
  final Animation<double> animation;
  _HomeFestivePainter(this.animation) : super(repaint: animation);

  static final Map<String, TextPainter> _greetingPainters = {};
  static final _particles = List.generate(24, (i) {
    final r = math.Random(2027 + i);
    return [r.nextDouble(), r.nextDouble(), r.nextDouble(), r.nextDouble()];
  }, growable: false);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final p = Paint()..isAntiAlias = true;
    final t = animation.value;
    // Visible snowfall in a non-interactive foreground overlay.
    for (var i = 0; i < _particles.length; i++) {
      final s = _particles[i];
      final x = (s[0] * size.width + 7 * math.sin(2 * math.pi * (t + s[2]))) % size.width;
      final y = ((s[1] + t * (i.isEven ? 1 : 2)) % 1) * size.height;
      p.color = Colors.white.withOpacity(0.55 + s[3] * 0.40);
      canvas.drawCircle(Offset(x, y), 1.5 + s[2] * 2.4, p);
    }
    // Tiny gold sparkles at the sides, with no expensive blur filters.
    for (var i = 0; i < 6; i++) {
      final x = i.isEven ? 8.0 : size.width - 8;
      final y = size.height * (i + 1) / 7;
      final r = 3.0 + (1 + math.sin(2 * math.pi * (t * 2 + i / 10))) * 2.0;
      p.color = const Color(0xFFFFD77A).withOpacity(0.7);
      canvas.drawPath(Path()..moveTo(x, y-r)..lineTo(x+r*.25,y-r*.25)
        ..lineTo(x+r,y)..lineTo(x+r*.25,y+r*.25)..lineTo(x,y+r)
        ..lineTo(x-r*.25,y+r*.25)..lineTo(x-r,y)..lineTo(x-r*.25,y-r*.25)..close(), p);
    }
    // Animated Christmas string lights at the top, above the location row.
    const colors = [Color(0xFFFF5252), Color(0xFFFFD740),
      Color(0xFF69F0AE), Color(0xFF40C4FF)];
    final wire = Path()..moveTo(0, 2);
    for (var i = 0; i < 4; i++) {
      final w = size.width / 4;
      wire.quadraticBezierTo((i + .5) * w, 10, (i + 1) * w, 2);
    }
    p.color = const Color(0xFF78958A);
    p.style = PaintingStyle.stroke;
    p.strokeWidth = 1.2;
    canvas.drawPath(wire, p);
    p.style = PaintingStyle.fill;
    for (var i = 0; i < 20; i++) {
      final fraction = (i + .5) / 20;
      final x = size.width * fraction;
      final u = (fraction * 4) % 1;
      final y = 2 + 16 * u * (1 - u);
      final glow = (1 + math.sin(2 * math.pi * (t * 8 - i / 5))) / 2;
      final color = colors[i % colors.length];
      p.color = color.withOpacity(.08 + .18 * glow);
      canvas.drawCircle(Offset(x, y + 7), 9, p);
      p.color = color.withOpacity(.12 + .24 * glow);
      canvas.drawCircle(Offset(x, y + 7), 6, p);
      p.color = const Color(0xFF78958A);
      canvas.drawRect(Rect.fromLTWH(x - 1.7, y, 3.4, 3), p);
      p.color = color.withOpacity(.48 + .52 * glow);
      canvas.drawOval(Rect.fromCenter(center: Offset(x, y + 7),
        width: 6.5, height: 9), p);
      p.color = Colors.white.withOpacity(.18 + .48 * glow);
      canvas.drawCircle(Offset(x - 1, y + 5), 1, p);
    }
    // Right-side greeting, within the reserved location/quick-heading area.
    final greetingWidth = math.min(150.0, size.width * .40);
    final centerX = size.width - 16 - greetingWidth / 2;
    final shimmer = .5 + .5 * math.sin(2 * math.pi * t * 4);
    void greetingLine(String label, double y, double fontSize, Color color) {
      final painter = _greetingPainters.putIfAbsent(label, () => TextPainter(
        text: TextSpan(text: label, style: TextStyle(
          fontFamily: 'serif', fontStyle: FontStyle.italic,
          fontWeight: FontWeight.w800, fontSize: fontSize, color: color,
          shadows: const [Shadow(color: Color(0x99FFC857), blurRadius: 4)],
        )), textDirection: TextDirection.ltr, maxLines: 1,
      )..layout());
      final scale = math.min(1.0, (greetingWidth - 8) / painter.width);
      canvas.save();
      canvas.translate(centerX - painter.width * scale / 2, y);
      canvas.scale(scale * (.98 + .02 * shimmer));
      painter.paint(canvas, Offset.zero);
      canvas.restore();

    }
    greetingLine('Happy', 24, 17, const Color(0xFFFFF1CC));
    greetingLine('Christmas', 43, 24, const Color(0xFFFFD36B));
  }

  @override
  bool shouldRepaint(covariant _HomeFestivePainter oldDelegate) => oldDelegate.animation != animation;
}
