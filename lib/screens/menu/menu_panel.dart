// ignore_for_file: non_constant_identifier_names, constant_identifier_names
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../config/labels.dart';
import '../../data/backup_service.dart';
import '../../providers/app_state.dart';
import '../../providers/community_state.dart';
import '../../services/cloudflare_service.dart';
import '../../theme/app_colors.dart';
import '../../theme/motion.dart';
import '../community/community_panel.dart';
import '../settings/appearance_screen.dart';
import '../settings/settings_screen.dart';

// ─────────────────────────────────────────────────────────────────────────────
// MENU
// A full-screen page in the opposite colour to the app (black in light mode,
// white in dark mode). It grows out of the menu button as a blob of ink with
// a surface-tension wobble, and collapses back into it when closed.
// The items are large type; there is nothing else on the page.
// ─────────────────────────────────────────────────────────────────────────────

class MenuPanel extends StatelessWidget {
  final BuildContext outerContext;

  const MenuPanel({super.key, required this.outerContext});

  /// Opens the menu, growing from [origin] (the menu button's centre).
  static Future<void> show(BuildContext context, {required Offset origin}) {
    return Navigator.of(context).push(
      LiquidRoute<void>(
        origin: origin,
        builder: (_) => MenuPanel(outerContext: context),
      ),
    );
  }

  void _navigate(Widget screen) {
    Navigator.of(outerContext).push(MaterialPageRoute(builder: (_) => screen));
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    // The menu is the inverse of the app: ink-coloured page, paper-coloured type.
    final bg = AppColors.ink;
    final fg = AppColors.paper;
    final muted = fg.withValues(alpha: 0.6);
    final signedIn = CloudflareService.instance.isAuthenticated;
    final top = MediaQuery.of(context).padding.top;
    final bottom = MediaQuery.of(context).padding.bottom;

    final items = <_MenuEntry>[
      _MenuEntry('Settings', 'Privacy, app lock and the Read tab', () {
        Navigator.of(context).pop();
        _navigate(const SettingsScreen());
      }),
      _MenuEntry('Appearance', 'Light or dark, and your reading font', () {
        Navigator.of(context).pop();
        _navigate(const AppearanceScreen());
      }),
      _MenuEntry('Backup & Export', 'Everything you wrote, as files', () {
        Navigator.of(context).pop();
        _showBackupSheet(appState.isDarkMode, appState.isDarkMode ? AppColors.black : AppColors.white);
      }),
      if (!appState.isSanctuaryEnabled)
        _MenuEntry('Read and share', 'Read what others write, and publish your own', () async {
          Navigator.of(context).pop();
          await context.read<AppState>().setSanctuaryEnabled(true);
        }),
      _MenuEntry('Support on Ko-fi', 'Buy me a coffee', () async {
        Navigator.of(context).pop();
        final uri = Uri.parse('https://ko-fi.com/mikecairoo');
        if (await canLaunchUrl(uri)) {
          await launchUrl(uri, mode: LaunchMode.externalApplication);
        }
      }),
      if (signedIn)
        _MenuEntry('Sign out', 'Your pieces stay on this device', () async {
          Navigator.of(context).pop();
          await _confirmSignOut();
        })
      else
        _MenuEntry('Sign in', 'Needed to publish and write back', () {
          Navigator.of(context).pop();
          _showAuthSheet();
        }),
    ];

    return Scaffold(
      backgroundColor: bg,
      body: Stack(
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(32, top + 96, 32, bottom + 32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: ListView(
                    physics: const BouncingScrollPhysics(),
                    padding: EdgeInsets.zero,
                    children: [
                      for (int i = 0; i < items.length; i++)
                        _Reveal(
                          index: i,
                          child: _MenuRow(
                            entry: items[i],
                            fg: fg,
                            muted: muted,
                          ),
                        ),
                    ],
                  ),
                ),
                _Reveal(
                  index: items.length,
                  child: Text(
                    'Cadmus  ·  ${Labels.tagline}',
                    style: GoogleFonts.inter(fontSize: 12, color: muted),
                  ),
                ),
              ],
            ),
          ),

