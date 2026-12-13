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
import '../../services/cloudflare_service.dart';
import '../../theme/app_colors.dart';
import '../../theme/motion.dart';

// ─────────────────────────────────────────────────────────────────────────────
// SHARE SHEET — one implementation, used by the community viewer, the
// reflections viewer and the local reader. Generates Editorial, Magazine,
// Quote Story and Paper cards; the shared text always carries the piece
// link (https://<worker>/p/<id>), and every card prints the short link in
// its footer. Bicolor only: cards are captured side-by-side in either mode,
// so they use the fixed black/white pair rather than mode-swapping ink/paper.
// ─────────────────────────────────────────────────────────────────────────────

// ─────────────────────────────────────────────────────────────────────────────
// SHARE SHEET — generates editorial card formats for social sharing
// Matches the design board: Editorial, Magazine, Quote Story, Paper
// ─────────────────────────────────────────────────────────────────────────────

class SanctuaryShareSheet extends StatefulWidget {
  final PublishedEntry entry;
  final bool isDark;
  final String? profileImagePath;
  const SanctuaryShareSheet(
      {super.key,
      required this.entry,
      required this.isDark,
      this.profileImagePath});

  @override
  State<SanctuaryShareSheet> createState() => _SanctuaryShareSheetState();
}

class _SanctuaryShareSheetState extends State<SanctuaryShareSheet> {
  int _selected = 0; // 0=Editorial, 1=Magazine, 2=Quote, 3=Paper
  bool _sharing = false;
  final _previewKey = GlobalKey();
  late TextEditingController _quoteTextCtrl;
  int _quoteAspect = 0; // 0 = 1:1 square, 1 = 3:4 portrait

  @override
  void initState() {
    super.initState();
    _quoteTextCtrl = TextEditingController(text: widget.entry.preview(300));
  }

  @override
  void dispose() {
    _quoteTextCtrl.dispose();
    super.dispose();
  }

  /// The public landing-page URL for this piece ('' when offline/unconfigured).
  String get _link => CloudflareService.instance.pieceUrl(widget.entry.id);

