import 'dart:convert';

import '../models/document_metadata.dart';
import '../models/editor_block.dart';

export '../models/document_metadata.dart' show currentDocumentVersion;

/// Migrates one entry row (DB map or backup row) to the current document
/// schema without losing data.
///
/// Rules:
/// - Unknown fields are preserved.
/// - Existing `content` and `title` are never trimmed or rewritten.
/// - A valid block list is normalised block by block (IDs, legacy type
///   synonyms, structured mark formats).
/// - Missing/unparseable block JSON is left untouched; the entry stays
///   readable through the legacy content fallback rather than being damaged.
/// - `documentMetadata` is normalised when it is a JSON object; unknown keys
///   inside it are kept and invalid metadata is left untouched.
/// - Documents without blocks keep their raw content verbatim.
Map<String, dynamic> migrateEntryDocument(Map<String, dynamic> row) {
  final out = Map<String, dynamic>.from(row);
  final hasSnake = out.containsKey('blocks_json');
  final blocksKey = hasSnake ? 'blocks_json' : 'blocksJson';
  final rawBlocks = out[blocksKey];

  if (rawBlocks is String && rawBlocks.trim().isNotEmpty) {
    final migrated = _migrateBlocksJson(rawBlocks);
    if (migrated != null) out[blocksKey] = migrated;
  }

  final metaKey = out.containsKey('documentMetadata')
      ? 'documentMetadata'
      : (out.containsKey('document_metadata') ? 'document_metadata' : null);
  if (metaKey != null) {
    final rawMeta = out[metaKey];
    if (rawMeta is String && rawMeta.trim().isNotEmpty) {
      final normalized = _migrateDocumentMetadata(rawMeta);
      if (normalized != null) out[metaKey] = normalized;
    } else if (rawMeta is Map) {
      final normalized = _migrateMetadataMap(Map<String, dynamic>.from(rawMeta));
      out[metaKey] = normalized;
    }
  }
  return out;
}

/// Migrates one saved version row (`entry_versions` table or backup row).
Map<String, dynamic> migrateVersionDocument(Map<String, dynamic> row) {
  final out = Map<String, dynamic>.from(row);
  final blocksKey = out.containsKey('blocksJson')
      ? 'blocksJson'
      : (out.containsKey('blocks_json') ? 'blocks_json' : null);
  if (blocksKey == null) return out;
  final raw = out[blocksKey];
  if (raw is String && raw.trim().isNotEmpty) {
    final migrated = _migrateBlocksJson(raw);
    if (migrated != null) out[blocksKey] = migrated;
  }
  return out;
}

String? _migrateBlocksJson(String raw) {
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! List) return null;
    final normalized = <Map<String, dynamic>>[];
    for (var i = 0; i < decoded.length; i++) {
      final item = decoded[i];
      if (item is! Map) return null;
      normalized.add(_normalizeBlockMap(
        Map<String, dynamic>.from(item),
        index: i,
      ));
    }
    return jsonEncode(normalized);
  } catch (_) {
    return null;
  }
}

Map<String, dynamic> _normalizeBlockMap(
  Map<String, dynamic> block, {
  required int index,
}) {
  final out = Map<String, dynamic>.from(block);
  final typeName = out['type'] as String?;

  final id = out['id'];
  if (id is! String || id.isEmpty) {
    out['id'] = 'migrated-$index-${typeName ?? 'text'}';
  }

  // Validate through the model so legacy synonyms resolve to a supported
  // semantic type. Unknown future types are preserved verbatim.
  final normalizedType = tryNormalizeBlockType(typeName);
  if (normalizedType != null) {
    final parsed = EditorBlock.fromMap({...out, 'type': normalizedType.name});
    out['type'] = parsed.type.name;
  }

  // Normalise formatting marks without touching the text or ranges.
  final formats = out['formats'];
  if (formats is List) {
    final normalizedFormats = <Map<String, dynamic>>[];
    for (final entry in formats) {
      if (entry is! Map) continue;
      final m = Map<String, dynamic>.from(entry);
      final attrs = m['attrs'];
      if (attrs is Map) {
        final a = Map<String, dynamic>.from(attrs);
        a['bold'] = a['bold'] == true;
        a['italic'] = a['italic'] == true;
        a['underline'] = a['underline'] == true;
        a['strikethrough'] = a['strikethrough'] == true;
        if (a['highlight'] is! num) a.remove('highlight');
        if (a['link'] is! String) a.remove('link');
        m['attrs'] = a;
      }
      normalizedFormats.add(m);
    }
    out['formats'] = normalizedFormats;
  }
  return out;
}

String? _migrateDocumentMetadata(String raw) {
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return null;
    return jsonEncode(_migrateMetadataMap(Map<String, dynamic>.from(decoded)));
  } catch (_) {
    return null;
  }
}

Map<String, dynamic> _migrateMetadataMap(Map<String, dynamic> raw) {
  final out = Map<String, dynamic>.from(raw);
  final parsed = DocumentMetadata.decode(jsonEncode(raw));
  out['schemaVersion'] = currentDocumentVersion;
  out['form'] = parsed.form.name;
  out['revision'] = parsed.revision;
  final entryDate = out['entryDate'];
  if (entryDate is String) {
    final parsedDate = DateTime.tryParse(entryDate);
    if (parsedDate != null) {
      out['entryDate'] = parsedDate.toIso8601String();
    }
  }
  final position = out['position'];
  if (position is num) out['position'] = position.toInt();
  if (out['position'] == null) out.remove('position');
  final published = out['publishedRevision'];
  if (published is num) out['publishedRevision'] = published.toInt();
  if (out['publishedRevision'] == null) out.remove('publishedRevision');
  return out;
}
