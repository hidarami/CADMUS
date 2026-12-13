import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../data/backup_service.dart';
import '../theme/app_colors.dart';
import '../theme/motion.dart';

void showBackupSheet(BuildContext outerContext) {
  final bg = AppColors.paper;
  final textColor = AppColors.readableText(bg);
  final mutedColor = AppColors.readableMuted(bg);
  showModalBottomSheet<void>(
    context: outerContext,
    backgroundColor: bg,
    shape: const RoundedSuperellipseBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (ctx) => SafeArea(
      child: SingleChildScrollView(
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
