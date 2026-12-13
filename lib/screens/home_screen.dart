import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/entry.dart';
import '../providers/palette_state.dart';
import '../providers/app_state.dart';
import '../theme/app_colors.dart';
import 'community/community_search_screen.dart';
import 'community/profile_screen.dart';
import 'editor/editor_screen.dart';
import 'library/library_panel.dart';
import 'search/search_screen.dart';
import '../theme/motion.dart';
import 'home/write_panel.dart';
import 'community/read_panel.dart';
import 'menu/menu_panel.dart';
import 'home_persistent_ui.dart';
import 'lock_screen.dart';
import '../widgets/main_bottom_nav.dart';

// ─────────────────────────────────────────────────────────────────────────────
// HOME SCREEN
// Root of the app after splash. Panels (Write / Shelf / Read / You) are
// switched via the bottom navigation bar, with no swipe navigation. Read only
// appears once the community is switched on.
// The centre "+" starts a new piece and opens the editor straight away.
// ─────────────────────────────────────────────────────────────────────────────

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  Timer? _lockTimer;
  int _tabIndex = 0;
  bool _readInverted = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkPendingLock();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _lockTimer?.cancel();
    super.dispose();
  }

  Future<void> _checkPendingLock() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    final backgroundedAt = prefs.getInt('appBackgroundedAt');
    if (backgroundedAt != null) {
      final backgroundedTime =
          DateTime.fromMillisecondsSinceEpoch(backgroundedAt);
      final elapsed = DateTime.now().difference(backgroundedTime);
      if (elapsed.inMinutes >= 5) {
        final appState = context.read<AppState>();
        if (appState.isLockEnabled && !appState.isLocked) {
          appState.lockApp();
        }
      }
      await prefs.remove('appBackgroundedAt');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.paused) {
      _lockTimer?.cancel();
      _lockTimer = Timer(const Duration(minutes: 5), () async {
        final appState = context.read<AppState>();
        if (appState.isLockEnabled && !appState.isLocked) {
          appState.lockApp();
        }
      });
      SharedPreferences.getInstance().then((prefs) {
        prefs.setInt(
            'appBackgroundedAt', DateTime.now().millisecondsSinceEpoch);
      });
    } else if (state == AppLifecycleState.resumed) {
      _lockTimer?.cancel();
      _lockTimer = null;
      SharedPreferences.getInstance().then((prefs) {
        prefs.remove('appBackgroundedAt');
      });
    }
  }

  void _openMenu(Offset origin) async {
    await MenuPanel.show(context, origin: origin);
  }

  /// Tap + and you are writing: a new loose piece opens straight in the
  /// editor. No collection is needed, and an empty piece is discarded when
  /// the editor closes without any words.
  Future<void> _createNewEntry(Offset origin) async {
    final appState = context.read<AppState>();
    try {
      final entry = await appState.createEntry();
      if (!mounted) return;
      final result = await Navigator.of(context).push<Entry>(
        LiquidRoute<Entry>(
          origin: origin,
          rim: true,
          builder: (_) => EditorScreen(entry: entry),
        ),
      );
      if (result != null && mounted) appState.refreshEntries();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not start a new piece: $e')),
      );
    }
  }

  void _openSearch() {
    final dark = context.read<AppState>().isDarkMode;
    final bg = dark ? AppColors.black : AppColors.white;
    final textColor = dark ? AppColors.textDark : AppColors.textLight;
    final mutedColor = dark ? AppColors.mutedDark : AppColors.mutedLight;

    showModalBottomSheet(
      context: context,
      backgroundColor: bg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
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
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Text('Search',
                  style: GoogleFonts.crimsonPro(
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
                      color: textColor)),
              const SizedBox(height: 2),
              Text('Where would you like to search?',
                  style: GoogleFonts.inter(fontSize: 13, color: mutedColor)),
              const SizedBox(height: 18),
              GestureDetector(
                onTap: () {
                  Navigator.pop(context);
                  Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const SearchScreen()));
                },
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: dark
                        ? Colors.white.withValues(alpha: 0.05)
                        : Colors.black.withValues(alpha: 0.03),
                    borderRadius: BorderRadius.circular(12),
                    border:
                        Border.all(color: mutedColor.withValues(alpha: 0.12)),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: AppColors.accent.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(Icons.book_outlined,
                            color: AppColors.accent, size: 20),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('My writing',
                                style: GoogleFonts.inter(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                    color: textColor)),
                            Text('Search your writing',
                                style: GoogleFonts.inter(
                                    fontSize: 12, color: mutedColor)),
                          ],
                        ),
                      ),
                      Icon(Icons.chevron_right_rounded,
                          color: mutedColor.withValues(alpha: 0.5), size: 18),
                    ],
                  ),
                ),
              ),
              if (context.read<AppState>().isSanctuaryEnabled) ...[
                const SizedBox(height: 10),
                GestureDetector(
                  onTap: () {
                    Navigator.pop(context);
                    Navigator.of(context).push(MaterialPageRoute(
                        builder: (_) => const CommunitySearchScreen()));
                  },
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: dark
                          ? Colors.white.withValues(alpha: 0.05)
                          : Colors.black.withValues(alpha: 0.03),
                      borderRadius: BorderRadius.circular(12),
                      border:
                          Border.all(color: mutedColor.withValues(alpha: 0.12)),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            color: AppColors.accent.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(Icons.people_outline_rounded,
                              color: AppColors.accent, size: 20),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Community',
                                  style: GoogleFonts.inter(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                      color: textColor)),
                              Text('Search pieces published by others',
                                  style: GoogleFonts.inter(
                                      fontSize: 12, color: mutedColor)),
                            ],
                          ),
                        ),
                        Icon(Icons.chevron_right_rounded,
                            color: mutedColor.withValues(alpha: 0.5), size: 18),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final dark = appState.isDarkMode;
    final atmo = context.watch<PaletteState>();
    final sanctuaryOn = appState.isSanctuaryEnabled;

    if (appState.isLocked) {
      return const LockScreen();
    }

    final maxIndex = sanctuaryOn ? 3 : 2;
    final safeIndex = _tabIndex.clamp(0, maxIndex);

    final panels = <Widget>[
      const WritePanel(),
      const LibraryPanel(),
      if (sanctuaryOn)
        ReadPanel(
          onInvertedChanged: (v) {
            if (v != _readInverted && mounted) {
              setState(() => _readInverted = v);
            }
          },
        ),
      const ProfileScreen(),
    ];

    return Scaffold(
      backgroundColor: atmo.backgroundFor(dark),
      body: Stack(
        children: [
          IndexedStack(index: safeIndex, children: [
            for (var i = 0; i < panels.length; i++)
              AnimatedSlide(
                key: ValueKey(panels[i].runtimeType),
                offset: i == safeIndex ? Offset.zero : const Offset(0, .045),
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 460),
                curve: const SpringCurve(stiffness: 152, seconds: .52),
                child: panels[i],
              ),
          ]),
          HomePersistentUI(
            onMenuTap: _openMenu,
            onSearchTap: _openSearch,
            // The Read panel's ink hero sits under the top bar until it
            // scrolls away; the glyph flips to paper while it does.
            inverted: sanctuaryOn && safeIndex == 2 && _readInverted,
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: MainBottomNav(
              currentIndex: safeIndex,
              showSanctuary: sanctuaryOn,
              onTabSelected: (i) => setState(() => _tabIndex = i),
              onAddPressed: _createNewEntry,
            ),
          ),
        ],
      ),
    );
  }
}
