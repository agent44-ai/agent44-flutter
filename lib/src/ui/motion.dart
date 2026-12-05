import 'dart:math' as math;

import 'material.dart';

/// The SDK's motion: the same tokens as every agent44 messenger (agent44-nextjs,
/// `docs/sdk/motion.md`). Only opacity and transform move. When the device asks for less
/// motion (`MediaQuery.disableAnimations`) nothing moves or scales: entrances become a
/// [micro] fade and loops stand still.
abstract final class Agent44Motion {
  /// Set to false to still every animation the SDK runs by itself (the typing dots, Ana's
  /// eyes, skeletons, entrances), for widget tests that wait for frames to settle.
  static bool animate = true;

  static const micro = Duration(milliseconds: 120);
  static const short = Duration(milliseconds: 200);
  static const medium = Duration(milliseconds: 280);
  static const long = Duration(milliseconds: 340);
  static const exit = Duration(milliseconds: 240);

  /// Anything arriving: easeOutCubic.
  static const Curve enter = Cubic(0.33, 1, 0.68, 1);

  /// Anything leaving: easeInCubic.
  static const Curve leave = Cubic(0.32, 0, 0.67, 0);

  /// Loops: easeInOutCubic.
  static const Curve move = Cubic(0.65, 0, 0.35, 1);

  /// A press coming back: a spring, stiffness 380, damping ratio 0.8 (about 400 ms).
  static const Curve settle = SpringCurve();
  static const settleDuration = Duration(milliseconds: 400);

  static const chipStagger = Duration(milliseconds: 30);
  static const messageStagger = Duration(milliseconds: 40);
  static const maxStaggerSteps = 3;
  static const skeletonDelay = Duration(milliseconds: 300);

  static const typingLoop = Duration(milliseconds: 1200);
  static const scanLoop = Duration(milliseconds: 1800);
  static const blinkLoop = Duration(milliseconds: 5500);
  static const skeletonLoop = Duration(milliseconds: 1200);

  /// Whether the device asks for less motion (or [animate] is off).
  static bool reduced(BuildContext context) => !animate || (MediaQuery.maybeDisableAnimationsOf(context) ?? false);
}

/// The settle spring as a curve: stiffness 380, damping ratio 0.8, mass 1, over
/// [Agent44Motion.settleDuration]. It overshoots by about 1.5% and comes to rest.
class SpringCurve extends Curve {
  const SpringCurve();

  static final double _omega = math.sqrt(380);
  static const double _zeta = 0.8;
  static final double _omegaD = _omega * math.sqrt(1 - _zeta * _zeta);

  @override
  double transformInternal(double t) {
    final s = t * Agent44Motion.settleDuration.inMilliseconds / 1000;
    final envelope = math.exp(-_zeta * _omega * s);
    return 1 - envelope * (math.cos(_omegaD * s) + (_zeta * _omega / _omegaD) * math.sin(_omegaD * s));
  }
}

/// How something comes in.
enum Agent44EnterKind {
  /// A message from the team or Ana: fades in, rises 8 pt, scales from 0.98.
  message,

  /// The user's own message: rises 12 pt.
  sent,

  /// A quick-reply chip: rises 6 pt.
  chip,

  /// A typing row, a dialog or a card: fades in, scales from 0.96.
  pop,

  /// A tab's page: fades in, rises 4 pt.
  tab,

  /// Only fades in.
  fade,
}

/// Plays an entrance on [child] once, when it's first built with [animate] (later builds
/// never restart or cut it), and again whenever [replay] changes. Under reduced motion
/// it's a [Agent44Motion.micro] fade.
class Agent44Enter extends StatefulWidget {
  const Agent44Enter({
    super.key,
    required this.child,
    this.kind = Agent44EnterKind.message,
    this.animate = true,
    this.delay = Duration.zero,
    this.replay,
    this.alignment = AlignmentDirectional.bottomStart,
  });

  final Widget child;
  final Agent44EnterKind kind;

  /// Read only when the widget is first built.
  final bool animate;
  final Duration delay;
  final Object? replay;

  /// Where a scale grows from.
  final AlignmentGeometry alignment;

  @override
  State<Agent44Enter> createState() => _Agent44EnterState();
}

class _Agent44EnterState extends State<Agent44Enter> with SingleTickerProviderStateMixin {
  late final AnimationController _t = AnimationController(vsync: this, value: widget.animate ? 0 : 1);
  bool _reduced = false;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = Agent44Motion.reduced(context);
    if (!_started) {
      _started = true;
      if (widget.animate) _play(widget.delay);
    }
  }

  @override
  void didUpdateWidget(Agent44Enter old) {
    super.didUpdateWidget(old);
    if (old.replay != widget.replay) _play(Duration.zero);
  }

  void _play(Duration delay) {
    if (!Agent44Motion.animate) {
      _t.value = 1;
      return;
    }
    _t.duration = _reduced ? Agent44Motion.micro : Agent44Motion.short;
    _t.value = 0;
    if (delay == Duration.zero || _reduced) {
      _delayFraction = 0;
      _t.forward();
    } else {
      // The stagger as a still start: no timer, so nothing is left pending.
      final total = delay + Agent44Motion.short;
      _t.duration = total;
      _delayFraction = delay.inMicroseconds / total.inMicroseconds;
      _t.forward();
    }
  }

  double _delayFraction = 0;

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _t,
    child: widget.child,
    builder: (context, child) {
      final raw = _t.value;
      if (raw >= 1) return child!;
      final linear = _delayFraction == 0 ? raw : ((raw - _delayFraction) / (1 - _delayFraction)).clamp(0.0, 1.0);
      if (_reduced) return Opacity(opacity: linear, child: child);
      final p = Agent44Motion.enter.transform(linear);
      final (dy, scale) = switch (widget.kind) {
        Agent44EnterKind.message => (8.0, 0.98),
        Agent44EnterKind.sent => (12.0, 1.0),
        Agent44EnterKind.chip => (6.0, 1.0),
        Agent44EnterKind.pop => (0.0, 0.96),
        Agent44EnterKind.tab => (4.0, 1.0),
        Agent44EnterKind.fade => (0.0, 1.0),
      };
      return Opacity(
        opacity: p,
        child: Transform.translate(
          offset: Offset(0, dy * (1 - p)),
          child: scale == 1
              ? child
              : Transform.scale(
                  scale: scale + (1 - scale) * p,
                  alignment: widget.alignment.resolve(Directionality.of(context)),
                  child: child,
                ),
        ),
      );
    },
  );
}

