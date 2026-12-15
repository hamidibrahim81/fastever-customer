part of '../../InstantOrderHomeScreen.dart';

class _InstaHubFestiveEffects extends StatefulWidget {
  const _InstaHubFestiveEffects();
  @override
  State<_InstaHubFestiveEffects> createState() => _InstaHubFestiveEffectsState();
}
class _InstaHubFestiveEffectsState extends State<_InstaHubFestiveEffects>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _clock;
  bool _foreground = true;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _clock = AnimationController(vsync: this, duration: const Duration(seconds: 24));
  }
  void _sync() {
    final enabled = _foreground && TickerMode.of(context) &&
        !MediaQuery.of(context).disableAnimations && MediaQuery.of(context).viewInsets.bottom == 0;
    if (enabled && !_clock.isAnimating) _clock.repeat();
    if (!enabled && _clock.isAnimating) _clock.stop();
  }
  @override
  void didChangeDependencies() { super.didChangeDependencies(); _sync(); }
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (mounted) { setState(() {}); _sync(); }
  }
  @override
  void dispose() { WidgetsBinding.instance.removeObserver(this); _clock.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) {
    return IgnorePointer(child: ExcludeSemantics(child: RepaintBoundary(
      child: CustomPaint(painter: _LiveFestivePainter(_clock)),
    )));
  }
}

class _LiveFestivePainter extends CustomPainter {
  final Animation<double> clock;
  _LiveFestivePainter(this.clock) : super(repaint: clock);
  static const gold = Color(0xFFFFD36A);
  static const bulbs = [gold, Color(0xFFFF5368), Color(0xFF66E6A3)];
  final Paint _paint = Paint();
  void dot(Canvas c, Offset o, double r, Color color) {
    _paint..color = color..style = PaintingStyle.fill;
    c.drawCircle(o, r, _paint);
  }
  void line(Canvas c, Offset a, Offset b, Color color, double width) {
    _paint..color = color..style = PaintingStyle.stroke..strokeWidth = width..strokeCap = StrokeCap.round;
    c.drawLine(a,b,_paint);
  }
  double wave(double t, int i) => .55 + .45 * math.sin(2 * math.pi * (t * 12 + i * .17));
  @override
  void paint(Canvas c, Size size) {
    if (size.isEmpty) return;
    final t = clock.value;
    // Deterministic particles: no per-frame random allocations.
    for (int i=0;i<38;i++) {
      final y = ((i*.6180339 + t*(2+i%3))%1)*(size.height+16)-8;
      final x = ((i*.381966 + .022*math.sin(2*math.pi*(t*3+i*.13)))%1)*size.width;
      final o = Offset(x,y), r = 1.2+(i%4)*.55;
      dot(c,o,r+ .6,const Color(0xFF86A9B7).withOpacity(.32));
      dot(c,o,r,Colors.white.withOpacity(.82));
      if(i%7==0) { line(c,o-Offset(r*1.7,0),o+Offset(r*1.7,0),Colors.white.withOpacity(.85),.8); line(c,o-Offset(0,r*1.7),o+Offset(0,r*1.7),Colors.white.withOpacity(.85),.8); }
    }
    // Thin string lights along the upper edge, outside the main text.
    for(int i=0;i<18;i++) {
      final x = (i+.5)*size.width/18;
      final y = 3+3*math.sin(math.pi*(i+.5)/18);
      dot(c,Offset(x,y),4,bulbs[i%3].withOpacity(.12*wave(t,i)));
      dot(c,Offset(x,y),2.3,bulbs[i%3].withOpacity(.45+.55*wave(t,i)));
    }
    for(final side in [-1,1]) {
      c.save(); c.translate(side<0?9:size.width-9,15);
      c.rotate(side*.16*math.sin(2*math.pi*t*12));
      final bell=Path()..moveTo(-2,0)..quadraticBezierTo(-6,1,-6,8)..lineTo(-8,11)..quadraticBezierTo(0,14,8,11)..lineTo(6,8)..quadraticBezierTo(6,1,2,0)..close();
      _paint..style=PaintingStyle.fill..color=gold; c.drawPath(bell,_paint); dot(c,const Offset(0,13),2,const Color(0xFFB47A24)); c.restore();
    }

  }
  @override
  bool shouldRepaint(covariant _LiveFestivePainter oldDelegate) => oldDelegate.clock != clock;
}


// Independent, explicitly sized overlay above the cart layer.
class _ChristmasBottomAnimation extends StatelessWidget {
  const _ChristmasBottomAnimation();
  @override
  Widget build(BuildContext context) {
    if (MediaQuery.viewInsetsOf(context).bottom > 0) {
      return const SizedBox.shrink();
    }
    return IgnorePointer(
      child: ExcludeSemantics(
        child: RepaintBoundary(
          child: SizedBox(
            width: double.infinity,
            height: 160,
            child: Lottie.asset(
              'assets/animations/christmas.json',
              width: double.infinity,
              height: 160,
              fit: BoxFit.contain,
              alignment: Alignment.bottomCenter,
              animate: TickerMode.of(context) &&
                  !MediaQuery.of(context).disableAnimations,
              repeat: true,
              errorBuilder: (context, error, stackTrace) {
                debugPrint('Christmas animation load failed: $error');
                return const Center(child: Text(
                  'christmas.json could not load',
                  style: TextStyle(color: Colors.red, fontSize: 12),
                ));
              },
            ),
          ),
        ),
      ),
    );
  }
}
