import 'package:flutter/material.dart';

import '../../models/entry.dart';
import '../../models/published_entry.dart';
import '../../services/export_service.dart';
import '../../theme/tokens.dart';
import '../../widgets/share/share_sheet.dart';

class ExportSheet extends StatefulWidget {
  const ExportSheet({
    super.key,
    required this.entries,
    required this.title,
    required this.isDark,
    this.collection = false,
    this.published = false,
  });

  final List<Entry> entries;
  final String title;
  final bool isDark;
  final bool collection;
  final bool published;

  static Future<void> show(
    BuildContext context,
    Entry entry,
    bool isDark, {
    bool published = false,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => ExportSheet(
        entries: [entry],
        title: entry.displayTitle,
        isDark: isDark,
        published: published,
      ),
    );
  }

  static Future<void> showCollection(
    BuildContext context,
    String title,
    List<Entry> entries,
    bool isDark,
  ) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => ExportSheet(
        entries: entries,
        title: title,
        isDark: isDark,
        collection: true,
      ),
    );
  }

  @override
  State<ExportSheet> createState() => _ExportSheetState();
}

class _ExportSheetState extends State<ExportSheet> {
  bool _exporting = false;

  Future<void> _export(String format, Future<void> Function() action) async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      await action();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Could not export $format.')));
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  void _shareImage() {
    final entry = widget.entries.single;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => SanctuaryShareSheet(
        entry: PublishedEntry(
          id: entry.id,
          userId: '',
          title: entry.displayTitle,
          content: entry.content,
          blocksJson: entry.blocksJson,
          headerImage: entry.headerImage,
          headerImageRatio: entry.headerImageRatio,
          createdAt: entry.createdAt,
          literaryForm: entry.document.form,
          isOwner: true,
        ),
        isDark: widget.isDark,
        published: widget.published,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final service = ExportService.instance;
    return SafeArea(
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.symmetric(vertical: Tokens.space16),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: Tokens.screenMargin,
            ),
            child: Text(
              'Share / Export',
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
          if (!widget.collection)
            ListTile(
              leading: const Icon(Icons.image_outlined),
              title: const Text('Share image'),
              onTap: _exporting ? null : _shareImage,
            ),
          ListTile(
            leading: const Icon(Icons.picture_as_pdf_outlined),
            title: const Text('PDF'),
            onTap: _exporting
                ? null
                : () => _export(
                    'PDF',
                    () => service.exportPdf(
                      widget.entries,
                      title: widget.title,
                      collection: widget.collection,
                    ),
                  ),
          ),
          ListTile(
            leading: const Icon(Icons.text_snippet_outlined),
            title: const Text('Plain text'),
            onTap: _exporting
                ? null
                : () => _export(
                    'TXT',
                    () => service.exportText(
                      widget.entries,
                      title: widget.title,
                      collection: widget.collection,
                    ),
                  ),
          ),
          ListTile(
            leading: const Icon(Icons.code),
            title: const Text('Markdown'),
            onTap: _exporting
                ? null
                : () => _export(
                    'Markdown',
                    () => service.exportText(
                      widget.entries,
                      title: widget.title,
                      collection: widget.collection,
                      markdown: true,
                    ),
                  ),
          ),
          if (widget.collection)
            ListTile(
              leading: const Icon(Icons.menu_book_outlined),
              title: const Text('EPUB'),
              onTap: _exporting
                  ? null
                  : () => _export(
                      'EPUB',
                      () => service.exportEpub(
                        widget.entries,
                        title: widget.title,
                      ),
                    ),
            ),
          if (_exporting) const LinearProgressIndicator(),
        ],
      ),
    );
  }
}
