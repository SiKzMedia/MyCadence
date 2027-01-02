import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:mycadence/core/app_theme.dart';
import 'package:mycadence/models/track.dart';
import 'package:mycadence/services/app_storage.dart';
import 'package:mycadence/state/player_controller.dart';
import 'package:mycadence/state/playlist_controller.dart';
import 'package:mycadence/ui/widgets/queue_panel.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_playback_engine.dart';

Track _track(String title) {
  final slug = title.toLowerCase();
  return Track(
    path: 'C:/music/$slug.mp3',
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

Future<PlayerController> _playerWithFourTracks() async {
  final player = PlayerController(FakePlaybackEngine());
  await player.ready;
  await player.playTracks(<Track>[
    _track('Alpha'),
    _track('Beta'),
    _track('Gamma'),
    _track('Delta'),
  ]);
  return player;
}

Future<void> _pumpQueue(
  WidgetTester tester,
  PlayerController player, {
  PlaylistController? playlists,
  VoidCallback? onClose,
}) async {
  await tester.binding.setSurfaceSize(const Size(1200, 900));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MultiProvider(
      providers: <ChangeNotifierProvider<dynamic>>[
        ChangeNotifierProvider<PlayerController>.value(value: player),
        if (playlists != null)
          ChangeNotifierProvider<PlaylistController>.value(value: playlists),
      ],
      child: MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: Align(
            alignment: Alignment.centerRight,
            child: SizedBox(
              width: 410,
              height: 860,
              child: QueuePanel(onClose: onClose ?? () {}),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  testWidgets('queue panel removes a single upcoming track', (tester) async {
    final player = await _playerWithFourTracks();
    addTearDown(player.dispose);
    await _pumpQueue(tester, player);

    expect(tester.takeException(), isNull);
    expect(find.byTooltip('Drag to reorder'), findsNWidgets(3));
    expect(find.byTooltip('Remove from queue'), findsNWidgets(3));
    expect(find.text('Alpha'), findsOneWidget);
    expect(find.text('Beta'), findsOneWidget);

    await tester.tap(find.byTooltip('Remove from queue').first);
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(player.upNext.map((t) => t.title), <String>['Gamma', 'Delta']);
    expect(find.text('Beta'), findsNothing);
    expect(find.text('3 tracks in the queue'), findsOneWidget);
    expect(player.currentTrack?.title, 'Alpha');

    // Removing the last upcoming entry leaves the current track alone.
    await tester.tap(find.byTooltip('Remove from queue').first);
    await tester.pump();
    await tester.tap(find.byTooltip('Remove from queue').first);
    await tester.pump();
    expect(player.upNext, isEmpty);
    expect(find.text('The queue has ended.'), findsOneWidget);
    expect(find.byTooltip('Remove from queue'), findsNothing);
  });

  testWidgets('dragging an upcoming entry reorders the queue', (tester) async {
    final player = await _playerWithFourTracks();
    addTearDown(player.dispose);
    await _pumpQueue(tester, player);

    expect(player.upNext.map((t) => t.title), <String>[
      'Beta',
      'Gamma',
      'Delta',
    ]);

    final firstItem = find.byKey(
      const ValueKey<String>('queue-C:/music/beta.mp3-0'),
    );
    expect(firstItem, findsOneWidget);
    final itemHeight = tester.getSize(firstItem).height;
    final handle = find.byTooltip('Drag to reorder').first;
    final gesture = await tester.startGesture(tester.getCenter(handle));
    await tester.pump(const Duration(milliseconds: 40));
    const steps = 10;
    for (var i = 0; i < steps; i++) {
      await gesture.moveBy(Offset(0, itemHeight / steps));
      await tester.pump(const Duration(milliseconds: 25));
    }
    await gesture.up();
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(player.upNext.map((t) => t.title), <String>[
      'Gamma',
      'Beta',
      'Delta',
    ]);
    expect(player.currentTrack?.title, 'Alpha');
  });

  testWidgets('tapping an upcoming entry jumps to it', (tester) async {
    final player = await _playerWithFourTracks();
    addTearDown(player.dispose);
    await _pumpQueue(tester, player);

    await tester.tap(find.text('Gamma'));
    await tester.pump();
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(player.currentTrack?.title, 'Gamma');
    expect(player.upNext.map((t) => t.title), <String>['Delta']);
  });

  testWidgets('queue panel saves the play order as a playlist', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final player = await _playerWithFourTracks();
    addTearDown(player.dispose);
    final playlists = PlaylistController(storage: AppStorage());
    addTearDown(playlists.dispose);
    await playlists.initialize();
    await player.jumpToUpNext(0);
    var closed = 0;
    await _pumpQueue(
      tester,
      player,
      playlists: playlists,
      onClose: () => closed++,
    );

    // A fast double-click creates only one playlist.
    await tester.tap(find.byTooltip('Save as playlist'));
    await tester.tap(find.byTooltip('Save as playlist'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(closed, 1);
    expect(playlists.playlists, hasLength(1));
    expect(playlists.playlists.single.name, 'Queue');
    expect(
      playlists.playlists.single.tracks.map((track) => track.title),
      <String>['Alpha', 'Beta', 'Gamma', 'Delta'],
    );
    expect(find.text('Playlist “Queue” saved with 4 tracks.'), findsOneWidget);
  });

  testWidgets('repeat one hides drag and remove controls with a hint', (
    tester,
  ) async {
    final player = await _playerWithFourTracks();
    addTearDown(player.dispose);
    player.cycleRepeat();
    player.cycleRepeat();
    expect(player.repeatMode, RepeatSetting.one);
    await _pumpQueue(tester, player);

    expect(tester.takeException(), isNull);
    expect(find.textContaining('Repeat track is on.'), findsOneWidget);
    expect(find.byTooltip('Drag to reorder'), findsNothing);
    expect(find.byTooltip('Remove from queue'), findsNothing);
    expect(find.text('Alpha'), findsOneWidget);
    expect(find.text('Beta'), findsNothing);
  });
}
