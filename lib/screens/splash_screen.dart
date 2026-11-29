import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

const Color kSplashDeepOlive = Color(0xFF1A2F25);
const Color kSplashWarmCream = Color(0xFFFBF9F5);
const Color kSplashTerracotta = Color(0xFFC85A32);

class SplashScreen extends StatefulWidget {
  final Widget nextScreen;
  final Duration minimumSplashDuration;

  const SplashScreen({
    super.key,
    required this.nextScreen,
    this.minimumSplashDuration = const Duration(milliseconds: 1700),
  });

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _paintScale;
  late final Animation<double> _paintOpacity;
  late final Animation<double> _logoFade;
  late final Animation<double> _logoScale;
  late final Animation<double> _textFade;

  @override
  void initState() {
    super.initState();

    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );

    // 1. Paint splashes onto the screen first (0% -> 55%)
    _paintScale = Tween<double>(begin: 0.15, end: 1.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.0, 0.55, curve: Curves.easeOutBack),
      ),
    );
    _paintOpacity = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.0, 0.25, curve: Curves.easeOut),
      ),
    );

    // 2. Jr. Warrior logo fades in over the paint splash (35% -> 90%)
    _logoFade = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.35, 0.90, curve: Curves.easeInOut),
      ),
    );
    _logoScale = Tween<double>(begin: 0.92, end: 1.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.35, 0.90, curve: Curves.easeOutCubic),
      ),
    );

    // 3. Title & spinner fade in cleanly at the end (55% -> 100%)
    _textFade = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.55, 1.0, curve: Curves.easeOut),
      ),
    );

    _controller.forward();
    _navigateNext();
  }

  Future<void> _navigateNext() async {
    await Future.delayed(widget.minimumSplashDuration);
    if (!mounted) return;

    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        pageBuilder: (_, __, ___) => widget.nextScreen,
        transitionDuration: const Duration(milliseconds: 350),
        transitionsBuilder: (_, animation, __, child) {
          return FadeTransition(opacity: animation, child: child);
        },
      ),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kSplashWarmCream,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 280,
              height: 280,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  // Animated Paint Splash Layer
                  FadeTransition(
                    opacity: _paintOpacity,
                    child: ScaleTransition(
                      scale: _paintScale,
                      child: CustomPaint(
                        size: const Size(280, 280),
                        painter: _PaintSplashPainter(),
                      ),
                    ),
                  ),
                  // Fading Jr. Warrior Logo Layer
                  FadeTransition(
                    opacity: _logoFade,
                    child: ScaleTransition(
                      scale: _logoScale,
                      child: Container(
                        width: 118,
                        height: 118,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.16),
                              blurRadius: 18,
                              offset: const Offset(0, 6),
                            ),
                          ],
                        ),
                        child: ClipOval(
                          child: Image.asset(
                            'web/icons/Icon-512.png',
                            width: 118,
                            height: 118,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => Container(
                              color: kSplashDeepOlive,
                              child: const Icon(
                                Icons.shield_rounded,
                                color: kSplashWarmCream,
                                size: 54,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            FadeTransition(
              opacity: _textFade,
              child: Column(
                children: [
                  Text(
                    'Jr. Warrior',
                    style: GoogleFonts.sourceSans3(
                      fontSize: 28,
                      fontWeight: FontWeight.bold,
                      color: kSplashDeepOlive,
                      letterSpacing: 0.3,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Self Mastery Camp for Kids',
                    style: GoogleFonts.sourceSans3(
                      fontSize: 14.5,
                      color: kSplashDeepOlive.withValues(alpha: 0.68),
                    ),
                  ),
                  const SizedBox(height: 26),
                  const SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      color: kSplashTerracotta,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PaintSplashPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);

    final olivePaint = Paint()
      ..color = kSplashDeepOlive.withValues(alpha: 0.90)
      ..style = PaintingStyle.fill;

    final terracottaPaint = Paint()
      ..color = kSplashTerracotta.withValues(alpha: 0.94)
      ..style = PaintingStyle.fill;

    // Deep olive under-splash
    _drawOrganicSplash(
      canvas: canvas,
      center: center.translate(6, -4),
      baseRadius: 74,
      lobes: 11,
      spikeAmplitude: 28,
      phaseOffset: 0.4,
      paint: olivePaint,
    );

    // Terracotta main paint splash
    _drawOrganicSplash(
      canvas: canvas,
      center: center.translate(-4, 4),
      baseRadius: 68,
      lobes: 13,
      spikeAmplitude: 32,
      phaseOffset: 1.3,
      paint: terracottaPaint,
    );

    // Surrounding paint droplets
    final droplets = <(Offset offset, double radius, Paint paint)>[
      (const Offset(-96, -68), 7.5, terracottaPaint),
      (const Offset(-112, -48), 4.0, olivePaint),
      (const Offset(94, -76), 8.5, olivePaint),
      (const Offset(114, -56), 4.5, terracottaPaint),
      (const Offset(104, 62), 8.0, terracottaPaint),
      (const Offset(84, 92), 5.0, olivePaint),
      (const Offset(-92, 74), 8.5, olivePaint),
      (const Offset(-114, 44), 4.5, terracottaPaint),
      (const Offset(14, -108), 6.0, terracottaPaint),
      (const Offset(-18, 106), 6.5, terracottaPaint),
      (const Offset(118, 6), 5.5, olivePaint),
      (const Offset(-120, -6), 5.5, terracottaPaint),
    ];

    for (final (offset, radius, paint) in droplets) {
      canvas.drawCircle(center + offset, radius, paint);
    }
  }

  void _drawOrganicSplash({
    required Canvas canvas,
    required Offset center,
    required double baseRadius,
    required int lobes,
    required double spikeAmplitude,
    required double phaseOffset,
    required Paint paint,
  }) {
    final path = Path();
    const int steps = 180;

    for (int i = 0; i <= steps; i++) {
      final theta = (i / steps) * 2 * math.pi;
      final wave1 = math.sin(theta * lobes + phaseOffset);
      final wave2 = math.cos(theta * (lobes - 4) - phaseOffset * 1.7);
      final radius =
          baseRadius + (wave1 * 0.65 + wave2 * 0.35) * spikeAmplitude;

      final x = center.dx + radius * math.cos(theta);
      final y = center.dy + radius * math.sin(theta);

      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    path.close();
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}