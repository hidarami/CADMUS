import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/community_comment.dart';
import '../../models/reading_time.dart';
import '../../widgets/user_avatar.dart';
import 'reply_section.dart';
import '../../models/published_entry.dart';
import '../../models/editor_block.dart';
import '../../models/reflection.dart';
import '../../providers/app_state.dart';
import '../../providers/palette_state.dart';
import '../../providers/community_state.dart';
import '../../services/cloudflare_service.dart';
import '../../theme/app_colors.dart';
import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../models/document_metadata.dart';
import '../settings/reading_appearance_sheet.dart';
import '../editor/editor_canvas.dart';
import '../entry_read/entry_header_image.dart' show headerHeightForRatio;
import '../entry_read/reading_controls.dart';
import '../../widgets/shared_widgets.dart';
import '../../widgets/share/share_sheet.dart';
import '../../widgets/action_pill.dart';
import '../../widgets/report_dialog.dart';
import 'public_profile_modal.dart';
import 'write_back_sheet.dart';
import 'reflection_viewer.dart' show ReflectionViewer;
import 'reflection_editor_screen.dart' show ReflectionOnCard;

// ─────────────────────────────────────────────────────────────────────────────
// COMMUNITY ENTRY VIEWER — Medium-inspired editorial layout
// Large title · Author row · Full reading body · Glassmorphic action pill
// ─────────────────────────────────────────────────────────────────────────────

class CommunityEntryViewer extends StatefulWidget {
  final PublishedEntry entry;
  const CommunityEntryViewer({super.key, required this.entry});

  /// A saved piece may contain only an excerpt. Use it when offline.
  static Future<void> openSaved(
      BuildContext context, PublishedEntry saved) async {
    PublishedEntry? full;
    try {
      full = await CloudflareService.instance.getPublishedEntry(saved.id);
    } catch (_) {
      // Keep the locally saved copy available.
    }
    if (!context.mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute(
          builder: (_) => CommunityEntryViewer(entry: full ?? saved)),
    );
  }

  @override
  State<CommunityEntryViewer> createState() => _CommunityEntryViewerState();
}

class _CommunityEntryViewerState extends State<CommunityEntryViewer> {
  late PublishedEntry _entry;
  final _readingControls = ReadingControls();
  final ScrollController _scrollCtrl = ScrollController();
  final _readProgress = ValueNotifier<double>(0);
  late final _bodyBlocks = deserializeBlocks(_entry.blocksJson!)
      .where((b) => b is! ReflectionHeaderBlock)
      .toList();
  bool _hasClapped = false;
  bool _isBookmarked = false;
  List<Map<String, dynamic>> _reflections = [];
  bool _reflectionsLoading = false;

  // Reflection detection — null means this is a regular entry, not a write back
  Map<String, dynamic>? _writeBackData;

  // Reply state (used when this entry is a write back)
  List<CommunityComment> _replies = [];
  bool _repliesOpen = false;
  bool _repliesLoading = false;
  final _replyCtrl = TextEditingController();
  bool _replyAnon = false;
  bool _submittingReply = false;

  @override
  void initState() {
    super.initState();
    _entry = widget.entry;
    _hasClapped = _entry.hasClapped;
    _scrollCtrl.addListener(_onScroll);
    _loadBookmark();
    _loadReflections();
    _loadWriteBackMeta();
    // Record unique view (silently — table must exist server-side)
    CloudflareService.instance.recordView(_entry.id);
  }

