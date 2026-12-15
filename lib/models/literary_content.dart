import 'editor_block.dart';
import 'document_metadata.dart';

bool isVerseBlock(TextBlock block, LiteraryForm form) =>
    form == LiteraryForm.poetry ||
    block.type == BlockType.verse ||
    block.type == BlockType.stanza;

String literaryAlignment(
  TextBlock block,
  LiteraryForm form, {
  String fallback = 'left',
}) {
  final authored = block.alignment;
  if (isVerseBlock(block, form)) {
    return authored == 'center' || authored == 'right' ? authored! : 'left';
  }
  if (authored != null) return authored;
  return switch (block.type) {
    BlockType.chapter || BlockType.character => 'center',
    _ => fallback,
  };
}

typedef FormattedTextRun = (String, FormatAttrs);

/// Returns contiguous runs without changing spaces, line endings, or offsets.
Iterable<FormattedTextRun> textRuns(TextBlock block) sync* {
  final length = block.text.length;
  final boundaries = <int>{
    0,
    length,
    for (final format in block.formats) ...[
      format.start.clamp(0, length),
      format.end.clamp(0, length),
    ],
  }.toList()..sort();
  for (var index = 1; index < boundaries.length; index++) {
    final start = boundaries[index - 1];
    final end = boundaries[index];
    var attrs = const FormatAttrs();
    for (final format in block.formats) {
      if (format.start <= start && start < format.end) {
        attrs = attrs.merge(format.attrs);
      }
    }
    yield (block.text.substring(start, end), attrs);
  }
}

String literaryPlainText(List<EditorBlock> blocks) =>
    _renderBlocks(blocks, markdown: false);

String literaryMarkdown(List<EditorBlock> blocks) =>
    _renderBlocks(blocks, markdown: true);

String _renderBlocks(List<EditorBlock> blocks, {required bool markdown}) {
  final output = StringBuffer();
  BlockType? previous;
  for (final block in blocks) {
    final text = _renderBlock(block, markdown: markdown);
    if (text == null) continue;
    if (previous != null) {
      final consecutiveVerses =
          previous == BlockType.verse && block.type == BlockType.verse;
      output.write(consecutiveVerses ? '\n' : '\n\n');
    }
    output.write(text);
    previous = block.type;
  }
  return output.toString();
}

String? _renderBlock(EditorBlock block, {required bool markdown}) {
  if (block is TextBlock) {
    if (block.type == BlockType.legacyMarkdown) return block.text;
    final text = !markdown
        ? block.text
        : textRuns(block).map((run) => _markdownRun(run.$1, run.$2)).join();
    return switch (block.type) {
      BlockType.heading1 || BlockType.chapter => markdown ? '# $text' : text,
      BlockType.heading2 => markdown ? '## $text' : text,
      BlockType.heading3 => markdown ? '### $text' : text,
      BlockType.quote =>
        markdown ? text.split('\n').map((line) => '> $line').join('\n') : text,
      BlockType.bulletList => '- $text',
      _ => text,
    };
  }
  if (block is CodeBlock) {
    if (!markdown) return block.code;
    final longest = RegExp(r'`+')
        .allMatches(block.code)
        .fold(
          2,
          (length, match) => match.end - match.start > length
              ? match.end - match.start
              : length,
        );
    final fence = List.filled(longest + 1, '`').join();
    return '$fence${block.language}\n${block.code}\n$fence';
  }
  if (block is ChecklistBlock) {
    return '${block.isChecked ? '[x]' : '[ ]'} ${block.text}';
  }
  if (block is DividerBlock) {
    if (block.type == BlockType.pageBreak) {
      return markdown ? '<!-- page break -->' : '\f';
    }
    return markdown ? '---' : '⁕';
  }
  if (block is ImageBlock) {
    return markdown
        ? '![${block.caption ?? ''}](<${block.path}>)'
        : block.caption;
  }
  if (block is YoutubeBlock) return block.url;
  if (block is TweetBlock) return block.url;
  return null;
}

String _markdownRun(String value, FormatAttrs attrs) {
  var text = value.replaceAllMapped(
    RegExp(r'[\\`*_{}\[\]<>#+.!|]'),
    (match) => '\\${match[0]}',
  );
  if (attrs.bold) text = '**$text**';
  if (attrs.italic) text = '_${text}_';
  if (attrs.underline) text = '<u>$text</u>';
  if (attrs.strikethrough) text = '~~$text~~';
  if (attrs.highlight != null) text = '<mark>$text</mark>';
  if (attrs.link != null) text = '[$text](<${attrs.link}>)';
  return text;
}
