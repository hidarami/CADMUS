import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import '../config/labels.dart';
import '../providers/app_state.dart';
import '../providers/palette_state.dart';
import '../theme/app_colors.dart';
import '../theme/motion.dart';
import 'home_screen.dart';

// The mark writes itself from the upper terminal to the split nib.
// Only the small canvas repaints while the stroke travels.

/// The line under the wordmark.
const String kSplashTagline = Labels.tagline;

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  static const Duration _fullDuration = Duration(milliseconds: 2450);
  static const Duration _reducedDuration = Duration(milliseconds: 180);

  late final AnimationController _ctrl;
  bool _disposed = false;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: _fullDuration);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      _ctrl.duration = _reducedDuration;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _run());
  }

  Future<void> _run() async {
    if (_disposed || !mounted) return;

    final appState = context.read<AppState>();
    context.read<PaletteState>().init();
    final loadFuture = appState.init();

    final finished = Completer<void>();
    _ctrl.addStatusListener((status) {
      if (status == AnimationStatus.completed && !finished.isCompleted) {
        finished.complete();
      }
    });
    _ctrl.forward();

    await Future.wait([loadFuture, finished.future]);
    if (_disposed || !mounted) return;

    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        pageBuilder: (_, anim, __) => const HomeScreen(),
        transitionsBuilder: (_, anim, __, child) =>
            FadeTransition(opacity: anim, child: child),
        transitionDuration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 360),
      ),
    );
  }

  void _skip() {
    if (_ctrl.isCompleted) return;
    _ctrl.animateTo(
      1.0,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
    );
  }

  @override
  void dispose() {
    _disposed = true;
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = context.watch<AppState>().isDarkMode;
    final bg = dark ? AppColors.black : AppColors.white;
    final ink = dark ? AppColors.textDark : AppColors.textLight;
    final muted = dark ? AppColors.mutedDark : AppColors.mutedLight;
    final reduced = MediaQuery.disableAnimationsOf(context);

    return Scaffold(
      backgroundColor: bg,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _skip,
        child: AnimatedBuilder(
          animation: _ctrl,
          builder: (context, _) {
            final t = reduced ? 1.0 : _ctrl.value;
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Transform.translate(
                    offset: Offset(
                        0, 38 * (1 - _phase(t, .43, .84, const SpringCurve()))),
                    child: Transform.scale(
                      scale:
                          1.26 - .26 * _phase(t, .42, .85, const SpringCurve()),
                      child: RepaintBoundary(
                        child: SizedBox.square(
                          dimension: 146,
                          child: CustomPaint(
                              painter: CadmusMarkPainter(
                            progress:
                                _phase(t, .01, .61, Curves.easeInOutCubic),
                            color: ink,
                            paper: bg,
                          )),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  _Wordmark(t: t, color: ink),
                  const SizedBox(height: 14),
                  Opacity(
                    opacity: _phase(t, 0.76, .96, Curves.easeOut),
                    child: Text(
                      kSplashTagline,
                      style: GoogleFonts.crimsonPro(
                        fontSize: 16,
                        fontStyle: FontStyle.italic,
                        letterSpacing: 1.2,
                        color: muted,
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Maps the overall progress [t] to a 0..1 value for the window [from, to].
double _phase(double t, double from, double to, Curve curve) {
  final v = ((t - from) / (to - from)).clamp(0.0, 1.0);
  return curve.transform(v);
}

// ── Wordmark ─────────────────────────────────────────────────────────────────

class _Wordmark extends StatelessWidget {
  final double t;
  final Color color;

  const _Wordmark({required this.t, required this.color});

  static const String _word = 'Cadmus';

  @override
  Widget build(BuildContext context) {
    final letters = <Widget>[];
    for (int i = 0; i < _word.length; i++) {
      final start = 0.48 + i * 0.044;
      final v = _phase(t, start, start + 0.27, const SpringCurve());
      letters.add(
        Opacity(
          opacity: v,
          child: Transform.translate(
            offset: Offset(0, (1 - v) * 26),
            child: Text(
              _word[i],
              style: GoogleFonts.crimsonPro(
                fontSize: 44,
                fontWeight: FontWeight.w600,
                letterSpacing: 3,
                color: color,
              ),
            ),
          ),
        ),
      );
    }
    return Row(mainAxisSize: MainAxisSize.min, children: letters);
  }
}

/// The nib and outline share their coordinates with tool/cadmus_icon.py.
class CadmusMarkPainter extends CustomPainter {
  const CadmusMarkPainter(
      {required this.progress, required this.color, required this.paper});
  final double progress;
  final Color color;
  final Color paper;

  static final _letter = Path()
    ..moveTo(76, 34)
    ..cubicTo(72, 12, 19, 8, 18, 50)
    ..cubicTo(17, 81, 50, 91, 69, 73)
    ..lineTo(76, 71)
    ..lineTo(82, 49)
    ..lineTo(61, 57)
    ..lineTo(57, 68)
    ..cubicTo(42, 78, 33, 64, 34, 48)
    ..cubicTo(35, 23, 58, 16, 66, 33)
    ..cubicTo(67, 42, 77, 42, 76, 34)
    ..close();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 100, size.height / 100);
    final ink = Paint()..color = color;
    const start = -.39;
    final sweep = -math.pi * 1.93 * progress;
    canvas.save();
    if (progress < 1) {
      canvas.clipPath(Path()
        ..moveTo(50, 50)
        ..arcTo(const Rect.fromLTWH(0, 0, 100, 100), start, sweep, false)
        ..close());
    }
    canvas.drawPath(_letter, ink);
    final cut = Paint()
      ..color = paper
      ..strokeWidth = 1.9;
    canvas.drawLine(const Offset(69, 63), const Offset(83, 48), cut);
    canvas.drawCircle(const Offset(69, 63), 3.1, cut);
    canvas.restore();
    if (progress < 1) {
      final angle = start + sweep;
      final point =
          Offset(50 + 26 * math.cos(angle), 50 + 26 * math.sin(angle));
      canvas.drawCircle(
          point, 4.8 * (1 - _phase(progress, .84, 1, Curves.easeOut)), ink);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(CadmusMarkPainter old) =>
      old.progress != progress || old.color != color || old.paper != paper;
}
