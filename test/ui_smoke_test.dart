import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:mycadence/core/app_theme.dart';
import 'package:mycadence/models/app_settings.dart';
import 'package:mycadence/models/track.dart';
import 'package:mycadence/state/library_controller.dart';
import 'package:mycadence/state/navigation_controller.dart';
import 'package:mycadence/state/player_controller.dart';
import 'package:mycadence/ui/folder_dialog.dart';
import 'package:mycadence/ui/widgets/queue_panel.dart';
import 'package:mycadence/ui/widgets/sidebar.dart';
import 'package:mycadence/ui/widgets/track_row.dart';

import 'support/fake_playback_engine.dart';

/// Minimal library stub for widgets that only read folder and summary data.
class _FakeLibrary extends ChangeNotifier implements LibraryController {
  _FakeLibrary({
    List<String>? folders,
    List<Track>? tracks,
    List<Track>? recent,
    this.favoriteCount = 0,
  }) : _folders = folders ?? const <String>[],
       _tracks = tracks ?? const <Track>[],
       _recent = List<Track>.of(recent ?? const <Track>[]);

  final List<String> _folders;
  final List<Track> _tracks;
  final List<Track> _recent;

  @override
  final int favoriteCount;

  @override
  List<Track> get recentTracks => List<Track>.unmodifiable(_recent);

  @override
  void clearRecent() {
    if (_recent.isEmpty) return;
    _recent.clear();
    notifyListeners();
  }

  @override
  bool get onlineCoversEnabled => true;

  @override
  bool get isFetchingCovers => false;

  @override
  int get missingCoverCount => 0;

  @override
  int get onlineCoverCount => 0;

  @override
  int get fetchedCoverCount => 0;

  @override
  List<String> get folders => _folders;

  @override
  List<Track> get tracks => _tracks;

  @override
  bool get isScanning => false;

  @override
  int get totalSizeBytes => 3221225472;

  @override
  String folderDisplayName(String folder) =>
      folder.split(RegExp(r'[\\/]')).last;

