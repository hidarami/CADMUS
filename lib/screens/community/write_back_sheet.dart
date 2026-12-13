import 'dart:io';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../../models/editor_block.dart';
import '../../models/entry.dart';
import '../../models/published_entry.dart';
import '../../models/reflection.dart';
import '../../providers/app_state.dart';
import '../../theme/app_colors.dart';
import '../editor/editor_screen.dart';

// ─────────────────────────────────────────────────────────────────────────────
// WRITE BACK SHEET
// Entry point for creating a Write Back. Both options open EditorScreen
// with a pinned ReflectionHeaderBlock as the first block.
// ─────────────────────────────────────────────────────────────────────────────

class WriteBackSheet extends StatefulWidget {
  final PublishedEntry entry;
  final Reflection? inspirationReflection;

  const WriteBackSheet({
    super.key,
    required this.entry,
    this.inspirationReflection,
  });

  static Future<void> show(
    BuildContext context, {
    required PublishedEntry entry,
    Reflection? inspirationReflection,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      isDismissible: true,
      enableDrag: true,
      builder: (_) => WriteBackSheet(
        entry: entry,
        inspirationReflection: inspirationReflection,
      ),
    );
  }

  @override
  State<WriteBackSheet> createState() => _WriteBackSheetState();
}

class _WriteBackSheetState extends State<WriteBackSheet> {
  bool _processing = false;

  Future<void> _openInEditor(BuildContext context,
      {required bool isPrivate}) async {
    if (_processing) return;
    setState(() => _processing = true);

    final appState = context.read<AppState>();

    final headerBlock = ReflectionHeaderBlock(
      id: const Uuid().v4(),
      originEntryId: widget.entry.id,
      originTitle: widget.entry.title,
      originAuthor: widget.entry.authorLabel,
      originAuthorId: widget.entry.userId,
      originExcerpt: widget.entry.preview(160),
      originHeaderImage: widget.entry.headerImage,
      inspirationId: widget.inspirationReflection?.id,
      inspirationAuthor: widget.inspirationReflection?.authorLabel,
      inspirationTitle: widget.inspirationReflection?.title,
    );

    try {
      final newEntry = await appState.createEntry();
      final entryWithHeader = newEntry.copyWith(
        blocksJson: serializeBlocks([headerBlock, TextBlock.empty()]),
        moodColor: isPrivate ? 'reflection_private' : 'reflection_draft',
      );
      await appState.saveEntry(entryWithHeader);
      // Defensive refresh — ensures the new write-back entry shows up in
      // the homescreen entry list immediately regardless of any stale state.
      await appState.refreshEntries();

      if (!mounted || !context.mounted) return;
      final navigator = Navigator.of(context);
      navigator.pop(); // close sheet only after the entry truly exists

      await navigator.push<Entry>(
        MaterialPageRoute(builder: (_) => EditorScreen(entry: entryWithHeader)),
      );
      appState.refreshEntries();
    } catch (e) {
      if (mounted) setState(() => _processing = false);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not start the reply: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = context.watch<AppState>().isDarkMode;
    final bg = dark ? AppColors.black : AppColors.white;
    final textColor = dark ? AppColors.textDark : AppColors.textLight;
    final mutedColor = dark ? AppColors.mutedDark : AppColors.mutedLight;
    final bottomPad =
        MediaQuery.of(context).viewInsets.bottom + MediaQuery.of(context).padding.bottom;

    return PopScope(
      canPop: !_processing,
      child: Container(
        decoration: BoxDecoration(
            color: bg,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20))),
        padding: EdgeInsets.only(bottom: bottomPad),
        child: SafeArea(
          top: false,
          child: Stack(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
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
                            borderRadius: BorderRadius.circular(2)),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text('Write Back',
                        style: GoogleFonts.crimsonPro(
                            fontSize: 24,
                            fontWeight: FontWeight.w700,
                            color: textColor)),
                    const SizedBox(height: 4),
                    Text('How would you like to respond?',
                        style: GoogleFonts.inter(fontSize: 13, color: mutedColor)),
                    const SizedBox(height: 16),
                    _SmallOriginCard(
                        entry: widget.entry,
                        dark: dark,
                        textColor: textColor,
                        mutedColor: mutedColor),
                    const SizedBox(height: 20),
                    _OptionCard(
                      icon: Icons.lock_outline_rounded,
                      title: 'Keep it private',
                      subtitle:
                          'Saved with your pieces. The author of the original piece can '
                          'still read and appreciate/respond to it, but no one else can — '
                          'and they cannot edit or delete it.',
                      accentColor: AppColors.ink,
                      dark: dark,
                      textColor: textColor,
                      mutedColor: mutedColor,
                      disabled: _processing,
                      onTap: () => _openInEditor(context, isPrivate: true),
                    ),
                    const SizedBox(height: 10),
                    _OptionCard(
                      icon: Icons.public_rounded,
                      title: 'Publish',
                      subtitle:
                          'Share it as a public reply. Write it first, then publish from the editor.',
                      accentColor: AppColors.accent,
                      dark: dark,
                      textColor: textColor,
                      mutedColor: mutedColor,
                      disabled: _processing,
                      onTap: () => _openInEditor(context, isPrivate: false),
                    ),
                  ],
                ),
              ),
              if (_processing)
                Positioned.fill(
                  child: Container(
                    color: (dark ? Colors.black : Colors.white).withValues(alpha: 0.55),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CircularProgressIndicator(
                              strokeWidth: 2, color: AppColors.accent),
                          const SizedBox(height: 12),
                          Text('Starting your reply...',
                              style: GoogleFonts.inter(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                  color: textColor)),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Option card ────────────────────────────────────────────────────────────────

class _OptionCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Color accentColor;
  final bool dark;
  final Color textColor;
  final Color mutedColor;
  final VoidCallback onTap;
  final bool disabled;

  const _OptionCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.accentColor,
    required this.dark,
    required this.textColor,
    required this.mutedColor,
    required this.onTap,
    this.disabled = false,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: disabled ? null : onTap,
      child: Opacity(
        opacity: disabled ? 0.5 : 1.0,
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: accentColor.withValues(alpha: 0.07),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: accentColor.withValues(alpha: 0.25), width: 1.5),
          ),
          child: Row(children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: 0.12), shape: BoxShape.circle),
              child: Icon(icon, size: 20, color: accentColor),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title,
                    style: GoogleFonts.inter(
                        fontSize: 14, fontWeight: FontWeight.w600, color: textColor)),
                const SizedBox(height: 3),
                Text(subtitle,
                    style: GoogleFonts.inter(fontSize: 12, color: mutedColor, height: 1.4)),
              ]),
            ),
            Icon(Icons.chevron_right_rounded,
                size: 18, color: accentColor.withValues(alpha: 0.5)),
          ]),
        ),
      ),
    );
  }
}