          // Close: a circle in the page's own colours, top right.
          Positioned(
            top: top + 8,
            right: 20,
            child: _Reveal(
              index: 0,
              child: Pressable(
                onTap: () => Navigator.of(context).pop(),
                child: Semantics(
                  button: true,
                  label: 'Close menu',
                  child: Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: fg.withValues(alpha: 0.5)),
                    ),
                    child: Icon(Icons.close_rounded, size: 20, color: fg),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showBackupSheet(bool isDark, Color bg) {
    final textColor = AppColors.readableText(bg);
    final mutedColor = AppColors.readableMuted(bg);
    showModalBottomSheet<void>(
      context: outerContext,
      backgroundColor: bg,
      shape: const RoundedSuperellipseBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: mutedColor.withValues(alpha: 0.3),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Backup & Export',
                style: GoogleFonts.crimsonPro(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: textColor,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Protect and export your writing.',
                style: GoogleFonts.inter(fontSize: 13, color: mutedColor),
              ),
              const SizedBox(height: 20),
              _BackupTile(
                icon: Icons.backup_outlined,
                label: 'Full Backup (JSON)',
                subtitle: 'Export all data as a restorable file',
                textColor: textColor,
                mutedColor: mutedColor,
                onTap: () {
                  Navigator.pop(ctx);
                  BackupService.instance.exportBackup(outerContext);
                },
              ),
              const SizedBox(height: 10),
              _BackupTile(
                icon: Icons.download_outlined,
                label: 'Export pieces as JSON',
                subtitle: 'A readable export of everything you wrote',
                textColor: textColor,
                mutedColor: mutedColor,
                onTap: () {
                  Navigator.pop(ctx);
                  BackupService.instance.exportEntriesAsJson(outerContext);
                },
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _confirmSignOut() async {
    final ok = await showDialog<bool>(
      context: outerContext,
      builder: (ctx) => AlertDialog(
        title: const Text('Sign out?'),
        content: const Text(
          'You can sign back in any time. Your pieces stay on this device.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              'Sign Out',
              style: TextStyle(color: AppColors.danger),
            ),
          ),
        ],
      ),
    );
    if (ok == true) {
      await CloudflareService.instance.signOut();
    }
  }

  void _showAuthSheet() {
    showModalBottomSheet<void>(
      context: outerContext,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => AuthSheet(
        onSuccess: () {
          Navigator.pop(ctx);
          // Refresh the community state after successful auth
          if (outerContext.mounted) {
            outerContext.read<CommunityState>().loadProfile();
            outerContext.read<CommunityState>().loadMyPosts();
          }
        },
      ),
    );
  }
}

// ── Menu rows and reveal ─────────────────────────────────────────────────────

class _MenuEntry {
  final String label;
  final String subtitle;
  final VoidCallback onTap;
  const _MenuEntry(this.label, this.subtitle, this.onTap);
}

class _MenuRow extends StatelessWidget {
  final _MenuEntry entry;
  final Color fg;
  final Color muted;
  const _MenuRow({required this.entry, required this.fg, required this.muted});

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: entry.onTap,
      scale: 0.98,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 13),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              entry.label,
              style: GoogleFonts.crimsonPro(
                fontSize: 36,
                height: 1.05,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.5,
                color: fg,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              entry.subtitle,
              style: GoogleFonts.inter(fontSize: 13, color: muted),
            ),
          ],
        ),
      ),
    );
  }
}

/// Fades and lifts its child in once the menu's blob has mostly grown, one
/// item after the next. Plays backwards when the menu closes.
class _Reveal extends StatelessWidget {
  final int index;
  final Widget child;
  const _Reveal({required this.index, required this.child});

  @override
  Widget build(BuildContext context) {
    final route = ModalRoute.of(context)?.animation ?? kAlwaysCompleteAnimation;
    final start = 0.38 + index * 0.045;
    return AnimatedBuilder(
      animation: route,
      child: child,
      builder: (context, child) {
        final v = ((route.value - start) / 0.3).clamp(0.0, 1.0);
        final e = Curves.easeOutCubic.transform(v);
        return Opacity(
          opacity: e,
          child: Transform.translate(offset: Offset(0, (1 - e) * 16), child: child),
        );
      },
    );
  }
}

class _BackupTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final String subtitle;
  final Color textColor;
  final Color mutedColor;
  final VoidCallback onTap;

  const _BackupTile({
    required this.icon,
    required this.label,
    required this.subtitle,
    required this.textColor,
    required this.mutedColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Surface(
      radius: 16,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      onTap: onTap,
      child: Row(
          children: [
            Icon(icon, size: 20, color: mutedColor),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: GoogleFonts.inter(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: textColor,
                      decoration: TextDecoration.none,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      color: mutedColor,
                      decoration: TextDecoration.none,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.chevron_right_rounded,
              size: 16,
              color: mutedColor.withValues(alpha: 0.4),
            ),
          ],
        ),
    );
  }
}
