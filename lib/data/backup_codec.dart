import 'dart:convert';

// ─────────────────────────────────────────────────────────────────────────────
// BACKUP CODEC
// Pure validation and encoding helpers shared by BackupService and tests.
// Keeps backup/restore integrity logic independent of Flutter plugins.
// ─────────────────────────────────────────────────────────────────────────────

const List<String> backupTables = [
  'stories',
  'entries',
  'app_log',
  'entry_versions',
];

/// Tables that must exist for a backup to be considered complete.
const List<String> requiredBackupTables = ['stories', 'entries'];

/// Highest backup format version understood by this build.
const int currentBackupVersion = 3;

/// Result of decoding and validating a backup payload.
class BackupValidation {
  final bool valid;
  final String? error;
  final Map<String, dynamic>? payload;
  final int rows;

  const BackupValidation._({
    required this.valid,
    this.error,
    this.payload,
    this.rows = 0,
  });

  factory BackupValidation.ok(Map<String, dynamic> payload, int rows) =>
      BackupValidation._(valid: true, payload: payload, rows: rows);

  factory BackupValidation.invalid(String error) =>
      BackupValidation._(valid: false, error: error);
}

/// Parses and strictly validates backup JSON text.
BackupValidation decodeBackupJson(String jsonText) {
  final Object? raw;
  try {
    raw = jsonDecode(jsonText);
  } catch (_) {
    return BackupValidation.invalid('Backup file is not valid JSON.');
  }
  return decodeBackupValue(raw);
}

/// Validates an already-decoded backup payload (Map from file or memory).
BackupValidation decodeBackupValue(Object? value) {
  if (value is! Map) {
    return BackupValidation.invalid('Invalid backup format.');
  }
  final decoded = Map<String, dynamic>.from(value);

  final version = decoded['version'];
  if (version is! num ||
      version < 1 ||
      version > currentBackupVersion ||
      version != version.toInt()) {
    return BackupValidation.invalid('Unsupported backup version.');
  }

  final tables = decoded['tables'];
  if (tables is! Map) {
    return BackupValidation.invalid('Invalid backup format.');
  }
  final tableMap = Map<String, dynamic>.from(tables);
  for (final table in requiredBackupTables) {
    if (tableMap[table] is! List) {
      return BackupValidation.invalid('Backup is missing $table data.');
    }
  }
  for (final table in backupTables) {
    final rows = tableMap[table];
    if (rows != null && rows is! List) {
      return BackupValidation.invalid('Backup table $table is invalid.');
    }
  }

  final rows = <String, dynamic>{};
  var count = 0;
  for (final table in backupTables) {
    final rawRows = tableMap[table];
    final list = rawRows is List ? rawRows : const <dynamic>[];
    final out = <Map<String, dynamic>>[];
    for (final row in list) {
      if (row is! Map) {
        return BackupValidation.invalid('Backup table $table has a bad row.');
      }
      final map = Map<String, dynamic>.from(row);
      final id = map['id'];
      if (id is String && id.isEmpty) {
        return BackupValidation.invalid(
            'Backup table $table has a row without an ID.');
      }
      // Preserve legacy/forward-compatible values untouched.
      out.add(map);
      count++;
    }
    rows[table] = out;
  }

  final normalized = Map<String, dynamic>.from(decoded);
  normalized['version'] = currentBackupVersion;
  normalized['tables'] = rows;
  return BackupValidation.ok(normalized, count);
}

/// Encodes a backup payload. The caller supplies already-read table rows.
String encodeBackup({
  required Map<String, List<Map<String, dynamic>>> tables,
  DateTime? exportedAt,
}) {
  final payload = <String, dynamic>{
    'version': currentBackupVersion,
    'exportedAt': (exportedAt ?? DateTime.now()).toIso8601String(),
    'tables': tables,
  };
  return const JsonEncoder.withIndent('  ').convert(payload);
}
