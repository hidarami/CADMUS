import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../models/entry.dart';
import '../../providers/app_state.dart';
import '../../theme/app_colors.dart';
import '../../theme/motion.dart';
import '../../theme/app_typography.dart';
import '../../theme/tokens.dart';

// ─────────────────────────────────────────────────────────────────────────────
// EDITOR TITLE FIELD
// Editable title (Crimson Pro 32pt bold) with a tappable date below it.
// Tapping the date opens a DatePicker to customise the entry date.
// ─────────────────────────────────────────────────────────────────────────────

class EditorTitleField extends StatefulWidget {
  final TextEditingController controller;
  final Entry entry;
  final ValueChanged<DateTime> onDateChanged;
  final VoidCallback onTitleChanged;

  const EditorTitleField({
    super.key,
    required this.controller,
    required this.entry,
    required this.onDateChanged,
    required this.onTitleChanged,
  });

  @override
  State<EditorTitleField> createState() => _EditorTitleFieldState();
}

class _EditorTitleFieldState extends State<EditorTitleField> {
  late DateTime _displayDate;

  @override
  void initState() {
    super.initState();
    _displayDate = widget.entry.document.entryDate ?? widget.entry.createdAt;
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _displayDate,
      firstDate: DateTime(2000),
      lastDate: DateTime.now().add(const Duration(days: 1)),
    );
    if (picked == null || !mounted) return;

    // Preserve original time, change only date
    final updated = DateTime(
      picked.year,
      picked.month,
      picked.day,
      _displayDate.hour,
      _displayDate.minute,
    );
    setState(() => _displayDate = updated);
    widget.onDateChanged(updated);
  }

  @override
  Widget build(BuildContext context) {
    final dark = context.watch<AppState>().isDarkMode;
    final textColor = dark ? AppColors.textDark : AppColors.textLight;
    final mutedColor = dark ? AppColors.mutedDark : AppColors.mutedLight;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Title TextField ────────────────────────────────────────────────
        TextField(
          controller: widget.controller,
          onChanged: (_) => widget.onTitleChanged(),
          style: AppTypography.editorTitle(textColor),
          textInputAction: TextInputAction.newline,
          maxLines: null,
          decoration: InputDecoration(
            border: InputBorder.none,
            contentPadding: EdgeInsets.zero,
            fillColor: Colors.transparent,
            filled: true,
            hintText: 'Title (optional)',
            hintStyle: AppTypography.editorTitle(mutedColor),
          ),
        ),

        const SizedBox(height: Tokens.space12),

        // ── Tappable date ──────────────────────────────────────────────────
        GestureDetector(
          onTap: _pickDate,
          child: Text(
            DateFormat('MMMM d, yyyy').format(_displayDate),
            style: AppTypography.entryDate(mutedColor),
          ),
        ),
        const SizedBox(height: Tokens.space20),
        const PageRule(),
      ],
    );
  }
}
