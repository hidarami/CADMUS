// ─────────────────────────────────────────────────────────────────────────────
// DESIGN TOKENS
// The few sizes everything is built from. New work should take its radii,
// spacing and type sizes from here instead of inventing numbers; existing
// screens predate the file and still carry their literals (migrating them
// is cosmetic churn, so it happens as screens are touched).
// ─────────────────────────────────────────────────────────────────────────────

class Tokens {
  Tokens._();

  // ── Corner radii ───────────────────────────────────────────────────────────
  static const double radiusSmall = 4;
  static const double radiusMedium = 12;
  static const double radiusCard = 16;
  static const double radiusLarge = 24;
  static const double radiusFull = 999;

  // ── Spacing (steps of 4) ───────────────────────────────────────────────────
  static const double space4 = 4;
  static const double space8 = 8;
  static const double space12 = 12;
  static const double space16 = 16;
  static const double space20 = 20;
  static const double space24 = 24;
  static const double space32 = 32;
  static const double space40 = 40;
  static const double space48 = 48;

  // Minimum comfortable touch target.
  static const double touchTarget = 44;

  // ── Type sizes ─────────────────────────────────────────────────────────────
  static const double typeCaption = 11;
  static const double typeBody = 13;
  static const double typeTitle = 17;
  static const double typeHeadline = 24;
  static const double typeDisplay = 34;

  static const double screenMargin = 24;
  static const double sectionSpacing = 32;
  static const double relatedSpacing = 8;
  static const double titleDescriptionSpacing = 6;
  static const double minimumControlSize = 48;
  static const double iconSize = 24;
  static const double dividerWidth = 1;

  static const double screenHeading = 36;
  static const double pieceTitle = 32;
  static const double feedTitle = 22;
  static const double literaryBody = 19;
  static const double literaryLineHeight = 1.65;
  static const double interfaceLabel = 14;
  static const double metadata = 12;
  static const double uppercaseLabel = 10;
  static const double uppercaseTracking = 2;

  static const double secondaryOpacity = 0.70;
  static const double metadataOpacity = 0.55;
  static const double borderOpacity = 0.12;
  static const double surfaceOpacity = 0.05;
}
