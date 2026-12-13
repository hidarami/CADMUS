import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import 'app_colors.dart';

// ─────────────────────────────────────────────────────────────────────────────
// MOTION
// How things move and what they are shaped like, outside the editor and the
// reader.
//
//   Springs     Every spring here is critically damped: no bounce, no
//               overshoot. Things glide in, slow down smoothly, and settle.
//   Touch       Controls yield a little under a finger ([Pressable]) and
//               return by the same kind of spring.
//   Shapes      Soft corners are continuous (squircle), not plain circular
//               arcs. Edge-to-edge surfaces stay straight.
//   Shadows     Wide, faint and diffused; never a hard drop shadow.
//   Big moments Opening the menu and starting a new piece use the liquid
//               reveal ([LiquidRoute]): a blob of ink grows from the thing you
//               touched, with a surface-tension wobble that settles.
//
// Rules of thumb: animate transform and opacity, not layout; one big motion
// per navigation, never one per touch.
// ─────────────────────────────────────────────────────────────────────────────

class Motion {
  Motion._();

  /// A critically damped spring (damping ratio 1: zero bounce).
  static SpringDescription critical(
          {double stiffness = 170, double mass = 1}) =>
      SpringDescription.withDampingRatio(
        mass: mass,
        stiffness: stiffness,
        ratio: 1.0,
      );

  /// Default glide for navigation and morphs.
  static final SpringDescription glide = critical(stiffness: 170);

  /// Slower, softer glide for large shapes.
  static final SpringDescription soft = critical(stiffness: 110);

  /// Quick yield when a finger lands on a control.
  static final SpringDescription press = critical(stiffness: 480);

  /// How far a pressed control shrinks.
  static const double pressedScale = 0.965;
}

/// A [Curve] shaped by a critically damped spring, for implicit animations
/// and route transitions: starts fast, decelerates smoothly, no overshoot.
class SpringCurve extends Curve {
  const SpringCurve({this.stiffness = 170, this.seconds = 0.7});

  final double stiffness;

  /// How long the spring is simulated for. The curve is stretched so it ends
  /// exactly at 1.
  final double seconds;

  @override
  double transformInternal(double t) {
    final sim =
        SpringSimulation(Motion.critical(stiffness: stiffness), 0, 1, 0);
    final end = sim.x(seconds);
    if (end <= 0) return t;
    return sim.x(t * seconds) / end;
  }
}

extension SpringAnimate on AnimationController {
  /// Moves this (unbounded) controller to [target] on a critically damped
  /// spring, carrying over the current velocity so direction changes stay
  /// smooth.
  TickerFuture springTo(double target, {SpringDescription? spring}) =>
      animateWith(
          SpringSimulation(spring ?? Motion.glide, value, target, velocity));
}

// ── Shapes and shadows ───────────────────────────────────────────────────────

class Squircle {
  Squircle._();

  /// A continuous-corner rounded rectangle.
  static ShapeBorder border(double radius,
          {BorderSide side = BorderSide.none}) =>
      RoundedSuperellipseBorder(
        borderRadius: BorderRadius.circular(radius),
        side: side,
      );

  static ShapeDecoration decoration({
    required Color color,
    double radius = 22,
    BorderSide side = BorderSide.none,
    List<BoxShadow>? shadows,
  }) =>
      ShapeDecoration(
        color: color,
        shape: border(radius, side: side),
        shadows: shadows,
      );
}

class SoftShadow {
  SoftShadow._();

  /// Wide, faint, diffused. In dark mode it is a faint halo instead.
  static List<BoxShadow> of({double lift = 1.0}) {
    final c = AppColors.dark ? Colors.white : Colors.black;
    return [
      BoxShadow(
        color: c.withValues(alpha: AppColors.dark ? 0.05 : 0.07),
        blurRadius: 36 * lift,
        spreadRadius: -4,
        offset: Offset(0, 14 * lift),
      ),
      BoxShadow(
        color: c.withValues(alpha: AppColors.dark ? 0.04 : 0.05),
        blurRadius: 10 * lift,
        offset: Offset(0, 2 * lift),
      ),
    ];
  }

  /// A hairline in the ink colour, used instead of a heavy border.
  static BorderSide hairline([double alpha = 0.12]) =>
      BorderSide(color: AppColors.ink.withValues(alpha: alpha), width: 1);
}