  Future<void> _copyLink() async {
    final link = _link;
    if (link.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: link));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Link copied. Instagram Stories: paste it as a link sticker — '
          'an uploaded image itself cannot be clickable.',
        ),
      ),
    );
  }

  Widget _buildCard() {
    switch (_selected) {
      case 0:
        return _EditorialShareCard(
            entry: widget.entry,
            profileImagePath: widget.profileImagePath,
            shareLink: _link);
      case 1:
        return _MagazineShareCard(
            entry: widget.entry,
            profileImagePath: widget.profileImagePath,
            shareLink: _link);
      case 2:
        return _QuoteShareCard(
            entry: widget.entry,
            profileImagePath: widget.profileImagePath,
            customText: _quoteTextCtrl.text,
            isSquare: _quoteAspect == 0,
            shareLink: _link);
      default:
        return _PaperShareCard(
            entry: widget.entry,
            profileImagePath: widget.profileImagePath,
            customText: _quoteTextCtrl.text,
            shareLink: _link);
    }
  }

  Future<void> _shareCard() async {
    setState(() => _sharing = true);
    try {
      await Future.delayed(const Duration(milliseconds: 150));
      if (!mounted) return;
      final boundary = _previewKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      if (boundary == null) {
        setState(() => _sharing = false);
        return;
      }

      final image = await boundary.toImage(pixelRatio: 3.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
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

      // Upload the rendered card to R2 (via the Worker) so the shared text
      // carries a hosted image link; on failure we still share the local file.
      String? shareUrl;
      try {
        shareUrl = await CloudflareService.instance
            .uploadShareCard(file.path, widget.entry.id);
      } catch (_) {
        // Upload failed — we still have the local image file to share.
      }

      if (!mounted) return;

      // IMPORTANT: invoke the OS share sheet BEFORE popping this bottom
      // sheet. Popping first was tearing down the widget right as the
      // share sheet tried to appear, so it silently never showed up.
      // The shared text always carries the piece link, plus the hosted
      // card image URL when the upload succeeded.
      final link = _link;
      final shareText = <String>[
        if (widget.entry.title.isNotEmpty) widget.entry.title,
        if (link.isNotEmpty) link,
        if (shareUrl != null) shareUrl,
      ].join('\n');
      await Share.shareXFiles(
        [XFile(file.path, mimeType: 'image/png')],
        text: shareText.isEmpty ? null : shareText,
        subject: widget.entry.title.isEmpty ? 'Cadmus' : widget.entry.title,
        sharePositionOrigin: sharePositionOrigin,
      );

      if (mounted) Navigator.pop(context);
    } catch (e) {
      debugPrint('[SanctuaryShare] $e');
    }
    if (mounted) setState(() => _sharing = false);
  }

  @override
  Widget build(BuildContext context) {
    final bg = widget.isDark ? AppColors.black : AppColors.white;
    final textColor = widget.isDark ? AppColors.textDark : AppColors.textLight;
    final mutedColor =
        widget.isDark ? AppColors.mutedDark : AppColors.mutedLight;
    final bottomPad = MediaQuery.of(context).padding.bottom;
    final cardW = MediaQuery.of(context).size.width - 40;
    // Dynamic card height per format and sub-option
    final double cardH;
    if (_selected == 2) {
      // Quote Story: 1:1 or 3:4
      cardH = _quoteAspect == 0 ? cardW : cardW * 4.0 / 3.0;
    } else if (_selected == 3) {
      // Paper: 2:3 portrait
      cardH = cardW * 3.0 / 2.0;
    } else if (_selected == 1) {
      // Magazine: taller now that it carries excerpt + meta + link.
      cardH = cardW * 0.72;
    } else {
      cardH = 200.0;
    }

    return Container(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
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

              // ── Header ───────────────────────────────────────────
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Text('Share beautifully',
                    style: GoogleFonts.crimsonPro(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        color: textColor)),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 2, 24, 12),
                child: Text('Choose a card format.',
                    style: GoogleFonts.inter(fontSize: 12, color: mutedColor)),
              ),

              // ── Format tabs ──────────────────────────────────────
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(children: [
                  _ShareTab(
                    label: 'Editorial',
                    icon: Icons.auto_stories_outlined,
                    selected: _selected == 0,
                    onTap: () => setState(() => _selected = 0),
                  ),
                  _ShareTab(
                    label: 'Magazine',
                    icon: Icons.photo_library_outlined,
                    selected: _selected == 1,
                    onTap: () => setState(() => _selected = 1),
                  ),
                  _ShareTab(
                    label: 'Quote Story',
                    icon: Icons.format_quote_rounded,
                    selected: _selected == 2,
                    onTap: () => setState(() => _selected = 2),
                  ),
                  _ShareTab(
                    label: 'Paper',
                    icon: Icons.article_outlined,
                    selected: _selected == 3,
                    onTap: () => setState(() => _selected = 3),
                  ),
                ]),
              ),
              const SizedBox(height: 14),

              // ── Aspect ratio picker for Quote Story ──────────────
              if (_selected == 2) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('ASPECT RATIO',
                          style: GoogleFonts.inter(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: mutedColor,
                              letterSpacing: 1.5)),
                      const SizedBox(height: 8),
                      Row(children: [
                        _SizeChip(
                          label: '1 : 1  Square',
                          selected: _quoteAspect == 0,
                          onTap: () => setState(() => _quoteAspect = 0),
                          mutedColor: mutedColor,
                        ),
                        const SizedBox(width: 10),
                        _SizeChip(
                          label: '3 : 4  Portrait',
                          selected: _quoteAspect == 1,
                          onTap: () => setState(() => _quoteAspect = 1),
                          mutedColor: mutedColor,
                        ),
                      ]),
                    ],
                  ),
                ),
              ],

              // ── Custom text editor for Quote / Paper formats ──────
              if (_selected == 2 || _selected == 3)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'EDIT QUOTE TEXT',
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

              // ── Card preview (also the capture target) ───────────
              // Swipe the preview sideways to cycle formats (tabs still work).
              GestureDetector(
                onHorizontalDragEnd: (d) {
                  final v = d.primaryVelocity ?? 0;
                  if (v < -300) {
                    setState(() => _selected = (_selected + 1) % 4);
                  } else if (v > 300) {
                    setState(() => _selected = (_selected + 3) % 4);
                  }
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: RepaintBoundary(
                      key: _previewKey,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 280),
                        curve: const SpringCurve(stiffness: 170, seconds: 0.28),
                        height: cardH,
                        child: _buildCard(),
                      ),
                    ),
                  ),
                ),
              ),

              // ── Format hint ──────────────────────────────────────
              if (_selected == 2 || _selected == 3)
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
                  child: Text(
                      _selected == 2
                          ? 'Great for Instagram & TikTok Stories'
                          : 'Great for portrait sharing · 2:3 ratio',
                      style: GoogleFonts.inter(
                          fontSize: 10,
                          color: mutedColor,
                          fontStyle: FontStyle.italic)),
                ),
              const SizedBox(height: 16),

              // ── Share image + Copy link ──────────────────────────
              Padding(
                padding: EdgeInsets.fromLTRB(24, 0, 24, bottomPad + 12),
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
                                : Row(mainAxisSize: MainAxisSize.min, children: [
                                    Icon(Icons.ios_share_outlined,
                                        size: 16, color: AppColors.paper),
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
                    const SizedBox(width: 10),
                    Pressable(
                      onTap: _link.isEmpty ? null : _copyLink,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 18, vertical: 14),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                              color: AppColors.ink.withValues(alpha: 0.3)),
                        ),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Icon(Icons.link_rounded,
                              size: 16,
                              color: AppColors.ink.withValues(alpha: 0.7)),
                          const SizedBox(width: 6),
                          Text('Copy link',
                              style: GoogleFonts.inter(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.ink)),
                        ]),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Format tab pill ───────────────────────────────────────────────────────────

