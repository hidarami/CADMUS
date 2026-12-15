import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../config/labels.dart';
import '../../models/entry.dart';
import '../../models/document_metadata.dart';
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
  final Entry? initialEntry;
  final void Function(
          Entry entry, bool isAnon, String? displayName, String? category)
      onPublish;

  const PublishSheet(
      {super.key,
      required this.entries,
      required this.onPublish,
      this.initialEntry});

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
      _selectedCategory = _suggestedCategory;
    });
  }

  late TextEditingController _nameCtrl;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _selected = widget.initialEntry;
    if (_selected != null) {
      _suggestedCategory = _suggestCategory(_selected!);
      _selectedCategory = _suggestedCategory;
    }
    _nameCtrl = TextEditingController();
    _loadDisplayName();
  }

  @override
  void didUpdateWidget(covariant PublishSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialEntry != widget.initialEntry) {
      _selected = widget.initialEntry;
      _suggestedCategory =
          _selected == null ? null : _suggestCategory(_selected!);
      _selectedCategory = _suggestedCategory;
      _isAnon = false;
    }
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

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ConstrainedBox(
          constraints:
              BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .9),
          child: Container(
            decoration: BoxDecoration(
              color: bg,
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(28)),
            ),
            child: SingleChildScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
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
                          _selected == null
                              ? 'Choose a piece to share with readers.'
                              : 'Check the details before publishing.',
                          style: GoogleFonts.inter(
                              fontSize: 13, color: mutedColor)),
                    ),
                    Divider(color: divColor, thickness: 0.5, height: 0),
                    if (_selected == null)
                      SizedBox(
                        height: widget.entries.isEmpty
                            ? 140
                            : (widget.entries.length * 84.0 + 16).clamp(
                                100.0, MediaQuery.sizeOf(context).height * .56),
                        child: widget.entries.isEmpty
                            ? Center(
                                child: Text('You have no pieces yet.',
                                    style: GoogleFonts.crimsonPro(
                                        fontSize: 16,
                                        fontStyle: FontStyle.italic,
                                        color: mutedColor)))
                            : ListView.builder(
                                primary: false,
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 16, vertical: 8),
                                itemCount: widget.entries.length,
                                itemBuilder: (_, i) {
                                  final e = widget.entries[i];
                                  return Pressable(
                                    onTap: () => _selectEntry(e),
                                    child: ListTile(
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                              horizontal: 8, vertical: 4),
                                      title: Text(e.displayTitle,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: GoogleFonts.crimsonPro(
                                              fontSize: 18,
                                              fontWeight: FontWeight.w700,
                                              color: textColor)),
                                      subtitle: Text(e.displayPreview(70),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: GoogleFonts.inter(
                                              fontSize: 12, color: mutedColor)),
                                      trailing: Icon(
                                          Icons.chevron_right_rounded,
                                          color: mutedColor),
                                    ),
                                  );
                                },
                              ),
                      ),
                    if (_selected != null)
                      Padding(
                        padding: EdgeInsets.fromLTRB(24, 12, 24,
                            16 + MediaQuery.of(context).padding.bottom),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (widget.initialEntry == null)
                              TextButton.icon(
                                onPressed: _loading
                                    ? null
                                    : () {
                                        FocusScope.of(context).unfocus();
                                        setState(() => _selected = null);
                                      },
                                icon: const Icon(Icons.arrow_back_rounded,
                                    size: 18),
                                label: const Text('Choose another piece'),
                              ),
                            Text(_selected!.displayTitle,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.crimsonPro(
                                    fontSize: 23,
                                    fontWeight: FontWeight.w700,
                                    color: textColor)),
                            const SizedBox(height: 16),
                            Divider(color: divColor, thickness: 0.5),
                            const SizedBox(height: 12),
                            PopupMenuButton<String>(
                              tooltip: 'Choose a topic',
                              initialValue: _selectedCategory ?? '',
                              onSelected: (value) => setState(() =>
                                  _selectedCategory =
                                      value.isEmpty ? null : value),
                              itemBuilder: (_) => [
                                const PopupMenuItem(
                                    value: '', child: Text('No topic')),
                                for (final topic
                                    in Labels.readCategories.skip(1))
                                  CheckedPopupMenuItem(
                                      value: topic,
                                      checked: _selectedCategory == topic,
                                      child: Text(topic)),
                              ],
                              child: SizedBox(
                                  height: 48,
                                  child: Row(children: [
                                    Text('Topic',
                                        style: GoogleFonts.inter(
                                            fontSize: 14, color: textColor)),
                                    const SizedBox(width: 16),
                                    Expanded(
                                        child: Text(
                                            _selectedCategory ?? 'Optional',
                                            textAlign: TextAlign.end,
                                            overflow: TextOverflow.ellipsis,
                                            style: GoogleFonts.inter(
                                                fontSize: 14,
                                                color: mutedColor))),
                                    Icon(Icons.expand_more, color: mutedColor),
                                  ])),
                            ),
                            if (_suggestedCategory != null &&
                                _selectedCategory == _suggestedCategory)
                              Text('Suggested from your writing.',
                                  style: GoogleFonts.inter(
                                      fontSize: 12, color: mutedColor)),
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
                                  style: GoogleFonts.inter(
                                      fontSize: 14, color: textColor),
                                  decoration: InputDecoration(
                                    border: InputBorder.none,
                                    contentPadding: const EdgeInsets.symmetric(
                                        horizontal: 14, vertical: 10),
                                    hintText: 'Your display name...',
                                    hintStyle: GoogleFonts.inter(
                                        fontSize: 14, color: mutedColor),
                                    prefixIcon: Icon(
                                        Icons.person_outline_rounded,
                                        size: 16,
                                        color: mutedColor),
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
                                      color: _isAnon
                                          ? AppColors.accent
                                          : Colors.transparent,
                                      border: Border.all(
                                          color: _isAnon
                                              ? AppColors.accent
                                              : mutedColor,
                                          width: 1.5),
                                    ),
                                    child: _isAnon
                                        ? Icon(Icons.check,
                                            size: 13, color: AppColors.paper)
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
                                  'your profile name will be hidden.',
                                  style: GoogleFonts.inter(
                                      fontSize: 12,
                                      color: mutedColor,
                                      height: 1.45),
                                ),
                              ),
                            ],
                            const SizedBox(height: 14),
                            SizedBox(
                              width: double.infinity,
                              child: Pressable(
                                onTap: _loading
                                    ? null
                                    : () async {
                                        if (_selected!.document.form == LiteraryForm.diary) {
                                        final confirmed = await showDialog<bool>(
                                          context: context,
                                          builder: (ctx) => AlertDialog(
                                            title: const Text('Publish this diary entry?'),
                                            content: const Text('A public copy will appear in Read.'),
                                            actions: [
                                              TextButton(
                                                onPressed: () => Navigator.pop(ctx, false),
                                                child: const Text('Keep private'),
                                              ),
                                              TextButton(
                                                onPressed: () => Navigator.pop(ctx, true),
                                                child: const Text('Publish diary entry'),
                                              ),
                                            ],
                                          ),
                                        );
                                        if (!context.mounted || confirmed != true) return;
                                      }
                                      setState(() => _loading = true);
                                        final name = _nameCtrl.text.trim();
                                        if (!_isAnon && name.isNotEmpty) {
                                          await context
                                              .read<CommunityState>()
                                              .saveProfile(name: name);
                                        }
                                        if (!mounted) return;
                                        widget.onPublish(
                                          _selected!,
                                          _isAnon,
                                          _isAnon
                                              ? null
                                              : (name.isEmpty ? null : name),
                                          _selectedCategory,
                                        );
                                      },
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 150),
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 14),
                                  decoration: BoxDecoration(
                                    color: accentColor,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Center(
                                    child: _loading
                                        ? SizedBox(
                                            width: 18,
                                            height: 18,
                                            child: CircularProgressIndicator(
                                                strokeWidth: 1.5,
                                                color: AppColors.paper))
                                        : Text(
                                            Labels.actionPublish,
                                            style: GoogleFonts.inter(
                                              fontSize: 14,
                                              fontWeight: FontWeight.w600,
                                              color: AppColors.paper,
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
                )),
          )),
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
  bool _showPassword = false;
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
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        ),
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
        child: SingleChildScrollView(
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
                textColor: textColor,
                mutedColor: mutedColor),
            const SizedBox(height: 10),
            _InputField(
                controller: _passCtrl,
                hint: 'Password',
                textColor: textColor,
                mutedColor: mutedColor,
                obscure: !_showPassword,
                onToggleVisibility: () => setState(() => _showPassword = !_showPassword)),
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
                    color: AppColors.ink,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                        color: AppColors.accent.withValues(alpha: 0.5)),
                  ),
                  child: Center(
                    child: _loading
                        ? SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                                strokeWidth: 1.5, color: AppColors.paper))
                        : Text('Continue',
                            style: GoogleFonts.inter(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: AppColors.paper)),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                    child: Divider(color: mutedColor.withValues(alpha: 0.2))),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Text('or',
                      style:
                          GoogleFonts.inter(fontSize: 12, color: mutedColor)),
                ),
                Expanded(
                    child: Divider(color: mutedColor.withValues(alpha: 0.2))),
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
                    border:
                        Border.all(color: mutedColor.withValues(alpha: 0.2)),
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
        )),
      ),
    );
  }
}

