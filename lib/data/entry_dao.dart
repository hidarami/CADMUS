import 'package:sqflite/sqflite.dart';
import '../models/entry.dart';
import '../models/document_metadata.dart';
import 'database_helper.dart';

// ─────────────────────────────────────────────────────────────────────────────
// ENTRY DAO
// All database operations for the entries table.
// Soft-delete pattern consistent with StoryDao.
// ─────────────────────────────────────────────────────────────────────────────

class EntryDao {
  EntryDao._();
  static final EntryDao instance = EntryDao._();

  Future<Entry> insert(Entry entry) async {
    final db = await DatabaseHelper.instance.database;
    return db.transaction((txn) async {
      final stored = await _appendToCollection(txn, entry);
      await txn.insert('entries', _databaseRow(stored));
      return stored;
    });
  }

  /// All non-deleted entries for a given story, newest first.
  Future<List<Entry>> getByStory(String storyId) async {
    final db = await DatabaseHelper.instance.database;
    final maps = await db.query(
      'entries',
      where: 'storyId = ? AND isDeleted = ?',
      whereArgs: [storyId, 0],
      orderBy: 'createdAt DESC',
    );
    return maps.map(_rowToEntry).toList();
  }

  Future<Entry?> getById(String id) async {
    final db = await DatabaseHelper.instance.database;
    final maps = await db.query(
      'entries',
      where: 'id = ? AND isDeleted = ?',
      whereArgs: [id, 0],
      limit: 1,
    );
    if (maps.isEmpty) return null;
    return _rowToEntry(maps.first);
  }

  Future<Entry> update(Entry entry) async {
    final db = await DatabaseHelper.instance.database;
    return db.transaction((txn) async {
      final rows = await txn.query(
        'entries',
        columns: ['storyId', 'documentMetadata'],
        where: 'id = ? AND isDeleted = 0',
        whereArgs: [entry.id],
      );
      if (rows.isEmpty) throw StateError('The piece is no longer available.');
      final current = DocumentMetadata.decode(rows.single['documentMetadata']);
      final revisionAware = entry.copyWith(
        updatedAt: entry.updatedAt,
        document: entry.document.withPublishedRevision(
          current.publishedRevision,
        ),
      );
      final stored = rows.single['storyId'] != entry.storyId
          ? await _appendToCollection(txn, revisionAware)
          : revisionAware.copyWith(
              updatedAt: entry.updatedAt,
              document: revisionAware.document.withPosition(current.position),
            );
      await txn.update(
        'entries',
        _databaseRow(stored)..remove('isDeleted'),
        where: 'id = ?',
        whereArgs: [entry.id],
      );
      return stored;
    });
  }

  Future<void> setPublishedRevision(String id, int? revision) async {
    final db = await DatabaseHelper.instance.database;
    await db.transaction((txn) async {
      final rows = await txn.query(
        'entries',
        columns: ['documentMetadata'],
        where: 'id = ?',
        whereArgs: [id],
      );
      if (rows.isEmpty) return;
      final document = DocumentMetadata.decode(rows.single['documentMetadata']);
      await txn.update(
        'entries',
        {'documentMetadata': document.withPublishedRevision(revision).encode()},
        where: 'id = ?',
        whereArgs: [id],
      );
    });
  }

  Map<String, dynamic> _databaseRow(Entry entry) => entry.toMap()
    ..remove('blocksJson')
    ..['blocks_json'] = entry.blocksJson;

  Future<Entry> _appendToCollection(Transaction txn, Entry entry) async {
    final storyId = entry.storyId;
    if (storyId == null) {
      return entry.copyWith(
        updatedAt: entry.updatedAt,
        document: entry.document.withPosition(null),
      );
    }
    final rows = await txn.query(
      'entries',
      columns: ['documentMetadata'],
      where: 'storyId = ?',
      whereArgs: [storyId],
    );
    final next = rows.fold(0, (next, row) {
      final existing = DocumentMetadata.decode(row['documentMetadata'])
          .position;
      return existing != null && existing >= next ? existing + 1 : next;
    });
    return entry.copyWith(
      updatedAt: entry.updatedAt,
      document: entry.document.withPosition(next),
    );
  }

