import 'dart:io';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import '../providers/community_state.dart';
import '../screens/community/public_profile_modal.dart';
import '../services/cloudflare_service.dart';
import '../theme/app_colors.dart';

/// Canonical avatar circle. Automatically resolves to the CURRENT user's
/// live profile photo when [userId] is null or matches the signed-in user
/// (and stays live via CommunityState — no manual wiring needed), otherwise
/// shows [remoteImageUrl] for other users. Any new screen needing an avatar
/// should use this instead of building a custom circle.
///
/// Tapping a non-self avatar opens that person's profile sheet by default
/// ([tapOpensProfile]), so no screen can forget to wire it. Pass
/// `tapOpensProfile: false` where a tap would be wrong (e.g. inside the
/// profile sheet itself), or [onTapProfile] to override the destination.
class UserAvatar extends StatelessWidget {
  final String name;
  final double size;
  final String? userId; // null = "current user"
  final String? remoteImageUrl; // used only when userId != current user
  final bool tapOpensProfile;
  final VoidCallback? onTapProfile;

  const UserAvatar({
    super.key,
    required this.name,
    this.size = 32,
    this.userId,
    this.remoteImageUrl,
    this.tapOpensProfile = true,
    this.onTapProfile,
  });

  @override
  Widget build(BuildContext context) {
    final isSelf =
        userId == null || userId == CloudflareService.instance.userId;
    final initial = name.isNotEmpty ? name[0].toUpperCase() : '?';

    Widget child;
    if (isSelf) {
      final community = context.watch<CommunityState>();
      final path = community.profileImagePath;
      final hasLocal =
          path != null && path.isNotEmpty && File(path).existsSync();
      if (hasLocal) {
        child = ClipOval(
          child: Image.file(File(path),
              width: size, height: size, fit: BoxFit.cover),
        );
      } else if ((community.profileImageUrl ?? '').isNotEmpty) {
        child = ClipOval(
          child: Image.network(community.profileImageUrl!,
              width: size,
              height: size,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => _fallback(initial)),
        );
      } else {
        child = _fallback(initial);
      }
    } else if ((remoteImageUrl ?? '').isNotEmpty) {
      child = ClipOval(
        child: Image.network(remoteImageUrl!,
            width: size,
            height: size,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => _fallback(initial)),
      );
    } else {
      child = _fallback(initial);
    }

    final VoidCallback? profileTap = onTapProfile ??
        (tapOpensProfile && !isSelf && userId != null
            ? () => PublicProfileModal.show(
                  context,
                  userId: userId!,
                  displayName: name,
                  imageUrl: remoteImageUrl,
                )
            : null);
    if (profileTap == null) return child;
    return GestureDetector(onTap: profileTap, child: child);
  }

  /// Bicolor fallback: the initial in ink on paper, or paper on ink,
  /// chosen by a stable hash of the name so a person looks the same
  /// everywhere without introducing a hue.
  Widget _fallback(String initial) {
    final hash = name.codeUnits.fold(0, (a, b) => a + b);
    final filled = hash.isEven;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: filled ? AppColors.ink : AppColors.paper,
        shape: BoxShape.circle,
        border: filled
            ? null
            : Border.all(color: AppColors.ink.withValues(alpha: 0.25)),
      ),
      child: Center(
        child: Text(
          initial,
          style: GoogleFonts.inter(
            fontSize: size * 0.42,
            fontWeight: FontWeight.w700,
            color: filled ? AppColors.paper : AppColors.ink,
          ),
        ),
      ),
    );
  }
}
