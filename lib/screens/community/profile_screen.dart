import 'dart:io';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../config/labels.dart';
import '../../models/published_entry.dart';
import '../../providers/community_state.dart';
import '../../services/cloudflare_service.dart';
import '../../services/image_service.dart';
import '../../services/permission_service.dart';
import '../../theme/app_colors.dart';
import '../../theme/motion.dart';
import '../../widgets/spring_segmented.dart';
import '../../widgets/user_avatar.dart';
import 'community_entry_viewer.dart';
import 'public_profile_modal.dart';
import 'reflection_viewer.dart';

// ─────────────────────────────────────────────────────────────────────────────
// YOU (profile)
// The portrait straddles a symmetrical paper arch. A single overflow
// holds the edit actions above Publications, Saved and Replies.

// ─────────────────────────────────────────────────────────────────────────────

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  bool _initialized = false;
  int _segment = 0; // 0 Publications · 1 Saved · 2 Replies

  static const _segments = [
    'Publications',
    Labels.segmentSaved,
    Labels.replies,
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _init());
  }

  Future<void> _init() async {
    if (_initialized) return;
    _initialized = true;
    final state = context.read<CommunityState>();
    await state.loadProfile();
    await state.loadBlocks();
    await state.loadBookmarks();
    if (CloudflareService.instance.isAuthenticated) {
      await state.loadMyPosts();
      await state.loadReceivedWriteBacks();
      if (state.feed.isEmpty) await state.loadFeed();
    }
    if (mounted) setState(() {});
  }

  Future<void> _pickProfileImage() async {
    final ok = await PermissionService.instance.ensurePhotos(context);
    if (!ok || !mounted) return;
    final path = await ImageService.instance.pickAndSave(
      context: context,
      allowCrop: true,
      cropAspectRatioX: 1,
      cropAspectRatioY: 1,
    );
    if (path != null && mounted) {
      await context.read<CommunityState>().saveProfile(imagePath: path);
    }
  }

  Future<void> _pickBannerImage() async {
    final ok = await PermissionService.instance.ensurePhotos(context);
    if (!ok || !mounted) return;
    final path = await ImageService.instance.pickAndSave(
      context: context,
      allowCrop: true,
      cropAspectRatioX: 16,
      cropAspectRatioY: 9,
    );
    if (path != null && mounted) {
      await context.read<CommunityState>().saveProfile(bannerPath: path);
    }
  }

  Future<void> _confirmSignOut() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.paper,
        shape: Squircle.border(20),
        title: const Text('Sign out?'),
        content: const Text(
          'You can sign back in any time. Your pieces stay on this device.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('Sign Out', style: TextStyle(color: AppColors.ink)),
          ),
        ],
      ),
    );
    if (ok == true) {
      await CloudflareService.instance.signOut();
      if (!mounted) return;
      final state = context.read<CommunityState>();
      await state.loadProfile();
      await state.loadMyPosts();
      await state.loadReceivedWriteBacks();
      if (mounted) setState(() {});
    }
  }

  Future<void> _showOverflow(BuildContext anchorContext) async {
    final box = anchorContext.findRenderObject() as RenderBox?;
    if (box == null) return;
    final authenticated = CloudflareService.instance.isAuthenticated;
    final action = await showMenu<String>(
      context: context,
      color: AppColors.paper,
      position: RelativeRect.fromRect(
        Rect.fromLTWH(box.localToGlobal(Offset.zero).dx,
            box.localToGlobal(Offset.zero).dy, box.size.width, box.size.height),
        Offset.zero & MediaQuery.sizeOf(context),
      ),
      items: [
        const PopupMenuItem(value: 'name', child: Text('Edit name')),
        const PopupMenuItem(value: 'bio', child: Text('Edit bio')),
        const PopupMenuItem(value: 'photo', child: Text('Change photo')),
        const PopupMenuItem(value: 'banner', child: Text('Change banner')),
        if (authenticated)
          const PopupMenuItem(value: 'signout', child: Text('Sign out')),
      ],
    );
    if (!mounted || action == null) return;
    final state = context.read<CommunityState>();
    switch (action) {
      case 'name':
        await _NameEditDialog.show(context, state);
      case 'bio':
        await _BioEditDialog.show(context, state);
      case 'photo':
        await _pickProfileImage();
      case 'banner':
        await _pickBannerImage();
      case 'signout':
        await _confirmSignOut();
    }
  }

  /// Opens a piece, fetching the full server copy first when the local one
  /// may only be a saved snapshot (title + excerpt).
  Future<void> _openEntryFull(PublishedEntry entry) async {
    PublishedEntry? full;
    try {
      full = await CloudflareService.instance.getPublishedEntry(entry.id);
    } catch (_) {
      full = null;
    }
    if (!mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute(
          builder: (_) => CommunityEntryViewer(entry: full ?? entry)),
    );
  }

  void _openEntry(PublishedEntry entry) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => CommunityEntryViewer(entry: entry)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ink = AppColors.ink;
    final paper = AppColors.paper;
    final communityState = context.watch<CommunityState>();
    final topPad = MediaQuery.of(context).padding.top;

    final displayName = communityState.profileDisplayName ??
        (CloudflareService.instance.userEmail?.split('@').first ?? 'You');
    final email = CloudflareService.instance.userEmail ?? '';
    final handle = email.isEmpty
        ? ''
        : '@${email.split('@').first.toLowerCase().replaceAll(RegExp(r'[^a-z0-9_]'), '')}';
    final bannerPath = communityState.profileBannerPath;
    final hasBanner = bannerPath != null &&
        bannerPath.isNotEmpty &&
        File(bannerPath).existsSync();
    final publications = communityState.myPosts;
    final appreciationsTotal =
        publications.fold<int>(0, (sum, p) => sum + p.clapCount);
    final bio = communityState.profileBio;
    final authenticated = CloudflareService.instance.isAuthenticated;

    return Scaffold(
      backgroundColor: paper,
      body: GestureDetector(
        onHorizontalDragEnd: (d) {
          if ((d.primaryVelocity ?? 0) > 300 && Navigator.canPop(context)) {
            Navigator.of(context).pop();
          }
        },
        child: CustomScrollView(
          physics: const ClampingScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(
              child: Stack(
                alignment: Alignment.topCenter,
                children: [
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    height: topPad + 184,
                    child: ClipPath(
                      clipper: const ProfileArchClipper(),
                      child: ColoredBox(
                        color: ink.withValues(alpha: 0.14),
                        child: hasBanner
                            ? Image.file(File(bannerPath),
                                fit: BoxFit.cover,
                                color: paper.withValues(alpha: 0.55),
                                colorBlendMode: BlendMode.srcOver)
                            : null,
                      ),
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.fromLTRB(16, topPad + 76, 16, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        GestureDetector(
                          // Tap: view your own public profile.
                          // Long press: change profile photo.
                          onTap: () {
                            final uid = CloudflareService.instance.userId;
                            if (uid != null) {
                              PublicProfileModal.show(
                                context,
                                userId: uid,
                                displayName: displayName,
                              );
                            }
                          },
                          onLongPress: _pickProfileImage,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                                shape: BoxShape.circle, color: paper),
                            child: Padding(
                              padding: const EdgeInsets.all(4),
                              child: UserAvatar(
                                name: displayName,
                                userId: CloudflareService.instance.userId,
                                size: 88,
                                tapOpensProfile: false,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          displayName,
                          textAlign: TextAlign.center,
                          style: GoogleFonts.crimsonPro(
                            fontSize: 29,
                            fontWeight: FontWeight.w700,
                            color: ink,
                            height: 1.1,
                          ),
                        ),
                        if (handle.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            handle,
                            style: GoogleFonts.inter(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: ink.withValues(alpha: 0.65),
                            ),
                          ),
                        ],
                        if (bio != null && bio.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Text(
                            bio,
                            textAlign: TextAlign.center,
                            style: GoogleFonts.crimsonPro(
                              fontSize: 15,
                              fontStyle: FontStyle.italic,
                              color: ink.withValues(alpha: 0.8),
                              height: 1.45,
                            ),
                          ),
                        ],
                        if ((bio == null || bio.isEmpty) && authenticated)
                          TextButton(
                            onPressed: () =>
                                _BioEditDialog.show(context, communityState),
                            child: Text(Labels.addBio,
                                style: GoogleFonts.crimsonPro(
                                    fontStyle: FontStyle.italic,
                                    fontSize: 16,
                                    color: ink.withValues(alpha: 0.7))),
                          ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(
                                child: _StatItem(
                                    count: publications.length,
                                    label: 'Publications',
                                    color: ink)),
                            Expanded(
                                child: _StatItem(
                                    count: appreciationsTotal,
                                    label: 'Appreciations',
                                    color: ink)),
                            Expanded(
                                child: _StatItem(
                                    count: communityState.totalUniqueViews,
                                    label: 'Reads',
                                    color: ink)),
                          ],
                        ),
                      ],
                    ),
                  ),
                  // The one overflow: every edit action lives here.
                  Positioned(
                    top: topPad + 76,
                    right: 20,
                    child: Builder(
                      builder: (anchor) => Pressable(
                        onTap: () => _showOverflow(anchor),
                        child: SizedBox(
                          width: 44,
                          height: 44,
                          child: Icon(Icons.more_horiz_rounded,
                              size: 20, color: ink),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // ── Segmented ───────────────────────────────────────────────
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
                child: SpringSegmentedControl(
                  labels: _segments,
                  index: _segment,
                  onChanged: (i) => setState(() => _segment = i),
                ),
              ),
            ),

            // ── Segment content ─────────────────────────────────────────
            if (_segment == 0) ...[
              if (!authenticated)
                _hint('Sign in to view your publications.')
              else if (publications.isEmpty)
                _hint("You haven't published anything yet.")
              else
                SliverList.builder(
                  itemCount: publications.length,
                  itemBuilder: (ctx, i) => Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                    child: _ProfileEntryTile(
                      entry: publications[i],
                      onTap: () => _openEntry(publications[i]),
                    ),
                  ),
                ),
            ] else if (_segment == 1) ...[
              Builder(builder: (context) {
                final bookmarked = communityState.bookmarkedEntries;
                if (bookmarked.isEmpty) {
                  return _hint(
                      'Nothing saved yet.\nTap the bookmark on any piece to keep it here.');
                }
                return SliverList.builder(
                  itemCount: bookmarked.length,
                  itemBuilder: (ctx, i) => Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                    child: _ProfileEntryTile(
                      entry: bookmarked[i],
                      onTap: () => _openEntryFull(bookmarked[i]),
                    ),
                  ),
                );
              }),
            ] else ...[
              Builder(builder: (context) {
                final replies = communityState.receivedWriteBacks;
                if (!authenticated) {
                  return _hint('Sign in to see replies to your pieces.');
                }
                if (replies.isEmpty) {
                  return _hint('No replies yet.');
                }
                return SliverList.builder(
                  itemCount: replies.length,
                  itemBuilder: (ctx, i) {
                    final reply = replies[i];
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                      child: _ReplyTile(
                        reply: reply,
                        onTap: () => ReflectionViewer.openById(
                            context, reply['id']?.toString() ?? ''),
                      ),
                    );
                  },
                );
              }),
            ],

            const SliverToBoxAdapter(child: SizedBox(height: 110)),
          ],
        ),
      ),
    );
  }

  Widget _hint(String text) {
    final muted = AppColors.ink.withValues(alpha: 0.58);
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(32, 40, 32, 0),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: GoogleFonts.crimsonPro(
            fontSize: 16,
            fontStyle: FontStyle.italic,
            color: muted,
            height: 1.5,
          ),
        ),
      ),
    );
  }
}

