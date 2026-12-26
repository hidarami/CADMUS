import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'app_colors.dart';
import 'tokens.dart';

// ─────────────────────────────────────────────────────────────────────────────
// APP TYPOGRAPHY
// All TextStyles used in Cadmus, using Google Fonts at runtime.
// Every style is a static getter so it stays fresh with theme changes.
// ─────────────────────────────────────────────────────────────────────────────

class AppTypography {
  AppTypography._();

  // ── Instrument Serif (Serif — titles and headings) ─────────────────────────

  /// Story / panel title — 36pt bold serif
  // Crimson Pro for all titles — warmer, more personal, editorial
  static TextStyle storyTitle(Color color) => GoogleFonts.crimsonPro(
    fontSize: Tokens.screenHeading,
    fontWeight: FontWeight.w700,
    color: color,
    height: 1.15,
  );

  /// Entry title in read-only view.
  static TextStyle entryTitle(Color color) => GoogleFonts.crimsonPro(
    fontSize: Tokens.pieceTitle,
    fontWeight: FontWeight.w700,
    color: color,
    height: 1.15,
  );

  /// Entry title in editor — 32pt bold
  static TextStyle editorTitle(Color color) => GoogleFonts.crimsonPro(
    fontSize: Tokens.pieceTitle,
    fontWeight: FontWeight.w700,
    color: color,
    height: 1.2,
  );

  /// Entry title in card preview — 22pt editorial serif
  static TextStyle entryCardTitle(Color color) => GoogleFonts.crimsonPro(
    fontSize: Tokens.feedTitle,
    fontWeight: FontWeight.w700,
    color: color,
    height: 1.3,
  );

  // ── Crimson Pro (Serif — literary body text) ───────────────────────────────

  /// Default literary body text — 19pt, 1.65 line height, left aligned.
  static TextStyle entryBody(Color color) => GoogleFonts.crimsonPro(
    fontSize: Tokens.literaryBody,
    fontWeight: FontWeight.w400,
    color: color,
    height: Tokens.literaryLineHeight,
  );

  /// Story description — 16pt italic, muted
  static TextStyle storyDescription(Color color) => GoogleFonts.crimsonPro(
        fontSize: 16,
        fontStyle: FontStyle.italic,
        color: color,
        height: 1.5,
      );

  // ── Markdown heading styles (used in MarkdownStyleSheet) ──────────────────

  static TextStyle mdH1(Color color) => GoogleFonts.crimsonPro(
        fontSize: 32,
        fontWeight: FontWeight.w700,
        color: color,
        height: 1.2,
      );

  static TextStyle mdH2(Color color) => GoogleFonts.crimsonPro(
        fontSize: 26,
        fontWeight: FontWeight.w600,
        color: color,
        height: 1.25,
      );

  static TextStyle mdH3(Color color) => GoogleFonts.crimsonPro(
        fontSize: 22,
        fontWeight: FontWeight.w600,
        color: color,
        height: 1.3,
      );

  // ── Inter (Sans-serif — UI labels and system text) ────────────────────────

  static TextStyle panelHeader(Color color) => storyTitle(color);

  /// Panel subtitle / tagline — 14pt regular sans, italic
  static TextStyle panelSubtitle(Color color) => GoogleFonts.inter(
        fontSize: 14,
        fontWeight: FontWeight.w400,
        fontStyle: FontStyle.italic,
        color: color,
      );

  /// Entry date in read-only — 12pt medium sans metadata
  static TextStyle entryDate(Color color) => GoogleFonts.inter(
        fontSize: Tokens.metadata,
        fontWeight: FontWeight.w500,
        color: color,
      );

  /// Uppercase label above titles/cards — 10pt semibold, 2sp tracking
  static TextStyle entryLabel(Color color) => GoogleFonts.inter(
        fontSize: Tokens.uppercaseLabel,
        fontWeight: FontWeight.w600,
        color: color,
        letterSpacing: Tokens.uppercaseTracking,
      );

  /// Entry preview text in cards — 14pt regular sans
  static TextStyle entryPreview(Color color) => GoogleFonts.inter(
        fontSize: 14,
        fontWeight: FontWeight.w400,
        color: color,
        height: 1.5,
      );

