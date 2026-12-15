import 'package:sqflite/sqflite.dart';

const _tables = ['stories', 'entries', 'app_log', 'entry_versions'];

Future<Map<String, List<Map<String, Object?>>>> readWritingBackup(
  Database database,
) {
  return database.transaction(
    (txn) async => {for (final table in _tables) table: await txn.query(table)},
  );
}

Future<int> restoreWritingBackup(Database database, Object? value) async {
  final tables = value is Map<String, dynamic> ? value['tables'] : null;
  if (tables is! Map<String, dynamic> ||
      tables['stories'] is! List ||
      tables['entries'] is! List) {
    throw const FormatException('Invalid backup format.');
  }
  final rows = {
    for (final table in _tables)
      table: (tables[table] as List<dynamic>? ?? const [])
          .map((row) => Map<String, dynamic>.from(row as Map))
          .toList(),
  };
  await database.transaction((txn) async {
    for (final table in _tables.reversed) {
      await txn.delete(table);
    }
    for (final table in _tables) {
      for (final row in rows[table]!) {
        await txn.insert(table, row);
      }
    }
  });
  return rows.values.fold<int>(0, (sum, rows) => sum + rows.length);
}