class _ShareTab extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;
  const _ShareTab(
      {required this.label,
      required this.icon,
      required this.selected,
      required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        margin: const EdgeInsets.only(right: 8),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color:
              selected ? AppColors.accent.withValues(alpha: 0.12) : Colors.transparent,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
              color: selected
                  ? AppColors.accent.withValues(alpha: 0.5)
                  : AppColors.ink.withValues(alpha: 0.25)),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon,
              size: 13,
              color: selected
                  ? AppColors.accent
                  : AppColors.ink.withValues(alpha: 0.55)),
          const SizedBox(width: 5),
          Text(label,
              style: GoogleFonts.inter(
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                  color: selected
                      ? AppColors.accent
                      : AppColors.ink.withValues(alpha: 0.55))),
        ]),
      ),
    );
  }
}

// ── Sanctuary watermark ───────────────────────────────────────────────────────

class _SanctuaryMark extends StatelessWidget {
  final bool light;
  const _SanctuaryMark({this.light = false});

  @override
  Widget build(BuildContext context) {
    final color =
        light ? Colors.white.withValues(alpha: 0.55) : AppColors.black.withValues(alpha: 0.58);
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
  final String shareLink;
  const _EditorialShareCard(
      {required this.entry, this.profileImagePath, this.shareLink = ''});

  @override
  Widget build(BuildContext context) {
    final hasImage = entry.headerImage != null &&
        entry.headerImage!.isNotEmpty &&
        File(entry.headerImage!).existsSync();
    const catColor = AppColors.black;
    final authorInitial =
        entry.authorLabel.isNotEmpty ? entry.authorLabel[0].toUpperCase() : 'A';
    final hasProfileImage = profileImagePath != null &&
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
                    child: Text(
                      entry.preview(100),
                      style: GoogleFonts.inter(
                          fontSize: 9,
                          color: AppColors.black.withValues(alpha: 0.58),
                          height: 1.55),
                      overflow: TextOverflow.fade,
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
                  if (shareLink.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(shareLink,
                        style: GoogleFonts.inter(
                            fontSize: 7,
                            color: AppColors.black.withValues(alpha: 0.45)),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis),
                  ],
                ],
              ),
            ),
          ),
          // Right: header image or gradient
          Expanded(
            flex: 45,
            child: hasImage
                ? Image.file(File(entry.headerImage!), fit: BoxFit.cover)
                : Container(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [AppColors.black, Color(0xFF2B2B2B)],
                      ),
                    ),
                    child: Center(
                        child: Icon(Icons.nightlight_rounded,
                            size: 32, color: Colors.white.withValues(alpha: 0.15))),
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
  final String shareLink;
  const _MagazineShareCard(
      {required this.entry, this.profileImagePath, this.shareLink = ''});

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
            : Container(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [AppColors.black, Color(0xFF212121)],
                  ),
                ),
              ),
        // Scrim
        Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Colors.transparent, Colors.black.withValues(alpha: 0.90)],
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
                Text(entry.preview(120),
                    style: GoogleFonts.inter(
                        fontSize: 9.5,
                        color: Colors.white.withValues(alpha: 0.88),
                        height: 1.45),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis),
              ],
              const SizedBox(height: 8),
              Text('${entry.authorLabel} · $date · $readTime',
                  style: GoogleFonts.inter(
                      fontSize: 8,
                      color: Colors.white.withValues(alpha: 0.75),
                      fontWeight: FontWeight.w500)),
              const SizedBox(height: 6),
              Row(children: [
                Expanded(
                  child: Text(shareLink,
                      style: GoogleFonts.inter(
                          fontSize: 7,
                          color: Colors.white.withValues(alpha: 0.55)),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                ),
                const SizedBox(width: 8),
                const _SanctuaryMark(light: true),
              ]),
            ],
          ),
        ),
      ],
    );
  }
}

