import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../models/editor_block.dart';
import '../models/document_metadata.dart';
import '../models/entry.dart';
import '../models/literary_content.dart';

Uint8List renderLiteraryEpub(String title, List<Entry> entries) {
  final book = _EpubBook(title, entries);
  return book.encode();
}

class _EpubBook {
  _EpubBook(this.title, this.entries);

  final String title;
  final List<Entry> entries;
  final _archive = Archive();
  final _media = <String, (String, String)>{};

  Uint8List encode() {
    _archive.addFile(
      ArchiveFile.string('mimetype', 'application/epub+zip')
        ..compression = CompressionType.none,
    );
    _add('META-INF/container.xml', '''
<?xml version="1.0" encoding="UTF-8"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles><rootfile full-path="OEBPS/book.opf" media-type="application/oebps-package+xml"/></rootfiles>
</container>''');
    final manifest = StringBuffer(
      '<item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>',
    );
    final spine = StringBuffer();
    final contents = StringBuffer();
    for (final (index, entry) in entries.indexed) {
      final id = 'piece-${index + 1}';
      final fileName = '$id.xhtml';
      final heading = _xml(entry.displayTitle);
      final blocks = entry.blocksJson == null
          ? blocksFromLegacy(entry)
          : deserializeBlocks(entry.blocksJson!);
      final body = StringBuffer();
      if (entry.title.isNotEmpty) body.write('<h1>${_xml(entry.title)}</h1>');
      if (entry.headerImage != null) body.write(_image(entry.headerImage!, ''));
      for (final block in blocks) {
        body.write(_block(block, entry.document.form));
      }
      if (blocks.isEmpty) body.write('<p>${_xml(entry.content)}</p>');
      _add('OEBPS/$fileName', _xhtml(heading, body.toString()));
      manifest.write(
        '<item id="$id" href="$fileName" media-type="application/xhtml+xml"/>',
      );
      spine.write('<itemref idref="$id"/>');
      contents.write('<li><a href="$fileName">$heading</a></li>');
    }
    for (final (index, (href, mediaType)) in _media.values.indexed) {
      manifest.write(
        '<item id="art-${index + 1}" href="$href" media-type="$mediaType"/>',
      );
    }
    _add(
      'OEBPS/nav.xhtml',
      _xhtml(
        'Contents',
        '<nav epub:type="toc"><h1>Contents</h1><ol>$contents</ol></nav>',
      ),
    );
    final modified = DateTime.now().toUtc().toIso8601String().split('.').first;
    final identifier = 'urn:cadmus:${_xml(entries.first.id)}';
    _add('OEBPS/book.opf', '''
<?xml version="1.0" encoding="UTF-8"?>
<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="book-id">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:identifier id="book-id">$identifier</dc:identifier>
    <dc:title>${_xml(title)}</dc:title>
    <dc:language>und</dc:language>
    <meta property="dcterms:modified">${modified}Z</meta>
  </metadata>
  <manifest>$manifest</manifest>
  <spine>$spine</spine>
</package>''');
    return ZipEncoder().encodeBytes(_archive);
  }

  String _xhtml(String title, String body) =>
      '''
<?xml version="1.0" encoding="UTF-8"?>
<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops">
<head><title>$title</title><style>
p, blockquote, li, h1, h2, h3 { white-space: pre-wrap; }
img { max-width: 100%; height: auto; }
.verse { margin: 0; }
.stanza { margin-bottom: 1.5em; }
.dialogue { margin-left: 2em; }
.scene { font-family: monospace; }
.break { break-after: page; }
</style></head>
<body>$body</body>
</html>''';

  String _block(EditorBlock block, LiteraryForm form) {
    if (block is TextBlock) {
      final (tag, role) = switch (block.type) {
        BlockType.heading1 || BlockType.chapter => ('h2', ''),
        BlockType.heading2 || BlockType.heading3 => ('h3', ''),
        BlockType.quote => ('blockquote', ''),
        BlockType.verse => ('p', 'verse'),
        BlockType.stanza => ('p', 'stanza'),
        BlockType.dialogue => ('p', 'dialogue'),
        BlockType.sceneHeading => ('p', 'scene'),
        _ => ('p', ''),
      };
      final text = textRuns(block).map((run) => _run(run.$1, run.$2)).join();
      if (block.type == BlockType.bulletList) return '<ul><li>$text</li></ul>';
      final alignment = literaryAlignment(block, form);
      final id = _xml(block.id);
      if (block.type == BlockType.footnote) {
        return '<aside epub:type="footnote" id="$id"><p>$text</p></aside>';
      }
      return '<$tag id="$id" class="$role" style="text-align:$alignment">$text</$tag>';
    }
    if (block is DividerBlock) {
      return block.type == BlockType.pageBreak
          ? '<div class="break"></div>'
          : '<hr/>';
    }
    if (block is CodeBlock) {
      return '<pre><code>${_xml(block.code)}</code></pre>';
    }
    if (block is ImageBlock) return _image(block.path, block.caption ?? '');
    if (block is ImageGridBlock) {
      return block.paths.map((path) => _image(path, '')).join();
    }
    final text = literaryPlainText([block]);
    return text.isEmpty ? '' : '<p>${_xml(text)}</p>';
  }

  String _run(String value, FormatAttrs attrs) {
    var text = _xml(value);
    if (attrs.bold) text = '<strong>$text</strong>';
    if (attrs.italic) text = '<em>$text</em>';
    if (attrs.underline) text = '<u>$text</u>';
    if (attrs.strikethrough) text = '<s>$text</s>';
    if (attrs.highlight != null) text = '<mark>$text</mark>';
    final url = attrs.link;
    final uri = url == null ? null : Uri.tryParse(url);
    if (uri != null &&
        (uri.scheme == 'https' ||
            uri.scheme == 'http' ||
            url!.startsWith('#'))) {
      text = '<a href="${_xml(url!)}">$text</a>';
    }
    return text;
  }

  String _image(String path, String caption) {
    final file = File(path);
    if (!file.existsSync()) {
      return caption.isEmpty ? '' : '<p>${_xml(caption)}</p>';
    }
    final extension = path.split('.').last.toLowerCase();
    final type = switch (extension) {
      'jpg' || 'jpeg' => 'image/jpeg',
      'png' => 'image/png',
      'gif' => 'image/gif',
      _ => null,
    };
    if (type == null) return caption.isEmpty ? '' : '<p>${_xml(caption)}</p>';
    final (href, _) = _media.putIfAbsent(path, () {
      final href = 'images/art-${_media.length + 1}.$extension';
      _archive.addFile(
        ArchiveFile.bytes('OEBPS/$href', file.readAsBytesSync()),
      );
      return (href, type);
    });
    return '<figure><img src="$href" alt="${_xml(caption)}"/>'
        '${caption.isEmpty ? '' : '<figcaption>${_xml(caption)}</figcaption>'}</figure>';
  }

  void _add(String name, String text) =>
      _archive.addFile(ArchiveFile.string(name, text));
}

String _xml(String value) => const HtmlEscape().convert(
  value.replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]'), ''),
);
