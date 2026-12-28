import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import '../entry_read/entry_header_image.dart' show headerHeightForRatio;
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../models/reflection.dart';
import '../../models/reading_time.dart';
import '../../models/published_entry.dart';
import '../../models/community_comment.dart';
import '../../widgets/user_avatar.dart';
import 'reply_section.dart';
import '../../models/editor_block.dart';
import '../../providers/app_state.dart';
import '../../providers/palette_state.dart';
import '../../providers/community_state.dart';
import '../../services/cloudflare_service.dart';
import '../../theme/app_colors.dart';

import '../../widgets/shared_widgets.dart';
import '../../widgets/action_pill.dart';
import '../editor/editor_canvas.dart';
import 'community_entry_viewer.dart' show CommunityEntryViewer;
import '../../widgets/share/share_sheet.dart';
import 'reflection_editor_screen.dart';
import 'write_back_sheet.dart';

import 'public_profile_modal.dart';

// ─────────────────────────────────────────────────────────────────────────────
// REFLECTION VIEWER
// Displays a published Reflection with "Reflection on" card above content.
// Actions: Appreciate | Respond | Write Back | Share
// Respond = short reply thread (similar to community comments)
// Write Back = create a new reflection on the same origin
// ─────────────────────────────────────────────────────────────────────────────

class ReflectionViewer extends StatefulWidget {
  final Reflection reflection;
  final PublishedEntry? originEntry; // pre-loaded origin, optional

  const ReflectionViewer({
    super.key,
    required this.reflection,
    this.originEntry,
  });

  /// Shared navigation helper — fetches a reflection by id and pushes its
  /// viewer. Used by every "Inspired by" tap across the app so every entry
  /// point lands on the exact same viewer/record instead of a re-built copy.
  static Future<void> openById(
      BuildContext context, String reflectionId) async {
    final wb = await CloudflareService.instance.getWriteBackById(reflectionId);
    if (wb == null) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('This reply may have been removed or is private.')),
        );
      }
      return;
    }
    if (!context.mounted) return;
    final reflection = Reflection.fromMap(wb);
    Navigator.of(context).push(
      MaterialPageRoute(
          builder: (_) => ReflectionViewer(reflection: reflection)),
    );
  }

  @override
  State<ReflectionViewer> createState() => _ReflectionViewerState();
}

class _ReflectionViewerState extends State<ReflectionViewer> {
  late Reflection _reflection;
  bool _respondOpen = false;
  List<CommunityComment> _replies = [];
  bool _repliesLoading = false;
  final _replyCtrl = TextEditingController();
  bool _replyAnon = false;
  bool _submittingReply = false;
  bool _pillVisible = true;
  Timer? _hideTimer;
  final _scrollCtrl = ScrollController();
  final _readProgress = ValueNotifier<double>(0);
  late final _bodyBlocks = deserializeBlocks(_reflection.blocksJson!)
      .where((b) => b is! ReflectionHeaderBlock)
      .toList();
  bool _hasClapped = false;

  @override
  void initState() {
    super.initState();
    _reflection = widget.reflection;
    _hasClapped = _reflection.hasClapped;
    _schedulePillHide();
    _scrollCtrl.addListener(_onScroll);
    _loadClapState();
  }

  // Reflection.hasClapped is never populated from the server when a
  // Reflection is built via Reflection.fromMap() — it always defaults to
  // false. This re-hydrates the real clapped state from reflection_claps
  // so the appreciate button doesn't visually "reset" every time you revisit.
  Future<void> _loadClapState() async {
    final clapped = await CloudflareService.instance
        .getClappedReflectionIds([_reflection.id]);
    if (mounted) {
      setState(() => _hasClapped = clapped.contains(_reflection.id));
    }
  }

  @override
  void dispose() {
    _replyCtrl.dispose();
    _hideTimer?.cancel();
    _scrollCtrl.dispose();
    _readProgress.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scrollCtrl.hasClients && _scrollCtrl.position.maxScrollExtent > 0) {
      final progress =
          (_scrollCtrl.offset / _scrollCtrl.position.maxScrollExtent)
              .clamp(0.0, 1.0);
      if ((progress - _readProgress.value).abs() > 0.01) {
        _readProgress.value = progress;
      }
    }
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

