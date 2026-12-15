import 'dart:io';
import '../services/image_service.dart';
import '../services/permission_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../providers/app_state.dart';
import '../providers/palette_state.dart';
import '../theme/app_colors.dart';
import '../theme/app_typography.dart';

// ─────────────────────────────────────────────────────────────────────────────
// INLINE IMAGE WIDGET
// Full-width, edge-to-edge image with rounded corners.
// Used in Entry Read-Only and Editor body for inline images.
// ─────────────────────────────────────────────────────────────────────────────

class InlineImageWidget extends StatelessWidget {
  final String path;
  final BorderRadius? borderRadius;
  final double? height;

  const InlineImageWidget({
    super.key,
    required this.path,
    this.borderRadius,
    this.height,
  });

  @override
  Widget build(BuildContext context) {
    final file = File(path);
    final radius = borderRadius ?? BorderRadius.circular(12);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: ClipRRect(
        borderRadius: radius,
        child: file.existsSync()
            ? Image.file(
                file,
                width: double.infinity,
                height: height,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => _brokenImagePlaceholder(context),
              )
            : _brokenImagePlaceholder(context),
      ),
    );
  }

  Widget _brokenImagePlaceholder(BuildContext context) {
    final dark = context.watch<AppState>().isDarkMode;
    return Container(
      height: 120,
      color: (dark ? Colors.white : Colors.black).withValues(alpha: 0.06),
      child: const Center(
        child: Icon(
          Icons.broken_image_outlined,
          color: AppColors.mutedLight,
          size: 32,
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// STORY CREATE DIALOG
// Modal dialog for creating a new story.
// Title required, description optional.
// ─────────────────────────────────────────────────────────────────────────────

class StoryCreateDialog extends StatefulWidget {
  const StoryCreateDialog({super.key});

  /// Show the dialog and return the created story title + description.
  /// Returns null if user cancels.
  static Future<({String title, String description, String? coverImage})?> show(
    BuildContext context,
  ) {
    return showModalBottomSheet<
      ({String title, String description, String? coverImage})
    >(
      context: context,
      isScrollControlled: true,
      builder: (_) => const StoryCreateDialog(),
    );
  }

  @override
  State<StoryCreateDialog> createState() => _StoryCreateDialogState();
}

class _StoryCreateDialogState extends State<StoryCreateDialog> {
  final _titleController = TextEditingController();
  final _descController = TextEditingController();
  bool _canSubmit = false;
  String? _coverImagePath;

  @override
  void initState() {
    super.initState();
    _titleController.addListener(() {
      final ok = _titleController.text.trim().isNotEmpty;
      if (ok != _canSubmit) setState(() => _canSubmit = ok);
    });
  }

  @override
  void dispose() {
    _titleController.dispose();
    _descController.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_canSubmit) return;
    Navigator.of(context).pop((
      title: _titleController.text.trim(),
      description: _descController.text.trim(),
      coverImage: _coverImagePath,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final dark = context.watch<AppState>().isDarkMode;
    final textColor = dark ? AppColors.textDark : AppColors.textLight;
    final mutedColor = dark ? AppColors.mutedDark : AppColors.mutedLight;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.all(24),
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'New collection',
                style: AppTypography.storyTitle(textColor),
              ),
            ),
            const SizedBox(height: 20),
            TextField(
              controller: _titleController,
              autofocus: true,
              textInputAction: TextInputAction.next,
              onSubmitted: (_) => FocusScope.of(context).nextFocus(),
              decoration: const InputDecoration(hintText: 'Name...'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _descController,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _submit(),
              decoration:
                  const InputDecoration(hintText: 'Description (optional)'),
            ),
            const SizedBox(height: 16),
            _CoverPickerRow(
              path: _coverImagePath,
              onPicked: (p) => setState(() => _coverImagePath = p),
              onRemoved: () => setState(() => _coverImagePath = null),
            ),
            const SizedBox(height: 24),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text('Cancel',
                      style: AppTypography.buttonLabel(mutedColor)),
                ),
                const SizedBox(width: 8),
                TextButton(
                  onPressed: _canSubmit ? _submit : null,
                  child: Text(
                    'Create',
                    style: AppTypography.buttonLabel(
                      _canSubmit ? AppColors.accent : mutedColor,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// MARKDOWN BODY CUSTOM
// MarkdownBody pre-configured with Cadmus's Crimson Pro stylesheet.
// Used in Entry Read-Only mode for full markdown rendering.
// ─────────────────────────────────────────────────────────────────────────────

class CadmusMarkdownBody extends StatelessWidget {
  final String data;
  final bool selectable;

  const CadmusMarkdownBody({
    super.key,
    required this.data,
    this.selectable = true,
  });

  /// Converts bare https?:// URLs in plain text to markdown link syntax
  /// so flutter_markdown renders them as tappable links.
  static String _autoLinkify(String raw) {
    return raw.replaceAllMapped(
      // Match URLs not already inside markdown link parens [text](URL)
      RegExp(r'(?<!\()(?<!\[)(https?://[^\s\)\]<>"]+)', caseSensitive: false),
      (m) {
        final url = m.group(0)!;
        return '[$url]($url)';
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final dark = appState.isDarkMode;
    final preferredFont = appState.preferredFont;
    final textColor = dark ? AppColors.textDark : AppColors.textLight;
    final mutedColor = dark ? AppColors.mutedDark : AppColors.mutedLight;
    final codeBg = dark ? AppColors.codeBgDark : AppColors.codeBgLight;
    final accent = context.watch<PaletteState>().accentColor;

    // Use user's preferred body font
    final bodyStyle = AppTypography.bodyTextFor(
      preferredFont,
      textColor,
      size: appState.readingSize,
      height: appState.readingLineHeight,
    );

    return MarkdownBody(
      data: _autoLinkify(data),
      selectable: selectable,
      onTapLink: (text, href, title) {
        if (href != null) {
          launchUrl(Uri.parse(href), mode: LaunchMode.externalApplication);
        }
      },
      styleSheet: MarkdownStyleSheet(
        // Paragraph — uses user's preferred font
        p: bodyStyle,
        // Headings
        h1: GoogleFonts.crimsonPro(
          fontSize: 32,
          fontWeight: FontWeight.w700,
          color: textColor,
          height: 1.2,
        ),
        h2: GoogleFonts.crimsonPro(
          fontSize: 26,
          fontWeight: FontWeight.w600,
          color: textColor,
          height: 1.25,
        ),
        h3: GoogleFonts.crimsonPro(
          fontSize: 22,
          fontWeight: FontWeight.w600,
          color: textColor,
          height: 1.3,
        ),
        h4: GoogleFonts.crimsonPro(
          fontSize: 20,
          fontWeight: FontWeight.w600,
          color: textColor,
        ),
        // Bold / Italic — inherit preferred font
        strong: AppTypography.bodyTextFor(preferredFont, textColor)
            .copyWith(fontWeight: FontWeight.w700),
        em: AppTypography.bodyTextFor(preferredFont, textColor)
            .copyWith(fontStyle: FontStyle.italic),
        // Blockquote — border follows the active theme's accent so it
        // feels coherent with whichever manual theme is selected.
        blockquote: AppTypography.bodyTextFor(preferredFont, mutedColor)
            .copyWith(fontStyle: FontStyle.italic),
        blockquoteDecoration: BoxDecoration(
          color: accent.withValues(alpha: 0.08),
          border: Border(
            left: BorderSide(
              color: accent,
              width: 4,
            ),
          ),
        ),
        blockquotePadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 8,
        ),
        // Code
        code: GoogleFonts.jetBrainsMono(
          fontSize: 13,
          color: textColor,
          backgroundColor: codeBg,
        ),
        codeblockDecoration: BoxDecoration(
          color: codeBg,
          borderRadius: BorderRadius.circular(8),
        ),
        codeblockPadding: const EdgeInsets.all(16),
        // Links — accent-colored so they match the active theme.
        a: GoogleFonts.crimsonPro(
          fontSize: 18,
          color: accent,
          decoration: TextDecoration.underline,
          decorationColor: accent,
        ),
        // Lists
        listBullet: GoogleFonts.crimsonPro(
          fontSize: 18,
          color: mutedColor,
        ),
        listIndent: 24,
        // Horizontal rule
        horizontalRuleDecoration: BoxDecoration(
          border: Border(
            top: BorderSide(
              color: dark ? AppColors.dividerDark : AppColors.dividerLight,
              width: 0.5,
            ),
          ),
        ),
        // Table
        tableHead: GoogleFonts.inter(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: textColor,
        ),
        tableBody: GoogleFonts.inter(
          fontSize: 13,
          color: textColor,
        ),
        tableBorder: TableBorder.all(
          color: dark ? AppColors.dividerDark : AppColors.dividerLight,
          width: 0.5,
        ),
      ),
    );
  }
}

// ── Cover picker for StoryCreateDialog ───────────────────────────────────────

class _CoverPickerRow extends StatelessWidget {
  final String? path;
  final ValueChanged<String> onPicked;
  final VoidCallback onRemoved;

  const _CoverPickerRow({
    required this.path,
    required this.onPicked,
    required this.onRemoved,
  });

  Future<void> _pick(BuildContext context) async {
    final ok = await PermissionService.instance.ensurePhotos(context);
    if (!ok || !context.mounted) return;
    final p = await ImageService.instance.pickAndSave(
      context: context,
      allowCrop: true,
      cropAspectRatioX: 3,
      cropAspectRatioY: 2,
    );
    if (p != null) onPicked(p);
  }

  @override
  Widget build(BuildContext context) {
    final dark = context.watch<AppState>().isDarkMode;
    final mutedColor = dark ? AppColors.mutedDark : AppColors.mutedLight;
    final hasImage =
        path != null && path!.isNotEmpty && File(path!).existsSync();

    if (hasImage) {
      return Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Image.file(File(path!),
                width: 60, height: 38, fit: BoxFit.cover),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text('Cover added',
                style: GoogleFonts.inter(fontSize: 13, color: mutedColor)),
          ),
          GestureDetector(
            onTap: onRemoved,
            child: Icon(Icons.close_rounded, size: 16, color: mutedColor),
          ),
        ],
      );
    }

    return GestureDetector(
      onTap: () => _pick(context),
      child: Row(
        children: [
          Icon(Icons.add_photo_alternate_outlined,
              size: 18, color: mutedColor.withValues(alpha: 0.7)),
          const SizedBox(width: 8),
          Text(
            'Add cover image (optional)',
            style: GoogleFonts.inter(
                fontSize: 13, color: mutedColor.withValues(alpha: 0.8)),
          ),
        ],
      ),
    );
  }
}
