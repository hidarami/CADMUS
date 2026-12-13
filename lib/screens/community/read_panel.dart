import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../config/labels.dart';
import '../../models/featured_ranking.dart';
import '../../models/published_entry.dart';
import '../../providers/app_state.dart';
import '../../providers/community_state.dart';
import '../../services/cloudflare_service.dart';
import '../../theme/app_colors.dart';
import '../../theme/motion.dart';
import '../../widgets/spring_segmented.dart';
import '../../widgets/user_avatar.dart';
import 'community_entry_viewer.dart';
import 'community_panel.dart';

// ─────────────────────────────────────────────────────────────────────────────
// READ PANEL
// The community home. One hero per screen: the featured piece as a full-width
// ink block with an S-curve bottom edge. Below it, a spring segmented control
// (For you · Recent · Saved), a Publish pill, a fade-edged category chip row,
// and the feed as squircle cards. Bicolor only — ink and paper, greys are ink
// or paper at reduced strength.
// ─────────────────────────────────────────────────────────────────────────────

String _readTime(String content) {
  final words = featuredWordCount(content);
  if (words == 0) return '1 min read';
  return '${(words / 200).ceil().clamp(1, 99)} min read';
}

String _relativeDate(DateTime dt) {
  final diff = DateTime.now().difference(dt);
  if (diff.inMinutes < 60) return 'Just now';
  if (diff.inHours < 24) return 'Today';
  if (diff.inDays == 1) return 'Yesterday';
  if (diff.inDays < 7) return '${diff.inDays}d ago';
  return DateFormat('MMM d').format(dt);
}

class ReadPanel extends StatefulWidget {
  const ReadPanel({super.key, required this.onInvertedChanged});

  /// Reports whether the ink hero is currently under the persistent top
  /// bar, so HomeScreen can flip the sun/moon glyph to the paper colour.
  final ValueChanged<bool> onInvertedChanged;

  @override
  State<ReadPanel> createState() => _ReadPanelState();
}

