import 'package:flutter_test/flutter_test.dart';

import 'package:cadmus/config/labels.dart';
import 'package:cadmus/models/community_comment.dart';
import 'package:cadmus/models/entry.dart';
import 'package:cadmus/models/published_entry.dart';
import 'package:cadmus/models/story.dart';
import 'package:cadmus/models/featured_ranking.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Model + pure-logic tests.
//
// These deliberately avoid plugins (sqflite, local_auth, notifications) so they
// run headless in CI with no device, no credentials and no network.
// ─────────────────────────────────────────────────────────────────────────────

void main() {
  group('Story', () {
    test('round-trips through toMap/fromMap', () {
      final story = Story(
        id: 's1',
        title: 'Morning Pages',
        description: 'Daily notes',
        themeLock: 'dark',
        coverImage: 'cover.png',
      );

      final restored = Story.fromMap(story.toMap());

      expect(restored.id, 's1');
      expect(restored.title, 'Morning Pages');
      expect(restored.description, 'Daily notes');
      expect(restored.themeLock, 'dark');
      expect(restored.coverImage, 'cover.png');
      expect(restored.isDeleted, isFalse);
      expect(restored.isLocked, isFalse);
    });

    test('boolean flags serialise as 0/1 integers', () {
      final map = Story(id: 's2', title: 'T', isLocked: true).toMap();

      expect(map['isLocked'], 1);
      expect(map['isDeleted'], 0);
    });

    test('fromMap tolerates a missing description', () {
      final restored = Story.fromMap({
        'id': 's3',
        'title': 'T',
        'createdAt': DateTime(2026, 1, 1).toIso8601String(),
        'updatedAt': DateTime(2026, 1, 1).toIso8601String(),
        'isLocked': 0,
        'isDeleted': 0,
      });

      expect(restored.description, '');
    });

    test('copyWith clear* flags reset nullable fields', () {
      final story = Story(
        id: 's4',
        title: 'T',
        themeLock: 'dark',
        coverImage: 'c.png',
      );

      expect(story.copyWith(clearThemeLock: true).themeLock, isNull);
      expect(story.copyWith(clearCoverImage: true).coverImage, isNull);
      // Omitting the flag must preserve the existing value.
      expect(story.copyWith(title: 'New').themeLock, 'dark');
      expect(story.copyWith(title: 'New').coverImage, 'c.png');
    });

    test('fromMap tolerates boolean flags and bad dates', () {
      final restored = Story.fromMap({
        'id': 's9',
        'title': 'T',
        'isLocked': true,
        'isDeleted': 1,
        'createdAt': 'garbage',
      });

      expect(restored.isLocked, isTrue);
      expect(restored.isDeleted, isTrue);
      expect(restored.description, '');
    });
  });

  group('Entry', () {
    test('preview strips markdown syntax', () {
      final entry = Entry(
        storyId: 's1',
        content: '# Heading\n**bold** and _italic_',
      );

      expect(entry.preview(), 'Heading\nbold and italic');
    });

    test('preview truncates and appends an ellipsis', () {
      final entry = Entry(
        storyId: 's1',
        content: List<String>.filled(200, 'x').join(),
      );

      final preview = entry.preview(10);

      expect(preview.length, 11, reason: '10 chars + one ellipsis');
      expect(preview.startsWith('xxxxxxxxxx'), isTrue);
      expect(preview.endsWith('\u2026'), isTrue);
    });

    test('preview leaves short content untouched', () {
      final entry = Entry(storyId: 's1', content: 'short');

      expect(entry.preview(), 'short');
    });

    test('isSameDayAs requires the same year, month and day', () {
      final entry = Entry(storyId: 's1', createdAt: DateTime(2024, 3, 9, 8));

      expect(entry.isSameDayAs(DateTime(2024, 3, 9, 22)), isTrue);
      expect(entry.isSameDayAs(DateTime(2026, 3, 9, 22)), isFalse);
      expect(entry.isSameDayAs(DateTime(2024, 3, 10)), isFalse);
      expect(entry.isSameDayAs(DateTime(2024, 4, 9)), isFalse);
    });

    test('isSameMonthDayAs matches anniversaries in any year', () {
      final entry = Entry(storyId: 's1', createdAt: DateTime(2024, 3, 9, 8));

      expect(entry.isSameMonthDayAs(DateTime(2026, 3, 9, 22)), isTrue);
      expect(entry.isSameMonthDayAs(DateTime(2024, 3, 10)), isFalse);
      expect(entry.isSameMonthDayAs(DateTime(2024, 4, 9)), isFalse);
    });

    test('fromMap tolerates sparse and corrupt stored data', () {
      final sparse = Entry.fromMap(<String, dynamic>{});
      expect(sparse.title, '');
      // DB v10: a missing/empty storyId is a loose piece (null), not ''.
      expect(sparse.storyId, isNull);
      expect(sparse.images, isEmpty);

      final corrupt = Entry.fromMap({
        'id': 'e1',
        'storyId': 's1',
        'title': 'T',
        'content': 'C',
        'createdAt': 'not-a-date',
        'updatedAt': 42,
        'images': 'not json',
        'isDeleted': true,
      });
      expect(corrupt.images, isEmpty);
      expect(corrupt.isDeleted, isTrue);
      expect(corrupt.timeSpentSeconds, 0);
    });

    test('hasImages / hasHeaderImage reflect their fields', () {
      final entry = Entry(storyId: 's1');

      expect(entry.hasImages, isFalse);
      expect(entry.hasHeaderImage, isFalse);

      entry.images = const [EntryImage(path: 'a.png', position: 3)];
      entry.headerImage = 'banner.png';

      expect(entry.hasImages, isTrue);
      expect(entry.hasHeaderImage, isTrue);
    });

    test('EntryImage round-trips through toMap/fromMap', () {
      const image = EntryImage(path: 'a.png', position: 7);
      final restored = EntryImage.fromMap(image.toMap());

      expect(restored.path, 'a.png');
      expect(restored.position, 7);
    });
  });

  group('Loose pieces and titles', () {
    test('a piece needs no collection', () {
      final entry = Entry(content: 'hello');
      expect(entry.storyId, isNull);
      expect(Entry.fromMap(entry.toMap()).storyId, isNull);
    });

    test('an empty storyId from the cloud mirror reads as no collection', () {
      final map = Entry(content: 'x').toMap();
      map['storyId'] = '';
      expect(Entry.fromMap(map).storyId, isNull);
    });

    test('copyWith can put a piece in a collection and take it out', () {
      final loose = Entry(content: 'x');
      final filed = loose.copyWith(storyId: 's1');
      expect(filed.storyId, 's1');
      expect(filed.copyWith(clearStoryId: true).storyId, isNull);
      // Unrelated edits keep the collection.
      expect(filed.copyWith(title: 'T').storyId, 's1');
    });

    test('displayTitle prefers the written title', () {
      final entry = Entry(title: '  Dusk ', content: 'First line\nSecond');
      expect(entry.displayTitle, 'Dusk');
    });

    test('displayTitle falls back to the first non-empty line', () {
      final entry = Entry(content: '\n\n  **Bold** opening line\nmore');
      expect(entry.displayTitle, 'Bold opening line');
    });

    test('displayTitle trims a very long first line', () {
      final entry = Entry(content: 'a' * 200);
      expect(entry.displayTitle.length, lessThanOrEqualTo(61));
      expect(entry.displayTitle.endsWith('…'), isTrue);
    });

    test('displayTitle is Untitled when there is nothing', () {
      expect(Entry().displayTitle, 'Untitled');
    });

    test('displayPreview skips the line standing in for the title', () {
      final entry = Entry(content: 'The title line\nThe body begins here.');
      expect(entry.displayPreview(), 'The body begins here.');
    });

    test('displayPreview keeps the first line when there is a real title', () {
      final entry = Entry(title: 'T', content: 'Body first line\nMore');
      expect(entry.displayPreview(), startsWith('Body first line'));
    });

    test('preview strips triple-asterisk markers', () {
      final entry = Entry(content: '***"Why?"** she asked');
      expect(entry.preview().contains('*'), isFalse);
    });

    test('new pieces are left-aligned by default', () {
      expect(Entry().textAlignment, 'left');
    });
  });

  group('Labels', () {
    test('pieceCount pluralises', () {
      expect(Labels.pieceCount(0), '0 pieces');
      expect(Labels.pieceCount(1), '1 piece');
      expect(Labels.pieceCount(2), '2 pieces');
    });
  });

  group('PublishedEntry', () {
    test('fromMap applies sane defaults', () {
      final entry = PublishedEntry.fromMap({'id': 'p1', 'user_id': 'u1'});

      expect(entry.title, '');
      expect(entry.content, '');
      expect(entry.clapCount, 0);
      expect(entry.commentCount, 0);
      expect(entry.isAnonymous, isFalse);
      expect(entry.authorLabel, 'A Writer');
    });

    test('authorLabel honours anonymity and blank names', () {
      final anonymous = PublishedEntry(
        userId: 'u1',
        title: 't',
        content: 'c',
        isAnonymous: true,
        displayName: 'Ada',
      );
      final named = PublishedEntry(
        userId: 'u1',
        title: 't',
        content: 'c',
        displayName: 'Ada',
      );
      final blank = PublishedEntry(
        userId: 'u1',
        title: 't',
        content: 'c',
        displayName: '   ',
      );

      expect(anonymous.authorLabel, 'Anonymous');
      expect(named.authorLabel, 'Ada');
      expect(blank.authorLabel, 'A Writer');
    });

    test('anonymous entries never leak a display name on the wire', () {
      final anonymous = PublishedEntry(
        userId: 'u1',
        title: 't',
        content: 'c',
        isAnonymous: true,
        displayName: 'Ada',
      );

      expect(anonymous.toMap()['display_name'], isNull);
      expect(anonymous.toMap()['is_anonymous'], isTrue);
    });

    test('preview strips markdown and respects the length limit', () {
      final long = PublishedEntry(
        userId: 'u1',
        title: 't',
        content: '## ${List<String>.filled(300, 'y').join()}',
      );

      final preview = long.preview();

      expect(preview.length, 141, reason: '140 chars + ellipsis');
      expect(preview.startsWith('yyy'), isTrue);
    });
  });

  group('CommunityComment', () {
    test('fromMap reads snake_case columns and defaults', () {
      final comment = CommunityComment.fromMap({
        'id': 'c1',
        'entry_id': 'e1',
        'user_id': 'u1',
        'body': 'A quiet resonance.',
      });

      expect(comment.entryId, 'e1');
      expect(comment.body, 'A quiet resonance.');
      expect(comment.isAnonymous, isFalse);
      expect(comment.authorLabel, 'A Writer');
    });

    test('authorLabel honours anonymity', () {
      final comment = CommunityComment(
        id: 'c2',
        entryId: 'e1',
        userId: 'u1',
        body: 'b',
        isAnonymous: true,
        displayName: 'Ada',
      );

      expect(comment.authorLabel, 'Anonymous');
    });
  });

  group('Featured ranking', () {
    final now = DateTime(2026, 12, 13, 12);

    PublishedEntry piece({
      required String id,
      required String userId,
      int daysAgo = 0,
      int claps = 0,
      int comments = 0,
      int words = 200,
    }) =>
        PublishedEntry(
          id: id,
          userId: userId,
          title: 'Piece $id',
          content: List<String>.filled(words, 'word').join(' '),
          clapCount: claps,
          commentCount: comments,
          createdAt: now.subtract(Duration(days: daysAgo)),
        );

    test('the most appreciated recent piece wins', () {
      final quiet = piece(id: 'a', userId: 'u1', daysAgo: 2);
      final loved = piece(id: 'b', userId: 'u2', daysAgo: 2, claps: 10);
      final pick = pickFeatured([quiet, loved], now: now);
      expect(pick!.entry.id, 'b');
      expect(pick.reason, Labels.featuredMostAppreciated);
    });

    test('recency lets newer work compete', () {
      // Same engagement, newer piece scores higher under the decay.
      final older = piece(id: 'old', userId: 'u1', daysAgo: 10, claps: 5);
      final newer = piece(id: 'new', userId: 'u2', daysAgo: 1, claps: 5);
      expect(featuredScore(newer, now: now),
          greaterThan(featuredScore(older, now: now)));
      expect(pickFeatured([older, newer], now: now)!.entry.id, 'new');
    });

    test('short or old pieces are not eligible', () {
      final short = piece(id: 's', userId: 'u1', words: 40, claps: 99);
      final old = piece(id: 'o', userId: 'u2', daysAgo: 20, claps: 99);
      expect(featuredEligible(short, now: now), isFalse);
      expect(featuredEligible(old, now: now), isFalse);
      expect(rankFeatured([short, old], now: now), isEmpty);
    });

    test('one piece per author in the ranked list', () {
      final a1 = piece(id: 'a1', userId: 'u1', claps: 9);
      final a2 = piece(id: 'a2', userId: 'u1', claps: 8);
      final b1 = piece(id: 'b1', userId: 'u2', claps: 1);
      final ranked = rankFeatured([a1, a2, b1], now: now);
      expect(ranked.map((p) => p.entry.id), ['a1', 'b1']);
    });

    test('with no engagement the newest eligible piece is featured', () {
      final older = piece(id: 'older', userId: 'u1', daysAgo: 3);
      final newest = piece(id: 'newest', userId: 'u2', daysAgo: 1);
      final pick = pickFeatured([older, newest], now: now);
      expect(pick!.entry.id, 'newest');
      expect(pick.reason, Labels.featuredNew);
    });

    test('the hero is never empty while the feed has anything', () {
      final ancient = piece(id: 'z', userId: 'u1', daysAgo: 60, words: 5);
      final pick = pickFeatured([ancient], now: now);
      expect(pick!.entry.id, 'z');
      expect(pickFeatured(const [], now: now), isNull);
    });

    test('ranking is deterministic regardless of input order', () {
      final a = piece(id: 'a', userId: 'u1', daysAgo: 2, claps: 3);
      final b = piece(id: 'b', userId: 'u2', daysAgo: 2, claps: 3);
      final first = rankFeatured([a, b], now: now).map((p) => p.entry.id);
      final second = rankFeatured([b, a], now: now).map((p) => p.entry.id);
      expect(second, first);
    });
  });
}
