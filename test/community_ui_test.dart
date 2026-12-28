import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:cadmus/models/entry.dart';
import 'package:cadmus/models/editor_block.dart';
import 'package:cadmus/screens/editor/editor_canvas.dart';
import 'package:cadmus/models/published_entry.dart';
import 'package:cadmus/providers/app_state.dart';
import 'package:cadmus/screens/editor/editor_screen.dart';
import 'package:cadmus/screens/entry_read/entry_read_screen.dart';
import 'package:cadmus/providers/palette_state.dart';
import 'package:cadmus/screens/community/community_panel.dart';
import 'package:cadmus/screens/settings/settings_screen.dart';
import 'package:cadmus/providers/community_state.dart';
import 'package:cadmus/screens/community/profile_screen.dart';
import 'package:cadmus/screens/community/read_panel.dart';
import 'package:cadmus/theme/app_colors.dart';
import 'package:cadmus/screens/splash_screen.dart';
import 'package:cadmus/widgets/share/share_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Appearance extends AppState {
  @override
  bool get isDarkMode => AppColors.dark;
  @override
  bool get isSanctuaryEnabled => true;
}

class _Community extends CommunityState {
  final piece = PublishedEntry(
    userId: 'writer',
    title: 'A postcard from the last train home',
    content:
        'The platform was quiet. Beyond the station, the first lights appeared in the windows along the river.',
    displayName: 'River',
    category: 'Travel',
  );
  @override
  List<PublishedEntry> get feed => [piece];
  @override
  PublishedEntry get featuredEntry => piece;
  @override
  bool get hasMore => false;
  @override
  Future<void> loadFeed({bool refresh = false}) async {}
  @override
  Future<void> loadFeatured() async {}
  @override
  Future<void> loadBlocks() async {}
  @override
  Future<void> loadBookmarks() async {}
  @override
  Future<void> loadProfile() async {}
}

// Use Flutter's bundled fonts for offline layout tests, without downloading fonts.
final _sdkFonts = <String, File>{
  for (final file in Directory(
          "${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts")
      .listSync()
      .whereType<File>())
    file.uri.pathSegments.last.toLowerCase(): file,
};

void _offlineFonts(WidgetTester tester) {
  final assets = <String, List<Map<String, String>>>{
    for (final family in [
      'CrimsonPro',
      'Inter',
      'SourceSerif4',
      'DMSans',
      'JetBrainsMono'
    ])
      for (final weight in [
        'Regular',
        'Italic',
        'Medium',
        'SemiBold',
        'Bold',
        'BoldItalic'
      ])
        '$family-$weight.ttf': [
          {'asset': '$family-$weight.ttf'}
        ],
  };
  tester.binding.defaultBinaryMessenger.setMockMessageHandler('flutter/assets',
      (message) async {
    final key = utf8.decode(message!.buffer.asUint8List());
    if (key == 'AssetManifest.bin') {
      return const StandardMessageCodec().encodeMessage(assets);
    }
    if (!assets.containsKey(key)) return null;
    final weight = key.contains('Bold')
        ? 'bold'
        : key.contains('Italic')
            ? 'italic'
            : 'regular';
    return ByteData.sublistView(
        _sdkFonts['roboto-$weight.ttf']!.readAsBytesSync());
  });
}

