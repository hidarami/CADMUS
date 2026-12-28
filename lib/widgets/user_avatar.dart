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
    final (path, url) = isSelf
        ? context.select((CommunityState state) =>
            (state.profileImagePath, state.profileImageUrl))
        : (null, remoteImageUrl);
    final child = AvatarImage(
      name: name,
      size: size,
      imagePath: path,
      imageUrl: url,
    );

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
}

enum AvatarStyle { standard, reader, reply }

/// The reader palettes predate the light/dark avatar. Keep each screen's
/// original initials and tones while sharing image loading and error handling.
class AvatarImage extends StatelessWidget {
  const AvatarImage({
    super.key,
    required this.name,
    required this.size,
    this.imagePath,
    this.imageUrl,
    this.style = AvatarStyle.standard,
  });

  final String name;
  final double size;
  final String? imagePath;
  final String? imageUrl;
  final AvatarStyle style;

  @override
  Widget build(BuildContext context) {
    final local = imagePath;
    final remote = imageUrl;
    Widget networkOrInitial() {
      if (remote == null || remote.isEmpty) return _initial();
      return Image.network(remote,
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => _initial());
    }

    if (local == null || local.isEmpty) {
      if (remote == null || remote.isEmpty) return _initial();
      return ClipOval(child: networkOrInitial());
    }
    return ClipOval(
      child: Image.file(File(local),
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => networkOrInitial()),
    );
  }

  Widget _initial() {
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
    final initial = name.isNotEmpty ? name[0].toUpperCase() : '?';
    final hash = name.codeUnits.fold(0, (a, b) => a + b);
    final tones = switch (style) {
      AvatarStyle.standard => 0,
      AvatarStyle.reader => colors.length,
      AvatarStyle.reply => 6,
    };
    final filled = tones > 0 || hash.isEven;
    final background = tones > 0
        ? colors[hash % tones]
        : filled
            ? AppColors.ink
            : AppColors.paper;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: background,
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
            color: tones > 0
                ? Colors.white
                : filled
                    ? AppColors.paper
                    : AppColors.ink,
          ),
        ),
      ),
    );
  }
}
