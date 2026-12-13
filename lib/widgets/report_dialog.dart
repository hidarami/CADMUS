import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../config/labels.dart';
import '../services/cloudflare_service.dart';
import '../theme/app_colors.dart';
import '../theme/motion.dart';

// ─────────────────────────────────────────────────────────────────────────────
// REPORT DIALOG
// One report flow for pieces, replies, comments and people. A report is
// recorded server-side under the reporter's account (one per reporter per
// target, so nobody can brigade). Three distinct open reports hide a piece
// from the feed and featured ranking automatically — see docs/MODERATION.md.
// ─────────────────────────────────────────────────────────────────────────────

const _kReportReasons = [
  'Spam',
  'Harassment',
  'Hate speech',
  'Sexual content',
  'Violence or threats',
  'Something else',
];

/// Shows the report dialog for [targetType] ('entry' | 'reply' | 'comment' |
/// 'user') and [targetId]. Returns true when a report was filed.
Future<bool> showReportDialog(
  BuildContext context, {
  required String targetType,
  required String targetId,
}) async {
  if (!CloudflareService.instance.isAuthenticated) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Sign in to report this.')),
    );
    return false;
  }
  final filed = await showDialog<bool>(
    context: context,
    builder: (_) => _ReportDialog(targetType: targetType, targetId: targetId),
  );
  return filed ?? false;
}

class _ReportDialog extends StatefulWidget {
  const _ReportDialog({required this.targetType, required this.targetId});

  final String targetType;
  final String targetId;

  @override
  State<_ReportDialog> createState() => _ReportDialogState();
}

class _ReportDialogState extends State<_ReportDialog> {
  String? _reason;
  final _detailsCtrl = TextEditingController();
  bool _sending = false;

  @override
  void dispose() {
    _detailsCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final reason = _reason;
    if (reason == null || _sending) return;
    setState(() => _sending = true);
    final ok = await CloudflareService.instance.createReport(
      targetType: widget.targetType,
      targetId: widget.targetId,
      reason: reason,
      details: _detailsCtrl.text.trim().isEmpty
          ? null
          : _detailsCtrl.text.trim(),
    );
    if (!mounted) return;
    Navigator.pop(context, ok);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(ok
            ? 'Thank you. We will take a look.'
            : 'Could not send the report. Check your connection.'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ink = AppColors.ink;
    final muted = ink.withValues(alpha: 0.58);
    return AlertDialog(
      backgroundColor: AppColors.paper,
      shape: Squircle.border(20),
      title: Text(
        Labels.actionReport,
        style: GoogleFonts.crimsonPro(
            fontSize: 20, fontWeight: FontWeight.w700, color: ink),
      ),
      content: SizedBox(
        width: 320,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Why are you reporting this?',
                style: GoogleFonts.inter(fontSize: 13, color: muted)),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final r in _kReportReasons)
                  GestureDetector(
                    onTap: () => setState(() => _reason = r),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 7),
                      decoration: BoxDecoration(
                        color: _reason == r
                            ? ink
                            : ink.withValues(alpha: 0.05),
                        borderRadius: BorderRadius.circular(99),
                        border: Border.all(
                          color: _reason == r
                              ? ink
                              : ink.withValues(alpha: 0.15),
                        ),
                      ),
                      child: Text(
                        r,
                        style: GoogleFonts.inter(
                          fontSize: 12.5,
                          fontWeight: _reason == r
                              ? FontWeight.w600
                              : FontWeight.w400,
                          color: _reason == r ? AppColors.paper : ink,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _detailsCtrl,
              maxLines: 3,
              maxLength: 280,
              style: GoogleFonts.inter(fontSize: 13, color: ink),
              decoration: InputDecoration(
                hintText: 'Anything else we should know? (optional)',
                hintStyle:
                    GoogleFonts.inter(fontSize: 13, color: muted),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide:
                      BorderSide(color: ink.withValues(alpha: 0.2)),
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: (_reason == null || _sending) ? null : _submit,
          child: Text(_sending ? 'Sending…' : Labels.actionReport,
              style: TextStyle(color: ink)),
        ),
      ],
    );
  }
}