// ── Small origin preview card ──────────────────────────────────────────────────

class _SmallOriginCard extends StatelessWidget {
  final PublishedEntry entry;
  final bool dark;
  final Color textColor;
  final Color mutedColor;

  const _SmallOriginCard({
    required this.entry,
    required this.dark,
    required this.textColor,
    required this.mutedColor,
  });

  @override
  Widget build(BuildContext context) {
    final hasImage = entry.headerImage != null &&
        entry.headerImage!.isNotEmpty &&
        File(entry.headerImage!).existsSync();
    final bg =
        dark ? Colors.white.withValues(alpha: 0.05) : Colors.black.withValues(alpha: 0.03);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: dark
              ? Colors.white.withValues(alpha: 0.08)
              : Colors.black.withValues(alpha: 0.07),
        ),
      ),
      child: Row(children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: SizedBox(
            width: 52,
            height: 52,
            child: hasImage
                ? Image.file(File(entry.headerImage!), fit: BoxFit.cover)
                : Container(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                          colors: [Color(0xFF000000), Color(0xFF2B2B2B)]),
                    ),
                    child: const Icon(Icons.auto_stories_outlined,
                        color: Colors.white30, size: 20),
                  ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
              entry.title.isEmpty ? 'Untitled' : entry.title,
              style: GoogleFonts.crimsonPro(
                  fontSize: 15, fontWeight: FontWeight.w600, color: textColor),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 2),
            Text('by ${entry.authorLabel}',
                style: GoogleFonts.inter(fontSize: 12, color: mutedColor)),
            const SizedBox(height: 3),
            Text('"${entry.preview(70)}"',
                style: GoogleFonts.crimsonPro(
                    fontSize: 12,
                    fontStyle: FontStyle.italic,
                    color: mutedColor,
                    height: 1.4),
                maxLines: 2,
                overflow: TextOverflow.ellipsis),
          ]),
        ),
      ]),
    );
  }
}