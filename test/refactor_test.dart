import 'dart:convert';

import 'package:cadmus/data/backup_codec.dart';
import 'package:cadmus/data/document_migration.dart';
import 'package:cadmus/models/entry.dart';
import 'package:cadmus/models/piece_library.dart';
import 'package:cadmus/models/published_entry.dart';
import 'package:cadmus/models/reading_time.dart';
import 'package:cadmus/providers/community_state.dart';
import 'package:cadmus/providers/editor_state.dart';
import 'package:cadmus/providers/palette_state.dart';
import 'package:cadmus/services/cloudflare_service.dart';
import 'package:cadmus/widgets/sun_moon_indicator.dart';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('Feed, profile and replies share viewer state without exposing identity',
      () async {
    dotenv.testLoad(fileInput: 'CLOUDFLARE_API_URL=https://example.invalid');
    SharedPreferences.setMockInitialValues({
      'cadmus_user_id': 'owner',
      'cadmus_token': 'local-fixture',
      'communityDisplayName': 'River',
      'communityProfileImageUrl': 'https://example.invalid/avatar',
    });
    await CloudflareService.initialize();
    addTearDown(() async {
      dotenv.clean();
      SharedPreferences.setMockInitialValues({});
      await CloudflareService.initialize();
    });
    final requests = <http.Request>[];
    final piece = {'id': 'p', 'user_id': 'owner', 'clap_count': 3};
    final state = CommunityState();
    await state.loadProfile();
    await http.runWithClient(() async {
      await state.loadFeed();
      await state.loadMyPosts();
      expect(state.feed.single.id, 'p');
      expect(state.myPosts.single.isOwner, isTrue);
      expect(state.feed.single.hasClapped, isTrue);
      await state.toggleClap('p');
      expect(state.myPosts.single.clapCount, 2);
      expect(state.feed.single.hasClapped, isFalse);
      expect(requests.last.method, 'DELETE');
      expect(requests.last.url.path, '/published/p/clap');
      expect(requests.last.headers['authorization'], 'Bearer local-fixture');
      expect(requests.first.headers['authorization'], isNull);
      await state.sendReply('p', 'Private byline', anonymous: true);
      expect(jsonDecode(requests.last.body), {
        'body': 'Private byline',
        'is_anonymous': true,
        'display_name': null,
        'profile_image_url': null,
      });
      await state.sendReply('p', 'Signed', anonymous: false);
      expect(jsonDecode(requests.last.body)['display_name'], 'River');
      final error = await CloudflareService.instance.signInWithEmail(
        'test@example.invalid',
        'fixture',
      );
      expect(error, 'Test failure');
      expect(requests.last.headers['authorization'], isNull);
      await state.blockUser('owner');
      expect(state.feed, isEmpty);
      await state.unblockUser('owner');
      expect(state.feed.single.clapCount, 2);
    },
        () => MockClient((request) async {
              requests.add(request);
              if (request.url.path == '/auth/signin') {
                return http.Response('{"error":"Test failure"}', 401);
              }
              final data = switch (request.url.path) {
                '/published' => [piece, piece],
                '/published/mine' => [piece],
                '/claps/mine' => {
                    'ids': ['p']
                  },
                _ => {'ok': true},
              };
              return http.Response(jsonEncode(data), 200);
            }));
  });

  test('Older backups preserve deleted pieces, whitespace and version data',
      () {
    const body = '  one\n    two  ';
    const blocks = '[{"id":"x","type":"verse","text":"  one"}]';
    final backup = encodeBackup(tables: {
      'stories': [],
      'entries': [
        {
          'id': 'p',
          'title': '',
          'content': body,
          'isDeleted': 1,
          'blocks_json': blocks,
          'future': 'kept'
        },
      ],
      'entry_versions': [
        {'id': 'v', 'entryId': 'p', 'blocksJson': blocks},
      ],
      'todos': [],
    });
    final legacy = jsonDecode(backup) as Map<String, dynamic>;
    legacy['version'] = 1;
    final result = decodeBackupJson(jsonEncode(legacy));
    expect(result.valid, isTrue);
    expect(result.rows, 2);
    final tables = result.payload!['tables'] as Map;
    expect(tables.containsKey('todos'), isFalse);
    final row = migrateEntryDocument(tables['entries'].single);
    final entry = Entry.fromMap(row);
    expect(row['future'], 'kept');
    expect(entry.content, body);
    expect(entry.isDeleted, isTrue);
    expect(PieceLibrary([entry]).recent, isEmpty);
    final version = migrateVersionDocument(tables['entry_versions'].single);
    expect(version['blocksJson'], entry.blocksJson);
    expect(version['entryId'], entry.id);
    expect(jsonDecode(entry.blocksJson!).single['text'], '  one');
    expect(decodeBackupJson('{bad').valid, isFalse);
    expect(decodeBackupValue({...legacy, 'version': 'bad'}).valid, isFalse);
    expect(decodeBackupValue({...legacy, 'version': 999}).valid, isFalse);
  });

  testWidgets(
      'Clock animation repaints without rebuilding and stops for reduced motion',
      (tester) async {
    Widget glyph(bool reduced) => ChangeNotifierProvider(
          create: (_) => PaletteState(),
          child: MediaQuery(
            data: MediaQueryData(disableAnimations: reduced),
            child: const Center(child: SunMoonIndicator()),
          ),
        );
    await tester.pumpWidget(glyph(false));
    final paint = find.descendant(
        of: find.byType(SunMoonIndicator), matching: find.byType(CustomPaint));
    final painter = tester.widget<CustomPaint>(paint).painter;
    await tester.pump(const Duration(seconds: 1));
    expect(tester.widget<CustomPaint>(paint).painter, same(painter));
    expect(tester.binding.hasScheduledFrame, isTrue);
    await tester.pumpWidget(glyph(true));
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  test('Home, collection counts and search follow the same saved pieces', () {
    final earlier = DateTime(2025);
    final later = DateTime(2026);
    final first = Entry(
      id: 'a',
      storyId: 'a',
      title: 'Winter',
      createdAt: earlier,
      updatedAt: later,
    );
    final second = Entry(
      id: 'b',
      storyId: 'a',
      content: 'November',
      createdAt: later,
      updatedAt: earlier,
    );
    final original = PieceLibrary([
      second,
      first,
      Entry(title: 'Winter', isDeleted: true),
    ]);
    expect(original.recent, [first, second]);
    expect(original.inStory('a'), [second, first]);
    expect(original.count('a'), 2);
    expect(original.matching('  WINTER '), [first]);
    expect(original.matching('novem'), [second]);
    expect(original.matching('  '), isEmpty);

    final moved = second.copyWith(storyId: 'b', updatedAt: DateTime(2027));
    final next = original.withEntry(moved);
    expect(next.recent, [moved, first]);
    expect(next.count('b'), 1);
    expect(next.inStory('a'), [first]);
    expect(original.count('a'), 2);
    final loose = next.withEntry(moved.copyWith(clearStoryId: true));
    expect(loose.count('b'), 0);
    expect(loose.matching('November').single.storyId, isNull);
    expect(loose.without('b').matching('November'), isEmpty);
    expect(loose.withEntry(first.copyWith(isDeleted: true)).count('a'), 0);
  });

  test('Database and backup block keys round-trip without mutating the row',
      () {
    const blocks = '[{"type":"text","text":"  Whispers  "}]';
    const row = {'blocks_json': blocks};
    final entry = Entry.fromMap(row);
    expect(entry.blocksJson, blocks);
    expect(Entry.fromMap(entry.toMap()).blocksJson, blocks);
    expect(PieceLibrary([entry]).matching('whispers'), [entry]);
  });

  test('Reading time respects whitespace and each surface’s original cap', () {
    expect(countWords(' \n\t '), 0);
    expect(countWords(' \nOnce\t upon\u00a0a  time \n'), 4);
    expect(readingTime(0), '1 min read');
    expect(readingTime(200), '1 min read');
    expect(readingTime(201), '2 min read');
    expect(readingMinutes(40000), 99);
    expect(readingMinutes(40000, limit: 999), 200);
  });

  testWidgets('Typing debounces saves and only updates changed status',
      (tester) async {
    final editor = EditorState()..startWith('A');
    addTearDown(editor.dispose);
    var notifications = 0;
    var saves = 0;
    editor.addListener(() => notifications++);
    editor.onAutoSave = () async {
      saves++;
    };
    editor.onContentChanged('Ab');
    final older = editor.change;
    await tester.pump(const Duration(milliseconds: 300));
    editor.onContentChanged('Abc');
    editor.markSaved(older);
    expect(editor.hasUnsavedChanges, isTrue);
    expect(notifications, 1);
    await tester.pump(const Duration(milliseconds: 499));
    expect(saves, 0);
    await tester.pump(const Duration(milliseconds: 1));
    expect(saves, 1);
    editor.markSaved(editor.change);
    expect(editor.hasUnsavedChanges, isFalse);
    editor.onContentChanged('Abc def');
    editor.onContentChanged();
    expect(editor.wordCount, 2);
    await editor.flushSave();
    await tester.pump(const Duration(seconds: 1));
    expect(saves, 2);
  });

  test('Offline bookmarks and progress survive restarting and removing a save',
      () async {
    SharedPreferences.setMockInitialValues({});
    final state = CommunityState();
    final piece = PublishedEntry(
      id: 'verse',
      userId: 'writer',
      title: 'Poem',
      content: 'one two',
      isAnonymous: true,
      displayName: 'Private',
    );
    await state.setBookmark(piece.id, true, entry: piece);
    state.recordProgress(piece.id, .35, entry: piece);
    await Future<void>.delayed(Duration.zero);
    final restored = CommunityState();
    await restored.loadBookmarks();
    expect(restored.isBookmarked(piece.id), isTrue);
    expect(restored.bookmarkedEntries.single.authorLabel, 'Anonymous');
    final (entry, progress) = restored.continueReading.single;
    expect(entry.title, piece.title);
    expect(progress, .35);
    await restored.setBookmark(piece.id, false);
    final reopened = CommunityState();
    await reopened.loadBookmarks();
    expect(reopened.bookmarkedEntries, isEmpty);
    expect(reopened.isBookmarked(piece.id), isFalse);
  });

  test('Saved uses save time and Continue reading uses last read time',
      () async {
    final ids = ['a', 'b', 'c', 'd'];
    SharedPreferences.setMockInitialValues({
      'saved_snapshots_v1': jsonEncode({
        for (final (i, id) in ids.indexed)
          id: {'id': id, 'saved_at': DateTime(2020 + i).toIso8601String()},
      }),
      for (final id in ids) 'bookmark_$id': true,
      for (final (i, id) in ids.indexed) 'read_last_$id': 100 - i,
      'read_progress_a': .02,
      'read_progress_b': .03,
      'read_progress_c': .97,
      'read_progress_d': .98,
    });
    final state = CommunityState();
    await state.loadBookmarks();
    expect(state.bookmarkedEntries.map((e) => e.id), ids.reversed);
    expect(state.continueReading.map((e) => e.$1.id), ['b', 'c']);
  });
}