  @override
  int folderTrackCount(String folder) => _tracks.length;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Track _track(String title) {
  return Track(
    path: 'C:/music/${title.toLowerCase()}.mp3',
    title: title,
    artist: 'Artist',
    albumTag: 'Album',
    albumArtistTag: 'Artist',
    coverPath: null,
    duration: const Duration(minutes: 3),
    year: 2024,
    trackNumber: null,
    discNumber: null,
    genre: null,
    sizeBytes: 1024,
    modifiedAt: DateTime(2024, 1, 1),
    rootFolder: 'C:/music',
  );
}

void main() {
  testWidgets('sidebar fits short windows and keeps navigation usable', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1200, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final library = _FakeLibrary(
      folders: List<String>.generate(10, (i) => 'C:/Musik/Ordner $i'),
      favoriteCount: 3,
    );
    final navigation = NavigationController();
    final player = PlayerController(FakePlaybackEngine());
    addTearDown(player.dispose);

    Widget build(double height) {
      return MultiProvider(
        providers: <ChangeNotifierProvider<dynamic>>[
          ChangeNotifierProvider<LibraryController>.value(value: library),
          ChangeNotifierProvider<NavigationController>.value(value: navigation),
          ChangeNotifierProvider<PlayerController>.value(value: player),
        ],
        child: MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: Row(
              children: <Widget>[
                SizedBox(
                  width: 84,
                  height: height,
                  child: Sidebar(
                    expanded: false,
                    onAddFolder: () {},
                    onManageFolders: () {},
                    onNavigate: (_) {},
                    onToggleExpanded: () {},
                  ),
                ),
                SizedBox(
                  width: 250,
                  height: height,
                  child: Sidebar(
                    expanded: true,
                    onAddFolder: () {},
                    onManageFolders: () {},
                    onNavigate: navigation.openSection,
                    onToggleExpanded: () {},
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    // 486 px matches the sidebar height of a 560 px tall window.
    await tester.pumpWidget(build(486));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('Folders'), findsOneWidget);
    expect(find.text('Ordner 9'), findsOneWidget);

    await tester.tap(find.text('Albums'));
    await tester.pump();
    expect(navigation.current.section, AppSection.albums);

    // Tall layout keeps the folder list flexible and shows the offline card.
    await tester.binding.setSurfaceSize(const Size(1200, 900));
    await tester.pumpWidget(build(780));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('Fully offline'), findsOneWidget);
  });

  testWidgets('sidebar recent list plays tracks, clears and collapses', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1200, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final alpha = _track('Alpha');
    final beta = _track('Beta');
    final library = _FakeLibrary(recent: <Track>[beta, alpha]);
    final navigation = NavigationController();
    final engine = FakePlaybackEngine();
    final player = PlayerController(engine);
    addTearDown(player.dispose);
    var toggles = 0;

    await tester.pumpWidget(
      MultiProvider(
        providers: <ChangeNotifierProvider<dynamic>>[
          ChangeNotifierProvider<LibraryController>.value(value: library),
          ChangeNotifierProvider<NavigationController>.value(value: navigation),
          ChangeNotifierProvider<PlayerController>.value(value: player),
        ],
        child: MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: Row(
              children: <Widget>[
                SizedBox(
                  width: 260,
                  height: 760,
                  child: Sidebar(
                    expanded: true,
                    onAddFolder: () {},
                    onManageFolders: () {},
                    onNavigate: navigation.openSection,
                    onToggleExpanded: () => toggles++,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('Recently played'), findsOneWidget);
    expect(find.text('Alpha'), findsOneWidget);
    expect(find.text('Beta'), findsOneWidget);

    await tester.tap(find.text('Alpha'));
    await tester.pump();
    await tester.pump();
    expect(player.currentTrack?.title, 'Alpha');
    expect(player.queue.map((t) => t.title), <String>['Beta', 'Alpha']);
    expect(engine.openedPath, alpha.path);
    expect(player.playing, isTrue);

    await tester.tap(find.byTooltip('Clear history'));
    await tester.pump();
    expect(library.recentTracks, isEmpty);
    expect(find.text('Nothing played yet.'), findsOneWidget);

    await tester.tap(find.byTooltip('Collapse sidebar'));
    await tester.pump();
    expect(toggles, 1);
  });

  testWidgets('queue panel lists tracks, follows repeat and clears', (
    tester,
  ) async {
    final player = PlayerController(FakePlaybackEngine());
    addTearDown(player.dispose);
    await player.playTracks(<Track>[_track('Alpha'), _track('Beta')]);
    var closed = 0;

    await tester.pumpWidget(
      ChangeNotifierProvider<PlayerController>.value(
        value: player,
        child: MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: Align(
              alignment: Alignment.centerRight,
              child: SizedBox(
                width: 410,
                height: 700,
                child: QueuePanel(onClose: () => closed++),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.text('Queue'), findsOneWidget);
    expect(find.text('2 tracks in the queue'), findsOneWidget);
    expect(find.text('Now playing'), findsOneWidget);
    expect(find.text('Up next'), findsOneWidget);
    expect(find.text('Alpha'), findsOneWidget);
    expect(find.text('Beta'), findsOneWidget);
    expect(find.text('in order · no repeat'), findsOneWidget);

    await tester.tap(find.text('Clear'));
    await tester.pump();
    expect(player.queue, isEmpty);
    expect(closed, 1);
    expect(find.text('Nothing in the queue'), findsOneWidget);
  });

  testWidgets('track rows follow the list spacing setting', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1000, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    addTearDown(() {
      AppLook.listSpacing = ListSpacing.comfortable;
    });
    final player = PlayerController(FakePlaybackEngine());
    final library = LibraryController(autoFetchOnlineCovers: false);
    addTearDown(player.dispose);
    addTearDown(library.dispose);
    await player.ready;
    final track = _track('Alpha');

    Future<void> pumpRow() async {
      await tester.pumpWidget(
        MultiProvider(
          providers: <ChangeNotifierProvider<dynamic>>[
            ChangeNotifierProvider<LibraryController>.value(value: library),
            ChangeNotifierProvider<PlayerController>.value(value: player),
          ],
          child: MaterialApp(
            theme: buildAppTheme(),
            home: Scaffold(
              body: TrackRow(track: track, queue: <Track>[track]),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    await pumpRow();
    expect(tester.getSize(find.byType(TrackRow)).height, 58);
    AppLook.listSpacing = ListSpacing.compact;
    await pumpRow();
    expect(tester.getSize(find.byType(TrackRow)).height, 46);
    expect(tester.takeException(), isNull);
  });

  testWidgets('track row adds songs to the top of the queue', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1000, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final engine = FakePlaybackEngine();
    final player = PlayerController(engine);
    final library = LibraryController(autoFetchOnlineCovers: false);
    addTearDown(player.dispose);
    addTearDown(library.dispose);
    await player.ready;
    await player.playTracks(<Track>[_track('Alpha'), _track('Beta')]);
    final gamma = _track('Gamma');
    final delta = _track('Delta');

    await tester.pumpWidget(
      MultiProvider(
        providers: <ChangeNotifierProvider<dynamic>>[
          ChangeNotifierProvider<LibraryController>.value(value: library),
          ChangeNotifierProvider<PlayerController>.value(value: player),
        ],
        child: MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: Column(
              children: <Widget>[
                TrackRow(track: gamma, queue: <Track>[gamma]),
                TrackRow(track: delta, queue: <Track>[delta]),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.byTooltip('Add to queue').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
    expect(player.currentTrack?.title, 'Alpha');
    expect(player.upNext.map((t) => t.title), <String>['Gamma', 'Beta']);
    expect(find.text('“Gamma” is now in the queue.'), findsOneWidget);

    await tester.tap(find.byTooltip('Add to queue').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
    expect(player.queue, hasLength(4));
    expect(player.upNext.map((t) => t.title), <String>[
      'Delta',
      'Gamma',
      'Beta',
    ]);
    expect(find.text('“Delta” is now in the queue.'), findsOneWidget);

    // Let the snackbars time out so no timer stays pending.
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();

    // The queue panel shows the newest addition directly below the current
    // track, and tapping it jumps there.
    await tester.pumpWidget(
      ChangeNotifierProvider<PlayerController>.value(
        value: player,
        child: MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: Align(
              alignment: Alignment.centerRight,
              child: SizedBox(
                width: 410,
                height: 760,
                child: QueuePanel(onClose: () {}),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('4 tracks in the queue'), findsOneWidget);
    double top(String title) => tester.getTopLeft(find.text(title)).dy;
    expect(top('Alpha'), lessThan(top('Delta')));
    expect(top('Delta'), lessThan(top('Gamma')));
    expect(top('Gamma'), lessThan(top('Beta')));

    await tester.tap(find.text('Gamma'));
    await tester.pump();
    await tester.pump();
    expect(player.currentTrack?.title, 'Gamma');
    expect(player.playing, isTrue);
    expect(engine.openedPath, gamma.path);
    expect(player.upNext.map((t) => t.title), <String>['Beta']);
  });

  testWidgets('folder dialog scrolls with many folders in a short window', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(900, 520));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final library = _FakeLibrary(
      folders: List<String>.generate(12, (i) => 'C:/Musik/Sammlung $i'),
    );

    await tester.pumpWidget(
      ChangeNotifierProvider<LibraryController>.value(
        value: library,
        child: MaterialApp(
          theme: buildAppTheme(),
          home: const Scaffold(body: FolderDialog()),
        ),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.text('Music folders'), findsOneWidget);
    expect(find.text('Sammlung 0'), findsOneWidget);

    await tester.ensureVisible(find.text('Done'));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