  @override
  void dispose() {
    _replyCtrl.dispose();
    _readingControls.dispose();
    _readProgress.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

// Loads persisted bookmark state for this entry
  Future<void> _loadBookmark() async {
    final prefs = await SharedPreferences.getInstance();
    if (mounted) {
      setState(() =>
          _isBookmarked = prefs.getBool('bookmark_${_entry.id}') ?? false);
    }
  }

  void _onScroll() {
    // Update reading progress
    if (_scrollCtrl.hasClients && _scrollCtrl.position.maxScrollExtent > 0) {
      final progress =
          (_scrollCtrl.offset / _scrollCtrl.position.maxScrollExtent)
              .clamp(0.0, 1.0);
      if ((progress - _readProgress.value).abs() > 0.01 ||
          (progress == 1 && _readProgress.value != 1)) {
        _readProgress.value = progress;
        // Remember where the reader stopped, for Continue reading.
        context
            .read<CommunityState>()
            .recordProgress(_entry.id, progress, entry: _entry);
      }
    }
    if (_scrollCtrl.hasClients) {
      _readingControls.updateOffset(
        _scrollCtrl.offset
            .clamp(0.0, _scrollCtrl.position.maxScrollExtent)
            .toDouble(),
      );
    }
  }

  void _handleClap() {
    if (!CloudflareService.instance.isAuthenticated) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Sign in to clap.')),
      );
      return;
    }
    HapticFeedback.lightImpact();
    setState(() => _hasClapped = !_hasClapped);
    context.read<CommunityState>().toggleClap(_entry.id);
  }

  Future<void> _handleBookmark() async {
    final newVal = !_isBookmarked;
    setState(() => _isBookmarked = newVal);
    await context
        .read<CommunityState>()
        .setBookmark(_entry.id, newVal, entry: _entry);
  }

  void _handleShare() {
    HapticFeedback.lightImpact();
    _showShareSheet(context);
  }

  void _showShareSheet(BuildContext ctx) {
    final dark = ctx.read<AppState>().isDarkMode;
    final profileImagePath = ctx.read<CommunityState>().profileImagePath;
    showModalBottomSheet<void>(
      context: ctx,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => SanctuaryShareSheet(
        entry: _entry,
        published: true,
        isDark: dark,
        profileImagePath: _entry.isOwner ? profileImagePath : null,
      ),
    );
  }

  void _openWriteBack() {
    if (!CloudflareService.instance.isAuthenticated) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Sign in to write back.')),
      );
      return;
    }
    if (_writeBackData != null) {
      // _entry is itself a reflection — the new write-back must reference
      // the ROOT origin entry, with this reflection as the inspiration.
      final origin = PublishedEntry(
        id: (_writeBackData!['origin_entry_id'] as String?) ?? '',
        userId: '',
        title: (_writeBackData!['origin_title'] as String?) ?? '',
        content: (_writeBackData!['origin_excerpt'] as String?) ?? '',
        displayName: _writeBackData!['origin_author'] as String?,
        headerImage: _writeBackData!['origin_header_image'] as String?,
      );
      WriteBackSheet.show(
        context,
        entry: origin,
        inspirationReflection: Reflection.fromMap(_writeBackData!),
      );
      return;
    }
    WriteBackSheet.show(context, entry: _entry);
  }

  Future<void> _loadReflections() async {
    if (_reflectionsLoading) return;
    setState(() => _reflectionsLoading = true);
    final results =
        await CloudflareService.instance.getReflectionsForEntry(_entry.id);
    if (mounted) {
      setState(() {
        _reflections = results;
        _reflectionsLoading = false;
      });
    }
  }

  Future<void> _loadWriteBackMeta() async {
    final wb = await CloudflareService.instance.getWriteBackById(_entry.id);
    if (mounted) {
      setState(() {
        _writeBackData = wb;
      });
    }
  }

  void _toggleReplies() {
    setState(() => _repliesOpen = !_repliesOpen);
    if (_repliesOpen && _replies.isEmpty) _loadReplies();
  }

  Future<void> _loadReplies() async {
    setState(() => _repliesLoading = true);
    final replies =
        await CloudflareService.instance.getReflectionReplies(_entry.id);
    if (mounted) {
      setState(() {
        _replies = replies;
        _repliesLoading = false;
      });
    }
  }

  Future<void> _submitReply() async {
    final body = _replyCtrl.text.trim();
    if (body.isEmpty || _submittingReply) return;
    setState(() => _submittingReply = true);
    final ok = await context.read<CommunityState>().sendReply(
          _entry.id,
          body,
          anonymous: _replyAnon,
        );
    if (ok && mounted) {
      _replyCtrl.clear();
      await _loadReplies();
    }
    if (mounted) setState(() => _submittingReply = false);
  }

  void _showMoreMenu(BuildContext ctx) {
    final dark = ctx.read<AppState>().isDarkMode;
    final bg = dark ? AppColors.black : AppColors.white;
    final textColor = dark ? AppColors.textDark : AppColors.textLight;
    final mutedColor = dark ? AppColors.mutedDark : AppColors.mutedLight;

    showModalBottomSheet<void>(
      context: ctx,
      backgroundColor: bg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            // Delete (owner only)
            if (_entry.isOwner)
              ListTile(
                leading: Icon(Icons.delete_outline, color: AppColors.danger),
                title: Text('Unpublish',
                    style: TextStyle(color: AppColors.danger)),
                onTap: () async {
                  Navigator.pop(sheetCtx);
                  await ctx.read<CommunityState>().deletePost(_entry.id);
                  if (ctx.mounted) Navigator.of(ctx).pop();
                },
              ),

            ListTile(
              leading: Icon(Icons.share_outlined, color: mutedColor),
              title:
                  Text('Share this piece', style: TextStyle(color: textColor)),
              onTap: () {
                Navigator.pop(sheetCtx);
                _handleShare();
              },
            ),
            if (!_entry.isOwner) ...[
              ListTile(
                leading: Icon(Icons.flag_outlined, color: mutedColor),
                title: Text('Report this piece',
                    style: TextStyle(color: textColor)),
                onTap: () async {
                  Navigator.pop(sheetCtx);
                  await showReportDialog(
                    ctx,
                    targetType: 'entry',
                    targetId: _entry.id,
                  );
                },
              ),
              ListTile(
                leading: Icon(Icons.block_rounded, color: mutedColor),
                title: Text('Block ${_entry.authorLabel}',
                    style: TextStyle(color: textColor)),
                onTap: () async {
                  Navigator.pop(sheetCtx);
                  await ctx.read<CommunityState>().blockUser(_entry.userId);
                  if (ctx.mounted) {
                    ScaffoldMessenger.of(ctx).showSnackBar(
                      SnackBar(
                          content: Text(
                              'Blocked ${_entry.authorLabel}. Their pieces will no longer appear.')),
                    );
                    Navigator.of(ctx).pop();
                  }
                },
              ),
            ],
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  String _formatDate(DateTime dt) {
    final diff = DateTime.now().difference(dt);
    if (diff.inDays < 1) return 'Today';
    if (diff.inDays < 7) return DateFormat('EEEE').format(dt);
    return DateFormat('MMM d, yyyy').format(dt);
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<AppState>();
    final dark = settings.isDarkMode;
    final bg = context.watch<PaletteState>().backgroundFor(dark);
    final textColor = AppColors.readableText(bg);
    final mutedColor = AppColors.readableMuted(bg);
    final bottomPad = MediaQuery.of(context).padding.bottom;
    final topPad = MediaQuery.of(context).padding.top;
    final divColor = dark ? AppColors.dividerDark : AppColors.dividerLight;
    final hasHeaderImage = _entry.headerImage != null &&
        _entry.headerImage!.isNotEmpty &&
        File(_entry.headerImage!).existsSync();
    final imageH = headerHeightForRatio(
        MediaQuery.of(context).size.width, _entry.headerImageRatio);

    final article = _entry.literaryForm == LiteraryForm.article ||
        _entry.literaryForm == LiteraryForm.essay;
    final journal = _entry.literaryForm == LiteraryForm.journal ||
        _entry.literaryForm == LiteraryForm.diary;
    final letter = _entry.literaryForm == LiteraryForm.letter;
    final literaryDate = _entry.entryDate ?? _entry.createdAt;
    Widget cover() => ReadingCover(
          child: Image.file(
            File(_entry.headerImage!),
            width: double.infinity,
            height: imageH,
            fit: imageH == null ? BoxFit.fitWidth : BoxFit.cover,
            alignment: imageH == null ? Alignment.topCenter : Alignment.center,
            errorBuilder: (_, __, ___) => SizedBox(height: topPad + 64),
          ),
        );

    return GestureDetector(
      onTap: _readingControls.reveal,
      onHorizontalDragEnd: (d) {
        // Right swipe also returns to the previous page.
        if ((d.primaryVelocity ?? 0) > 300) Navigator.of(context).pop();
      },
      child: Scaffold(
        backgroundColor: bg,
        body: Stack(
          children: [
            // ── Main content (header image lives INSIDE the scroll) ───────────
            SingleChildScrollView(
              controller: _scrollCtrl,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // ── Header image — full-bleed at top of scroll ──────────────
                  if (hasHeaderImage && !article)
                    cover()
                  else
                    // Status-bar spacer when there is no header image
                    SizedBox(height: topPad + 60),

                  if (article)
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        settings.readingMargin,
                        20,
                        settings.readingMargin,
                        0,
                      ),
                      child: Text(
                        [_entry.category, _entry.literaryForm.label]
                            .whereType<String>()
                            .where((label) => label.isNotEmpty)
                            .join(' · ')
                            .toUpperCase(),
                        style: GoogleFonts.inter(
                          fontSize: Tokens.uppercaseLabel,
                          letterSpacing: Tokens.uppercaseTracking,
                          color: mutedColor,
                        ),
                      ),
                    ),

                  if (journal || letter)
                    Container(
                      width: double.infinity,
                      padding: EdgeInsets.symmetric(
                          horizontal: settings.readingMargin),
                      child: Column(
                        crossAxisAlignment: letter
                            ? CrossAxisAlignment.end
                            : CrossAxisAlignment.start,
                        children: [
                          if (journal)
                            Text(
                              DateFormat.EEEE().format(literaryDate),
                              style: GoogleFonts.crimsonPro(
                                fontSize: Tokens.screenHeading,
                                color: textColor,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          Text(
                            DateFormat.yMMMMd().format(literaryDate),
                            style: GoogleFonts.inter(
                              fontSize: Tokens.interfaceLabel,
                              color: mutedColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (_entry.title.trim().isNotEmpty)
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        settings.readingMargin,
                        20,
                        settings.readingMargin,
                        0,
                      ),
                      child: SizedBox(
                        width: double.infinity,
                        child: Text(
                          _entry.title,
                          textAlign: _entry.literaryForm == LiteraryForm.poetry
                              ? TextAlign.center
                              : TextAlign.start,
                          style: GoogleFonts.crimsonPro(
                            fontSize: journal
                                ? 24
                                : (article ? 34 : Tokens.pieceTitle),
                            fontWeight: FontWeight.w700,
                            color: textColor,
                            height: 1.15,
                            letterSpacing: -0.3,
                          ),
                        ),
                      ),
                    ),

                  // Author row
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 18, 24, 0),
                    child: GestureDetector(
                      onTap: (!_entry.isOwner && !_entry.isAnonymous)
                          ? () => PublicProfileModal.show(
                                context,
                                userId: _entry.userId,
                                displayName: _entry.authorLabel,
                                imageUrl: _entry.authorImageUrl,
                              )
                          : null,
                      child: Row(
                        children: [
                          AvatarImage(
                            style: AvatarStyle.reader,
                            name: _entry.isOwner
                                ? (context
                                        .watch<CommunityState>()
                                        .profileDisplayName ??
                                    _entry.authorLabel)
                                : _entry.authorLabel,
                            size: 38,
                            imagePath: _entry.isOwner
                                ? context
                                    .read<CommunityState>()
                                    .profileImagePath
                                : null,
                            imageUrl:
                                _entry.isOwner ? null : _entry.authorImageUrl,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _entry.isOwner
                                      ? (context
                                              .watch<CommunityState>()
                                              .profileDisplayName ??
                                          _entry.authorLabel)
                                      : _entry.authorLabel,
                                  style: GoogleFonts.inter(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: textColor,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  journal || letter
                                      ? readingTime(_entry.wordCount,
                                          limit: 999)
                                      : '${readingTime(_entry.wordCount, limit: 999)}  ·  ${_formatDate(literaryDate)}',
                                  style: GoogleFonts.inter(
                                    fontSize: 12,
                                    color: mutedColor,
                                    letterSpacing: 0.1,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  // ReflectionOn card — shown when this published entry is a write back.
                  // Positioned BELOW title/author, never between header image and title.
                  if (_writeBackData != null) ...[
                    const SizedBox(height: 20),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: ReflectionOnCard(
                        originEntry: PublishedEntry(
                          id: (_writeBackData!['origin_entry_id'] as String?) ??
                              '',
                          userId: '',
                          title: (_writeBackData!['origin_title'] as String?) ??
                              '',
                          content:
                              (_writeBackData!['origin_excerpt'] as String?) ??
                                  '',
                          displayName:
                              _writeBackData!['origin_author'] as String?,
                          headerImage:
                              _writeBackData!['origin_header_image'] as String?,
                        ),
                        inspirationId:
                            _writeBackData!['inspiration_id'] as String?,
                        inspirationAuthor:
                            _writeBackData!['inspiration_author'] as String?,
                        inspirationTitle:
                            _writeBackData!['inspiration_title'] as String?,
                        onTapInspiration: (id) =>
                            ReflectionViewer.openById(context, id),
                        dark: dark,
                        textColor: textColor,
                        mutedColor: mutedColor,
                        onTapOrigin: () async {
                          final originId =
                              _writeBackData!['origin_entry_id'] as String?;
                          if (originId == null || originId.isEmpty) return;
                          final orig = await CloudflareService.instance
                              .getPublishedEntry(originId);
                          if (!mounted || !context.mounted) return;
                          if (orig != null) {
                            Navigator.of(context).push(MaterialPageRoute(
                              builder: (_) => CommunityEntryViewer(entry: orig),
                            ));
                          } else {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'This piece may have been removed by its author.',
                                ),
                              ),
                            );
                          }
                        },
                      ),
                    ),
                  ],

                  if (hasHeaderImage && article)
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        settings.readingMargin,
                        24,
                        settings.readingMargin,
                        0,
                      ),
                      child: cover(),
                    ),

                  // Thin divider
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
                    child: Container(height: 0.5, color: divColor),
                  ),

                  // Body content
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      settings.readingMargin,
                      24,
                      settings.readingMargin,
                      bottomPad + 100,
                    ),
                    child: _buildBody(dark, settings),
                  ),

                  // Reflections section (Write Backs) — always shown
                  _ReflectionsFeedSection(
                    reflections: _reflections,
                    loading: _reflectionsLoading,
                    isDark: dark,
                    textColor: textColor,
                    mutedColor: mutedColor,
                    onTapReflection: (r) {
                      try {
                        final reflection =
                            Reflection.fromMap(r as Map<String, dynamic>);
                        Navigator.of(context)
                            .push(
                              MaterialPageRoute(
                                  builder: (_) => ReflectionViewer(
                                        reflection: reflection,
                                        originEntry: _entry,
                                      )),
                            )
                            .then((_) => _loadReflections());
                      } catch (e) {
                        debugPrint(
                            '[CommunityEntryViewer] reflection parse: $e');
                      }
                    },
                    onRespondToReflection: (reflectionId) {
                      // Navigate to ReflectionViewer with respond open
                      final reflection = Reflection.fromMap(
                        _reflections.firstWhere((r) => r['id'] == reflectionId),
                      );
                      Navigator.of(context)
                          .push(
                            MaterialPageRoute(
                              builder: (_) => ReflectionViewer(
                                reflection: reflection,
                                originEntry: _entry,
                              ),
                            ),
                          )
                          .then((_) => _loadReflections());
                    },
                  ),

                  // Reply/respond section — only for write backs
                  if (_writeBackData != null && _repliesOpen)
                    ReplySection(
                      buildReply: (reply) => _CommentCard(
                        comment: reply,
                        textColor: textColor,
                        mutedColor: mutedColor,
                        currentUserImagePath: reply.userId ==
                                CloudflareService.instance.userId
                            ? context.read<CommunityState>().profileImagePath
                            : null,
                      ),
                      replies: _replies,
                      loading: _repliesLoading,
                      controller: _replyCtrl,
                      isAnon: _replyAnon,
                      submitting: _submittingReply,
                      isDark: dark,
                      textColor: textColor,
                      mutedColor: mutedColor,
                      onAnonChanged: (v) => setState(() => _replyAnon = v),
                      onSubmit: _submitReply,
                    ),

                  SizedBox(height: bottomPad + 124),
                ],
              ),
            ),

            Positioned(
              top: topPad,
              left: 0,
              right: 0,
              child: IgnorePointer(
                  child: ValueListenableBuilder<double>(
                valueListenable: _readProgress,
                builder: (_, value, __) => LinearProgressIndicator(
                  value: value,
                  minHeight: 2,
                  color: AppColors.ink,
                  backgroundColor: Colors.transparent,
                ),
              )),
            ),
            Positioned(
              top: topPad + 6,
              left: 14,
              child: ReadingControlsFade(
                controls: _readingControls,
                child: IconButton.filled(
                  tooltip: 'Back',
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const Icon(Icons.arrow_back_rounded, size: 20),
                ),
              ),
            ),
            Positioned(
              top: topPad + 8,
              right: 14,
              child: ReadingControlsFade(
                controls: _readingControls,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _NavIconButton(
                      icon: _isBookmarked
                          ? Icons.bookmark_rounded
                          : Icons.bookmark_border_rounded,
                      active: _isBookmarked,
                      label: _isBookmarked ? 'Remove bookmark' : 'Bookmark',
                      onTap: _handleBookmark,
                    ),
                    const SizedBox(width: 8),
                    _NavIconButton(
                      icon: Icons.text_fields_rounded,
                      label: 'Reading appearance',
                      onTap: () => showReadingAppearance(context),
                    ),
                    const SizedBox(width: 8),
                    _NavIconButton(
                      icon: Icons.more_horiz,
                      label: 'More reading options',
                      onTap: () => _showMoreMenu(context),
                    ),
                  ],
                ),
              ),
            ),

            // ── Glassmorphic action pill ──────────────────────────────────
            Positioned(
              bottom: bottomPad + 28,
              left: 0,
              right: 0,
              child: ReadingControlsFade(
                controls: _readingControls,
                child: Center(
                  child: ActionPill(
                    hasClapped: _hasClapped,
                    onClap: _handleClap,
                    onWriteBack: _writeBackData != null &&
                            (_writeBackData!['is_private'] as bool? ?? false)
                        ? null
                        : _openWriteBack,
                    onShare: _handleShare,
                    // Original entries have no respond action — only
                    // reflections (public or private) can be responded to.
                    onRespond: _writeBackData != null ? _toggleReplies : null,
                    respondActive:
                        _writeBackData != null ? _repliesOpen : false,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(bool dark, AppState settings) {
    if (_entry.blocksJson != null && _entry.blocksJson!.isNotEmpty) {
      // ReflectionHeaderBlock is already rendered as ReflectionOnCard above —
      // filter it out here to prevent a duplicate card in the body.
      final blocks = _bodyBlocks;
      return BlocksReadView(
        blocks: blocks,
        isDark: dark,
        textAlignment: 'left',
        fontName: settings.preferredFont,
        fontScale: settings.readingSize / Tokens.literaryBody,
        lineHeight: settings.readingLineHeight,
        form: _entry.literaryForm,
        onTapInspirationReflection: (id) =>
            ReflectionViewer.openById(context, id),
      );
    }
    if (_entry.content.isNotEmpty) {
      return CadmusMarkdownBody(data: _entry.content, selectable: true);
    }
    return const SizedBox.shrink();
  }
}

// ── Glassmorphic nav icon button — swipe right to go back, no back button ──────

class _NavIconButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;

  const _NavIconButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
  });

  @override
  Widget build(BuildContext context) {
    // Active state uses theme accent; inactive uses white over blurred bg
    final accentColor = context.watch<PaletteState>().accentColor;
    final iconColor = active ? accentColor : Colors.white;
    return Tooltip(
      message: label,
      child: Semantics(
        button: true,
        child: GestureDetector(
          onTap: onTap,
          behavior: HitTestBehavior.opaque,
          child: SizedBox.square(
            dimension: Tokens.minimumControlSize,
            child: Center(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: BackdropFilter(
                  filter: ui.ImageFilter.blur(sigmaX: 20, sigmaY: 20),
                  child: Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.28),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.22),
                        width: 0.5,
                      ),
                    ),
                    child: Icon(icon, size: 15, color: iconColor),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CommentCard extends StatelessWidget {
  final CommunityComment comment;
  final Color textColor;
  final Color mutedColor;
  final String? currentUserImagePath;

  const _CommentCard({
    required this.comment,
    required this.textColor,
    required this.mutedColor,
    this.currentUserImagePath,
  });

  String _ago(DateTime dt) {
    final diff = DateTime.now().difference(dt);
    if (diff.inMinutes < 60) return '${diff.inMinutes}m';
    if (diff.inHours < 24) return '${diff.inHours}h';
    if (diff.inDays < 7) return '${diff.inDays}d';
    return DateFormat('MMM d').format(dt);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            onTap: !comment.isAnonymous
                ? () => PublicProfileModal.show(
                      context,
                      userId: comment.userId,
                      displayName: comment.authorLabel,
                      imageUrl: comment.profileImagePath,
                    )
                : null,
            child: AvatarImage(
              style: AvatarStyle.reader,
              name: comment.authorLabel,
              size: 30,
              imagePath: currentUserImagePath,
              imageUrl: currentUserImagePath == null
                  ? comment.profileImagePath
                  : null,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      comment.authorLabel,
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: textColor,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      _ago(comment.createdAt),
                      style: GoogleFonts.inter(fontSize: 11, color: mutedColor),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  comment.body,
                  style: GoogleFonts.inter(
                    fontSize: 14,
                    color: textColor.withValues(alpha: 0.85),
                    height: 1.55,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ── Reflections feed section (write backs on an entry) ───────────────────────

class _ReflectionsFeedSection extends StatelessWidget {
  final List<Map<String, dynamic>> reflections;
  final bool loading;
  final bool isDark;
  final Color textColor;
  final Color mutedColor;
  final void Function(dynamic) onTapReflection;
  final void Function(String)? onRespondToReflection;

  const _ReflectionsFeedSection({
    required this.reflections,
    required this.loading,
    required this.isDark,
    required this.textColor,
    required this.mutedColor,
    required this.onTapReflection,
    this.onRespondToReflection,
  });

  @override
  Widget build(BuildContext context) {
    final divColor = isDark ? AppColors.dividerDark : AppColors.dividerLight;

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Divider(color: divColor, thickness: 0.5),
        const SizedBox(height: 16),
        Text('Replies',
            style: GoogleFonts.crimsonPro(
                fontSize: 22, fontWeight: FontWeight.w700, color: textColor)),
        const SizedBox(height: 4),
        Text('Write Backs from the community.',
            style: GoogleFonts.inter(fontSize: 12, color: mutedColor)),
        const SizedBox(height: 14),
        if (loading)
          const Center(
              child: Padding(
                  padding: EdgeInsets.all(24),
                  child: CircularProgressIndicator()))
        else if (reflections.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Text(
              'No replies yet.\nBe the first to write back.',
              style: GoogleFonts.crimsonPro(
                  fontSize: 16,
                  fontStyle: FontStyle.italic,
                  color: mutedColor,
                  height: 1.6),
            ),
          )
        else
          ...reflections.map((r) {
            // Build a minimal Reflection from the map
            // Prefer reflection header image, fall back to origin entry's header image
            final headerImgPath =
                ((r['header_image'] as String?)?.isNotEmpty == true
                        ? r['header_image'] as String
                        : r['origin_header_image'] as String?) ??
                    '';
            final hasImage =
                headerImgPath.isNotEmpty && File(headerImgPath).existsSync();
            final author = (r['is_anonymous'] as bool? ?? false)
                ? 'Anonymous'
                : ((r['display_name'] as String?)?.isNotEmpty == true
                    ? r['display_name'] as String
                    : 'A Writer');
            final title = r['title'] as String? ?? '';
            final content = r['content'] as String? ?? '';
            final clapCount = (r['clap_count'] as int?) ?? 0;
            final replyCount = (r['reply_count'] as int?) ?? 0;

            final excerpt = content.isEmpty
                ? ''
                : content
                    .replaceAll(RegExp(r'#{1,6}\s'), '')
                    .replaceAll(RegExp(r'\*{2,}|__'), '')
                    .replaceAll(RegExp(r'\*|_'), '')
                    .trim();
            final preview = excerpt.length > 120
                ? '${excerpt.substring(0, 120)}…'
                : excerpt;

            final readMins = readingMinutes(countWords(content));

            return GestureDetector(
              onTap: () => onTapReflection(r),
              behavior: HitTestBehavior.opaque,
              child: Column(children: [
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Cover or gradient
                        ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: SizedBox(
                            width: 72,
                            height: 72,
                            child: hasImage
                                ? Image.file(File(headerImgPath),
                                    fit: BoxFit.cover)
                                : Container(
                                    decoration: const BoxDecoration(
                                      gradient: LinearGradient(
                                        begin: Alignment.topLeft,
                                        end: Alignment.bottomRight,
                                        colors: [
                                          Color(0xFF000000),
                                          Color(0xFF2B2B2B)
                                        ],
                                      ),
                                    ),
                                    child: const Icon(
                                        Icons.auto_stories_outlined,
                                        color: Colors.white24,
                                        size: 24),
                                  ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (title.isNotEmpty)
                                  Text(title,
                                      style: GoogleFonts.crimsonPro(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w700,
                                          color: textColor,
                                          height: 1.2),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis),
                                if (preview.isNotEmpty) ...[
                                  const SizedBox(height: 4),
                                  Text(preview,
                                      style: GoogleFonts.inter(
                                          fontSize: 12,
                                          color: mutedColor,
                                          height: 1.45),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis),
                                ],
                                const SizedBox(height: 7),
                                Row(children: [
                                  Text(author,
                                      style: GoogleFonts.inter(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w500,
                                          color: mutedColor)),
                                  const SizedBox(width: 6),
                                  Text('$readMins min',
                                      style: GoogleFonts.inter(
                                          fontSize: 11,
                                          color: mutedColor.withValues(
                                              alpha: 0.7))),
                                  const Spacer(),
                                  Icon(Icons.favorite_border_rounded,
                                      size: 13,
                                      color: mutedColor.withValues(alpha: 0.5)),
                                  const SizedBox(width: 3),
                                  Text('$clapCount',
                                      style: GoogleFonts.inter(
                                          fontSize: 11,
                                          color: mutedColor.withValues(
                                              alpha: 0.7))),
                                  const SizedBox(width: 10),
                                  Icon(Icons.chat_bubble_outline_rounded,
                                      size: 12,
                                      color: mutedColor.withValues(alpha: 0.5)),
                                  const SizedBox(width: 3),
                                  Text('$replyCount',
                                      style: GoogleFonts.inter(
                                          fontSize: 11,
                                          color: mutedColor.withValues(
                                              alpha: 0.7))),
                                ]),
                                if ((r['inspiration_id'] as String?)
                                        ?.isNotEmpty ==
                                    true) ...[
                                  const SizedBox(height: 4),
                                  GestureDetector(
                                    onTap: () => ReflectionViewer.openById(
                                        context, r['inspiration_id'] as String),
                                    child: Text(
                                      'Inspired by ${r['inspiration_author'] ?? "someone"}\'s reflection',
                                      style: GoogleFonts.inter(
                                          fontSize: 11,
                                          color: AppColors.accent,
                                          fontStyle: FontStyle.italic,
                                          decoration: TextDecoration.underline,
                                          decorationColor: AppColors.accent),
                                    ),
                                  ),
                                ],
                              ]),
                        ),
                      ]),
                ),
                Divider(color: divColor.withValues(alpha: 0.5), height: 0),
              ]),
            );
          }),
        const SizedBox(height: 24),
      ]),
    );
  }
}
