import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../config/labels.dart';
import '../../models/entry.dart';
import '../../providers/app_state.dart';
import '../../providers/community_state.dart';
import '../../providers/palette_state.dart';
import '../../services/cloudflare_service.dart';
import '../../theme/app_colors.dart';
import '../../theme/motion.dart';

// ─────────────────────────────────────────────────────────────────────────────
// COMMUNITY SHEETS
// The Read panel itself lives in read_panel.dart. What remains here are the
// two modal sheets it (and the menu) open: publishing one of your pieces,
// and signing in / signing up. Bicolor only.
// ─────────────────────────────────────────────────────────────────────────────

// ─────────────────────────────────────────────────────────────────────────────
// PUBLISH SHEET
// ─────────────────────────────────────────────────────────────────────────────

class PublishSheet extends StatefulWidget {
  final List<Entry> entries;
  final void Function(
          Entry entry, bool isAnon, String? displayName, String? category)
      onPublish;

  const PublishSheet({required this.entries, required this.onPublish});

  @override
  State<PublishSheet> createState() => PublishSheetState();
}

class PublishSheetState extends State<PublishSheet> {
  Entry? _selected;
  bool _isAnon = false;
  String? _selectedCategory;
  String? _suggestedCategory;

  /// A gentle first guess at the category, from the piece's own words and
  /// shape. Never required: picking any chip (or none) overrides it.
  static String? _suggestCategory(Entry e) {
    final text = '${e.title}\n${e.content}'.toLowerCase();
    final lines =
        e.content.split('\n').where((l) => l.trim().isNotEmpty).toList();
    if (lines.length >= 6) {
      final avg =
          lines.fold<int>(0, (s, l) => s + l.trim().length) / lines.length;
      if (avg < 55) return 'Poetry';
    }
    const hints = <String, List<String>>{
      'Gratitude': ['thank', 'grateful', 'blessing'],
      'Grief & Loss': ['grief', 'passed away', 'miss you', 'i lost'],
      'Love': ['i love', 'my love', 'darling'],
      'Dreams': ['i dreamed', 'dreamt', 'nightmare', 'in my dream'],
      'Nature': ['forest', 'ocean', 'mountain', 'the rain', 'sunrise'],
      'Faith': ['god', 'pray', 'prayer', 'church', 'scripture'],
      'Mental Health': ['anxiety', 'anxious', 'panic', 'depress'],
      'Travel': ['journey', 'airport', 'flight', 'i travelled', 'i traveled'],
      'Nostalgia': ['remember when', 'used to', 'those days', 'childhood'],
    };
    String? best;
    var bestHits = 0;
    hints.forEach((category, words) {
      final hits = words.where((w) => text.contains(w)).length;
      if (hits > bestHits) {
        bestHits = hits;
        best = category;
      }
    });
    return best;
  }

