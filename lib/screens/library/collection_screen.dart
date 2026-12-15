import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../config/labels.dart';
import '../../models/entry.dart';
import '../../models/editor_block.dart';
import '../../models/document_metadata.dart';
import '../../models/literary_content.dart';
import '../../models/story.dart';
import '../../providers/app_state.dart';
import '../../providers/community_state.dart';
import '../../services/cloudflare_service.dart';
import '../../services/image_service.dart';
import '../../services/permission_service.dart';
import '../../theme/app_colors.dart';
import '../../theme/motion.dart';
import '../../widgets/staggered_entry.dart';
import '../story_cover.dart';
import '../community/community_panel.dart';
import '../editor/editor_screen.dart';
import '../editor/export_sheet.dart';
import '../entry_read/entry_content.dart';
import '../entry_read/entry_read_screen.dart';
import '../story/entry_card.dart';

// ─────────────────────────────────────────────────────────────────────────────
// COLLECTION SCREEN
// The pieces inside one collection. Opened from the Shelf. Collections are
// optional groupings, so this is a plain list with a title; a swipe to the
// right goes back.
// ─────────────────────────────────────────────────────────────────────────────

class CollectionScreen extends StatelessWidget {
  const CollectionScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final story = appState.activeStory;
    final dark = appState.isDarkMode;
    final bg = dark ? AppColors.black : AppColors.white;
    final textColor = AppColors.readableText(bg);
    final mutedColor = AppColors.readableMuted(bg);
    final accent = AppColors.accent.withValues(alpha: 1.0);
    final topPad = MediaQuery.of(context).padding.top;
    final botPad = MediaQuery.of(context).padding.bottom;

    // The collection may have been deleted while this screen was open.
    if (story == null) {
      return Scaffold(backgroundColor: bg, body: const SizedBox.shrink());
    }
    final entries = _orderedEntries(story, appState.currentEntries);
    final ordered =
        story.type.hasExplicitOrder ||
        (story.type == CollectionType.collection && story.manualOrder);
    final novel = story.type == CollectionType.novel;

    return GestureDetector(
      onHorizontalDragEnd: (d) {
        if ((d.primaryVelocity ?? 0) > 300) Navigator.of(context).pop();
      },
      child: Scaffold(
        backgroundColor: bg,
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => _writeHere(context, story),
          backgroundColor: accent,
          foregroundColor: AppColors.paper,
          elevation: 0,
          shape: Squircle.border(28),
          icon: const Icon(Icons.add_rounded),
          label: Text(
            novel ? 'Add chapter' : 'Write here',
            style: GoogleFonts.inter(fontWeight: FontWeight.w600),
          ),
        ),
        body: CustomScrollView(
          physics: const BouncingScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(child: SizedBox(height: topPad + 8)),

            // ── Back + options ────────────────────────────────────────
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 0),
                child: Row(
                  children: [
                    IconButton(
                      icon: Icon(Icons.chevron_left_rounded,
                          size: 30, color: mutedColor),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                    const Spacer(),
                    IconButton(
                      icon: Icon(Icons.more_horiz,
                          size: 22, color: mutedColor),
                      onPressed: () => _showOptions(context, story),
                    ),
                  ],
                ),
              ),
            ),

            // ── Title ─────────────────────────────────────────────────
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
                child: Column(
                  crossAxisAlignment: novel
                      ? CrossAxisAlignment.center
                      : CrossAxisAlignment.start,
                  children: [
                    if (novel && story.coverImage != null) ...[
                      StoryCoverWidget(
                        storyTitle: story.title,
                        imagePath: story.coverImage,
                        width: 132,
                        height: 176,
                        borderRadius: BorderRadius.zero,
                      ),
                      const SizedBox(height: 16),
                    ],
                    Text(
                      story.title,
                      textAlign: novel ? TextAlign.center : TextAlign.start,
                      style: GoogleFonts.crimsonPro(
                        fontSize: 38,
                        fontWeight: FontWeight.w700,
                        height: 1.1,
                        letterSpacing: -0.4,
                        color: textColor,
                      ),
                    ),
                    if (story.description.trim().isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        story.description,
                        style: GoogleFonts.crimsonPro(
                          fontSize: 17,
                          fontStyle: FontStyle.italic,
                          height: 1.4,
                          color: mutedColor,
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    Text(
                      novel
                          ? '${entries.length} ${entries.length == 1 ? 'chapter' : 'chapters'}'
                          : Labels.pieceCount(entries.length),
                      style: GoogleFonts.inter(
                          fontSize: 12, color: mutedColor.withValues(alpha: 0.8)),
                    ),
                    if (story.type == CollectionType.diary)
                      const Text('Private diary'),
                    if (entries.isNotEmpty)
                      Wrap(
                        spacing: 8,
                        children: [
                          if (novel)
                            TextButton(
                              onPressed: () => _edit(
                                context,
                                entries.reduce(
                                  (a, b) =>
                                      a.updatedAt.isAfter(b.updatedAt) ? a : b,
                                ),
                              ),
                              child: const Text('Continue writing'),
                            ),
                          TextButton(
                            onPressed: () =>
                                _readCollection(context, story, entries),
                            child: const Text('Read complete work'),
                          ),
                          if (appState.isSanctuaryEnabled)
                            TextButton(
                              onPressed: () =>
                                  _publishCollection(context, story, entries),
                              child: const Text('Publish collection'),
                            ),
                        ],
                      ),
                    if (novel && entries.isNotEmpty)
                      const Text('TABLE OF CONTENTS'),
                  ],
                ),
              ),
            ),

