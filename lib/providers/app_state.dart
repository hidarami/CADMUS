import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/lock_service.dart';
import '../theme/app_colors.dart';
import '../services/cloudflare_service.dart';
import '../models/story.dart';
import '../models/entry.dart';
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
  bool _isBiometricEnabled = false;
  // Community (the Read tab and publishing) is off until the writer first
  // publishes or chooses to read others. Cadmus is private by default.
  bool _isSanctuaryEnabled = false;
  String _preferredFont = 'crimsonPro';
  double _readingSize = 19;
  double _readingLineHeight = 1.65;
  double _readingMargin = 24;

  bool get isDarkMode => _isDarkMode;
  bool get isBiometricEnabled => _isBiometricEnabled;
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
  bool get hasStories => _stories.isNotEmpty;

  // ── Entries ───────────────────────────────────────────────────────────────
  List<Entry> _currentEntries = [];
  List<Entry> _deletedEntries = []; // Soft-deleted entries for the bin

  /// Pieces in the collection that is currently open.
  List<Entry> get currentEntries => _currentEntries;
  int get entryCount => _currentEntries.length;

  /// Every piece that isn't in the bin, most recently edited first. This is
  /// what Home shows: a piece doesn't need to belong to a collection.
  List<Entry> _pieces = [];
  List<Entry> get pieces => _pieces;
  List<Entry> get deletedEntries => _deletedEntries;

  // ── Story theme override ──────────────────────────────────────────────────

  // ── Loading state ─────────────────────────────────────────────────────────
  bool _isLoading = false;
  bool get isLoading => _isLoading;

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
    _isLoading = true;
    notifyListeners();

    await _loadSettings();

    // Check PIN lock — must happen before navigating to HomeScreen
    _isLockEnabled = await LockService.instance.hasPin();
    if (_isLockEnabled) _isLocked = true;
    await _loadStories();
    await _loadPieces();
    await _loadDeletedEntries();
    _isLoading = false;
    notifyListeners();
  }

  // ─────────────────────────────────────────────────────────────────────────
  // SETTINGS
  // ─────────────────────────────────────────────────────────────────────────

  Future<void> _loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    _isDarkMode = prefs.getBool('isDarkMode') ?? false;
    AppColors.dark = _isDarkMode;
    _isBiometricEnabled = prefs.getBool('isBiometricEnabled') ?? false;
    _isSanctuaryEnabled = prefs.getBool('isSanctuaryEnabled') ?? false;
    _isLocked = prefs.getBool('isLocked') ?? false;
    _preferredFont = prefs.getString('preferredFont') ?? 'crimsonPro';
    _readingSize = (prefs.getDouble('readingSize') ?? 19)
        .clamp(14, 28)
        .toDouble();
    final lineHeight = prefs.getDouble('readingLineHeight');
    _readingLineHeight = [1.4, 1.65, 1.9].contains(lineHeight)
        ? lineHeight!
        : 1.65;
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

  Future<void> setBiometric(bool value) async {
    _isBiometricEnabled = value;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('isBiometricEnabled', value);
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
    _stories = await StoryDao.instance.getAll();
    // Apply saved custom drag order
    final orderPrefs = await SharedPreferences.getInstance();
    final savedOrder = orderPrefs.getStringList('storyOrder') ?? [];
    if (savedOrder.isNotEmpty) {
      _stories.sort((a, b) {
        final ai = savedOrder.indexOf(a.id);
        final bi = savedOrder.indexOf(b.id);
        if (ai == -1) return 1;
        if (bi == -1) return -1;
        return ai.compareTo(bi);
      });
    }
    // Auto-select first story if none active
    if (_activeStory == null && _stories.isNotEmpty) {
      await selectStory(_stories.first);
    } else if (_activeStory != null) {
      // Refresh active story from DB in case it changed
      final refreshed = await StoryDao.instance.getById(_activeStory!.id);
      if (refreshed != null) {
        _activeStory = refreshed;
        await _loadEntriesForActiveStory();
      }
    }
  }

  Future<Story> createStory({
    required String title,
    String description = '',
    String? coverImage,
  }) async {
    final story = Story(title: title, description: description, coverImage: coverImage);
    await StoryDao.instance.insert(story);
    _stories.insert(0, story);
    await selectStory(story);
    notifyListeners();
    return story;
  }

  Future<void> selectStory(Story story) async {
    _activeStory = story;
    await _loadEntriesForActiveStory();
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
      _currentEntries = [];
      if (_activeStory != null) await _loadEntriesForActiveStory();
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

  Future<void> _loadEntriesForActiveStory() async {
    if (_activeStory == null) {
      _currentEntries = [];
      return;
    }
    _currentEntries = await EntryDao.instance.getByStory(_activeStory!.id);
  }

  Future<void> _loadPieces() async {
    _pieces = await EntryDao.instance.getAll();
  }

  Future<void> _loadDeletedEntries() async {
    // Load all soft-deleted entries for the bin screen
    _deletedEntries = await EntryDao.instance.getDeleted();
  }

  /// Creates a new, empty piece. With no [storyId] it is a loose piece that
  /// belongs to no collection; a collection can be chosen later.
  Future<Entry> createEntry({String? storyId}) async {
    final entry = await EntryDao.instance.insert(Entry(storyId: storyId));
    _pieces.insert(0, entry);
    if (storyId != null && _activeStory?.id == storyId) {
      _currentEntries.insert(0, entry);
    }
    notifyListeners();
    return entry;
  }

  Future<void> saveEntry(Entry entry) async {
    entry = await EntryDao.instance.update(entry);

    // Home list: an edited piece moves to the top.
    _pieces.removeWhere((e) => e.id == entry.id);
    _pieces.insert(0, entry);

    // Open collection: keep it in step, including when a piece is moved in
    // or out of the collection.
    final idx = _currentEntries.indexWhere((e) => e.id == entry.id);
    final belongsHere =
        _activeStory != null && entry.storyId == _activeStory!.id;
    if (belongsHere) {
      if (idx != -1) {
        _currentEntries[idx] = entry;
      } else {
        _currentEntries.insert(0, entry);
      }
    } else if (idx != -1) {
      _currentEntries.removeAt(idx);
    }
    notifyListeners();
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
    _pieces.insert(0, copy);
    if (_activeStory != null && _activeStory!.id == copy.storyId) {
      _currentEntries.insert(0, copy);
    }
    notifyListeners();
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
    _pieces.removeWhere((e) => e.id == id);
    _currentEntries.removeWhere((e) => e.id == id);
    notifyListeners();
  }

  Future<void> deleteEntry(String id) async {
    await EntryDao.instance.softDelete(id);
    // Move entry to deleted list in memory — avoids a DB round-trip
    final pieceIdx = _pieces.indexWhere((e) => e.id == id);
    if (pieceIdx != -1) {
      final deleted = _pieces[pieceIdx].copyWith(isDeleted: true);
      _pieces.removeAt(pieceIdx);
      _deletedEntries.insert(0, deleted);
    }
    _currentEntries.removeWhere((e) => e.id == id);
    notifyListeners();
  }

  Future<void> refreshEntries() async {
    await _loadEntriesForActiveStory();
    await _loadPieces();
    notifyListeners();
  }

  /// Gets all entries including deleted ones for the bin/restore functionality.
  /// Returns all entries including soft-deleted ones (for the bin screen).
  List<Entry> get allEntries => [..._pieces, ..._deletedEntries];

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

  /// Restores a soft-deleted entry.
  Future<void> restoreEntry(String id) async {
    await EntryDao.instance.restore(id);
    // Move from deleted list back to current list (if it belongs to active story)
    final idx = _deletedEntries.indexWhere((e) => e.id == id);
    if (idx != -1) {
      final restored = _deletedEntries[idx].copyWith(isDeleted: false);
      _deletedEntries.removeAt(idx);
      _pieces.insert(0, restored);
      if (_activeStory != null && _activeStory!.id == restored.storyId) {
        _currentEntries.insert(0, restored);
      }
    }
    notifyListeners();
  }

  /// Permanently deletes a soft-deleted entry.
  Future<void> permanentlyDeleteEntry(String id) async {
    await EntryDao.instance.hardDelete(id);
    _deletedEntries.removeWhere((e) => e.id == id);
    notifyListeners();
  }

  /// Exports all entries as a ZIP file for download.
  Future<void> exportAllEntries() async {
    // Implementation would depend on file export functionality
    // For now, this is a placeholder
    notifyListeners();
  }

  /// Clears all soft-deleted entries from the database.
  Future<void> clearDeletedEntries() async {
    // Hard-delete every soft-deleted entry from the database
    for (final entry in _deletedEntries) {
      await EntryDao.instance.hardDelete(entry.id);
    }
    _deletedEntries.clear();
    notifyListeners();
  }
}
