import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../models/entry.dart';
import '../../models/document_metadata.dart';
import '../../theme/app_colors.dart';
import '../../theme/motion.dart';
import '../../theme/app_typography.dart';
import '../../theme/tokens.dart';
import '../../widgets/shared_widgets.dart';
import '../editor/editor_canvas.dart';
import '../../models/editor_block.dart';
import 'package:provider/provider.dart';
import '../../providers/app_state.dart';
import '../community/reflection_viewer.dart' show ReflectionViewer;
import 'entry_header_image.dart';

// ─────────────────────────────────────────────────────────────────────────────
// ENTRY CONTENT
// Renders the reading body of an entry:
//   - Title (Crimson Pro 36pt bold, justified)
//   - Date (Inter 14pt medium, formatted)
//   - Body: blocks (new) or markdown with interleaved images (legacy)
//
// CRITICAL per Master Specification §4:
//   - NO raw markdown visible — everything must be rendered
//   - Inline images appear at their character position, not all at bottom
//   - Text is selectable (system copy/paste menu)
// ─────────────────────────────────────────────────────────────────────────────

class EntryContent extends StatelessWidget {
  final Entry entry;
  final bool isDark;

  const EntryContent({super.key, required this.entry, required this.isDark});

  @override
  Widget build(BuildContext context) {
    final textColor = isDark ? AppColors.textDark : AppColors.textLight;
    final mutedColor = isDark ? AppColors.mutedDark : AppColors.mutedLight;
    final settings = context.watch<AppState>();
    final form = entry.document.form;
    final date = entry.document.entryDate ?? entry.createdAt;
    final journal = form == LiteraryForm.journal || form == LiteraryForm.diary;
    final article = form == LiteraryForm.article || form == LiteraryForm.essay;
    final blocks = deserializeBlocks(entry.blocksJson ?? '');

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: settings.readingMargin),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 28),
          if (journal)
            Text(
              DateFormat('EEEE').format(date),
              style: AppTypography.storyTitle(textColor),
            ),
          if (article || form == LiteraryForm.diary)
            Text(
              form == LiteraryForm.diary
                  ? 'PRIVATE DIARY'
                  : form.label.toUpperCase(),
              style: TextStyle(
                fontSize: Tokens.uppercaseLabel,
                letterSpacing: Tokens.uppercaseTracking,
                color: mutedColor,
              ),
            ),

          // ── Title (optional: a piece can simply begin) ─────────────────
          if (entry.title.trim().isNotEmpty) ...[
            SizedBox(
              width: double.infinity,
              child: Text(
                entry.title,
                style: AppTypography.entryTitle(textColor).copyWith(
                  fontSize: journal
                      ? 24
                      : article
                      ? 34
                      : Tokens.pieceTitle,
                ),
                textAlign: form == LiteraryForm.poetry
                    ? TextAlign.center
                    : TextAlign.left,
              ),
            ),
            const SizedBox(height: 10),
          ],

          // ── Date ───────────────────────────────────────────────────────
          if (form != LiteraryForm.freeform || entry.document.entryDate != null)
            Align(
              alignment: form == LiteraryForm.letter
                  ? AlignmentDirectional.centerEnd
                  : AlignmentDirectional.centerStart,
              child: Text(
                DateFormat(journal ? 'MMMM d, yyyy' : 'EEEE, MMMM d, yyyy')
                    .format(date),
                style: AppTypography.entryDate(mutedColor),
              ),
            ),
          if (article && entry.hasHeaderImage) ...[
            const SizedBox(height: Tokens.space24),
            EntryHeaderImage(
              path: entry.headerImage!,
              ratio: entry.headerImageRatio,
              backgroundColor: Theme.of(context).scaffoldBackgroundColor,
            ),
          ],

          const PageRule(),
          const SizedBox(height: 20),

          // ── Body: blocks (new) or markdown (legacy) ────────────────────
          if (blocks.isNotEmpty)
            BlocksReadView(
              blocks: blocks,
              isDark: isDark,
              textAlignment: entry.textAlignment,
              fontName: settings.preferredFont,
              fontScale: settings.readingSize / Tokens.literaryBody,
              lineHeight: settings.readingLineHeight,
              form: form,
              onTapInspirationReflection: (id) =>
                  ReflectionViewer.openById(context, id),
            )
          else
            _InterleavedBody(entry: entry, isDark: isDark),

          const SizedBox(height: 16),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// INTERLEAVED BODY
// Splits entry content at each inline image position and renders:
//   [text segment] → [image] → [text segment] → [image] → ...
// Images are sorted by position ascending before splitting.
// ─────────────────────────────────────────────────────────────────────────────

class _InterleavedBody extends StatelessWidget {
  final Entry entry;
  final bool isDark;

  const _InterleavedBody({required this.entry, required this.isDark});

  @override
  Widget build(BuildContext context) {
    final content = entry.content;

    // No images — render whole content as markdown
    if (entry.images.isEmpty) {
      return CadmusMarkdownBody(data: content, selectable: true);
    }

    // Sort images by position ascending
    final images = List.of(entry.images)
      ..sort((a, b) => a.position.compareTo(b.position));

    final segments = <Widget>[];
    int cursor = 0;

    for (final image in images) {
      final pos = image.position.clamp(0, content.length);

      // Text before this image
      if (pos > cursor) {
        final segment = content.substring(cursor, pos);
        if (segment.trim().isNotEmpty) {
          segments.add(CadmusMarkdownBody(data: segment, selectable: true));
        }
      }

      // The image itself — full-width within content area
      segments.add(
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: InlineImageWidget(
            path: image.path,
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      );

      cursor = pos;
    }

    // Remaining text after last image
    if (cursor < content.length) {
      final remaining = content.substring(cursor);
      if (remaining.trim().isNotEmpty) {
        segments.add(CadmusMarkdownBody(data: remaining, selectable: true));
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: segments,
    );
  }
}