/// A squircle surface with a hairline and a soft shadow; optionally tappable
/// with the soft press.
class Surface extends StatelessWidget {
  const Surface({
    super.key,
    required this.child,
    this.radius = 22,
    this.color,
    this.padding,
    this.onTap,
    this.onLongPress,
    this.shadow = true,
    this.hairline = true,
    this.clip = true,
  });

  final Widget child;
  final double radius;
  final Color? color;
  final EdgeInsetsGeometry? padding;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool shadow;
  final bool hairline;
  final bool clip;

  @override
  Widget build(BuildContext context) {
    final shape = Squircle.border(
      radius,
      side: hairline ? SoftShadow.hairline() : BorderSide.none,
    );
    Widget body = Container(
      padding: padding,
      decoration: ShapeDecoration(
        color: color ?? AppColors.paper,
        shape: shape,
        shadows: shadow ? SoftShadow.of() : null,
      ),
      child: clip
          ? ClipPath(
              clipper: ShapeBorderClipper(shape: Squircle.border(radius)),
              child: child,
            )
          : child,
    );
    if (onTap != null || onLongPress != null) {
      body = Pressable(onTap: onTap, onLongPress: onLongPress, child: body);
    }
    return body;
  }
}

// ── Touch: soft yield ────────────────────────────────────────────────────────

/// Wraps a child so it gives a little under a finger and returns smoothly.
class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.scale = Motion.pressedScale,
    this.behavior = HitTestBehavior.opaque,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double scale;
  final HitTestBehavior behavior;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController.unbounded(vsync: this, value: 0);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _down() => _c.springTo(1, spring: Motion.press);
  void _up() => _c.springTo(0, spring: Motion.glide);

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null || widget.onLongPress != null;
    if (!enabled) return widget.child;
    return GestureDetector(
      behavior: widget.behavior,
      onTapDown: (_) => _down(),
      onTapUp: (_) => _up(),
      onTapCancel: _up,
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, child) {
          final t = _c.value.clamp(0.0, 1.0);
          return Transform.scale(
            scale: 1 - (1 - widget.scale) * t,
            child: child,
          );
        },
        child: widget.child,
      ),
    );
  }
}

/// Clips a header block with an S-curve bottom edge: straight sides, then
/// one smooth swoop across the bottom (the "learn up" reference shape).
/// Reserve the last 48 logical pixels for this wave.
class SCurveHeaderClipper extends CustomClipper<Path> {
  const SCurveHeaderClipper({this.progress = 0});
  final double progress;

  @override
  Path getClip(Size size) {
    final w = size.width;
    final h = size.height;
    final t = progress.clamp(0.0, 1.0);
    final crest = math.sin(math.pi * t);
    final rise = math.min(76.0, h * .24) * crest;
    final phase = math.sin(t * 2 * math.pi);
    return Path()
      ..lineTo(w, 0)
      ..lineTo(w, h - 30 - rise * (.52 - .32 * phase))
      ..cubicTo(
          w * (.68 + .18 * phase),
          h + 42 - rise * (.62 + phase),
          w * (.34 + .20 * phase),
          h - 88 - rise * (1.15 - phase),
          0,
          h - 10 - rise * (.85 + .3 * phase))
      ..close();
  }

  @override
  bool shouldReclip(SCurveHeaderClipper oldClipper) =>
      progress != oldClipper.progress;
}

// ── Liquid reveal (big navigation moments) ───────────────────────────────────

/// The outline of a blob of "ink" centred on [center] with the given
/// [radius]. [wobble] (0 to about 0.12) bends the edge like surface tension;
/// [phase] slides the bends around so the edge seems to flow.
Path liquidBlobPath(Offset center, double radius,
    {double wobble = 0, double phase = 0}) {
  const n = 96;
  final points = <Offset>[];
  for (int i = 0; i < n; i++) {
    final a = 2 * math.pi * i / n;
    final bend = 0.5 * math.sin(3 * a + phase) +
        0.3 * math.sin(5 * a - phase * 1.3) +
        0.2 * math.sin(2 * a + phase * 0.7);
    final r = radius * (1 + wobble * bend);
    points.add(center + Offset(math.cos(a) * r, math.sin(a) * r));
  }
  return Path()..addPolygon(points, true);
}

class _BlobClipper extends CustomClipper<Path> {
  _BlobClipper(this.center, this.radius, this.wobble, this.phase);
  final Offset center;
  final double radius;
  final double wobble;
  final double phase;

  @override
  Path getClip(Size size) =>
      liquidBlobPath(center, radius, wobble: wobble, phase: phase);

