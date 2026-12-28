import 'dart:async';
import 'package:flutter/foundation.dart';

// ─────────────────────────────────────────────────────────────────────────────
// EDITOR STATE
// Tracks what happens while a piece is open in the editor:
//   - Live word count
//   - Auto-save debouncing
//   - Whether the latest text has been saved (for the quiet "Saved" label)
//
// Nothing here measures the writer, reads their words for sentiment or
// sets goals. It only keeps the page safe.
//
// This provider is scoped to the editor's lifetime and is reset when the
// editor closes.
// ─────────────────────────────────────────────────────────────────────────────

class EditorState extends ChangeNotifier {
  // ── Word count ────────────────────────────────────────────────────────────
  int _wordCount = 0;
  int get wordCount => _wordCount;

  // ── Auto-save ─────────────────────────────────────────────────────────────
  Timer? _autoSaveTimer;
  static const Duration _autoSaveDelay = Duration(milliseconds: 500);

  /// Set by the editor screen. Called after the writer stops typing.
  Future<void> Function()? onAutoSave;

  // ── Saved indicator ───────────────────────────────────────────────────────
  bool _hasUnsavedChanges = false;
  bool get hasUnsavedChanges => _hasUnsavedChanges;
  int _change = 0;
  int get change => _change;

  /// Call from the editor after a save finishes.
  void markSaved(int savedChange) {
    if (!_hasUnsavedChanges || savedChange != _change) return;
    _hasUnsavedChanges = false;
    notifyListeners();
  }

  /// Call when a piece is opened so the word count starts right, without
  /// marking anything as changed.
  void startWith(String content) {
    _updateWordCount(content);
    _hasUnsavedChanges = false;
  }

  /// Metadata changes still need a save but don't affect the word count.
  void onContentChanged([String? content]) {
    final previous = _wordCount;
    if (content != null) _updateWordCount(content);
    final updateStatus = !_hasUnsavedChanges || previous != _wordCount;
    _change++;
    _hasUnsavedChanges = true;
    _scheduleAutoSave();
    if (updateStatus) notifyListeners();
  }

  void _updateWordCount(String content) {
    if (content.isEmpty) {
      _wordCount = 0;
      return;
    }
    // Single-pass scan instead of trim + split + filter: avoids allocating
    // a trimmed copy and an intermediate list on every keystroke, which
    // matters once pieces get long (5,000+ words).
    int count = 0;
    bool inWord = false;
    for (int i = 0; i < content.length; i++) {
      final isSpace = content.codeUnitAt(i) <= 32;
      if (isSpace) {
        inWord = false;
      } else if (!inWord) {
        inWord = true;
        count++;
      }
    }
    _wordCount = count;
  }

  void _scheduleAutoSave() {
    _autoSaveTimer?.cancel();
    _autoSaveTimer = Timer(_autoSaveDelay, () => unawaited(flushSave()));
  }

  /// Saves right away if a save is pending (used when leaving the editor).
  Future<void> flushSave() async {
    _autoSaveTimer?.cancel();
    if (_hasUnsavedChanges) {
      await onAutoSave?.call();
    }
  }

  /// Clears everything when the editor closes.
  void reset() {
    _autoSaveTimer?.cancel();
    _wordCount = 0;
    _hasUnsavedChanges = false;
    onAutoSave = null;
  }

  @override
  void dispose() {
    _autoSaveTimer?.cancel();
    super.dispose();
  }
}
