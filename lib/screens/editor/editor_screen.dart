import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import '../../config/labels.dart';
import '../community/community_panel.dart';
import '../../models/editor_block.dart';
import '../../models/document_metadata.dart';
import '../../models/literary_content.dart';
import '../../models/entry.dart';
import '../../models/entry_version.dart';
import '../../providers/app_state.dart';
import '../../providers/editor_state.dart';
import '../../providers/palette_state.dart';
import '../../providers/community_state.dart';
import '../../services/cloudflare_service.dart';
import '../../data/version_dao.dart';
import '../../data/entry_dao.dart';
import '../../theme/app_colors.dart';
import '../../theme/tokens.dart';
import '../entry_read/entry_content.dart';
import '../entry_read/entry_header_image.dart';
import '../entry_read/delete_piece_dialog.dart';
import 'editor_header_image.dart';
import 'editor_title_field.dart';
import 'editor_canvas.dart';
import 'wysiwyg_toolbar.dart';
import 'version_history_screen.dart';
import 'export_sheet.dart';

// ─────────────────────────────────────────────────────────────────────────────
// EDITOR SCREEN — Block-based WYSIWYG
// Images are standalone blocks — no U+FFFC bugs possible.
// All formatting is WYSIWYG via RichEditorController per text block.
// ─────────────────────────────────────────────────────────────────────────────

class EditorScreen extends StatelessWidget {
  final Entry entry;

  const EditorScreen({super.key, required this.entry});

  @override
  Widget build(BuildContext context) => ChangeNotifierProvider(
    create: (_) => EditorState(),
    child: _EditorPage(entry: entry),
  );
}

class _EditorPage extends StatefulWidget {
  const _EditorPage({required this.entry});

  final Entry entry;

  @override
  State<_EditorPage> createState() => _EditorScreenState();
}