  /// Small metadata — time spent, word count, last updated — 12pt metadata
  static TextStyle metaSmall(Color color) => GoogleFonts.inter(
        fontSize: Tokens.metadata,
        fontWeight: FontWeight.w400,
        color: color.withValues(alpha: Tokens.metadataOpacity),
      );

  /// Button label — 14pt medium sans
  static TextStyle buttonLabel(Color color) => GoogleFonts.inter(
        fontSize: 14,
        fontWeight: FontWeight.w500,
        color: color,
      );

  /// Task item text — 14pt regular sans
  static TextStyle taskText(Color color) => GoogleFonts.inter(
        fontSize: Tokens.interfaceLabel,
        fontWeight: FontWeight.w400,
        color: color,
        height: 1.4,
      );

  /// Settings / menu item — 14pt regular sans interface label
  static TextStyle menuItem(Color color) => GoogleFonts.inter(
        fontSize: Tokens.interfaceLabel,
        fontWeight: FontWeight.w400,
        color: color,
      );

  /// Uppercase section label — 10pt semibold, 2sp tracking
  static TextStyle sectionLabel(Color color) => GoogleFonts.inter(
        fontSize: Tokens.uppercaseLabel,
        fontWeight: FontWeight.w600,
        color: color,
        letterSpacing: Tokens.uppercaseTracking,
      );

  /// "N entries" count under story title — 12pt metadata
  static TextStyle entryCount(Color color) => GoogleFonts.inter(
        fontSize: Tokens.metadata,
        fontWeight: FontWeight.w500,
        color: color,
        letterSpacing: 1.0,
      );

  // ── JetBrains Mono (Monospace — code blocks) ──────────────────────────────

  static TextStyle codeBlock(Color color, Color bg) =>
      GoogleFonts.jetBrainsMono(
        fontSize: 13,
        fontWeight: FontWeight.w400,
        color: color,
        backgroundColor: bg,
        height: 1.6,
      );

  static TextStyle inlineCode(Color color) => GoogleFonts.jetBrainsMono(
        fontSize: 13,
        fontWeight: FontWeight.w400,
        color: color,
      );

// ── Switchable body font ───────────────────────────────────────────────────
  // Used for entry body text when user selects a different reading font.
  static TextStyle bodyTextFor(String fontName, Color color,
      {double size = Tokens.literaryBody,
      double height = Tokens.literaryLineHeight}) {
    switch (fontName) {
      case 'sourceSerif4':
        return GoogleFonts.sourceSerif4(
            fontSize: size, color: color, height: height);
      case 'lora':
        return GoogleFonts.lora(fontSize: size, color: color, height: height);
      case 'merriweather':
        return GoogleFonts.merriweather(
            fontSize: size, color: color, height: height);
      case 'playfairDisplay':
        return GoogleFonts.playfairDisplay(
            fontSize: size, color: color, height: height);
      case 'ebGaramond':
        return GoogleFonts.ebGaramond(
            fontSize: size, color: color, height: height);
      case 'cormorantGaramond':
        return GoogleFonts.cormorantGaramond(
            fontSize: size, color: color, height: height);
      case 'libreBaskerville':
        return GoogleFonts.libreBaskerville(
            fontSize: size, color: color, height: height);
      case 'alegreya':
        return GoogleFonts.alegreya(
            fontSize: size, color: color, height: height);
      case 'spectral':
        return GoogleFonts.spectral(
            fontSize: size, color: color, height: height);
      case 'cardo':
        return GoogleFonts.cardo(fontSize: size, color: color, height: height);
      case 'literata':
        return GoogleFonts.literata(
            fontSize: size, color: color, height: height);
      case 'nunito':
        return GoogleFonts.nunito(fontSize: size, color: color, height: height);
      case 'jost':
        return GoogleFonts.jost(fontSize: size, color: color, height: height);
      case 'dmSans':
        return GoogleFonts.dmSans(fontSize: size, color: color, height: height);
      case 'ibmPlexSerif':
        return GoogleFonts.ibmPlexSerif(
            fontSize: size, color: color, height: height);
      case 'ptSerif':
        return GoogleFonts.ptSerif(fontSize: size, color: color, height: height);
      case 'domine':
        return GoogleFonts.domine(fontSize: size, color: color, height: height);
      case 'bitter':
        return GoogleFonts.bitter(fontSize: size, color: color, height: height);
      case 'workSans':
        return GoogleFonts.workSans(
            fontSize: size, color: color, height: height);
      case 'manrope':
        return GoogleFonts.manrope(fontSize: size, color: color, height: height);
      case 'outfit':
        return GoogleFonts.outfit(fontSize: size, color: color, height: height);
      case 'karla':
        return GoogleFonts.karla(fontSize: size, color: color, height: height);
      case 'caveat':
        return GoogleFonts.caveat(
            fontSize: size + 4, color: color, height: height);
      case 'patrickHand':
        return GoogleFonts.patrickHand(
            fontSize: size, color: color, height: height);
      case 'shadowsIntoLight':
        return GoogleFonts.shadowsIntoLight(
            fontSize: size + 2, color: color, height: height);
      case 'architectsDaughter':
        return GoogleFonts.architectsDaughter(
            fontSize: size, color: color, height: height);
      case 'dancingScript':
        return GoogleFonts.dancingScript(
            fontSize: size + 3, color: color, height: height);
      case 'specialElite':
        return GoogleFonts.specialElite(
            fontSize: size - 1, color: color, height: height);
      case 'courierPrime':
        return GoogleFonts.courierPrime(
            fontSize: size - 1, color: color, height: height);
      case 'bebasNeue':
        return GoogleFonts.bebasNeue(
            fontSize: size + 2, color: color, height: height);
      case 'abrilFatface':
        return GoogleFonts.abrilFatface(
            fontSize: size - 2, color: color, height: height);
      case 'permanentMarker':
        return GoogleFonts.permanentMarker(
            fontSize: size - 1, color: color, height: height);
      case 'crimsonPro':
      default:
        return GoogleFonts.crimsonPro(
            fontSize: size, color: color, height: height);
    }
  }

