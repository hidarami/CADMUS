import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/lock_service.dart';
import '../theme/app_colors.dart';
import '../services/cloudflare_service.dart';
import '../models/story.dart';
import '../models/entry.dart';
import '../models/piece_library.dart';
import '../models/document_metadata.dart';
import '../data/story_dao.dart';
import '../data/entry_dao.dart';

// ─────────────────────────────────────────────────────────────────────────────
// APP STATE
// Central provider for all persistent app data and user settings.
// Light/dark palette and the time-of-day glyph live in PaletteState.
// Editor session logic lives in EditorState.
// ─────────────────────────────────────────────────────────────────────────────

class AppState extends ChangeNotifier {
  // ── Settings ──────────────────────────────────────────────────────────────
  bool _isDarkMode = false;
  // Community (the Read tab and publishing) is off until the writer first
  // publishes or chooses to read others. Cadmus is private by default.
  bool _isSanctuaryEnabled = false;
  String _preferredFont = 'crimsonPro';
  double _readingSize = 19;
  double _readingLineHeight = 1.65;
  double _readingMargin = 24;

  bool get isDarkMode => _isDarkMode;
  bool get isSanctuaryEnabled => _isSanctuaryEnabled;
  String get preferredFont => _preferredFont;
  double get readingSize => _readingSize;
  double get readingLineHeight => _readingLineHeight;
  double get readingMargin => _readingMargin;

  // ── Stories ───────────────────────────────────────────────────────────────
  List<Story> _stories = [];
  Story? _activeStory;

  List<Story> get stories => _stories;
  Story? get activeStory => _activeStory;

  PieceLibrary _library = PieceLibrary(const []);
  PieceLibrary get library => _library;
  List<Entry> get pieces => _library.recent;
  List<Entry> get currentEntries {
    final story = _activeStory;
    return story == null ? const [] : _library.inStory(story.id);
  }

  // ── Lock state ────────────────────────────────────────────────────────────
  bool _isLocked = false;
  bool get isLocked => _isLocked;

  bool _isLockEnabled = false;
  bool get isLockEnabled => _isLockEnabled;

  void setLockEnabled(bool v) {
    _isLockEnabled = v;
    if (!v) _isLocked = false;
    notifyListeners();
  }

  // ─────────────────────────────────────────────────────────────────────────
  // INITIALIZATION
  // ─────────────────────────────────────────────────────────────────────────

  Future<void> init() async {
    await _loadSettings();

    // Check PIN lock — must happen before navigating to HomeScreen
    _isLockEnabled = await LockService.instance.hasPin();
    if (_isLockEnabled) _isLocked = true;
    await _loadStories();
    await _loadPieces();
    notifyListeners();
  }

  // ─────────────────────────────────────────────────────────────────────────
  // SETTINGS
  // ─────────────────────────────────────────────────────────────────────────

