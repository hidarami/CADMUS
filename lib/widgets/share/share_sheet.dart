import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../models/published_entry.dart';
import '../../models/editor_block.dart';
import '../../models/literary_content.dart';
import '../literary_text_span.dart';
import '../../services/cloudflare_service.dart';
import '../../theme/app_colors.dart';
import '../../theme/motion.dart';

import '../spring_segmented.dart';

// Links belong to public pieces and travel separately from the artwork.

class SanctuaryShareSheet extends StatefulWidget {
  final PublishedEntry entry;
  final bool isDark;
  final bool published;
  final String? profileImagePath;
  const SanctuaryShareSheet(
      {super.key,
      required this.entry,
      required this.isDark,
      this.published = false,
      this.profileImagePath});

  @override
  State<SanctuaryShareSheet> createState() => _SanctuaryShareSheetState();
}

class _SanctuaryShareSheetState extends State<SanctuaryShareSheet> {
  int _selected = 0; // 0=Editorial, 1=Magazine, 2=Quote, 3=Paper
  bool _sharing = false;
  final _pages = PageController();
  final _previewKeys = List.generate(4, (_) => GlobalKey());
  bool _copied = false;
  late TextEditingController _quoteTextCtrl;
  int _aspect = 0;
  late String _initialExcerpt;

  @override
  void initState() {
    super.initState();
    _initialExcerpt = _excerptBlocks(
      widget.entry,
      300,
    ).map((block) => block.text).join('\n\n');
    _quoteTextCtrl = TextEditingController(text: _initialExcerpt);
  }

  @override
  void dispose() {
    _pages.dispose();
    _quoteTextCtrl.dispose();
    super.dispose();
  }

  /// The public landing-page URL for this piece ('' when offline/unconfigured).
  String get _link => widget.published
      ? CloudflareService.instance.pieceUrl(widget.entry.id)
      : '';

