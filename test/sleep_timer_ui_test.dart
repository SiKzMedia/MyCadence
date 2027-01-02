import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:mycadence/core/app_theme.dart';
import 'package:mycadence/models/track.dart';
import 'package:mycadence/state/library_controller.dart';
import 'package:mycadence/state/playback_source_controller.dart';
import 'package:mycadence/state/player_controller.dart';
import 'package:mycadence/ui/widgets/now_playing_view.dart';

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

/// Minimal library stub: Now Playing only asks for the favourite flag.
class _FakeLibrary extends ChangeNotifier implements LibraryController {
  @override
  bool isFavorite(Track track) => false;

  @override
  void toggleFavorite(Track track) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _openDialog(WidgetTester tester, String buttonLabel) async {
  final button = find.text(buttonLabel);
  expect(button, findsOneWidget);
  await tester.ensureVisible(button);
  await tester.pump();
  await tester.tap(button);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  expect(find.text('Stop playback automatically.'), findsOneWidget);
}

Future<void> _tapOption(WidgetTester tester, String label) async {
  await tester.tap(find.text(label));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  test('sleep timer pauses playback and reports a notice', () async {
    final engine = FakePlaybackEngine();
    final player = PlayerController(engine);
    addTearDown(player.dispose);
    await player.ready;
    await player.playTracks(<Track>[_track('Alpha')]);
    expect(player.playing, isTrue);

    player.setSleepTimer(const Duration(milliseconds: 60));
    expect(player.sleepTimerEndsAt, isNotNull);
    expect(player.sleepTimerRemaining, isNotNull);

    await Future<void>.delayed(const Duration(milliseconds: 160));

    expect(player.playing, isFalse);
    expect(player.sleepTimerEndsAt, isNull);
    expect(player.sleepTimerRemaining, isNull);
    expect(engine.calls, contains('pause'));
    expect(player.takeNotice(), 'Sleep timer: playback stopped.');
    expect(player.takeNotice(), isNull);
  });

  test('stop at track end finishes the current track', () async {
    final engine = FakePlaybackEngine();
    final player = PlayerController(engine);
    addTearDown(player.dispose);
    await player.ready;
    await player.playTracks(<Track>[_track('Alpha'), _track('Beta')]);

    player.setSleepAtTrackEnd(true);
    expect(player.sleepAtTrackEnd, isTrue);

    engine.emitCompleted();
    await Future<void>.delayed(Duration.zero);

    expect(player.currentTrack?.title, 'Alpha');
    expect(player.playing, isFalse);
    expect(player.sleepAtTrackEnd, isFalse);
    expect(
      player.takeNotice(),
      'Sleep timer: playback stopped after this track.',
    );
  });

  testWidgets('sleep timer dialog sets and clears timers from Now Playing', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final engine = FakePlaybackEngine();
    final player = PlayerController(engine);
    addTearDown(player.dispose);
    await player.ready;
    await player.playTracks(<Track>[_track('Alpha')]);

    await tester.pumpWidget(
      MultiProvider(
        providers: <ChangeNotifierProvider<dynamic>>[
          ChangeNotifierProvider<PlayerController>.value(value: player),
          ChangeNotifierProvider<LibraryController>.value(
            value: _FakeLibrary(),
          ),
          ChangeNotifierProvider<PlaybackSourceController>(
            create: (_) => PlaybackSourceController(),
          ),
        ],
        child: MaterialApp(
          theme: buildAppTheme(),
          home: const NowPlayingView(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
    expect(find.text('Sleep timer'), findsOneWidget);
    expect(find.byIcon(Icons.bedtime_outlined), findsOneWidget);

    // 15 minutes.
    await _openDialog(tester, 'Sleep timer');
    expect(find.text('No sleep timer active.'), findsOneWidget);
    expect(find.text('5 minutes'), findsOneWidget);
    expect(find.text('10 minutes'), findsOneWidget);
    expect(
      find.text('Timed options fade out gently over the last 10 seconds.'),
      findsOneWidget,
    );
    await _tapOption(tester, '15 minutes');
    expect(player.sleepTimerEndsAt, isNotNull);
    expect(player.sleepAtTrackEnd, isFalse);
    expect(find.text('Stop playback automatically.'), findsNothing);
    expect(find.byIcon(Icons.bedtime_rounded), findsOneWidget);

    // Reopen: the running timer is shown, then switch to track end.
    await _openDialog(tester, 'Sleep timer');
    expect(find.textContaining('15 min left.'), findsOneWidget);
    await _tapOption(tester, 'After this track');
    expect(player.sleepAtTrackEnd, isTrue);
    expect(player.sleepTimerEndsAt, isNull);
    expect(find.text('Stop after track'), findsOneWidget);

    // Reopen again: turning the timer off.
    await _openDialog(tester, 'Stop after track');
    expect(find.text('Stops after the current track.'), findsOneWidget);
    await _tapOption(tester, 'Off');
    expect(player.sleepAtTrackEnd, isFalse);
    expect(player.sleepTimerEndsAt, isNull);
    expect(find.text('Sleep timer'), findsOneWidget);
    expect(find.byIcon(Icons.bedtime_outlined), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);
  });
}
