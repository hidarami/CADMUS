import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../models/entry.dart';
import '../../providers/app_state.dart';
import '../../theme/app_colors.dart';
import '../../theme/tokens.dart';
import '../../widgets/staggered_entry.dart';
import '../editor/editor_screen.dart';
import '../entry_read/entry_read_screen.dart';

// ─────────────────────────────────────────────────────────────────────────────
// WRITE PANEL — the Home tab
// One quiet page: today's date, then everything you have written, most
// recently edited first. Pieces don't have to belong to a collection, so
// nothing has to be set up before the first word.
// ─────────────────────────────────────────────────────────────────────────────

class WritePanel extends StatelessWidget {
  const WritePanel({super.key});

  void _open(BuildContext context, Entry entry) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => EntryReadScreen(entry: entry)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final dark = appState.isDarkMode;
    final pieces = [...appState.pieces]
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    final textColor = dark ? AppColors.textDark : AppColors.textLight;
    final mutedColor = dark ? AppColors.mutedDark : AppColors.mutedLight;
    final topPad = MediaQuery.of(context).padding.top;
    final botPad = MediaQuery.of(context).padding.bottom;
    final now = DateTime.now();

    return CustomScrollView(
      physics: const BouncingScrollPhysics(),
      slivers: [
        SliverToBoxAdapter(child: SizedBox(height: topPad + 72)),

        // ── Date ──────────────────────────────────────────────────────
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  DateFormat('EEEE').format(now),
                  style: GoogleFonts.crimsonPro(
                    fontSize: 44,
                    fontWeight: FontWeight.w700,
                    height: 1.05,
                    letterSpacing: -0.5,
                    color: textColor,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  DateFormat('MMMM d').format(now),
                  style: GoogleFonts.inter(fontSize: 14, color: mutedColor),
                ),
              ],
            ),
          ),
        ),

        if (pieces.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: _EmptyInvite(mutedColor: mutedColor, textColor: textColor),
          )
        else ...[
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                Tokens.screenMargin,
                Tokens.space40,
                Tokens.screenMargin,
                Tokens.relatedSpacing,
              ),
              child: Text(
                'RECENT',
                style: GoogleFonts.inter(
                  fontSize: Tokens.uppercaseLabel,
                  fontWeight: FontWeight.w600,
                  letterSpacing: Tokens.uppercaseTracking,
                  color: mutedColor,
                ),
              ),
            ),
          ),
          SliverList(
            delegate: SliverChildBuilderDelegate(
              (context, i) => StaggeredEntry(
                delay: Duration(milliseconds: (i < 8 ? i : 8) * 45),
                child: _RecentPiece(
                  entry: pieces[i],
                  onTap: () => _open(context, pieces[i]),
                  onEdit: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => EditorScreen(entry: pieces[i]),
                    ),
                  ),
                ),
              ),
              childCount: pieces.length,
            ),
          ),
        ],

        SliverToBoxAdapter(child: SizedBox(height: botPad + 120)),
      ],
    );
  }
}

class _RecentPiece extends StatelessWidget {
  const _RecentPiece({
    required this.entry,
    required this.onTap,
    required this.onEdit,
  });

  final Entry entry;
  final VoidCallback onTap;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final ink = Theme.of(context).colorScheme.onSurface;
    final words = RegExp(r'\S+').allMatches(entry.content).length;
    final minutes = (words / 200).ceil().clamp(1, 999);
    final date = DateFormat.yMMMd().format(entry.updatedAt);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Tokens.screenMargin),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: onTap,
            onLongPress: onEdit,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: Tokens.space20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.displayTitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.crimsonPro(
                      fontSize: Tokens.feedTitle,
                      fontWeight: FontWeight.w700,
                      color: ink,
                    ),
                  ),
                  if (entry.displayPreview().isNotEmpty) ...[
                    const SizedBox(height: Tokens.titleDescriptionSpacing),
                    Text(
                      entry.displayPreview(),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        fontSize: Tokens.interfaceLabel,
                        color: ink.withValues(alpha: Tokens.secondaryOpacity),
                      ),
                    ),
                  ],
                  const SizedBox(height: Tokens.relatedSpacing),
                  Text(
                    '$date · $minutes min read',
                    style: GoogleFonts.inter(
                      fontSize: Tokens.metadata,
                      color: ink.withValues(alpha: Tokens.metadataOpacity),
                    ),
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
      ),
    );
  }
}

class _EmptyInvite extends StatelessWidget {
  final Color mutedColor;
  final Color textColor;
  const _EmptyInvite({required this.mutedColor, required this.textColor});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 0),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'A blank page.',
            style: GoogleFonts.crimsonPro(
              fontSize: 26,
              fontStyle: FontStyle.italic,
              color: textColor.withValues(alpha: 0.75),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Tap + and start. A poem, a diary day, an essay, something '
            'you can\'t name yet. A title is optional.',
            style: GoogleFonts.inter(
              fontSize: 14,
              height: 1.5,
              color: mutedColor,
            ),
          ),
          const SizedBox(height: 120),
        ],
      ),
    );
  }
}