  Future<void> _copyLink() async {
    final link = _link;
    if (link.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: link));
    if (!mounted) return;
    setState(() => _copied = true);
  }

  Widget _buildCard(int index) {
    final edited = _quoteTextCtrl.text == _initialExcerpt
        ? null
        : _quoteTextCtrl.text;
    switch (index) {
      case 0:
        return _EditorialShareCard(
            entry: widget.entry, profileImagePath: widget.profileImagePath);
      case 1:
        return _MagazineShareCard(
            entry: widget.entry, profileImagePath: widget.profileImagePath);
      case 2:
        return _QuoteShareCard(
          entry: widget.entry,
          profileImagePath: widget.profileImagePath,
          customText: edited,
          isSquare: _aspect == 0,
        );
      default:
        return _PaperShareCard(
          entry: widget.entry,
          profileImagePath: widget.profileImagePath,
          customText: edited,
        );
    }
  }

  Future<void> _shareCard({bool story = false}) async {
    if (_sharing ||
        !_pages.hasClients ||
        _pages.position.isScrollingNotifier.value) {
      return;
    }
    setState(() => _sharing = true);
    try {
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      final boundary = _previewKeys[_selected]
          .currentContext
          ?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) {
        setState(() => _sharing = false);
        return;
      }

      final image = await boundary.toImage(pixelRatio: 3.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (byteData == null) {
        setState(() => _sharing = false);
        return;
      }

      final bytes = byteData.buffer.asUint8List();
      final dir = await getTemporaryDirectory();
      final file = File(
          '${dir.path}/sanctuary_${DateTime.now().millisecondsSinceEpoch}.png');
      await file.writeAsBytes(bytes);

      if (!mounted) return;
      // Anchor point for the share sheet (required on iPad, and generally
      // safer than invoking share after this widget has been popped).
      Rect? sharePositionOrigin;
      final box = context.findRenderObject() as RenderBox?;
      if (box != null) {
        sharePositionOrigin = box.localToGlobal(Offset.zero) & box.size;
      }

      // Share the local image directly. A private piece has no public URL.
      if (story) {
        await _copyLink();
        if (!mounted) return;
      }
      final link = _link;
      final shareText = <String>[
        if (widget.entry.title.isNotEmpty) widget.entry.title,
        if (link.isNotEmpty) link,
      ].join('\n');
      final result = await Share.shareXFiles(
        [XFile(file.path, mimeType: 'image/png')],
        text: story || shareText.isEmpty ? null : shareText,
        subject: widget.entry.title.isEmpty ? 'Cadmus' : widget.entry.title,
        sharePositionOrigin: sharePositionOrigin,
      );

      if (mounted &&
          result.status == ShareResultStatus.success &&
          ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Could not share the image. Please try again.')));
      }
    }
    if (mounted) setState(() => _sharing = false);
  }

  @override
  Widget build(BuildContext context) {
    final bg = widget.isDark ? AppColors.black : AppColors.white;
    final textColor = widget.isDark ? AppColors.textDark : AppColors.textLight;
    final mutedColor =
        widget.isDark ? AppColors.mutedDark : AppColors.mutedLight;
    final previewHeight =
        (MediaQuery.sizeOf(context).height * .37).clamp(210.0, 360.0);

    return Padding(
        padding:
            EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: Container(
          decoration: BoxDecoration(
            color: bg,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: SafeArea(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // ── Drag handle ──────────────────────────────────────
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
                  const SizedBox(height: 16),

                  Text('Share a piece',
                      style: GoogleFonts.crimsonPro(
                          fontSize: 24,
                          fontWeight: FontWeight.w700,
                          color: textColor)),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: SpringSegmentedControl(
                      labels: const ['Editorial', 'Magazine', 'Quote', 'Paper'],
                      index: _selected,
                      onChanged: (i) {
                        FocusScope.of(context).unfocus();
                        _pages.jumpToPage(i);
                      },
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: previewHeight,
                    child: PageView.builder(
                      controller: _pages,
                      itemCount: 4,
                      onPageChanged: (i) => setState(() => _selected = i),
                      itemBuilder: (context, index) {
                        final height = [360.0, 480.0, 640.0][_aspect];
                        return Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 20),
                          child: FittedBox(
                            fit: BoxFit.contain,
                            child: DecoratedBox(
                              position: DecorationPosition.foreground,
                              decoration: BoxDecoration(
                                  border: Border.all(
                                      color: textColor.withValues(alpha: .2))),
                              child: RepaintBoundary(
                                key: _previewKeys[index],
                                child: SizedBox(
                                    width: 360,
                                    height: height,
                                    child: MediaQuery.withNoTextScaling(
                                        child: _buildCard(index))),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 14),

                  Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
                      child: SpringSegmentedControl(
                        labels: const ['1:1', '3:4', '9:16'],
                        index: _aspect,
                        onChanged: (i) => setState(() => _aspect = i),
                      ),
                    ),

                  // ── Custom text editor for Quote / Paper formats ──────
                  if (_selected == 2 || _selected == 3)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'EXCERPT',
                            style: GoogleFonts.inter(
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                color: mutedColor,
                                letterSpacing: 1.5),
                          ),
                          const SizedBox(height: 6),
                          Container(
                            decoration: BoxDecoration(
                              color: widget.isDark
                                  ? Colors.white.withValues(alpha: 0.06)
                                  : Colors.black.withValues(alpha: 0.04),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                  color: widget.isDark
                                      ? Colors.white.withValues(alpha: 0.1)
                                      : Colors.black.withValues(alpha: 0.08)),
                            ),
                            child: TextField(
                              controller: _quoteTextCtrl,
                              maxLines: 4,
                              minLines: 2,
                              onChanged: (_) => setState(() {}),
                              style: GoogleFonts.crimsonPro(
                                  fontSize: 14, color: textColor, height: 1.6),
                              decoration: InputDecoration(
                                border: InputBorder.none,
                                contentPadding: const EdgeInsets.all(12),
                                hintText: 'Enter quote text for the card...',
                                hintStyle: GoogleFonts.inter(
                                    fontSize: 13,
                                    color: mutedColor,
                                    fontStyle: FontStyle.italic),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                  const SizedBox(height: 16),

                  if (_link.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                      child: ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Share to Stories'),
                        subtitle: const Text(
                            'Copies the link. In Instagram, add a Link sticker and paste it.'),
                        trailing: const Icon(Icons.arrow_outward_rounded),
                        onTap: _sharing ? null : () => _shareCard(story: true),
                      ),
                    ),
                  // ── Share image + Copy link ──────────────────────────
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    child: Row(
                      children: [
                        Expanded(
                          child: Pressable(
                            onTap: _sharing ? null : _shareCard,
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              decoration: BoxDecoration(
                                color: AppColors.ink,
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Center(
                                child: _sharing
                                    ? SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(
                                            strokeWidth: 1.5,
                                            color: AppColors.paper))
                                    : Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                            Icon(Icons.ios_share_outlined,
                                                size: 16,
                                                color: AppColors.paper),
                                            const SizedBox(width: 8),
                                            Text('Share image',
                                                style: GoogleFonts.inter(
                                                    fontSize: 14,
                                                    fontWeight: FontWeight.w600,
                                                    color: AppColors.paper)),
                                          ]),
                              ),
                            ),
                          ),
                        ),
                        if (_link.isNotEmpty) ...[
                          const SizedBox(width: 10),
                          OutlinedButton.icon(
                            onPressed: _sharing ? null : _copyLink,
                            icon: const Icon(Icons.link_rounded, size: 16),
                            label: Text(_copied ? 'Copied' : 'Copy link'),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ));
  }
}

// ── Sanctuary watermark ───────────────────────────────────────────────────────

class _SanctuaryMark extends StatelessWidget {
  final bool light;
  const _SanctuaryMark({this.light = false});

  @override
  Widget build(BuildContext context) {
    final color = light
        ? Colors.white.withValues(alpha: 0.55)
        : AppColors.black.withValues(alpha: 0.58);
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(Icons.edit_note_rounded, size: 10, color: color),
      const SizedBox(width: 4),
      Text('Cadmus',
          style: GoogleFonts.inter(
              fontSize: 8,
              fontWeight: FontWeight.w600,
              color: color,
              letterSpacing: 1.4)),
    ]);
  }
}

// ── Card 1: Editorial — text left, image right ────────────────────────────────

class _EditorialShareCard extends StatelessWidget {
  final PublishedEntry entry;
  final String? profileImagePath;
  const _EditorialShareCard({required this.entry, this.profileImagePath});

  @override
  Widget build(BuildContext context) {
    final hasImage = entry.headerImage != null &&
        entry.headerImage!.isNotEmpty &&
        File(entry.headerImage!).existsSync();
    const catColor = AppColors.black;
    final authorInitial =
        entry.authorLabel.isNotEmpty ? entry.authorLabel[0].toUpperCase() : 'A';
    final hasProfileImage = !entry.isAnonymous &&
        profileImagePath != null &&
        profileImagePath!.isNotEmpty &&
        File(profileImagePath!).existsSync();

    return Container(
      color: AppColors.white,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Left: all text content
          Expanded(
            flex: 55,
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (entry.category != null && entry.category!.isNotEmpty) ...[
                    Text(
                      entry.category!.toUpperCase(),
                      style: GoogleFonts.inter(
                          fontSize: 7,
                          fontWeight: FontWeight.w700,
                          color: catColor,
                          letterSpacing: 1.5),
                    ),
                    const SizedBox(height: 6),
                  ],
                  Text(
                    entry.title.isEmpty ? 'Untitled' : entry.title,
                    style: GoogleFonts.crimsonPro(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: AppColors.black,
                        height: 1.2),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: _ShareExcerpt(
                      entry: entry,
                      limit: 100,
                      style: GoogleFonts.inter(
                        fontSize: 9,
                        color: AppColors.black.withValues(alpha: 0.58),
                        height: 1.55,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  // Author row
                  Row(children: [
                    ClipOval(
                      child: hasProfileImage
                          ? Image.file(File(profileImagePath!),
                              width: 16, height: 16, fit: BoxFit.cover)
                          : Container(
                              width: 16,
                              height: 16,
                              color: AppColors.black,
                              child: Center(
                                  child: Text(authorInitial,
                                      style: const TextStyle(
                                          fontSize: 8,
                                          color: Colors.white,
                                          fontWeight: FontWeight.w700)))),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                        child: Text(entry.authorLabel,
                            style: GoogleFonts.inter(
                                fontSize: 8,
                                fontWeight: FontWeight.w600,
                                color: AppColors.black),
                            overflow: TextOverflow.ellipsis)),
                  ]),
                  const SizedBox(height: 6),
                  const _SanctuaryMark(),
                ],
              ),
            ),
          ),
          // Give pieces without a cover a typographic initial.
          Expanded(
            flex: 45,
            child: hasImage
                ? Image.file(File(entry.headerImage!), fit: BoxFit.cover)
                : ColoredBox(
                    color: AppColors.black,
                    child: Center(
                        child: Text(
                      (entry.title.trim().isEmpty
                              ? entry.authorLabel
                              : entry.title.trim())
                          .characters
                          .first
                          .toUpperCase(),
                      style: GoogleFonts.crimsonPro(
                          fontSize: 112, color: AppColors.white, height: 1),
                    )),
                  ),
          ),
        ],
      ),
    );
  }
}

// ── Card 2: Magazine — full-bleed image with gradient overlay ─────────────────

class _MagazineShareCard extends StatelessWidget {
  final PublishedEntry entry;
  final String? profileImagePath;
  const _MagazineShareCard({required this.entry, this.profileImagePath});

  @override
  Widget build(BuildContext context) {
    final hasImage = entry.headerImage != null &&
        entry.headerImage!.isNotEmpty &&
        File(entry.headerImage!).existsSync();
    final words = entry.content
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .length;
    final readTime = '${(words / 200).ceil().clamp(1, 99)} min read';
    final date = DateFormat('d MMM yyyy').format(entry.createdAt);

    return Stack(
      fit: StackFit.expand,
      children: [
        // Background
        hasImage
            ? Image.file(File(entry.headerImage!), fit: BoxFit.cover)
            : const ColoredBox(color: AppColors.black),
        // Scrim
        Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.transparent,
                Colors.black.withValues(alpha: 0.90)
              ],
              stops: const [0.25, 1.0],
            ),
          ),
        ),
        // Text content anchored at bottom
        Positioned(
          left: 16,
          right: 16,
          bottom: 16,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (entry.category != null && entry.category!.isNotEmpty)
                Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                      color: AppColors.white,
                      borderRadius: BorderRadius.circular(3)),
                  child: Text(
                    entry.category!.toUpperCase(),
                    style: GoogleFonts.inter(
                        fontSize: 7,
                        fontWeight: FontWeight.w700,
                        color: AppColors.black,
                        letterSpacing: 1.0),
                  ),
                ),
              Text(
                entry.title.isEmpty ? 'Untitled' : entry.title,
                style: GoogleFonts.crimsonPro(
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                    height: 1.2),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              if (entry.content.isNotEmpty) ...[
                const SizedBox(height: 6),
                _ShareExcerpt(
                  entry: entry,
                  limit: 120,
                  style: GoogleFonts.inter(
                    fontSize: 9.5,
                    color: Colors.white.withValues(alpha: 0.88),
                    height: 1.45,
                  ),
                ),
              ],
              const SizedBox(height: 8),
              Text('${entry.authorLabel} · $date · $readTime',
                  style: GoogleFonts.inter(
                      fontSize: 8,
                      color: Colors.white.withValues(alpha: 0.75),
                      fontWeight: FontWeight.w500)),
              const SizedBox(height: 6),
              const Align(
                  alignment: Alignment.centerRight,
                  child: _SanctuaryMark(light: true)),
            ],
          ),
        ),
      ],
    );
  }
}

