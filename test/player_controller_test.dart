import 'dart:async';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:mycadence/models/playback_session.dart';
import 'package:mycadence/models/track.dart';
import 'package:mycadence/services/app_storage.dart';
import 'package:mycadence/services/youtube_service.dart';
import 'package:mycadence/state/player_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_playback_engine.dart';

Track _track(
  String title, {
  String artist = 'Artist',
  String? album = 'Album',
  int durationSeconds = 120,
}) {
  return Track(
    path: 'C:/music/${title.toLowerCase().replaceAll(' ', '_')}.mp3',
    title: title,
    artist: artist,
    albumTag: album,
    albumArtistTag: album == null ? null : artist,
    coverPath: null,
    duration: Duration(seconds: durationSeconds),
    year: 2024,
    trackNumber: null,
    discNumber: null,
    genre: null,
    sizeBytes: 1024,
    modifiedAt: DateTime(2024, 1, 1),
    rootFolder: 'C:/music',
  );
}

Track _youtubeTrack(String id, String title) {
  return Track(
    path: 'youtube:$id',
    title: title,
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
    youtubeId: id,
    imageUrl: 'https://i.ytimg.com/vi/$id/hqdefault.jpg',
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakePlaybackEngine engine;
  late PlayerController player;
  late List<String> started;

  setUp(() {
    engine = FakePlaybackEngine();
    started = <String>[];
    player = PlayerController(
      engine,
      onTrackStarted: (track) => started.add(track.title),
      random: Random(7),
    );
  });

  tearDown(() async {
    player.dispose();
    await pumpEventQueue();
  });

  test('playTracks opens the first track and manual next wraps', () async {
    final a = _track('A');
    final b = _track('B');
    final c = _track('C');

    await player.playTracks(<Track>[a, b, c]);

    expect(player.queue, hasLength(3));
    expect(player.currentTrack?.title, 'A');
    expect(player.playing, isTrue);
    expect(engine.openedPath, a.path);
    expect(started, <String>['A']);

    await player.next();
    expect(player.currentTrack?.title, 'B');
    await player.next();
    expect(player.currentTrack?.title, 'C');
    expect(player.upNext, isEmpty);
    await player.next();
    expect(player.currentTrack?.title, 'A');
    expect(player.upNext.map((t) => t.title), <String>['B', 'C']);
  });

  test('togglePlay pauses and resumes through the engine', () async {
    await player.playTracks(<Track>[_track('A')]);

    await player.togglePlay();
    expect(player.playing, isFalse);
    expect(engine.calls.last, 'playOrPause');

    await player.togglePlay();
    expect(player.playing, isTrue);
    expect(engine.calls.last, 'playOrPause');
  });

  test(
    'previous restarts a running track and steps back near the start',
    () async {
      await player.playTracks(<Track>[_track('A'), _track('B')]);
      await player.next();
      expect(player.currentTrack?.title, 'B');

      engine.emitPosition(const Duration(seconds: 12));
      expect(player.position, const Duration(seconds: 12));
      await player.previous();
      expect(player.currentTrack?.title, 'B');
      expect(engine.seeks.last, Duration.zero);

      engine.emitPosition(const Duration(seconds: 1));
      await player.previous();
      expect(player.currentTrack?.title, 'A');
    },
  );

  test(
    'seek clamps to the track length and rejects negative targets',
    () async {
      await player.playTracks(<Track>[_track('A', durationSeconds: 90)]);

      await player.seek(const Duration(minutes: 10));
      expect(player.position, const Duration(seconds: 90));
      expect(engine.seeks.last, const Duration(seconds: 90));

      await player.seek(const Duration(seconds: -5));
      expect(player.position, Duration.zero);
      expect(engine.seeks.last, Duration.zero);
    },
  );

  test('completion advances, stops at the end and honours repeat', () async {
    final a = _track('A');
    final b = _track('B');
    await player.playTracks(<Track>[a, b]);

    engine.emitCompleted();
    await pumpEventQueue();
    expect(player.currentTrack?.title, 'B');
    expect(player.playing, isTrue);

    engine.emitCompleted();
    await pumpEventQueue();
    expect(player.currentTrack?.title, 'B');
    expect(player.playing, isFalse);
    expect(player.position, b.duration);

    player.cycleRepeat();
    expect(player.repeatMode, RepeatSetting.all);
    engine.emitCompleted();
    await pumpEventQueue();
    expect(player.currentTrack?.title, 'A');
    expect(player.playing, isTrue);

    player.cycleRepeat();
    expect(player.repeatMode, RepeatSetting.one);
    await player.next();
    engine.calls.clear();
    engine.emitCompleted();
    await pumpEventQueue();
    expect(player.currentTrack?.title, 'B');
    expect(engine.calls, containsAll(<String>['seek', 'play']));
    expect(player.playing, isTrue);

    player.cycleRepeat();
    expect(player.repeatMode, RepeatSetting.off);
  });

  test('repeat all wraps from the last track to the first', () async {
    final a = _track('A');
    final b = _track('B');
    player.cycleRepeat();
    await player.playTracks(<Track>[a, b], startIndex: 1);

    engine.emitCompleted();
    await pumpEventQueue();
    expect(player.currentTrack?.title, 'A');
    expect(player.playing, isTrue);
  });

  test('upNext follows the repeat mode and wraps with repeat all', () async {
    final a = _track('A');
    final b = _track('B');
    final c = _track('C');
    await player.playTracks(<Track>[a, b, c], startIndex: 2);
    expect(player.upNext, isEmpty);

    player.cycleRepeat();
    expect(player.repeatMode, RepeatSetting.all);
    expect(player.upNext.map((t) => t.title), <String>['A', 'B']);

    player.cycleRepeat();
    expect(player.repeatMode, RepeatSetting.one);
    expect(player.upNext.map((t) => t.title), <String>['C']);

    player.cycleRepeat();
    expect(player.repeatMode, RepeatSetting.off);
    expect(player.upNext, isEmpty);

    await player.playTracks(<Track>[a]);
    player.cycleRepeat();
    expect(player.upNext.map((t) => t.title), <String>['A']);
  });

  test(
    'shuffle keeps the chosen start and jumpToQueueIndex follows the order',
    () async {
      final c = _track('C');
      final a = _track('A');
      final b = _track('B');
      final d = _track('D');

      await player.playTracks(
        <Track>[a, b, c, d],
        startIndex: 1,
        shuffle: true,
      );

      expect(player.shuffle, isTrue);
      expect(player.currentTrack?.title, 'B');
      expect(player.upNext.map((t) => t.title).toSet(), <String>{
        'A',
        'C',
        'D',
      });
      expect(player.upNext.map((t) => t.title), isNot(contains('B')));

      await player.jumpToQueueIndex(3);
      expect(player.currentTrack?.title, 'D');

      player.toggleShuffle();
      expect(player.shuffle, isFalse);
      expect(player.currentTrack?.title, 'D');
      expect(player.upNext, isEmpty);
    },
  );

  group('addToQueue', () {
    test('puts every new track on top and plays them next', () async {
      final a = _track('A');
      final b = _track('B');
      final c = _track('C');
      final d = _track('D');
      final e = _track('E');
      await player.playTracks(<Track>[a, b, c]);

      expect(player.addToQueue(d), AddToQueueResult.added);
      expect(player.upNext.map((t) => t.title), <String>['D', 'B', 'C']);
      expect(player.addToQueue(e), AddToQueueResult.added);
      expect(player.upNext.map((t) => t.title), <String>['E', 'D', 'B', 'C']);

      // Adding never interrupts the current track.
      expect(player.currentTrack?.title, 'A');
      expect(player.playing, isTrue);
      expect(
        engine.calls.where((call) => call.startsWith('open')),
        hasLength(1),
      );
      expect(started, <String>['A']);

      await player.next();
      expect(player.currentTrack?.title, 'E');
      await player.next();
      expect(player.currentTrack?.title, 'D');
      await player.next();
      expect(player.currentTrack?.title, 'B');
      await player.next();
      expect(player.currentTrack?.title, 'C');
      expect(started, <String>['A', 'E', 'D', 'B', 'C']);
    });

    test(
      'moves waiting tracks to the top instead of duplicating them',
      () async {
        final a = _track('A');
        final b = _track('B');
        final c = _track('C');
        await player.playTracks(<Track>[a, b, c]);

        expect(player.addToQueue(c), AddToQueueResult.movedToTop);
        expect(player.queue, hasLength(3));
        expect(player.upNext.map((t) => t.title), <String>['C', 'B']);

        expect(player.addToQueue(b), AddToQueueResult.movedToTop);
        expect(player.queue, hasLength(3));
        expect(player.upNext.map((t) => t.title), <String>['B', 'C']);

        expect(player.addToQueue(a), AddToQueueResult.alreadyCurrent);
        expect(player.queue, hasLength(3));
        expect(player.upNext.map((t) => t.title), <String>['B', 'C']);
        expect(player.currentTrack?.title, 'A');
        expect(player.playing, isTrue);
      },
    );

    test(
      'keeps queued tracks next with shuffle and when shuffle turns off',
      () async {
        final a = _track('A');
        final b = _track('B');
        final c = _track('C');
        final d = _track('D');
        final e = _track('E');
        await player.playTracks(
          <Track>[a, b, c, d],
          startIndex: 1,
          shuffle: true,
        );

        expect(player.addToQueue(e), AddToQueueResult.added);
        expect(player.upNext.first.title, 'E');
        expect(player.addToQueue(c), AddToQueueResult.movedToTop);
        expect(player.queue, hasLength(5));
        expect(player.upNext.take(2).map((t) => t.title), <String>['C', 'E']);
        expect(player.currentTrack?.title, 'B');
        expect(player.playing, isTrue);

        player.toggleShuffle();
        expect(player.shuffle, isFalse);
        expect(player.currentTrack?.title, 'B');
        expect(player.upNext.first.title, 'C');
        expect(<String>[
          player.currentTrack!.title,
          ...player.upNext.map((t) => t.title),
        ], hasLength(4));
        await player.next();
        expect(player.currentTrack?.title, 'C');
      },
    );

    test('stacks new tracks newest-first while nothing has played', () async {
      final a = _track('A');
      final b = _track('B');
      final c = _track('C');

      expect(player.addToQueue(a), AddToQueueResult.added);
      expect(player.queue.map((t) => t.title), <String>['A']);
      expect(player.currentTrack?.title, 'A');
      expect(player.playing, isFalse);
      expect(player.resumePending, isTrue);
      expect(player.hasResumePosition, isFalse);
      expect(started, isEmpty);
      expect(engine.calls.where((call) => call.startsWith('open')), isEmpty);

      expect(player.addToQueue(a), AddToQueueResult.alreadyCurrent);
      expect(player.addToQueue(b), AddToQueueResult.added);
      expect(player.addToQueue(c), AddToQueueResult.added);
      // The newest addition is the current pending track, the rest follow.
      expect(player.queue.map((t) => t.title), <String>['C', 'B', 'A']);
      expect(player.currentTrack?.title, 'C');
      expect(player.upNext.map((t) => t.title), <String>['B', 'A']);
      expect(player.playing, isFalse);

      // Queuing a waiting track again moves it to the very top.
      expect(player.addToQueue(b), AddToQueueResult.movedToTop);
      expect(player.queue.map((t) => t.title), <String>['B', 'C', 'A']);
      expect(player.currentTrack?.title, 'B');
      expect(player.upNext.map((t) => t.title), <String>['C', 'A']);

      await player.togglePlay();
      expect(engine.openedPath, b.path);
      expect(engine.openedWithPlay, isTrue);
      expect(player.playing, isTrue);
      expect(player.resumePending, isFalse);
      expect(started, <String>['B']);
      await player.next();
      expect(player.currentTrack?.title, 'C');
      await player.next();
      expect(player.currentTrack?.title, 'A');
    });

    test('turns single repeat off so the queued track can play next', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final storage = AppStorage();
      final localEngine = FakePlaybackEngine();
      final local = PlayerController(localEngine, persistence: storage);
      addTearDown(local.dispose);
      await local.ready;
      final a = _track('A');
      final b = _track('B');
      final c = _track('C');
      await local.playTracks(<Track>[a, b]);
      local.cycleRepeat();
      local.cycleRepeat();
      expect(local.repeatMode, RepeatSetting.one);

      local.addToQueue(c);
      expect(local.repeatMode, RepeatSetting.off);
      expect(local.upNext.map((t) => t.title), <String>['C', 'B']);
      await pumpEventQueue();
      expect(await storage.loadRepeatIndex(), 0);
      localEngine.emitCompleted();
      await pumpEventQueue();
      expect(local.currentTrack?.title, 'C');
    });

    test('plays a queued track next after the queue has ended', () async {
      final a = _track('A');
      final b = _track('B');
      await player.playTracks(<Track>[a]);
      engine.emitCompleted();
      await pumpEventQueue();
      expect(player.playing, isFalse);
      expect(player.position, a.duration);

      player.addToQueue(_track('B'));
      expect(player.upNext.map((t) => t.title), <String>['B']);
      await player.togglePlay();
      expect(player.currentTrack?.title, 'B');
      expect(player.playing, isTrue);
      expect(engine.openedPath, b.path);
    });

    test('saves the updated queue order for the next start', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final storage = AppStorage();
      final localEngine = FakePlaybackEngine();
      final first = PlayerController(localEngine, persistence: storage);
      await first.ready;
      await first.playTracks(<Track>[_track('A'), _track('B'), _track('C')]);
      first.addToQueue(_track('D'));
      first.addToQueue(_track('E'));
      await first.flushSession();
      first.dispose();
      await pumpEventQueue();

      final saved = await storage.loadSession();
      expect(saved, isNotNull);
      expect(saved!.queue.map((t) => t.title), <String>[
        'A',
        'E',
        'D',
        'B',
        'C',
      ]);
      expect(saved.order, <int>[0, 1, 2, 3, 4]);
      expect(saved.cursor, 0);

      final second = PlayerController(
        FakePlaybackEngine(),
        persistence: storage,
        trackExists: (_) => true,
      );
      addTearDown(second.dispose);
      await second.ready;
      expect(second.currentTrack?.title, 'A');
      expect(second.upNext.map((t) => t.title), <String>['E', 'D', 'B', 'C']);
    });

    test(
      'keeps the newest-first stack across a restart before playback',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final storage = AppStorage();
        final first = PlayerController(
          FakePlaybackEngine(),
          persistence: storage,
        );
        await first.ready;
        first.addToQueue(_track('A'));
        first.addToQueue(_track('B'));
        await first.flushSession();
        first.dispose();
        await pumpEventQueue();

        final saved = await storage.loadSession();
        expect(saved, isNotNull);
        expect(saved!.queuedOnly, isTrue);
        expect(saved.queue.map((t) => t.title), <String>['B', 'A']);
        expect(saved.order, <int>[0, 1]);
        expect(saved.cursor, 0);

        final second = PlayerController(
          FakePlaybackEngine(),
          persistence: storage,
          trackExists: (_) => true,
        );
        addTearDown(second.dispose);
        await second.ready;
        expect(second.currentTrack?.title, 'B');
        expect(second.upNext.map((t) => t.title), <String>['A']);
        expect(second.playing, isFalse);

        second.addToQueue(_track('C'));
        expect(second.currentTrack?.title, 'C');
        expect(second.upNext.map((t) => t.title), <String>['B', 'A']);
      },
    );

    test('adding while a YouTube track loads keeps it next', () async {
      final gate = Completer<String>();
      final localEngine = FakePlaybackEngine();
      final local = PlayerController(
        localEngine,
        youtubeResolver: (id, {bool refresh = false}) => gate.future,
      );
      addTearDown(local.dispose);
      await local.ready;
      final clip = _youtubeTrack('vid6', 'Clip');
      final next = _track('Danach');

      final opening = local.playTracks(<Track>[clip]);
      expect(local.preparing, isTrue);
      expect(local.addToQueue(next), AddToQueueResult.added);
      expect(local.currentTrack?.title, 'Clip');
      expect(local.upNext.single.title, 'Danach');

      gate.complete('https://audio.example/vid6');
      await opening;
      expect(local.preparing, isFalse);
      expect(local.playing, isTrue);
      expect(local.currentTrack?.title, 'Clip');
      expect(local.upNext.single.title, 'Danach');
      expect(localEngine.openedUrls.single.url, 'https://audio.example/vid6');

      await local.next();
      expect(local.currentTrack?.title, 'Danach');
    });
  });

  test('volume mutes, unmutes and clamps to 0..100 for the engine', () async {
    await player.playTracks(<Track>[_track('A')]);

    player.setVolume(0.4);
    expect(engine.lastVolume, 40);
    expect(player.volume, closeTo(0.4, 0.0001));

    player.toggleMute();
    expect(player.muted, isTrue);
    expect(engine.lastVolume, 0);

    player.toggleMute();
    expect(player.muted, isFalse);
    expect(engine.lastVolume, 40);

    player.setVolume(3);
    expect(player.volume, 1);
    expect(engine.lastVolume, 100);
  });

  test(
    'engine errors stop playback and surface once as an error message',
    () async {
      await player.playTracks(<Track>[_track('A')]);

      engine.emitError('decode failed');
      await pumpEventQueue();

      expect(player.playing, isFalse);
      expect(player.takeError(), isNotNull);
      expect(player.takeError(), isNull);
    },
  );

  test('clearQueue stops the engine and empties the player', () async {
    await player.playTracks(<Track>[_track('A'), _track('B')]);

    await player.clearQueue();

    expect(player.queue, isEmpty);
    expect(player.currentTrack, isNull);
    expect(player.playing, isFalse);
    expect(engine.calls.last, 'stop');
  });

  group('session restore', () {
    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
    });

    test(
      'restores queue and position paused and resumes on first play',
      () async {
        final storage = AppStorage();
        final firstEngine = FakePlaybackEngine();
        final first = PlayerController(firstEngine, persistence: storage);
        await first.ready;
        await first.playTracks(<Track>[_track('A'), _track('B'), _track('C')]);
        await first.next();
        firstEngine.emitPosition(const Duration(seconds: 42));
        await first.flushSession();
        first.dispose();
        await pumpEventQueue();

        final saved = await storage.loadSession();
        expect(saved, isNotNull);
        expect(saved!.cursor, 1);
        expect(saved.position, const Duration(seconds: 42));

        final secondEngine = FakePlaybackEngine();
        final second = PlayerController(
          secondEngine,
          persistence: storage,
          trackExists: (_) => true,
        );
        addTearDown(second.dispose);
        await second.ready;

        expect(second.queue.map((t) => t.title), <String>['A', 'B', 'C']);
        expect(second.currentTrack?.title, 'B');
        expect(second.position, const Duration(seconds: 42));
        expect(second.duration, const Duration(seconds: 120));
        expect(second.playing, isFalse);
        expect(second.resumePending, isTrue);
        expect(second.hasResumePosition, isTrue);
        expect(secondEngine.openedPath, isNull);
        expect(secondEngine.openedUrls, isEmpty);
        expect(
          secondEngine.calls.where((call) => call.startsWith('open')),
          isEmpty,
        );

        secondEngine.emitZeroOnOpen = true;
        secondEngine.emitProgressOnOpen = true;
        await second.togglePlay();
        expect(second.playing, isTrue);
        expect(second.resumePending, isFalse);
        expect(secondEngine.openedPath, _track('B').path);
        expect(secondEngine.openedWithPlay, isTrue);
        expect(secondEngine.seeks.last, const Duration(seconds: 42));
        expect(
          secondEngine.calls,
          containsAllInOrder(<String>['open:b.mp3', 'seek']),
        );
        expect(second.position, const Duration(seconds: 42));

        // The engine briefly reports 0 before the seek lands; keep 0:42.
        secondEngine.emitPosition(Duration.zero);
        expect(second.position, const Duration(seconds: 42));
        secondEngine.emitPosition(const Duration(seconds: 43));
        expect(second.position, const Duration(seconds: 43));

        await second.flushSession();
        final afterResume = await storage.loadSession();
        expect(afterResume!.position, const Duration(seconds: 43));
        expect(afterResume.cursor, 1);
      },
    );

    test('saves position changes while playing after a short delay', () async {
      final storage = AppStorage();
      final localEngine = FakePlaybackEngine();
      final controller = PlayerController(localEngine, persistence: storage);
      addTearDown(controller.dispose);
      await controller.ready;
      await controller.playTracks(<Track>[_track('A')]);
      await pumpEventQueue();
      expect((await storage.loadSession())!.position, Duration.zero);

      localEngine.emitPosition(const Duration(seconds: 17));
      expect((await storage.loadSession())!.position, Duration.zero);
      await Future<void>.delayed(const Duration(milliseconds: 1150));
      await pumpEventQueue();
      expect(
        (await storage.loadSession())!.position,
        const Duration(seconds: 17),
      );
    });

    test(
      'drops missing tracks and keeps the cursor on the same song',
      () async {
        final storage = AppStorage();
        final a = _track('A');
        final b = _track('B');
        final c = _track('C');
        await storage.saveSession(
          PlaybackSession(
            queue: <Track>[a, b, c],
            order: <int>[0, 1, 2],
            cursor: 1,
            position: const Duration(seconds: 42),
          ),
        );
        final localEngine = FakePlaybackEngine();
        final controller = PlayerController(
          localEngine,
          persistence: storage,
          trackExists: (track) => track.title != 'A',
        );
        addTearDown(controller.dispose);
        await controller.ready;

        expect(controller.queue.map((t) => t.title), <String>['B', 'C']);
        expect(controller.currentTrack?.title, 'B');
        expect(controller.position, const Duration(seconds: 42));
        expect(controller.upNext.map((t) => t.title), <String>['C']);
        expect(controller.resumePending, isTrue);

        localEngine.emitProgressOnOpen = true;
        await controller.togglePlay();
        expect(localEngine.openedPath, b.path);
        expect(localEngine.seeks.last, const Duration(seconds: 42));
        expect(controller.position, const Duration(seconds: 42));
      },
    );

    test('resets the position when the saved current track is gone', () async {
      final storage = AppStorage();
      await storage.saveSession(
        PlaybackSession(
          queue: <Track>[_track('A'), _track('B'), _track('C')],
          order: <int>[0, 1, 2],
          cursor: 1,
          position: const Duration(seconds: 42),
        ),
      );
      final controller = PlayerController(
        FakePlaybackEngine(),
        persistence: storage,
        trackExists: (track) => track.title != 'B',
      );
      addTearDown(controller.dispose);
      await controller.ready;

      expect(controller.queue.map((t) => t.title), <String>['A', 'C']);
      expect(controller.currentTrack?.title, 'A');
      expect(controller.position, Duration.zero);
      expect(controller.resumePending, isTrue);
    });

    test(
      'restores a shuffled order and ignores a session with no tracks',
      () async {
        final storage = AppStorage();
        final a = _track('A');
        final b = _track('B');
        final c = _track('C');
        await storage.saveSession(
          PlaybackSession(
            queue: <Track>[a, b, c],
            order: <int>[2, 0, 1],
            cursor: 1,
            position: Duration.zero,
          ),
        );
        final shuffledEngine = FakePlaybackEngine();
        final shuffled = PlayerController(
          shuffledEngine,
          persistence: storage,
          trackExists: (_) => true,
        );
        addTearDown(shuffled.dispose);
        await shuffled.ready;
        expect(shuffled.currentTrack?.title, 'A');
        expect(shuffled.upNext.map((t) => t.title), <String>['B']);

        final missingEngine = FakePlaybackEngine();
        final missing = PlayerController(
          missingEngine,
          persistence: storage,
          trackExists: (_) => false,
        );
        addTearDown(missing.dispose);
        await missing.ready;
        expect(missing.queue, isEmpty);
        expect(missing.currentTrack, isNull);
        expect(missing.resumePending, isFalse);
        expect(missingEngine.calls.where((c) => c.startsWith('open')), isEmpty);
      },
    );

    test('restores volume, shuffle and repeat from preferences', () async {
      final storage = AppStorage();
      await storage.saveVolume(0.3);
      await storage.saveShuffle(true);
      await storage.saveRepeatIndex(2);
      final localEngine = FakePlaybackEngine();
      final controller = PlayerController(localEngine, persistence: storage);
      addTearDown(controller.dispose);
      await controller.ready;

      expect(controller.volume, closeTo(0.3, 0.0001));
      expect(controller.shuffle, isTrue);
      expect(controller.repeatMode, RepeatSetting.one);
      expect(localEngine.lastVolume, 30);
    });

    test('clearQueue removes the stored session', () async {
      final storage = AppStorage();
      final controller = PlayerController(
        FakePlaybackEngine(),
        persistence: storage,
      );
      addTearDown(controller.dispose);
      await controller.ready;
      await controller.playTracks(<Track>[_track('A')]);
      await pumpEventQueue();
      expect(await storage.loadSession(), isNotNull);

      await controller.clearQueue();
      await pumpEventQueue();
      expect(await storage.loadSession(), isNull);
    });
  });

  group('YouTube playback', () {
    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
    });

    test('resolves a fresh YouTube track and opens its audio URL', () async {
      final resolved = <String>[];
      final localEngine = FakePlaybackEngine();
      final local = PlayerController(
        localEngine,
        youtubeResolver: (id, {bool refresh = false}) async {
          resolved.add(id);
          return 'https://audio.example/$id';
        },
        onTrackStarted: (_) {},
      );
      addTearDown(local.dispose);
      await local.ready;

      final track = _youtubeTrack('vid1', 'Clip');
      final opening = local.playTracks(<Track>[track]);
      expect(local.preparing, isTrue);
      await opening;

      expect(resolved, <String>['vid1']);
      expect(local.currentTrack, track);
      expect(local.preparing, isFalse);
      expect(local.playing, isTrue);
      expect(localEngine.openedUrls, hasLength(1));
      expect(localEngine.openedUrls.single.url, 'https://audio.example/vid1');
      expect(localEngine.openedUrls.single.play, isTrue);
      expect(localEngine.openedPath, isNull);
    });

    test('surfaces a resolver error and does not open the engine', () async {
      final localEngine = FakePlaybackEngine();
      final local = PlayerController(
        localEngine,
        youtubeResolver: (_, {bool refresh = false}) async =>
            throw const YoutubeException('YouTube verlangt eine Anmeldung.'),
      );
      addTearDown(local.dispose);
      await local.ready;

      await local.playTracks(<Track>[_youtubeTrack('vid2', 'Gesperrt')]);

      expect(local.playing, isFalse);
      expect(local.preparing, isFalse);
      expect(localEngine.openedUrls, isEmpty);
      expect(local.currentTrack?.title, 'Gesperrt');
      expect(local.takeError(), 'YouTube verlangt eine Anmeldung.');
      expect(local.takeError(), isNull);
    });

    test('missing resolver reports a friendly error', () async {
      final localEngine = FakePlaybackEngine();
      final local = PlayerController(localEngine);
      addTearDown(local.dispose);
      await local.ready;

      await local.playTracks(<Track>[_youtubeTrack('vid3', 'Ohne Dienst')]);
      expect(local.playing, isFalse);
      expect(localEngine.openedUrls, isEmpty);
      expect(local.takeError(), 'YouTube playback is not set up.');
    });

    test(
      'a restored YouTube session resolves and seeks on first play',
      () async {
        final storage = AppStorage();
        final track = _youtubeTrack('vid4', 'Fortsetzen');
        await storage.saveSession(
          PlaybackSession(
            queue: <Track>[track],
            order: <int>[0],
            cursor: 0,
            position: const Duration(seconds: 30),
          ),
        );
        final resolved = <String>[];
        final localEngine = FakePlaybackEngine();
        final local = PlayerController(
          localEngine,
          persistence: storage,
          trackExists: (_) => true,
          youtubeResolver: (id, {bool refresh = false}) async {
            resolved.add(id);
            return 'https://audio.example/$id';
          },
        );
        addTearDown(local.dispose);
        await local.ready;

        expect(local.currentTrack?.youtubeId, 'vid4');
        expect(local.position, const Duration(seconds: 30));
        expect(local.resumePending, isTrue);
        expect(localEngine.openedUrls, isEmpty);
        expect(resolved, isEmpty);

        localEngine.emitZeroOnOpen = true;
        localEngine.emitProgressOnOpen = true;
        await local.togglePlay();
        expect(resolved, <String>['vid4']);
        expect(localEngine.openedUrls, hasLength(1));
        expect(localEngine.openedUrls.single.url, 'https://audio.example/vid4');
        expect(localEngine.openedUrls.single.play, isTrue);
        expect(localEngine.seeks.last, const Duration(seconds: 30));
        expect(
          localEngine.calls,
          containsAllInOrder(<String>['openUrl', 'seek']),
        );
        expect(local.position, const Duration(seconds: 30));
        expect(local.playing, isTrue);
        expect(local.resumePending, isFalse);
      },
    );

    test(
      'a failed load retries with a fresh URL and records the play once',
      () async {
        final storage = AppStorage();
        final played = <String>[];
        final requests = <({String id, bool refresh})>[];
        var fail = true;
        final localEngine = FakePlaybackEngine();
        final local = PlayerController(
          localEngine,
          persistence: storage,
          onTrackStarted: (track) => played.add(track.title),
          youtubeResolver: (id, {bool refresh = false}) async {
            requests.add((id: id, refresh: refresh));
            if (fail) {
              throw const YoutubeException('Keine Verbindung zu YouTube.');
            }
            return 'https://audio.example/$id';
          },
        );
        addTearDown(local.dispose);
        await local.ready;

        await local.playTracks(<Track>[_youtubeTrack('vid5', 'Nochmal')]);
        expect(local.playing, isFalse);
        expect(local.needsReload, isTrue);
        expect(localEngine.openedUrls, isEmpty);
        expect(played, isEmpty);
        expect(local.takeError(), 'Keine Verbindung zu YouTube.');
        expect(requests, hasLength(1));
        expect(requests.single.refresh, isFalse);

        fail = false;
        await local.togglePlay();
        expect(requests, hasLength(2));
        expect(requests.last.id, 'vid5');
        expect(requests.last.refresh, isTrue);
        expect(local.needsReload, isFalse);
        expect(local.playing, isTrue);
        expect(localEngine.openedUrls.single.url, 'https://audio.example/vid5');
        expect(played, <String>['Nochmal']);
        expect(local.takeError(), isNull);
      },
    );

    test(
      'tapping the same track after an engine error opens it again',
      () async {
        final localEngine = FakePlaybackEngine();
        final local = PlayerController(
          localEngine,
          youtubeResolver: (id, {bool refresh = false}) async =>
              'https://audio.example/$id',
        );
        addTearDown(local.dispose);
        await local.ready;
        final track = _track('A');
        await local.playTracks(<Track>[track]);

        localEngine.emitError('decode failed');
        await pumpEventQueue();
        expect(local.playing, isFalse);
        expect(local.needsReload, isTrue);
        expect(local.takeError(), isNotNull);

        await local.playTrack(track);
        expect(local.needsReload, isFalse);
        expect(local.playing, isTrue);
        expect(
          localEngine.calls.where((call) => call.startsWith('open')).length,
          2,
        );
      },
    );
  });
}