class _ReadPanelState extends State<ReadPanel>
    with AutomaticKeepAliveClientMixin {
  final ScrollController _scroll = ScrollController();
  bool _initialized = false;
  bool _inverted = false;
  int _segment = 0; // 0 For you · 1 Recent · 2 Saved
  String _selectedCategory = 'All';

  static const _segments = [
    Labels.segmentForYou,
    Labels.segmentRecent,
    Labels.segmentSaved,
  ];

  @override
  bool get wantKeepAlive => true;

  double _heroHeight(BuildContext context) =>
      (MediaQuery.sizeOf(context).height * 0.42).clamp(300.0, 440.0);

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) => _init());
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!mounted) return;
    final topPad = MediaQuery.of(context).padding.top;
    final threshold = _heroHeight(context) - (topPad + 64);
    final v = _scroll.offset < threshold;
    if (v != _inverted) {
      _inverted = v;
      widget.onInvertedChanged(v);
    }
  }

  Future<void> _init() async {
    if (_initialized) return;
    _initialized = true;
    // At rest the hero is under the top bar, so report inverted up front;
    // _onScroll keeps it correct from there.
    _inverted = true;
    widget.onInvertedChanged(true);
    final state = context.read<CommunityState>();
    await state.loadProfile();
    await state.loadBlocks();
    await state.loadBookmarks();
    await state.loadFeed();
    await state.loadFeatured();
  }

  void _openEntry(PublishedEntry entry) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => CommunityEntryViewer(entry: entry)),
    );
  }

  /// Opens a piece from Saved / Continue reading. Those may be backed only
  /// by a local snapshot (title + excerpt), so fetch the full piece first
  /// and fall back to the snapshot when offline.
  Future<void> _openSaved(PublishedEntry entry) async {
    PublishedEntry? full;
    try {
      full = await CloudflareService.instance.getPublishedEntry(entry.id);
    } catch (_) {
      full = null;
    }
    if (!mounted) return;
    _openEntry(full ?? entry);
  }

  void _openPublishSheet() {
    if (!CloudflareService.instance.isAuthenticated) {
      _showAuthSheet();
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => PublishSheet(
        entries: context.read<AppState>().currentEntries,
        onPublish: (entry, isAnon, displayName, category) async {
          Navigator.pop(context);
          final ok = await context.read<CommunityState>().publishEntry(
                entry: entry,
                isAnonymous: isAnon,
                displayName: displayName,
                category: category,
              );
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content:
                  Text(ok ? 'Published to community.' : 'Failed to publish.'),
            ));
          }
        },
      ),
    );
  }

  void _showAuthSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => AuthSheet(
        onSuccess: () {
          Navigator.pop(context);
          context.read<CommunityState>().loadProfile();
          context.read<CommunityState>().loadMyPosts();
          setState(() {});
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final state = context.watch<CommunityState>();
    final muted = AppColors.ink.withValues(alpha: 0.58);

    if (!CloudflareService.instance.isConfigured) {
      return const _SetupRequired();
    }

    final feed = state.feed;
    // The server ranking is the same for every viewer; the client pick over
    // the loaded feed is the offline fallback (and covers the first frame
    // before loadFeatured answers).
    final clientPick = pickFeatured(feed);
    final heroEntry = state.featuredEntry ?? clientPick?.entry;
    final pick = heroEntry == null
        ? null
        : FeaturedPick(
            entry: heroEntry,
            reason: state.featuredReason ??
                clientPick?.reason ??
                Labels.featuredNew,
            score: clientPick?.score ?? 0,
          );

    final filtered = _selectedCategory == 'All'
        ? feed
        : feed
            .where((e) =>
                (e.category ?? '').toLowerCase() ==
                _selectedCategory.toLowerCase())
            .toList();

    final List<PublishedEntry> items;
    if (_segment == 2) {
      items = state.bookmarkedEntries;
    } else if (_segment == 1) {
      items = filtered;
    } else {
      items = pick == null
          ? filtered
          : filtered.where((e) => e.id != pick.entry.id).toList();
    }

    final heroH = _heroHeight(context);
    final topPad = MediaQuery.of(context).padding.top;

    return RefreshIndicator(
      onRefresh: () async {
        await state.loadFeed(refresh: true);
        await state.loadBookmarks();
        await state.loadFeatured();
      },
      child: CustomScrollView(
        controller: _scroll,
        physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics()),
        slivers: [
          SliverToBoxAdapter(
            child: ClipPath(
              clipper: const SCurveHeaderClipper(),
              child: SizedBox(
                height: heroH,
                child: _FeaturedHero(
                  pick: pick,
                  loading: state.feedLoading && feed.isEmpty,
                  topInset: topPad + 64,
                  onOpen: pick == null ? null : () => _openEntry(pick.entry),
                  onPublish: _openPublishSheet,
                ),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
              child: Row(
                children: [
                  Expanded(
                    child: SpringSegmentedControl(
                      labels: _segments,
                      index: _segment,
                      onChanged: (i) => setState(() => _segment = i),
                    ),
                  ),
                  const SizedBox(width: 10),
                  _PublishPill(onTap: _openPublishSheet),
                ],
              ),
            ),
          ),
          if (_segment != 2)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.only(top: 14),
                child: _CategoryChips(
                  selected: _selectedCategory,
                  onChanged: (c) => setState(() => _selectedCategory = c),
                ),
              ),
            ),
          if (_segment == 2 && state.continueReading.isNotEmpty) ...[
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 10),
                child: Text(
                  Labels.continueReading,
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppColors.ink,
                  ),
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: SizedBox(
                height: 124,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  itemCount: state.continueReading.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 12),
                  itemBuilder: (_, i) {
                    final (entry, progress) = state.continueReading[i];
                    return _ContinueCard(
                      entry: entry,
                      progress: progress,
                      onTap: () => _openSaved(entry),
                    );
                  },
                ),
              ),
            ),
          ],
          if (state.feedLoading && feed.isEmpty && _segment != 2)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: Center(child: CircularProgressIndicator()),
            )
          else if (items.isEmpty &&
              !(_segment == 2 && state.continueReading.isNotEmpty))
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(32, 48, 32, 0),
                child: Text(
                  _segment == 2
                      ? 'Nothing saved yet.\nTap the bookmark on any piece to keep it here.'
                      : 'Nothing here yet.',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.crimsonPro(
                    fontSize: 17,
                    fontStyle: FontStyle.italic,
                    color: muted,
                    height: 1.5,
                  ),
                ),
              ),
            )
          else if (items.isNotEmpty)
            SliverList.builder(
              itemCount: items.length,
              itemBuilder: (ctx, i) {
                final entry = items[i];
                return Padding(
                  padding: EdgeInsets.fromLTRB(
                      20, _segment == 2 && state.continueReading.isNotEmpty ? 16 : 0, 20, 12),
                  child: _ReadEntryCard(
                    entry: entry,
                    onTap: () =>
                        _segment == 2 ? _openSaved(entry) : _openEntry(entry),
                  ),
                );
              },
            ),
          if (_segment != 2 && state.hasMore && feed.isNotEmpty)
            const SliverToBoxAdapter(child: _LoadMoreSentinel()),
          const SliverToBoxAdapter(child: SizedBox(height: 110)),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// FEATURED HERO
