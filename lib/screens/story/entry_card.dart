import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../models/editor_block.dart';
import '../../models/entry.dart';
import '../../providers/app_state.dart';
import '../../theme/app_colors.dart';
import '../../theme/motion.dart';
import '../entry_read/delete_piece_dialog.dart';

class EntryCard extends StatelessWidget {
  final Entry entry;
  final int index;
  final VoidCallback onTap;

  const EntryCard({
    super.key,
    required this.entry,
    required this.index,
    required this.onTap,
  });

  String _readTime() {
    String text = entry.content;
    if (entry.blocksJson != null && entry.blocksJson!.isNotEmpty) {
      try {
        text = plainTextFromBlocks(deserializeBlocks(entry.blocksJson!));
      } catch (e) {
        debugPrint('[entry_card] $e');
      }
    }
    final words = text
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .length;
    if (words < 15) return '';
    return '${(words / 200).ceil().clamp(1, 99)} min';
  }

  String _entryDate() {
    final diff = DateTime.now().difference(entry.createdAt);
    if (diff.inDays == 0) return 'Today';
    if (diff.inDays == 1) return 'Yesterday';
    return DateFormat('MMM d, yyyy').format(entry.createdAt);
  }

  @override
  Widget build(BuildContext context) {
    final dark = context.watch<AppState>().isDarkMode;
    final textColor = dark ? AppColors.textDark : AppColors.textLight;
    final mutedColor = dark ? AppColors.mutedDark : AppColors.mutedLight;
    final readTime = _readTime();

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
      child: Surface(
        radius: 16,
        padding: const EdgeInsets.all(14),
        onTap: onTap,
        onLongPress: () => _showContextMenu(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              entry.displayTitle,
              style: GoogleFonts.crimsonPro(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: textColor,
                height: 1.2,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            if (entry.displayPreview().isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                entry.displayPreview(90),
                style: GoogleFonts.inter(
                  fontSize: 12,
                  color: mutedColor,
                  height: 1.45,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
            const SizedBox(height: 7),
            Row(
              children: [
                Text(
                  _entryDate(),
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    color: mutedColor.withValues(alpha: 0.7),
                  ),
                ),
                if (readTime.isNotEmpty)
                  Text(
                    '  ·  $readTime',
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      color: mutedColor.withValues(alpha: 0.7),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _showContextMenu(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      shape: const RoundedSuperellipseBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            ListTile(
              leading:
                  Icon(Icons.delete_outline, color: AppColors.danger),
              title: Text('Delete piece',
                  style: TextStyle(color: AppColors.danger)),
              onTap: () {
                Navigator.pop(ctx);
                showDeletePieceDialog(context, entry);
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}
