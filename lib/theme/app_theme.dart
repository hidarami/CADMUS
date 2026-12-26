import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'app_colors.dart';
import 'app_typography.dart';
import 'tokens.dart';
import 'motion.dart';

// ─────────────────────────────────────────────────────────────────────────────
// APP THEME
// Provides ThemeData.light and ThemeData.dark.
// Page background colors are applied at the screen level, not here —
// ThemeData only sets the base scaffolding and component defaults.
// ─────────────────────────────────────────────────────────────────────────────

/// Android page pushes: a short rise + fade on a critically damped spring.
class _SpringPageTransitions extends PageTransitionsBuilder {
  const _SpringPageTransitions();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    const curve = SpringCurve(stiffness: 170, seconds: 0.45);
    final curved = CurvedAnimation(parent: animation, curve: curve);
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 0.035),
          end: Offset.zero,
        ).animate(curved),
        child: child,
      ),
    );
  }
}

class AppTheme {
  AppTheme._();

  static ThemeData get light => _build(dark: false);
  static ThemeData get dark => _build(dark: true);

  static ThemeData _build({required bool dark}) {
    final bg = dark ? AppColors.black : AppColors.white;
    final text = dark ? AppColors.textDark : AppColors.textLight;
    final muted = dark ? AppColors.mutedDark : AppColors.mutedLight;
    final divider = dark ? AppColors.dividerDark : AppColors.dividerLight;

    return ThemeData(
      useMaterial3: true,
      brightness: dark ? Brightness.dark : Brightness.light,
      scaffoldBackgroundColor: bg,
      colorScheme: ColorScheme(
        brightness: dark ? Brightness.dark : Brightness.light,
        primary: text,
        onPrimary: bg,
        secondary: text,
        onSecondary: bg,
        surface: bg,
        onSurface: text,
        error: text,
        onError: bg,
      ),
      textTheme: AppTypography.textTheme(dark),

      // ── App Bar ──────────────────────────────────────────────────────────
      // Cadmus has no standard AppBar — this is a fallback only.
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        systemOverlayStyle:
            dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
        iconTheme: IconThemeData(color: text),
        titleTextStyle: AppTypography.panelHeader(text),
      ),

      // ── Icon ─────────────────────────────────────────────────────────────
      iconTheme: IconThemeData(color: muted, size: Tokens.iconSize),

      // ── Divider ──────────────────────────────────────────────────────────
      dividerTheme: DividerThemeData(
        color: divider,
        thickness: Tokens.dividerWidth,
        space: 0,
      ),

      // ── Dialog ───────────────────────────────────────────────────────────
      dialogTheme: DialogThemeData(
        backgroundColor: bg,
        shape: Squircle.border(20),
        titleTextStyle: AppTypography.panelHeader(text),
        contentTextStyle: AppTypography.menuItem(text),
      ),

      // ── Bottom Sheet ─────────────────────────────────────────────────────
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: bg,
        shape: const RoundedSuperellipseBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        modalElevation: 0,
      ),

      // ── Input Decoration ─────────────────────────────────────────────────
      // Base input style: flat, with no box.
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: bg,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: divider, width: 1),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: divider, width: 1),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: text, width: 1),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
        hintStyle: AppTypography.menuItem(muted),
        labelStyle: AppTypography.menuItem(muted),
      ),

      // ── Snack Bar ─────────────────────────────────────────────────────────
      snackBarTheme: SnackBarThemeData(
        backgroundColor: dark ? AppColors.black : AppColors.textLight,
        contentTextStyle: AppTypography.menuItem(
          dark ? AppColors.textDark : AppColors.white,
        ),
        shape: Squircle.border(14),
        behavior: SnackBarBehavior.floating,
      ),

      // ── Switch / Checkbox / Radio ─────────────────────────────────────────
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return bg;
          return muted;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return text;
          return divider;
        }),
      ),

      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return AppColors.accent;
          return Colors.transparent;
        }),
        checkColor: WidgetStateProperty.all(bg),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(4),
        ),
        side: BorderSide(color: divider, width: 1),
      ),

      // ── Page Transitions ──────────────────────────────────────────────────
      // Pushes glide on a critically damped spring (no bounce, no overshoot).
      // The two liquid moments (menu, new piece) use LiquidRoute instead and
      // are unaffected.
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: _SpringPageTransitions(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        },
      ),
    );
  }
}
