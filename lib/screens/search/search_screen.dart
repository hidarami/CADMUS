import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';

import '../../models/entry.dart';
import '../../providers/app_state.dart';
import '../../providers/palette_state.dart';
import '../../theme/app_colors.dart';
import '../../theme/motion.dart';
import '../entry_read/entry_read_screen.dart';

// ─────────────────────────────────────────────────────────────────────────────
// SEARCH SCREEN
// Full-text search across all non-deleted entries.
// Swipe left-to-right to exit (spec rule — no back button).
// ─────────────────────────────────────────────────────────────────────────────

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _controller = TextEditingController();
  final _focusNode = FocusNode();
  String _query = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance
        .addPostFrameCallback((_) => _focusNode.requestFocus());
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    final query = value.trim().toLowerCase();
    if (_query != query) setState(() => _query = query);
  }

  @override
  Widget build(BuildContext context) {
    final (dark, library) = context.select(
      (AppState state) => (state.isDarkMode, state.library),
    );
    final results = library.matching(_query).toList(growable: false);
    final bg = context.watch<PaletteState>().backgroundFor(dark);
    final textColor = AppColors.readableText(bg);
    final mutedColor = AppColors.readableMuted(bg);

    return GestureDetector(
      onHorizontalDragEnd: (d) {
        if ((d.primaryVelocity ?? 0) > 300) Navigator.of(context).pop();
      },
      child: Scaffold(
        backgroundColor: bg,
        body: SafeArea(
          child: Column(
            children: [
              // ── Search bar ────────────────────────────────────────────────
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 16, 16, 8),
                child: Row(
                  children: [
                    GestureDetector(
                      onTap: () => Navigator.of(context).pop(),
                      child: SizedBox(
                        width: 44,
                        height: 44,
                        child: Icon(Icons.chevron_left_rounded,
                            size: 28, color: mutedColor),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Container(
                        height: 44,
                        decoration: ShapeDecoration(
                          color: dark
                              ? Colors.white.withValues(alpha: 0.07)
                              : Colors.black.withValues(alpha: 0.05),
                          shape: Squircle.border(14),
                        ),
                        child: TextField(
                          controller: _controller,
                          focusNode: _focusNode,
                          onChanged: _onQueryChanged,
                          style:
                              GoogleFonts.inter(fontSize: 15, color: textColor),
                          decoration: InputDecoration(
                            border: InputBorder.none,
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 12),
                            hintText: 'Search your writing...',
                            hintStyle: GoogleFonts.inter(
                                fontSize: 15, color: mutedColor),
                            prefixIcon: Icon(Icons.search_rounded,
                                size: 18, color: mutedColor),
                            suffixIcon: _query.isNotEmpty
                                ? GestureDetector(
                                    onTap: () {
                                      _controller.clear();
                                      _onQueryChanged('');
                                    },
                                    child: Icon(Icons.close_rounded,
                                        size: 16, color: mutedColor),
                                  )
                                : null,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // ── Results ───────────────────────────────────────────────────
              Expanded(
                child: _query.isEmpty
                    ? _SearchHint(mutedColor: mutedColor)
                    : results.isEmpty
                        ? _NoResults(query: _query, mutedColor: mutedColor)
                        : ListView.builder(
                            physics: const BouncingScrollPhysics(),
                            padding: const EdgeInsets.fromLTRB(16, 4, 16, 48),
                            itemCount: results.length,
                            itemBuilder: (ctx, i) => _ResultTile(
                              result: _SearchResult(
                                  entry: results[i], query: _query),
                              textColor: textColor,
                              mutedColor: mutedColor,
                              isDark: dark,
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute(
                                    builder: (_) =>
                                        EntryReadScreen(entry: results[i])),
                              ),
                            ),
                          ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Search result model ───────────────────────────────────────────────────────

class _SearchResult {
  final Entry entry;
  final String query;

  _SearchResult({required this.entry, required this.query});

  late final String snippet = _snippet();

  String _snippet() {
    final text = entry.content;
    if (text.isEmpty) return '';
    final lower = text.toLowerCase();
    final idx = lower.indexOf(query);
    if (idx == -1) return entry.preview(120);
    final start = (idx - 40).clamp(0, text.length);
    final end = (idx + query.length + 80).clamp(0, text.length);
    return '${start > 0 ? '…' : ''}${text.substring(start, end)}${end < text.length ? '…' : ''}';
  }
}

class _ResultTile extends StatelessWidget {
  final _SearchResult result;
  final Color textColor;
  final Color mutedColor;
  final bool isDark;
  final VoidCallback onTap;

  const _ResultTile({
    required this.result,
    required this.textColor,
    required this.mutedColor,
    required this.isDark,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Surface(
        radius: 16,
        color: isDark
            ? Colors.white.withValues(alpha: 0.05)
            : Colors.black.withValues(alpha: 0.03),
        padding: const EdgeInsets.all(16),
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              result.entry.displayTitle,
              style: GoogleFonts.crimsonPro(
                  fontSize: 18, fontWeight: FontWeight.w700, color: textColor),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            if (result.snippet.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                result.snippet,
                style: GoogleFonts.inter(
                    fontSize: 13, color: mutedColor, height: 1.5),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
            const SizedBox(height: 6),
            Text(
              DateFormat('MMM d, yyyy').format(result.entry.createdAt),
              style: GoogleFonts.inter(
                  fontSize: 11, color: mutedColor.withValues(alpha: 0.6)),
            ),
          ],
        ),
      ),
    );
  }
}

class _SearchHint extends StatelessWidget {
  final Color mutedColor;
  const _SearchHint({required this.mutedColor});

  @override
  Widget build(BuildContext context) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.search_rounded,
                size: 52, color: mutedColor.withValues(alpha: 0.25)),
            const SizedBox(height: 14),
            Text('Search your writing.',
                style: GoogleFonts.crimsonPro(
                  fontSize: 18,
                  fontStyle: FontStyle.italic,
                  color: mutedColor.withValues(alpha: 0.55),
                )),
          ],
        ),
      );
}

class _NoResults extends StatelessWidget {
  final String query;
  final Color mutedColor;
  const _NoResults({required this.query, required this.mutedColor});

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
            'Nothing found for\n"$query"',
            textAlign: TextAlign.center,
            style: GoogleFonts.crimsonPro(
                fontSize: 18,
                fontStyle: FontStyle.italic,
                color: mutedColor.withValues(alpha: 0.55),
                height: 1.6),
          ),
        ),
      );
}