List<TextBlock> _excerptBlocks(PublishedEntry entry, int limit) {
  final source = entry.blocksJson == null
      ? const <TextBlock>[]
      : deserializeBlocks(entry.blocksJson!).whereType<TextBlock>();
  final excerpts = <TextBlock>[];
  var remaining = limit;
  for (final block in source) {
    if (block.text.isEmpty) continue;
    final segment = block.text.characters.take(remaining).toString();
    excerpts.add(block.copyWith(text: segment));
    remaining -= segment.characters.length;
    if (remaining == 0) break;
  }
  if (excerpts.isEmpty) {
    excerpts.add(TextBlock(id: entry.id, text: entry.preview(limit)));
  }
  return excerpts;
}

class _ShareExcerpt extends StatelessWidget {
  const _ShareExcerpt({
    required this.entry,
    required this.limit,
    required this.style,
    this.customText,
  });

  final PublishedEntry entry;
  final int limit;
  final TextStyle style;
  final String? customText;

  @override
  Widget build(BuildContext context) {
    final custom = customText;
    final blocks = custom == null
        ? _excerptBlocks(entry, limit)
        : [TextBlock(id: entry.id, text: custom)];
    return LayoutBuilder(
      builder: (context, constraints) {
        final direction = Directionality.of(context);
        final maxHeight = constraints.hasBoundedHeight
            ? constraints.maxHeight
            : 54.0;
        var size = style.fontSize ?? 14;
        var fitted = style;
        while (size > 7) {
          var height = 0.0;
          for (final block in blocks) {
            final painter = TextPainter(
              text: literaryTextSpan(block, fitted),
              textDirection: direction,
            )..layout(maxWidth: constraints.maxWidth);
            height += painter.height + _spacing(block);
            painter.dispose();
          }
          if (height <= maxHeight) break;
          size -= 0.5;
          fitted = style.copyWith(fontSize: size);
        }
        return SizedBox(
          height: maxHeight,
          child: ClipRect(
            child: OverflowBox(
              alignment: Alignment.topLeft,
              minHeight: 0,
              maxHeight: double.infinity,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final block in blocks)
                    Padding(
                      padding: EdgeInsets.only(bottom: _spacing(block)),
                      child: Text.rich(
                        literaryTextSpan(block, fitted),
                        textAlign: _alignment(block),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  double _spacing(TextBlock block) => switch (block.type) {
    BlockType.verse => 0,
    BlockType.stanza => 10,
    _ => 5,
  };

  TextAlign _alignment(TextBlock block) =>
      switch (literaryAlignment(block, entry.literaryForm)) {
        'center' => TextAlign.center,
        'right' => TextAlign.right,
        'justify' => TextAlign.justify,
        _ => TextAlign.left,
      };
}

// ── Card 3: Quote Story — dark, 1:1 or 3:4, auto-sizing text ─────────────────

class _QuoteShareCard extends StatelessWidget {
  final PublishedEntry entry;
  final String? profileImagePath;
  final String? customText;
  final bool isSquare; // true = 1:1, false = 3:4

  const _QuoteShareCard({
    required this.entry,
    this.profileImagePath,
    this.customText,
    this.isSquare = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppColors.black,
      padding: const EdgeInsets.fromLTRB(22, 18, 22, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Sanctuary branding
          const _SanctuaryMark(light: true),
          SizedBox(height: isSquare ? 14 : 22),
          // Decorative quotation mark
          Text('"',
              style: GoogleFonts.crimsonPro(
                  fontSize: isSquare ? 48 : 64,
                  color: AppColors.white.withValues(alpha: 0.35),
                  height: 0.8)),
          const SizedBox(height: 6),
          // Auto-sized quote text
          Expanded(
            child: _ShareExcerpt(
              entry: entry,
              limit: 300,
              customText: customText,
              style: GoogleFonts.crimsonPro(
                fontSize: isSquare ? 23 : 26,
                color: AppColors.white,
                height: 1.75,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Container(height: 0.5, color: Colors.white.withValues(alpha: 0.12)),
          const SizedBox(height: 10),
          Text('— ${entry.authorLabel}',
              style: GoogleFonts.inter(
                  fontSize: 10,
                  color: AppColors.white.withValues(alpha: 0.6),
                  letterSpacing: 0.3)),
          if (entry.category != null && entry.category!.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(
              entry.category!.toUpperCase(),
              style: GoogleFonts.inter(
                  fontSize: 8,
                  fontWeight: FontWeight.w700,
                  color: AppColors.white.withValues(alpha: 0.8),
                  letterSpacing: 1.2),
            ),
          ],
        ],
      ),
    );
  }
}

// ── Card 4: Paper — warm cream, 2:3 portrait, auto-sizing body text ───────────

class _PaperShareCard extends StatelessWidget {
  final PublishedEntry entry;
  final String? profileImagePath;
  final String? customText;

  const _PaperShareCard(
      {required this.entry, this.profileImagePath, this.customText});

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppColors.white,
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (entry.category != null && entry.category!.isNotEmpty) ...[
            Text(
              entry.category!.toUpperCase(),
              style: GoogleFonts.inter(
                  fontSize: 7,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.8,
                  color: AppColors.black.withValues(alpha: 0.55)),
            ),
            const SizedBox(height: 8),
          ],
          Text(
            entry.title.isEmpty ? 'Untitled' : entry.title,
            style: GoogleFonts.crimsonPro(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                color: AppColors.black,
                height: 1.2),
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 12),
          Container(
              height: 0.5, color: AppColors.black.withValues(alpha: 0.12)),
          const SizedBox(height: 12),
          // Auto-sized body text to fill remaining card space
          Expanded(
            child: _ShareExcerpt(
              entry: entry,
              limit: 300,
              customText: customText,
              style: GoogleFonts.crimsonPro(
                fontSize: 19,
                color: AppColors.black.withValues(alpha: 0.8),
                height: 1.65,
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
                child: Text(entry.authorLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: AppColors.black))),
            const _SanctuaryMark(),
          ]),
        ],
      ),
    );
  }
}
