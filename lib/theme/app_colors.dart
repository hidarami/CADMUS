import 'package:flutter/material.dart';

import 'tokens.dart';

// ─────────────────────────────────────────────────────────────────────────────
// APP COLORS
// Cadmus uses two colours: pure black and pure white. Light mode is mostly
// white with black type; dark mode is mostly black with white type. Which
// colour dominates is the only difference between the two.
//
// Every grey in the app is derived from the foreground ink through opacity:
// primary 100%, secondary 70%, metadata 55%, borders 12%, surfaces 5%.
// Uploaded artwork keeps its own colours.
//
// Single source of truth for every colour value in Cadmus.
// ─────────────────────────────────────────────────────────────────────────────

class AppColors {
  AppColors._();

  // ── The two colours ────────────────────────────────────────────────────────
  static const Color white = Color(0xFFFFFFFF);
  static const Color black = Color(0xFF000000);

  /// True while the app is in dark mode. Set by AppState whenever the
  /// writer switches, so [ink], [paper] and [accent] always match the screen.
  static bool dark = false;

  /// The dominant colour for text and controls right now.
  static Color get ink => dark ? white : black;

  /// The dominant colour for surfaces right now.
  static Color get paper => dark ? black : white;

  /// The one accent is the ink itself: things you can act on are simply
  /// drawn in full strength.
  static Color get accent => ink;

  // ── Opacity-derived foreground roles ───────────────────────────────────────
  /// Secondary text and quieter controls — 70% of the active ink.
  static Color get secondary =>
      ink.withValues(alpha: Tokens.secondaryOpacity);

  /// Metadata, captions and timestamps — 55% of the active ink.
  static Color get metadata => ink.withValues(alpha: Tokens.metadataOpacity);

  /// Hairlines, borders and dividers — 12% of the active ink.
  static Color get border => ink.withValues(alpha: Tokens.borderOpacity);

  /// Quiet fills and neutral highlight surface — 5% of the active ink.
  static Color get surface => ink.withValues(alpha: Tokens.surfaceOpacity);

  /// Monochrome text highlight. Slightly stronger than a surface so marked
  /// words remain distinguishable while staying black-and-white.
  static Color get highlight => ink.withValues(alpha: 0.12);

  // ── Glass (controls floating over artwork) ─────────────────────────────────
  static const Color glassWhite = Color(0x26FFFFFF); // White 15%
  static const Color glassBorder = Color(0x80FFFFFF); // White 50%

  // ── Text ───────────────────────────────────────────────────────────────────
  static const Color textLight = black;
  static const Color textDark = white;

  /// Black at 70% (8.6:1 on white) — mirrors [secondary] in light mode.
  static const Color mutedLight = Color(0xB3000000);

  /// White at 70% (8.6:1 on black) — mirrors [secondary] in dark mode.
  static const Color mutedDark = Color(0xB3FFFFFF);

  // ── Page background ────────────────────────────────────────────────────────
  static const Color normalLight = white;
  static const Color normalDark = black;

  // ── Markdown / Editor ──────────────────────────────────────────────────────
  static Color get blockquoteBorder => border;
  static Color get blockquoteBg => surface;

  /// Code / quiet surface — 5% of the active ink in each mode.
  static const Color codeBgLight = Color(0x0D000000);
  static const Color codeBgDark = Color(0x0DFFFFFF);
  static Color get linkColor => ink;

  // ── Divider / Border ───────────────────────────────────────────────────────
  static const Color dividerLight = Color(0x1F000000); // black 12%
  static const Color dividerDark = Color(0x1FFFFFFF); // white 12%

  // ── Destructive actions ────────────────────────────────────────────────────
  // No separate warning colour: destructive actions are named plainly
  // ("Delete") and confirmed, in the ink colour.
  static Color get danger => ink;

  // ── Helpers ────────────────────────────────────────────────────────────────

  /// Derives a readable high-contrast text color from a background.
  static Color readableText(Color bg) {
    return bg.computeLuminance() > 0.4 ? textLight : textDark;
  }

  /// Derives a muted/secondary text color from a background.
  static Color readableMuted(Color bg) {
    return bg.computeLuminance() > 0.4 ? mutedLight : mutedDark;
  }
}