  void _selectEntry(Entry e) {
    setState(() {
      _selected = e;
      _suggestedCategory = _suggestCategory(e);
      _selectedCategory ??= _suggestedCategory;
    });
  }
  late TextEditingController _nameCtrl;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController();
    _loadDisplayName();
  }

  Future<void> _loadDisplayName() async {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString('communityDisplayName');
    if (stored != null && mounted) {
      _nameCtrl.text = stored;
    } else {
      final email = CloudflareService.instance.userEmail;
      if (email != null && mounted) _nameCtrl.text = email.split('@').first;
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = context.watch<AppState>().isDarkMode;
    final bg = dark ? AppColors.black : AppColors.white;
    final textColor = dark ? AppColors.textDark : AppColors.textLight;
    final mutedColor = dark ? AppColors.mutedDark : AppColors.mutedLight;
    final divColor = dark ? AppColors.dividerDark : AppColors.dividerLight;
    final accentColor = context.watch<PaletteState>().accentColor;

    return DraggableScrollableSheet(
      initialChildSize: 0.85,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      expand: false,
      builder: (ctx, sc) => Container(
        decoration: BoxDecoration(
          color: bg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 12),
            Center(
                child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                        color: mutedColor.withValues(alpha: 0.3),
                        borderRadius: BorderRadius.circular(2)))),
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Text('Publish a piece',
                  style: GoogleFonts.crimsonPro(
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
                      color: textColor)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 4, 24, 14),
              child: Text(
                  'Choose a piece and a category to give readers context.',
                  style: GoogleFonts.inter(fontSize: 13, color: mutedColor)),
            ),
            Divider(color: divColor, thickness: 0.5, height: 0),
            Expanded(
              child: widget.entries.isEmpty
                  ? Center(
                      child: Text('You have no pieces yet.',
                          style: GoogleFonts.crimsonPro(
                              fontSize: 16,
                              fontStyle: FontStyle.italic,
                              color: mutedColor)))
                  : ListView.builder(
                      controller: sc,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 8),
                      itemCount: widget.entries.length,
                      itemBuilder: (_, i) {
                        final e = widget.entries[i];
                        final sel = _selected?.id == e.id;
                        return GestureDetector(
                          onTap: () => _selectEntry(e),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 150),
                            margin: const EdgeInsets.only(bottom: 6),
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: sel
                                  ? accentColor.withValues(alpha: 0.1)
                                  : (dark
                                      ? Colors.white.withValues(alpha: 0.04)
                                      : Colors.black.withValues(alpha: 0.03)),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                  color:
                                      sel ? accentColor : Colors.transparent),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                          e.title.isEmpty
                                              ? 'Untitled'
                                              : e.title,
                                          style: GoogleFonts.crimsonPro(
                                              fontSize: 16,
                                              fontWeight: FontWeight.w700,
                                              color: sel
                                                  ? accentColor
                                                  : textColor),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis),
                                      Text(e.preview(70),
                                          style: GoogleFonts.inter(
                                              fontSize: 12, color: mutedColor),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis),
                                    ],
                                  ),
                                ),
                                if (sel)
                                  Icon(Icons.check_circle_rounded,
                                      color: accentColor, size: 20),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                  24, 12, 24, 16 + MediaQuery.of(context).padding.bottom),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Divider(color: divColor, thickness: 0.5),
                  const SizedBox(height: 12),
                  Text('CATEGORY',
                      style: GoogleFonts.inter(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: mutedColor,
                          letterSpacing: 1.5)),
                  if (_suggestedCategory != null &&
                      _selectedCategory == _suggestedCategory) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Suggested from your writing — tap another to change it.',
                      style: GoogleFonts.inter(
                          fontSize: 11, color: mutedColor),
                    ),
                  ],
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 36,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: Labels.readCategories.length - 1,
                      separatorBuilder: (_, __) => const SizedBox(width: 6),
                      itemBuilder: (_, i) {
                        final cat = Labels.readCategories[i + 1];
                        final isSel = _selectedCategory == cat;
                        final chipInk = AppColors.ink;
                        final chipPaper = AppColors.paper;
                        return GestureDetector(
                          onTap: () => setState(
                              () => _selectedCategory = isSel ? null : cat),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 150),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 6),
                            decoration: BoxDecoration(
                              color: isSel
                                  ? chipInk
                                  : (dark
                                      ? Colors.white.withValues(alpha: 0.07)
                                      : Colors.black.withValues(alpha: 0.05)),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                  color: isSel
                                      ? chipInk
                                      : Colors.transparent,
                                  width: 1.5),
                            ),
                            child: Text(cat,
                                style: GoogleFonts.inter(
                                    fontSize: 12,
                                    fontWeight: isSel
                                        ? FontWeight.w600
                                        : FontWeight.w400,
                                    color: isSel ? chipPaper : mutedColor)),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (!_isAnon) ...[
                    Container(
                      decoration: BoxDecoration(
                        color: dark
                            ? Colors.white.withValues(alpha: 0.06)
                            : Colors.black.withValues(alpha: 0.04),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: TextField(
                        controller: _nameCtrl,
                        style:
                            GoogleFonts.inter(fontSize: 14, color: textColor),
                        decoration: InputDecoration(
                          border: InputBorder.none,
                          contentPadding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 10),
                          hintText: 'Your display name...',
                          hintStyle: GoogleFonts.inter(
                              fontSize: 14, color: mutedColor),
                          prefixIcon: Icon(Icons.person_outline_rounded,
                              size: 16, color: mutedColor),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  GestureDetector(
                    onTap: () => setState(() => _isAnon = !_isAnon),
                    child: Row(
                      children: [
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 150),
                          width: 20,
                          height: 20,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(5),
                            color:
                                _isAnon ? AppColors.accent : Colors.transparent,
                            border: Border.all(
                                color: _isAnon ? AppColors.accent : mutedColor,
                                width: 1.5),
                          ),
                          child: _isAnon
                              ? const Icon(Icons.check,
                                  size: 13, color: Colors.white)
                              : null,
                        ),
                        const SizedBox(width: 10),
                        Text('Publish anonymously',
                            style: GoogleFonts.inter(
                                fontSize: 14, color: textColor)),
                      ],
                    ),
                  ),
                  if (_isAnon) ...[
                    const SizedBox(height: 6),
                    Padding(
                      padding: const EdgeInsets.only(left: 30),
                      child: Text(
                        'Readers will see this as “Anonymous” — '
                        'no name from your profile, and it cannot be traced back to you in the app.',
                        style: GoogleFonts.inter(
                            fontSize: 12, color: mutedColor, height: 1.45),
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: Pressable(
                      onTap: (_selected == null || _loading)
                          ? null
                          : () async {
                              setState(() => _loading = true);
                              final name = _nameCtrl.text.trim();
                              if (!_isAnon && name.isNotEmpty) {
                                await context
                                    .read<CommunityState>()
                                    .saveProfile(name: name);
                              }
                              widget.onPublish(
                                _selected!,
                                _isAnon,
                                _isAnon ? null : (name.isEmpty ? null : name),
                                _selectedCategory,
                              );
                            },
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 150),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        decoration: BoxDecoration(
                          color: _selected != null
                              ? accentColor.withValues(alpha: 0.12)
                              : mutedColor.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: _selected != null
                                ? accentColor.withValues(alpha: 0.5)
                                : mutedColor.withValues(alpha: 0.2),
                          ),
                        ),
                        child: Center(
                          child: _loading
                              ? SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 1.5, color: accentColor))
                              : Text(
                                  _selected == null
                                      ? 'Select a piece first'
                                      : 'Publish',
                                  style: GoogleFonts.inter(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: _selected != null
                                        ? accentColor
                                        : mutedColor,
                                  ),
                                ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// AUTH SHEET
// ─────────────────────────────────────────────────────────────────────────────

class AuthSheet extends StatefulWidget {
  final VoidCallback onSuccess;
  const AuthSheet({super.key, required this.onSuccess});

  @override
  State<AuthSheet> createState() => AuthSheetState();
}

class AuthSheetState extends State<AuthSheet>
    with SingleTickerProviderStateMixin {
  late TabController _tab;
  final _emailCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _tab = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tab.dispose();
    _emailCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final email = _emailCtrl.text.trim();
    final pass = _passCtrl.text.trim();
    if (email.isEmpty || pass.isEmpty) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    String? err;
    if (_tab.index == 0) {
      err = await CloudflareService.instance.signInWithEmail(email, pass);
      if (!mounted) return;
      if (err != null) {
        setState(() {
          _error = err;
          _loading = false;
        });
      } else {
        setState(() => _loading = false);
        widget.onSuccess();
      }
    } else {
      err = await CloudflareService.instance.signUpWithEmail(email, pass);
      if (!mounted) return;
      if (err != null) {
        setState(() {
          _error = err;
          _loading = false;
        });
      } else if (CloudflareService.instance.isAuthenticated) {
        setState(() => _loading = false);
        widget.onSuccess();
      } else {
        setState(() {
          _error = 'Check your email ($email) to confirm your account.';
          _loading = false;
        });
      }
    }
  }

  Future<void> _signInWithGoogle() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final err = await CloudflareService.instance.signInWithGoogle();
    if (!mounted) return;
    if (err != null) {
      setState(() {
        _error = err;
        _loading = false;
      });
    } else {
      setState(() => _loading = false);
      widget.onSuccess();
    }
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final dark = appState.isDarkMode;
    final bg = dark ? AppColors.black : AppColors.white;
    final textColor = dark ? AppColors.textDark : AppColors.textLight;
    final mutedColor = dark ? AppColors.mutedDark : AppColors.mutedLight;

    return Padding(
      padding:
          EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        decoration: BoxDecoration(
          color: bg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        ),
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
                child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                        color: mutedColor.withValues(alpha: 0.3),
                        borderRadius: BorderRadius.circular(2)))),
            const SizedBox(height: 20),
            Text('Join in',
                style: GoogleFonts.crimsonPro(
                    fontSize: 26,
                    fontWeight: FontWeight.w700,
                    color: textColor)),
            Text('Sign in to publish, appreciate, and write back.',
                style: GoogleFonts.inter(fontSize: 13, color: mutedColor)),
            const SizedBox(height: 20),
            TabBar(
              controller: _tab,
              tabs: const [Tab(text: 'Sign In'), Tab(text: 'Sign Up')],
              labelColor: AppColors.accent,
              unselectedLabelColor: mutedColor,
              indicatorColor: AppColors.accent,
              dividerColor: Colors.transparent,
            ),
            const SizedBox(height: 16),
            _InputField(
                controller: _emailCtrl,
                hint: 'Email',
                isDark: dark,
                textColor: textColor,
                mutedColor: mutedColor),
            const SizedBox(height: 10),
            _InputField(
                controller: _passCtrl,
                hint: 'Password',
                isDark: dark,
                textColor: textColor,
                mutedColor: mutedColor,
                obscure: true),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!,
                  style:
                      GoogleFonts.inter(fontSize: 12, color: AppColors.danger)),
            ],
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: Pressable(
                onTap: _loading ? null : _submit,
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  decoration: BoxDecoration(
                    color: AppColors.accent.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.accent.withValues(alpha: 0.5)),
                  ),
                  child: Center(
                    child: _loading
                        ? SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                                strokeWidth: 1.5, color: AppColors.accent))
                        : Text('Continue',
                            style: GoogleFonts.inter(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: AppColors.accent)),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(child: Divider(color: mutedColor.withValues(alpha: 0.2))),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Text('or',
                      style:
                          GoogleFonts.inter(fontSize: 12, color: mutedColor)),
                ),
                Expanded(child: Divider(color: mutedColor.withValues(alpha: 0.2))),
              ],
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: Pressable(
                onTap: _loading ? null : _signInWithGoogle,
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  decoration: BoxDecoration(
                    color: dark
                        ? Colors.white.withValues(alpha: 0.05)
                        : Colors.black.withValues(alpha: 0.03),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: mutedColor.withValues(alpha: 0.2)),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.g_mobiledata,
                          size: 20, color: AppColors.accent),
                      const SizedBox(width: 10),
                      Text('Continue with Google',
                          style: GoogleFonts.inter(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: textColor)),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InputField extends StatelessWidget {
  final TextEditingController controller;
  final String hint;
  final bool isDark;
  final Color textColor;
  final Color mutedColor;
  final bool obscure;

  const _InputField({
    required this.controller,
    required this.hint,
    required this.isDark,
    required this.textColor,
    required this.mutedColor,
    this.obscure = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: isDark
            ? Colors.white.withValues(alpha: 0.06)
            : Colors.black.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(10),
      ),
      child: TextField(
        controller: controller,
        obscureText: obscure,
        style: GoogleFonts.inter(fontSize: 14, color: textColor),
        decoration: InputDecoration(
          border: InputBorder.none,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          hintText: hint,
          hintStyle: GoogleFonts.inter(fontSize: 14, color: mutedColor),
        ),
      ),
    );
  }
}
