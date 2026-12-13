import 'dart:io';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../config/labels.dart';
import '../../models/published_entry.dart';
import '../../providers/community_state.dart';
import '../../widgets/report_dialog.dart';
import '../../services/cloudflare_service.dart';
import '../../theme/app_colors.dart';
import '../../theme/motion.dart';
import '../../widgets/user_avatar.dart';
import 'community_entry_viewer.dart';
import 'profile_screen.dart';

// ─────────────────────────────────────────────────────────────────────────────
// PUBLIC PROFILE MODAL
// Read-only view of another user's public profile. Shows their display name,
// recent publications, and public stats. No edit controls whatsoever.
// Triggered by tapping an author name/avatar anywhere in the community.
// ─────────────────────────────────────────────────────────────────────────────

class PublicProfileModal extends StatefulWidget {
  final String userId;
  final String displayName;
  final String? imageUrl;

  const PublicProfileModal({
    super.key,
    required this.userId,
    required this.displayName,
    this.imageUrl,
  });

  static Future<void> show(
    BuildContext context, {
    required String userId,
    required String displayName,
    String? imageUrl,
  }) {
    // Self-tap → your real profile (correct stats, edit controls), not the
    // read-only public modal (which only counts non-anonymous entries and
    // was showing 0 appreciations for owners).
    if (userId == CloudflareService.instance.userId) {
      return Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => const ProfileScreen()),
      );
    }
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => PublicProfileModal(
        userId: userId,
        displayName: displayName,
        imageUrl: imageUrl,
      ),
    );
  }

  @override
  State<PublicProfileModal> createState() => _PublicProfileModalState();
}

class _PublicProfileModalState extends State<PublicProfileModal> {
  List<PublishedEntry> _entries = [];
  bool _loading = true;
  int _totalClaps = 0;
  int _totalComments = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final entries = await CloudflareService.instance
        .getPublicEntriesByUser(widget.userId, limit: 12);
    if (mounted) {
      setState(() {
        _entries = entries;
        _totalClaps = entries.fold(0, (sum, e) => sum + e.clapCount);
        _totalComments = entries.fold(0, (sum, e) => sum + e.commentCount);
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    // Bicolor: ink on paper (the two swap in dark mode).
    final bg = AppColors.paper;
    final textColor = AppColors.ink;
    final mutedColor = AppColors.ink.withValues(alpha: 0.58);
    final divColor = AppColors.ink.withValues(alpha: 0.12);

    return DraggableScrollableSheet(
      initialChildSize: 0.75,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      expand: false,
      builder: (ctx, sc) => Container(
        decoration: BoxDecoration(
          color: bg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          children: [
            // ── Drag handle ─────────────────────────────────────────────
            const SizedBox(height: 12),
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: mutedColor.withValues(alpha: 0.3),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 20),

            // ── Avatar + name ────────────────────────────────────────────
            UserAvatar(
              name: widget.displayName,
              userId: widget.userId,
              remoteImageUrl: widget.imageUrl,
              size: 84,
              tapOpensProfile: false,
            ),
            const SizedBox(height: 12),
            Text(
              widget.displayName,
              style: GoogleFonts.crimsonPro(
                fontSize: 24,
                fontWeight: FontWeight.w700,
                color: textColor,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '@${widget.displayName.toLowerCase().replaceAll(RegExp(r'[^a-z0-9_]'), '')}',
              style: GoogleFonts.inter(
                fontSize: 13,
                color: mutedColor,
                fontWeight: FontWeight.w500,
              ),
            ),
            // ── Report / Block (other people only) ───────────────────────
            if (widget.userId != CloudflareService.instance.userId) ...[
              const SizedBox(height: 14),
              Builder(builder: (ctx) {
                final blocked =
                    ctx.watch<CommunityState>().isBlocked(widget.userId);
                final ink = AppColors.ink;
                return Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    TextButton.icon(
                      onPressed: () => showReportDialog(
                        ctx,
                        targetType: 'user',
                        targetId: widget.userId,
                      ),
                      icon: Icon(Icons.flag_outlined, size: 16, color: ink),
                      label: Text(Labels.actionReport,
                          style: TextStyle(color: ink)),
                    ),
                    const SizedBox(width: 8),
                    TextButton.icon(
                      onPressed: () async {
                        final state = ctx.read<CommunityState>();
                        if (blocked) {
                          await state.unblockUser(widget.userId);
                        } else {
                          await state.blockUser(widget.userId);
                          if (ctx.mounted) {
                            ScaffoldMessenger.of(ctx).showSnackBar(
                              SnackBar(
                                  content: Text(
                                      'Blocked ${widget.displayName}. Their pieces will no longer appear.')),
                            );
                          }
                        }
                      },
                      icon: Icon(
                          blocked
                              ? Icons.check_rounded
                              : Icons.block_rounded,
                          size: 16,
                          color: ink),
                      label: Text(
                          blocked
                              ? Labels.actionUnblock
                              : Labels.actionBlock,
                          style: TextStyle(color: ink)),
                    ),
                  ],
                );
              }),
            ],

            const SizedBox(height: 18),

            // ── Stats ────────────────────────────────────────────────────
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Row(
                children: [
                  Expanded(
                      child: _StatCol(
                          count: _entries.length,
                          label: 'Publications',
                          textColor: textColor,
                          mutedColor: mutedColor)),
                  Container(width: 0.5, height: 36, color: divColor),
                  Expanded(
                      child: _StatCol(
                          count: _totalClaps,
                          label: 'Appreciations',
                          textColor: textColor,
                          mutedColor: mutedColor)),
                  Container(width: 0.5, height: 36, color: divColor),
                  Expanded(
                      child: _StatCol(
                          count: _totalComments,
                          label: 'Responses',
                          textColor: textColor,
                          mutedColor: mutedColor)),
                ],
              ),
            ),

            const SizedBox(height: 16),
            Divider(color: divColor, thickness: 0.5, indent: 24, endIndent: 24),

            // ── Publications label ───────────────────────────────────────
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 14, 24, 10),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Recent Publications',
                  style: GoogleFonts.inter(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: textColor,
                  ),
                ),
              ),
            ),