            const SliverToBoxAdapter(child: SizedBox(height: 20)),

            if (entries.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 40, 24, 0),
                  child: Text(
                    'Nothing in here yet.',
                    style: GoogleFonts.crimsonPro(
                      fontSize: 20,
                      fontStyle: FontStyle.italic,
                      color: mutedColor,
                    ),
                  ),
                ),
              )
            else if (ordered)
              SliverReorderableList(
                itemCount: entries.length,
                itemBuilder: (context, index) {
                  final entry = entries[index];
                  return ListTile(
                    key: ValueKey(entry.id),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                    leading: Text('${index + 1}'),
                    title: Text(entry.displayTitle),
                    trailing: ReorderableDragStartListener(
                      index: index,
                      child: const SizedBox(
                        width: 48,
                        height: 48,
                        child: Icon(
                          Icons.drag_handle,
                          semanticLabel: 'Reorder piece',
                        ),
                      ),
                    ),
                    onTap: () => _open(context, entry),
                    onLongPress: () => _edit(context, entry),
                  );
                },
                onReorder: (oldIndex, newIndex) async {
                  final items = List<Entry>.of(entries);
                  if (newIndex > oldIndex) newIndex--;
                  items.insert(newIndex, items.removeAt(oldIndex));
                  try {
                    await appState.reorderCollection(story, items);
                  } catch (_) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Could not save the new order.'),
                        ),
                      );
                    }
                  }
                },
              )
            else
              SliverList(
                delegate: SliverChildBuilderDelegate(
                  (context, i) => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (story.type.isChronological &&
                          (i == 0 ||
                              _month(entries[i - 1]) != _month(entries[i])))
                        Padding(
                          padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
                          child: Text(_month(entries[i])),
                        ),
                      StaggeredEntry(
                        delay: Duration(milliseconds: (i < 8 ? i : 8) * 45),
                        child: EntryCard(
                          entry: entries[i],
                          index: i,
                          onTap: () => _open(context, entries[i]),
                        ),
                      ),
                    ],
                  ),
                  childCount: entries.length,
                ),
              ),

            SliverToBoxAdapter(child: SizedBox(height: botPad + 120)),
          ],
        ),
      ),
    );
  }

  Future<void> _publishCollection(
    BuildContext context,
    Story story,
    List<Entry> entries,
  ) async {
    final containsDiary =
        story.type == CollectionType.diary ||
        entries.any((entry) => entry.document.form == LiteraryForm.diary);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Publish the complete collection?'),
        content: Text(
          containsDiary
              ? 'This will share a public copy that includes private diary entries.'
              : 'This will share a public copy of every piece in the current order.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Review publication'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    if (!CloudflareService.instance.isAuthenticated) {
      final signedIn = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        builder: (ctx) => AuthSheet(onSuccess: () => Navigator.pop(ctx, true)),
      );
      if (signedIn != true || !context.mounted) return;
    }
    final blocks = <EditorBlock>[
      for (final entry in entries) ...[
        if (entry.title.trim().isNotEmpty)
          TextBlock(
            id: '${entry.id}:chapter-title',
            type: BlockType.chapter,
            text: entry.title,
          ),
        for (final block in _collectionBlocks(entry))
          EditorBlock.fromMap({
            ...block.toMap(),
            'id': '${entry.id}/${block.id}',
          }),
        DividerBlock(
          id: '${entry.id}:chapter-break',
          type: BlockType.pageBreak,
        ),
      ],
    ]..removeLast();
    final form = switch (story.type) {
      CollectionType.novel => LiteraryForm.novel,
      CollectionType.journal => LiteraryForm.journal,
      CollectionType.diary => LiteraryForm.diary,
      _ => LiteraryForm.freeform,
    };
    final snapshot = Entry(
      id: story.id,
      title: story.title,
      content: literaryPlainText(blocks),
      blocksJson: serializeBlocks(blocks),
      createdAt: story.createdAt,
      headerImage: story.coverImage,
      document: DocumentMetadata(form: form),
    );
    final review =
        await showModalBottomSheet<
          ({bool anonymous, String? name, String? topic})
        >(
          context: context,
          isScrollControlled: true,
          builder: (ctx) => PublishSheet(
            entries: [snapshot],
            initialEntry: snapshot,
            onPublish: (_, anonymous, name, topic) => Navigator.pop(ctx, (
              anonymous: anonymous,
              name: name,
              topic: topic,
            )),
          ),
        );
    if (review == null || !context.mounted) return;
    final success = await context.read<CommunityState>().publishEntry(
      entry: snapshot,
      isAnonymous: review.anonymous,
      displayName: review.name,
      category: review.topic,
    );
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            success
                ? 'Collection published.'
                : 'Could not publish the collection.',
          ),
        ),
      );
    }
  }

  List<EditorBlock> _collectionBlocks(Entry entry) {
    final structured = deserializeBlocks(entry.blocksJson ?? '');
    final blocks = structured.isEmpty ? blocksFromLegacy(entry) : structured;
    if (entry.document.form != LiteraryForm.poetry) return blocks;
    return [
      for (final block in blocks)
        if (block is TextBlock && block.type == BlockType.text)
          block.copyWith(type: BlockType.stanza)
        else
          block,
    ];
  }

  DateTime _date(Entry entry) => entry.document.entryDate ?? entry.createdAt;
  String _month(Entry entry) => DateFormat.yMMMM().format(_date(entry));

  List<Entry> _orderedEntries(Story story, List<Entry> entries) {
    return List<Entry>.of(entries)..sort((a, b) {
      if (story.type.isChronological) return _date(a).compareTo(_date(b));
      if (story.type.hasExplicitOrder ||
          (story.type == CollectionType.collection && story.manualOrder)) {
        final order = (a.document.position ?? -1).compareTo(
          b.document.position ?? -1,
        );
        if (order != 0) return order;
        final created = a.createdAt.compareTo(b.createdAt);
        return created == 0 ? a.id.compareTo(b.id) : created;
      }
      return b.updatedAt.compareTo(a.updatedAt);
    });
  }

  void _edit(BuildContext context, Entry entry) {
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => EditorScreen(entry: entry)));
  }

  void _readCollection(BuildContext context, Story story, List<Entry> entries) {
    Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) => _CompleteWorkReader(story: story, entries: entries),
    ));
  }

  void _open(BuildContext context, Entry entry) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => EntryReadScreen(entry: entry)),
    );
  }

  Future<void> _writeHere(BuildContext context, Story story) async {
    final appState = context.read<AppState>();
    final navigator = Navigator.of(context);
    try {
      final entry = await appState.createEntry(storyId: story.id);
      await navigator.push<Entry>(
        MaterialPageRoute(builder: (_) => EditorScreen(entry: entry)),
      );
      await appState.refreshEntries();
    } catch (e) {
      debugPrint('[CollectionScreen] write here failed: $e');
    }
  }

  void _showOptions(BuildContext context, Story story) {
    final appState = context.read<AppState>();
    final dark = appState.isDarkMode;
    final bg = dark ? AppColors.black : AppColors.white;
    final textColor = AppColors.readableText(bg);
    final mutedColor = AppColors.readableMuted(bg);

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: bg,
      shape: const RoundedSuperellipseBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            ListTile(
              title: const Text('Collection type'),
              subtitle: Text(story.type.label),
              onTap: () {
                Navigator.pop(ctx);
                _pickType(context, story, appState);
              },
            ),
            if (story.type == CollectionType.collection)
              SwitchListTile(
                title: const Text('Manual ordering'),
                subtitle: Text(
                  story.manualOrder
                      ? 'Drag pieces to reorder'
                      : 'Last edited first',
                ),
                value: story.manualOrder,
                onChanged: (value) async {
                  Navigator.pop(ctx);
                  await appState.updateStory(
                    story.copyWith(manualOrder: value),
                  );
                },
              ),
            ListTile(
              leading: Icon(Icons.edit_outlined, color: mutedColor),
              title: Text('Rename',
                  style: GoogleFonts.inter(fontSize: 15, color: textColor)),
              onTap: () {
                Navigator.pop(ctx);
                _showRename(context, story, appState);
              },
            ),
            ListTile(
              leading: Icon(Icons.image_outlined, color: mutedColor),
              title: Text(
                story.coverImage != null ? 'Change cover' : 'Add cover image',
                style: GoogleFonts.inter(fontSize: 15, color: textColor),
              ),
              onTap: () {
                Navigator.pop(ctx);
                _changeCover(context, story, appState);
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Future<void> _pickType(
    BuildContext context,
    Story story,
    AppState app,
  ) async {
    final type = await showModalBottomSheet<CollectionType>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final type in CollectionType.values)
              ListTile(
                title: Text(type.label),
                selected: type == story.type,
                onTap: () => Navigator.pop(ctx, type),
              ),
          ],
        ),
      ),
    );
    if (type != null && context.mounted) {
      await app.updateStory(story.copyWith(type: type));
    }
  }

  void _showRename(BuildContext context, Story story, AppState appState) {
    final titleCtrl = TextEditingController(text: story.title);
    final descCtrl = TextEditingController(text: story.description);
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Edit collection',
            style: GoogleFonts.crimsonPro(
                fontSize: 22, fontWeight: FontWeight.w700)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
                controller: titleCtrl,
                autofocus: true,
                decoration: const InputDecoration(hintText: 'Name')),
            const SizedBox(height: 12),
            TextField(
                controller: descCtrl,
                decoration:
                    const InputDecoration(hintText: 'Description (optional)')),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(
            onPressed: () {
              final t = titleCtrl.text.trim();
              if (t.isNotEmpty) {
                appState.updateStory(story.copyWith(
                    title: t, description: descCtrl.text.trim()));
              }
              Navigator.pop(ctx);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  Future<void> _changeCover(
      BuildContext context, Story story, AppState appState) async {
    final ok = await PermissionService.instance.ensurePhotos(context);
    if (!ok || !context.mounted) return;
    final path = await ImageService.instance.pickAndSave(
      context: context,
      allowCrop: true,
      cropAspectRatioX: 3,
      cropAspectRatioY: 2,
    );
    if (path != null) appState.updateStory(story.copyWith(coverImage: path));
  }
}

class _CompleteWorkReader extends StatefulWidget {
  const _CompleteWorkReader({required this.story, required this.entries});

  final Story story;
  final List<Entry> entries;

  @override
  State<_CompleteWorkReader> createState() => _CompleteWorkReaderState();
}

class _CompleteWorkReaderState extends State<_CompleteWorkReader> {
  final _scroll = ScrollController();
  late final _anchors = List.generate(widget.entries.length, (_) => GlobalKey());
  double _progress = 0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_updateProgress);
  }

  void _updateProgress() {
    final extent = _scroll.position.maxScrollExtent;
    final progress = extent > 0 ? (_scroll.offset / extent).clamp(0.0, 1.0) : 1.0;
    if ((progress - _progress).abs() >= 0.01 || progress == 1 && _progress != 1) {
      setState(() => _progress = progress);
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = context.watch<AppState>().isDarkMode;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.story.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(2),
          child: LinearProgressIndicator(
            minHeight: 2,
            value: _progress,
            semanticsLabel: 'Reading progress',
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.ios_share_outlined),
            tooltip: 'Export collection',
            onPressed: () => ExportSheet.showCollection(
              context, widget.story.title, widget.entries, dark,
            ),
          ),
          PopupMenuButton<int>(
            tooltip: 'Table of contents',
            icon: const Icon(Icons.list),
            onSelected: (index) {
              final target = _anchors[index].currentContext;
              if (target != null) Scrollable.ensureVisible(target);
            },
            itemBuilder: (_) => [
              for (final (index, entry) in widget.entries.indexed)
                PopupMenuItem(value: index, child: Text(entry.displayTitle)),
            ],
          ),
        ],
      ),
      body: SingleChildScrollView(
        controller: _scroll,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (index, entry) in widget.entries.indexed) ...[
              if (index > 0) const Divider(),
              EntryContent(key: _anchors[index], entry: entry, isDark: dark),
            ],
          ],
        ),
      ),
    );
  }
}