// ── Stat item ────────────────────────────────────────────────────────────────

class _StatItem extends StatelessWidget {
  final int count;
  final String label;
  final Color color;

  const _StatItem({
    required this.count,
    required this.label,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          '$count',
          style: GoogleFonts.inter(
              fontSize: 19, fontWeight: FontWeight.w700, color: color),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: GoogleFonts.inter(
              fontSize: 11, color: color.withValues(alpha: 0.65)),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}

// ── Publication / saved tile ─────────────────────────────────────────────────

class _ProfileEntryTile extends StatelessWidget {
  final PublishedEntry entry;
  final VoidCallback onTap;

  const _ProfileEntryTile({required this.entry, required this.onTap});

  String _readTime(String content) {
    if (content.isEmpty) return '1 min read';
    final words =
        content.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
    return '${(words / 200).ceil().clamp(1, 99)} min read';
  }

  String _relDate(DateTime dt) {
    final diff = DateTime.now().difference(dt);
    if (diff.inDays == 0) return 'Today';
    if (diff.inDays == 1) return 'Yesterday';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    return DateFormat('MMM d').format(dt);
  }

  @override
  Widget build(BuildContext context) {
    final ink = AppColors.ink;
    final muted = ink.withValues(alpha: 0.58);
    final hasImage = entry.headerImage != null &&
        entry.headerImage!.isNotEmpty &&
        File(entry.headerImage!).existsSync();

    return Surface(
      radius: 16,
      padding: const EdgeInsets.all(14),
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: SizedBox(
              width: 58,
              height: 58,
              child: hasImage
                  ? Image.file(File(entry.headerImage!), fit: BoxFit.cover)
                  : Container(
                      color: ink.withValues(alpha: 0.06),
                      child: Icon(Icons.auto_stories_outlined,
                          color: muted, size: 22),
                    ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (entry.category != null && entry.category!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 3),
                    child: Text(
                      entry.category!.toUpperCase(),
                      style: GoogleFonts.inter(
                        fontSize: 9,
                        fontWeight: FontWeight.w700,
                        color: muted,
                        letterSpacing: 1.1,
                      ),
                    ),
                  ),
                Text(
                  entry.title.isEmpty ? 'Untitled' : entry.title,
                  style: GoogleFonts.crimsonPro(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: ink,
                    height: 1.2,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                if (entry.content.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    entry.preview(80),
                    style: GoogleFonts.inter(
                        fontSize: 12, color: muted, height: 1.4),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
                const SizedBox(height: 5),
                Text(
                  '${_readTime(entry.content)}  ·  ${_relDate(entry.createdAt)}  ·  ${entry.clapCount} appreciations',
                  style: GoogleFonts.inter(fontSize: 11, color: muted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ── Reply (write-back) tile ──────────────────────────────────────────────────

class _ReplyTile extends StatelessWidget {
  final Map<String, dynamic> reply;
  final VoidCallback onTap;

  const _ReplyTile({required this.reply, required this.onTap});

  String _excerpt(dynamic content) {
    final plain = (content as String? ?? '')
        .replaceAll(RegExp(r'#{1,6}\s'), '')
        .replaceAll(RegExp(r'\*+|_+|`+'), '')
        .trim();
    return plain.length > 90 ? '${plain.substring(0, 90)}…' : plain;
  }

  @override
  Widget build(BuildContext context) {
    final ink = AppColors.ink;
    final muted = ink.withValues(alpha: 0.58);
    final title = (reply['title'] as String? ?? '').trim();
    final author = reply['is_anonymous'] == true || reply['is_anonymous'] == 1
        ? 'Anonymous'
        : (reply['display_name'] as String? ?? 'A Writer');
    return Surface(
      radius: 16,
      padding: const EdgeInsets.all(14),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title.isEmpty ? 'A reply' : title,
            style: GoogleFonts.crimsonPro(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: ink,
              height: 1.2,
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 3),
          Text(
            _excerpt(reply['content']),
            style: GoogleFonts.inter(fontSize: 12, color: muted, height: 1.4),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 5),
          Text(
            'Reply from $author',
            style: GoogleFonts.inter(fontSize: 11, color: muted),
          ),
        ],
      ),
    );
  }
}

// ── Name / bio edit dialogs ──────────────────────────────────────────────────

class _NameEditDialog extends StatefulWidget {
  final CommunityState state;

  const _NameEditDialog({required this.state});

  static Future<void> show(BuildContext context, CommunityState state) =>
      showDialog<void>(
        context: context,
        builder: (_) => _NameEditDialog(state: state),
      );

  @override
  State<_NameEditDialog> createState() => _NameEditDialogState();
}

class _NameEditDialogState extends State<_NameEditDialog> {
  late final TextEditingController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.state.profileDisplayName ?? '');
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ink = AppColors.ink;
    final muted = ink.withValues(alpha: 0.58);
    return AlertDialog(
      backgroundColor: AppColors.paper,
      shape: Squircle.border(20),
      title: Text('Your Name',
          style: GoogleFonts.crimsonPro(
              fontSize: 20, fontWeight: FontWeight.w700, color: ink)),
      content: TextField(
        controller: _ctrl,
        maxLength: 40,
        autofocus: true,
        style: GoogleFonts.inter(fontSize: 14, color: ink),
        decoration: InputDecoration(
          hintText: 'Display name',
          hintStyle: GoogleFonts.inter(
              fontSize: 14, color: muted, fontStyle: FontStyle.italic),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        TextButton(
          onPressed: () async {
            final name = _ctrl.text.trim();
            if (name.isNotEmpty) {
              await widget.state.saveProfile(name: name);
            }
            if (context.mounted) Navigator.pop(context);
          },
          child: Text('Save', style: TextStyle(color: ink)),
        ),
      ],
    );
  }
}

class _BioEditDialog extends StatefulWidget {
  final CommunityState state;

  const _BioEditDialog({required this.state});

  static Future<void> show(BuildContext context, CommunityState state) =>
      showDialog<void>(
        context: context,
        builder: (_) => _BioEditDialog(state: state),
      );

  @override
  State<_BioEditDialog> createState() => _BioEditDialogState();
}

class _BioEditDialogState extends State<_BioEditDialog> {
  late final TextEditingController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.state.profileBio ?? '');
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ink = AppColors.ink;
    final muted = ink.withValues(alpha: 0.58);
    return AlertDialog(
      backgroundColor: AppColors.paper,
      shape: Squircle.border(20),
      title: Text('Your Bio',
          style: GoogleFonts.crimsonPro(
              fontSize: 20, fontWeight: FontWeight.w700, color: ink)),
      content: TextField(
        controller: _ctrl,
        maxLines: 4,
        maxLength: 150,
        autofocus: true,
        style: GoogleFonts.inter(fontSize: 14, color: ink),
        decoration: InputDecoration(
          hintText: 'A sentence or two about yourself...',
          hintStyle: GoogleFonts.inter(
              fontSize: 14, color: muted, fontStyle: FontStyle.italic),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        TextButton(
          onPressed: () async {
            await widget.state.saveProfile(bio: _ctrl.text.trim());
            if (context.mounted) Navigator.pop(context);
          },
          child: Text('Save', style: TextStyle(color: ink)),
        ),
      ],
    );
  }
}