  @override
  bool shouldReclip(_BlobClipper old) =>
      old.center != center ||
      old.radius != radius ||
      old.wobble != wobble ||
      old.phase != phase;
}

class _RimPainter extends CustomPainter {
  _RimPainter(this.center, this.radius, this.wobble, this.phase, this.width,
      this.color);
  final Offset center;
  final double radius;
  final double wobble;
  final double phase;
  final double width;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (width <= 0.2) return;
    canvas.drawPath(
      liquidBlobPath(center, radius, wobble: wobble, phase: phase),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(_RimPainter old) =>
      old.radius != radius || old.width != width || old.phase != phase;
}

/// Grows the route's page out of a point on the screen, as a blob of ink with
/// a surface-tension wobble that settles into a full-screen page. Closing
/// plays it backwards, collapsing into the same point.
class LiquidRoute<T> extends PageRouteBuilder<T> {
  LiquidRoute({
    required WidgetBuilder builder,
    required this.origin,
    this.rim = false,
    super.settings,
  }) : super(
          opaque: false,
          transitionDuration: const Duration(milliseconds: 900),
          reverseTransitionDuration: const Duration(milliseconds: 700),
          pageBuilder: (context, animation, secondary) => builder(context),
          transitionsBuilder: (context, animation, secondary, child) =>
              _LiquidReveal(
            animation: animation,
            origin: origin,
            rim: rim,
            child: child,
          ),
        );

  /// Where the blob grows from, in screen coordinates.
  final Offset origin;

  /// Draws an ink rim around the growing edge (use it when the page itself is
  /// the same colour as what is behind it).
  final bool rim;
}

class _LiquidReveal extends StatelessWidget {
  const _LiquidReveal({
    required this.animation,
    required this.origin,
    required this.rim,
    required this.child,
  });

  final Animation<double> animation;
  final Offset origin;
  final bool rim;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    final size = MediaQuery.sizeOf(context);
    final far = [
      (origin - Offset.zero).distance,
      (origin - Offset(size.width, 0)).distance,
      (origin - Offset(0, size.height)).distance,
      (origin - Offset(size.width, size.height)).distance,
    ].reduce(math.max);
    final maxRadius = far * 1.18; // the wobble must clear the farthest corner
    const curve = SpringCurve(stiffness: 120, seconds: 0.9);

    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, child) {
        final raw = animation.value;
        if (raw >= 0.999) return child!;
        if (raw <= 0) return const SizedBox.shrink();
        final p = curve.transform(raw);
        final radius = p * maxRadius;
        // The edge wobbles most in the middle of the motion and settles flat.
        final wobble = 0.11 * math.sin(math.pi * p.clamp(0.0, 1.0));
        final phase = raw * 7.0;
        return Stack(
          fit: StackFit.expand,
          children: [
            ClipPath(
              clipper: _BlobClipper(origin, radius, wobble, phase),
              child: child,
            ),
            if (rim)
              IgnorePointer(
                child: CustomPaint(
                  painter: _RimPainter(
                    origin,
                    radius,
                    wobble,
                    phase,
                    (1 - p) * 12,
                    AppColors.ink,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class ProfileArchClipper extends CustomClipper<Path> {
  const ProfileArchClipper();

  @override
  Path getClip(Size size) {
    final w = size.width;
    final h = size.height;
    return Path()
      ..lineTo(w, 0)
      ..lineTo(w, h)
      ..cubicTo(w * .75, h - 92, w * .25, h - 92, 0, h)
      ..close();
  }

  @override
  bool shouldReclip(ProfileArchClipper oldClipper) => false;
}

/// Moves a cached cover more slowly than the text scrolling over it.
class ReadingCover extends StatelessWidget {
  const ReadingCover({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final position = Scrollable.maybeOf(context)?.position;
    if (position == null || MediaQuery.disableAnimationsOf(context)) {
      return child;
    }
    return ClipRect(
      child: AnimatedBuilder(
        animation: position,
        child: RepaintBoundary(child: child),
        builder: (_, cover) => Transform.translate(
          offset: Offset(
              0,
              position.hasPixels
                  ? (position.pixels * .27).clamp(0.0, 88.0)
                  : 0),
          child: cover,
        ),
      ),
    );
  }
}

class PageRule extends StatelessWidget {
  const PageRule({super.key});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 16),
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 620),
          curve: const SpringCurve(),
          builder: (_, t, __) =>
              Container(width: 42 * t, height: 2, color: AppColors.ink),
        ),
      );
}