  void _handleClap() {
    HapticFeedback.lightImpact();
    final was = _hasClapped;
    setState(() => _hasClapped = !_hasClapped);
    context.read<CommunityState>().toggleReflectionClap(_reflection.id, was);
  }

  void _toggleRespond() {
    setState(() => _respondOpen = !_respondOpen);
    if (_respondOpen && _replies.isEmpty) _loadReplies();
  }

  Future<void> _loadReplies() async {
    setState(() => _repliesLoading = true);
    final replies =
        await CloudflareService.instance.getReflectionReplies(_reflection.id);
    if (mounted) {
      final state = context.read<CommunityState>();
      setState(() {
        _replies = replies.where((r) => !state.isBlocked(r.userId)).toList();
        _repliesLoading = false;
      });
    }
  }

  Future<void> _submitReply() async {
    final body = _replyCtrl.text.trim();
    if (body.isEmpty || _submittingReply) return;
    setState(() => _submittingReply = true);
    final ok = await context.read<CommunityState>().sendReply(
          _reflection.id,
          body,
          anonymous: _replyAnon,
        );
    if (ok && mounted) {
      _replyCtrl.clear();
      await _loadReplies();
    }
    if (mounted) setState(() => _submittingReply = false);
  }

  void _showShareSheetForReflection(BuildContext context) {
    final dark = context.read<AppState>().isDarkMode;
    final profileImagePath = context.read<CommunityState>().profileImagePath;
    final asPublished = PublishedEntry(
      id: _reflection.id,
      userId: _reflection.userId,
      title: _reflection.title,
      content: _reflection.content,
      blocksJson: _reflection.blocksJson,
      isAnonymous: _reflection.isAnonymous,
      displayName: _reflection.displayName,
      headerImage: _reflection.headerImage,
      category: _reflection.category,
    );
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => SanctuaryShareSheet(
          entry: asPublished,
          isDark: dark,
          profileImagePath:
              asPublished.userId == CloudflareService.instance.userId
                  ? profileImagePath
                  : null),
    );
  }

  void _openWriteBack() {
    // Build a synthetic PublishedEntry for the origin
    final origin = widget.originEntry ??
        PublishedEntry(
          id: _reflection.originEntryId,
          userId: '',
          title: _reflection.originTitle ?? '',
          content: _reflection.originExcerpt ?? '',
          displayName: _reflection.originAuthor,
          headerImage: _reflection.originHeaderImage,
        );
    WriteBackSheet.show(
      context,
      entry: origin,
      inspirationReflection: _reflection,
    );
  }

  @override
  Widget build(BuildContext context) {
    final dark = context.watch<AppState>().isDarkMode;
    final bg = context.watch<PaletteState>().backgroundFor(dark);
    final textColor = AppColors.readableText(bg);
    final mutedColor = AppColors.readableMuted(bg);
    final fontName = context.watch<AppState>().preferredFont;
    final topPad = MediaQuery.of(context).padding.top;
    final botPad = MediaQuery.of(context).padding.bottom;

    return GestureDetector(
      onHorizontalDragEnd: (d) {
        if ((d.primaryVelocity ?? 0) > 300) Navigator.of(context).pop();
      },
      child: Scaffold(
        backgroundColor: bg,
        body: Stack(
          children: [
            // Progress bar
            Positioned(
              top: 0,
              left: 0,
              child: ValueListenableBuilder<double>(
                valueListenable: _readProgress,
                builder: (context, progress, _) => Container(
                  height: 2.5,
                  width: MediaQuery.sizeOf(context).width * progress,
                  color: AppColors.ink.withValues(alpha: 0.7),
                ),
              ),
            ),

            SingleChildScrollView(
              controller: _scrollCtrl,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Builder(builder: (_) {
                    final hasHeader = _reflection.headerImage != null &&
                        _reflection.headerImage!.isNotEmpty &&
                        File(_reflection.headerImage!).existsSync();
                    if (hasHeader) {
                      final imageH = headerHeightForRatio(
                          MediaQuery.of(context).size.width,
                          _reflection.headerImageRatio);
                      if (imageH == null) {
                        return Image.file(
                          File(_reflection.headerImage!),
                          width: double.infinity,
                          fit: BoxFit.fitWidth,
                          alignment: Alignment.topCenter,
                          errorBuilder: (_, __, ___) =>
                              SizedBox(height: topPad + 60),
                        );
                      }
                      return Image.file(
                        File(_reflection.headerImage!),
                        width: double.infinity,
                        height: imageH,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) =>
                            SizedBox(height: topPad + 60),
                      );
                    }
                    return SizedBox(height: topPad + 60);
                  }),

                  const SizedBox(height: 8),

                  // ── Title ──────────────────────────────────────────
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Text(
                      _reflection.title.isEmpty
                          ? 'Untitled'
                          : _reflection.title,
                      style: GoogleFonts.crimsonPro(
                          fontSize: 32,
                          fontWeight: FontWeight.w700,
                          color: textColor,
                          height: 1.15,
                          letterSpacing: -0.3),
                    ),
                  ),

                  // ── Author row ──────────────────────────────────────
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
                    child: GestureDetector(
                      onTap: !_reflection.isAnonymous
                          ? () => PublicProfileModal.show(
                                context,
                                userId: _reflection.userId,
                                displayName: _reflection.authorLabel,
                                imageUrl: _reflection.authorImageUrl,
                              )
                          : null,
                      child: Row(
                        children: [
                          AvatarImage(
                            style: AvatarStyle.reply,
                            name: _reflection.authorLabel,
                            size: 36,
                            imagePath: (_reflection.userId ==
                                    CloudflareService.instance.userId)
                                ? context
                                    .watch<CommunityState>()
                                    .profileImagePath
                                : null,
                            imageUrl: (_reflection.userId ==
                                    CloudflareService.instance.userId)
                                ? null
                                : _reflection.authorImageUrl,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(_reflection.authorLabel,
                                    style: GoogleFonts.inter(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                        color: textColor)),
                                Text(
                                  '${readingTime(countWords(_reflection.content))}  ·  ${_formatDate(_reflection.createdAt)}',
                                  style: GoogleFonts.inter(
                                      fontSize: 12, color: mutedColor),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(height: 20),

                  // ── Reflection on card — below title/author, never above ──
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: ReflectionOnCard(
                      originEntry: widget.originEntry ??
                          PublishedEntry(
                            id: _reflection.originEntryId,
                            userId: '',
                            title: _reflection.originTitle ?? '',
                            content: _reflection.originExcerpt ?? '',
                            displayName: _reflection.originAuthor,
                            headerImage: _reflection.originHeaderImage,
                          ),
                      inspirationId: _reflection.inspirationId,
                      inspirationAuthor: _reflection.inspirationAuthor,
                      inspirationTitle: _reflection.inspirationTitle,
                      onTapInspiration: (id) =>
                          ReflectionViewer.openById(context, id),
                      dark: dark,
                      textColor: textColor,
                      mutedColor: mutedColor,
                      onTapOrigin: () async {
                        if (widget.originEntry != null) {
                          Navigator.of(context).push(MaterialPageRoute(
                            builder: (_) => CommunityEntryViewer(
                                entry: widget.originEntry!),
                          ));
                        } else {
                          final orig = await CloudflareService.instance
                              .getPublishedEntry(_reflection.originEntryId);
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
                        }
                      },
                    ),
                  ),

                  // Private reflection notice
                  if (_reflection.isPrivate)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: AppColors.ink.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                              color: AppColors.ink.withValues(alpha: 0.25)),
                        ),
                        child: Row(children: [
                          Icon(Icons.lock_outline_rounded,
                              size: 14,
                              color: AppColors.ink.withValues(alpha: 0.8)),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Private reply: only you and the author of '
                              'the original piece can see this. They can appreciate '
                              'and respond, but cannot edit or delete it.',
                              style: GoogleFonts.inter(
                                  fontSize: 11,
                                  color: AppColors.ink.withValues(alpha: 0.85),
                                  height: 1.4),
                            ),
                          ),
                        ]),
                      ),
                    ),

                  // Divider
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 18, 24, 0),
                    child: Container(
                      height: 0.5,
                      color:
                          dark ? AppColors.dividerDark : AppColors.dividerLight,
                    ),
                  ),

                  // ── Body ───────────────────────────────────────────
                  Padding(
                    padding: EdgeInsets.fromLTRB(24, 20, 24, botPad + 100),
                    child: _buildBody(dark, fontName, textColor),
                  ),

                  // ── Respond section ─────────────────────────────────
                  if (_respondOpen)
                    ReplySection(
                      buildReply: (reply) => _ReplyCard(
                        reply: reply,
                        textColor: textColor,
                        mutedColor: mutedColor,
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

                  SizedBox(height: botPad + 80),
                ],
              ),
            ),

            // ── Action pill ─────────────────────────────────────────
            Positioned(
              bottom: botPad + 28,
              left: 0,
              right: 0,
              child: AnimatedOpacity(
                opacity: _pillVisible ? 1.0 : 0.0,
                duration: const Duration(milliseconds: 400),
                child: IgnorePointer(
                  ignoring: !_pillVisible,
                  child: Center(
                    child: ActionPill(
                      hasClapped: _hasClapped,
                      onClap: _handleClap,
                      onRespond: _toggleRespond,
                      respondActive: _respondOpen,
                      onWriteBack:
                          _reflection.isPrivate ? null : _openWriteBack,
                      onShare: _reflection.isPrivate
                          ? null
                          : () => _showShareSheetForReflection(context),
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

  Widget _buildBody(bool dark, String fontName, Color textColor) {
    if (_reflection.blocksJson != null && _reflection.blocksJson!.isNotEmpty) {
      // ReflectionHeaderBlock is already rendered as ReflectionOnCard above —
      // filter it from blocks to prevent the double "Reflection on" card.
      final blocks = _bodyBlocks;
      return BlocksReadView(
        blocks: blocks,
        isDark: dark,
        textAlignment: 'left',
        fontName: fontName,
        onTapInspirationReflection: (id) =>
            ReflectionViewer.openById(context, id),
      );
    }
    if (_reflection.content.isNotEmpty) {
      return CadmusMarkdownBody(data: _reflection.content, selectable: true);
    }
    return const SizedBox.shrink();
  }

  String _formatDate(DateTime dt) {
    final d = DateTime.now().difference(dt);
    if (d.inDays < 1) return 'Today';
    if (d.inDays < 7) return DateFormat('EEEE').format(dt);
    return DateFormat('MMM d, yyyy').format(dt);
  }
}

class _ReplyCard extends StatelessWidget {
  final CommunityComment reply;
  final Color textColor;
  final Color mutedColor;

  const _ReplyCard(
      {required this.reply, required this.textColor, required this.mutedColor});

  @override
  Widget build(BuildContext context) {
    final isSelf = reply.userId == CloudflareService.instance.userId;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        GestureDetector(
          onTap: () => PublicProfileModal.show(
            context,
            userId: reply.userId,
            displayName: reply.authorLabel,
            imageUrl: reply.profileImagePath,
          ),
          child: AvatarImage(
            style: AvatarStyle.reply,
            name: reply.authorLabel,
            size: 28,
            imagePath: isSelf
                ? context.watch<CommunityState>().profileImagePath
                : null,
            imageUrl: isSelf ? null : reply.profileImagePath,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Text(reply.authorLabel,
                  style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: textColor)),
              const SizedBox(width: 6),
              Text(_ago(reply.createdAt),
                  style: GoogleFonts.inter(fontSize: 11, color: mutedColor)),
            ]),
            const SizedBox(height: 3),
            Text(reply.body,
                style: GoogleFonts.inter(
                    fontSize: 14,
                    color: textColor.withValues(alpha: 0.85),
                    height: 1.5)),
          ]),
        ),
      ]),
    );
  }

  String _ago(DateTime dt) {
    final d = DateTime.now().difference(dt);
    if (d.inMinutes < 60) return '${d.inMinutes}m';
    if (d.inHours < 24) return '${d.inHours}h';
    return '${d.inDays}d';
  }
}
