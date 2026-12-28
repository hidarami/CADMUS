import 'dart:convert';
import 'package:uuid/uuid.dart';

import 'document_metadata.dart';

/// A single image embedded inside entry body content.
/// [position] is the character offset in [Entry.content]
/// where the image should appear when rendering.
class EntryImage {
  final String path;
  final int position;

  const EntryImage({required this.path, required this.position});

  Map<String, dynamic> toMap() => {'path': path, 'position': position};

  factory EntryImage.fromMap(Map<String, dynamic> map) {
    return EntryImage(
      path: map['path'] as String? ?? '',
      position: (map['position'] as num?)?.toInt() ?? 0,
    );
  }
}

String? _nullIfEmpty(String? v) => (v == null || v.isEmpty) ? null : v;

class Entry {
  final String id;
  final String? storyId; // null = a loose piece, not in any collection
  String title;
  String content; // Raw markdown text
  final DateTime createdAt;
  DateTime updatedAt;
  int timeSpentSeconds; // no longer tracked; kept so old data and backups load
  String moodColor;
  String? headerImage; // Optional full-width banner (path)
  String?
      headerImageRatio; // Aspect ratio: '16:9', '4:3', '3:1', '1:1', or 'full'
  List<EntryImage> images; // Legacy — kept for migration only
  bool isDeleted;
  String? blocksJson; // Block-based content (new format)
  String textAlignment; // 'justify', 'left', or 'center'
  final DocumentMetadata document;

  // Local pieces are private drafts. A Reader publication is a separate snapshot.
  bool get hasKnownPublication => document.publishedRevision != null;

