import 'dart:convert';
import 'dart:io';

import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart' as p;

import 'document_migration.dart';

// ─────────────────────────────────────────────────────────────────────────────
// DATABASE HELPER
// Handles DB initialization, schema creation, and version migrations.
// All CRUD operations live in their respective DAO files, not here.
// ─────────────────────────────────────────────────────────────────────────────

class DatabaseHelper {
  DatabaseHelper._();
  static final DatabaseHelper instance = DatabaseHelper._();

  static Database? _db;
  static const int _version = 12;
  static const String _dbName = 'flow.db';

  Future<Database> get database async {
    _db ??= await _init();
    return _db!;
  }

  Future<Database> _init() async {
    final dbPath = await getDatabasesPath();
    final path = p.join(dbPath, _dbName);
    return openDatabase(
      path,
      version: _version,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
      onConfigure: _onConfigure,
    );
  }

  // Enable foreign key enforcement
  Future<void> _onConfigure(Database db) async {
    await db.execute('PRAGMA foreign_keys = ON');
  }

  Future<void> _onCreate(Database db, int version) async {
    await _createStories(db);
    await _createEntries(db);
    await _createAppLog(db);
    await _createEntryVersions(db);
  }

  // ── Table creation ────────────────────────────────────────────────────────

  Future<void> _createStories(Database db) async {
    await db.execute('''
      CREATE TABLE stories (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        description TEXT NOT NULL DEFAULT '',
        createdAt TEXT NOT NULL,
        updatedAt TEXT NOT NULL,
        isLocked INTEGER NOT NULL DEFAULT 0,
        isDeleted INTEGER NOT NULL DEFAULT 0,
        themeLock TEXT,
        coverImage TEXT,
        collectionType TEXT NOT NULL DEFAULT 'collection',
        manualOrder INTEGER NOT NULL DEFAULT 0
      )
    ''');
  }

  Future<void> _createEntries(Database db) async {
    await db.execute('''
      CREATE TABLE entries (
        id TEXT PRIMARY KEY,
        storyId TEXT,
        title TEXT NOT NULL,
        content TEXT NOT NULL,
        createdAt TEXT NOT NULL,
        updatedAt TEXT NOT NULL,
        timeSpentSeconds INTEGER NOT NULL DEFAULT 0,
        moodColor TEXT NOT NULL DEFAULT 'default',
        headerImage TEXT,
        headerImageRatio TEXT,
        images TEXT NOT NULL DEFAULT '[]',
        isDeleted INTEGER NOT NULL DEFAULT 0,
        blocks_json TEXT,
        textAlignment TEXT NOT NULL DEFAULT 'left',
        documentMetadata TEXT NOT NULL DEFAULT '{}',
        FOREIGN KEY (storyId) REFERENCES stories (id) ON DELETE SET NULL
      )
    ''');
    // Index for fast collection-filtered piece queries
    await db.execute(
      'CREATE INDEX idx_entries_storyId ON entries (storyId)',
    );
  }

  Future<void> _createAppLog(Database db) async {
    await db.execute('''
      CREATE TABLE app_log (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        timestamp TEXT NOT NULL,
        category TEXT NOT NULL,
        detail TEXT NOT NULL
      )
    ''');
  }

