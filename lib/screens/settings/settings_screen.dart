import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../services/lock_service.dart';
import '../lock/pin_setup_screen.dart';
import '../../providers/app_state.dart';
import '../../providers/palette_state.dart';
import '../../theme/app_colors.dart';
import 'about_section.dart';
import 'blocked_people_screen.dart';
import 'settings_section.dart';

import '../../widgets/backup_sheet.dart';
import 'fonts_screen.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final atmosphereState = context.watch<PaletteState>();
    final isDark = appState.isDarkMode;
    final bg = atmosphereState.backgroundFor(isDark);
    final textColor = AppColors.readableText(bg);
    final mutedColor = AppColors.readableMuted(bg);

    return GestureDetector(
      onHorizontalDragEnd: (details) {
        if (details.primaryVelocity != null && details.primaryVelocity! > 300) {
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        backgroundColor: bg,
        body: SafeArea(
          child: CustomScrollView(
            slivers: [
              const SliverToBoxAdapter(
                  child: Align(
                      alignment: Alignment.centerLeft,
                      child: Padding(
                          padding: EdgeInsets.only(left: 12),
                          child: BackButton()))),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(28, 4, 28, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Settings',
                        style: GoogleFonts.crimsonPro(
                          fontSize: 38,
                          fontWeight: FontWeight.w700,
                          color: textColor,
                          letterSpacing: -0.5,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Reading, privacy and your writing.',
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          color: mutedColor,
                          letterSpacing: 0.2,
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              const SliverToBoxAdapter(child: SizedBox(height: 20)),
              SliverToBoxAdapter(
                  child: SettingsSection(
                label: 'APPEARANCE',
                isDark: isDark,
                bg: bg,
                children: [
                  SettingsToggleTile(
                      icon: Icons.dark_mode_outlined,
                      label: 'Dark mode',
                      description: 'White text on a black page.',
                      value: isDark,
                      isDark: isDark,
                      bg: bg,
                      onChanged: (v) => appState.setDarkMode(v)),
                  SettingsNavTile(
                      icon: Icons.text_fields_rounded,
                      label: 'Reading font',
                      description: 'Choose a typeface for your pieces.',
                      isDark: isDark,
                      bg: bg,
                      onTap: () => Navigator.of(context).push(MaterialPageRoute(
                          builder: (_) => const FontsScreen()))),
                ],
              )),
              const SliverToBoxAdapter(child: SizedBox(height: 20)),
              SliverToBoxAdapter(
                  child: SettingsSection(
                label: 'YOUR WRITING',
                isDark: isDark,
                bg: bg,
                children: [
                  SettingsNavTile(
                      icon: Icons.file_download_outlined,
                      label: 'Backup & Export',
                      description:
                          'Save a full backup or export just the writing.',
                      isDark: isDark,
                      bg: bg,
                      onTap: () => showBackupSheet(context)),
                ],
              )),
              const SliverToBoxAdapter(child: SizedBox(height: 20)),

              // ── PRIVACY ──────────────────────────────────────────────
              SliverToBoxAdapter(
                child: SettingsSection(
                  label: 'PRIVACY',
                  isDark: isDark,
                  bg: bg,
                  children: [
                    SettingsNavTile(
                      icon: Icons.lock_outline_rounded,
                      label:
                          appState.isLockEnabled ? 'App Lock · On' : 'App Lock',
                      description: appState.isLockEnabled
                          ? 'PIN lock is active. Tap to change or remove.'
                          : 'Set a PIN to protect your writing.',
                      isDark: isDark,
                      bg: bg,
                      onTap: () => appState.isLockEnabled
                          ? _showLockOptions(context, appState)
                          : _setupLock(context),
                    ),
                  ],
                ),
              ),

              const SliverToBoxAdapter(child: SizedBox(height: 20)),

              // ── COMMUNITY ────────────────────────────────────────────
              SliverToBoxAdapter(
                child: SettingsSection(
                  label: 'COMMUNITY',
                  isDark: isDark,
                  bg: bg,
                  children: [
                    SettingsToggleTile(
                      icon: Icons.menu_book_outlined,
                      label: 'Read tab',
                      description: appState.isSanctuaryEnabled
                          ? 'Reading and publishing are on. Your published pieces appear in the feed.'
                          : 'Off by default. Turn on to read what others write and to publish. Nothing is shared until you choose to.',
                      value: appState.isSanctuaryEnabled,
                      isDark: isDark,
                      bg: bg,
                      onChanged: (v) => v
                          ? appState.setSanctuaryEnabled(true)
                          : _confirmDisableSanctuary(context, appState),
                    ),
                    SettingsNavTile(
                      icon: Icons.block_rounded,
                      label: 'Blocked people',
                      description:
                          'People whose pieces, comments and replies never appear.',
                      isDark: isDark,
                      bg: bg,
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                            builder: (_) => const BlockedPeopleScreen()),
                      ),
                    ),
                  ],
                ),
              ),

              const SliverToBoxAdapter(child: SizedBox(height: 20)),

              // ── ABOUT ─────────────────────────────────────────────────
              SliverToBoxAdapter(
                child: AboutSection(isDark: isDark, bg: bg),
              ),

              const SliverToBoxAdapter(child: SizedBox(height: 48)),
            ],
          ),
        ),
      ),
    );
  }

  void _confirmDisableSanctuary(BuildContext context, AppState appState) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Turn off the Read tab?'),
        content: const Text(
          'This hides reading and publishing. The Read tab and the Replies '
          'tab in your Shelf disappear, and your published pieces and '
          'replies are hidden from the public feed.\n\nNothing is deleted. '
          'Turn it back on any time and everything reappears as it was.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              appState.setSanctuaryEnabled(false);
            },
            child: Text('Turn Off', style: TextStyle(color: AppColors.danger)),
          ),
        ],
      ),
    );
  }

  void _setupLock(BuildContext context) async {
    await Future.delayed(const Duration(milliseconds: 150));
    if (!context.mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const PinSetupScreen()),
    );
  }

  void _showLockOptions(BuildContext context, AppState appState) async {
    final isDark = appState.isDarkMode;
    final bg = isDark ? AppColors.black : AppColors.white;
    final textColor = AppColors.readableText(bg);
    final mutedColor = AppColors.readableMuted(bg);

    // Pre-fetch bio state before showing the sheet
    final bioAvailable = await LockService.instance.isBiometricAvailable();
    bool bioEnabled = await LockService.instance.isBiometricEnabled();
    if (!context.mounted) return;

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: bg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 8),

              // Change PIN
              ListTile(
                leading: Icon(Icons.edit_outlined, color: mutedColor),
                title: Text('Change PIN',
                    style: GoogleFonts.inter(fontSize: 15, color: textColor)),
                onTap: () async {
                  Navigator.pop(ctx);
                  await Future.delayed(const Duration(milliseconds: 150));
                  if (context.mounted) {
                    await Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) =>
                            const PinSetupScreen(mode: PinSetupMode.change),
                      ),
                    );
                  }
                },
              ),

              // Biometric toggle — only shown when hardware is present
              if (bioAvailable)
                ListTile(
                  leading: Icon(
                    Icons.fingerprint_rounded,
                    color: bioEnabled ? AppColors.accent : mutedColor,
                  ),
                  title: Text(
                    'Biometric Unlock',
                    style: GoogleFonts.inter(fontSize: 15, color: textColor),
                  ),
                  subtitle: Text(
                    bioEnabled
                        ? 'Fingerprint / Face ID active'
                        : 'Enable fingerprint or Face ID',
                    style: GoogleFonts.inter(fontSize: 12, color: mutedColor),
                  ),
                  trailing: Switch.adaptive(
                    value: bioEnabled,
                    onChanged: (v) async {
                      await LockService.instance.setBiometricEnabled(v);
                      setSheetState(() => bioEnabled = v);
                    },
                    activeThumbColor: AppColors.accent,
                    activeTrackColor: AppColors.accent,
                  ),
                ),

              // Remove lock
              ListTile(
                leading: Icon(
                  Icons.lock_open_outlined,
                  color: AppColors.danger,
                ),
                title: Text(
                  'Remove App Lock',
                  style:
                      GoogleFonts.inter(fontSize: 15, color: AppColors.danger),
                ),
                onTap: () async {
                  Navigator.pop(ctx);
                  await _confirmRemoveLock(context, appState);
                },
              ),

              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _confirmRemoveLock(
      BuildContext context, AppState appState) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove App Lock?'),
        content: const Text(
            'Your PIN will be deleted and Cadmus will open without protection.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('Remove', style: TextStyle(color: AppColors.danger)),
          ),
        ],
      ),
    );
    if (ok == true) {
      await LockService.instance.removePin();
      appState.setLockEnabled(false);
    }
  }
}
