import 'dart:math' as math;
import 'package:flutter/material.dart';

const Color _kSplashDeepOlive = Color(0xFF1A2F25);
const Color _kSplashTerracotta = Color(0xFFC85A32);

/// Global route transition builder for MaterialPageRoute / Navigator.push.
class PaintSplashPageTransitionsBuilder extends PageTransitionsBuilder {
  const PaintSplashPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (route.isFirst) return child;

    return _PaintSplashOverlay(
      progress: animation,
      child: child,
    );
  }
}

/// Custom route with a tuned 620ms duration for dramatic full-screen splashes:
/// Navigator.of(context).push(PaintSplashRoute(builder: (_) => NextScreen()));
class PaintSplashRoute<T> extends PageRouteBuilder<T> {
  PaintSplashRoute({
    required WidgetBuilder builder,
    Duration duration = const Duration(milliseconds: 1000),
  }) : super(
          transitionDuration: duration,
          reverseTransitionDuration: const Duration(milliseconds: 850),
          pageBuilder: (context, animation, secondaryAnimation) =>
              builder(context),
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            return _PaintSplashOverlay(
              progress: animation,
              child: child,
            );
          },
        );
}

/// Wrap state-driven screen changes (like AuthWrapper or bottom-nav tabs)
/// so switching screens splashes paint smoothly across the viewport.
class PaintSplashSwitcher extends StatefulWidget {
  final Widget child;
  final Duration duration;

  const PaintSplashSwitcher({
    super.key,
    required this.child,
    this.duration = const Duration(milliseconds: 1000),
  });

  @override
  State<PaintSplashSwitcher> createState() => _PaintSplashSwitcherState();
}

