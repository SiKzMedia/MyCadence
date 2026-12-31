import 'dart:async';

import 'package:media_kit/media_kit.dart';

import '../core/l10n.dart';
import '../services/error_log.dart';

/// Small audio engine boundary so playback logic can be tested without audio.
abstract class PlaybackEngine {
  Stream<bool> get playingStream;
  Stream<Duration> get positionStream;
  Stream<Duration> get durationStream;
  Stream<bool> get completedStream;
  Stream<String> get errorStream;

  /// Emits when the engine moved on by itself to an appended next track.
  Stream<int> get advanceStream => const Stream<int>.empty();

  /// Whether the engine can apply audio filters and tempo. The embedded
  /// YouTube web player on Android cannot.
  bool get supportsAudioEffects => true;

  bool get playing;
  Future<void> open(String path, {bool play = true});

  /// Opens a network stream such as a resolved YouTube audio URL.
  Future<void> openUrl(String url, {bool play = true});
  Future<void> play();
  Future<void> pause();
  Future<void> playOrPause();
  Future<void> seek(Duration position);
  Future<void> stop();
  Future<void> setVolume(double volume);

  /// Replaces the active audio filter chain. An empty string clears it.
  Future<void> setAudioFilter(String filter);

  /// Sets the playback speed. With [preservePitch] the engine changes only
  /// the tempo and keeps the pitch. Without it the engine resamples pitch and
  /// tempo together; the audio filter chain brings the tempo back.
  Future<void> setSpeed(double speed, {bool preservePitch = true}) async {}

  /// Appends [path] as the next title so the engine can play it without a gap.
  Future<void> setNextTrack(String path) async {}

  /// Removes a previously appended next title.
  Future<void> clearNextTrack() async {}

  /// Turns loudness matching (ReplayGain) on or off.
  Future<void> setNormalizeVolume(bool enabled) async {}

  Future<void> dispose();
}

/// media_kit implementation backed by libmpv.
class MediaKitPlaybackEngine implements PlaybackEngine {
  MediaKitPlaybackEngine() : _player = Player() {
    _playlistSubscription = _player.stream.playlist.listen(_onPlaylistChanged);
  }

  final Player _player;
  late final StreamSubscription<Playlist> _playlistSubscription;
  final StreamController<int> _advance = StreamController<int>.broadcast();

  /// Serializes playlist edits so they never interleave.
  Future<void> _playlistWrites = Future<void>.value();
  bool _hasAppendedNext = false;
  int _lastPlaylistIndex = 0;

  @override
  Stream<bool> get playingStream => _player.stream.playing;

  @override
  Stream<Duration> get positionStream => _player.stream.position;

  @override
  Stream<Duration> get durationStream => _player.stream.duration;

  @override
  Stream<bool> get completedStream => _player.stream.completed;

  @override
  Stream<String> get errorStream => _player.stream.error;

  @override
  Stream<int> get advanceStream => _advance.stream;

  @override
  bool get playing => _player.state.playing;

  @override
  bool get supportsAudioEffects => true;

  void _onPlaylistChanged(Playlist playlist) {
    final previous = _lastPlaylistIndex;
    _lastPlaylistIndex = playlist.index;
    if (_hasAppendedNext && playlist.index > previous) {
      _hasAppendedNext = false;
      if (!_advance.isClosed) _advance.add(playlist.index);
    }
  }

  @override
  Future<void> open(String path, {bool play = true}) {
    return _openMedia(Media(Uri.file(path).toString()), play: play);
  }

  @override
  Future<void> openUrl(String url, {bool play = true}) {
    return _openMedia(Media(url), play: play);
  }

  Future<void> _openMedia(Media media, {required bool play}) {
    _hasAppendedNext = false;
    _lastPlaylistIndex = 0;
    return _player.open(media, play: play);
  }

  @override
  Future<void> play() => _player.play();

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> playOrPause() => _player.playOrPause();

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> stop() => _player.stop();

  @override
  Future<void> setVolume(double volume) => _player.setVolume(volume);

  @override
  Future<void> setAudioFilter(String filter) async {
    final platform = _player.platform;
    if (platform is NativePlayer) {
      // libmpv applies the FFmpeg filter chain to every following file,
      // including streamed YouTube audio.
      await platform.setProperty('af', filter);
    }
  }

  /// Uses libmpv's own speed control, so seeking, the time display and
  /// gapless playback keep working. Pitch correction is on for tempo-only
  /// changes. A pitch shift turns it off, so speed resamples the pitch, and
  /// the scaletempo filter restores the tempo.
  @override
  Future<void> setSpeed(double speed, {bool preservePitch = true}) async {
    final platform = _player.platform;
    if (platform is NativePlayer) {
      try {
        await platform.setProperty(
          'audio-pitch-correction',
          preservePitch ? 'yes' : 'no',
        );
        await platform.setProperty('speed', speed.toStringAsFixed(4));
      } catch (error) {
        // Older libmpv builds without pitch correction keep the old speed.
        ErrorLog.instance.add(
          ErrorLogCategory.effects,
          tr(
            'Pitch correction or playback speed is not supported by the audio engine.',
            'Tonhöhenkorrektur oder Wiedergabegeschwindigkeit wird von der Audio-Engine nicht unterstützt.',
          ),
          error: error,
        );
      }
    }
  }

  /// Enables libmpv's ReplayGain support: tracks with ReplayGain tags play at
  /// the same loudness, tracks without tags stay unchanged.
  @override
  Future<void> setNormalizeVolume(bool enabled) async {
    final platform = _player.platform;
    if (platform is NativePlayer) {
      try {
        await platform.setProperty('replaygain', enabled ? 'track' : 'no');
      } catch (error) {
        // Older libmpv builds without ReplayGain simply keep the volume.
        ErrorLog.instance.add(
          ErrorLogCategory.audio,
          tr(
            'Loudness matching is not supported by the audio engine.',
            'Die Lautstärkeanpassung wird von der Audio-Engine nicht unterstützt.',
          ),
          error: error,
        );
      }
    }
  }

  Future<void> _writePlaylist(Future<void> Function() action) {
    final next = _playlistWrites
        .then((_) => action())
        .catchError((Object _) {});
    _playlistWrites = next;
    return next;
  }

  /// Removes every playlist entry after the one that is playing now.
  Future<void> _trimAfterCurrent() async {
    for (var guard = 0; guard < 8; guard++) {
      final playlist = _player.state.playlist;
      if (playlist.medias.length <= playlist.index + 1) break;
      await _player.remove(playlist.medias.length - 1);
    }
  }

  @override
  Future<void> clearNextTrack() {
    return _writePlaylist(() async {
      _hasAppendedNext = false;
      await _trimAfterCurrent();
      _lastPlaylistIndex = _player.state.playlist.index;
    });
  }

  @override
  Future<void> setNextTrack(String path) {
    return _writePlaylist(() async {
      _hasAppendedNext = false;
      await _trimAfterCurrent();
      final playlist = _player.state.playlist;
      _lastPlaylistIndex = playlist.index;
      if (playlist.index < 0) return;
      await _player.add(Media(Uri.file(path).toString()));
      _hasAppendedNext = true;
    });
  }

  @override
  Future<void> dispose() async {
    _hasAppendedNext = false;
    await _playlistSubscription.cancel();
    if (!_advance.isClosed) await _advance.close();
    await _player.dispose();
  }
}
