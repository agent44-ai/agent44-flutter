import 'dart:math' as math;

import 'material.dart';

/// agent44's AI agent as drawn everywhere (the Horizon character, agent44-nextjs
/// `components/horizon/`): a dark planet with a lit rim and two white eyes. Eyes always mean
/// the AI agent: teammates and contacts keep their photo or initial.
///
/// Proportions match the web: an eye is 0.10 of the diameter wide (0.12 below 32), 1.85 times
/// as tall, centres 2.9 eye widths apart, at 0.47 of the height (0.5 below 32).
enum HorizonExpression {
  /// Still, eyes open. (The web blinks; here a still face keeps the chat's frames idle,
  /// which matters for battery and for apps' widget tests that wait for frames to settle.)
  idle,

  /// The eyes slide side to side every 1.8 s: the AI agent is answering.
  scan,
}

/// The planet, mixed from [brand] and navy so any brand colour gives a dark, lit planet.
@immutable
class HorizonPlanet {
  const HorizonPlanet._(this.rim, this.a, this.b, this.c, this.core);

  /// Mixes the planet's five stops from [brand].
  factory HorizonPlanet.from(Color brand) => HorizonPlanet._(
    Color.lerp(brand, const Color(0xFFFFFFFF), 0.30)!,
    Color.lerp(brand, const Color(0xFF1B1A3E), 0.45)!,
    Color.lerp(brand, const Color(0xFF1B1A3E), 0.65)!,
    Color.lerp(brand, const Color(0xFF121129), 0.80)!,
    Color.lerp(brand, const Color(0xFF0B0B18), 0.90)!,
  );

  final Color rim, a, b, c, core;
}

/// The AI agent's avatar: [size] square, the planet from [brand].
class HorizonAvatar extends StatefulWidget {
  const HorizonAvatar({super.key, required this.brand, this.size = 20, this.expression = HorizonExpression.idle});

  final Color brand;
  final double size;
  final HorizonExpression expression;

  @override
  State<HorizonAvatar> createState() => _HorizonAvatarState();
}

class _HorizonAvatarState extends State<HorizonAvatar> with SingleTickerProviderStateMixin {
  late final AnimationController _clock = AnimationController(vsync: this, duration: _period);

  Duration get _period =>
      widget.expression == HorizonExpression.scan ? const Duration(milliseconds: 1800) : const Duration(milliseconds: 5500);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(HorizonAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.expression != widget.expression) {
      _sync(restart: true);
    }
  }

  void _sync({bool restart = false}) {
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (still || widget.expression != HorizonExpression.scan) {
      _clock.stop();
      _clock.value = 0;
    } else if (restart || !_clock.isAnimating) {
      _clock.repeat();
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: RepaintBoundary(
      child: AnimatedBuilder(
        animation: _clock,
        builder: (context, _) => CustomPaint(
          size: Size.square(widget.size),
          painter: _AvatarPainter(
            planet: HorizonPlanet.from(widget.brand),
            scan: widget.expression == HorizonExpression.scan && _clock.isAnimating ? math.sin(_clock.value * 2 * math.pi) : 0,
            blink: 1,
          ),
        ),
      ),
    ),
  );
}

class _AvatarPainter extends CustomPainter {
  _AvatarPainter({required this.planet, required this.scan, required this.blink});

  final HorizonPlanet planet;
  final double scan, blink;

  @override
  void paint(Canvas canvas, Size size) {
    final d = size.shortestSide;
    final small = d < 32;
    final centre = Offset(d / 2, d / 2);
    final r = d * 0.48;
    final rect = Rect.fromCircle(center: centre, radius: r);
    canvas.drawCircle(
      centre,
      r,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0, -0.92),
          radius: 1.0,
          colors: [planet.rim, planet.a, planet.b, planet.c, planet.core],
          stops: const [0, 0.2, 0.42, 0.68, 1],
        ).createShader(rect),
    );
    canvas.drawCircle(
      centre,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = d * (small ? 0.035 : 0.018)
        ..color = Color.fromRGBO(255, 255, 255, small ? 0.45 : 0.85),
    );
    final w = d * (small ? 0.12 : 0.10);
    paintHorizonEyes(canvas, Offset(d / 2 + scan * d * 0.05, d * (small ? 0.5 : 0.47)), w, const Color(0xFFFFFFFF), blink: blink);
  }

  @override
  bool shouldRepaint(_AvatarPainter old) => old.scan != scan || old.blink != blink || old.planet != planet;
}

/// Two eyes centred on [centre], each [w] wide, closed to [blink] of their height.
void paintHorizonEyes(Canvas canvas, Offset centre, double w, Color color, {double blink = 1}) {
  final h = w * 1.85 * blink;
  final paint = Paint()..color = color;
  for (final side in const [-1, 1]) {
    final c = centre.translate(side * w * 1.45, 0);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromCenter(center: c, width: w, height: math.max(h, w * 0.2)), Radius.circular(w / 2)),
      paint,
    );
  }
}

/// The launcher's eyes: [color] on the brand colour. Still, like [HorizonExpression.idle].
class HorizonEyes extends StatelessWidget {
  const HorizonEyes({super.key, required this.color, required this.size});

  final Color color;

  /// The box the eyes sit in; each eye is a fifth of it wide.
  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: _EyesPainter(color, 1));
}

class _EyesPainter extends CustomPainter {
  _EyesPainter(this.color, this.blink);
  final Color color;
  final double blink;

  @override
  void paint(Canvas canvas, Size size) => paintHorizonEyes(canvas, size.center(Offset.zero), size.shortestSide * 0.19, color, blink: blink);

  @override
  bool shouldRepaint(_EyesPainter old) => old.color != color || old.blink != blink;
}
