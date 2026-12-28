import 'dart:io';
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

class ExportService {
  ExportService._();
  static final ExportService instance = ExportService._();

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