/// Presses [child] to [scale] under the finger and lets it spring back on
/// [Agent44Motion.settle]. Still under reduced motion.
class Agent44Press extends StatefulWidget {
  const Agent44Press({super.key, required this.child, this.scale = 0.94, this.enabled = true});

  final Widget child;
  final double scale;
  final bool enabled;

  @override
  State<Agent44Press> createState() => _Agent44PressState();
}

class _Agent44PressState extends State<Agent44Press> {
  bool _down = false;

  void _set(bool down) {
    if (_down != down && mounted) setState(() => _down = down);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled || Agent44Motion.reduced(context)) return widget.child;
    return Listener(
      onPointerDown: (_) => _set(true),
      onPointerUp: (_) => _set(false),
      onPointerCancel: (_) => _set(false),
      child: AnimatedScale(
        scale: _down ? widget.scale : 1,
        duration: _down ? Agent44Motion.micro : Agent44Motion.settleDuration,
        curve: _down ? Agent44Motion.enter : Agent44Motion.settle,
        child: widget.child,
      ),
    );
  }
}

/// A loading shape: nothing for [Agent44Motion.skeletonDelay], so a quick load never
/// flashes it, then a sunken block that pulses between full and half opacity (still under
/// reduced motion). Content replaces it in one step.
class Agent44Skeleton extends StatefulWidget {
  const Agent44Skeleton({super.key, required this.color, this.width, this.height = 12, this.radius = 6});

  final Color color;
  final double? width;
  final double height;
  final double radius;

  @override
  State<Agent44Skeleton> createState() => _Agent44SkeletonState();
}

class _Agent44SkeletonState extends State<Agent44Skeleton> with TickerProviderStateMixin {
  // One clock: the first 300 ms hidden, a 200 ms fade, then the pulse.
  late final AnimationController _clock = AnimationController(vsync: this, duration: Agent44Motion.skeletonLoop);
  late final AnimationController _show = AnimationController(vsync: this, duration: Agent44Motion.skeletonDelay + Agent44Motion.short);
  bool _reduced = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = Agent44Motion.reduced(context);
    if (!Agent44Motion.animate) {
      _show.value = 1;
      _clock.stop();
      return;
    }
    if (_show.value == 0 && !_show.isAnimating) _show.forward();
    if (_reduced) {
      _clock.stop();
      _clock.value = 0;
    } else if (!_clock.isAnimating) {
      _clock.repeat();
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    _show.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: AnimatedBuilder(
      animation: Listenable.merge([_clock, _show]),
      builder: (context, _) {
        final delay = Agent44Motion.skeletonDelay.inMicroseconds / (_show.duration!.inMicroseconds);
        final shown = ((_show.value - delay) / (1 - delay)).clamp(0.0, 1.0);
        final wave = _clock.isAnimating ? Agent44Motion.move.transform(1 - (2 * _clock.value - 1).abs()) : 0.0;
        return Opacity(
          opacity: shown * (1 - 0.5 * wave),
          child: Container(
            width: widget.width,
            height: widget.height,
            decoration: BoxDecoration(color: widget.color, borderRadius: BorderRadius.circular(widget.radius)),
          ),
        );
      },
    ),
  );
}

/// The SDK's screen push: in from the end edge a third of the width while fading in, on
/// [Agent44Motion.medium]; back on [Agent44Motion.exit]. On iOS and macOS it keeps the
/// platform's push, with its swipe back. In place under reduced motion.
class Agent44PageRoute<T> extends MaterialPageRoute<T> {
  Agent44PageRoute({required super.builder, super.fullscreenDialog});

  @override
  Duration get transitionDuration => Agent44Motion.medium;

  @override
  Duration get reverseTransitionDuration => Agent44Motion.exit;

  @override
  Widget buildTransitions(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation, Widget child) {
    final platform = Theme.of(context).platform;
    if (!fullscreenDialog && (platform == TargetPlatform.iOS || platform == TargetPlatform.macOS)) {
      return super.buildTransitions(context, animation, secondaryAnimation, child);
    }
    if (Agent44Motion.reduced(context)) return FadeTransition(opacity: animation, child: child);
    final curved = CurvedAnimation(parent: animation, curve: Agent44Motion.enter, reverseCurve: Agent44Motion.leave);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    if (fullscreenDialog) {
      return SlideTransition(
        position: Tween<Offset>(begin: const Offset(0, 1), end: Offset.zero).animate(curved),
        child: child,
      );
    }
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween<Offset>(begin: Offset(rtl ? -1 / 3 : 1 / 3, 0), end: Offset.zero).animate(curved),
        child: child,
      ),
    );
  }
}