  Entry({
    String? id,
    this.storyId,
    this.title = '',
    this.content = '',
    DateTime? createdAt,
    DateTime? updatedAt,
    this.timeSpentSeconds = 0,
    this.moodColor = 'default',
    this.headerImage,
    this.headerImageRatio,
    List<EntryImage>? images,
    this.isDeleted = false,
    this.blocksJson,
    this.textAlignment = 'left',
    this.document = const DocumentMetadata(),
  }) : id = id ?? const Uuid().v4(),
       createdAt = createdAt ?? DateTime.now(),
       updatedAt = updatedAt ?? DateTime.now(),
       images = images ?? [];

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'storyId': storyId,
      'title': title,
      'content': content,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
      'timeSpentSeconds': timeSpentSeconds,
      'moodColor': moodColor,
      'headerImage': headerImage,
      'headerImageRatio': headerImageRatio,
      'images': jsonEncode(images.map((e) => e.toMap()).toList()),
      'isDeleted': isDeleted ? 1 : 0,
      'blocksJson': blocksJson,
      'textAlignment': textAlignment,
      'documentMetadata': document.encode(),
    };
  }

  factory Entry.fromMap(Map<String, dynamic> map) {
    List<EntryImage> parsedImages = [];
    final rawImages = map['images'];
    if (rawImages is String && rawImages.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawImages);
        if (decoded is List) {
          parsedImages = decoded
              .whereType<Map<String, dynamic>>()
              .map(EntryImage.fromMap)
              .toList();
        }
      } catch (_) {
        // Corrupt legacy image payload — fall back to no images rather
        // than failing to load the whole entry.
        parsedImages = [];
      }
    }

    DateTime parseDate(dynamic v) => v is String
        ? (DateTime.tryParse(v) ?? DateTime.now())
        : DateTime.now();

    return Entry(
      id: map['id'] as String?,
      storyId: _nullIfEmpty(map['storyId'] as String?),
      title: map['title'] as String? ?? '',
      content: map['content'] as String? ?? '',
      createdAt: parseDate(map['createdAt']),
      updatedAt: parseDate(map['updatedAt']),
      timeSpentSeconds: (map['timeSpentSeconds'] as num?)?.toInt() ?? 0,
      moodColor: map['moodColor'] as String? ?? 'default',
      headerImage: map['headerImage'] as String?,
      headerImageRatio: map['headerImageRatio'] as String?,
      images: parsedImages,
      isDeleted: map['isDeleted'] == 1 || map['isDeleted'] == true,
      blocksJson: (map['blocksJson'] ?? map['blocks_json']) as String?,
      textAlignment: map['textAlignment'] as String? ?? 'left',
      document: DocumentMetadata.decode(map['documentMetadata']),
    );
  }

  Entry copyWith({
    String? storyId,
    bool clearStoryId = false,
    String? title,
    String? content,
    DateTime? updatedAt,
    int? timeSpentSeconds,
    String? moodColor,
    String? headerImage,
    String? headerImageRatio,
    List<EntryImage>? images,
    bool? isDeleted,
    bool clearHeaderImage = false,
    String? blocksJson,
    bool clearBlocksJson = false,
    String? textAlignment,
    DocumentMetadata? document,
  }) {
    return Entry(
      id: id,
      storyId: clearStoryId ? null : (storyId ?? this.storyId),
      title: title ?? this.title,
      content: content ?? this.content,
      createdAt: createdAt,
      updatedAt: updatedAt ?? DateTime.now(),
      timeSpentSeconds: timeSpentSeconds ?? this.timeSpentSeconds,
      moodColor: moodColor ?? this.moodColor,
      headerImage: clearHeaderImage ? null : (headerImage ?? this.headerImage),
      headerImageRatio: headerImageRatio ?? this.headerImageRatio,
      images: images ?? this.images,
      isDeleted: isDeleted ?? this.isDeleted,
      blocksJson: clearBlocksJson ? null : (blocksJson ?? this.blocksJson),
      textAlignment: textAlignment ?? this.textAlignment,
      document: document ?? this.document,
    );
  }

  // ── Computed helpers ───────────────────────────────────────────────────

  /// Strips markdown syntax and trims to [length] characters.
  static String _plain(String text, int length) {
    final plain = text
        .replaceAll(RegExp(r'#{1,6}\s'), '')
        .replaceAll(RegExp(r'\*{2,}|__'), '')
        .replaceAll(RegExp(r'\*|_'), '')
        .replaceAll(RegExp(r'`{1,3}'), '')
        .replaceAll(RegExp(r'>\s'), '')
        .replaceAllMapped(
          RegExp(r'\[([^\]]+)\]\([^)]+\)'),
          (match) => match[1]!,
        )
        .trim();
    return plain.length > length ? '${plain.substring(0, length)}…' : plain;
  }

  /// Returns a plain-text preview (no markdown syntax), max [length] chars.
  String preview([int length = 120]) => _previewText(content, length);

  String _previewText(String value, int length) {
    if (blocksJson == null || blocksJson!.isEmpty) return _plain(value, length);
    final text = value.trim();
    return text.length > length ? '${text.substring(0, length)}…' : text;
  }

  /// The title to show in lists and cards. A title is optional: when the
  /// writer didn't give one, the first line of the piece stands in for it.
  String get displayTitle {
    final t = title.trim();
    if (t.isNotEmpty) return t;
    for (final line in content.split('\n')) {
      final clean = _previewText(line, 60);
      if (clean.isNotEmpty) return clean;
    }
    return 'Untitled';
  }

  /// The preview to show under [displayTitle]. When the first line is
  /// standing in for the title it is skipped, so it isn't shown twice.
  String displayPreview([int length = 120]) {
    if (title.trim().isNotEmpty) return preview(length);
    final lines = content.split('\n');
    final first = lines.indexWhere((l) => l.trim().isNotEmpty);
    if (first == -1) return '';
    return _previewText(lines.skip(first + 1).join('\n'), length);
  }

  bool get hasImages => images.isNotEmpty;
  bool get hasHeaderImage => headerImage != null && headerImage!.isNotEmpty;

  /// True when [other] falls on the same calendar day (year, month, day).
  bool isSameDayAs(DateTime other) {
    return createdAt.year == other.year &&
        createdAt.month == other.month &&
        createdAt.day == other.day;
  }

  /// True when [other] shares the same day + month, in any year
  /// (e.g. an anniversary of this entry).
  bool isSameMonthDayAs(DateTime other) {
    return createdAt.day == other.day && createdAt.month == other.month;
  }
}
