import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'backup_store.dart';
import 'database_helper.dart';

// ─────────────────────────────────────────────────────────────────────────────
// BACKUP SERVICE
// Full JSON export and restore of the entire Cadmus database.
// Export: reads all tables → serialises to JSON → shares as file.
// Import: parses JSON → clears DB → writes all tables.
// Images are NOT included in the backup (too large); paths are preserved.
// ─────────────────────────────────────────────────────────────────────────────

class BackupService {
  BackupService._();
  static final BackupService instance = BackupService._();

  // ─────────────────────────────────────────────────────────────────────────
  // EXPORT
  // ─────────────────────────────────────────────────────────────────────────

  Future<void> exportBackup(BuildContext context) async {
    try {
      final db = await DatabaseHelper.instance.database;
      final backup = <String, dynamic>{
        'version': 2,
        'exportedAt': DateTime.now().toIso8601String(),
        'tables': await readWritingBackup(db),
      };

      final json = const JsonEncoder.withIndent('  ').convert(backup);
      final dir = await getTemporaryDirectory();
      final dateStr = DateFormat('yyyy-MM-dd_HH-mm').format(DateTime.now());
      final file = File(p.join(dir.path, 'cadmus_backup_$dateStr.json'));
      await file.writeAsString(json, encoding: utf8);

      await Share.shareXFiles(
        [XFile(file.path, mimeType: 'application/json')],
        subject: 'Cadmus Backup — $dateStr',
      );
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Export failed: $e')),
        );
      }
    }
  }

  // ─────────────────────────────────────────────────────────────────────────
  // IMPORT
  // ─────────────────────────────────────────────────────────────────────────

  Future<RestoreResult> importBackup(String jsonPath) async {
    try {
      final file = File(jsonPath);
      if (!await file.exists()) {
        return RestoreResult.error('Backup file not found.');
      }

      final backup = jsonDecode(await file.readAsString(encoding: utf8));
      final db = await DatabaseHelper.instance.database;
      final count = await restoreWritingBackup(db, backup);
      return RestoreResult.success(count);
    } catch (e) {
      return RestoreResult.error('Restore failed: $e');
    }
  }

  // ─────────────────────────────────────────────────────────────────────────
  // PARTIAL EXPORT — Entries only as readable JSON
  // ─────────────────────────────────────────────────────────────────────────

  Future<void> exportEntriesAsJson(BuildContext context) async {
    try {
      final db = await DatabaseHelper.instance.database;
      final stories = await db.query('stories', where: 'isDeleted = 0');
      final entries = await db.query('entries', where: 'isDeleted = 0');

      final export = {
        'exportedAt': DateTime.now().toIso8601String(),
        'stories': stories,
        'entries': entries,
      };

      final json = const JsonEncoder.withIndent('  ').convert(export);
      final dir = await getTemporaryDirectory();
      final dateStr = DateFormat('yyyy-MM-dd').format(DateTime.now());
      final file = File(p.join(dir.path, 'cadmus_entries_$dateStr.json'));
      await file.writeAsString(json, encoding: utf8);

      await Share.shareXFiles(
        [XFile(file.path, mimeType: 'application/json')],
        subject: 'Cadmus Entries Export — $dateStr',
      );
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Export failed: $e')),
        );
      }
    }
  }
}

class RestoreResult {
  final bool success;
  final String? error;
  final int rowsRestored;

  const RestoreResult._({
    required this.success,
    this.error,
    this.rowsRestored = 0,
  });

  factory RestoreResult.success(int rows) =>
      RestoreResult._(success: true, rowsRestored: rows);

  factory RestoreResult.error(String msg) =>
      RestoreResult._(success: false, error: msg);
}