// ─────────────────────────────────────────────────────────────────────────────

class _FeaturedHero extends StatelessWidget {
  const _FeaturedHero({
    required this.pick,
    required this.loading,
    required this.topInset,
    required this.onOpen,
    required this.onPublish,
  });

  final FeaturedPick? pick;
  final bool loading;
  final double topInset;
  final VoidCallback? onOpen;
  final VoidCallback onPublish;

  @override
  Widget build(BuildContext context) {
    final ink = AppColors.ink;
    final paper = AppColors.paper;
    final entry = pick?.entry;

    final content = Padding(
      padding: EdgeInsets.fromLTRB(24, topInset, 24, 40),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Spacer(),
          if (entry == null) ...[
            Text(
              Labels.tabRead.toUpperCase(),
              style: GoogleFonts.inter(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.8,
                color: paper.withValues(alpha: 0.65),
              ),
            ),
            const SizedBox(height: 10),
            if (loading)
              SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                    strokeWidth: 1.5, color: paper.withValues(alpha: 0.7)),
              )
            else ...[
              Text(
                Labels.nothingSharedYet,
                style: GoogleFonts.crimsonPro(
                  fontSize: 28,
                  fontWeight: FontWeight.w700,
                  color: paper,
                  height: 1.15,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Be the first to share a piece.',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  color: paper.withValues(alpha: 0.75),
                ),
              ),
              const SizedBox(height: 16),
              Pressable(
                onTap: onPublish,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                  decoration: BoxDecoration(
                    color: paper,
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    Labels.actionPublish,
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: ink,
                    ),
                  ),
                ),
              ),
            ],
          ] else ...[
            Text(
              pick!.reason.toUpperCase(),
              style: GoogleFonts.inter(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.8,
                color: paper.withValues(alpha: 0.65),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              entry.title.isEmpty
                  ? entry.preview(60).split('\n').first
                  : entry.title,
              style: GoogleFonts.crimsonPro(
                fontSize: 29,
                fontWeight: FontWeight.w700,
                color: paper,
                height: 1.12,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            if (entry.content.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                entry.preview(110),
                style: GoogleFonts.inter(
                  fontSize: 13,
                  color: paper.withValues(alpha: 0.75),
                  height: 1.45,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
            const SizedBox(height: 16),
            Row(
              children: [
                UserAvatar(
                  name: entry.authorLabel,
                  userId: entry.userId,
                  remoteImageUrl: entry.authorImageUrl,
                  size: 30,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        entry.authorLabel,
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: paper,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        _readTime(entry.content),
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          color: paper.withValues(alpha: 0.65),
                        ),
                      ),
                    ],
                  ),
                ),
                Pressable(
                  onTap: onOpen,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 22, vertical: 10),
                    decoration: BoxDecoration(
                      color: paper,
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      Labels.actionRead,
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: ink,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );

    return ColoredBox(
      color: ink,
      child: entry == null
          ? content
          : Pressable(onTap: onOpen, child: content),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// PUBLISH PILL
// ─────────────────────────────────────────────────────────────────────────────

class _PublishPill extends StatelessWidget {
  const _PublishPill({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      child: Container(
        height: 46,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          color: AppColors.ink,
          borderRadius: BorderRadius.circular(99),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.add_rounded, size: 16, color: AppColors.paper),
            const SizedBox(width: 4),
            Text(
              Labels.actionPublish,
              style: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.paper,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// CATEGORY CHIPS
// ─────────────────────────────────────────────────────────────────────────────

class _CategoryChips extends StatelessWidget {
  const _CategoryChips({required this.selected, required this.onChanged});

  final String selected;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final ink = AppColors.ink;
    final paper = AppColors.paper;
    final cats = Labels.readCategories;
    return SizedBox(
      height: 36,
      child: ShaderMask(
        // Fade the right edge so a half-visible chip reads as "scrollable"
        // instead of just clipped.
        shaderCallback: (bounds) => LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [
            Colors.black,
            Colors.black,
            Colors.transparent,
          ],
          stops: const [0.0, 0.88, 1.0],
        ).createShader(bounds),
        blendMode: BlendMode.dstIn,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.only(left: 20, right: 24),
          itemCount: cats.length,
          separatorBuilder: (_, __) => const SizedBox(width: 8),
          itemBuilder: (_, i) {
            final cat = cats[i];
            final isSel = cat == selected;
            return GestureDetector(
              onTap: () => onChanged(cat),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: isSel ? ink : ink.withValues(alpha: 0.04),
                  borderRadius: BorderRadius.circular(99),
                  border: Border.all(
                    color: isSel
                        ? ink
                        : ink.withValues(alpha: 0.12),
                    width: 1,
                  ),
                ),
                child: Text(
                  cat,
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    fontWeight:
                        isSel ? FontWeight.w600 : FontWeight.w400,
                    color: isSel ? paper : ink.withValues(alpha: 0.6),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// FEED CARD
// ─────────────────────────────────────────────────────────────────────────────

class _ReadEntryCard extends StatelessWidget {
  const _ReadEntryCard({required this.entry, required this.onTap});

  final PublishedEntry entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ink = AppColors.ink;
    final muted = ink.withValues(alpha: 0.58);
    final state = context.watch<CommunityState>();
    final author = entry.isOwner
        ? (state.profileDisplayName ?? entry.authorLabel)
        : entry.authorLabel;
    final bookmarked = state.isBookmarked(entry.id);
    final progress = state.readProgress[entry.id] ?? 0.0;
    final showProgress = progress >= 0.03 && progress <= 0.97;
    final hasImage = entry.headerImage != null &&
        entry.headerImage!.isNotEmpty &&
        File(entry.headerImage!).existsSync();

    return Surface(
      radius: 20,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (hasImage) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.file(
                File(entry.headerImage!),
                height: 130,
                width: double.infinity,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => const SizedBox.shrink(),
              ),
            ),
            const SizedBox(height: 12),
          ],
          Row(
            children: [
              if (entry.category != null && entry.category!.isNotEmpty)
                Flexible(
                  child: Text(
                    entry.category!.toUpperCase(),
                    style: GoogleFonts.inter(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.1,
                      color: ink.withValues(alpha: 0.55),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              const Spacer(),
              Text(
                _relativeDate(entry.createdAt),
                style: GoogleFonts.inter(fontSize: 10, color: muted),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            entry.title.isEmpty ? entry.preview(60).split('\n').first : entry.title,
            style: GoogleFonts.crimsonPro(
              fontSize: 19,
              fontWeight: FontWeight.w700,
              color: ink,
              height: 1.2,
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          if (entry.content.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              entry.preview(95),
              style: GoogleFonts.inter(
                fontSize: 12.5,
                color: muted,
                height: 1.45,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
          const SizedBox(height: 10),
          Container(
            height: 1,
            color: ink.withValues(alpha: 0.08),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              UserAvatar(
                name: author,
                userId: entry.userId,
                remoteImageUrl: entry.authorImageUrl,
                size: 22,
              ),
              const SizedBox(width: 7),
              Flexible(
                child: Text(
                  author,
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: ink,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                _readTime(entry.content),
                style: GoogleFonts.inter(fontSize: 11, color: muted),
              ),
              const Spacer(),
              GestureDetector(
                onTap: () {
                  HapticFeedback.lightImpact();
                  context.read<CommunityState>().toggleClap(entry.id);
                },
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        entry.hasClapped
                            ? Icons.favorite_rounded
                            : Icons.favorite_border_rounded,
                        size: 16,
                        color: entry.hasClapped
                            ? ink
                            : muted.withValues(alpha: 0.8),
                      ),
                      const SizedBox(width: 3),
                      Text(
                        '${entry.clapCount}',
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          color: entry.hasClapped ? ink : muted,
                          fontWeight: entry.hasClapped
                              ? FontWeight.w600
                              : FontWeight.w400,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              GestureDetector(
                onTap: () {
                  HapticFeedback.lightImpact();
                  context
                      .read<CommunityState>()
                      .toggleBookmark(entry.id, entry: entry);
                },
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Icon(
                    bookmarked
                        ? Icons.bookmark_rounded
                        : Icons.bookmark_border_rounded,
                    size: 17,
                    color: bookmarked ? ink : muted.withValues(alpha: 0.8),
                  ),
                ),
              ),
            ],
          ),
          if (showProgress) ...[
            const SizedBox(height: 8),
            _ProgressBar(progress: progress),
          ],
        ],
      ),
    );
  }
}

/// A thin ink progress line: full-strength ink for the part read, faint
/// ink for the rest. Used on feed cards and Continue reading cards.
class _ProgressBar extends StatelessWidget {
  const _ProgressBar({required this.progress});

  final double progress;

  @override
  Widget build(BuildContext context) {
    final ink = AppColors.ink;
    return ClipRRect(
      borderRadius: BorderRadius.circular(2),
      child: SizedBox(
        height: 3,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: ink.withValues(alpha: 0.12)),
            FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: progress.clamp(0.0, 1.0),
              child: ColoredBox(color: ink),
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// CONTINUE READING CARD
// ─────────────────────────────────────────────────────────────────────────────

class _ContinueCard extends StatelessWidget {
  const _ContinueCard({
    required this.entry,
    required this.progress,
    required this.onTap,
  });

  final PublishedEntry entry;
  final double progress;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ink = AppColors.ink;
    final muted = ink.withValues(alpha: 0.58);
    return SizedBox(
      width: 248,
      child: Surface(
        radius: 18,
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              entry.title.isEmpty
                  ? entry.preview(60).split('\n').first
                  : entry.title,
              style: GoogleFonts.crimsonPro(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: ink,
                height: 1.15,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 4),
            Text(
              entry.authorLabel,
              style: GoogleFonts.inter(fontSize: 11, color: muted),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const Spacer(),
            _ProgressBar(progress: progress),
            const SizedBox(height: 6),
            Text(
              '${(progress * 100).round()}% read',
              style: GoogleFonts.inter(fontSize: 10, color: muted),
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// PAGINATION SENTINEL
// ─────────────────────────────────────────────────────────────────────────────

class _LoadMoreSentinel extends StatefulWidget {
  const _LoadMoreSentinel();

  @override
  State<_LoadMoreSentinel> createState() => _LoadMoreSentinelState();
}

class _LoadMoreSentinelState extends State<_LoadMoreSentinel> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final state = context.read<CommunityState>();
      if (!state.feedLoading && state.hasMore) state.loadFeed();
    });
  }

  @override
  Widget build(BuildContext context) {
    final muted = AppColors.ink.withValues(alpha: 0.5);
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Center(
        child: SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(strokeWidth: 1.5, color: muted),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// SETUP REQUIRED (no Worker configured at build time)
// ─────────────────────────────────────────────────────────────────────────────

class _SetupRequired extends StatelessWidget {
  const _SetupRequired();

  @override
  Widget build(BuildContext context) {
    final ink = AppColors.ink;
    final muted = ink.withValues(alpha: 0.58);
    final topPadding = MediaQuery.of(context).padding.top;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(32, topPadding + 80, 32, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              Labels.tabRead,
              style: GoogleFonts.crimsonPro(
                fontSize: 30,
                fontWeight: FontWeight.w700,
                color: ink,
              ),
            ),
            const SizedBox(height: 32),
            Icon(Icons.cloud_off_rounded,
                size: 48, color: muted.withValues(alpha: 0.4)),
            const SizedBox(height: 16),
            Text(
              'Cloud backend not configured.',
              style: GoogleFonts.inter(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: ink,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Community features need a Cadmus Worker API.\nSet CLOUDFLARE_API_URL at build time\n(see CLOUDFLARE_SETUP.md).',
              style: GoogleFonts.inter(
                  fontSize: 13, color: muted, height: 1.6),
            ),
          ],
        ),
      ),
    );
  }
}
