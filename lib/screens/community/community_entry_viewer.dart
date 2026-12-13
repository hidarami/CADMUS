// The Sanctuary comments UI in this file is intentionally dormant: the backend
// (BackendService.addCommunityComment / getCommunityComments) stays live, but
// the comment widgets are not currently wired into the view tree. Kept for the
// upcoming comments redesign instead of being deleted.
// ignore_for_file: unused_element, unused_element_parameter

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/community_comment.dart';
import '../../models/published_entry.dart';
import '../../models/editor_block.dart';
import '../../models/reflection.dart';
import '../../providers/app_state.dart';
import '../../providers/palette_state.dart';
import '../../providers/community_state.dart';
import '../../services/cloudflare_service.dart';
import '../../theme/app_colors.dart';
import '../../theme/motion.dart';
import '../../theme/app_typography.dart';
import '../editor/editor_canvas.dart';
import '../entry_read/entry_header_image.dart' show headerHeightForRatio;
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

  @override
  State<CommunityEntryViewer> createState() => _CommunityEntryViewerState();
}

class _CommunityEntryViewerState extends State<CommunityEntryViewer> {
  late PublishedEntry _entry;
  List<CommunityComment> _comments = [];
  bool _commentsLoading = false;
  bool _commentsOpen = false;
  final _commentCtrl = TextEditingController();
  final bool _commentAnon = false;
  bool _submittingComment = false;
  bool _pillVisible = true;
  Timer? _hideTimer;
  final ScrollController _scrollCtrl = ScrollController();
  final _readProgress = ValueNotifier<double>(0);
  bool _hasClapped = false;
  String? _viewerFontName;
  double _viewerFontScale = 1.0;
  final double _imageBrightness = 1.0;
  bool _isBookmarked = false;
  List<Map<String, dynamic>> _reflections = [];
  bool _reflectionsLoading = false;
  int _clapCount = 0;
  int _commentCount = 0;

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
    _clapCount = _entry.clapCount;
    _commentCount = _entry.commentCount;
    _schedulePillHide();
    _scrollCtrl.addListener(_onScroll);
    _loadBookmark();
    _loadReflections();
    _loadWriteBackMeta();
    // Record unique view (silently — table must exist server-side)
    CloudflareService.instance.recordView(_entry.id);
  }

  @override
  void dispose() {
    _commentCtrl.dispose();
    _replyCtrl.dispose();
    _hideTimer?.cancel();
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
    // Show pill on scroll
    if (!_pillVisible) {
      setState(() => _pillVisible = true);
      _schedulePillHide();
    }
  }

  void _schedulePillHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _pillVisible = false);
    });
  }

  Future<void> _loadComments() async {
    if (_commentsLoading) return;
    setState(() => _commentsLoading = true);
    final state = context.read<CommunityState>();
    final comments = await state.getComments(_entry.id);
    if (mounted) {
      setState(() {
        // Blocked authors' comments and replies never appear.
        _comments = comments.where((c) => !state.isBlocked(c.userId)).toList();
        _commentsLoading = false;
      });
    }
  }

  void _toggleComments() {
    setState(() => _commentsOpen = !_commentsOpen);
    if (_commentsOpen && _comments.isEmpty) _loadComments();
    // Scroll to bottom when opening
    if (_commentsOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scrollCtrl.hasClients) {
          _scrollCtrl.animateTo(
            _scrollCtrl.position.maxScrollExtent,
            duration: const Duration(milliseconds: 400),
            curve: Curves.easeOut,
          );
        }
      });
    }
  }

  Future<void> _submitComment() async {
    final body = _commentCtrl.text.trim();
    if (body.isEmpty || _submittingComment) return;

    if (!CloudflareService.instance.isAuthenticated) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Sign in to comment.')),
      );
      return;
    }

    setState(() => _submittingComment = true);
    final communityState = context.read<CommunityState>();
    final email = CloudflareService.instance.userEmail;
    final displayName =
        communityState.profileDisplayName ?? email?.split('@').first;

    final ok = await context.read<CommunityState>().addComment(
          entryId: _entry.id,
          body: body,
          isAnonymous: _commentAnon,
          displayName: _commentAnon ? null : displayName,
        );

    if (ok && mounted) {
      _commentCtrl.clear();
      setState(() => _commentCount++);
      await _loadComments();
    }
    if (mounted) setState(() => _submittingComment = false);
  }

  Future<void> _deleteComment(String commentId) async {
    final ok = await context.read<CommunityState>().deleteComment(
          commentId: commentId,
          entryId: _entry.id,
        );
    if (ok && mounted) {
      setState(() {
        _comments.removeWhere((c) => c.id == commentId);
        _commentCount = (_commentCount - 1).clamp(0, 999999);
      });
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
    final was = _hasClapped;
    setState(() {
      _hasClapped = !was;
      _clapCount = (_clapCount + (was ? -1 : 1)).clamp(0, 999999);
    });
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
          profileImagePath: _entry.isOwner ? profileImagePath : null),
    );
  }

  /// The Aa sheet: live preview of this piece in the candidate font and
  /// size. Changes apply to the reader behind the sheet as you choose.
  void _showFontPicker(BuildContext ctx) {
    final dark = ctx.read<AppState>().isDarkMode;
    final bg = dark ? AppColors.black : AppColors.white;
    final textColor = dark ? AppColors.textDark : AppColors.textLight;
    final mutedColor = dark ? AppColors.mutedDark : AppColors.mutedLight;
    final preview = _entry.preview(240);
    showModalBottomSheet<void>(
      context: ctx,
      backgroundColor: bg,
      shape: const RoundedSuperellipseBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) {
        var font = _viewerFontName ?? ctx.read<AppState>().preferredFont;
        var scale = _viewerFontScale;
        return StatefulBuilder(
          builder: (context, setSheetState) => SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 12),
                Center(
                    child: Container(
                        width: 36,
                        height: 4,
                        decoration: BoxDecoration(
                            color: mutedColor.withValues(alpha: 0.3),
                            borderRadius: BorderRadius.circular(2)))),
                const SizedBox(height: 14),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Row(
                    children: [
                      Text('Aa',
                          style: GoogleFonts.crimsonPro(
                              fontSize: 24,
                              fontWeight: FontWeight.w700,
                              color: textColor)),
                      const SizedBox(width: 10),
                      Text('Reading',
                          style: GoogleFonts.inter(
                              fontSize: 13, color: mutedColor)),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                // Live preview of this piece.
                Container(
                  margin: const EdgeInsets.symmetric(horizontal: 24),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: dark
                        ? Colors.white.withValues(alpha: 0.05)
                        : Colors.black.withValues(alpha: 0.03),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    preview.isEmpty ? 'Start writing…' : preview,
                    style: AppTypography.bodyTextFor(font, textColor,
                        size: 17 * scale, height: 1.65),
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(height: 16),
                // Font choices (curated shortlist).
                SizedBox(
                  height: 38,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    itemCount: AppTypography.curatedReadingFonts.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 8),
                    itemBuilder: (_, i) {
                      final key = AppTypography.curatedReadingFonts[i];
                      final selected = key == font;
                      final name = AppTypography.fontDisplayNames[key] ?? key;
                      return GestureDetector(
                        onTap: () {
                          setSheetState(() => font = key);
                          setState(() => _viewerFontName = key);
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 8),
                          decoration: BoxDecoration(
                            color:
                                selected ? AppColors.ink : Colors.transparent,
                            borderRadius: BorderRadius.circular(99),
                            border: Border.all(
                              color: selected
                                  ? AppColors.ink
                                  : AppColors.ink.withValues(alpha: 0.25),
                            ),
                          ),
                          child: Text(
                            name,
                            style: AppTypography.bodyTextFor(
                              key,
                              selected ? AppColors.paper : textColor,
                              size: 13,
                              height: 1.2,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 8),
                // Size.
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 0),
                  child: Row(
                    children: [
                      Text('A',
                          style: GoogleFonts.inter(
                              fontSize: 12, color: mutedColor)),
                      Expanded(
                        child: Slider(
                          value: scale,
                          min: 0.9,
                          max: 1.35,
                          divisions: 9,
                          activeColor: AppColors.accent,
                          onChanged: (v) {
                            setSheetState(() => scale = v);
                            setState(() => _viewerFontScale = v);
                          },
                        ),
                      ),
                      Text('A',
                          style: GoogleFonts.inter(
                              fontSize: 18, color: mutedColor)),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        );
      },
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
    final communityState = context.read<CommunityState>();
    final email = CloudflareService.instance.userEmail;
    final displayName = _replyAnon
        ? null
        : (communityState.profileDisplayName ?? email?.split('@').first);
    final ok = await CloudflareService.instance.addReflectionReply(
      reflectionId: _entry.id,
      body: body,
      isAnonymous: _replyAnon,
      displayName: displayName,
      profileImageUrl: context.read<CommunityState>().profileImageUrl,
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

  /// Estimates reading time in minutes.
  String _readTime(String content) {
    final words = content.trim().split(RegExp(r'\s+')).length;
    final minutes = (words / 200).ceil().clamp(1, 999);
    return '$minutes min read';
  }

  String _formatDate(DateTime dt) {
    final diff = DateTime.now().difference(dt);
    if (diff.inDays < 1) return 'Today';
    if (diff.inDays < 7) return DateFormat('EEEE').format(dt);
    return DateFormat('MMM d, yyyy').format(dt);
  }

  @override
  Widget build(BuildContext context) {
    final dark = context.watch<AppState>().isDarkMode;
    final bg = context.watch<PaletteState>().backgroundFor(dark);
    final textColor = AppColors.readableText(bg);
    final mutedColor = AppColors.readableMuted(bg);
    final fontName = _viewerFontName ?? context.watch<AppState>().preferredFont;
    final bottomPad = MediaQuery.of(context).padding.bottom;
    final topPad = MediaQuery.of(context).padding.top;
    final divColor = dark ? AppColors.dividerDark : AppColors.dividerLight;
    final hasHeaderImage = _entry.headerImage != null &&
        _entry.headerImage!.isNotEmpty &&
        File(_entry.headerImage!).existsSync();
    final imageH = headerHeightForRatio(
        MediaQuery.of(context).size.width, _entry.headerImageRatio);

    return GestureDetector(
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
                  if (hasHeaderImage)
                    ReadingCover(child: Builder(builder: (_) {
                      final file = File(_entry.headerImage!);
                      if (!file.existsSync()) {
                        return SizedBox(height: topPad + 64);
                      }
                      // ColorFiltered lets the brightness slider affect the image.
                      // 'full' ratio (imageH == null): show at natural aspect,
                      // uncropped, instead of forcing a locked box.
                      return Stack(
                        children: [
                          ColorFiltered(
                            colorFilter: ColorFilter.matrix([
                              _imageBrightness,
                              0,
                              0,
                              0,
                              0,
                              0,
                              _imageBrightness,
                              0,
                              0,
                              0,
                              0,
                              0,
                              _imageBrightness,
                              0,
                              0,
                              0,
                              0,
                              0,
                              1,
                              0,
                            ]),
                            child: imageH == null
                                ? Image.file(
                                    file,
                                    width: double.infinity,
                                    fit: BoxFit.fitWidth,
                                    alignment: Alignment.topCenter,
                                    errorBuilder: (_, __, ___) =>
                                        SizedBox(height: topPad + 64),
                                  )
                                : Image.file(
                                    file,
                                    width: double.infinity,
                                    height: imageH,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, __, ___) =>
                                        SizedBox(height: topPad + 64),
                                  ),
                          ),
                        ],
                      );
                    }))
                  else
                    // Status-bar spacer when there is no header image
                    SizedBox(height: topPad + 60),

                  // Title
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
                    child: Text(
                      _entry.title.isEmpty ? 'Untitled' : _entry.title,
                      style: GoogleFonts.crimsonPro(
                        fontSize: 34,
                        fontWeight: FontWeight.w700,
                        color: textColor,
                        height: 1.15,
                        letterSpacing: -0.3,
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
                          _AvatarCircle(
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
                                  '${_readTime(_entry.content)}  ·  ${_formatDate(_entry.createdAt)}',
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

                  // Thin divider
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
                    child: Container(height: 0.5, color: divColor),
                  ),

                  // Body content
                  Padding(
                    padding: EdgeInsets.fromLTRB(24, 24, 24, bottomPad + 100),
                    child: _buildBody(dark, fontName),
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
                    _CommunityRespondSection(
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
              child: IconButton.filled(
                tooltip: 'Back',
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(Icons.arrow_back_rounded, size: 20),
              ),
            ),
            Positioned(
              top: topPad + 8,
              right: 14,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _NavIconButton(
                    icon: _isBookmarked
                        ? Icons.bookmark_rounded
                        : Icons.bookmark_border_rounded,
                    active: _isBookmarked,
                    onTap: _handleBookmark,
                  ),
                  const SizedBox(width: 8),
                  _NavIconButton(
                    icon: Icons.text_fields_rounded,
                    onTap: () => _showFontPicker(context),
                  ),
                  const SizedBox(width: 8),
                  _NavIconButton(
                    icon: Icons.more_horiz,
                    onTap: () => _showMoreMenu(context),
                  ),
                ],
              ),
            ),

            // ── Glassmorphic action pill ──────────────────────────────────
            Positioned(
              bottom: bottomPad + 28,
              left: 0,
              right: 0,
              child: AnimatedOpacity(
                opacity: _pillVisible ? 1.0 : 0.0,
                duration: const Duration(milliseconds: 400),
                curve: const SpringCurve(),
                child: IgnorePointer(
                  ignoring: !_pillVisible,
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
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(bool dark, String fontName) {
    if (_entry.blocksJson != null && _entry.blocksJson!.isNotEmpty) {
      // ReflectionHeaderBlock is already rendered as ReflectionOnCard above —
      // filter it out here to prevent a duplicate card in the body.
      final blocks = deserializeBlocks(_entry.blocksJson!)
          .where((b) => b is! ReflectionHeaderBlock)
          .toList();
      return BlocksReadView(
        blocks: blocks,
        isDark: dark,
        textAlignment: 'left',
        fontName: fontName,
        fontScale: _viewerFontScale,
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
  final VoidCallback onTap;
  final bool active;

  const _NavIconButton({
    required this.icon,
    required this.onTap,
    this.active = false,
  });

  @override
  Widget build(BuildContext context) {
    // Active state uses theme accent; inactive uses white over blurred bg
    final accentColor = context.watch<PaletteState>().accentColor;
    final iconColor = active ? accentColor : Colors.white;
    return GestureDetector(
      onTap: onTap,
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
    );
  }
}

// ── Avatar circle ─────────────────────────────────────────────────────────────

class _AvatarCircle extends StatelessWidget {
  final String name;
  final double size;
  final String? imagePath;
  final String? imageUrl;
  const _AvatarCircle(
      {required this.name, required this.size, this.imagePath, this.imageUrl});

  Color _color(String n) {
    // Bicolor: neutral dark steps (white initial stays readable on all).
    const colors = [
      Color(0xFF000000),
      Color(0xFF1F1F1F),
      Color(0xFF333333),
      Color(0xFF404040),
      Color(0xFF262626),
      Color(0xFF4D4D4D),
      Color(0xFF595959),
      Color(0xFF171717),
    ];
    final hash = n.codeUnits.fold(0, (a, b) => a + b);
    return colors[hash % colors.length];
  }

  @override
  Widget build(BuildContext context) {
    final initial = name.isNotEmpty ? name[0].toUpperCase() : '?';
    if (imagePath != null &&
        imagePath!.isNotEmpty &&
        File(imagePath!).existsSync()) {
      return ClipOval(
        child: Image.file(File(imagePath!),
            width: size, height: size, fit: BoxFit.cover),
      );
    }
    if (imageUrl != null && imageUrl!.isNotEmpty) {
      return ClipOval(
        child: Image.network(
          imageUrl!,
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => _initialCircle(initial),
        ),
      );
    }
    return _initialCircle(initial);
  }

  Widget _initialCircle(String initial) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: _color(name), shape: BoxShape.circle),
      child: Center(
        child: Text(
          initial,
          style: GoogleFonts.inter(
            fontSize: size * 0.42,
            fontWeight: FontWeight.w700,
            color: Colors.white,
          ),
        ),
      ),
    );
  }
}

// ── Comments section ──────────────────────────────────────────────────────────

class _CommentsSection extends StatelessWidget {
  final List<CommunityComment> comments;
  final bool loading;
  final TextEditingController controller;
  final bool isAnon;
  final bool submitting;
  final bool isDark;
  final Color textColor;
  final Color mutedColor;
  final ValueChanged<bool> onAnonChanged;
  final VoidCallback onSubmit;
  final bool isEntryOwner;
  final Future<void> Function(String)? onDeleteComment;

  const _CommentsSection({
    required this.comments,
    required this.loading,
    required this.controller,
    required this.isAnon,
    required this.submitting,
    required this.isDark,
    required this.textColor,
    required this.mutedColor,
    required this.onAnonChanged,
    required this.onSubmit,
    this.isEntryOwner = false,
    this.onDeleteComment,
  });

  @override
  Widget build(BuildContext context) {
    final divColor = isDark ? AppColors.dividerDark : AppColors.dividerLight;
    final cardBg = isDark
        ? Colors.white.withValues(alpha: 0.05)
        : Colors.black.withValues(alpha: 0.03);

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Divider(color: divColor, thickness: 0.5),
          const SizedBox(height: 20),
          Text(
            'Responses',
            style: GoogleFonts.crimsonPro(
              fontSize: 24,
              fontWeight: FontWeight.w700,
              color: textColor,
            ),
          ),
          const SizedBox(height: 16),

          // ── Comment input card ──────────────────────────────────────────
          Container(
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: divColor.withValues(alpha: 0.5)),
            ),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: controller,
                  maxLines: 3,
                  minLines: 1,
                  style: GoogleFonts.inter(
                      fontSize: 14, color: textColor, height: 1.5),
                  decoration: InputDecoration(
                    border: InputBorder.none,
                    contentPadding: EdgeInsets.zero,
                    hintText: 'What did this make you feel?',
                    hintStyle: GoogleFonts.inter(
                        fontSize: 14,
                        color: mutedColor,
                        fontStyle: FontStyle.italic),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    GestureDetector(
                      onTap: () => onAnonChanged(!isAnon),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 120),
                            width: 16,
                            height: 16,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(4),
                              color: isAnon
                                  ? AppColors.accent
                                  : Colors.transparent,
                              border: Border.all(
                                color: isAnon
                                    ? AppColors.accent
                                    : mutedColor.withValues(alpha: 0.5),
                                width: 1.5,
                              ),
                            ),
                            child: isAnon
                                ? const Icon(Icons.check,
                                    size: 11, color: Colors.white)
                                : null,
                          ),
                          const SizedBox(width: 6),
                          Text('Post anonymously',
                              style: GoogleFonts.inter(
                                  fontSize: 12, color: mutedColor)),
                        ],
                      ),
                    ),
                    const Spacer(),
                    GestureDetector(
                      onTap: submitting ? null : onSubmit,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 7),
                        decoration: BoxDecoration(
                          color: AppColors.accent.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                              color: AppColors.accent.withValues(alpha: 0.4)),
                        ),
                        child: submitting
                            ? SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                    strokeWidth: 1.5, color: AppColors.accent),
                              )
                            : Text(
                                'Respond',
                                style: GoogleFonts.inter(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.accent,
                                ),
                              ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 20),

          // ── Comment list ──────────────────────────────────────────────
          if (loading)
            const Center(
                child: Padding(
                    padding: EdgeInsets.all(24),
                    child: CircularProgressIndicator()))
          else if (comments.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Text(
                'No responses yet.\nBe the first to share your thoughts.',
                style: GoogleFonts.crimsonPro(
                  fontSize: 16,
                  fontStyle: FontStyle.italic,
                  color: mutedColor,
                  height: 1.6,
                ),
              ),
            )
          else
            ...comments.map((c) {
              final currentUserId = CloudflareService.instance.userId;
              final canDelete = c.userId == currentUserId || isEntryOwner;
              final isCurrentUser = c.userId == currentUserId;
              return _CommentCard(
                comment: c,
                isDark: isDark,
                textColor: textColor,
                mutedColor: mutedColor,
                canDelete: canDelete,
                currentUserImagePath: isCurrentUser
                    ? context.read<CommunityState>().profileImagePath
                    : null,
                onDelete: canDelete ? () => onDeleteComment?.call(c.id) : null,
              );
            }),

          const SizedBox(height: 32),
        ],
      ),
    );
  }
}

class _CommentCard extends StatelessWidget {
  final CommunityComment comment;
  final bool isDark;
  final Color textColor;
  final Color mutedColor;
  final bool canDelete;
  final VoidCallback? onDelete;
  final String? currentUserImagePath;

  const _CommentCard({
    required this.comment,
    required this.isDark,
    required this.textColor,
    required this.mutedColor,
    this.canDelete = false,
    this.onDelete,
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
    return GestureDetector(
      onLongPress: canDelete
          ? () => showDialog<void>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: const Text('Delete comment?'),
                  content: const Text('This cannot be undone.'),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('Cancel')),
                    TextButton(
                      onPressed: () {
                        Navigator.pop(ctx);
                        onDelete?.call();
                      },
                      child: Text('Delete',
                          style: TextStyle(color: AppColors.danger)),
                    ),
                  ],
                ),
              )
          : null,
      child: Padding(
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
              child: _AvatarCircle(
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
                        style:
                            GoogleFonts.inter(fontSize: 11, color: mutedColor),
                      ),
                      if (canDelete) ...[
                        const Spacer(),
                        GestureDetector(
                          onTap: () => showDialog<void>(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              title: const Text('Delete comment?'),
                              content: const Text('This cannot be undone.'),
                              actions: [
                                TextButton(
                                    onPressed: () => Navigator.pop(ctx),
                                    child: const Text('Cancel')),
                                TextButton(
                                  onPressed: () {
                                    Navigator.pop(ctx);
                                    onDelete?.call();
                                  },
                                  child: Text('Delete',
                                      style:
                                          TextStyle(color: AppColors.danger)),
                                ),
                              ],
                            ),
                          ),
                          child: Icon(
                            Icons.delete_outline_rounded,
                            size: 16,
                            color: mutedColor.withValues(alpha: 0.6),
                          ),
                        ),
                      ],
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

            final wordCount = content.trim().isEmpty
                ? 0
                : content
                    .trim()
                    .split(RegExp(r'\s+'))
                    .where((w) => w.isNotEmpty)
                    .length;
            final readMins = (wordCount / 200).ceil().clamp(1, 99);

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

// ─────────────────────────────────────────────────────────────────────────────
// COMMUNITY RESPOND SECTION
// Inline reply thread for write backs viewed in CommunityEntryViewer.
// Uses reflection_replies table, distinct from community_comments.
// ─────────────────────────────────────────────────────────────────────────────

class _CommunityRespondSection extends StatelessWidget {
  final List<CommunityComment> replies;
  final bool loading;
  final TextEditingController controller;
  final bool isAnon;
  final bool submitting;
  final bool isDark;
  final Color textColor;
  final Color mutedColor;
  final ValueChanged<bool> onAnonChanged;
  final VoidCallback onSubmit;

  const _CommunityRespondSection({
    required this.replies,
    required this.loading,
    required this.controller,
    required this.isAnon,
    required this.submitting,
    required this.isDark,
    required this.textColor,
    required this.mutedColor,
    required this.onAnonChanged,
    required this.onSubmit,
  });

  @override
  Widget build(BuildContext context) {
    final divColor = isDark ? AppColors.dividerDark : AppColors.dividerLight;
    final cardBg = isDark
        ? Colors.white.withValues(alpha: 0.05)
        : Colors.black.withValues(alpha: 0.03);

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Divider(color: divColor, thickness: 0.5),
        const SizedBox(height: 16),
        Text('Responses',
            style: GoogleFonts.crimsonPro(
                fontSize: 22, fontWeight: FontWeight.w700, color: textColor)),
        const SizedBox(height: 12),
        Container(
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: divColor.withValues(alpha: 0.5)),
          ),
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: controller,
                maxLines: 3,
                minLines: 1,
                style: GoogleFonts.inter(
                    fontSize: 14, color: textColor, height: 1.5),
                decoration: InputDecoration(
                  border: InputBorder.none,
                  contentPadding: EdgeInsets.zero,
                  hintText: 'Your response...',
                  hintStyle: GoogleFonts.inter(
                      fontSize: 14,
                      color: mutedColor,
                      fontStyle: FontStyle.italic),
                ),
              ),
              const SizedBox(height: 6),
              Row(children: [
                GestureDetector(
                  onTap: () => onAnonChanged(!isAnon),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 120),
                      width: 15,
                      height: 15,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(4),
                        color: isAnon ? AppColors.accent : Colors.transparent,
                        border: Border.all(
                            color: isAnon
                                ? AppColors.accent
                                : mutedColor.withValues(alpha: 0.5),
                            width: 1.5),
                      ),
                      child: isAnon
                          ? const Icon(Icons.check,
                              size: 10, color: Colors.white)
                          : null,
                    ),
                    const SizedBox(width: 5),
                    Text('Anonymous',
                        style:
                            GoogleFonts.inter(fontSize: 11, color: mutedColor)),
                  ]),
                ),
                const Spacer(),
                GestureDetector(
                  onTap: submitting ? null : onSubmit,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                    decoration: BoxDecoration(
                      color: AppColors.accent.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                          color: AppColors.accent.withValues(alpha: 0.4)),
                    ),
                    child: submitting
                        ? SizedBox(
                            width: 12,
                            height: 12,
                            child: CircularProgressIndicator(
                                strokeWidth: 1.5, color: AppColors.accent))
                        : Text('Reply',
                            style: GoogleFonts.inter(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: AppColors.accent)),
                  ),
                ),
              ]),
            ],
          ),
        ),
        const SizedBox(height: 14),
        if (loading)
          const Center(child: CircularProgressIndicator())
        else if (replies.isEmpty)
          Text('No responses yet.',
              style: GoogleFonts.crimsonPro(
                  fontSize: 15, fontStyle: FontStyle.italic, color: mutedColor))
        else
          ...replies.map((r) {
            final isSelf = r.userId == CloudflareService.instance.userId;
            return _CommentCard(
              comment: r,
              isDark: isDark,
              textColor: textColor,
              mutedColor: mutedColor,
              currentUserImagePath: isSelf
                  ? context.read<CommunityState>().profileImagePath
                  : null,
            );
          }),
        const SizedBox(height: 24),
      ]),
    );
  }
}
