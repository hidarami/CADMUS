import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;
import 'package:flutter/services.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

import '../models/entry.dart';
import '../models/editor_block.dart';
import '../models/literary_content.dart';
import 'literary_pdf.dart';
import 'literary_epub.dart';
import '../theme/app_colors.dart';

// ─────────────────────────────────────────────────────────────────────────────
// EXPORT SERVICE
// Three export modes for entries:
//   1. TXT  — plain text, no markdown syntax
//   2. PDF  — formatted document
//   3. Social Card — 1080×1920 image (Instagram story style)
//
// All exports use share_plus to open the system share sheet.
// ─────────────────────────────────────────────────────────────────────────────

class ExportService {
  ExportService._();
  static final ExportService instance = ExportService._();

  Future<void> exportAsTxt(Entry entry) =>
      exportText([entry], title: entry.displayTitle);

  Future<void> exportAsMarkdown(Entry entry) =>
      exportText([entry], title: entry.displayTitle, markdown: true);

  Future<void> exportText(
    List<Entry> entries, {
    required String title,
    bool markdown = false,
    bool collection = false,
  }) async {
    final buffer = StringBuffer();
    if (collection) buffer.writeln(markdown ? '# $title\n' : '$title\n');
    for (final (index, entry) in entries.indexed) {
      if (index > 0) buffer.write('\n\n');
      if (entry.title.trim().isNotEmpty) {
        final prefix = markdown ? (collection ? '## ' : '# ') : '';
        buffer.writeln('$prefix${entry.title}\n');
      }
      final blocks = entry.blocksJson == null
          ? blocksFromLegacy(entry)
          : deserializeBlocks(entry.blocksJson!);
      if (blocks.isEmpty && entry.content.isNotEmpty) {
        buffer.write(entry.content);
      } else {
        buffer.write(
          markdown ? literaryMarkdown(blocks) : literaryPlainText(blocks),
        );
      }
    }
    final extension = markdown ? 'md' : 'txt';
    final file = await _writeTempFile(
      name: '${_sanitizeFilename(title)}.$extension',
      content: buffer.toString(),
    );
    await Share.shareXFiles([XFile(file.path)], subject: title);
  }

  Future<void> exportAsPdf(Entry entry) =>
      exportPdf([entry], title: entry.displayTitle);

  Future<void> exportEpub(List<Entry> entries, {required String title}) async {
    final bytes = renderLiteraryEpub(title, entries);
    final file = await _writeTempFileBytes(
      name: '${_sanitizeFilename(title)}.epub',
      bytes: bytes,
    );
    await Share.shareXFiles([
      XFile(file.path, mimeType: 'application/epub+zip'),
    ], subject: title);
  }

  Future<void> exportPdf(
    List<Entry> entries, {
    required String title,
    bool collection = false,
  }) async {
    const fonts = 'assets/fonts/crimson_pro';
    final theme = pw.ThemeData.withFont(
      base: pw.Font.ttf(await rootBundle.load('$fonts/CrimsonPro-Regular.ttf')),
      bold: pw.Font.ttf(await rootBundle.load('$fonts/CrimsonPro-Bold.ttf')),
      italic: pw.Font.ttf(
        await rootBundle.load('$fonts/CrimsonPro-Italic.ttf'),
      ),
      boldItalic: pw.Font.ttf(
        await rootBundle.load('$fonts/CrimsonPro-BoldItalic.ttf'),
      ),
    );
    final bytes = await renderLiteraryPdf(
      entries,
      theme: theme,
      collectionTitle: collection ? title : null,
    );
    final file = await _writeTempFileBytes(
      name: '${_sanitizeFilename(title)}.pdf',
      bytes: bytes,
    );
    await Share.shareXFiles([
      XFile(file.path, mimeType: 'application/pdf'),
    ], subject: title);
  }

  // ─────────────────────────────────────────────────────────────────────────
  // SOCIAL CARD EXPORT
  // "Digital Receipt" style — 1080×1920, Instagram story dimensions.
  // Uses RepaintBoundary to capture a widget as an image.
  // ─────────────────────────────────────────────────────────────────────────