class _InputField extends StatelessWidget {
  const _InputField({
    required this.controller,
    required this.hint,
    required this.textColor,
    required this.mutedColor,
    this.obscure = false,
    this.onToggleVisibility,
  });

  final TextEditingController controller;
  final String hint;
  final Color textColor;
  final Color mutedColor;
  final bool obscure;
  final VoidCallback? onToggleVisibility;

  @override
  Widget build(BuildContext context) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: BorderSide(color: textColor.withValues(alpha: 0.12)),
    );
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 52),
      child: TextField(
        controller: controller,
        obscureText: obscure,
        keyboardType: onToggleVisibility == null
            ? TextInputType.emailAddress
            : TextInputType.visiblePassword,
        style: GoogleFonts.inter(fontSize: 14, color: textColor),
        decoration: InputDecoration(
          border: border,
          enabledBorder: border,
          focusedBorder: border.copyWith(
            borderSide: BorderSide(color: textColor.withValues(alpha: 0.7)),
          ),
          filled: true,
          fillColor: textColor.withValues(alpha: 0.05),
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          labelText: hint,
          labelStyle: GoogleFonts.inter(fontSize: 14, color: mutedColor),
          suffixIcon: onToggleVisibility == null
              ? null
              : IconButton(
                  tooltip: obscure ? 'Show password' : 'Hide password',
                  onPressed: onToggleVisibility,
                  icon: Icon(obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                ),
        ),
      ),
    );
  }
}
