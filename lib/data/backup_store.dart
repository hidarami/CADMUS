import 'package:sqflite/sqflite.dart';

import 'backup_codec.dart';
import 'document_migration.dart';

const _tables = backupTables;

Future<Map<String, List<Map<String, Object?>>>> readWritingBackup(
  Database database,
) {
  return database.transaction(
    (txn) async => {for (final table in _tables) table: await txn.query(table)},
  );
}

/// Validates, migrates and restores a backup payload atomically.
///
/// Restore is all-or-nothing: any bad row or integrity failure rolls the
/// transaction back so the existing library stays untouched.
Future<int> restoreWritingBackup(Database database, Object? value) async {
  final validation = decodeBackupValue(value);
  if (!validation.valid) {
    throw FormatException(validation.error ?? 'Invalid backup format.');
  }
  final rawTables =
      Map<String, dynamic>.from(validation.payload!['tables'] as Map);
  final rows = <String, List<Map<String, dynamic>>>{
    for (final table in _tables)
      table: (rawTables[table] as List<dynamic>? ?? const [])
          .map((row) => Map<String, dynamic>.from(row as Map))
          .toList(),
  };

  // Lossless document migration before rows touch the database.
  rows['entries'] =
      rows['entries']!.map(migrateEntryDocument).toList(growable: false);
  rows['entry_versions'] =
      rows['entry_versions']!.map(migrateVersionDocument).toList(growable: false);

  for (final entry in rows['entries']!) {
    if (entry['id'] is! String ||
        (entry['id'] as String).isEmpty ||
        entry['content'] is! String ||
        entry['title'] is! String) {
      throw const FormatException('Backup contains an invalid piece.');
    }
  }
  for (final story in rows['stories']!) {
    if (story['id'] is! String ||
        (story['id'] as String).isEmpty ||
        story['title'] is! String) {
      throw const FormatException('Backup contains an invalid collection.');
    }
  }

  await database.transaction((txn) async {
    final columns = <String, Set<String>>{};
    for (final table in _tables) {
      final info = await txn.rawQuery('PRAGMA table_info("$table")');
      columns[table] = info
          .map((column) => column['name'])
          .whereType<String>()
          .toSet();
    }
    for (final table in _tables.reversed) {
      await txn.delete(table);
    }
    for (final table in _tables) {
      for (final row in rows[table]!) {
        final filtered = <String, Object?>{
          for (final entry in row.entries)
            if (columns[table]!.contains(entry.key)) entry.key: entry.value,
        };
        await txn.insert(table, filtered);
      }
    }
  });
  return rows.values.fold<int>(0, (sum, rows) => sum + rows.length);
}
