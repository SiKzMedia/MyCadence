import 'dart:async';

import 'package:mycadence/state/playback_engine.dart';

/// In-memory playback engine for controller and widget tests.
class FakePlaybackEngine implements PlaybackEngine {
  final StreamController<bool> _playing = StreamController<bool>.broadcast(
    sync: true,
  );
  final StreamController<Duration> _position =
      StreamController<Duration>.broadcast(sync: true);
  final StreamController<Duration> _duration =
      StreamController<Duration>.broadcast(sync: true);
  final StreamController<bool> _completed = StreamController<bool>.broadcast(
    sync: true,
  );
  final StreamController<String> _error = StreamController<String>.broadcast(
    sync: true,
  );
  final StreamController<int> _advance = StreamController<int>.broadcast(
    sync: true,
  );

  final List<String> calls = <String>[];
  final List<Duration> seeks = <Duration>[];
  final List<({String url, bool play})> openedUrls =
      <({String url, bool play})>[];
  String? openedPath;
  bool? openedWithPlay;
  double? lastVolume;
  final List<String> audioFilters = <String>[];
  final List<double> speeds = <double>[];
  final List<bool> speedPitchCorrections = <bool>[];
  final List<String> nextTracks = <String>[];
  final List<bool> normalizeVolumeCalls = <bool>[];
  int clearNextCalls = 0;
  String? queuedNext;
  bool failAudioFilter = false;
  bool failSpeed = false;
  bool failNormalizeVolume = false;
  bool _playingState = false;

  /// Simulates engines that report 0:00 as soon as media is opened, before a
  /// pending seek has landed.
  bool emitZeroOnOpen = false;
  bool emitProgressOnOpen = false;
  bool emitSeekPosition = false;

  @override
  Stream<bool> get playingStream => _playing.stream;

  @override
  Stream<Duration> get positionStream => _position.stream;

  @override
  Stream<Duration> get durationStream => _duration.stream;

  @override
  Stream<bool> get completedStream => _completed.stream;

  @override
  Stream<String> get errorStream => _error.stream;

  @override
  Stream<int> get advanceStream => _advance.stream;

  @override
  bool get playing => _playingState;

  @override
  bool get supportsAudioEffects => true;

  @override
  Future<void> open(String path, {bool play = true}) async {
    openedPath = path;
    openedWithPlay = play;
    queuedNext = null;
    calls.add('open:${path.split('/').last}');
    _playingState = play;
    if (emitZeroOnOpen) _position.add(Duration.zero);
    if (emitProgressOnOpen) {
      _position.add(const Duration(milliseconds: 250));
    }
  }

  @override
  Future<void> openUrl(String url, {bool play = true}) async {
    openedUrls.add((url: url, play: play));
    openedWithPlay = play;
    queuedNext = null;
    calls.add('openUrl');
    _playingState = play;
    if (emitZeroOnOpen) _position.add(Duration.zero);
    if (emitProgressOnOpen) {
      _position.add(const Duration(milliseconds: 250));
    }
  }

  @override
  Future<void> play() async {
    calls.add('play');
    _playingState = true;
  }

  @override
  Future<void> pause() async {
    calls.add('pause');
    _playingState = false;
  }

  @override
  Future<void> playOrPause() async {
    calls.add('playOrPause');
    _playingState = !_playingState;
  }

  @override
  Future<void> seek(Duration position) async {
    calls.add('seek');
    seeks.add(position);
    if (emitSeekPosition) _position.add(position);
  }

  @override
  Future<void> stop() async {
    calls.add('stop');
    _playingState = false;
  }

  @override
  Future<void> setVolume(double volume) async {
    calls.add('volume');
    lastVolume = volume;
  }

  @override
  Future<void> setAudioFilter(String filter) async {
    calls.add('audioFilter');
    if (failAudioFilter) throw StateError('filter rejected');
    audioFilters.add(filter);
  }

  @override
  Future<void> setSpeed(double speed, {bool preservePitch = true}) async {
    calls.add('speed');
    if (failSpeed) throw StateError('speed rejected');
    speeds.add(speed);
    speedPitchCorrections.add(preservePitch);
  }

  @override
  Future<void> setNextTrack(String path) async {
    queuedNext = path;
    nextTracks.add(path);
    calls.add('next:${path.split('/').last}');
  }

  @override
  Future<void> clearNextTrack() async {
    queuedNext = null;
    clearNextCalls++;
    calls.add('clearNext');
  }

  @override
  Future<void> setNormalizeVolume(bool enabled) async {
    calls.add('normalize:$enabled');
    if (failNormalizeVolume) throw StateError('normalize rejected');
    normalizeVolumeCalls.add(enabled);
  }

  void emitPosition(Duration position) => _position.add(position);

  void emitDuration(Duration duration) => _duration.add(duration);

  void emitCompleted() => _completed.add(true);

  void emitError(String message) => _error.add(message);

  /// Simulates the engine moving on to its appended next track by itself.
  void emitAdvance([int index = 1]) => _advance.add(index);

  @override
  Future<void> dispose() async {
    await _playing.close();
    await _position.close();
    await _duration.close();
    await _completed.close();
    await _error.close();
    await _advance.close();
  }
}
