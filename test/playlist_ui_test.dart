import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:mycadence/core/app_theme.dart';
import 'package:mycadence/models/album.dart';
import 'package:mycadence/models/track.dart';
import 'package:mycadence/services/app_storage.dart';
import 'package:mycadence/state/library_controller.dart';
import 'package:mycadence/state/navigation_controller.dart';
import 'package:mycadence/state/player_controller.dart';
import 'package:mycadence/state/playlist_controller.dart';
import 'package:mycadence/ui/screens/album_detail_screen.dart';
import 'package:mycadence/ui/screens/playlist_detail_screen.dart';
import 'package:mycadence/ui/screens/playlists_screen.dart';
import 'package:mycadence/ui/widgets/track_row.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_playback_engine.dart';

Track _track(String title) {
  final lower = title.toLowerCase();
  return Track(
    path: 'C:/Musik/$lower.mp3',
    title: title,
    artist: 'Künstler',
    albumTag: 'Album',
    albumArtistTag: 'Künstler',
    coverPath: null,
    duration: const Duration(minutes: 3),
    year: 2024,
    trackNumber: null,
    discNumber: null,
    genre: null,
    sizeBytes: 1024,
    modifiedAt: DateTime(2024, 1, 1),
    rootFolder: 'C:/Musik',
  );
}

/// Minimal library stub for widgets that only read tracks and favourites.
class _FakeLibrary extends ChangeNotifier implements LibraryController {
  _FakeLibrary(this._tracks, {this.album});

  final List<Track> _tracks;
  final Album? album;

  @override
  List<Track> get tracks => _tracks;

  @override
  Album? albumById(String id) => album?.id == id ? album : null;

  @override
  Track? trackByPath(String path) {
    for (final track in _tracks) {
      if (track.path == path) return track;
    }
    return null;
  }

  @override
  bool isFavorite(Track track) => false;

