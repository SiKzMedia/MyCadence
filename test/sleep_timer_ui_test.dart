import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:rille/core/app_theme.dart';
import 'package:rille/models/track.dart';
import 'package:rille/state/library_controller.dart';
import 'package:rille/state/player_controller.dart';
import 'package:rille/ui/widgets/now_playing_view.dart';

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
  expect(find.text('Wiedergabe automatisch stoppen.'), findsOneWidget);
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
    expect(player.takeNotice(), 'Sleep-Timer: Wiedergabe gestoppt.');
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
      'Sleep-Timer: Wiedergabe nach diesem Titel gestoppt.',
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
    expect(find.text('Sleep-Timer'), findsOneWidget);
    expect(find.byIcon(Icons.bedtime_outlined), findsOneWidget);

    // 15 minutes.
    await _openDialog(tester, 'Sleep-Timer');
    expect(find.text('Kein Sleep-Timer aktiv.'), findsOneWidget);
    await _tapOption(tester, '15 Minuten');
    expect(player.sleepTimerEndsAt, isNotNull);
    expect(player.sleepAtTrackEnd, isFalse);
    expect(find.text('Wiedergabe automatisch stoppen.'), findsNothing);
    expect(find.byIcon(Icons.bedtime_rounded), findsOneWidget);

    // Reopen: the running timer is shown, then switch to track end.
    await _openDialog(tester, 'Sleep-Timer');
    expect(find.textContaining('Noch 15 Min.'), findsOneWidget);
    await _tapOption(tester, 'Nach diesem Titel');
    expect(player.sleepAtTrackEnd, isTrue);
    expect(player.sleepTimerEndsAt, isNull);
    expect(find.text('Stopp nach Titel'), findsOneWidget);

    // Reopen again: turning the timer off.
    await _openDialog(tester, 'Stopp nach Titel');
    expect(find.text('Stoppt nach dem aktuellen Titel.'), findsOneWidget);
    await _tapOption(tester, 'Aus');
    expect(player.sleepAtTrackEnd, isFalse);
    expect(player.sleepTimerEndsAt, isNull);
    expect(find.text('Sleep-Timer'), findsOneWidget);
    expect(find.byIcon(Icons.bedtime_outlined), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);
  });
}
