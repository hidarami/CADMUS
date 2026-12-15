import 'package:uuid/uuid.dart';

enum CollectionType {
  collection('Collection'),
  novel('Novel'),
  anthology('Anthology'),
  journal('Journal'),
  diary('Diary'),
  series('Series');

  const CollectionType(this.label);
  final String label;

  bool get isChronological => this == journal || this == diary;
  bool get hasExplicitOrder =>
      this == novel || this == anthology || this == series;
}

class Story {
  final String id;
  String title;
  String description;
  final DateTime createdAt;
  DateTime updatedAt;
  bool isLocked;
  bool isDeleted;
  String? themeLock; // null=system, 'dark'=always dark, 'light'=always light
  String? coverImage; // local file path to cover art
  final CollectionType type;
  final bool manualOrder;

  Story({
    String? id,
    required this.title,
    this.description = '',
    DateTime? createdAt,
    DateTime? updatedAt,
    this.isLocked = false,
    this.isDeleted = false,
    this.themeLock,
    this.coverImage,
    this.type = CollectionType.collection,
    this.manualOrder = false,
  }) : id = id ?? const Uuid().v4(),
       createdAt = createdAt ?? DateTime.now(),
       updatedAt = updatedAt ?? DateTime.now();

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'title': title,
      'description': description,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
      'isLocked': isLocked ? 1 : 0,
      'isDeleted': isDeleted ? 1 : 0,
      'themeLock': themeLock,
      'coverImage': coverImage,
      'collectionType': type.name,
      'manualOrder': manualOrder ? 1 : 0,
    };
  }

  factory Story.fromMap(Map<String, dynamic> map) {
    DateTime parseDate(dynamic v) => v is String
        ? (DateTime.tryParse(v) ?? DateTime.now())
        : DateTime.now();
    return Story(
      id: map['id'] as String?,
      title: map['title'] as String? ?? '',
      description: map['description'] as String? ?? '',
      createdAt: parseDate(map['createdAt']),
      updatedAt: parseDate(map['updatedAt']),
      isLocked: map['isLocked'] == 1 || map['isLocked'] == true,
      isDeleted: map['isDeleted'] == 1 || map['isDeleted'] == true,
      themeLock: map['themeLock'] as String?,
      coverImage: map['coverImage'] as String?,
      type: CollectionType.values.firstWhere(
        (value) => value.name == map['collectionType'],
        orElse: () => CollectionType.collection,
      ),
      manualOrder: map['manualOrder'] == 1,
    );
  }

  Story copyWith({
    String? title,
    String? description,
    DateTime? updatedAt,
    bool? isLocked,
    bool? isDeleted,
    String? themeLock,
    bool clearThemeLock = false,
    String? coverImage,
    bool clearCoverImage = false,
    CollectionType? type,
    bool? manualOrder,
  }) {
    return Story(
      id: id,
      title: title ?? this.title,
      description: description ?? this.description,
      createdAt: createdAt,
      updatedAt: updatedAt ?? DateTime.now(),
      isLocked: isLocked ?? this.isLocked,
      isDeleted: isDeleted ?? this.isDeleted,
      themeLock: clearThemeLock ? null : (themeLock ?? this.themeLock),
      coverImage: clearCoverImage ? null : (coverImage ?? this.coverImage),
      type: type ?? this.type,
      manualOrder: manualOrder ?? this.manualOrder,
    );
  }
}
