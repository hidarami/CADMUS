import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import '../../config/labels.dart';
import '../../models/entry.dart';
import '../../models/story.dart';
import '../../providers/app_state.dart';
import '../../services/image_service.dart';
import '../../services/permission_service.dart';
import '../../theme/app_colors.dart';
import '../../theme/motion.dart';
import '../../widgets/staggered_entry.dart';
import '../editor/editor_screen.dart';
import '../entry_read/entry_read_screen.dart';
import '../story/entry_card.dart';

// ─────────────────────────────────────────────────────────────────────────────
// COLLECTION SCREEN
// The pieces inside one collection. Opened from the Shelf. Collections are
// optional groupings, so this is a plain list with a title; a swipe to the
// right goes back.
// ─────────────────────────────────────────────────────────────────────────────

class CollectionScreen extends StatelessWidget {
  const CollectionScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final story = appState.activeStory;
    final dark = appState.isDarkMode;
    final bg = dark ? AppColors.black : AppColors.white;
    final textColor = AppColors.readableText(bg);
    final mutedColor = AppColors.readableMuted(bg);
    final accent = AppColors.accent.withValues(alpha: 1.0);
    final entries = appState.currentEntries;
    final topPad = MediaQuery.of(context).padding.top;
    final botPad = MediaQuery.of(context).padding.bottom;

    // The collection may have been deleted while this screen was open.
    if (story == null) {
      return Scaffold(backgroundColor: bg, body: const SizedBox.shrink());
    }

    return GestureDetector(
      onHorizontalDragEnd: (d) {
        if ((d.primaryVelocity ?? 0) > 300) Navigator.of(context).pop();
      },
      child: Scaffold(
        backgroundColor: bg,
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => _writeHere(context, story),
          backgroundColor: accent,
          foregroundColor: AppColors.paper,
          elevation: 0,
          shape: Squircle.border(28),
          icon: const Icon(Icons.add_rounded),
          label: Text('Write here',
              style: GoogleFonts.inter(fontWeight: FontWeight.w600)),
        ),
        body: CustomScrollView(
          physics: const BouncingScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(child: SizedBox(height: topPad + 8)),

            // ── Back + options ────────────────────────────────────────
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 0),
                child: Row(
                  children: [
                    IconButton(
                      icon: Icon(Icons.chevron_left_rounded,
                          size: 30, color: mutedColor),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                    const Spacer(),
                    IconButton(
                      icon: Icon(Icons.more_horiz,
                          size: 22, color: mutedColor),
                      onPressed: () => _showOptions(context, story),
                    ),
                  ],
                ),
              ),
            ),

            // ── Title ─────────────────────────────────────────────────
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      story.title,
                      style: GoogleFonts.crimsonPro(
                        fontSize: 38,
                        fontWeight: FontWeight.w700,
                        height: 1.1,
                        letterSpacing: -0.4,
                        color: textColor,
                      ),
                    ),
                    if (story.description.trim().isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        story.description,
                        style: GoogleFonts.crimsonPro(
                          fontSize: 17,
                          fontStyle: FontStyle.italic,
                          height: 1.4,
                          color: mutedColor,
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    Text(
                      Labels.pieceCount(entries.length),
                      style: GoogleFonts.inter(
                          fontSize: 12, color: mutedColor.withValues(alpha: 0.8)),
                    ),
                  ],
                ),
              ),
            ),

            const SliverToBoxAdapter(child: SizedBox(height: 20)),

            if (entries.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 40, 24, 0),
                  child: Text(
                    'Nothing in here yet.',
                    style: GoogleFonts.crimsonPro(
                      fontSize: 20,
                      fontStyle: FontStyle.italic,
                      color: mutedColor,
                    ),
                  ),
                ),
              )
            else
              SliverList(
                delegate: SliverChildBuilderDelegate(
                  (context, i) => StaggeredEntry(
                    delay: Duration(milliseconds: (i < 8 ? i : 8) * 45),
                    child: EntryCard(
                      entry: entries[i],
                      index: i,
                      onTap: () => _open(context, entries[i]),
                    ),
                  ),
                  childCount: entries.length,
                ),
              ),

            SliverToBoxAdapter(child: SizedBox(height: botPad + 120)),
          ],
        ),
      ),
    );
  }

  void _open(BuildContext context, Entry entry) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => EntryReadScreen(entry: entry)),
    );
  }

  Future<void> _writeHere(BuildContext context, Story story) async {
    final appState = context.read<AppState>();
    final navigator = Navigator.of(context);
    try {
      final entry = await appState.createEntry(storyId: story.id);
      await navigator.push<Entry>(
        MaterialPageRoute(builder: (_) => EditorScreen(entry: entry)),
      );
      await appState.refreshEntries();
    } catch (e) {
      debugPrint('[CollectionScreen] write here failed: $e');
    }
  }

  void _showOptions(BuildContext context, Story story) {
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
            ListTile(
              leading: Icon(Icons.edit_outlined, color: mutedColor),
              title: Text('Rename',
                  style: GoogleFonts.inter(fontSize: 15, color: textColor)),
              onTap: () {
                Navigator.pop(ctx);
                _showRename(context, story, appState);
              },
            ),
            ListTile(
              leading: Icon(Icons.image_outlined, color: mutedColor),
              title: Text(
                story.coverImage != null ? 'Change cover' : 'Add cover image',
                style: GoogleFonts.inter(fontSize: 15, color: textColor),
              ),
              onTap: () {
                Navigator.pop(ctx);
                _changeCover(context, story, appState);
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  void _showRename(BuildContext context, Story story, AppState appState) {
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
                decoration: const InputDecoration(hintText: 'Name')),
            const SizedBox(height: 12),
            TextField(
                controller: descCtrl,
                decoration:
                    const InputDecoration(hintText: 'Description (optional)')),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(
            onPressed: () {
              final t = titleCtrl.text.trim();
              if (t.isNotEmpty) {
                appState.updateStory(story.copyWith(
                    title: t, description: descCtrl.text.trim()));
              }
              Navigator.pop(ctx);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  Future<void> _changeCover(
      BuildContext context, Story story, AppState appState) async {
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
}