// ── Auto-fit text: reduces font size until text fits the given constraints ────

class _AutoFitText extends StatelessWidget {
  final String text;
  final TextStyle baseStyle;
  final BoxConstraints constraints;

  const _AutoFitText({
    required this.text,
    required this.baseStyle,
    required this.constraints,
  });

  @override
  Widget build(BuildContext context) {
    if (constraints.maxHeight.isInfinite || constraints.maxWidth.isInfinite) {
      return Text(text, style: baseStyle);
    }
    double fontSize = baseStyle.fontSize ?? 14.0;
    const double minFontSize = 7.0;
    TextStyle style = baseStyle;
    while (fontSize > minFontSize) {
      final tp = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: ui.TextDirection.ltr,
        maxLines: null,
      )..layout(maxWidth: constraints.maxWidth);
      if (tp.height <= constraints.maxHeight) break;
      fontSize -= 0.5;
      style = baseStyle.copyWith(fontSize: fontSize);
    }
    return Text(text, style: style);
  }
}

// ── Size chip for aspect ratio selector ───────────────────────────────────────

class _SizeChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Color mutedColor;

  const _SizeChip({
    required this.label,
    required this.selected,
    required this.onTap,
    required this.mutedColor,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color:
              selected ? AppColors.accent.withValues(alpha: 0.12) : Colors.transparent,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected
                ? AppColors.accent.withValues(alpha: 0.5)
                : mutedColor.withValues(alpha: 0.3),
            width: 1.5,
          ),
        ),
        child: Text(
          label,
          style: GoogleFonts.inter(
            fontSize: 12,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            color: selected ? AppColors.accent : mutedColor,
          ),
        ),
      ),
    );
  }
}

// ── Card 3: Quote Story — dark, 1:1 or 3:4, auto-sizing text ─────────────────

class _QuoteShareCard extends StatelessWidget {
  final PublishedEntry entry;
  final String? profileImagePath;
  final String? customText;
  final bool isSquare; // true = 1:1, false = 3:4
  final String shareLink;

  const _QuoteShareCard({
    required this.entry,
    this.profileImagePath,
    this.customText,
    this.isSquare = false,
    this.shareLink = '',
  });

  @override
  Widget build(BuildContext context) {
    final quote = (customText?.trim().isNotEmpty == true)
        ? customText!
        : entry.preview(240);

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
            child: LayoutBuilder(
              builder: (ctx, constraints) => _AutoFitText(
                text: quote,
                baseStyle: GoogleFonts.crimsonPro(
                    fontSize: isSquare ? 15 : 17,
                    color: AppColors.white,
                    height: 1.75),
                constraints: constraints,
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
          if (shareLink.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(shareLink,
                style: GoogleFonts.inter(
                    fontSize: 8,
                    color: AppColors.white.withValues(alpha: 0.45)),
                maxLines: 1,
                overflow: TextOverflow.ellipsis),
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
  final String shareLink;

  const _PaperShareCard(
      {required this.entry,
      this.profileImagePath,
      this.customText,
      this.shareLink = ''});

  @override
  Widget build(BuildContext context) {
    final bodyText = (customText?.trim().isNotEmpty == true)
        ? customText!
        : entry.preview(200);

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
              height: 0.5,
              color: AppColors.black.withValues(alpha: 0.12)),
          const SizedBox(height: 12),
          // Auto-sized body text to fill remaining card space
          Expanded(
            child: LayoutBuilder(
              builder: (ctx, constraints) => _AutoFitText(
                text: bodyText,
                baseStyle: GoogleFonts.crimsonPro(
                    fontSize: 13, color: AppColors.black.withValues(alpha: 0.58), height: 1.65),
                constraints: constraints,
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(children: [
            Text(entry.authorLabel,
                style: GoogleFonts.inter(
                    fontSize: 8,
                    fontWeight: FontWeight.w600,
                    color: AppColors.black)),
            const Spacer(),
            const _SanctuaryMark(),
          ]),
          if (shareLink.isNotEmpty) ...[
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.centerRight,
              child: Text(shareLink,
                  style: GoogleFonts.inter(
                      fontSize: 7,
                      color: AppColors.black.withValues(alpha: 0.45)),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis),
            ),
          ],
        ],
      ),
    );
  }
}
