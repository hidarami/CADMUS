import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../models/community_comment.dart';
import '../../theme/app_colors.dart';

/// Both readers share the composer and keep their own reply card styling.
class ReplySection extends StatelessWidget {
  final Widget Function(CommunityComment) buildReply;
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

  const ReplySection({
    super.key,
    required this.buildReply,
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
          ...replies.map(buildReply),
        const SizedBox(height: 24),
      ]),
    );
  }
}
