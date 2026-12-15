import 'dart:io';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../models/document_metadata.dart';
import '../../models/published_entry.dart';
import '../../providers/community_state.dart';
import '../../theme/tokens.dart';

class EditorialEntryRow extends StatelessWidget {
  const EditorialEntryRow({
    super.key,
    required this.entry,
    required this.onTap,
  });

  final PublishedEntry entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<CommunityState>();
    final ink = Theme.of(context).colorScheme.onSurface;
    final muted = ink.withValues(alpha: Tokens.metadataOpacity);
    final bookmarked = state.isBookmarked(entry.id);
    final image = entry.headerImage;
    final date = DateFormat.MMMd().format(entry.createdAt);
    final words = RegExp(r'\S+').allMatches(entry.content).length;
    final minutes = (words / 200).ceil().clamp(1, 999);
    final author = entry.isOwner && !entry.isAnonymous
        ? state.profileDisplayName ?? entry.authorLabel
        : entry.authorLabel;
    final metadata = [
      if (entry.category?.isNotEmpty ?? false) entry.category!,
      if (entry.literaryForm != LiteraryForm.freeform) entry.literaryForm.label,
      date,
    ].join(' · ');
    final thumb = _thumbnail(image);
    final fallbackTitle = entry.preview(60).split('\n').first.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.only(
              top: Tokens.space20,
              bottom: Tokens.space8,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        metadata.toUpperCase(),
                        style: GoogleFonts.inter(
                          fontSize: Tokens.uppercaseLabel,
                          letterSpacing: Tokens.uppercaseTracking,
                          color: muted,
                        ),
                      ),
                      const SizedBox(height: Tokens.titleDescriptionSpacing),
                      Text(
                        entry.title.trim().isNotEmpty
                            ? entry.title
                            : fallbackTitle.isEmpty
                            ? 'Untitled'
                            : fallbackTitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.crimsonPro(
                          fontWeight: FontWeight.w700,
                          fontSize: Tokens.feedTitle,
                          color: ink,
                        ),
                      ),
                      if (entry.content.isNotEmpty) ...[
                        const SizedBox(height: Tokens.titleDescriptionSpacing),
                        Text(
                          entry.preview(150),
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
                    ],
                  ),
                ),
                if (thumb != null) ...[
                  const SizedBox(width: Tokens.space12),
                  SizedBox(width: 92, height: 92, child: thumb),
                ],
              ],
            ),
          ),
        ),
        Row(
          children: [
            Expanded(
              child: Text(
                '$author · $minutes min read',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.inter(
                  fontSize: Tokens.metadata,
                  color: muted,
                ),
              ),
            ),
            IconButton(
              tooltip:
                  '${entry.hasClapped ? 'Remove appreciation' : 'Appreciate'} · ${entry.clapCount}',
              onPressed: () => state.toggleClap(entry.id),
              icon: Icon(
                entry.hasClapped ? Icons.favorite : Icons.favorite_border,
                size: Tokens.iconSize,
              ),
            ),
            Text(
              '${entry.clapCount}',
              style: TextStyle(fontSize: Tokens.metadata, color: muted),
            ),
            IconButton(
              tooltip: bookmarked ? 'Remove bookmark' : 'Bookmark',
              onPressed: () => state.toggleBookmark(entry.id, entry: entry),
              icon: Icon(
                bookmarked ? Icons.bookmark : Icons.bookmark_border,
                size: Tokens.iconSize,
              ),
            ),
          ],
        ),
        Divider(
          height: Tokens.dividerWidth,
          thickness: Tokens.dividerWidth,
          color: ink.withValues(alpha: Tokens.borderOpacity),
        ),
      ],
    );
  }

  Widget? _thumbnail(String? path) {
    if (path == null || path.isEmpty) return null;
    const fit = BoxFit.cover;
    Widget onError(
      BuildContext context,
      Object error,
      StackTrace? stackTrace,
    ) => const SizedBox.shrink();
    final uri = Uri.tryParse(path);
    if (uri?.scheme == 'https' || uri?.scheme == 'http') {
      return Image.network(path, fit: fit, errorBuilder: onError);
    }
    final file = File(path);
    if (file.existsSync()) {
      return Image.file(file, fit: fit, errorBuilder: onError);
    }
    return null;
  }
}