  Future<void> reorder(String storyId, List<String> ids) async {
    final db = await DatabaseHelper.instance.database;
    await db.transaction((txn) async {
      final rows = await txn.query(
        'entries',
        columns: ['id', 'documentMetadata'],
        where: 'storyId = ? AND isDeleted = 0',
        whereArgs: [storyId],
      );
      final metadata = {
        for (final row in rows) row['id']: row['documentMetadata'],
      };
      if (metadata.length != ids.length ||
          ids.toSet().length != ids.length ||
          !ids.every(metadata.containsKey)) {
        throw StateError('The contents of this collection changed.');
      }
      for (final (position, id) in ids.indexed) {
        final document = DocumentMetadata.decode(metadata[id])
            .withPosition(position);
        await txn.update(
          'entries',
          {'documentMetadata': document.encode()},
          where: 'id = ?',
          whereArgs: [id],
        );
      }
    });
  }

// Map DB row to Entry — handles blocks_json column name
  static Entry _rowToEntry(Map<String, dynamic> row) {
    final map = Map<String, dynamic>.from(row);
    // Rename DB column to model field
    if (map.containsKey('blocks_json')) {
      map['blocksJson'] = map['blocks_json'];
      map.remove('blocks_json');
    }
    return Entry.fromMap(map);
  }

  /// Updates only the time spent — called on editor close.
  Future<void> addTimeSpent(String id, int additionalSeconds) async {
    final db = await DatabaseHelper.instance.database;
    await db.rawUpdate(
      '''UPDATE entries
         SET timeSpentSeconds = timeSpentSeconds + ?,
             updatedAt = ?
         WHERE id = ?''',
      [additionalSeconds, DateTime.now().toIso8601String(), id],
    );
  }

  Future<void> softDelete(String id) async {
    final db = await DatabaseHelper.instance.database;
    await db.update(
      'entries',
      {
        'isDeleted': 1,
        'updatedAt': DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> restore(String id) async {
    final db = await DatabaseHelper.instance.database;
    await db.update(
      'entries',
      {
        'isDeleted': 0,
        'updatedAt': DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<List<Entry>> getDeleted() async {
    final db = await DatabaseHelper.instance.database;
    final maps = await db.query(
      'entries',
      where: 'isDeleted = ?',
      whereArgs: [1],
      orderBy: 'updatedAt DESC',
    );
    return maps.map(_rowToEntry).toList();
  }

  Future<void> hardDelete(String id) async {
    final db = await DatabaseHelper.instance.database;
    await db.delete('entries', where: 'id = ?', whereArgs: [id]);
  }

  /// Takes every piece out of a collection (they become loose pieces).
  Future<void> detachFromStory(String storyId) async {
    final db = await DatabaseHelper.instance.database;
    await db.update(
      'entries',
      {'storyId': null},
      where: 'storyId = ?',
      whereArgs: [storyId],
    );
  }

  /// Count of non-deleted entries in a story.
  Future<int> countByStory(String storyId) async {
    final db = await DatabaseHelper.instance.database;
    final result = await db.rawQuery(
      'SELECT COUNT(*) as c FROM entries WHERE storyId = ? AND isDeleted = 0',
      [storyId],
    );
    return (result.first['c'] as int?) ?? 0;
  }

  /// All non-deleted entries across all stories (for global search).
  Future<List<Entry>> getAll() async {
    final db = await DatabaseHelper.instance.database;
    final maps = await db.query(
      'entries',
      where: 'isDeleted = ?',
      whereArgs: [0],
      orderBy: 'updatedAt DESC',
    );
    return maps.map(_rowToEntry).toList();
  }
}
