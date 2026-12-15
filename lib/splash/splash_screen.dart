
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lottie/lottie.dart';

import '../features/startup/startup_controller.dart';
import '../features/startup/startup_gate.dart';

// ======================================================
// FASTEVER CHRISTMAS & NEW YEAR SPLASH SCREEN
// ======================================================

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  Timer? _timer;

  final controller = StartupController.instance;

  late final AnimationController _festiveController;

  static const Color _brandYellow = Color(0xFFFFC400);

  static const Duration _splashDuration =
      Duration(seconds: 4);

  bool _navigated = false;

  // Set false after the festive season.
  static const bool _enableFestiveTheme = true;

  @override
  void initState() {
    super.initState();

    // Lightweight animation controller.
    _festiveController = AnimationController(
      vsync: this,
      duration: _splashDuration,
    );

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;

      // Respect device accessibility settings.
      final reduceMotion =
          MediaQuery.disableAnimationsOf(context);

      if (_enableFestiveTheme && !reduceMotion) {
        _festiveController.forward();
      }

      // Start the four-second navigation timer.
      _timer = Timer(
        _splashDuration,
        _navigateNext,
      );

      // Independent asynchronous startup checks.
      unawaited(controller.refreshUpdate());

      unawaited(
        controller.prepareProfile(fresh: true),
      );
    });
  }

  // ====================================================
  // NAVIGATION
  // ====================================================

  void _navigateNext() {
    if (!mounted || _navigated) return;

    _navigated = true;

    _timer?.cancel();

    _festiveController.stop();

    controller.finishSplash();

    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => const StartupGate(),
      ),
    );
  }

  // ====================================================
  // DISPOSE
  // ====================================================

  @override
  void dispose() {
    _timer?.cancel();
    _festiveController.dispose();

    super.dispose();
  }

  // ====================================================
  // ORIGINAL LOGO
  // ====================================================

  Widget _buildLogo() {
    return RepaintBoundary(
      child: Lottie.asset(
        'assets/logo.json',
        width: 400,
        repeat: false,
        errorBuilder: (_, __, ___) {
          return const Text(
            'FASTever',
            style: TextStyle(
              fontSize: 40,
              fontWeight: FontWeight.w900,
              color: Colors.black,
              fontStyle: FontStyle.italic,
            ),
          );
        },
      ),
    );
  }

  // ====================================================
  // FESTIVE GREETING
  // ====================================================

  Widget _buildFestiveGreeting() {
    return const Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.auto_awesome_rounded,
              color: Color(0xFF795500),
              size: 15,
            ),

            SizedBox(width: 9),

            Text(
              'SEASON OF JOY',
              style: TextStyle(
                color: Color(0xFF795500),
                fontSize: 10,
                fontWeight: FontWeight.w800,
                letterSpacing: 3,
              ),
            ),

            SizedBox(width: 9),

            Icon(
              Icons.auto_awesome_rounded,
              color: Color(0xFF795500),
              size: 15,
            ),
          ],
        ),

        SizedBox(height: 12),

        Text(
          'Merry Christmas',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 23,
            fontWeight: FontWeight.w800,
            color: Color(0xFF173F32),
            letterSpacing: -0.5,
          ),
        ),

        SizedBox(height: 4),

        Text(
          '& Happy New Year',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w600,
            color: Color(0xFF302700),
          ),
        ),

        SizedBox(height: 8),

        Text(
          '2 0 2 7',
          style: TextStyle(
            fontSize: 32,
            fontWeight: FontWeight.w900,
            color: Colors.black,
            letterSpacing: 2,
          ),
        ),

        SizedBox(height: 12),

        Text(
          'Delivering happiness, every day.',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w500,
            color: Color(0xFF594500),
            letterSpacing: 0.4,
          ),
        ),
      ],
    );
  }

  // ====================================================
  // MAIN SPLASH UI
  // ====================================================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _brandYellow,

      body: Stack(
        fit: StackFit.expand,
        children: [

          // --------------------------------------------
          // FESTIVE BACKGROUND
          // --------------------------------------------

          if (_enableFestiveTheme)
            Positioned.fill(
              child: IgnorePointer(
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _FestiveBackgroundPainter(),
                  ),
                ),
              ),
            ),

          // --------------------------------------------
          // ANIMATED SNOW & SPARKLES
          // --------------------------------------------

          if (_enableFestiveTheme)
            Positioned.fill(
              child: IgnorePointer(
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _FestiveParticlesPainter(
                      animation: _festiveController,
                    ),
                  ),
                ),
              ),
            ),

          // --------------------------------------------
          // ORIGINAL FASTEVER LOGO
          // --------------------------------------------

          Center(
            child: _buildLogo(),
          ),

          // --------------------------------------------
          // CHRISTMAS & NEW YEAR GREETING
          // --------------------------------------------

          if (_enableFestiveTheme)
            SafeArea(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  // Avoid overlap on short displays.
                  if (constraints.maxHeight < 420) {
                    return const SizedBox.shrink();
                  }

                  return Align(
                    alignment: Alignment.bottomCenter,
                    child: Padding(
                      padding: EdgeInsets.only(
                        left: 20,
                        right: 20,
                        bottom: constraints.maxHeight * 0.055,
                      ),
                      child: FadeTransition(
                        opacity: Tween<double>(
                          begin: 0.75,
                          end: 1.0,
                        ).animate(
                          CurvedAnimation(
                            parent: _festiveController,
                            curve: const Interval(
                              0.0,
                              0.5,
                              curve: Curves.easeOut,
                            ),
                          ),
                        ),
                        child: _buildFestiveGreeting(),
                      ),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

// ======================================================
// STATIC FESTIVE BACKGROUND
// ======================================================

class _FestiveBackgroundPainter extends CustomPainter {
  static const Color _darkGreen = Color(0xFF174D36);

  static const Color _christmasRed = Color(0xFFB92732);

  static const Color _gold = Color(0xFFFFE49A);

  @override
  void paint(Canvas canvas, Size size) {
    _drawCornerGlow(canvas, size);

    _drawLightString(canvas, size);

    _drawOrnament(
      canvas,
      x: size.width * 0.09,
      y: 94,
      radius: 15,
      color: _christmasRed,
    );

    _drawOrnament(
      canvas,
      x: size.width * 0.21,
      y: 61,
      radius: 10,
      color: _darkGreen,
    );

    _drawOrnament(
      canvas,
      x: size.width * 0.79,
      y: 61,
      radius: 10,
      color: _darkGreen,
    );

    _drawOrnament(
      canvas,
      x: size.width * 0.91,
      y: 94,
      radius: 15,
      color: _christmasRed,
    );

    _drawPineBranch(
      canvas,
      Offset(0, 0),
      1,
    );

    _drawPineBranch(
      canvas,
      Offset(size.width, 0),
      -1,
    );

    _drawBottomStars(canvas, size);
  }

  // ====================================================
  // SOFT FESTIVE GLOW
  // ====================================================

  void _drawCornerGlow(Canvas canvas, Size size) {
    final paint = Paint()
      ..shader = const RadialGradient(
        colors: [
          Color(0x55FFFFFF),
          Color(0x00FFFFFF),
        ],
      ).createShader(
        Rect.fromCircle(
          center: Offset(
            size.width / 2,
            size.height * 0.12,
          ),
          radius: size.width * 0.65,
        ),
      );

    canvas.drawRect(
      Offset.zero & size,
      paint,
    );
  }

  // ====================================================
  // CHRISTMAS LIGHT STRING
  // ====================================================

  void _drawLightString(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, 10)
      ..quadraticBezierTo(
        size.width / 2,
        90,
        size.width,
        10,
      );

    final wirePaint = Paint()
      ..color = const Color(0x884D562B)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;

    canvas.drawPath(path, wirePaint);

    const colors = [
      Color(0xFFFFF5D6),
      Color(0xFFB92732),
      Color(0xFF28704A),
      Color(0xFFFFFFFF),
    ];

    final bulbPaint = Paint();

    const count = 15;

    for (int i = 0; i < count; i++) {
      final t = i / (count - 1);

      final x = size.width * t;

      final y = 10 + 160 * t * (1 - t);

      final center = Offset(x, y + 5);

      bulbPaint.color = colors[i % colors.length]
          .withOpacity(0.18);

      canvas.drawCircle(
        center,
        7,
        bulbPaint,
      );

      bulbPaint.color = colors[i % colors.length];

      canvas.drawOval(
        Rect.fromCenter(
          center: center,
          width: 5,
          height: 8,
        ),
        bulbPaint,
      );
    }
  }

  // ====================================================
  // HANGING CHRISTMAS ORNAMENTS
  // ====================================================

  void _drawOrnament(
    Canvas canvas, {
    required double x,
    required double y,
    required double radius,
    required Color color,
  }) {
    final paint = Paint()
      ..color = const Color(0xAA795500)
      ..strokeWidth = 1;

    canvas.drawLine(
      Offset(x, 0),
      Offset(x, y - radius),
      paint,
    );

    final center = Offset(x, y);

    paint.shader = RadialGradient(
      center: const Alignment(-0.4, -0.5),
      colors: [
        Color.lerp(color, Colors.white, 0.4)!,
        color,
        Color.lerp(color, Colors.black, 0.2)!,
      ],
    ).createShader(
      Rect.fromCircle(
        center: center,
        radius: radius,
      ),
    );

    canvas.drawCircle(
      center,
      radius,
      paint,
    );

    paint.shader = null;

    paint.color = _gold;

    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(x, y - radius - 2),
          width: radius * 0.65,
          height: 5,
        ),
        const Radius.circular(1.5),
      ),
      paint,
    );

    paint.color = Colors.white.withOpacity(0.45);

    canvas.drawCircle(
      Offset(
        x - radius * 0.3,
        y - radius * 0.35,
      ),
      radius * 0.18,
      paint,
    );

    paint.color = _gold.withOpacity(0.75);

    paint.strokeWidth = 1;

    canvas.drawLine(
      Offset(x - radius * 0.75, y + 2),
      Offset(x + radius * 0.75, y + 2),
      paint,
    );
  }

  // ====================================================
  // CHRISTMAS PINE BRANCHES
  // ====================================================

  void _drawPineBranch(
    Canvas canvas,
    Offset origin,
    double direction,
  ) {
    final paint = Paint()
      ..color = _darkGreen
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;

    final end = Offset(
      origin.dx + 70 * direction,
      origin.dy + 23,
    );

    canvas.drawLine(origin, end, paint);

    for (int i = 0; i < 12; i++) {
      final t = i / 12;

      final base = Offset.lerp(
        origin,
        end,
        t,
      )!;

      final length = 19 * (1 - t) + 5;

      paint.color = i.isEven
          ? const Color(0xFF174D36)
          : const Color(0xFF32764D);

      canvas.drawLine(
        base,
        Offset(
          base.dx - length * direction,
          base.dy + length,
        ),
        paint,
      );

      canvas.drawLine(
        base,
        Offset(
          base.dx + length * direction * 0.3,
          base.dy - length * 0.7,
        ),
        paint,
      );
    }

    paint.color = _christmasRed;

    canvas.drawCircle(
      Offset(
        origin.dx + 20 * direction,
        origin.dy + 20,
      ),
      3.5,
      paint,
    );

    canvas.drawCircle(
      Offset(
        origin.dx + 27 * direction,
        origin.dy + 24,
      ),
      3,
      paint,
    );
  }

  // ====================================================
  // BOTTOM DECORATIVE STARS
  // ====================================================

  void _drawBottomStars(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withOpacity(0.65);

    final positions = [
      Offset(size.width * 0.08, size.height * 0.83),
      Offset(size.width * 0.14, size.height * 0.94),
      Offset(size.width * 0.90, size.height * 0.84),
      Offset(size.width * 0.85, size.height * 0.95),
    ];

    for (int i = 0; i < positions.length; i++) {
      _drawStar(
        canvas,
        positions[i],
        i.isEven ? 6 : 4,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(
    covariant _FestiveBackgroundPainter oldDelegate,
  ) {
    return false;
  }
}

// ======================================================
// LIGHTWEIGHT FESTIVE PARTICLE MODEL
// ======================================================

class _FestiveParticle {
  final double x;
  final double y;
  final double size;
  final double speed;
  final double phase;

  const _FestiveParticle({
    required this.x,
    required this.y,
    required this.size,
    required this.speed,
    required this.phase,
  });
}

// ======================================================
// ANIMATED SNOW, SPARKLES & CONFETTI
// ======================================================

class _FestiveParticlesPainter extends CustomPainter {
  final Animation<double> animation;

  _FestiveParticlesPainter({
    required this.animation,
  }) : super(repaint: animation);

  // Generate particles only once.
  // No random generation during animation frames.

  static final List<_FestiveParticle> _snowParticles =
      _generateParticles(28, 27);

  static final List<_FestiveParticle> _sparkleParticles =
      _generateParticles(10, 45);

  static final List<_FestiveParticle> _confettiParticles =
      _generateParticles(12, 81);

  static List<_FestiveParticle> _generateParticles(
    int count,
    int seed,
  ) {
    final random = math.Random(seed);

    return List.generate(
      count,
      (_) => _FestiveParticle(
        x: random.nextDouble(),
        y: random.nextDouble(),
        size: 1.2 + random.nextDouble() * 2.4,
        speed: 0.08 + random.nextDouble() * 0.18,
        phase: random.nextDouble() * math.pi * 2,
      ),
      growable: false,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    final progress = animation.value;

    final paint = Paint()
      ..isAntiAlias = true;

    _drawSnow(
      canvas,
      size,
      progress,
      paint,
    );

    _drawSparkles(
      canvas,
      size,
      progress,
      paint,
    );

    _drawConfetti(
      canvas,
      size,
      progress,
      paint,
    );
  }

  // ====================================================
  // KEEP LOGO AREA CLEAN
  // ====================================================

  bool _insideLogoArea(
    double x,
    double y,
    Size size,
  ) {
    return x > size.width * 0.12 &&
        x < size.width * 0.88 &&
        y > size.height * 0.30 &&
        y < size.height * 0.65;
  }

  // ====================================================
  // FALLING SNOW
  // ====================================================

  void _drawSnow(
    Canvas canvas,
    Size size,
    double progress,
    Paint paint,
  ) {
    for (final particle in _snowParticles) {
      final x = (
        particle.x * size.width +
        math.sin(
          progress * math.pi * 2 + particle.phase,
        ) * 12
      ) % size.width;

      final y = (
        particle.y + progress * particle.speed
      ) % 1.0 * size.height;

      if (_insideLogoArea(x, y, size)) {
        continue;
      }

      paint.color = Colors.white.withOpacity(
        0.40 + particle.size * 0.10,
      );

      canvas.drawCircle(
        Offset(x, y),
        particle.size,
        paint,
      );
    }
  }

  // ====================================================
  // TWINKLING FESTIVE STARS
  // ====================================================

  void _drawSparkles(
    Canvas canvas,
    Size size,
    double progress,
    Paint paint,
  ) {
    for (final particle in _sparkleParticles) {
      final x = particle.x * size.width;

      final y = particle.y * size.height;

      if (_insideLogoArea(x, y, size)) {
        continue;
      }

      final twinkle = (
        math.sin(
          progress * math.pi * 4 + particle.phase,
        ) + 1
      ) / 2;

      paint.color = Colors.white.withOpacity(
        0.20 + twinkle * 0.65,
      );

      _drawStar(
        canvas,
        Offset(x, y),
        particle.size + twinkle * 2,
        paint,
      );
    }
  }

  // ====================================================
  // SUBTLE NEW YEAR CONFETTI
  // ====================================================

  void _drawConfetti(
    Canvas canvas,
    Size size,
    double progress,
    Paint paint,
  ) {
    const colors = [
      Color(0xFFB92732),
      Color(0xFF174D36),
      Color(0xFFFFF1BC),
      Color(0xFFFFFFFF),
    ];

    for (
      int i = 0;
      i < _confettiParticles.length;
      i++
    ) {
      final particle = _confettiParticles[i];

      // Confetti remains near the screen edges.

      final leftSide = i.isEven;

      final x = leftSide
          ? particle.x * size.width * 0.13
          : size.width -
              particle.x * size.width * 0.13;

      final y = (
        particle.y +
        progress * particle.speed * 1.5
      ) % 1.0 * size.height;

      final rotation =
          particle.phase + progress * math.pi * 2;

      paint.color = colors[i % colors.length]
          .withOpacity(0.65);

      canvas.save();

      canvas.translate(x, y);

      canvas.rotate(rotation);

      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset.zero,
            width: particle.size,
            height: particle.size * 2,
          ),
          const Radius.circular(1),
        ),
        paint,
      );

      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(
    covariant _FestiveParticlesPainter oldDelegate,
  ) {
    return oldDelegate.animation != animation;
  }
}

// ======================================================
// SHARED FOUR-POINT STAR
// ======================================================

void _drawStar(
  Canvas canvas,
  Offset center,
  double radius,
  Paint paint,
) {
  final innerRadius = radius * 0.25;

  final path = Path()
    ..moveTo(center.dx, center.dy - radius)
    ..lineTo(
      center.dx + innerRadius,
      center.dy - innerRadius,
    )
    ..lineTo(center.dx + radius, center.dy)
    ..lineTo(
      center.dx + innerRadius,
      center.dy + innerRadius,
    )
    ..lineTo(center.dx, center.dy + radius)
    ..lineTo(
      center.dx - innerRadius,
      center.dy + innerRadius,
    )
    ..lineTo(center.dx - radius, center.dy)
    ..lineTo(
      center.dx - innerRadius,
      center.dy - innerRadius,
    )
    ..close();

  canvas.drawPath(path, paint);
}
