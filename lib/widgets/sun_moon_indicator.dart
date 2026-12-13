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
    with TickerProviderStateMixin {
  late final AnimationController _rotationCtrl;
  late final AnimationController _pulseCtrl;

  @override
  void initState() {
    super.initState();
    // Sun ray rotation: imperceptibly slow (120s per revolution).
    _rotationCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 120),
    )..repeat();

    // Glow / breathing pulse (3s cycle).
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 3),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _rotationCtrl.dispose();
    _pulseCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.watch<PaletteState>();
    final phase = palette.skyPhase;
    final color = widget.inverted ? AppColors.paper : palette.sunMoonColor();

    return AnimatedSwitcher(
      duration: const Duration(seconds: 2),
      transitionBuilder: (child, anim) =>
          FadeTransition(opacity: anim, child: child),
      child: SizedBox(
        key: ValueKey(phase),
        width: 32,
        height: 32,
        child: AnimatedBuilder(
          animation: Listenable.merge([_rotationCtrl, _pulseCtrl]),
          builder: (context, _) {
            final rotation = _rotationCtrl.value * math.pi * 2;
            final pulse = _pulseCtrl.value;
            return CustomPaint(
              painter: _painterFor(phase, color, rotation, pulse),
            );
          },
        ),
      ),
    );
  }

  CustomPainter _painterFor(
      SkyPhase phase, Color color, double rotation, double pulse) {
    switch (phase) {
      case SkyPhase.dawn:
      case SkyPhase.dusk:
        return _GoldenHourPainter(color: color, pulse: pulse);
      case SkyPhase.day:
        return _SunPainter(color: color, rotation: rotation, pulse: pulse);
      case SkyPhase.night:
        return _MoonPainter(color: color, pulse: pulse);
    }
  }
}

// ── Sun Painter ───────────────────────────────────────────────────────────────

class _SunPainter extends CustomPainter {
  final Color color;
  final double rotation;
  final double pulse;

  const _SunPainter({
    required this.color,
    required this.rotation,
    required this.pulse,
  });

  @override
  void paint(Canvas canvas, Size size) {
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
    final lengths = [5.5, 4.5, 5.8, 4.2, 5.5, 4.7, 5.3, 4.4];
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

  @override
  bool shouldRepaint(_SunPainter old) =>
      old.rotation != rotation || old.pulse != pulse || old.color != color;
}

// ── Moon Painter ──────────────────────────────────────────────────────────────

class _MoonPainter extends CustomPainter {
  final Color color;
  final double pulse;

  const _MoonPainter({required this.color, required this.pulse});

  @override
  void paint(Canvas canvas, Size size) {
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

  @override
  bool shouldRepaint(_MoonPainter old) =>
      old.pulse != pulse || old.color != color;
}

// ── Rain Painter ──────────────────────────────────────────────────────────────

class _GoldenHourPainter extends CustomPainter {
  final Color color;
  final double pulse;

  const _GoldenHourPainter({required this.color, required this.pulse});

  @override
  void paint(Canvas canvas, Size size) {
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

  @override
  bool shouldRepaint(_GoldenHourPainter old) =>
      old.pulse != pulse || old.color != color;
}