class _PaintSplashSwitcherState extends State<PaintSplashSwitcher>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late Widget _displayedChild;
  Widget? _incomingChild;
  bool _swapped = false;

  @override
  void initState() {
    super.initState();
    _displayedChild = widget.child;
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
    )..addListener(_handleTick);
  }

  void _handleTick() {
    // Swap to the new screen right when the paint covers 100% of the viewport
    if (!_swapped && _controller.value >= 0.48 && _incomingChild != null) {
      setState(() {
        _displayedChild = _incomingChild!;
        _swapped = true;
      });
    }
  }

  @override
  void didUpdateWidget(covariant PaintSplashSwitcher oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.child.key != oldWidget.child.key ||
        widget.child.runtimeType != oldWidget.child.runtimeType) {
      _incomingChild = widget.child;
      _swapped = false;
      _controller.forward(from: 0.0);
    } else {
      // Same screen type/key rebuilding with updated data: update immediately
      _displayedChild = widget.child;
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_handleTick);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final double t = _controller.value;
        final bool isAnimating = _controller.isAnimating;

        final double expand = Curves.easeOutQuart.transform(
          (t / 0.48).clamp(0.0, 1.0),
        );
        final double dissolve = t <= 0.48
            ? 0.0
            : Curves.easeInOutCubic.transform(((t - 0.48) / 0.52).clamp(0.0, 1.0));

        final double scale = isAnimating && _swapped
            ? 0.975 + 0.025 * dissolve
            : 1.0;

        return Stack(
          fit: StackFit.expand,
          children: [
            RepaintBoundary(
              child: Transform.scale(
                scale: scale,
                child: _displayedChild,
              ),
            ),
            if (isAnimating && (1.0 - dissolve) > 0.002)
              IgnorePointer(
                child: CustomPaint(
                  painter: _FastPaintSplashPainter(
                    expandProgress: expand,
                    dissolveProgress: dissolve,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _PaintSplashOverlay extends StatelessWidget {
  final Animation<double> progress;
  final Widget child;

  const _PaintSplashOverlay({
    required this.progress,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: progress,
      child: RepaintBoundary(child: child),
      builder: (context, cachedChild) {
        final double t = progress.value;

        // 0.00 -> 0.48: Paint bursts outward and covers the whole screen
        // 0.48 -> 1.00: New screen settles in as paint dissolves cleanly
        final bool showIncoming = t >= 0.48;

        final double expand = Curves.easeOutQuart.transform(
          (t / 0.48).clamp(0.0, 1.0),
        );
        final double dissolve = t <= 0.48
            ? 0.0
            : Curves.easeInOutCubic.transform(((t - 0.48) / 0.52).clamp(0.0, 1.0));

        final double childScale = showIncoming ? (0.975 + 0.025 * dissolve) : 1.0;
        final double paintAlpha = (1.0 - dissolve).clamp(0.0, 1.0);

        return Stack(
          fit: StackFit.expand,
          children: [
            Visibility(
              visible: showIncoming,
              maintainState: true,
              child: Transform.scale(
                scale: childScale,
                child: cachedChild,
              ),
            ),
            if (paintAlpha > 0.002)
              IgnorePointer(
                child: CustomPaint(
                  painter: _FastPaintSplashPainter(
                    expandProgress: expand,
                    dissolveProgress: dissolve,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _FastPaintSplashPainter extends CustomPainter {
  final double expandProgress;
  final double dissolveProgress;

  const _FastPaintSplashPainter({
    required this.expandProgress,
    required this.dissolveProgress,
  });

  static const int _steps = 120;

  // Precomputed unit-circle trig and organic splash wave tables (computed once)
  static final List<double> _cosTable = List<double>.generate(
    _steps + 1,
    (i) => math.cos((i / _steps) * 2 * math.pi),
    growable: false,
  );

  static final List<double> _sinTable = List<double>.generate(
    _steps + 1,
    (i) => math.sin((i / _steps) * 2 * math.pi),
    growable: false,
  );

  static final List<double> _oliveWave = List<double>.generate(
    _steps + 1,
    (i) {
      final theta = (i / _steps) * 2 * math.pi;
      return math.sin(theta * 11 + 0.4) * 0.65 +
          math.cos(theta * 7 - 0.64) * 0.35;
    },
    growable: false,
  );

  static final List<double> _terracottaWave = List<double>.generate(
    _steps + 1,
    (i) {
      final theta = (i / _steps) * 2 * math.pi;
      return math.sin(theta * 13 + 1.5) * 0.65 +
          math.cos(theta * 9 - 2.4) * 0.35;
    },
    growable: false,
  );

  static final List<({double cos, double sin, double distFactor, double size, bool isOlive})>
      _droplets = List.generate(14, (i) {
    final angle = (i / 14) * 2 * math.pi + 0.25;
    return (
      cos: math.cos(angle),
      sin: math.sin(angle),
      distFactor: 1.12 + (i % 3) * 0.07,
      size: 5.0 + (i % 4) * 2.5,
      isOlive: i.isOdd,
    );
  }, growable: false);

  @override
  void paint(Canvas canvas, Size size) {
    if (expandProgress <= 0.0) return;

    final double alpha = (1.0 - dissolveProgress).clamp(0.0, 1.0);
    if (alpha <= 0.002) return;

    final double cx = size.width * 0.5;
    final double cy = size.height * 0.5;
    final double diagonal = math.sqrt(
        size.width * size.width + size.height * size.height,
    );

    // Overshoot half-diagonal so corners are 100% covered before t = 0.48
    final double baseRadius =
        diagonal * 0.72 * (expandProgress + dissolveProgress * 0.14);

    // Smooth wave spikes near full coverage so no corner gaps appear
    final double cornerFill = ((expandProgress - 0.72) / 0.28).clamp(0.0, 1.0);
    final double amplitude =
        (1.0 - cornerFill * 0.9) * (size.shortestSide * 0.14) * expandProgress;

    final Paint olivePaint = Paint()
      ..color = _kSplashDeepOlive.withValues(alpha: alpha)
      ..style = PaintingStyle.fill;

    final Paint terracottaPaint = Paint()
      ..color = _kSplashTerracotta.withValues(alpha: alpha)
      ..style = PaintingStyle.fill;

    // 1. Deep Olive outer splash
    _drawFastLayer(
      canvas: canvas,
      cx: cx,
      cy: cy,
      baseRadius: baseRadius * 1.06,
      amplitude: amplitude * 1.15,
      waveTable: _oliveWave,
      paint: olivePaint,
    );

    // 2. Terracotta inner splash
    _drawFastLayer(
      canvas: canvas,
      cx: cx,
      cy: cy,
      baseRadius: baseRadius,
      amplitude: amplitude,
      waveTable: _terracottaWave,
      paint: terracottaPaint,
    );

    // 3. Expanding droplets
    final double dropletAlpha = alpha * (1.0 - cornerFill);
    if (dropletAlpha > 0.01) {
      final Paint dropOlive = Paint()
        ..color = _kSplashDeepOlive.withValues(alpha: dropletAlpha)
        ..style = PaintingStyle.fill;
      final Paint dropTerra = Paint()
        ..color = _kSplashTerracotta.withValues(alpha: dropletAlpha)
        ..style = PaintingStyle.fill;

      for (final d in _droplets) {
        final double dist = baseRadius * d.distFactor;
        canvas.drawCircle(
          Offset(cx + d.cos * dist, cy + d.sin * dist),
          d.size * expandProgress,
          d.isOlive ? dropOlive : dropTerra,
        );
      }
    }
  }

  void _drawFastLayer({
    required Canvas canvas,
    required double cx,
    required double cy,
    required double baseRadius,
    required double amplitude,
    required List<double> waveTable,
    required Paint paint,
  }) {
    final Path path = Path();
    for (int i = 0; i <= _steps; i++) {
      final double r = baseRadius + waveTable[i] * amplitude;
      final double x = cx + r * _cosTable[i];
      final double y = cy + r * _sinTable[i];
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
  bool shouldRepaint(covariant _FastPaintSplashPainter oldDelegate) {
    return oldDelegate.expandProgress != expandProgress ||
        oldDelegate.dissolveProgress != dissolveProgress;
  }
}