import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mycadence/state/android_youtube_engine.dart';

import 'support/fake_playback_engine.dart';

class _FakeWeb implements YoutubeWebPlayer {
  final StreamController<bool> _playing = StreamController<bool>.broadcast(
    sync: true,
  );
  final StreamController<Duration> _position =
      StreamController<Duration>.broadcast(sync: true);
  final StreamController<Duration> _duration =
      StreamController<Duration>.broadcast(sync: true);
  final StreamController<void> _completed = StreamController<void>.broadcast(
    sync: true,
  );
  final StreamController<String> _error = StreamController<String>.broadcast(
    sync: true,
  );
  final List<String> calls = <String>[];
  double? volume;
  bool _isPlaying = false;

  @override
  Stream<bool> get playingStream => _playing.stream;
  @override
  Stream<Duration> get positionStream => _position.stream;
  @override
  Stream<Duration> get durationStream => _duration.stream;
  @override
  Stream<void> get completedStream => _completed.stream;
  @override
  Stream<String> get errorStream => _error.stream;
  @override
  bool get playing => _isPlaying;

  @override
  Future<void> load(String videoId, {bool play = true}) async {
    calls.add('load:$videoId:$play');
    _isPlaying = play;
  }

  @override
  Future<void> play() async {
    calls.add('play');
    _isPlaying = true;
  }

  @override
  Future<void> pause() async {
    calls.add('pause');
    _isPlaying = false;
  }

  @override
  Future<void> seek(Duration position) async {
    calls.add('seek:${position.inSeconds}');
  }

  @override
  Future<void> stop() async {
    calls.add('stop');
    _isPlaying = false;
  }

  @override
  Future<void> setVolume(double volume) async {
    this.volume = volume;
    calls.add('volume:$volume');
  }

  void emitPlay(bool value) {
    _isPlaying = value;
    _playing.add(value);
  }

  void emitPosition(Duration value) => _position.add(value);
  void emitDuration(Duration value) => _duration.add(value);
  void emitCompleted() => _completed.add(null);
  void emitError(String message) => _error.add(message);

  @override
  Future<void> dispose() async {
    await _playing.close();
    await _position.close();
    await _duration.close();
    await _completed.close();
    await _error.close();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('resolver returns a pseudo URL for the embedded player', () async {
    expect(
      await androidYoutubeResolver('abc123XYZ'),
      'mycadence-youtube:abc123XYZ',
    );
    expect(
      await androidYoutubeResolver('abc123XYZ', refresh: true),
      'mycadence-youtube:abc123XYZ',
    );
  });

  test('routes local files to libmpv and YouTube to the web player', () async {
    final local = FakePlaybackEngine();
    final web = _FakeWeb();
    final engine = AndroidYoutubeEngine(local, web);
    final positions = <int>[];
    final durations = <int>[];
    final errors = <String>[];
    var completed = 0;
    final subs = <StreamSubscription<dynamic>>[
      engine.positionStream.listen((value) => positions.add(value.inSeconds)),
      engine.durationStream.listen((value) => durations.add(value.inSeconds)),
      engine.errorStream.listen(errors.add),
      engine.completedStream.listen((_) => completed++),
    ];

    // Local playback goes through the normal engine and supports effects.
    await engine.open('C:/Musik/a.mp3');
    expect(local.openedPath, 'C:/Musik/a.mp3');
    expect(engine.supportsAudioEffects, isTrue);
    local.emitPosition(const Duration(seconds: 5));
    local.emitDuration(const Duration(minutes: 3));
    await pumpEventQueue();
    expect(positions, <int>[5]);
    expect(durations, <int>[180]);
    expect(web.calls, isEmpty);

    // A pseudo URL switches to the embedded player.
    await engine.openUrl('${kYoutubePseudoUrlPrefix}abc123XYZ');
    expect(web.calls, contains('load:abc123XYZ:true'));
    expect(web.volume, 100.0);
    expect(local.calls, contains('stop'));
    expect(engine.playing, isTrue);
    expect(engine.supportsAudioEffects, isFalse);

    web.emitPosition(const Duration(seconds: 7));
    web.emitDuration(const Duration(minutes: 4));
    local.emitPosition(const Duration(seconds: 99));
    web.emitPlay(false);
    await pumpEventQueue();
    expect(positions, <int>[5, 7]);
    expect(durations, <int>[180, 240]);
    expect(engine.playing, isFalse);

    // Transport and volume commands reach the web player.
    await engine.play();
    expect(web.calls.last, 'play');
    await engine.pause();
    expect(web.calls.last, 'pause');
    web.emitPlay(false);
    await engine.playOrPause();
    expect(web.calls.last, 'play');
    await engine.seek(const Duration(seconds: 30));
    expect(web.calls.last, 'seek:30');
    await engine.setVolume(40);
    expect(web.calls.last, 'volume:40.0');
    expect(web.volume, 40.0);
    expect(local.lastVolume, isNull);

    web.emitCompleted();
    web.emitError('kaputt');
    await pumpEventQueue();
    expect(completed, 1);
    expect(errors, <String>['kaputt']);

    // Back to a local file: the web player stops and local events flow again.
    await engine.open('C:/Musik/b.mp3');
    expect(web.calls.last, 'stop');
    expect(local.openedPath, 'C:/Musik/b.mp3');
    expect(local.lastVolume, 40.0);
    local.emitPosition(const Duration(seconds: 3));
    web.emitPosition(const Duration(seconds: 77));
    await pumpEventQueue();
    expect(positions.last, 3);
    expect(local.openedWithPlay, isTrue);

    // Commands on local tracks stay local.
    await engine.pause();
    expect(local.calls.last, 'pause');
    await engine.seek(const Duration(seconds: 12));
    expect(local.seeks.last, const Duration(seconds: 12));

    for (final sub in subs) {
      await sub.cancel();
    }
    await engine.dispose();
  });
}
