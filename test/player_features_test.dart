import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:mycadence/models/track.dart';
import 'package:mycadence/services/app_storage.dart';
import 'package:mycadence/services/youtube_service.dart';
import 'package:mycadence/state/player_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_playback_engine.dart';

Track _track(String title) {
  return Track(
    path: 'C:/music/${title.toLowerCase()}.mp3',
    title: title,
    artist: 'Artist',
    albumTag: 'Album',
    albumArtistTag: 'Artist',
    coverPath: null,
    duration: const Duration(seconds: 120),
    year: 2024,
    trackNumber: null,
    discNumber: null,
    genre: null,
    sizeBytes: 1024,
    modifiedAt: DateTime(2024, 1, 1),
    rootFolder: 'C:/music',
  );
}

Track _youtube(String id, String title) {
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

List<String> _titles(Iterable<Track> tracks) =>
    tracks.map((track) => track.title).toList();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakePlaybackEngine engine;
  late PlayerController player;

  PlayerController build({
    YoutubeResolver? resolver,
    Duration autoSkipDelay = const Duration(milliseconds: 15),
    Duration sleepFadeDuration = const Duration(seconds: 10),
  }) {
    engine = FakePlaybackEngine();
    player = PlayerController(
      engine,
      youtubeResolver: resolver,
      autoSkipDelay: autoSkipDelay,
      sleepFadeDuration: sleepFadeDuration,
    );
    return player;
  }

  /// Cycles the repeat mode until it reaches [mode].
  void setRepeatMode(RepeatSetting mode) {
    while (player.repeatMode != mode) {
      player.cycleRepeat();
    }
  }

  tearDown(() async {
    player.dispose();
    await pumpEventQueue();
  });

  group('queue editing', () {
    test(
      'removeUpcomingAt drops an upcoming track and keeps the order',
      () async {
        build();
        await player.playTracks(<Track>[
          _track('A'),
          _track('B'),
          _track('C'),
          _track('D'),
        ]);

        player.removeUpcomingAt(1);
        await pumpEventQueue();

        expect(_titles(player.upNext), <String>['B', 'D']);
        expect(player.currentTrack?.title, 'A');
        expect(engine.queuedNext, _track('B').path);
        await player.next();
        await pumpEventQueue();
        expect(player.currentTrack?.title, 'B');
        expect(_titles(player.upNext), <String>['D']);
        expect(engine.queuedNext, _track('D').path);
      },
    );

    test('moveUpcoming reorders by reorderable-list index', () async {
      build();
      await player.playTracks(<Track>[
        _track('A'),
        _track('B'),
        _track('C'),
        _track('D'),
      ]);

      player.moveUpcoming(0, 3);
      expect(_titles(player.upNext), <String>['C', 'D', 'B']);
      expect(engine.queuedNext, _track('C').path);

      player.moveUpcoming(2, 0);
      expect(_titles(player.upNext), <String>['B', 'C', 'D']);
      expect(engine.queuedNext, _track('B').path);

      player.moveUpcoming(0, 1);
      expect(_titles(player.upNext), <String>['B', 'C', 'D']);
    });

    test('playOrder lists the whole queue in its current play order', () async {
      build();
      await player.playTracks(<Track>[
        _track('A'),
        _track('B'),
        _track('C'),
        _track('D'),
      ]);
      await player.jumpToUpNext(1);
      expect(_titles(player.playOrder), <String>['A', 'B', 'C', 'D']);
    });

    test('addTracksToQueue adds a list in order with one update', () async {
      build();
      await player.playTracks(<Track>[_track('X'), _track('Z')]);
      var notifications = 0;
      player.addListener(() => notifications++);
      final queued = player.addTracksToQueue(<Track>[
        _track('A'),
        _track('B'),
        _track('C'),
      ]);
      expect(queued, 3);
      expect(notifications, 1);
      expect(player.queue.map((track) => track.title), <String>[
        'X',
        'A',
        'B',
        'C',
        'Z',
      ]);
      expect(_titles(player.upNext), <String>['A', 'B', 'C', 'Z']);
      expect(_titles(player.playOrder), <String>['X', 'A', 'B', 'C', 'Z']);
      expect(engine.queuedNext, _track('A').path);
    });

    test(
      'addTracksToQueue fills an empty player in order and stays paused',
      () async {
        build();
        final queued = player.addTracksToQueue(<Track>[
          _track('A'),
          _track('B'),
          _track('C'),
        ]);
        expect(queued, 3);
        expect(player.currentTrack?.title, 'A');
        expect(player.playing, isFalse);
        expect(player.queue.map((track) => track.title), <String>[
          'A',
          'B',
          'C',
        ]);
        expect(_titles(player.upNext), <String>['B', 'C']);
      },
    );

    test('addTracksToQueue keeps the listed order with shuffle on', () async {
      build();
      await player.playTracks(<Track>[
        _track('A'),
        _track('B'),
        _track('C'),
        _track('D'),
      ], shuffle: true);
      final queued = player.addTracksToQueue(<Track>[_track('X'), _track('Y')]);
      expect(queued, 2);
      expect(_titles(player.upNext).take(2), <String>['X', 'Y']);
      expect(player.queue, hasLength(6));
      expect(player.playOrder.first.title, 'A');
      expect(player.playOrder, hasLength(6));
    });

    test('addTracksToQueue switches repeat one off', () async {
      build();
      await player.playTracks(<Track>[_track('A'), _track('B')]);
      setRepeatMode(RepeatSetting.one);
      final queued = player.addTracksToQueue(<Track>[_track('C'), _track('D')]);
      expect(queued, 2);
      expect(player.repeatMode, RepeatSetting.off);
      expect(_titles(player.upNext), <String>['C', 'D', 'B']);
    });

    test('jumpToUpNext plays the chosen upcoming track', () async {
      build();
      await player.playTracks(<Track>[
        _track('A'),
        _track('B'),
        _track('C'),
        _track('D'),
      ]);

      await player.jumpToUpNext(1);

      expect(player.currentTrack?.title, 'C');
      expect(_titles(player.upNext), <String>['D']);
      expect(engine.openedPath, _track('C').path);
      expect(engine.queuedNext, _track('D').path);
    });

    test('repeat all lets the upcoming list wrap and be edited', () async {
      build();
      await player.playTracks(<Track>[_track('A'), _track('B'), _track('C')]);
      setRepeatMode(RepeatSetting.all);
      await player.next();
      expect(player.currentTrack?.title, 'B');
      expect(_titles(player.upNext), <String>['C', 'A']);

      player.removeUpcomingAt(1);
      expect(_titles(player.upNext), <String>['C']);

      player.moveUpcoming(0, 1);
      expect(_titles(player.upNext), <String>['C']);

      await player.jumpToUpNext(0);
      expect(player.currentTrack?.title, 'C');
      expect(_titles(player.upNext), <String>['B']);

      // The wrapped part is still reachable by jumping.
      await player.jumpToUpNext(player.upNext.length - 1);
      expect(player.currentTrack?.title, 'B');
      expect(_titles(player.upNext), <String>['C']);
    });

    test('repeat one shows only the current track and ignores edits', () async {
      build();
      await player.playTracks(<Track>[_track('A'), _track('B')]);
      setRepeatMode(RepeatSetting.one);

      expect(_titles(player.upNext), <String>['A']);
      player.removeUpcomingAt(0);
      player.moveUpcoming(0, 1);
      await player.jumpToUpNext(0);
      expect(player.currentTrack?.title, 'A');
      expect(player.queue, hasLength(2));
    });

    test(
      'removing every upcoming track keeps the current one playing',
      () async {
        build();
        await player.playTracks(<Track>[_track('A'), _track('B')]);

        player.removeUpcomingAt(0);
        expect(player.upNext, isEmpty);
        expect(player.currentTrack?.title, 'A');
        expect(player.queue.map((t) => t.title), <String>['A']);
        expect(engine.queuedNext, isNull);
      },
    );
  });

  group('auto skip', () {
    test('a playback error skips to the next track after the delay', () async {
      build();
      await player.playTracks(<Track>[_track('A'), _track('B')]);

      engine.emitError('decoder failed');
      expect(player.currentTrack?.title, 'A');
      expect(player.playing, isFalse);
      expect(player.takeError(), 'This track could not be played.');

      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(player.currentTrack?.title, 'B');
      expect(player.playing, isTrue);
      expect(engine.openedPath, _track('B').path);
    });

    test('the last track stops on error when nothing follows', () async {
      build();
      await player.playTracks(<Track>[_track('A'), _track('B')]);
      await player.next();

      engine.emitError('decoder failed');
      await Future<void>.delayed(const Duration(milliseconds: 60));

      expect(player.currentTrack?.title, 'B');
      expect(player.playing, isFalse);
    });

    test('manual next cancels a pending skip', () async {
      build(autoSkipDelay: const Duration(milliseconds: 80));
      await player.playTracks(<Track>[_track('A'), _track('B'), _track('C')]);

      engine.emitError('decoder failed');
      await player.next();
      await Future<void>.delayed(const Duration(milliseconds: 140));

      expect(player.currentTrack?.title, 'B');
      expect(player.playing, isTrue);
    });

    test('a queue where every track fails stops after one round', () async {
      build();
      await player.playTracks(<Track>[_track('A'), _track('B')]);
      setRepeatMode(RepeatSetting.all);

      engine.emitError('first');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(player.currentTrack?.title, 'B');

      engine.emitError('second');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(player.currentTrack?.title, 'A');

      engine.emitError('third');
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(player.currentTrack?.title, 'A');
      expect(player.playing, isFalse);
    });

    test('a resolver error skips without asking the resolver twice', () async {
      final calls = <String>[];
      build(
        resolver: (id, {refresh = false}) async {
          calls.add('$id:$refresh');
          throw const YoutubeException('Video gesperrt.');
        },
      );
      await player.playTracks(<Track>[_youtube('one', 'Clip'), _track('B')]);

      expect(calls, <String>['one:false']);
      expect(player.takeError(), 'Video gesperrt.');
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(player.currentTrack?.title, 'B');
      expect(engine.openedPath, _track('B').path);
    });

    test('a YouTube stream error retries once with a fresh URL', () async {
      final calls = <String>[];
      build(
        resolver: (id, {refresh = false}) async {
          calls.add('$id:$refresh');
          return refresh
              ? 'https://fresh.test/audio'
              : 'https://old.test/audio';
        },
      );
      await player.playTracks(<Track>[_youtube('one', 'Clip'), _track('B')]);
      expect(engine.openedUrls.single.url, 'https://old.test/audio');

      engine.emitError('403');
      await pumpEventQueue();

      expect(calls, <String>['one:false', 'one:true']);
      expect(engine.openedUrls, hasLength(2));
      expect(engine.openedUrls.last.url, 'https://fresh.test/audio');
      expect(player.currentTrack?.title, 'Clip');
      expect(player.playing, isTrue);

      // A second error does not retry again; it skips to the next track.
      engine.emitError('403 again');
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(calls, hasLength(2));
      expect(player.currentTrack?.title, 'B');
    });
  });

  group('relative controls', () {
    test('seekBy and adjustVolume step and clamp', () async {
      build();
      await player.playTracks(<Track>[_track('A')]);
      await player.seekBy(const Duration(seconds: 5));
      expect(player.position, const Duration(seconds: 5));
      await player.seekBy(const Duration(seconds: -30));
      expect(player.position, Duration.zero);
      await player.seekBy(const Duration(minutes: 10));
      expect(player.position, const Duration(seconds: 120));

      player.setVolume(0.98);
      player.adjustVolume(0.05);
      expect(player.volume, 1.0);
      player.adjustVolume(-0.05);
      expect(player.volume, 0.95);
    });
  });

  group('sleep timer', () {
    test('a running timer pauses playback and leaves a notice', () async {
      build();
      await player.playTracks(<Track>[_track('A'), _track('B')]);
      expect(player.sleepTimerRemaining, isNull);

      player.setSleepTimer(const Duration(milliseconds: 40));
      expect(player.sleepTimerEndsAt, isNotNull);
      expect(player.sleepTimerRemaining, isNotNull);

      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(player.playing, isFalse);
      expect(player.sleepTimerEndsAt, isNull);
      expect(player.takeNotice(), 'Sleep timer: playback stopped.');
      expect(player.takeNotice(), isNull);
      expect(engine.calls, contains('pause'));
    });

    test('setting null or choosing another option cancels the timer', () async {
      build();
      await player.playTracks(<Track>[_track('A')]);

      player.setSleepTimer(const Duration(milliseconds: 60));
      player.setSleepTimer(const Duration(seconds: 30));
      expect(player.sleepTimerRemaining!.inSeconds, inInclusiveRange(28, 30));
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(player.playing, isTrue);

      player.setSleepTimer(null);
      expect(player.sleepTimerEndsAt, isNull);
      expect(player.sleepTimerRemaining, isNull);
    });

    test('a timed sleep timer fades the output before it stops', () async {
      build(sleepFadeDuration: const Duration(milliseconds: 600));
      await player.playTracks(<Track>[_track('A')]);
      player.setVolume(0.8);
      expect(engine.lastVolume, closeTo(80, 0.001));

      player.setSleepTimer(const Duration(milliseconds: 1000));
      await Future<void>.delayed(const Duration(milliseconds: 760));
      expect(player.playing, isTrue);
      expect(engine.lastVolume, lessThan(70));
      expect(engine.lastVolume, greaterThan(0));

      await Future<void>.delayed(const Duration(milliseconds: 400));
      expect(player.playing, isFalse);
      expect(engine.lastVolume, closeTo(80, 0.001));
      expect(player.takeNotice(), 'Sleep timer: playback stopped.');
    });

    test('cancelling the timer during the fade restores the volume', () async {
      build(sleepFadeDuration: const Duration(milliseconds: 600));
      await player.playTracks(<Track>[_track('A')]);
      player.setVolume(0.8);
      player.setSleepTimer(const Duration(milliseconds: 1000));
      await Future<void>.delayed(const Duration(milliseconds: 760));
      expect(engine.lastVolume, lessThan(70));

      player.setSleepTimer(null);
      expect(engine.lastVolume, closeTo(80, 0.001));
      await Future<void>.delayed(const Duration(milliseconds: 400));
      expect(player.playing, isTrue);
      expect(player.takeNotice(), isNull);
    });

    test('sleep at track end stops after the current track', () async {
      build();
      await player.playTracks(<Track>[_track('A'), _track('B')]);
      expect(engine.queuedNext, _track('B').path);

      player.setSleepAtTrackEnd(true);
      expect(player.sleepAtTrackEnd, isTrue);
      expect(engine.queuedNext, isNull);

      engine.emitCompleted();
      await pumpEventQueue();

      expect(player.currentTrack?.title, 'A');
      expect(player.playing, isFalse);
      expect(player.sleepAtTrackEnd, isFalse);
      expect(player.position, player.duration);
      expect(
        player.takeNotice(),
        'Sleep timer: playback stopped after this track.',
      );
    });

    test('turning the option off restores the gapless next track', () async {
      build();
      await player.playTracks(<Track>[_track('A'), _track('B')]);

      player.setSleepAtTrackEnd(true);
      expect(engine.queuedNext, isNull);
      player.setSleepAtTrackEnd(false);
      expect(engine.queuedNext, _track('B').path);
    });
  });

  group('gapless playback', () {
    test(
      'the engine gets the next local track and advances by itself',
      () async {
        build();
        await player.playTracks(<Track>[_track('A'), _track('B'), _track('C')]);
        expect(engine.queuedNext, _track('B').path);

        engine.emitAdvance(1);
        await pumpEventQueue();

        expect(player.currentTrack?.title, 'B');
        expect(_titles(player.upNext), <String>['C']);
        expect(player.playing, isTrue);
        expect(player.position, Duration.zero);
        expect(player.duration, const Duration(seconds: 120));
        expect(engine.queuedNext, _track('C').path);
      },
    );

    test('the last track clears the gapless next entry', () async {
      build();
      await player.playTracks(<Track>[_track('A'), _track('B')]);

      engine.emitAdvance(1);
      await pumpEventQueue();

      expect(player.currentTrack?.title, 'B');
      expect(engine.queuedNext, isNull);
      expect(engine.clearNextCalls, greaterThan(0));

      // Nothing follows, so a late engine advance message is ignored.
      engine.emitAdvance(1);
      await pumpEventQueue();
      expect(player.currentTrack?.title, 'B');
    });

    test('repeat all queues the first track after the last one', () async {
      build();
      await player.playTracks(<Track>[_track('A'), _track('B')]);
      setRepeatMode(RepeatSetting.all);
      await player.next();
      expect(player.currentTrack?.title, 'B');
      expect(engine.queuedNext, _track('A').path);

      engine.emitAdvance(1);
      await pumpEventQueue();

      expect(player.currentTrack?.title, 'A');
      expect(engine.queuedNext, _track('B').path);
    });

    test('repeat one and YouTube tracks do not use gapless playback', () async {
      build(resolver: (id, {refresh = false}) async => 'https://stream.test');
      final youtube = _youtube('yt', 'Clip');
      await player.playTracks(<Track>[_track('A'), youtube]);
      expect(engine.queuedNext, isNull);

      setRepeatMode(RepeatSetting.one);
      expect(engine.queuedNext, isNull);
      setRepeatMode(RepeatSetting.all);
      expect(engine.queuedNext, isNull);

      // After the YouTube entry the local track becomes the gapless next one.
      await player.next();
      expect(player.currentTrack?.title, 'Clip');
      expect(engine.queuedNext, _track('A').path);
    });

    test('queue edits and addToQueue refresh the gapless next entry', () async {
      build();
      await player.playTracks(<Track>[_track('A')]);
      expect(engine.queuedNext, isNull);

      player.addToQueue(_track('B'));
      expect(engine.queuedNext, _track('B').path);

      player.addToQueue(_track('C'));
      expect(engine.queuedNext, _track('C').path);

      player.removeUpcomingAt(0);
      expect(engine.queuedNext, _track('B').path);
    });
  });

  group('ReplayGain', () {
    test('setNormalizeVolume forwards to the engine', () async {
      build();
      await player.setNormalizeVolume(true);
      await player.setNormalizeVolume(false);

      expect(engine.normalizeVolumeCalls, <bool>[true, false]);
    });
  });

  group('restored settings', () {
    test(
      'reloadStoredSettings applies shuffle and volume and keeps the track',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final storage = AppStorage();
        engine = FakePlaybackEngine();
        player = PlayerController(
          engine,
          persistence: storage,
          random: Random(3),
        );
        await player.ready;
        await player.playTracks(<Track>[
          _track('A'),
          _track('B'),
          _track('C'),
          _track('D'),
        ]);
        player.toggleShuffle();
        expect(player.shuffle, isTrue);

        // A restored backup turns shuffle off and changes the volume.
        await storage.saveShuffle(false);
        await storage.saveVolume(0.25);
        await player.reloadStoredSettings();
        await pumpEventQueue();

        expect(player.shuffle, isFalse);
        expect(player.volume, closeTo(0.25, 0.0001));
        expect(engine.lastVolume, closeTo(25, 0.0001));
        expect(player.currentTrack?.title, 'A');
        expect(_titles(player.upNext), <String>['B', 'C', 'D']);
        expect(engine.queuedNext, _track('B').path);
      },
    );
  });
}
