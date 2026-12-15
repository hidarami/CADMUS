import 'package:flutter/material.dart';

import '../../models/editor_block.dart';
import '../../theme/tokens.dart';
import 'editor_canvas.dart';

class WysiwygToolbar extends StatelessWidget {
  const WysiwygToolbar({
    super.key,
    required this.canvas,
    this.onImageInsert,
    this.onImageGridInsert,
  });

  final EditorCanvasState canvas;
  final VoidCallback? onImageInsert;
  final VoidCallback? onImageGridInsert;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.scaffoldBackgroundColor,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Divider(height: Tokens.dividerWidth),
          SafeArea(
            top: false,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: Tokens.space8),
              child: Row(
                children: [
                  _button(Icons.undo, 'Undo', () => canvas.undo()),
                  _button(Icons.redo, 'Redo', () => canvas.redo()),
                  _button(
                    Icons.format_bold,
                    'Bold',
                    () => canvas.focusedController?.toggleBold(),
                  ),
                  _button(
                    Icons.format_italic,
                    'Italic',
                    () => canvas.focusedController?.toggleItalic(),
                  ),
                  _button(Icons.image_outlined, 'Image', onImageInsert),
                  _button(
                    Icons.more_horiz,
                    'More formatting',
                    () => _showFormatting(context),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  IconButton _button(IconData icon, String label, VoidCallback? action) {
    return IconButton(
      constraints: const BoxConstraints.tightFor(
        width: Tokens.minimumControlSize,
        height: Tokens.minimumControlSize,
      ),
      iconSize: Tokens.iconSize,
      tooltip: label,
      onPressed: action,
      icon: Icon(icon),
    );
  }

  Future<void> _showFormatting(BuildContext context) async {
    final ink = Theme.of(context).colorScheme.onSurface;
    final anchor =
        canvas.focusedBlockId ??
        (canvas.blocks.isEmpty ? '' : canvas.blocks.last.id);
    final controller = canvas.focusedController;
    final footnotes = canvas.blocks
        .whereType<TextBlock>()
        .where((block) => block.type == BlockType.footnote)
        .toList();
    final action = await showModalBottomSheet<VoidCallback>(
      context: context,
      isScrollControlled: true,
      requestFocus: false,
      builder: (sheetContext) {
        Widget option(String label, VoidCallback action) => ListTile(
          title: Text(label),
          onTap: () => Navigator.pop(sheetContext, action),
        );

        Widget heading(String label) => Padding(
          padding: const EdgeInsets.fromLTRB(
            Tokens.screenMargin,
            Tokens.space16,
            Tokens.screenMargin,
            0,
          ),
          child: Text(
            label,
            style: const TextStyle(
              fontSize: Tokens.uppercaseLabel,
              letterSpacing: Tokens.uppercaseTracking,
            ),
          ),
        );

        const textBlocks = {
          'Paragraph': BlockType.text,
          'Verse': BlockType.verse,
          'Stanza': BlockType.stanza,
          'Heading': BlockType.heading1,
          'Subheading': BlockType.heading2,
          'Small heading': BlockType.heading3,
          'Chapter': BlockType.chapter,
          'Quotation': BlockType.quote,
          'List': BlockType.bulletList,
          'Footnote': BlockType.footnote,
          'Dialogue': BlockType.dialogue,
          'Character name': BlockType.character,
          'Scene heading': BlockType.sceneHeading,
        };

        return SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              heading('TEXT'),
              option('Underline', () => controller?.toggleUnderline()),
              option('Strikethrough', () => controller?.toggleStrikethrough()),
              option('Highlight', () => controller?.applyHighlight(ink)),
              option('Clear highlight', () => controller?.clearHighlight()),
              option('Link', () async {
                final url = await _readUrl(context, 'Link');
                if (url != null && canvas.mounted) controller?.applyLink(url);
              }),
              option('Remove link', () => controller?.clearLink()),
              if (footnotes.isNotEmpty)
                option('Link to a footnote', () async {
                  final target = await showModalBottomSheet<TextBlock>(
                    context: context,
                    builder: (ctx) => SafeArea(
                      child: ListView(
                        shrinkWrap: true,
                        children: [
                          for (final (index, note) in footnotes.indexed)
                            ListTile(
                              title: Text(
                                note.text.isEmpty
                                    ? 'Footnote ${index + 1}'
                                    : note.text,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              onTap: () => Navigator.pop(ctx, note),
                            ),
                        ],
                      ),
                    ),
                  );
                  if (target != null && canvas.mounted) {
                    controller?.applyLink('#${target.id}');
                  }
                }),
              heading('ALIGNMENT'),
              for (final alignment in ['Left', 'Center', 'Right', 'Justify'])
                option(
                  alignment,
                  () => canvas.alignBlock(anchor, alignment.toLowerCase()),
                ),
              heading('STRUCTURE'),
              for (final item in textBlocks.entries)
                option(item.key, () {
                  if (controller != null) {
                    canvas.changeBlockType(anchor, item.value);
                  } else {
                    canvas.insertBlockAfter(
                      anchor,
                      TextBlock.empty(type: item.value),
                    );
                  }
                }),
              option(
                'Scene break',
                () => canvas.insertDivider(anchor, type: BlockType.sceneBreak),
              ),
              option(
                'Page break',
                () => canvas.insertDivider(anchor, type: BlockType.pageBreak),
              ),
              option('Divider', () => canvas.insertDivider(anchor)),
              if (onImageInsert != null) option('Image', onImageInsert!),
              if (onImageGridInsert != null)
                option('Image grid', onImageGridInsert!),
              option('Checklist', () => canvas.insertChecklistBlock(anchor)),
              option('Code', () => canvas.insertCodeBlock(anchor)),
              option('YouTube embed', () async {
                final url = await _readUrl(context, 'YouTube URL');
                if (url != null && canvas.mounted) {
                  canvas.insertYoutubeBlock(anchor, url);
                }
              }),
              option('X / Twitter embed', () async {
                final url = await _readUrl(context, 'X / Twitter URL');
                if (url != null && canvas.mounted) {
                  canvas.insertTweetBlock(anchor, url);
                }
              }),
            ],
          ),
        );
      },
    );
    if (canvas.mounted && context.mounted) action?.call();
  }

  Future<String?> _readUrl(BuildContext context, String title) async {
    var text = '';
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          autofocus: true,
          keyboardType: TextInputType.url,
          onChanged: (value) => text = value.trim(),
          onSubmitted: (_) => Navigator.pop(ctx, text),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, text),
            child: const Text('Apply'),
          ),
        ],
      ),
    );
    return value == null || value.isEmpty ? null : value;
  }
}