  /// Provide the [repaintKey] from a RepaintBoundary wrapping the card widget.
  Future<void> exportAsSocialCard(
    Entry entry,
    GlobalKey repaintKey,
  ) async {
    try {
      final boundary = repaintKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      if (boundary == null) return;

      final image = await boundary.toImage(pixelRatio: 3.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) return;

      final bytes = byteData.buffer.asUint8List();
      final file = await _writeTempFileBytes(
        name: 'cadmus_card_${DateTime.now().millisecondsSinceEpoch}.png',
        bytes: bytes,
      );

      await Share.shareXFiles(
        [XFile(file.path, mimeType: 'image/png')],
        subject: entry.displayTitle,
      );
    } catch (_) {
      // Silently fail — share sheet won't open
    }
  }

  /// Builds the social card widget that should be wrapped in RepaintBoundary.
  /// Render this off-screen (e.g. via Offstage) then capture with the key.
  Widget buildSocialCardWidget(Entry entry, {bool isDark = false}) {
    final bg = isDark ? AppColors.black : AppColors.white;
    final textColor = isDark ? AppColors.textDark : AppColors.textLight;
    final mutedColor = isDark ? AppColors.mutedDark : AppColors.mutedLight;
    final dateStr = DateFormat('MMMM d, yyyy').format(entry.createdAt);
    final preview = entry.preview(280);

    return Container(
      width: 360, // Will be scaled up by pixelRatio: 3.0 → 1080px
      height: 640,
      color: bg,
      padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 56),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Decorative accent line
          Container(
            width: 40,
            height: 3,
            decoration: BoxDecoration(
              color: AppColors.accent,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(height: 32),
          // Entry title
          Text(
            entry.displayTitle,
            style: GoogleFonts.crimsonPro(
              fontSize: 28,
              fontWeight: FontWeight.w700,
              color: textColor,
              height: 1.2,
            ),
          ),
          const SizedBox(height: 12),
          // Date
          Text(
            dateStr,
            style: GoogleFonts.inter(
              fontSize: 12,
              color: mutedColor,
              letterSpacing: 0.5,
            ),
          ),
          const SizedBox(height: 28),
          // Divider
          const Divider(color: AppColors.dividerLight, thickness: 0.5),
          const SizedBox(height: 28),
          // Body preview
          Expanded(
            child: Text(
              preview,
              style: GoogleFonts.crimsonPro(
                fontSize: 18,
                color: textColor,
                height: 1.8,
              ),
              overflow: TextOverflow.fade,
            ),
          ),
          const SizedBox(height: 24),
          // Watermark
          Align(
            alignment: Alignment.centerRight,
            child: Text(
              'Cadmus',
              style: GoogleFonts.inter(
                fontSize: 11,
                color: mutedColor.withValues(alpha: 0.5),
                letterSpacing: 2.0,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  // FILE HELPERS
  // ─────────────────────────────────────────────────────────────────────────

  Future<File> _writeTempFile({
    required String name,
    required String content,
  }) async {
    final dir = await getTemporaryDirectory();
    final file = File(p.join(dir.path, name));
    await file.writeAsString(content);
    return file;
  }

  Future<File> _writeTempFileBytes({
    required String name,
    required List<int> bytes,
  }) async {
    final dir = await getTemporaryDirectory();
    final file = File(p.join(dir.path, name));
    await file.writeAsBytes(bytes);
    return file;
  }

  String _sanitizeFilename(String raw) {
    final name = raw.isEmpty ? 'untitled' : raw;
    final cleaned = name
        .replaceAll(RegExp(r'[^\w\s-]'), '')
        .replaceAll(RegExp(r'\s+'), '_')
        .toLowerCase()
        .trim();
    final safe = cleaned.isEmpty ? 'untitled' : cleaned;
    return safe.substring(0, safe.length.clamp(0, 40));
  }
}