  // ── Migrations ────────────────────────────────────────────────────────────
  // Add ALTER TABLE statements here as version increments.

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      await db.execute('ALTER TABLE entries ADD COLUMN blocks_json TEXT');
      await _createEntryVersions(db);
    }
    if (oldVersion < 3) {
      // Add text alignment column — was missing from v2 schema
      await db.execute(
          "ALTER TABLE entries ADD COLUMN textAlignment TEXT NOT NULL DEFAULT 'justify'");
    }
    if (oldVersion < 4) {
      // Add header image ratio column for aspect ratio support
      await db.execute('ALTER TABLE entries ADD COLUMN headerImageRatio TEXT');
    }
    // Earlier releases created different story schemas depending on whether
    // the database was created fresh or upgraded. Inspect the actual columns.
    final storyColumns = await db.rawQuery('PRAGMA table_info(stories)');
    final storyColumnNames = storyColumns
        .map((column) => column['name'])
        .toSet();
    if (!storyColumnNames.contains('themeLock')) {
      await db.execute('ALTER TABLE stories ADD COLUMN themeLock TEXT');
    }
    if (!storyColumnNames.contains('coverImage')) {
      await db.execute('ALTER TABLE stories ADD COLUMN coverImage TEXT');
    }
    if (oldVersion < 8) {
      // Time Capsules were removed from the app - drop the orphaned table.
      await db.execute('DROP TABLE IF EXISTS time_capsules');
    }
    if (oldVersion < 9) {
      // Tasks were removed from the app - drop the unused table.
      await db.execute('DROP TABLE IF EXISTS todos');
    }
    if (oldVersion < 10) {
      await _makeStoryIdOptional(db);
    }
    if (oldVersion < 11) {
      // Leave original body, images, and revision snapshots byte-for-byte
      // intact. Rows created by earlier versions read as Freeform.
      await db.execute(
        "ALTER TABLE entries ADD COLUMN documentMetadata TEXT NOT NULL DEFAULT '{}'",
      );
      await db.execute(
        "ALTER TABLE stories ADD COLUMN collectionType TEXT NOT NULL DEFAULT 'collection'",
      );
      await db.execute(
        'ALTER TABLE stories ADD COLUMN manualOrder INTEGER NOT NULL DEFAULT 0',
      );
    }
    if (oldVersion < 12) {
      await _migrateDocumentsToV12(db, oldVersion);
    }
  }

  // ── v12 document migration ────────────────────────────────────────────────
  // Data-only migration: the physical columns stay identical to v11. A
  // verified JSON checkpoint of every table is written beside the database
  // before any row changes, then block payloads and document metadata are
  // normalised in place. Raw body text is never rewritten; corrupt payloads
  // are left untouched for recovery. Any failure aborts the upgrade.
  Future<void> _migrateDocumentsToV12(Database db, int oldVersion) async {
    await _checkIntegrity(db);

    final versionColumns = await db.rawQuery('PRAGMA table_info(entry_versions)');
    final hasMetadata = versionColumns
        .any((column) => column['name'] == 'metadataJson');
    if (!hasMetadata) {
      await db.execute('ALTER TABLE entry_versions ADD COLUMN metadataJson TEXT');
    }

    await _writeUpgradeCheckpoint(db, oldVersion);

    final entries = await db.query(
      'entries',
      columns: ['id', 'blocks_json', 'documentMetadata'],
    );
    for (final row in entries) {
      final migrated = migrateEntryDocument({
        'blocks_json': row['blocks_json'],
        'documentMetadata': row['documentMetadata'],
      });
      final updates = <String, Object?>{};
      if (!identical(migrated['blocks_json'], row['blocks_json']) &&
          migrated['blocks_json'] != row['blocks_json']) {
        updates['blocks_json'] = migrated['blocks_json'];
      }
      if (migrated['documentMetadata'] != row['documentMetadata']) {
        updates['documentMetadata'] = migrated['documentMetadata'];
      }
      if (updates.isEmpty) continue;
      await db.update(
        'entries',
        updates,
        where: 'id = ?',
        whereArgs: [row['id']],
      );
    }

    final versions = await db.query('entry_versions', columns: ['id', 'blocksJson']);
    for (final row in versions) {
      final migrated = migrateVersionDocument({'blocksJson': row['blocksJson']});
      final next = migrated['blocksJson'];
      if (next == row['blocksJson']) continue;
      await db.update(
        'entry_versions',
        {'blocksJson': next},
        where: 'id = ?',
        whereArgs: [row['id']],
      );
    }

    await _checkIntegrity(db);
  }

  Future<void> _writeUpgradeCheckpoint(Database db, int oldVersion) async {
    final tables = <String, List<Map<String, Object?>>>{};
    final names = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table' "
      "AND name NOT LIKE 'sqlite_%' ORDER BY name",
    );
    for (final row in names) {
      final name = row['name'] as String;
      tables[name] =
          await db.rawQuery('SELECT * FROM "${name.replaceAll('"', '""')}"');
    }
    final parent = Directory(p.dirname(db.path));
    final folder = await parent.createTemp('cadmus-before-v$oldVersion-');
    final pending = File(p.join(folder.path, 'checkpoint.pending'));
    final snapshot = jsonEncode({
      'version': 3,
      'databaseVersion': oldVersion,
      'exportedAt': DateTime.now().toIso8601String(),
      'tables': tables,
    });
    await pending.writeAsString(snapshot, flush: true);
    if (await pending.readAsString() != snapshot) {
      throw StateError('Could not verify the Cadmus upgrade checkpoint.');
    }
    await pending.rename(p.join(folder.path, 'checkpoint.json'));
  }

  Future<void> _checkIntegrity(Database db) async {
    final check = await db.rawQuery('PRAGMA quick_check');
    if (check.length != 1 || check.single.values.single != 'ok') {
      throw StateError('Cadmus database integrity check failed.');
    }
    if ((await db.rawQuery('PRAGMA foreign_key_check')).isNotEmpty) {
      throw StateError('Cadmus database contains missing references.');
    }
  }

  // ── Utility ───────────────────────────────────────────────────────────────

  /// Logs an internal app event (writing session, atmosphere change, etc.)
  Future<void> log(String category, String detail) async {
    final db = await database;
    await db.insert('app_log', {
      'timestamp': DateTime.now().toIso8601String(),
      'category': category,
      'detail': detail,
    });
  }

  /// Hard-deletes all data. Used in Settings → "Erase Everything".
  Future<void> nukeAll() async {
    final db = await database;
    await db.delete('entry_versions');
    await db.delete('entries');
    await db.delete('stories');
    await db.delete('app_log');
  }

  /// v10: a piece no longer needs a collection, so entries.storyId becomes
  /// nullable. SQLite can't change a column's constraints in place, so the
  /// table is rebuilt.
  ///
  /// Foreign keys are on, and entry_versions cascades from entries, so
  /// dropping entries would silently wipe version history. The versions are
  /// copied aside first and put back afterwards.
  Future<void> _makeStoryIdOptional(Database db) async {
    await db.execute('DROP TABLE IF EXISTS entry_versions_backup');
    await db.execute(
        'CREATE TABLE entry_versions_backup AS SELECT * FROM entry_versions');

    await db.execute('''
      CREATE TABLE entries_v10 (
        id TEXT PRIMARY KEY,
        storyId TEXT,
        title TEXT NOT NULL,
        content TEXT NOT NULL,
        createdAt TEXT NOT NULL,
        updatedAt TEXT NOT NULL,
        timeSpentSeconds INTEGER NOT NULL DEFAULT 0,
        moodColor TEXT NOT NULL DEFAULT 'default',
        headerImage TEXT,
        headerImageRatio TEXT,
        images TEXT NOT NULL DEFAULT '[]',
        isDeleted INTEGER NOT NULL DEFAULT 0,
        blocks_json TEXT,
        textAlignment TEXT NOT NULL DEFAULT 'left',
        FOREIGN KEY (storyId) REFERENCES stories (id) ON DELETE SET NULL
      )
    ''');
    await db.execute('''
      INSERT INTO entries_v10 (
        id, storyId, title, content, createdAt, updatedAt, timeSpentSeconds,
        moodColor, headerImage, headerImageRatio, images, isDeleted,
        blocks_json, textAlignment
      )
      SELECT
        id, storyId, title, content, createdAt, updatedAt, timeSpentSeconds,
        moodColor, headerImage, headerImageRatio, images, isDeleted,
        blocks_json, textAlignment
      FROM entries
    ''');

    await db.execute('DROP TABLE entries');
    await db.execute('ALTER TABLE entries_v10 RENAME TO entries');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_entries_storyId ON entries (storyId)');

    // Put the version history back (dropping entries emptied it).
    await db.execute(
        'INSERT OR IGNORE INTO entry_versions SELECT * FROM entry_versions_backup');
    await db.execute('DROP TABLE entry_versions_backup');
  }

  Future<void> _createEntryVersions(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS entry_versions (
        id TEXT PRIMARY KEY,
        entryId TEXT NOT NULL,
        title TEXT NOT NULL,
        blocksJson TEXT NOT NULL,
        timeSpentSeconds INTEGER NOT NULL DEFAULT 0,
        savedAt TEXT NOT NULL,
        label TEXT,
        metadataJson TEXT,
        FOREIGN KEY (entryId) REFERENCES entries (id) ON DELETE CASCADE
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_versions_entryId ON entry_versions (entryId)',
    );
  }

  /// Returns the total size of the DB file in bytes (for Settings info).
  Future<int> dbSizeBytes() async {
    final db = await database;
    final result = await db.rawQuery(
        "SELECT page_count * page_size as size FROM pragma_page_count(), pragma_page_size()");
    return (result.first['size'] as int?) ?? 0;
  }
}
