import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';
import 'package:mycadence/core/app_theme.dart';
import 'package:mycadence/models/track.dart';
import 'package:mycadence/services/app_storage.dart';
import 'package:mycadence/services/cover_lookup_service.dart';
import 'package:mycadence/services/library_scanner.dart';
import 'package:mycadence/services/lyrics_service.dart';
import 'package:mycadence/state/library_controller.dart';
import 'package:mycadence/state/player_controller.dart';
import 'package:mycadence/state/playlist_controller.dart';
import 'package:mycadence/ui/screens/discover_screen.dart';
import 'package:mycadence/ui/widgets/lyrics_panel.dart';
import 'package:mycadence/ui/widgets/mini_player.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_playback_engine.dart';

class _FakeScanner extends LibraryScanner {
  _FakeScanner(this.tracks);

  final List<Track> tracks;

  @override
  Future<List<Track>> scan({
    required List<String> folders,
    required String coverCacheDir,
    List<Map<String, dynamic>>? previous,
    bool full = false,
  }) async {
    return tracks;
  }
}

class _NoCoverLookup extends CoverLookupService {
  @override
  Future<Uint8List?> lookup({
    required String artist,
    String? albumTitle,
    required String trackTitle,
  }) async {
    return null;
  }
}

Track _track(
  String dir,
  String title, {
  String artist = 'Ada',
  String? genre,
  int year = 2024,
  Duration duration = const Duration(minutes: 3),
}) {
  return Track(
    path: p.join(dir, '$title.mp3'),
    title: title,
    artist: artist,
    albumTag: 'Album',
    albumArtistTag: artist,
    coverPath: null,
    duration: duration,
    year: year,
    trackNumber: null,
    discNumber: null,
    genre: genre,
    sizeBytes: 1024,
    modifiedAt: DateTime(2024, 1, 1),
    rootFolder: dir,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('DiscoverScreen', () {
    testWidgets('shows smart views and saves them as playlists', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await tester.binding.setSurfaceSize(const Size(1100, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      late final Directory temp;
      late final LibraryController library;
      late final List<Track> tracks;
      await tester.runAsync(() async {
        temp = await Directory.systemTemp.createTemp(
          'mycadence_discover_test_',
        );
        tracks = <Track>[
          _track(temp.path, 'Pop Lied', genre: 'Pop', year: 2024),
          _track(temp.path, 'Rock Lied', genre: 'Rock', year: 2023),
          _track(temp.path, 'Ohne Genre'),
        ];
        final storage = AppStorage(supportDirectory: () async => temp);
        await storage.saveFolders(<String>[temp.path]);
        library = LibraryController(
          storage: storage,
          scanner: _FakeScanner(tracks),
          coverLookup: _NoCoverLookup(),
          autoFetchOnlineCovers: false,
          autoWatch: false,
        );
        addTearDown(library.dispose);
        await library.initialize();
        library.markPlayed(tracks[0]);
      });
      addTearDown(() async {
        if (await temp.exists()) await temp.delete(recursive: true);
      });
      final playlists = PlaylistController(storage: AppStorage());
      addTearDown(playlists.dispose);
      await tester.runAsync(playlists.initialize);
      final player = PlayerController(FakePlaybackEngine());
      addTearDown(player.dispose);

      await tester.pumpWidget(
        MultiProvider(
          providers: <ChangeNotifierProvider<dynamic>>[
            ChangeNotifierProvider<LibraryController>.value(value: library),
            ChangeNotifierProvider<PlayerController>.value(value: player),
            ChangeNotifierProvider<PlaylistController>.value(value: playlists),
          ],
          child: MaterialApp(
            theme: buildAppTheme(),
            home: const Scaffold(body: DiscoverScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Discover'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('discover-save')),
        findsOneWidget,
      );

      // Most played: only the played track appears.
      await tester.tap(
        find.byKey(const ValueKey<String>('discover-mode-mostPlayed')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Pop Lied'), findsOneWidget);
      expect(find.text('Rock Lied'), findsNothing);

      // Save this view as a normal playlist.
      await tester.tap(find.byKey(const ValueKey<String>('discover-save')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(playlists.playlists, hasLength(1));
      expect(playlists.playlists.single.name, 'Discover: Most played');
      expect(
        playlists.playlists.single.tracks.map((track) => track.title),
        <String>['Pop Lied'],
      );

      // Never played: the other two tracks.
      await tester.tap(
        find.byKey(const ValueKey<String>('discover-mode-neverPlayed')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Rock Lied'), findsOneWidget);
      expect(find.text('Ohne Genre'), findsOneWidget);
      expect(find.text('Pop Lied'), findsNothing);

      // Genres: pick Pop.
      await tester.tap(
        find.byKey(const ValueKey<String>('discover-mode-genres')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Pop (1)'), findsOneWidget);
      expect(find.text('Rock (1)'), findsOneWidget);
      await tester.tap(find.text('Pop (1)'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Pop Lied'), findsOneWidget);
      expect(find.text('Rock Lied'), findsNothing);

      // Years: pick 2023.
      await tester.tap(
        find.byKey(const ValueKey<String>('discover-mode-years')),
      );
      await tester.pumpAndSettle();
      expect(find.text('2023 (1)'), findsOneWidget);
      await tester.tap(find.text('2023 (1)'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Rock Lied'), findsOneWidget);
      expect(find.text('Pop Lied'), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  group('LyricsPanel', () {
    testWidgets('shows lyrics, highlights the current line and empty text', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(800, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final engine = FakePlaybackEngine();
      final player = PlayerController(engine);
      addTearDown(player.dispose);
      addTearDown(engine.dispose);
      final first = _track('C:/Musik', 'Eins');
      final second = _track('C:/Musik', 'Zwei');
      await player.playTracks(<Track>[first]);

      final synced = parseLyrics(
        '[00:00.00]Zeile A\n[00:05.00]Zeile B\n[00:10.00]Zeile C\n',
      )!;
      Future<Lyrics?> loader(String path) async {
        return path.endsWith('Eins.mp3') ? synced : null;
      }

      await tester.pumpWidget(
        MultiProvider(
          providers: <ChangeNotifierProvider<dynamic>>[
            ChangeNotifierProvider<PlayerController>.value(value: player),
          ],
          child: MaterialApp(
            theme: buildAppTheme(),
            home: Scaffold(body: LyricsPanel(loader: loader)),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('Lyrics'), findsOneWidget);
      expect(find.text('Zeile A'), findsOneWidget);
      expect(find.text('Zeile B'), findsOneWidget);
      expect(find.text('Zeile C'), findsOneWidget);

      double fontSizeOf(String text) {
        // Several Material ancestors share this widget type; the lyrics line
        // is the one with the lyric line height.
        final styles = tester
            .widgetList<AnimatedDefaultTextStyle>(
              find.ancestor(
                of: find.text(text),
                matching: find.byType(AnimatedDefaultTextStyle),
              ),
            )
            .map((widget) => widget.style)
            .where((style) => style.height == 1.35);
        return styles.single.fontSize!;
      }

      expect(fontSizeOf('Zeile A'), 19);
      expect(fontSizeOf('Zeile B'), 16);

      engine.emitPosition(const Duration(seconds: 6));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull);
      expect(fontSizeOf('Zeile A'), 16);
      expect(fontSizeOf('Zeile B'), 19);
      expect(fontSizeOf('Zeile C'), 16);

      // The next track has no lyrics.
      await player.playTracks(<Track>[second]);
      await tester.pump();
      await tester.pump();
      expect(find.text('No lyrics found.'), findsOneWidget);
    });

    testWidgets('explains that YouTube videos have no lyrics', (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final engine = FakePlaybackEngine();
      final player = PlayerController(engine);
      addTearDown(player.dispose);
      addTearDown(engine.dispose);
      final video = Track(
        path: 'youtube:abc123',
        title: 'Video Song',
        artist: 'Kanal',
        albumTag: null,
        albumArtistTag: null,
        coverPath: null,
        duration: const Duration(minutes: 3),
        year: null,
        trackNumber: null,
        discNumber: null,
        genre: 'YouTube',
        sizeBytes: 0,
        modifiedAt: DateTime(2024, 1, 1),
        rootFolder: 'YouTube',
        youtubeId: 'abc123',
        imageUrl: 'https://i.ytimg.com/vi/abc123/hqdefault.jpg',
      );
      await player.playTracks(<Track>[video]);

      var loads = 0;
      Future<Lyrics?> loader(String path) async {
        loads++;
        return null;
      }

      await tester.pumpWidget(
        MultiProvider(
          providers: <ChangeNotifierProvider<dynamic>>[
            ChangeNotifierProvider<PlayerController>.value(value: player),
          ],
          child: MaterialApp(
            theme: buildAppTheme(),
            home: Scaffold(body: LyricsPanel(loader: loader)),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('Video Song · Kanal'), findsOneWidget);
      expect(find.text('No lyrics for YouTube videos.'), findsOneWidget);
      expect(find.textContaining('Place an .lrc file'), findsNothing);
      expect(loads, 0);

      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  group('MiniPlayer', () {
    testWidgets('fits the small window and expands on request', (tester) async {
      await tester.binding.setSurfaceSize(const Size(470, 140));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final engine = FakePlaybackEngine();
      final player = PlayerController(engine);
      addTearDown(player.dispose);
      addTearDown(engine.dispose);
      var expanded = 0;

      await tester.pumpWidget(
        MultiProvider(
          providers: <ChangeNotifierProvider<dynamic>>[
            ChangeNotifierProvider<PlayerController>.value(value: player),
          ],
          child: MaterialApp(
            theme: buildAppTheme(),
            home: Scaffold(body: MiniPlayer(onExpand: () => expanded++)),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('Nothing playing'), findsOneWidget);
      await tester.tap(find.byTooltip('Full window'));
      await tester.pump();
      expect(expanded, 1);

      await tester.runAsync(() async {
        await player.playTracks(<Track>[
          _track(
            'C:/Musik',
            'Ein sehr langer Titel für das kleine Fenster',
            artist: 'Eine sehr lange Künstlerangabe',
          ),
        ]);
      });
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(
        find.text('Ein sehr langer Titel für das kleine Fenster'),
        findsOneWidget,
      );
      expect(find.byTooltip('Next track'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
}
