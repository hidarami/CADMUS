import 'package:sqflite/sqflite.dart';
import '../models/story.dart';
import 'database_helper.dart';

// ─────────────────────────────────────────────────────────────────────────────
// STORY DAO
// All database operations for the stories table.
// Soft-delete pattern: isDeleted = 1, never hard-remove by default.
// ─────────────────────────────────────────────────────────────────────────────

class StoryDao {
  StoryDao._();
  static final StoryDao instance = StoryDao._();

  Future<void> insert(Story story) async {
    final db = await DatabaseHelper.instance.database;
    await db.insert(
      'stories',
      story.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Returns all non-deleted stories, newest first.
  Future<List<Story>> getAll() async {
    final db = await DatabaseHelper.instance.database;
    final maps = await db.query(
      'stories',
      where: 'isDeleted = ?',
      whereArgs: [0],
      orderBy: 'updatedAt DESC',
    );
    return maps.map(Story.fromMap).toList();
  }

  Future<void> update(Story story) async {
    final db = await DatabaseHelper.instance.database;
    await db.update(
      'stories',
      story.toMap(),
      where: 'id = ?',
      whereArgs: [story.id],
    );
  }

  /// Pieces are detached before the collection is marked deleted.
  Future<void> softDelete(String id) async {
    final db = await DatabaseHelper.instance.database;
    await db.update(
      'stories',
      {
        'isDeleted': 1,
        'updatedAt': DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }
}
