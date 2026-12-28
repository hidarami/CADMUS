import 'dart:collection';

import 'entry.dart';

/// One snapshot of the live pieces shared by Home, Shelf and Search.
/// Collections group references to those same entries, only when requested.
class PieceLibrary {
  PieceLibrary(Iterable<Entry> entries)
      : recent = UnmodifiableListView(
            entries.where((e) => !e.isDeleted).toList()
              ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt)));

  PieceLibrary._(this.recent);

  final List<Entry> recent;
  late final Map<String, List<Entry>> _collections = _groupByStory();

  Map<String, List<Entry>> _groupByStory() {
    final groups = <String, List<Entry>>{};
    for (final entry in recent) {
      final id = entry.storyId;
      if (id != null) (groups[id] ??= []).add(entry);
    }
    return groups;
  }

  int count(String id) => _collections[id]?.length ?? 0;

  /// Preserve the creation order of the publication picker. Collection
  /// screens can sort the returned copy according to the collection type.
  List<Entry> inStory(String id) => <Entry>[...?_collections[id]]
    ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  PieceLibrary withEntry(Entry entry) {
    final next = recent.where((e) => e.id != entry.id).toList();
    if (!entry.isDeleted) {
      final index =
          next.indexWhere((e) => !e.updatedAt.isAfter(entry.updatedAt));
      next.insert(index < 0 ? next.length : index, entry);
    }
    return PieceLibrary._(UnmodifiableListView(next));
  }

  PieceLibrary without(String id) =>
      PieceLibrary._(List.unmodifiable(recent.where((e) => e.id != id)));

  Iterable<Entry> matching(String query) {
    final term = query.trim().toLowerCase();
    if (term.isEmpty) return const [];
    return recent.where((e) =>
        e.title.toLowerCase().contains(term) ||
        e.content.toLowerCase().contains(term) ||
        (e.blocksJson?.toLowerCase().contains(term) ?? false));
  }
}