  @override
  void toggleFavorite(Track track) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets('track row adds songs to playlists and creates a new list', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1100, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final alpha = _track('Alpha');
    final library = _FakeLibrary(<Track>[alpha]);
    final playlists = PlaylistController(storage: AppStorage());
    final player = PlayerController(FakePlaybackEngine());
    addTearDown(playlists.dispose);
    addTearDown(player.dispose);
    await playlists.initialize();

    await tester.pumpWidget(
      MultiProvider(
        providers: <ChangeNotifierProvider<dynamic>>[
          ChangeNotifierProvider<LibraryController>.value(value: library),
          ChangeNotifierProvider<PlayerController>.value(value: player),
          ChangeNotifierProvider<PlaylistController>.value(value: playlists),
        ],
        child: MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: Column(
              children: <Widget>[
                TrackRow(track: alpha, queue: <Track>[alpha]),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byTooltip('Add to playlist'), findsOneWidget);
    await tester.tap(find.byTooltip('Add to playlist'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(
      find.text('No playlists yet. Create the first one below.'),
      findsOneWidget,
    );

    await tester.tap(find.text('New playlist…'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Favoriten-Mix');
    await tester.pump();
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(playlists.playlists, hasLength(1));
    expect(playlists.playlists.single.name, 'Favoriten-Mix');
    expect(
      playlists.playlists.single.tracks.map((track) => track.title),
      <String>['Alpha'],
    );
    expect(find.text('“Alpha” was added to “Favoriten-Mix”.'), findsOneWidget);

    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();

    // The playlist is listed now; adding the same song again does not
    // duplicate it.
    await tester.tap(find.byTooltip('Add to playlist'));
    await tester.pumpAndSettle();
    expect(find.text('Favoriten-Mix'), findsOneWidget);
    expect(find.text('1 track'), findsOneWidget);
    await tester.tap(find.text('Favoriten-Mix'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(playlists.playlists.single.tracks, hasLength(1));
    expect(find.text('“Alpha” is already in “Favoriten-Mix”.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
  });

  testWidgets('playlists page creates a list and shows playlist cards', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 820));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final alpha = _track('Alpha');
    final beta = _track('Beta');
    final library = _FakeLibrary(<Track>[alpha, beta]);
    final playlists = PlaylistController(storage: AppStorage());
    final navigation = NavigationController();
    final player = PlayerController(FakePlaybackEngine());
    addTearDown(playlists.dispose);
    addTearDown(player.dispose);
    await playlists.initialize();

    Widget build() {
      return MultiProvider(
        providers: <ChangeNotifierProvider<dynamic>>[
          ChangeNotifierProvider<LibraryController>.value(value: library),
          ChangeNotifierProvider<PlayerController>.value(value: player),
          ChangeNotifierProvider<PlaylistController>.value(value: playlists),
          ChangeNotifierProvider<NavigationController>.value(value: navigation),
        ],
        child: MaterialApp(
          theme: buildAppTheme(),
          home: const Scaffold(body: PlaylistsScreen()),
        ),
      );
    }

    await tester.pumpWidget(build());
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('No playlists yet'), findsWidgets);

    await tester.tap(find.text('New playlist'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Roadtrip');
    await tester.pump();
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final created = playlists.playlists.single;
    expect(created.name, 'Roadtrip');
    expect(navigation.current.playlistId, created.id);

    await playlists.addTrack(created.id, alpha);
    await playlists.addTrack(created.id, beta);
    await tester.pump();
    expect(find.text('1 playlist · 2 tracks'), findsOneWidget);
    expect(find.text('Roadtrip'), findsOneWidget);
    expect(find.textContaining('2 tracks'), findsWidgets);

    // Tapping the card opens the playlist detail page.
    await tester.tap(find.text('Roadtrip'));
    await tester.pump();
    expect(navigation.current.playlistId, created.id);
  });

  testWidgets('playlist detail plays, reorders, removes, renames and deletes', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 860));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final alpha = _track('Alpha');
    final beta = _track('Beta');
    final gamma = _track('Gamma');
    final library = _FakeLibrary(<Track>[alpha, beta, gamma]);
    final playlists = PlaylistController(storage: AppStorage());
    final navigation = NavigationController();
    final engine = FakePlaybackEngine();
    final player = PlayerController(engine);
    addTearDown(playlists.dispose);
    addTearDown(player.dispose);
    await playlists.initialize();
    final created = await playlists.create(
      'Mix',
      tracks: <Track>[alpha, beta, gamma],
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: <ChangeNotifierProvider<dynamic>>[
          ChangeNotifierProvider<LibraryController>.value(value: library),
          ChangeNotifierProvider<PlayerController>.value(value: player),
          ChangeNotifierProvider<PlaylistController>.value(value: playlists),
          ChangeNotifierProvider<NavigationController>.value(value: navigation),
        ],
        child: MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(body: PlaylistDetailScreen(playlistId: created!.id)),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('Mix'), findsOneWidget);
    expect(find.textContaining('3 tracks'), findsOneWidget);
    expect(find.text('Alpha'), findsOneWidget);
    expect(find.text('Beta'), findsOneWidget);
    expect(find.text('Gamma'), findsOneWidget);

    // The header button puts the whole playlist in the queue in order.
    await tester.tap(
      find.byKey(const ValueKey<String>('playlist-add-to-queue')),
    );
    await tester.pump();
    expect(player.queue.map((track) => track.title), <String>[
      'Alpha',
      'Beta',
      'Gamma',
    ]);
    expect(player.currentTrack?.title, 'Alpha');

    // Tapping a row starts the playlist at that song.
    await tester.tap(find.text('Beta'));
    await tester.pump();
    await tester.pump();
    expect(player.currentTrack?.title, 'Beta');
    expect(player.queue.map((track) => track.title), <String>[
      'Alpha',
      'Beta',
      'Gamma',
    ]);

    // Drag the first entry below the second one.
    await tester.pumpAndSettle();
    final handle = tester.getCenter(
      find.byIcon(Icons.drag_indicator_rounded).first,
    );
    final drag = await tester.startGesture(handle);
    await tester.pump();
    await drag.moveBy(const Offset(0, 30));
    await tester.pump();
    await drag.moveBy(const Offset(0, 40));
    await tester.pump();
    await drag.up();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(
      playlists.playlists.single.tracks.map((track) => track.title),
      <String>['Beta', 'Alpha', 'Gamma'],
    );

    await tester.tap(find.byTooltip('Remove from playlist').first);
    await tester.pump();
    expect(
      playlists.playlists.single.tracks.map((track) => track.title),
      <String>['Alpha', 'Gamma'],
    );
    expect(find.text('Beta'), findsNothing);

    await tester.tap(find.byTooltip('Rename'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Neu');
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(playlists.playlists.single.name, 'Neu');
    expect(find.text('Neu'), findsOneWidget);

    await tester.tap(find.byTooltip('Delete playlist'));
    await tester.pumpAndSettle();
    expect(find.text('Delete playlist?'), findsOneWidget);
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(playlists.playlists, isEmpty);
    expect(find.text('Playlist not found'), findsOneWidget);
    expect(navigation.current.section, AppSection.playlists);

    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
  });

  testWidgets('album header adds the album to the queue in track order', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 860));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final alpha = _track('Alpha');
    final beta = _track('Beta');
    final gamma = _track('Gamma');
    final album = Album(
      id: 'album-1',
      title: 'Album One',
      artist: 'Künstler',
      tracks: <Track>[alpha, beta, gamma],
      isSingle: false,
      coverPath: null,
      year: 2024,
      newestAt: DateTime(2024, 1, 1),
    );
    final library = _FakeLibrary(<Track>[alpha, beta, gamma], album: album);
    final navigation = NavigationController();
    final engine = FakePlaybackEngine();
    final player = PlayerController(engine);
    addTearDown(player.dispose);

    await tester.pumpWidget(
      MultiProvider(
        providers: <ChangeNotifierProvider<dynamic>>[
          ChangeNotifierProvider<LibraryController>.value(value: library),
          ChangeNotifierProvider<PlayerController>.value(value: player),
          ChangeNotifierProvider<NavigationController>.value(value: navigation),
        ],
        child: MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(body: AlbumDetailScreen(albumId: album.id)),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('Album One'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('album-add-to-queue')));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(player.queue.map((track) => track.title), <String>[
      'Alpha',
      'Beta',
      'Gamma',
    ]);
    expect(player.currentTrack?.title, 'Alpha');
    expect(
      find.text('3 tracks are now at the top of the queue.'),
      findsOneWidget,
    );
  });
}