  Future<void> _loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    _isDarkMode = prefs.getBool('isDarkMode') ?? false;
    AppColors.dark = _isDarkMode;
    _isSanctuaryEnabled = prefs.getBool('isSanctuaryEnabled') ?? false;
    _isLocked = prefs.getBool('isLocked') ?? false;
    _preferredFont = prefs.getString('preferredFont') ?? 'crimsonPro';
    _readingSize =
        (prefs.getDouble('readingSize') ?? 19).clamp(14, 28).toDouble();
    final lineHeight = prefs.getDouble('readingLineHeight');
    _readingLineHeight =
        [1.4, 1.65, 1.9].contains(lineHeight) ? lineHeight! : 1.65;
    final margin = prefs.getDouble('readingMargin');
    _readingMargin = [16.0, 24.0, 32.0].contains(margin) ? margin! : 24;
  }

  Future<void> setDarkMode(bool value) async {
    _isDarkMode = value;
    AppColors.dark = value;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('isDarkMode', value);
  }

  /// Toggling this off "freezes" the user's community presence: their
  /// published entries and reflections are hidden (not deleted) from the
  /// Sanctuary feed. Toggling back on restores everything automatically.
  Future<void> setSanctuaryEnabled(bool value) async {
    _isSanctuaryEnabled = value;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('isSanctuaryEnabled', value);
    await CloudflareService.instance.setSanctuaryVisibility(value);
  }

  Future<void> setPreferredFont(String font) async {
    _preferredFont = font;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('preferredFont', font);
  }

  Future<void> setReadingLayout({
    double? size,
    double? lineHeight,
    double? margin,
  }) async {
    if (size != null) _readingSize = size;
    if (lineHeight != null) _readingLineHeight = lineHeight;
    if (margin != null) _readingMargin = margin;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    if (size != null) await prefs.setDouble('readingSize', _readingSize);
    if (lineHeight != null) {
      await prefs.setDouble('readingLineHeight', _readingLineHeight);
    }
    if (margin != null) await prefs.setDouble('readingMargin', _readingMargin);
  }

  // ─────────────────────────────────────────────────────────────────────────
  // STORIES
  // ─────────────────────────────────────────────────────────────────────────

  Future<void> _loadStories() async {
    final loaded = await StoryDao.instance.getAll();
    final prefs = await SharedPreferences.getInstance();
    final order = prefs.getStringList('storyOrder') ?? const <String>[];
    final byId = {for (final story in loaded) story.id: story};
    // Keep unlisted stories in the database's newest-first order.
    _stories = [
      for (final id in order)
        if (byId.remove(id) case final story?) story,
      ...byId.values,
    ];
    final activeId = _activeStory?.id;
    _activeStory = _stories.where((s) => s.id == activeId).firstOrNull ??
        _stories.firstOrNull;
  }

  Future<Story> createStory({
    required String title,
    String description = '',
    String? coverImage,
  }) async {
    final story =
        Story(title: title, description: description, coverImage: coverImage);
    await StoryDao.instance.insert(story);
    _stories.insert(0, story);
    selectStory(story);
    return story;
  }

  void selectStory(Story story) {
    _activeStory = story;
    notifyListeners();
  }

  Future<void> updateStory(Story story) async {
    await StoryDao.instance.update(story);
    final idx = _stories.indexWhere((s) => s.id == story.id);
    if (idx != -1) _stories[idx] = story;
    if (_activeStory?.id == story.id) _activeStory = story;
    notifyListeners();
  }

  /// Removes a collection. Its pieces are kept: they become loose pieces.
  Future<void> deleteStory(String id) async {
    await EntryDao.instance.detachFromStory(id);
    await StoryDao.instance.softDelete(id);
    await _loadPieces();
    _stories.removeWhere((s) => s.id == id);
    if (_activeStory?.id == id) {
      _activeStory = _stories.isNotEmpty ? _stories.first : null;
    }
    notifyListeners();
  }

  Future<void> reorderStories(int oldIndex, int newIndex) async {
    if (newIndex > oldIndex) newIndex--;
    final story = _stories.removeAt(oldIndex);
    _stories.insert(newIndex, story);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('storyOrder', _stories.map((s) => s.id).toList());
    notifyListeners();
  }

  // ─────────────────────────────────────────────────────────────────────────
  // ENTRIES
  // ─────────────────────────────────────────────────────────────────────────

  Future<void> _loadPieces() async {
    _library = PieceLibrary(await EntryDao.instance.getAll());
  }

  void _store(Entry entry) {
    _library = _library.withEntry(entry);
    notifyListeners();
  }

  /// Creates a new, empty piece. With no [storyId] it is a loose piece that
  /// belongs to no collection; a collection can be chosen later.
  Future<Entry> createEntry({String? storyId}) async {
    final entry = await EntryDao.instance.insert(Entry(storyId: storyId));
    _store(entry);
    return entry;
  }

  Future<void> saveEntry(Entry entry) async {
    _store(await EntryDao.instance.update(entry));
  }

  Future<void> duplicateEntry(Entry original) async {
    final copy = await EntryDao.instance.insert(
      Entry(
        storyId: original.storyId,
        title: original.title,
        content: original.content,
        headerImage: original.headerImage,
        headerImageRatio: original.headerImageRatio,
        images: List.of(original.images),
        blocksJson: original.blocksJson,
        textAlignment: original.textAlignment,
        document: DocumentMetadata(
          form: original.document.form,
          entryDate: original.document.entryDate,
        ),
      ),
    );
    _store(copy);
  }

  Future<void> reorderCollection(
    Story story,
    List<Entry> orderedEntries,
  ) async {
    await EntryDao.instance.reorder(
      story.id,
      orderedEntries.map((entry) => entry.id).toList(),
    );
    await refreshEntries();
  }

  /// Removes a piece that never got any words, so abandoned "+" taps don't
  /// pile up in the bin. Not for pieces the writer wrote and deleted.
  Future<void> discardEmptyEntry(String id) async {
    await EntryDao.instance.hardDelete(id);
    _library = _library.without(id);
    notifyListeners();
  }

  Future<void> deleteEntry(String id) async {
    await EntryDao.instance.softDelete(id);
    _library = _library.without(id);
    notifyListeners();
  }

  Future<void> refreshEntries() async {
    await _loadPieces();
    notifyListeners();
  }

  /// Locks the app — shows lock screen overlay requiring biometric to re-enter.
  Future<void> lockApp() async {
    _isLocked = true;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('isLocked', true);
  }

  /// Called by LockScreen after successful biometric auth.
  void unlockApp() {
    _isLocked = false;
    notifyListeners();
    // Fire-and-forget — no need to await prefs clear
    SharedPreferences.getInstance().then((prefs) => prefs.remove('isLocked'));
  }
}
