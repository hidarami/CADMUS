import 'dart:io';
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/document_metadata.dart';
import '../models/editor_block.dart';
import '../models/entry.dart';
import '../models/literary_content.dart';

Future<Uint8List> renderLiteraryPdf(
  List<Entry> entries, {
  required pw.ThemeData theme,
  String? collectionTitle,
}) async {
  final document = pw.Document(
    theme: theme,
    title: collectionTitle ?? entries.first.displayTitle,
  );
  for (final (index, entry) in entries.indexed) {
    final cover = _image(entry.headerImage);
    final form = entry.document.form;
    final blocks = entry.blocksJson == null
        ? blocksFromLegacy(entry)
        : deserializeBlocks(entry.blocksJson!);
    document.addPage(
      pw.MultiPage(
        maxPages: 1000,
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(48),
        build: (_) => [
          if (index == 0 && collectionTitle != null) ...[
            pw.Text(
              collectionTitle,
              style: pw.TextStyle(fontSize: 32, fontWeight: pw.FontWeight.bold),
            ),
            pw.SizedBox(height: 24),
          ],
          if (cover != null) ...[
            pw.Image(cover, height: 180, fit: pw.BoxFit.contain),
            pw.SizedBox(height: 24),
          ],
          if (entry.title.trim().isNotEmpty)
            pw.Text(
              entry.title,
              textAlign: form == LiteraryForm.poetry
                  ? pw.TextAlign.center
                  : pw.TextAlign.left,
              style: pw.TextStyle(fontSize: 28, fontWeight: pw.FontWeight.bold),
            ),
          pw.SizedBox(height: 16),
          for (final block in blocks) ..._pdfBlock(block, form),
        ],
      ),
    );
  }
  return document.save();
}

List<pw.Widget> _pdfBlock(EditorBlock block, LiteraryForm form) {
  if (block is TextBlock) {
    final style = switch (block.type) {
      BlockType.heading1 || BlockType.chapter => pw.TextStyle(
        fontSize: 22,
        fontWeight: pw.FontWeight.bold,
      ),
      BlockType.heading2 || BlockType.heading3 => pw.TextStyle(
        fontSize: 17,
        fontWeight: pw.FontWeight.bold,
      ),
      BlockType.quote => pw.TextStyle(
        fontSize: 13,
        fontStyle: pw.FontStyle.italic,
      ),
      BlockType.footnote => const pw.TextStyle(fontSize: 10),
      _ => const pw.TextStyle(fontSize: 13, lineSpacing: 5),
    };
    final alignment = switch (literaryAlignment(block, form)) {
      'center' => pw.TextAlign.center,
      'right' => pw.TextAlign.right,
      'justify' => pw.TextAlign.justify,
      _ => pw.TextAlign.left,
    };
    return [
      pw.RichText(
        textAlign: alignment,
        overflow: pw.TextOverflow.span,
        text: pw.TextSpan(
          style: style,
          children: [
            if (block.type == BlockType.bulletList)
              const pw.TextSpan(text: '• '),
            for (final (text, attrs) in textRuns(block))
              pw.TextSpan(
                text: text,
                annotation: attrs.link == null
                    ? null
                    : pw.AnnotationUrl(attrs.link!),
                style: pw.TextStyle(
                  fontWeight: attrs.bold ? pw.FontWeight.bold : null,
                  fontStyle: attrs.italic ? pw.FontStyle.italic : null,
                  background: attrs.highlight == null
                      ? null
                      : const pw.BoxDecoration(color: PdfColors.grey200),
                  decoration: pw.TextDecoration.combine([
                    if (attrs.underline || attrs.link != null)
                      pw.TextDecoration.underline,
                    if (attrs.strikethrough) pw.TextDecoration.lineThrough,
                  ]),
                ),
              ),
          ],
        ),
      ),
      if (block.type != BlockType.verse)
        pw.SizedBox(height: block.type == BlockType.stanza ? 24 : 12),
    ];
  }
  if (block is DividerBlock) {
    if (block.type == BlockType.pageBreak) return [pw.NewPage()];
    return [
      pw.SizedBox(height: 12),
      pw.Center(child: pw.Text('* * *')),
      pw.SizedBox(height: 12),
    ];
  }
  if (block is ImageBlock || block is ImageGridBlock) {
    final paths = block is ImageBlock
        ? [block.path]
        : (block as ImageGridBlock).paths;
    return [
      for (final path in paths)
        if (_image(path) case final image?)
          pw.Image(image, height: 160, fit: pw.BoxFit.contain),
      if (block is ImageBlock && block.caption != null) pw.Text(block.caption!),
    ];
  }
  final text = literaryPlainText([block]);
  if (text.isEmpty) return [];
  return [
    pw.Text(text, overflow: pw.TextOverflow.span),
    pw.SizedBox(height: 12),
  ];
}

pw.MemoryImage? _image(String? path) {
  if (path == null || path.isEmpty) return null;
  final file = File(path);
  if (!file.existsSync()) return null;
  try {
    return pw.MemoryImage(file.readAsBytesSync());
  } catch (_) {
    return null;
  }
}
