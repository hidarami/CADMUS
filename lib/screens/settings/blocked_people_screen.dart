import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import '../../config/labels.dart';
import '../../providers/app_state.dart';
import '../../providers/community_state.dart';
import '../../theme/app_colors.dart';
import '../../widgets/user_avatar.dart';

// ─────────────────────────────────────────────────────────────────────────────
// BLOCKED PEOPLE
// Everyone you have blocked, with unblock. Blocked authors' pieces,
// comments and replies never appear in your Read tab or threads.
// ─────────────────────────────────────────────────────────────────────────────

class BlockedPeopleScreen extends StatefulWidget {
  const BlockedPeopleScreen({super.key});

  @override
  State<BlockedPeopleScreen> createState() => _BlockedPeopleScreenState();
}

class _BlockedPeopleScreenState extends State<BlockedPeopleScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance
        .addPostFrameCallback((_) => context.read<CommunityState>().loadBlocks());
  }

  String _nameFor(BuildContext context, String userId) {
    final state = context.read<CommunityState>();
    for (final e in [...state.myPosts, ...state.bookmarkedEntries]) {
      if (e.userId == userId) return e.authorLabel;
    }
    final tail = userId.length > 8 ? userId.substring(userId.length - 8) : userId;
    return 'Someone ($tail)';
  }

  @override
  Widget build(BuildContext context) {
    final dark = context.watch<AppState>().isDarkMode;
    final bg = dark ? AppColors.black : AppColors.white;
    final ink = AppColors.ink;
    final muted = ink.withValues(alpha: 0.58);
    final blocked = context.watch<CommunityState>().blockedIds.toList();

    return GestureDetector(
      onHorizontalDragEnd: (d) {
        if ((d.primaryVelocity ?? 0) > 300) Navigator.of(context).pop();
      },
      child: Scaffold(
        backgroundColor: bg,
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(28, 28, 28, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Blocked people',
                      style: GoogleFonts.crimsonPro(
                        fontSize: 34,
                        fontWeight: FontWeight.w700,
                        color: ink,
                        letterSpacing: -0.5,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Their pieces, comments and replies will not appear.',
                      style: GoogleFonts.inter(fontSize: 13, color: muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Expanded(
                child: blocked.isEmpty
                    ? Center(
                        child: Text(
                          'You have not blocked anyone.',
                          style: GoogleFonts.crimsonPro(
                            fontSize: 16,
                            fontStyle: FontStyle.italic,
                            color: muted,
                          ),
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        itemCount: blocked.length,
                        itemBuilder: (ctx, i) {
                          final userId = blocked[i];
                          final name = _nameFor(ctx, userId);
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: Row(
                              children: [
                                UserAvatar(
                                  name: name,
                                  userId: userId,
                                  size: 40,
                                  tapOpensProfile: false,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    name,
                                    style: GoogleFonts.inter(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w500,
                                      color: ink,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                TextButton(
                                  onPressed: () => ctx
                                      .read<CommunityState>()
                                      .unblockUser(userId),
                                  child: Text(Labels.actionUnblock,
                                      style: TextStyle(color: ink)),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