            // ── Entry list ───────────────────────────────────────────────
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _entries.isEmpty
                      ? Center(
                          child: Text(
                            'Nothing published yet.',
                            style: GoogleFonts.crimsonPro(
                              fontSize: 16,
                              fontStyle: FontStyle.italic,
                              color: mutedColor,
                            ),
                          ),
                        )
                      : ListView.builder(
                          controller: sc,
                          padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
                          itemCount: _entries.length,
                          itemBuilder: (ctx, i) => Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: _PublicEntryTile(
                              entry: _entries[i],
                              textColor: textColor,
                              mutedColor: mutedColor,
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute(
                                    builder: (_) =>
                                        CommunityEntryViewer(entry: _entries[i])),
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
}

// ── Stat column ───────────────────────────────────────────────────────────────

class _StatCol extends StatelessWidget {
  final int count;
  final String label;
  final Color textColor;
  final Color mutedColor;
  const _StatCol(
      {required this.count,
      required this.label,
      required this.textColor,
      required this.mutedColor});

  @override
  Widget build(BuildContext context) => Column(
        children: [
          Text('$count',
              style: GoogleFonts.inter(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: textColor)),
          const SizedBox(height: 2),
          Text(label,
              style: GoogleFonts.inter(fontSize: 11, color: mutedColor),
              textAlign: TextAlign.center),
        ],
      );
}

// ── Single public entry tile ──────────────────────────────────────────────────

class _PublicEntryTile extends StatelessWidget {
  final PublishedEntry entry;
  final Color textColor;
  final Color mutedColor;
  final VoidCallback onTap;

  const _PublicEntryTile({
    required this.entry,
    required this.textColor,
    required this.mutedColor,
    required this.onTap,
  });

  String _relDate(DateTime dt) {
    final diff = DateTime.now().difference(dt);
    if (diff.inDays == 0) return 'Today';
    if (diff.inDays == 1) return 'Yesterday';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    return DateFormat('MMM d').format(dt);
  }

  String _readTime(String content) {
    if (content.isEmpty) return '1 min read';
    final words = content.trim().split(RegExp(r'\s+')).length;
    return '${(words / 200).ceil().clamp(1, 99)} min read';
  }

  @override
  Widget build(BuildContext context) {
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
          if (hasImage) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.file(File(entry.headerImage!),
                  width: 58, height: 58, fit: BoxFit.cover),
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (entry.category != null && entry.category!.isNotEmpty)
                  Text(
                    entry.category!.toUpperCase(),
                    style: GoogleFonts.inter(
                        fontSize: 9,
                        fontWeight: FontWeight.w700,
                        color: mutedColor,
                        letterSpacing: 1.1),
                  ),
                const SizedBox(height: 2),
                Text(
                  entry.title.isEmpty ? 'Untitled' : entry.title,
                  style: GoogleFonts.crimsonPro(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: textColor,
                      height: 1.2),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                if (entry.content.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    entry.preview(80),
                    style: GoogleFonts.inter(
                        fontSize: 12, color: mutedColor, height: 1.4),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
                const SizedBox(height: 5),
                Text(
                  '${_readTime(entry.content)}  ·  ${_relDate(entry.createdAt)}',
                  style: GoogleFonts.inter(fontSize: 11, color: mutedColor),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            children: [
              Icon(Icons.favorite_border_rounded,
                  size: 13, color: mutedColor.withValues(alpha: 0.7)),
              Text('${entry.clapCount}',
                  style:
                      GoogleFonts.inter(fontSize: 10, color: mutedColor)),
            ],
          ),
        ],
      ),
    );
  }
}
