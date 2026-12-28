import 'dart:async';
import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

// ─────────────────────────────────────────────────────────────────────────────
// PALETTE STATE
// One warm paper palette (light) and one warm charcoal palette (dark), a
// single accent colour, and the phase of the day for the small sun/moon glyph.
//
// Everything here comes from the device clock. There is no location, no
// weather lookup and no network access.
// ─────────────────────────────────────────────────────────────────────────────

/// Phase of the day shown by the sun/moon glyph.
enum SkyPhase { dawn, day, dusk, night }

class PaletteState extends ChangeNotifier {
  Timer? _timer;
  SkyPhase _phase = _phaseFor(DateTime.now());

  SkyPhase get skyPhase => _phase;

  /// Starts a once-a-minute check so the glyph changes at dawn, day, dusk and
  /// night without the app being restarted.
  void init() {
    _timer?.cancel();
    _phase = _phaseFor(DateTime.now());
    _timer = Timer.periodic(const Duration(minutes: 1), (_) {
      final next = _phaseFor(DateTime.now());
      if (next != _phase) {
        _phase = next;
        notifyListeners();
      }
    });
  }

  static SkyPhase _phaseFor(DateTime now) {
    final h = now.hour;
    if (h >= 5 && h < 7) return SkyPhase.dawn;
    if (h >= 7 && h < 17) return SkyPhase.day;
    if (h >= 17 && h < 19) return SkyPhase.dusk;
    return SkyPhase.night;
  }

  /// Page background for the current light/dark setting.
  Color backgroundFor(bool dark) =>
      dark ? AppColors.normalDark : AppColors.normalLight;

  /// The one accent colour used for interactive elements.
  Color get accentColor => AppColors.accent;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
