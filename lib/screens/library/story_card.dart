
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../config/labels.dart';
import '../../data/entry_dao.dart';
import '../../models/story.dart';
import '../../providers/app_state.dart';
import '../../services/image_service.dart';
import '../../services/permission_service.dart';
import '../../theme/app_colors.dart';
import '../../theme/motion.dart';
import '../story_cover.dart';
import 'collection_screen.dart';

class StoryCard extends StatelessWidget {
  final Story story;
  final bool isActive;

  const StoryCard({super.key, required this.story, this.isActive = false});

  String _relativeTime(DateTime dt) {
    final diff = DateTime.now().difference(dt);
    if (diff.inMinutes < 1) return 'just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays == 1) return 'yesterday';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    if (diff.inDays < 30) return '${(diff.inDays / 7).floor()}w ago';
    return DateFormat('MMM d').format(dt);
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final dark = appState.isDarkMode;
    final hasCover = (story.coverImage ?? '').isNotEmpty;
    final textColor = dark ? AppColors.textDark : AppColors.textLight;
    final mutedColor = dark ? AppColors.mutedDark : AppColors.mutedLight;
    final cardBg = dark ? AppColors.black : AppColors.white;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Surface(
        radius: 18,
        color: cardBg,
        onTap: () async {
          final appState = context.read<AppState>();
          final navigator = Navigator.of(context);
          await appState.selectStory(story);
          navigator.push(
            MaterialPageRoute(builder: (_) => const CollectionScreen()),
          );
        },
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ── Thumbnail (only when the collection has cover art) ───────
            if (hasCover)
              StoryCoverWidget(
                storyTitle: story.title,
                imagePath: story.coverImage,
                width: 110,
                height: 130,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(16),
                  bottomLeft: Radius.circular(16),
                ),
              ),

            // ── Content ──────────────────────────────────────────────────
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 14, 8, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            story.title,
                            style: GoogleFonts.crimsonPro(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: textColor,
                              height: 1.2,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        GestureDetector(
                          onTap: () => _showOptions(context),
                          child: SizedBox(
                            width: 44,
                            height: 44,
                            child: Align(
                              alignment: Alignment.topRight,
                              child: Padding(
                                padding: const EdgeInsets.only(top: 2, right: 2),
                                child: Icon(Icons.more_horiz,
                                    size: 18,
                                    color: mutedColor.withValues(alpha: 0.5)),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),

                    if (story.description.isNotEmpty) ...[
                      const SizedBox(height: 5),
                      Text(
                        story.description,
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: mutedColor,
                          height: 1.45,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],

                    const SizedBox(height: 10),

                    FutureBuilder<int>(
                      future: EntryDao.instance.countByStory(story.id),
                      builder: (context, snapshot) {
                        final count = snapshot.data ?? 0;
                        return Text(
                          '${Labels.pieceCount(count)}  ·  Last edited ${_relativeTime(story.updatedAt)}',
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            color: mutedColor.withValues(alpha: 0.7),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showOptions(BuildContext context) {
    final appState = context.read<AppState>();
    final dark = appState.isDarkMode;
    final bg = dark ? AppColors.black : AppColors.white;
    final textColor = AppColors.readableText(bg);
    final mutedColor = AppColors.readableMuted(bg);

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: bg,
      shape: const RoundedSuperellipseBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            Center(
              child: Container(
                width: 36, height: 4,
                decoration: BoxDecoration(
                    color: mutedColor.withValues(alpha: 0.3),
                    borderRadius: BorderRadius.circular(2)),
              ),
            ),
            const SizedBox(height: 8),
            ListTile(
              leading: Icon(Icons.edit_outlined, color: mutedColor),
              title: Text('Rename',
                  style: GoogleFonts.inter(fontSize: 15, color: textColor)),
              onTap: () {
                Navigator.pop(ctx);
                _showRenameDialog(context, appState);
              },
            ),
            ListTile(
              leading: Icon(Icons.image_outlined, color: mutedColor),
              title: Text('Change Cover',
                  style: GoogleFonts.inter(fontSize: 15, color: textColor)),
              subtitle: Text(
                story.coverImage != null
                    ? 'Tap to change or remove'
                    : 'Add a cover image',
                style: GoogleFonts.inter(fontSize: 12, color: mutedColor),
              ),
              onTap: () {
                Navigator.pop(ctx);
                _pickCover(context, appState);
              },
            ),
            ListTile(
              leading:
                  Icon(Icons.delete_outline, color: AppColors.danger),
              title: Text('Delete collection',
                  style: GoogleFonts.inter(
                      fontSize: 15, color: AppColors.danger)),
              onTap: () {
                Navigator.pop(ctx);
                _confirmDelete(context, appState);
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Future<void> _pickCover(BuildContext context, AppState appState) async {
    final dark = appState.isDarkMode;
    final bg = dark ? AppColors.black : AppColors.white;
    final textColor = AppColors.readableText(bg);
    final mutedColor = AppColors.readableMuted(bg);

    if (story.coverImage != null) {
      final choice = await showModalBottomSheet<String>(
        context: context,
        backgroundColor: bg,
        shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
        builder: (sheetCtx) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 16),
              ListTile(
                leading: Icon(Icons.edit_outlined, color: mutedColor),
                title: Text('Change Cover',
                    style: GoogleFonts.inter(color: textColor)),
                onTap: () => Navigator.pop(sheetCtx, 'change'),
              ),
              ListTile(
                leading: Icon(Icons.delete_outline,
                    color: AppColors.danger),
                title: Text('Remove Cover',
                    style:
                        GoogleFonts.inter(color: AppColors.danger)),
                onTap: () => Navigator.pop(sheetCtx, 'remove'),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      );
      if (choice == 'remove') {
        appState.updateStory(story.copyWith(clearCoverImage: true));
        return;
      }
      if (choice != 'change') return;
    }

    if (!context.mounted) return;
    final ok = await PermissionService.instance.ensurePhotos(context);
    if (!ok || !context.mounted) return;
    final path = await ImageService.instance.pickAndSave(
      context: context,
      allowCrop: true,
      cropAspectRatioX: 3,
      cropAspectRatioY: 2,
    );
    if (path != null) appState.updateStory(story.copyWith(coverImage: path));
  }

  void _showRenameDialog(BuildContext context, AppState appState) {
    final titleCtrl = TextEditingController(text: story.title);
    final descCtrl = TextEditingController(text: story.description);
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Edit collection',
            style: GoogleFonts.crimsonPro(
                fontSize: 22, fontWeight: FontWeight.w700)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: titleCtrl,
              autofocus: true,
              decoration: const InputDecoration(hintText: 'Name'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: descCtrl,
              decoration:
                  const InputDecoration(hintText: 'Description (optional)'),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel')),
          TextButton(
            onPressed: () {
              final t = titleCtrl.text.trim();
              if (t.isNotEmpty) {
                appState.updateStory(story.copyWith(
                  title: t,
                  description: descCtrl.text.trim(),
                ));
              }
              Navigator.pop(ctx);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  void _confirmDelete(BuildContext context, AppState appState) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete collection?'),
        content: const Text(
            'The collection is removed. Its pieces stay on your shelf.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel')),
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              appState.deleteStory(story.id);
            },
            child: Text('Delete',
                style: TextStyle(color: AppColors.danger)),
          ),
        ],
      ),
    );
  }
}