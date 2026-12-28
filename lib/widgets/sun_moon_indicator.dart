import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/palette_state.dart';
import '../theme/app_colors.dart';

// ─────────────────────────────────────────────────────────────────────────────
// SUN / MOON GLYPH
// A small hand-drawn glyph for the time of day: sun, low sun at dawn and dusk,
// crescent moon at night. It is driven by the device clock only.
// Drawn entirely in code - no emoji, no icon library.
// ─────────────────────────────────────────────────────────────────────────────

class SunMoonIndicator extends StatefulWidget {
  /// Drawn in the paper colour, for when the glyph sits over an ink hero.
  final bool inverted;

  const SunMoonIndicator({super.key, this.inverted = false});

  @override
  State<SunMoonIndicator> createState() => _SunMoonIndicatorState();
}

class _SunMoonIndicatorState extends State<SunMoonIndicator>
    with SingleTickerProviderStateMixin {
  late final _cycle = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 120),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _cycle.stop();
    } else if (!_cycle.isAnimating) {
      _cycle.repeat();
    }
  }

  @override
  void dispose() {
    _cycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final phase = context.watch<PaletteState>().skyPhase;
    final color = widget.inverted ? AppColors.paper : AppColors.ink;
    return RepaintBoundary(
      child: AnimatedSwitcher(
        duration: const Duration(seconds: 2),
        child: CustomPaint(
          key: ValueKey(phase),
          size: const Size.square(32),
          painter: _SkyPainter(phase, color, _cycle),
        ),
      ),
    );
  }
}

class _SkyPainter extends CustomPainter {
  _SkyPainter(this.phase, this.color, this.cycle) : super(repaint: cycle);

  final SkyPhase phase;
  final Color color;
  final Animation<double> cycle;

  @override
  bool shouldRepaint(_SkyPainter old) =>
      old.phase != phase || old.color != color || old.cycle != cycle;

  @override
  void paint(Canvas canvas, Size size) {
    // One revolution in two minutes, with a three-second rise and fall.
    final progress = cycle.value;
    final pulse = 1 - (progress * 40 % 2 - 1).abs();
    switch (phase) {
      case SkyPhase.day:
        _sun(canvas, size, progress * math.pi * 2, pulse);
      case SkyPhase.night:
        _moon(canvas, size, pulse);
      case SkyPhase.dawn:
      case SkyPhase.dusk:
        _horizon(canvas, size, pulse);
    }
  }

  void _sun(Canvas canvas, Size size, double rotation, double pulse) {
    final center = Offset(size.width / 2, size.height / 2);

    // Glow pulse
    canvas.drawCircle(
      center,
      13,
      Paint()
        ..color = color.withValues(alpha: 0.20 + pulse * 0.18)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12),
    );

    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3
      ..strokeCap = StrokeCap.round;

    // Central circle
    canvas.drawCircle(center, 5.5, paint);

    // 8 rotating rays with slightly irregular lengths
    const lengths = [5.5, 4.5, 5.8, 4.2, 5.5, 4.7, 5.3, 4.4];
    for (int i = 0; i < 8; i++) {
      final angle = rotation + i * math.pi / 4;
      const innerR = 7.8;
      final outerR = innerR + lengths[i];
      canvas.drawLine(
        Offset(center.dx + innerR * math.cos(angle),
            center.dy + innerR * math.sin(angle)),
        Offset(center.dx + outerR * math.cos(angle),
            center.dy + outerR * math.sin(angle)),
        paint,
      );
    }
  }

  void _moon(Canvas canvas, Size size, double pulse) {
    final center = Offset(size.width / 2, size.height / 2);

    // Glow pulse
    canvas.drawCircle(
      center,
      14,
      Paint()
        ..color = color.withValues(alpha: 0.18 + pulse * 0.16)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 13),
    );

    // Crescent: main circle minus offset mask
    final path = Path()..addOval(Rect.fromCircle(center: center, radius: 8.5));
    final maskCenter = Offset(center.dx + 5.5, center.dy - 1.5);
    final maskPath = Path()
      ..addOval(Rect.fromCircle(center: maskCenter, radius: 7.5));
    final crescent = Path.combine(PathOperation.difference, path, maskPath);

    canvas.drawPath(
        crescent,
        Paint()
          ..color = color
          ..style = PaintingStyle.fill);

    // Star near moon
    final starPos = Offset(center.dx + 9, center.dy - 8);
    final starPaint = Paint()
      ..color = color.withValues(alpha: 0.65 + pulse * 0.35)
      ..strokeWidth = 1.0
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    const sR = 2.0;
    for (int i = 0; i < 4; i++) {
      final a = i * math.pi / 2;
      canvas.drawLine(
        Offset(starPos.dx + sR * 0.4 * math.cos(a),
            starPos.dy + sR * 0.4 * math.sin(a)),
        Offset(starPos.dx + sR * math.cos(a), starPos.dy + sR * math.sin(a)),
        starPaint,
      );
    }
  }

  void _horizon(Canvas canvas, Size size, double pulse) {
    final cx = size.width / 2;
    final cy = size.height / 2 + 3;

    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3
      ..strokeCap = StrokeCap.round;

    // Horizon line
    canvas.drawLine(Offset(cx - 12, cy + 1), Offset(cx + 12, cy + 1), paint);

    // Half sun above horizon
    final sunRect =
        Rect.fromCenter(center: Offset(cx, cy), width: 14, height: 14);
    canvas.drawArc(sunRect, math.pi, math.pi, false, paint);

    // Radiating lines above horizon (sunrise/sunset rays)
    final glowPaint = Paint()
      ..color = color.withValues(alpha: 0.15 + pulse * 0.12)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7);
    canvas.drawCircle(Offset(cx, cy), 9, glowPaint);

    for (int i = 0; i < 5; i++) {
      final angle = math.pi * 1.1 + i * (math.pi * 0.8 / 4);
      const innerR = 10.0;
      const outerR = 14.5;
      canvas.drawLine(
        Offset(cx + innerR * math.cos(angle), cy + innerR * math.sin(angle)),
        Offset(cx + outerR * math.cos(angle), cy + outerR * math.sin(angle)),
        paint,
      );
    }
  }
}