class _EditorScreenState extends State<_EditorPage>
    with WidgetsBindingObserver {
  late Entry _entry;
  late TextEditingController _titleController;
  late List<EditorBlock> _blocks;
  final GlobalKey<EditorCanvasState> _canvasKey = GlobalKey();
  bool _isPublished = false;
  bool _updatingSanctuary = false;
  bool _bodyChanged = false;
  bool _changedInSession = false;
  bool _leaving = false;
  String? _unreadableOriginal;
  Future<void> _saveTail = Future.value();

  bool get _isReflectionEntry =>
      _blocks.isNotEmpty && _blocks.first is ReflectionHeaderBlock;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _entry = widget.entry;
    _isPublished = _entry.hasKnownPublication;
    _titleController = TextEditingController(text: _entry.title);

    // Initialise blocks from blocksJson or migrate from legacy content
    if (_entry.blocksJson != null && _entry.blocksJson!.isNotEmpty) {
      _blocks = deserializeBlocks(_entry.blocksJson!);
      if (_blocks.isEmpty) _unreadableOriginal = _entry.blocksJson;
    } else {
      _blocks = blocksFromLegacy(_entry);
    }
    if (_blocks.isEmpty) _blocks = blocksFromLegacy(_entry);

    final editorState = context.read<EditorState>();
    editorState.onAutoSave = _autoSave;
    editorState.startWith(plainTextFromBlocks(_blocks));
    _checkIfPublished();
    // Force rebuild after first frame so _canvasKey.currentState is populated
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_entry.title.isEmpty &&
          _entry.content.isEmpty &&
          _entry.blocksJson == null &&
          !_entry.hasImages) {
        _canvasKey.currentState?.focusBody();
      }
      setState(() {});
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _titleController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      unawaited(context.read<EditorState>().flushSave());
    }
  }

  // ── Save ───────────────────────────────────────────────────────────────────

  String _snapshotMetadata(Entry entry) => jsonEncode({
    'documentMetadata': entry.document.encode(),
    'textAlignment': entry.textAlignment,
    'headerImage': entry.headerImage,
    'headerImageRatio': entry.headerImageRatio,
  });

  Future<void> _performSave() async {
    if (!mounted) return;
    final appState = context.read<AppState>();
    final editorState = context.read<EditorState>();
    final savedChange = editorState.change;
    final title = _titleController.text;
    final content = _bodyChanged ? literaryPlainText(_blocks) : _entry.content;
    final blocksJson =
        _bodyChanged ? serializeBlocks(_blocks) : _entry.blocksJson;
    Entry? snapshot;
    Future<void> persist() async {
      if (!mounted) return;
      // Build from the latest in-memory entry so metadata changes made while
      // an earlier save was queued are kept, and advance revision only here
      // so a failed write never leaves the in-memory revision ahead.
      snapshot = _entry.copyWith(
        title: title,
        content: content,
        blocksJson: blocksJson,
        document: _entry.document.nextRevision(),
      );
      final original = _unreadableOriginal;
      if (_bodyChanged && original != null) {
        await VersionDao.instance.saveVersion(
          EntryVersion(
            entryId: widget.entry.id,
            title: widget.entry.title,
            blocksJson: original,
            timeSpentSeconds: widget.entry.timeSpentSeconds,
            label: 'Original document data',
            metadataJson: _snapshotMetadata(_entry),
          ),
        );
        _unreadableOriginal = null;
      }
      await appState.saveEntry(snapshot!);
      _entry = snapshot!;
    }

    final pending = _saveTail.then(
      (_) => persist(),
      onError: (Object _, StackTrace __) => persist(),
    );
    _saveTail = pending;
    await pending;
    if (mounted) editorState.markSaved(savedChange);
  }

  Future<void> _autoSave() async {
    try {
      await _performSave();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not save your changes.')),
      );
    }
  }

  void _scheduleSave() {
    _changedInSession = true;
    context.read<EditorState>().onContentChanged(plainTextFromBlocks(_blocks));
  }

  // ── Auto-save with version snapshot ───────────────────────────────────────

  Future<void> _saveWithVersion() async {
    if (!_changedInSession) return;
    final recoveryBlocks = serializeBlocks(_blocks);
    final title = _titleController.text;
    if (context.read<EditorState>().hasUnsavedChanges) {
      await _performSave();
    } else {
      await _saveTail;
    }
    // Save a version snapshot (content + document metadata + cover)
    final version = EntryVersion(
      entryId: _entry.id,
      title: title,
      blocksJson: recoveryBlocks,
      timeSpentSeconds: _entry.timeSpentSeconds,
      metadataJson: _snapshotMetadata(_entry),
    );
    await VersionDao.instance.saveVersion(version);
  }

  // ── Sanctuary sync ─────────────────────────────────────────────────────────

  Future<void> _checkIfPublished() async {
    if (!CloudflareService.instance.isAuthenticated) return;
    final pub = await CloudflareService.instance.getPublishedEntry(_entry.id);
    if (mounted && pub?.isOwner == true) setState(() => _isPublished = true);
  }

  Future<void> _reviewPublication() async {
    if (_updatingSanctuary || _isPublished || _isReflectionEntry) return;
    if (_titleController.text.trim().isEmpty &&
        _blocks.every((b) => b is TextBlock && b.text.trim().isEmpty)) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Write something before publishing.')));
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _updatingSanctuary = true);
    try {
      await _performSave();
      if (!mounted) return;
      if (!CloudflareService.instance.isAuthenticated) {
        final signedIn = await showModalBottomSheet<bool>(
          context: context,
          isScrollControlled: true,
          backgroundColor: Colors.transparent,
          builder: (sheet) =>
              AuthSheet(onSuccess: () => Navigator.pop(sheet, true)),
        );
        if (!mounted || signedIn != true) return;
        await context.read<CommunityState>().loadProfile();
      }
      if (!mounted || _isPublished) return;
      final community = context.read<CommunityState>();
      final review = await showModalBottomSheet<
          ({bool anonymous, String? name, String? topic})>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (sheet) => PublishSheet(
            entries: [_entry],
            initialEntry: _entry,
            onPublish: (_, anonymous, name, category) => Navigator.pop(
                sheet, (anonymous: anonymous, name: name, topic: category))),
      );
      if (!mounted || review == null) return;
      final ok = await community.publishEntry(
          entry: _entry,
          isAnonymous: review.anonymous,
          displayName: review.name,
          category: review.topic);
      if (!mounted) return;
      if (ok) setState(() => _isPublished = true);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(ok
              ? 'Published to Read.'
              : 'Could not publish. Your draft is saved.')));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Could not publish. Please try again.')));
      }
    } finally {
      if (mounted) setState(() => _updatingSanctuary = false);
    }
  }

  Future<void> _updateSanctuary() async {
    if (_updatingSanctuary) return;
    setState(() => _updatingSanctuary = true);
    try {
      await _performSave();
      final snapshot = _entry;
      final existing = await CloudflareService.instance.getPublishedEntry(
        snapshot.id,
      );
      if (existing != null && existing.isOwner) {
        await CloudflareService.instance.publishEntry(
          entry: snapshot,
          isAnonymous: existing.isAnonymous,
          displayName: existing.displayName,
          category: existing.category,
          profileImageUrl: existing.authorImageUrl,
        );
        await EntryDao.instance.setPublishedRevision(
          snapshot.id,
          snapshot.document.revision,
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Updated ✓')),
          );
          context.read<CommunityState>().loadFeed(refresh: true);
        }
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not load the public copy to sync.'),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not sync this revision.')),
        );
      }
    } finally {
      if (mounted) setState(() => _updatingSanctuary = false);
    }
  }

  // ── Back ───────────────────────────────────────────────────────────────────

  Future<void> _handleBack() async {
    if (_leaving) return;
    _leaving = true;
    try {
      await _leaveEditor();
    } finally {
      _leaving = false;
    }
  }

  Future<void> _leaveEditor() async {
    final editorState = context.read<EditorState>();

    // Check if entry is empty (no title and no content)
    final isEmpty = _titleController.text.trim().isEmpty &&
        (_blocks.isEmpty ||
            _blocks.every((b) => b is TextBlock && b.text.trim().isEmpty));

    // Reflection: ask to publish/keep-private/discard, or silently sync if
    // the user already chose Private up front (no need to ask again).
    if (_isReflectionEntry && !isEmpty && mounted) {
      if (_entry.moodColor == 'reflection_draft') {
        final choice = await showDialog<String>(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => AlertDialog(
            title: const Text('Leave this reply?'),
            content: const Text(
                'Publish it, keep it private, or discard it?\n\n'
                'Note: even a private reply can be read by the author of '
                'the piece you wrote back to. They just can\'t edit or delete it.'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, 'discard'),
                child:
                    Text('Discard', style: TextStyle(color: AppColors.danger)),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, 'private'),
                child: const Text('Keep Private'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, 'publish'),
                child:
                    Text('Publish', style: TextStyle(color: AppColors.accent)),
              ),
            ],
          ),
        );
        if (!mounted || choice == null) return;
        if (choice == 'publish') {
          await _runWithBlockingLoader(_submitReflectionToSanctuary);
          return;
        } else if (choice == 'discard') {
          try {
            await context.read<AppState>().deleteEntry(_entry.id);
          } catch (e) {
            debugPrint('[editor_screen] $e');
          }
          editorState.reset();
          if (mounted) Navigator.of(context).pop(null);
          return;
        } else {
          // The author explicitly chose to send it as a private reply.
          _entry = _entry.copyWith(moodColor: 'reflection_private');
          await _runWithBlockingLoader(_submitReflectionPrivately);
        }
      }
    }

    if (isEmpty &&
        widget.entry.title.isEmpty &&
        widget.entry.content.isEmpty &&
        !widget.entry.hasImages &&
        !widget.entry.hasHeaderImage &&
        (widget.entry.blocksJson?.isEmpty ?? true) &&
        !_entry.hasHeaderImage &&
        _entry.document.form == LiteraryForm.freeform &&
        _entry.document.entryDate == null) {
      if (!mounted) return;
      // Discard the empty piece instead of saving it (and keep it out of
      // the bin: nothing was written).
      try {
        await context.read<AppState>().discardEmptyEntry(_entry.id);
      } catch (e) {
        debugPrint('[EditorScreen] Discard empty entry failed: $e');
      }
      editorState.reset();
      if (mounted) Navigator.of(context).pop(null);
      return;
    }

    try {
      await _saveWithVersion();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not save. Try again before leaving.'),
        ),
      );
      return;
    }

    editorState.reset();
    if (mounted) Navigator.of(context).pop(_entry);
  }

  /// Blocks the screen with a non-dismissible spinner for the duration of
  /// [action] — prevents double-submitting Publish/Keep Private, and gives
  /// visible feedback instead of a silent few-second wait.
  Future<void> _runWithBlockingLoader(Future<void> Function() action) async {
    if (!mounted) return;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => Center(
        child: CircularProgressIndicator(color: AppColors.accent),
      ),
    );
    try {
      await action();
    } finally {
      if (mounted) Navigator.of(context, rootNavigator: true).pop();
    }
  }

  // ── Header image ───────────────────────────────────────────────────────────

  void _onHeaderImageChanged((String?, String?) result) {
    if (!mounted) return;
    final (path, ratio) = result;
    setState(() {
      _entry = path == null
          ? _entry.copyWith(clearHeaderImage: true)
          : _entry.copyWith(headerImage: path, headerImageRatio: ratio);
    });
    _scheduleSave();
  }

  // ── Block changes ──────────────────────────────────────────────────────────

  void _onBlocksChanged(List<EditorBlock> blocks) {
    _blocks = blocks;
    _bodyChanged = true;
    // Update text alignment from canvas
    final canvasState = _canvasKey.currentState;
    if (canvasState != null) {
      _entry = _entry.copyWith(textAlignment: canvasState.textAlignment);
    }
    // Trigger EditorState auto-save debounce
    _scheduleSave();
  }

  // ── Version history ────────────────────────────────────────────────────────

  void _openVersionHistory() {
    final dark = context.read<AppState>().isDarkMode;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => VersionHistoryScreen(
          entryId: _entry.id,
          isDark: dark,
          onRestore: (version) {
            final blocks = deserializeBlocks(version.blocksJson);
            if (blocks.isEmpty) return;
            _titleController.text = version.title;
            _blocks = blocks;
            if (version.metadataJson != null) {
              try {
                final meta =
                    jsonDecode(version.metadataJson!) as Map<String, dynamic>;
                final rawDoc = meta['documentMetadata'];
                final doc = rawDoc is String
                    ? DocumentMetadata.decode(rawDoc)
                    : _entry.document;
                _entry = _entry.copyWith(
                  document: doc,
                  textAlignment: meta['textAlignment'] as String? ??
                      _entry.textAlignment,
                  headerImage: meta['headerImage'] as String?,
                  headerImageRatio: meta['headerImageRatio'] as String?,
                  clearHeaderImage: meta['headerImage'] == null,
                );
              } catch (_) {
                // Keep current metadata if a legacy snapshot has none.
              }
            }
            _canvasKey.currentState?.restoreBlocks(blocks);
            _bodyChanged = true;
            setState(() {});
            _scheduleSave();
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(const SnackBar(content: Text('Version restored.')));
          },
        ),
      ),
    );
  }

  void _showPreview() {
    final dark = context.read<AppState>().isDarkMode;
    final preview = _entry.copyWith(
      title: _titleController.text,
      blocksJson: serializeBlocks(_blocks),
    );
    final form = preview.document.form;
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(title: const Text('Preview')),
          body: SingleChildScrollView(
            child: Column(
              children: [
                if (preview.hasHeaderImage &&
                    form != LiteraryForm.article &&
                    form != LiteraryForm.essay)
                  EntryHeaderImage(
                    path: preview.headerImage!,
                    ratio: preview.headerImageRatio,
                    backgroundColor: AppColors.paper,
                  ),
                EntryContent(entry: preview, isDark: dark),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _duplicate() async {
    final appState = context.read<AppState>();
    await appState.duplicateEntry(
      _entry.copyWith(
        title: _titleController.text,
        content: _bodyChanged ? literaryPlainText(_blocks) : _entry.content,
        blocksJson: _bodyChanged ? serializeBlocks(_blocks) : _entry.blocksJson,
      ),
    );
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Piece duplicated.')));
    }
  }

  // ── Export options sheet ───────────────────────────────────────────────────

  Future<void> _exportAsImage() async {
    if (!mounted) return;
    // Flush pending autosave so blocksJson is current before export
    try {
      await _performSave();
    } catch (e) {
      debugPrint('[editor_screen] $e');
    }
    if (!mounted) return;
    final dark = context.read<AppState>().isDarkMode;
    await ExportSheet.show(context, _entry, dark, published: _isPublished);
  }

  // ── Reflection: Submit privately (writer + origin author only) ────────────
  Future<void> _submitReflectionPrivately() async {
    if (!CloudflareService.instance.isAuthenticated) return;
    await _performSave();
    if (!mounted) return;
    if (_blocks.isEmpty || _blocks.first is! ReflectionHeaderBlock) return;
    final headerBlock = _blocks.first as ReflectionHeaderBlock;
    final communityState = context.read<CommunityState>();
    final map = <String, dynamic>{
      'id': _entry.id,
      'origin_entry_id': headerBlock.originEntryId,
      'inspiration_id': headerBlock.inspirationId,
      'user_id': CloudflareService.instance.userId,
      'origin_author_id': headerBlock.originAuthorId,
      'title': _titleController.text.trim(),
      'content': _entry.content,
      'blocks_json': serializeBlocks(_blocks),
      'is_private': true,
      'is_anonymous': false,
      'display_name': communityState.profileDisplayName,
      'header_image': _entry.headerImage,
      'header_image_ratio': _entry.headerImageRatio,
      'category': null,
      'profile_image_url': communityState.profileImageUrl,
      'clap_count': 0,
      'reply_count': 0,
      'origin_title': headerBlock.originTitle,
      'origin_author': headerBlock.originAuthor,
      'origin_excerpt': headerBlock.originExcerpt,
      'origin_header_image': headerBlock.originHeaderImage,
      'inspiration_author': headerBlock.inspirationAuthor,
      'inspiration_title': headerBlock.inspirationTitle,
    };
    await communityState.submitWriteBackMap(map);
  }

  // ── Reflection: Submit to Sanctuary ───────────────────────────────────────
  Future<void> _submitReflectionToSanctuary() async {
    if (!CloudflareService.instance.isAuthenticated) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Sign in to publish.')),
      );
      return;
    }
    await _performSave();
    if (!mounted) return;
    final headerBlock = _blocks.first as ReflectionHeaderBlock;
    final communityState = context.read<CommunityState>();
    final appState = context.read<AppState>();
    final email = CloudflareService.instance.userEmail;
    final displayName =
        communityState.profileDisplayName ?? email?.split('@').first;

    // Inherit category from the original published entry
    String? originCategory;
    try {
      final orig = await CloudflareService.instance
          .getPublishedEntry(headerBlock.originEntryId);
      originCategory = orig?.category;
    } catch (e) {
      debugPrint('[editor_screen] $e');
    }

    final map = <String, dynamic>{
      'id': _entry.id,
      'origin_entry_id': headerBlock.originEntryId,
      'inspiration_id': headerBlock.inspirationId,
      'user_id': CloudflareService.instance.userId,
      'origin_author_id': headerBlock.originAuthorId,
      'title': _titleController.text.trim(),
      'content': _entry.content,
      'blocks_json': serializeBlocks(_blocks),
      'is_private': false,
      'is_anonymous': false,
      'display_name': displayName,
      'header_image': _entry.headerImage,
      'header_image_ratio': _entry.headerImageRatio,
      'category': originCategory,
      'profile_image_url': communityState.profileImageUrl,
      'clap_count': 0,
      'reply_count': 0,
      'origin_title': headerBlock.originTitle,
      'origin_author': headerBlock.originAuthor,
      'origin_excerpt': headerBlock.originExcerpt,
      'origin_header_image': headerBlock.originHeaderImage,
      'inspiration_author': headerBlock.inspirationAuthor,
      'inspiration_title': headerBlock.inspirationTitle,
    };

    final ok = await communityState.submitWriteBackMap(map);
    if (!mounted) return;
    if (ok) {
      final published = _entry.copyWith(moodColor: 'reflection');
      await appState.saveEntry(published);
      if (!mounted) return;
      setState(() => _entry = published);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Reply published ✓')),
      );
      communityState.loadFeed(refresh: true);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Failed to publish. Check your connection.')),
      );
    }
  }

  // ── Build ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final dark = appState.isDarkMode;
    final fontName = appState.preferredFont;
    final bg = context.watch<PaletteState>().backgroundFor(dark);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (!didPop) await _handleBack();
      },
      child: Scaffold(
        backgroundColor: bg,
        body: Stack(
          clipBehavior: Clip.none,
          children: [
            Column(
              children: [
                // App bar
                _EditorBar(
                  entry: _entry,
                  isDark: dark,
                  onBack: _handleBack,
                  onHistory: _openVersionHistory,
                  onEntryChanged: (e) {
                    setState(() => _entry = e);
                    _scheduleSave();
                  },
                  onPreview: _showPreview,
                  onDuplicate: _duplicate,
                  onImageExport: _exportAsImage,
                  onPublish: appState.isSanctuaryEnabled &&
                          !_isReflectionEntry &&
                          !_isPublished
                      ? _reviewPublication
                      : null,
                  isPublished: _isPublished,
                  updatingSanctuary: _updatingSanctuary,
                  onUpdateSanctuary: _updateSanctuary,
                  isReflectionEntry: _isReflectionEntry,
                  onSubmitReflection: _isReflectionEntry
                      ? _submitReflectionToSanctuary
                      : null,
                  onSendPrivateReply: _isReflectionEntry
                      ? () => _runWithBlockingLoader(_submitReflectionPrivately)
                      : null,
                ),

                // Scrollable content
                Expanded(
                  child: SingleChildScrollView(
                    physics: const ClampingScrollPhysics(),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Cover image: only shown once one has been added
                        // (Add cover image lives in the overflow menu).
                        if (_entry.hasHeaderImage)
                          EditorHeaderImage(
                            currentPath: _entry.headerImage,
                            currentRatio: '16:9',
                            onImageChanged: _onHeaderImageChanged,
                          ),

                        // Title + date
                        Padding(
                          padding: EdgeInsets.fromLTRB(
                            Tokens.screenMargin,
                            _entry.hasHeaderImage
                                ? Tokens.space24
                                : Tokens.space32,
                            Tokens.screenMargin,
                            0,
                          ),
                          child: EditorTitleField(
                            controller: _titleController,
                            entry: _entry,
                            onDateChanged: (date) {
                              setState(
                                () => _entry = _entry.copyWith(
                                  document: _entry.document.withEntryDate(date),
                                ),
                              );
                              _scheduleSave();
                            },
                            onTitleChanged: _scheduleSave,
                          ),
                        ),

                        // Block canvas
                        Padding(
                          padding: const EdgeInsets.fromLTRB(
                            Tokens.screenMargin,
                            Tokens.space24,
                            Tokens.screenMargin,
                            0,
                          ),
                          child: EditorCanvas(
                            key: _canvasKey,
                            initialBlocks: _blocks,
                            isDark: dark,
                            textAlignment: _entry.textAlignment,
                            fontName: fontName,
                            onBlocksChanged: _onBlocksChanged,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                // WYSIWYG toolbar — always shown, canvas state resolves after first frame
                Builder(builder: (context) {
                  final canvasState = _canvasKey.currentState;
                  if (canvasState == null) {
                    return const SizedBox(height: 44);
                  }
                  return WysiwygToolbar(
                    canvas: canvasState,
                    onImageInsert: () async {
                      if (_canvasKey.currentState != null && mounted) {
                        await _canvasKey.currentState!
                            .pickAndInsertImage(context);
                      }
                    },
                    onImageGridInsert: () async {
                      if (_canvasKey.currentState != null && mounted) {
                        await _canvasKey.currentState!
                            .pickAndInsertImageGrid(context);
                      }
                    },
                  );
                }),
              ],
            ),

            // Export view is rendered inside ExportSheet on demand
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// SAVE STATUS
// A quiet word count and "Saved" in the middle of the editor bar.
// ─────────────────────────────────────────────────────────────────────────────

class _SaveStatus extends StatelessWidget {
  final Color color;
  const _SaveStatus({required this.color});

  @override
  Widget build(BuildContext context) {
    final editor = context.watch<EditorState>();
    final words = editor.wordCount;
    final saved = !editor.hasUnsavedChanges && words > 0;
    final label = saved
        ? '$words ${words == 1 ? 'word' : 'words'}  ·  Saved'
        : '$words ${words == 1 ? 'word' : 'words'}';
    return Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: GoogleFonts.inter(
        fontSize: Tokens.metadata,
        color: color.withValues(alpha: Tokens.secondaryOpacity),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// EDITOR BAR
// Simple top bar: back, version history and an overflow menu. Word count
// is tracked by EditorState and shown quietly elsewhere.
// ─────────────────────────────────────────────────────────────────────────────

class _EditorBar extends StatelessWidget {
  final Entry entry;
  final bool isDark;
  final VoidCallback onBack;
  final VoidCallback onHistory;
  final ValueChanged<Entry> onEntryChanged;
  final VoidCallback onPreview;
  final VoidCallback onDuplicate;
  final VoidCallback? onImageExport;
  final VoidCallback? onPublish;
  final bool isPublished;
  final bool updatingSanctuary;
  final VoidCallback? onUpdateSanctuary;
  final bool isReflectionEntry;
  final VoidCallback? onSubmitReflection;
  final VoidCallback? onSendPrivateReply;

  const _EditorBar({
    required this.entry,
    required this.isDark,
    required this.onBack,
    required this.onHistory,
    required this.onEntryChanged,
    required this.onPreview,
    required this.onDuplicate,
    this.onImageExport,
    this.onPublish,
    this.isPublished = false,
    this.updatingSanctuary = false,
    this.onUpdateSanctuary,
    this.isReflectionEntry = false,
    this.onSubmitReflection,
    this.onSendPrivateReply,
  });

  @override
  Widget build(BuildContext context) {
    final mutedColor = isDark ? AppColors.mutedDark : AppColors.mutedLight;
    final topPadding = MediaQuery.of(context).padding.top;

    return Container(
      padding: EdgeInsets.fromLTRB(8, topPadding + 4, 8, 4),
      child: Row(
        children: [
          IconButton(
            icon: Icon(Icons.chevron_left_rounded, size: 28, color: mutedColor),
            onPressed: onBack,
          ),
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: _SaveStatus(color: mutedColor),
            ),
          ),
          // Version history
          IconButton(
            icon: Icon(Icons.history_rounded, size: 20, color: mutedColor),
            onPressed: onHistory,
            tooltip: 'Version history',
          ),
          if (onPublish != null)
            TextButton(
              onPressed: updatingSanctuary ? null : onPublish,
              child: Text(Labels.actionPublish,
                  style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppColors.ink)),
            ),
          // Sanctuary sync pill — appears only when entry is published
          if (isPublished)
            GestureDetector(
              onTap: updatingSanctuary ? null : onUpdateSanctuary,
              child: Container(
                margin: const EdgeInsets.only(right: 4),
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: AppColors.accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                      color: AppColors.accent.withValues(alpha: 0.4)),
                ),
                child: updatingSanctuary
                    ? SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                            strokeWidth: 1.5, color: AppColors.accent))
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.cloud_sync_outlined,
                              size: 13, color: AppColors.accent),
                          const SizedBox(width: 4),
                          Text('Sync',
                              style: GoogleFonts.inter(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.accent)),
                        ],
                      ),
              ),
            ),
          // Overflow menu
          IconButton(
            icon: Icon(Icons.more_horiz, size: 22, color: mutedColor),
            onPressed: () => _showMenu(context),
          ),
        ],
      ),
    );
  }

  void _showMenu(BuildContext context) {
    final appState = context.read<AppState>();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const SizedBox(height: 8),
            if (isReflectionEntry && entry.moodColor != 'reflection')
              ListTile(
                leading: const Icon(Icons.send_outlined),
                title: const Text('Send private reply'),
                subtitle: const Text('Visible to you and the original author'),
                onTap: () {
                  Navigator.pop(ctx);
                  onSendPrivateReply?.call();
                },
              ),
            // ── Export ────────────────────────────────────────────────────
            // Reflection-specific: Submit to Sanctuary
            if (isReflectionEntry && entry.moodColor != 'reflection')
              ListTile(
                leading: Icon(Icons.public_rounded, color: AppColors.accent),
                title:
                    Text('Publish', style: TextStyle(color: AppColors.accent)),
                subtitle: const Text('Share this reply with the community'),
                onTap: () {
                  Navigator.pop(ctx);
                  onSubmitReflection?.call();
                },
              ),
            if (isReflectionEntry && entry.moodColor == 'reflection')
              ListTile(
                leading: const Icon(Icons.public_off_outlined),
                title: const Text('Unpublish'),
                onTap: () async {
                  Navigator.pop(ctx);
                  await CloudflareService.instance.deleteWriteBack(entry.id);
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Unpublished.')),
                    );
                  }
                },
              ),
            if (isReflectionEntry) const Divider(height: 1),

            ListTile(
              leading: const Icon(Icons.subject_outlined),
              title: const Text('Literary form'),
              subtitle: Text(entry.document.form.label),
              onTap: () {
                Navigator.pop(ctx);
                _pickLiteraryForm(context);
              },
            ),
            ListTile(
              leading: const Icon(Icons.visibility_outlined),
              title: const Text('Preview'),
              onTap: () {
                Navigator.pop(ctx);
                onPreview();
              },
            ),

            // ── Collection (optional) ─────────────────────────────────────
            ListTile(
              leading: const Icon(Icons.folder_outlined),
              title: const Text('Collection'),
              subtitle: Text(_collectionName(appState) ?? 'None'),
              onTap: () {
                Navigator.pop(ctx);
                _pickCollection(context, appState);
              },
            ),

            const Divider(height: 1),
            // ── Manage ────────────────────────────────────────────────────
            if (!entry.hasHeaderImage)
              ListTile(
                leading: const Icon(Icons.image_outlined),
                title: const Text('Add cover image'),
                onTap: () async {
                  Navigator.pop(ctx);
                  final picked = await pickCoverImage(context);
                  if (picked != null && context.mounted) {
                    onEntryChanged(entry.copyWith(
                        headerImage: picked.$1, headerImageRatio: picked.$2));
                  }
                },
              ),
            if (entry.hasHeaderImage)
              ListTile(
                leading: const Icon(Icons.image_not_supported_outlined),
                title: const Text('Remove cover image'),
                onTap: () {
                  Navigator.pop(ctx);
                  onEntryChanged(entry.copyWith(clearHeaderImage: true));
                },
              ),
            ListTile(
              leading: const Icon(Icons.ios_share_outlined),
              title: const Text('Share / Export'),
              onTap: () {
                Navigator.pop(ctx);
                onImageExport?.call();
              },
            ),
            ListTile(
              leading: const Icon(Icons.copy_outlined),
              title: const Text('Duplicate piece'),
              onTap: () {
                Navigator.pop(ctx);
                onDuplicate();
              },
            ),
            ListTile(
              leading: Icon(Icons.delete_outline, color: AppColors.danger),
              title: Text('Delete piece',
                  style: TextStyle(color: AppColors.danger)),
              onTap: () {
                Navigator.pop(ctx);
                _confirmDelete(context);
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Future<void> _pickLiteraryForm(BuildContext context) async {
    final form = await showModalBottomSheet<LiteraryForm>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final form in LiteraryForm.values)
              ListTile(
                title: Text(form.label),
                selected: form == entry.document.form,
                trailing: form == entry.document.form
                    ? const Icon(Icons.check)
                    : null,
                onTap: () => Navigator.pop(ctx, form),
              ),
          ],
        ),
      ),
    );
    if (form != null && form != entry.document.form && context.mounted) {
      onEntryChanged(entry.copyWith(document: entry.document.withForm(form)));
    }
  }

  String? _collectionName(AppState appState) {
    final id = entry.storyId;
    if (id == null) return null;
    for (final s in appState.stories) {
      if (s.id == id) return s.title;
    }
    return null;
  }

  /// Lets the writer put this piece in a collection, or take it out of one.
  void _pickCollection(BuildContext context, AppState appState) {
    final stories = appState.stories;
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const SizedBox(height: 8),
            ListTile(
              leading: const Icon(Icons.remove_circle_outline),
              title: const Text('No collection'),
              trailing: entry.storyId == null ? const Icon(Icons.check) : null,
              onTap: () {
                Navigator.pop(ctx);
                onEntryChanged(entry.copyWith(clearStoryId: true));
              },
            ),
            for (final s in stories)
              ListTile(
                leading: const Icon(Icons.folder_outlined),
                title: Text(s.title),
                trailing:
                    entry.storyId == s.id ? const Icon(Icons.check) : null,
                onTap: () {
                  Navigator.pop(ctx);
                  onEntryChanged(entry.copyWith(storyId: s.id));
                },
              ),
            if (stories.isEmpty)
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 8, 20, 16),
                child:
                    Text('No collections yet. Create one from the Shelf tab.'),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context) async {
    if (await showDeletePieceDialog(context, entry) && context.mounted) {
      context.read<EditorState>().reset();
      Navigator.of(context).pop();
    }
  }
}