Future<void> _preview(WidgetTester tester, String name) async {
  if (!const bool.fromEnvironment('CADMUS_PREVIEW')) return;
  final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const ValueKey('preview')));
  await tester.runAsync(() async {
    final image = await boundary.toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File('build/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  for (final dark in [false, true]) {
    testWidgets(
        'Read, profile and share layouts in ${dark ? "dark" : "light"} mode',
        (tester) async {
      _offlineFonts(tester);
      await tester.runAsync(() async {
        for (final font in {
          'MaterialIcons': 'materialicons-regular.otf',
          'Roboto': 'roboto-regular.ttf'
        }.entries) {
          final loader = FontLoader(font.key)
            ..addFont(Future.value(ByteData.sublistView(
                _sdkFonts[font.value]!.readAsBytesSync())));
          await loader.load();
        }
        await GoogleFonts.pendingFonts([
          for (final weight in [
            FontWeight.w400,
            FontWeight.w500,
            FontWeight.w600,
            FontWeight.w700
          ]) ...[
            GoogleFonts.inter(fontWeight: weight),
            GoogleFonts.crimsonPro(fontWeight: weight),
          ],
          GoogleFonts.crimsonPro(fontStyle: FontStyle.italic),
          GoogleFonts.inter(fontStyle: FontStyle.italic),
        ]);
      });
      dotenv.testLoad(fileInput: 'CLOUDFLARE_API_URL=https://example.invalid');
      SharedPreferences.setMockInitialValues({
        'communityDisplayName': 'River',
        'communityProfileBio': 'Notes from the road.'
      });
      AppColors.dark = dark;
      addTearDown(() {
        AppColors.dark = false;
        dotenv.clean();
      });
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 806);
      addTearDown(tester.view.reset);
      final state = _Community();
      final mode = dark ? 'dark' : 'light';
      Future<void> show(Widget child) async {
        await tester.pumpWidget(MultiProvider(
            providers: [
              ChangeNotifierProvider<CommunityState>.value(value: state),
              ChangeNotifierProvider<AppState>(create: (_) => _Appearance()),
              ChangeNotifierProvider<PaletteState>(
                  create: (_) => PaletteState()),
            ],
            child: MaterialApp(
                builder: (_, child) => RepaintBoundary(
                    key: const ValueKey('preview'), child: child),
                theme: ThemeData(
                    brightness: dark ? Brightness.dark : Brightness.light,
                    colorScheme: dark
                        ? const ColorScheme.dark(primary: Colors.white)
                        : const ColorScheme.light(primary: Colors.black),
                    fontFamily: 'Roboto'),
                home: Scaffold(
                    backgroundColor: AppColors.paper,
                    body: MediaQuery(
                        data: const MediaQueryData(
                            size: Size(360, 806),
                            padding: EdgeInsets.only(top: 40)),
                        child: child)))));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }

      await show(ReadPanel(onInvertedChanged: (_) {}));
      expect(find.text(state.piece.title), findsOneWidget);
      expect(find.text('Nothing here yet.'), findsNothing);
      expect(tester.getBottomLeft(find.text('River')).dy,
          lessThan(tester.getTopLeft(find.text('For you')).dy - 48));
      await _preview(tester, 'read-$mode');
      expect(find.text('Publish'), findsNothing);
      final scroll =
          tester.state<ScrollableState>(find.byType(Scrollable).first).position;
      scroll.jumpTo(100);
      await tester.pumpAndSettle();
      await _preview(tester, 'wave-$mode');
      expect(scroll.pixels, closeTo(100, .1));
      scroll.jumpTo(0);
      await tester.pumpAndSettle();
      await tester.tap(find.text('All topics'));
      await tester.pumpAndSettle();
      await tester
          .tap(find.widgetWithText(CheckedPopupMenuItem<String>, 'Faith'));
      await tester.pumpAndSettle();
      expect(find.text('No pieces in this topic yet.'), findsOneWidget);
      await show(const ProfileScreen());
      expect(
          tester.widget<Text>(find.text('River')).style!.color, AppColors.ink);
      expect(find.text('Notes from the road.'), findsOneWidget);
      await _preview(tester, 'profile-$mode');
      await show(SanctuaryShareSheet(
          entry: state.piece, isDark: dark, published: true));
      for (final format in ['Editorial', 'Magazine', 'Quote', 'Paper']) {
        await tester.tap(find.text(format));
        await tester.pumpAndSettle();
        expect(find.textContaining('https://'), findsNothing);
        expect(find.text('Copy link'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await _preview(tester, 'share-$format-$mode');
      }
      await show(SanctuaryShareSheet(entry: state.piece, isDark: dark));
      expect(find.text('Copy link'), findsNothing);
      expect(find.text('Share to Stories'), findsNothing);
      await show(PublishSheet(
          entries: [Entry(title: 'A postcard', content: 'On the train')],
          onPublish: (_, __, ___, ____) =>
              fail('Selection must never publish.')));
      await tester.tap(find.text('A postcard'));
      await tester.pumpAndSettle();
      expect(find.text('Publish'), findsOneWidget);
      await _preview(tester, 'publish-$mode');
      await tester.tap(find.text('Publish anonymously'));
      await tester.pumpAndSettle();
      expect(find.textContaining('your profile name will be hidden.'),
          findsOneWidget);
      await tester.tap(find.text('Choose another piece'));
      await tester.pumpAndSettle();
      expect(find.text('Publish'), findsNothing);
      final draft = Entry(
          title: 'From the editor',
          content: 'Keep this private until confirmed.');
      await show(PublishSheet(
          entries: [draft],
          initialEntry: draft,
          onPublish: (_, __, ___, ____) =>
              fail('Opening the review must not publish.')));
      expect(find.text('Publish'), findsOneWidget);
      expect(find.text('Choose another piece'), findsNothing);
      await show(EntryReadScreen(entry: draft));
      expect(find.byTooltip('Edit piece'), findsOneWidget);
      await _preview(tester, 'reader-$mode');
      await show(EditorScreen(entry: draft));
      expect(find.text('Publish'), findsOneWidget);
      await _preview(tester, 'editor-$mode');
      final canvas = GlobalKey<EditorCanvasState>();
      final original = TextBlock(id: 'line', text: 'abc', formats: [
        FormatRange(start: 0, end: 3, attrs: const FormatAttrs(bold: true)),
      ]);
      await show(EditorCanvas(
        key: canvas,
        isDark: dark,
        initialBlocks: [original],
        onBlocksChanged: (_) {},
      ));
      final editor = canvas.currentState!;
      await tester.enterText(find.byType(TextField), 'zabc');
      await tester.pump();
      final typed = serializeBlocks(editor.blocks);
      expect((editor.blocks.single as TextBlock).text, 'zabc');
      editor.undo();
      await tester.pump();
      expect((editor.blocks.single as TextBlock).text, 'abc');
      final mark = (editor.blocks.single as TextBlock).formats.single;
      expect((mark.start, mark.end, mark.attrs.bold), (0, 3, true));
      editor.redo();
      await tester.pump();
      expect(serializeBlocks(editor.blocks), typed);
      editor.insertDivider('line');
      await tester.pump();
      expect(editor.blocks.last, isA<DividerBlock>());
      editor.undo();
      await tester.pump();
      expect(serializeBlocks(editor.blocks), typed);
      await show(AuthSheet(onSuccess: () {}));
      await _preview(tester, 'auth-$mode');
      await show(Center(
          child: SizedBox.square(
              dimension: 160,
              child: CustomPaint(
                  painter: CadmusMarkPainter(
                      progress: 1,
                      color: AppColors.ink,
                      paper: AppColors.paper)))));
      await _preview(tester, 'mark-$mode');
      await show(const SettingsScreen());
      expect(find.text('Appearance'), findsOneWidget);
      expect(find.text('Backup & Export'), findsOneWidget);
      expect(find.text('Dark Mode'), findsNothing);
      await _preview(tester, 'settings-$mode');
      await tester.tap(find.text('Appearance'));
      await tester.pumpAndSettle();
      expect(find.text('Dark Mode'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _preview(tester, 'appearance-$mode');
    });
  }
}
