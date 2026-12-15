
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
import '../../theme/tokens.dart';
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
    final ink = dark ? AppColors.textDark : AppColors.textLight;
    final muted = ink.withValues(alpha: Tokens.metadataOpacity);
    return Column(
      children: [
        InkWell(
          onTap: () async {
            await appState.selectStory(story);
            if (context.mounted) {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const CollectionScreen()),
              );
            }
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: Tokens.space16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                StoryCoverWidget(
                  storyTitle: story.title,
                  imagePath: story.coverImage,
                  width: 88,
                  height: 116,
                  borderRadius: BorderRadius.zero,
                ),
                const SizedBox(width: Tokens.space16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        story.type.label.toUpperCase(),
                        style: GoogleFonts.inter(
                          fontSize: Tokens.uppercaseLabel,
                          letterSpacing: Tokens.uppercaseTracking,
                          color: muted,
                        ),
                      ),
                      const SizedBox(height: Tokens.titleDescriptionSpacing),
                      Text(
                        story.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.crimsonPro(
                          fontSize: Tokens.feedTitle,
                          fontWeight: FontWeight.w700,
                          color: ink,
                        ),
                      ),
                      if (story.description.isNotEmpty) ...[
                        const SizedBox(height: Tokens.titleDescriptionSpacing),
                        Text(
                          story.description,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            fontSize: Tokens.interfaceLabel,
                            color: ink.withValues(
                              alpha: Tokens.secondaryOpacity,
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: Tokens.relatedSpacing),
                      FutureBuilder<int>(
                        future: EntryDao.instance.countByStory(story.id),
                        builder: (context, snapshot) => Text(
                          '${Labels.pieceCount(snapshot.data ?? 0)} · ${_relativeTime(story.updatedAt)}',
                          style: GoogleFonts.inter(
                            fontSize: Tokens.metadata,
                            color: muted,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Collection options',
                  onPressed: () => _showOptions(context),
                  icon: const Icon(Icons.more_horiz),
                ),
              ],
            ),
          ),
        ),
        Divider(
          height: Tokens.dividerWidth,
          thickness: Tokens.dividerWidth,
          color: ink.withValues(alpha: Tokens.borderOpacity),
        ),
      ],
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