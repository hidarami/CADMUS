import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import '../../providers/app_state.dart';
import '../../providers/palette_state.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_typography.dart';
import 'fonts_screen.dart';
import 'settings_section.dart';

// ─────────────────────────────────────────────────────────────────────────────
// APPEARANCE SCREEN
// Display settings: light or dark, and the reading font. Nothing else.
// ─────────────────────────────────────────────────────────────────────────────

class AppearanceScreen extends StatelessWidget {
  const AppearanceScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final atmo = context.watch<PaletteState>();
    final isDark = appState.isDarkMode;
    final bg = atmo.backgroundFor(isDark);
    final textColor = AppColors.readableText(bg);
    final mutedColor = AppColors.readableMuted(bg);

    return GestureDetector(
      onHorizontalDragEnd: (d) {
        if ((d.primaryVelocity ?? 0) > 300) Navigator.of(context).pop();
      },
      child: Scaffold(
        backgroundColor: bg,
        body: SafeArea(
          child: CustomScrollView(
            physics: const BouncingScrollPhysics(),
            slivers: [
              // Header
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 16, 28, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      GestureDetector(
                        onTap: () => Navigator.of(context).pop(),
                        child: SizedBox(
                          width: 44,
                          height: 44,
                          child: Icon(Icons.chevron_left_rounded,
                              size: 28, color: mutedColor),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Padding(
                        padding: const EdgeInsets.only(left: 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Appearance',
                              style: GoogleFonts.crimsonPro(
                                fontSize: 38,
                                fontWeight: FontWeight.w700,
                                color: textColor,
                                letterSpacing: -0.5,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Light or dark, and your reading font.',
                              style: GoogleFonts.inter(
                                  fontSize: 13, color: mutedColor),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              const SliverToBoxAdapter(child: SizedBox(height: 28)),

              // ── DISPLAY ──────────────────────────────────────────────────
              SliverToBoxAdapter(
                child: SettingsSection(
                  label: 'DISPLAY',
                  isDark: isDark,
                  bg: bg,
                  children: [
                    SettingsToggleTile(
                      icon: Icons.dark_mode_outlined,
                      label: 'Dark Mode',
                      description: 'Switch between warm light and warm dark.',
                      value: isDark,
                      isDark: isDark,
                      bg: bg,
                      onChanged: (v) => appState.setDarkMode(v),
                    ),
                  ],
                ),
              ),

              const SliverToBoxAdapter(child: SizedBox(height: 20)),

              // ── READING FONT ─────────────────────────────────────────────
              SliverToBoxAdapter(
                child: SettingsSection(
                  label: 'READING FONT',
                  isDark: isDark,
                  bg: bg,
                  children: [
                    SettingsNavTile(
                      icon: Icons.font_download_outlined,
                      label: AppTypography
                              .fontDisplayNames[appState.preferredFont] ??
                          'Crimson Pro',
                      description:
                          'Choose how your writing feels to read.',
                      isDark: isDark,
                      bg: bg,
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => const FontsScreen()),
                      ),
                    ),
                  ],
                ),
              ),

              const SliverToBoxAdapter(child: SizedBox(height: 48)),
            ],
          ),
        ),
      ),
    );
  }
}