  /// The shortlist offered in pickers (Settings → Fonts and the reader's
  /// Aa sheet). Older font keys still resolve in [bodyTextFor] for pieces
  /// and preferences saved before the limit — they are simply no longer
  /// offered as choices.
  static const List<String> curatedReadingFonts = [
    'crimsonPro',
    'ebGaramond',
    'lora',
    'spectral',
  ];

  static const Map<String, String> fontDisplayNames = {
    'crimsonPro': 'Crimson Pro',
    'ebGaramond': 'EB Garamond',
    'cormorantGaramond': 'Cormorant',
    'playfairDisplay': 'Playfair Display',
    'alegreya': 'Alegreya',
    'spectral': 'Spectral',
    'cardo': 'Cardo',
    'sourceSerif4': 'Source Serif 4',
    'lora': 'Lora',
    'merriweather': 'Merriweather',
    'libreBaskerville': 'Libre Baskerville',
    'literata': 'Literata',
    'ibmPlexSerif': 'IBM Plex Serif',
    'ptSerif': 'PT Serif',
    'domine': 'Domine',
    'bitter': 'Bitter',
    'nunito': 'Nunito',
    'jost': 'Jost',
    'dmSans': 'DM Sans',
    'workSans': 'Work Sans',
    'manrope': 'Manrope',
    'outfit': 'Outfit',
    'karla': 'Karla',
    'caveat': 'Caveat (handwriting)',
    'patrickHand': 'Patrick Hand (handwriting)',
    'shadowsIntoLight': 'Shadows Into Light (script)',
    'architectsDaughter': "Architect's Daughter (handwriting)",
    'dancingScript': 'Dancing Script (elegant script)',
    'specialElite': 'Special Elite (typewriter)',
    'courierPrime': 'Courier Prime (monospace)',
    'bebasNeue': 'Bebas Neue (bold display)',
    'abrilFatface': 'Abril Fatface (display serif)',
    'permanentMarker': 'Permanent Marker (marker)',
  };

  // ── Base theme text theme (used in ThemeData) ─────────────────────────────

  static TextTheme textTheme(bool dark) {
    final base = dark ? AppColors.textDark : AppColors.textLight;
    return TextTheme(
      displayLarge: storyTitle(base),
      displayMedium: panelHeader(base),
      bodyLarge: entryBody(base),
      bodyMedium: entryPreview(base),
      labelSmall: entryLabel(base),
      labelMedium: buttonLabel(base),
    );
  }
}
