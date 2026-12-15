import 'package:cadmus/models/document_metadata.dart';
import 'package:cadmus/models/editor_block.dart';
import 'package:cadmus/models/entry.dart';
import 'package:cadmus/models/literary_content.dart';
import 'package:cadmus/screens/entry_read/reading_controls.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'older pieces default to Freeform and form changes preserve the body',
    () {
      final entry = Entry.fromMap({
        'id': 'original',
        'content': '  first\n\tsecond  ',
        'blocksJson': '[{"id":"verse","type":"text","text":"  first"}]',
      });
      expect(entry.document.form, LiteraryForm.freeform);
      final edited = entry.copyWith(
        document: entry.document.withForm(LiteraryForm.poetry).nextRevision(),
      );
      final restored = Entry.fromMap(edited.toMap());
      expect(restored.document.form, LiteraryForm.poetry);
      expect(restored.document.revision, 1);
      expect(restored.blocksJson, entry.blocksJson);
      expect(restored.content, entry.content);
    },
  );

  test('legacy conversion preserves whitespace, images and stable IDs', () {
    final entry = Entry(
      id: 'legacy',
      content: '  first\n  second  ',
      images: const [
        EntryImage(path: 'a.png', position: 5),
        EntryImage(path: 'b.png', position: 5),
      ],
    );
    final blocks = blocksFromLegacy(entry);
    expect(
      blocks.whereType<TextBlock>().map((block) => block.text).join(),
      entry.content,
    );
    expect(blocks.whereType<ImageBlock>().map((block) => block.path), [
      'a.png',
      'b.png',
    ]);
    expect(serializeBlocks(blocks), serializeBlocks(blocksFromLegacy(entry)));
  });

  test('semantic blocks round-trip with links, marks, and alignment', () {
    final verse = TextBlock(
      id: 'verse',
      type: BlockType.verse,
      text: '  Élan\n    second line  ',
      alignment: 'right',
      formats: [
        FormatRange(
          start: 2,
          end: 6,
          attrs: const FormatAttrs(
            bold: true,
            underline: true,
            link: 'https://example.com',
          ),
        ),
      ],
    );
    final source = serializeBlocks([
      verse,
      const DividerBlock(id: 'break', type: BlockType.pageBreak),
    ]);
    final restored = deserializeBlocks(source);
    expect(serializeBlocks(restored), source);
    expect(literaryPlainText(restored), '${verse.text}\n\n\f');
    expect(
      literaryMarkdown(restored),
      contains('[<u>**Élan**</u>](<https://example.com>)'),
    );
  });

  test('blocks from a newer schema survive opening and saving', () {
    const source =
        '[{"id":"future","type":"unrecognized","data":{"indent":7}}]';
    expect(serializeBlocks(deserializeBlocks(source)), source);
  });

  test('reading controls accumulate directional scroll and reset on a tap', () {
    final controls = ReadingControls();
    addTearDown(controls.dispose);
    controls.updateOffset(18);
    controls.updateOffset(31);
    expect(controls.value, isTrue);
    controls.updateOffset(32);
    expect(controls.value, isFalse);
    controls.updateOffset(40);
    controls.updateOffset(18);
    expect(controls.value, isFalse);
    controls.updateOffset(16);
    expect(controls.value, isTrue);
    controls.updateOffset(48);
    expect(controls.value, isFalse);
    controls.reveal();
    expect(controls.value, isTrue);
  });
}
