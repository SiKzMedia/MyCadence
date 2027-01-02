import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../core/l10n.dart';
import '../models/equalizer.dart';
import '../models/playback_effects.dart';
import '../models/playback_session.dart';
import '../models/track.dart';
import '../services/app_storage.dart';
import '../services/error_log.dart';
import '../services/youtube_service.dart';
import 'playback_engine.dart';

enum RepeatSetting { off, all, one }

/// Where [PlayerController.addToQueue] placed a track.
enum AddToQueueResult {
  /// The track was inserted at the top of the queue.
  added,

  /// The track was already waiting and moved to the top instead.
  movedToTop,

  /// The track is the current track and already sits at the top.
  alreadyCurrent,
}

/// Resolves a YouTube video id to a playable audio URL.
///
/// Pass `refresh: true` to bypass a cached URL after a playback error.
typedef YoutubeResolver = Future<String> Function(
  String videoId, {
  bool refresh,
});

/// Queue, playback state and controls for the bottom player.
class PlayerController extends ChangeNotifier {
  PlayerController(
    this._engine, {
    AppStorage? persistence,
    this.onTrackStarted,
    Random? random,
    this.youtubeResolver,
    this.autoSkipDelay = const Duration(milliseconds: 700),
    this.sleepFadeDuration = const Duration(seconds: 10),
    bool Function(Track track)? trackExists,
  }) : _storage = persistence,
       _random = random ?? Random(),
       _trackExists = trackExists ?? _defaultTrackExists {
    _subscriptions.addAll(<StreamSubscription<dynamic>>[
      _engine.playingStream.listen(_onPlaying),
      _engine.positionStream.listen(_onPosition),
      _engine.durationStream.listen(_onDuration),
      _engine.completedStream.listen(_onCompleted),
      _engine.errorStream.listen(_onError),
      _engine.advanceStream.listen(_onEngineAdvance),
    ]);
    _initFuture = _restoreState();
  }

  final PlaybackEngine _engine;
  final AppStorage? _storage;
  final ValueChanged<Track>? onTrackStarted;
  final Random _random;
  final YoutubeResolver? youtubeResolver;

  /// Pause before a failed track is skipped to the next one.
  final Duration autoSkipDelay;

  /// Length of the gentle fade-out before a timed sleep timer stops playback.
  final Duration sleepFadeDuration;
  final bool Function(Track track) _trackExists;
  final List<StreamSubscription<dynamic>> _subscriptions =
      <StreamSubscription<dynamic>>[];
  late final Future<void> _initFuture;

  static bool _defaultTrackExists(Track track) =>
      track.isYouTube || File(track.path).existsSync();

  /// Errors from mpv's audio filter or speed options are not track errors.
  static final RegExp _audioEffectError = RegExp(
    r'option af|error parsing option|audio filter|reinitializing filters|'
    r'filter graph|filterchain',
    caseSensitive: false,
  );

  List<Track> _queue = <Track>[];
  List<int> _order = <int>[];
  int _cursor = 0;

  bool _playing = false;
  bool _preparing = false;
  bool _shuffle = false;
  RepeatSetting _repeat = RepeatSetting.off;
  bool _ended = false;
  bool _queuedOnly = false;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  double _volume = 0.85;
  double _volumeBeforeMute = 0.85;
  double _duckFactor = 1.0;
  String? _lastError;
  bool _completionPending = false;
  bool _disposed = false;

  bool _resumePending = false;
  bool _needsReload = false;
  String _audioFilter = '';
  bool _eqEnabled = false;
  List<double> _eqGains = kFlatEqualizerBands;
  double _pitch = 0;
  double _tempo = kDefaultTempo;
  double _engineSpeed = 1.0;
  bool _enginePreservePitch = true;
  Future<void> _effectsWrites = Future<void>.value();
  bool _effectsQueued = false;
  bool _effectsForce = false;
  bool _holdPausedSignal = false;
  bool _userInteracted = false;
  bool _restoreDone = false;
  int _openToken = 0;
  Timer? _sessionTimer;
  DateTime? _resumeGuardUntil;
  Duration _resumeFloor = Duration.zero;
  Completer<void>? _startedSignal;
  String? _lastNotice;
  bool _normalizeVolume = false;
  bool _sleepAtEnd = false;
  DateTime? _sleepEndsAt;
  Timer? _sleepTimer;
  Timer? _sleepFadeTimer;
  double _sleepFade = 1.0;
  Timer? _autoSkipTimer;
  int _autoFailures = 0;
  bool _youtubeRetryUsed = false;

  List<Track> get queue => List<Track>.unmodifiable(_queue);

  /// All queued tracks in their current play order, starting at the top.
  List<Track> get playOrder {
    if (_queue.isEmpty || _order.isEmpty) return const <Track>[];
    return <Track>[for (final index in _order) _queue[index]];
  }

  bool get playing => _playing;

  /// True while a YouTube audio URL is being resolved.
  bool get preparing => _preparing;
  bool get shuffle => _shuffle;
  RepeatSetting get repeatMode => _repeat;
  Duration get position => _position;
  Duration get duration => _duration;
  double get volume => _volume;
  bool get muted => _volume <= 0.001;
  String? get lastError => _lastError;

  /// True when a saved session was restored and the next Play continues at
  /// the saved position.
  bool get resumePending => _resumePending;

  /// True when Play continues the restored track at a saved position.
  bool get hasResumePosition =>
      _resumePending && _position > const Duration(milliseconds: 500);

  /// True when the last open attempt failed and Play reloads the track.
  bool get needsReload => _needsReload;

  /// True when loudness matching (ReplayGain) is switched on.
  bool get normalizeVolume => _normalizeVolume;

  /// Pitch shift in semitones, 0 means the original pitch.
  double get pitchSemitones => _pitch;

  /// Tempo (BPM) factor, 1.0 means the original speed.
  double get tempo => _tempo;

  /// True while pitch or tempo differ from the original sound.
  bool get effectsActive =>
      _pitch.abs() > 0.001 || (_tempo - kDefaultTempo).abs() > 0.001;

  /// False while the Android web player handles a YouTube track: pitch and
  /// BPM cannot reach its audio.
  bool get effectsSupported => _engine.supportsAudioEffects;

  /// End time of the running sleep timer, or null when none is set.
  DateTime? get sleepTimerEndsAt => _sleepEndsAt;

  /// True when playback stops after the current track finishes.
  bool get sleepAtTrackEnd => _sleepAtEnd;

  /// Remaining time of the sleep timer, or null when none is set.
  Duration? get sleepTimerRemaining {
    final ends = _sleepEndsAt;
    if (ends == null) return null;
    final left = ends.difference(DateTime.now());
    return left.isNegative ? Duration.zero : left;
  }

  /// Completes when saved playback settings and the last session are loaded.
  Future<void> get ready => _initFuture;

  int get _currentQueueIndex {
    if (_order.isEmpty) return -1;
    final safeCursor = _cursor.clamp(0, _order.length - 1);
    return _order[safeCursor];
  }

  Track? get currentTrack {
    final index = _currentQueueIndex;
    if (index < 0 || index >= _queue.length) return null;
    return _queue[index];
  }

  double get progress {
    if (_duration <= Duration.zero) return 0;
    final value = _position.inMilliseconds / _duration.inMilliseconds;
    return value.clamp(0.0, 1.0);
  }

  /// Tracks that play after the current one, following the repeat mode.
  List<Track> get upNext {
    if (_queue.isEmpty || _order.isEmpty) return const <Track>[];
    final safeCursor = _cursor.clamp(0, _order.length - 1);
    final current = currentTrack;
    if (_repeat == RepeatSetting.one) {
      return current == null ? const <Track>[] : <Track>[current];
    }
    final upcoming = <int>[
      for (var i = safeCursor + 1; i < _order.length; i++) _order[i],
    ];
    if (_repeat == RepeatSetting.all) {
      for (var i = 0; i < safeCursor; i++) {
        upcoming.add(_order[i]);
      }
      // A one-track queue wraps to itself, so nothing else was added above.
      if (upcoming.isEmpty && current != null) upcoming.add(_order[safeCursor]);
    }
    return upcoming.map((index) => _queue[index]).toList(growable: false);
  }

  Future<void> _restoreState() async {
    await _restoreSettings();
    await _restoreSession();
  }

  Future<void> _restoreSettings() async {
    final storage = _storage;
    if (storage == null) return;
    try {
      final volume = await storage.loadVolume();
      final shuffleValue = await storage.loadShuffle();
      final repeatIndex = await storage.loadRepeatIndex();
      if (_disposed) return;
      if (!_userInteracted) {
        _volume = volume.clamp(0.0, 1.0);
      }
      _volumeBeforeMute = _volume > 0.01 ? _volume : 0.85;
      if (!_userInteracted) {
        _shuffle = shuffleValue;
        _repeat = RepeatSetting.values[repeatIndex.clamp(0, 2)];
      }
      await _engine.setVolume(_outputVolume);
      if (!_disposed) notifyListeners();
    } catch (_) {
      // Defaults stay active when preferences cannot be read.
    }
  }

  /// Reads volume, shuffle and repeat from storage again, for example after
  /// the user restored a backup file.
  Future<void> reloadStoredSettings() async {
    _userInteracted = false;
    await _restoreSettings();
    if (_disposed || _queue.isEmpty) return;
    // A restored backup may carry a different shuffle flag.
    final queueIndex = _currentQueueIndex;
    _buildOrder(anchor: queueIndex < 0 ? 0 : queueIndex);
    _syncGaplessNext();
    notifyListeners();
    unawaited(_saveSessionNow());
  }

  Future<void> _restoreSession() async {
    final storage = _storage;
    if (storage == null || _disposed) {
      _restoreDone = true;
      return;
    }
    try {
      final session = await storage.loadSession();
      if (_disposed || _userInteracted || session == null) return;
      if (session.queue.isEmpty) return;

      // Drop tracks that disappeared; remap the playback order accordingly.
      final indexMap = <int, int>{};
      final queue = <Track>[];
      for (var i = 0; i < session.queue.length; i++) {
        final track = session.queue[i];
        if (!_trackExists(track)) continue;
        indexMap[i] = queue.length;
        queue.add(track);
      }
      if (queue.isEmpty) return;

      final order = <int>[];
      final seen = <int>{};
      if (session.order.isNotEmpty) {
        for (final oldIndex in session.order) {
          final mapped = indexMap[oldIndex];
          if (mapped != null && seen.add(mapped)) order.add(mapped);
        }
      }
      for (var i = 0; i < queue.length; i++) {
        if (seen.add(i)) order.add(i);
      }

      var cursor = 0;
      var currentMissing = false;
      if (session.order.isEmpty) {
        final oldIndex = session.cursor.clamp(0, session.queue.length - 1);
        final mapped = indexMap[oldIndex];
        if (mapped != null) {
          cursor = mapped;
        } else {
          currentMissing = true;
        }
      } else {
        final savedCursor = session.cursor.clamp(0, session.order.length - 1);
        final mappedOldIndex = session.order[savedCursor];
        final newIndex = indexMap[mappedOldIndex];
        final position = newIndex == null ? -1 : order.indexOf(newIndex);
        if (position >= 0) {
          cursor = position;
        } else {
          currentMissing = true;
        }
      }

      final current = queue[order[cursor]];
      var position = currentMissing ? Duration.zero : session.position;
      if (current.duration > Duration.zero && position > current.duration) {
        position = current.duration;
      }

      _queue = queue;
      _order = order;
      _cursor = cursor;
      _position = position;
      _duration = current.duration;
      _playing = false;
      _preparing = false;
      _needsReload = false;
      _resumePending = true;
      _queuedOnly = session.queuedOnly;
      notifyListeners();
    } catch (_) {
      // A broken session only means the player starts empty.
    } finally {
      _restoreDone = true;
      if (!_disposed && _queue.isNotEmpty) _scheduleSessionSave();
    }
  }

  /// Replaces the queue and starts at [startIndex].
  Future<void> playTracks(
    List<Track> tracks, {
    int startIndex = 0,
    bool shuffle = false,
  }) async {
    if (tracks.isEmpty) return;
    _userInteracted = true;
    _cancelAutoSkip();
    _autoFailures = 0;
    _sleepAtEnd = false;
    _queue = List<Track>.of(tracks);
    final safeStart = startIndex.clamp(0, _queue.length - 1);
    if (shuffle && !_shuffle) {
      _shuffle = true;
      unawaited(_storage?.saveShuffle(true));
    }
    _buildOrder(anchor: safeStart);
    await _openCurrent();
  }

  Future<void> playTrack(Track track, {List<Track>? queue}) async {
    if (queue != null && queue.isNotEmpty) {
      final index = queue.indexWhere((item) => item.path == track.path);
      if (index >= 0) {
        await playTracks(queue, startIndex: index);
        return;
      }
    }
    if (currentTrack?.path == track.path) {
      if (_preparing) return;
      if (_needsReload || !_playing || _resumePending) await togglePlay();
      return;
    }
    await playTracks(<Track>[track]);
  }

  void _buildOrder({required int anchor}) {
    if (_queue.isEmpty) {
      _order = <int>[];
      _cursor = 0;
      return;
    }
    final count = _queue.length;
    final safeAnchor = anchor.clamp(0, count - 1);
    if (_shuffle) {
      final rest = <int>[
        for (var i = 0; i < count; i++)
          if (i != safeAnchor) i,
      ]..shuffle(_random);
      _order = <int>[safeAnchor, ...rest];
      _cursor = 0;
    } else {
      _order = List<int>.generate(count, (index) => index);
      _cursor = safeAnchor;
    }
  }

  void _clearResumeGuard() {
    _resumeGuardUntil = null;
    _resumeFloor = Duration.zero;
    _holdPausedSignal = false;
    _signalStarted();
    _startedSignal = null;
  }

  void _signalStarted() {
    final signal = _startedSignal;
    if (signal != null && !signal.isCompleted) signal.complete();
  }

  /// Ignores early engine position reports after a resume until the seek
  /// lands near [startAt], so the restored position never jumps back to 0:00.
  void _armResumeGuard(Duration startAt) {
    _resumeGuardUntil = DateTime.now().add(const Duration(seconds: 12));
    _resumeFloor = startAt;
  }

  /// Opens a track and seeks to [startAt] once the engine is really playing.
  ///
  /// Seeks issued while a stream is still loading are ignored by libmpv, so
  /// the position only gets restored after the first playback ticks arrive.
  Future<void> _openAndResume(
    Future<void> Function() open,
    Duration startAt,
    int token, {
    VoidCallback? onOpened,
  }) async {
    _armResumeGuard(startAt);
    _holdPausedSignal = true;
    final signal = Completer<void>();
    _startedSignal = signal;
    try {
      await open();
      if (_disposed || token != _openToken) return;
      onOpened?.call();
      await signal.future.timeout(const Duration(seconds: 8), onTimeout: () {});
      if (_disposed || token != _openToken || _needsReload) return;
      await _engine.seek(startAt);
    } finally {
      if (identical(_startedSignal, signal)) _startedSignal = null;
      _holdPausedSignal = false;
    }
  }

  Future<void> _openCurrent({
    Duration? resumePosition,
    bool refreshYoutube = false,
  }) async {
    final track = currentTrack;
    if (track == null) return;
    final token = ++_openToken;
    _cancelAutoSkip();
    _clearResumeGuard();
    _resumePending = false;
    _preparing = false;
    _needsReload = false;
    _ended = false;
    _queuedOnly = false;
    _lastError = null;
    if (!refreshYoutube) _youtubeRetryUsed = false;

    var startAt = resumePosition;
    if (startAt != null) {
      if (startAt <= const Duration(milliseconds: 500) ||
          (_duration > Duration.zero &&
              startAt >= _duration - const Duration(milliseconds: 500))) {
        startAt = null;
      }
    }
    _position = startAt ?? Duration.zero;
    _duration = track.duration > Duration.zero ? track.duration : Duration.zero;
    _playing = true;
    notifyListeners();
    unawaited(_saveSessionNow());
    void opened() => onTrackStarted?.call(track);

    var failedMessage = track.isYouTube
        ? tr(
            'This YouTube video could not be played.',
            'Dieses YouTube-Video konnte nicht abgespielt werden.',
          )
        : tr(
            'This track could not be opened.',
            'Dieser Titel konnte nicht geöffnet werden.',
          );
    try {
      if (track.isYouTube) {
        final resolver = youtubeResolver;
        if (resolver == null) {
          _failOpen(
            tr(
              'YouTube playback is not set up.',
              'YouTube-Wiedergabe ist nicht eingerichtet.',
            ),
          );
          return;
        }
        _preparing = true;
        notifyListeners();
        String url;
        try {
          url = await resolver(track.youtubeId!, refresh: refreshYoutube);
        } catch (error) {
          if (_disposed || token != _openToken) return;
          // The resolver was just asked, so a fresh URL would not help here.
          _handleFailure(
            error is YoutubeException
                ? error.message
                : tr(
                    'This YouTube video could not be loaded. '
                        'Check your internet connection.',
                    'Dieses YouTube-Video konnte nicht geladen werden. '
                        'Prüfe deine Internetverbindung.',
                  ),
            error: error is YoutubeException ? (error.detail ?? error) : error,
          );
          return;
        }
        if (_disposed || token != _openToken) return;
        _preparing = false;
        notifyListeners();
        if (startAt != null) {
          await _openAndResume(
            () => _engine.openUrl(url, play: true),
            startAt,
            token,
            onOpened: opened,
          );
        } else {
          await _engine.openUrl(url, play: true);
          if (_disposed || token != _openToken) return;
          opened();
        }
      } else {
        if (startAt != null) {
          await _openAndResume(
            () => _engine.open(track.path, play: true),
            startAt,
            token,
            onOpened: opened,
          );
        } else {
          await _engine.open(track.path, play: true);
          if (_disposed || token != _openToken) return;
          opened();
        }
      }
      if (_disposed || token != _openToken) return;
      await _reassertEffects();
      _syncGaplessNext();
    } catch (error) {
      if (_disposed || token != _openToken) return;
      _holdPausedSignal = false;
      _preparing = false;
      _failOpen(failedMessage, error: error);
    }
  }

  void _failOpen(String message, {Object? error}) {
    _holdPausedSignal = false;
    _signalStarted();
    _handleFailure(message, error: error);
  }

  /// Adds a problem with the current track to the local error log.
  void _logProblem(ErrorLogCategory category, String message, {Object? error}) {
    final track = currentTrack;
    final parts = <String>[message];
    final errorText = error?.toString().trim() ?? '';
    if (errorText.isNotEmpty && errorText != message) parts.add(errorText);
    if (track != null) parts.add('${track.title} (${track.path})');
    ErrorLog.instance.add(category, parts.join(' — '));
  }

  /// Handles a failed open or playback error: reports it once, retries a
  /// YouTube stream once with a fresh URL and skips to the next track when
  /// the queue has one. Stops after every track failed once.
  void _handleFailure(
    String message, {
    bool canRefreshYoutube = false,
    Object? error,
  }) {
    _cancelAutoSkip();
    _preparing = false;
    _needsReload = true;
    _playing = false;
    _lastError = message;
    _logProblem(
      (currentTrack?.isYouTube ?? false)
          ? ErrorLogCategory.youtube
          : ErrorLogCategory.audio,
      message,
      error: error,
    );
    _syncGaplessNext();
    notifyListeners();
    unawaited(_saveSessionNow());
    if (_disposed) return;
    final track = currentTrack;
    if (track == null) return;
    if (track.isYouTube &&
        canRefreshYoutube &&
        !_youtubeRetryUsed &&
        youtubeResolver != null) {
      _youtubeRetryUsed = true;
      unawaited(_openCurrent(refreshYoutube: true));
      return;
    }
    if (!_hasNextForSkip()) return;
    if (_autoFailures >= _order.length) return;
    _autoSkipTimer = Timer(autoSkipDelay, () {
      _autoSkipTimer = null;
      if (_disposed || _preparing) return;
      unawaited(_skipAfterFailure());
    });
  }

  bool _hasNextForSkip() {
    if (_queue.isEmpty || _order.isEmpty) return false;
    if (_cursor + 1 < _order.length) return true;
    return _repeat == RepeatSetting.all && _order.length > 1;
  }

  Future<void> _skipAfterFailure() async {
    if (_disposed || _preparing || _queue.isEmpty) return;
    if (_cursor + 1 < _order.length) {
      _cursor++;
    } else if (_repeat == RepeatSetting.all && _order.length > 1) {
      _cursor = 0;
    } else {
      return;
    }
    _autoFailures++;
    await _openCurrent();
  }

  Future<void> togglePlay() async {
    final track = currentTrack;
    if (track == null || _preparing) return;
    _cancelAutoSkip();
    _autoFailures = 0;
    if (_resumePending) {
      _userInteracted = true;
      await _openCurrent(resumePosition: _position);
      return;
    }
    if (_needsReload) {
      // The engine has no loaded media after an error; open the track again.
      _userInteracted = true;
      _youtubeRetryUsed = false;
      final resumeAt = _position > const Duration(milliseconds: 500)
          ? _position
          : null;
      await _openCurrent(resumePosition: resumeAt, refreshYoutube: true);
      return;
    }
    _userInteracted = true;
    if (!_playing &&
        _duration > Duration.zero &&
        _position >= _duration - const Duration(milliseconds: 500)) {
      // A track queued after the last track finished plays next.
      if (_ended && _cursor + 1 < _order.length) {
        await next();
        return;
      }
      _ended = false;
      _position = Duration.zero;
      notifyListeners();
      unawaited(_saveSessionNow());
      await _engine.seek(Duration.zero);
    }
    _ended = false;
    _playing = !_playing;
    notifyListeners();
    unawaited(_saveSessionNow());
    await _engine.playOrPause();
  }

  Future<void> next({bool auto = false}) async {
    if (_queue.isEmpty) return;
    _userInteracted = true;
    if (!auto) {
      _cancelAutoSkip();
      _autoFailures = 0;
    }
    if (auto && _sleepAtEnd) {
      // Sleep timer: stop after the current track instead of continuing.
      _sleepAtEnd = false;
      _ended = true;
      _resumePending = false;
      _playing = false;
      _position = _duration;
      _lastNotice = tr(
        'Sleep timer: playback stopped after this track.',
        'Sleep-Timer: Wiedergabe nach diesem Titel gestoppt.',
      );
      notifyListeners();
      unawaited(_saveSessionNow());
      return;
    }
    if (auto && _repeat == RepeatSetting.one) {
      await _replayCurrent();
      return;
    }
    if (_cursor + 1 < _order.length) {
      _cursor++;
      await _openCurrent();
      return;
    }
    if ((auto && _repeat == RepeatSetting.all) || !auto) {
      _cursor = 0;
      await _openCurrent();
      return;
    }
    _resumePending = false;
    _ended = true;
    _playing = false;
    _position = _duration;
    notifyListeners();
    unawaited(_saveSessionNow());
  }

  Future<void> previous() async {
    if (_queue.isEmpty) return;
    _userInteracted = true;
    _cancelAutoSkip();
    _autoFailures = 0;
    if (_resumePending) {
      if (_cursor > 0) {
        _cursor--;
        await _openCurrent();
      } else {
        await _openCurrent(resumePosition: Duration.zero);
      }
      return;
    }
    if (_position > const Duration(seconds: 3)) {
      _position = Duration.zero;
      notifyListeners();
      unawaited(_saveSessionNow());
      await _engine.seek(Duration.zero);
      return;
    }
    if (_cursor > 0) {
      _cursor--;
      await _openCurrent();
      return;
    }
    if (_repeat == RepeatSetting.all && _order.length > 1) {
      _cursor = _order.length - 1;
      await _openCurrent();
      return;
    }
    _position = Duration.zero;
    notifyListeners();
    unawaited(_saveSessionNow());
    await _engine.seek(Duration.zero);
  }

  Future<void> _replayCurrent() async {
    _ended = false;
    _position = Duration.zero;
    _playing = true;
    notifyListeners();
    unawaited(_saveSessionNow());
    try {
      await _engine.seek(Duration.zero);
      await _engine.play();
    } catch (error) {
      _playing = false;
      _needsReload = true;
      final message = tr(
        'Playback could not be resumed.',
        'Die Wiedergabe konnte nicht fortgesetzt werden.',
      );
      _lastError = message;
      _logProblem(
        (currentTrack?.isYouTube ?? false)
            ? ErrorLogCategory.youtube
            : ErrorLogCategory.audio,
        message,
        error: error,
      );
      notifyListeners();
    }
  }

  /// Seeks forward or back by [offset], clamped to the current track.
  Future<void> seekBy(Duration offset) => seek(_position + offset);

  Future<void> seek(Duration position) async {
    if (currentTrack == null || _preparing) return;
    var milliseconds = position.inMilliseconds;
    if (milliseconds < 0) milliseconds = 0;
    if (_duration > Duration.zero && milliseconds > _duration.inMilliseconds) {
      milliseconds = _duration.inMilliseconds;
    }
    final target = Duration(milliseconds: milliseconds);
    _position = target;
    _ended = false;
    _userInteracted = true;
    notifyListeners();
    unawaited(_saveSessionNow());
    if (_resumePending) {
      // The engine is loaded on the first Play; the new position is kept.
      return;
    }
    await _engine.seek(target);
  }

  void toggleShuffle() {
    _shuffle = !_shuffle;
    if (_queue.isNotEmpty) {
      final queueIndex = _currentQueueIndex;
      _buildOrder(anchor: queueIndex < 0 ? 0 : queueIndex);
    }
    unawaited(_storage?.saveShuffle(_shuffle));
    _syncGaplessNext();
    notifyListeners();
    unawaited(_saveSessionNow());
  }

  void cycleRepeat() {
    _repeat = switch (_repeat) {
      RepeatSetting.off => RepeatSetting.all,
      RepeatSetting.all => RepeatSetting.one,
      RepeatSetting.one => RepeatSetting.off,
    };
    unawaited(_storage?.saveRepeatIndex(_repeat.index));
    _syncGaplessNext();
    notifyListeners();
  }

  /// Switches loudness matching (ReplayGain) in the engine on or off.
  Future<void> setNormalizeVolume(bool enabled) async {
    _normalizeVolume = enabled;
    try {
      await _engine.setNormalizeVolume(enabled);
    } catch (error) {
      // The engine keeps its previous loudness handling.
      _logProblem(
        ErrorLogCategory.audio,
        tr(
          'Loudness matching could not be changed.',
          'Die Lautstärkeanpassung konnte nicht geändert werden.',
        ),
        error: error,
      );
    }
  }

  /// Stops playback after [duration]; pass null to cancel the timer.
  ///
  /// Timed sleepers fade the output down softly during the last
  /// [sleepFadeDuration] before playback stops and the volume is restored.
  void setSleepTimer(Duration? duration) {
    _cancelSleepTimer();
    if (duration != null && duration > Duration.zero) {
      _sleepEndsAt = DateTime.now().add(duration);
      _sleepTimer = Timer(duration, _onSleepTimerFired);
      final fade = sleepFadeDuration;
      if (fade > Duration.zero && duration > fade) {
        _sleepFadeTimer = Timer(duration - fade, _startSleepFade);
      }
    }
    notifyListeners();
  }

  /// Stops playback when the current track ends.
  void setSleepAtTrackEnd(bool enabled) {
    if (_sleepAtEnd == enabled) return;
    _sleepAtEnd = enabled;
    _syncGaplessNext();
    notifyListeners();
  }

  void _cancelSleepTimer() {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    _sleepFadeTimer?.cancel();
    _sleepFadeTimer = null;
    _sleepEndsAt = null;
    _resetSleepFade();
  }

  void _startSleepFade() {
    _sleepFadeTimer = null;
    if (_disposed || _sleepEndsAt == null) return;
    const step = Duration(milliseconds: 250);
    _sleepFadeTimer = Timer.periodic(step, (timer) {
      final ends = _sleepEndsAt;
      if (_disposed || ends == null) {
        timer.cancel();
        _sleepFadeTimer = null;
        _resetSleepFade();
        return;
      }
      final fadeMs = sleepFadeDuration.inMilliseconds;
      final left = ends.difference(DateTime.now()).inMilliseconds;
      _sleepFade = fadeMs <= 0
          ? 1.0
          : (left / fadeMs).clamp(0.0, 1.0).toDouble();
      _applyEngineVolume();
    });
  }

  void _resetSleepFade() {
    if (_sleepFade == 1.0) return;
    _sleepFade = 1.0;
    if (!_disposed) _applyEngineVolume();
  }

  void _onSleepTimerFired() {
    _sleepTimer = null;
    _sleepFadeTimer?.cancel();
    _sleepFadeTimer = null;
    _sleepEndsAt = null;
    final faded = _sleepFade != 1.0;
    _sleepFade = 1.0;
    if (_disposed) return;
    _cancelAutoSkip();
    final wasPlaying = _playing;
    _playing = false;
    _lastNotice = tr(
      'Sleep timer: playback stopped.',
      'Sleep-Timer: Wiedergabe gestoppt.',
    );
    notifyListeners();
    unawaited(_saveSessionNow());
    if (wasPlaying) {
      // Restore the volume only after the engine has paused, so the fade never
      // jumps back up while sound is still audible.
      unawaited(
        _pauseEngineQuietly().whenComplete(() {
          if (!_disposed && faded) _applyEngineVolume();
        }),
      );
    } else if (faded) {
      _applyEngineVolume();
    }
  }

  Future<void> _pauseEngineQuietly() async {
    try {
      await _engine.pause();
    } catch (_) {
      // Nothing to pause.
    }
  }

  double get _outputVolume => _volume * _duckFactor * _sleepFade * 100;

  void _applyEngineVolume() {
    unawaited(_engine.setVolume(_outputVolume));
  }

  void setVolume(double value) {
    final next = value.clamp(0.0, 1.0);
    if (next > 0.001) _volumeBeforeMute = next;
    _volume = next;
    notifyListeners();
    _applyEngineVolume();
    unawaited(_storage?.saveVolume(_volume));
  }

  /// Changes the playback volume by [delta] (from -1 to 1), clamped to 0..1.
  void adjustVolume(double delta) {
    final next = ((_volume + delta).clamp(0.0, 1.0) * 100).round() / 100;
    setVolume(next);
  }

  /// Turns the output down to a quarter while another app needs the audio
  /// (for example navigation prompts or a short system sound). The volume
  /// setting itself stays unchanged.
  void duck() {
    if (_duckFactor == 0.25) return;
    _duckFactor = 0.25;
    _applyEngineVolume();
  }

  /// Restores the normal output level after [duck].
  void unduck() {
    if (_duckFactor == 1.0) return;
    _duckFactor = 1.0;
    _applyEngineVolume();
  }

  void toggleMute() {
    if (_volume > 0.001) {
      _volumeBeforeMute = _volume;
      setVolume(0);
    } else {
      setVolume(_volumeBeforeMute > 0.01 ? _volumeBeforeMute : 0.85);
    }
  }

  /// Applies or clears the playback equalizer. Failures are ignored so a
  /// missing filter in the engine never blocks playback.
  Future<void> setEqualizer({
    required bool enabled,
    required List<double> gains,
  }) {
    _eqEnabled = enabled;
    _eqGains = List<double>.unmodifiable(gains);
    return _applyEffects();
  }

  /// Shifts the pitch by [value] semitones while playing.
  Future<void> setPitch(double value) async {
    final next = value.isFinite
        ? value.clamp(kMinPitchSemitones, kMaxPitchSemitones).toDouble()
        : 0.0;
    if ((next - _pitch).abs() < 0.001) return;
    _pitch = next;
    if (!_disposed) notifyListeners();
    await _applyEffects();
  }

  /// Changes the tempo (BPM) without changing the pitch.
  Future<void> setTempo(double value) async {
    final next = clampTempo(value);
    if ((next - _tempo).abs() < 0.0005) return;
    _tempo = next;
    if (!_disposed) notifyListeners();
    await _applyEffects();
  }

  /// Applies a ready-made combination such as "Slowed" or "Nightcore".
  Future<void> applyEffectPreset(PlaybackEffectPreset preset) async {
    _pitch = preset.pitchSemitones;
    _tempo = preset.tempo;
    if (!_disposed) notifyListeners();
    await _applyEffects();
  }

  /// Returns pitch and tempo to the original sound.
  Future<void> resetEffects() =>
      applyEffectPreset(PlaybackEffectPreset.neutral);

  String _buildAudioFilter() {
    final parts = <String>[
      buildPitchFilter(pitchSemitones: _pitch, tempo: _tempo),
      buildEqualizerFilter(enabled: _eqEnabled, gains: _eqGains),
    ].where((part) => part.isNotEmpty);
    return parts.join(',');
  }

  /// Sends the current filter and speed again after a track change, so
  /// effects survive track changes and gapless playback even if the engine
  /// resets its properties for the new file.
  Future<void> _reassertEffects() async {
    if (_audioFilter.isNotEmpty ||
        effectsActive ||
        (_engineSpeed - 1.0).abs() > 0.0005 ||
        !_enginePreservePitch) {
      await _applyEffects(force: true);
    }
  }

  /// Queues an effect update. Rapid slider changes are merged so the last
  /// values always win and filter and speed never interleave.
  Future<void> _applyEffects({bool force = false}) {
    _effectsForce = _effectsForce || force;
    if (_effectsQueued) return _effectsWrites;
    _effectsQueued = true;
    _effectsWrites = _effectsWrites.then((_) async {
      while (_effectsQueued) {
        _effectsQueued = false;
        final applyForce = _effectsForce;
        _effectsForce = false;
        await _applyEffectsNow(force: applyForce);
      }
    });
    return _effectsWrites;
  }

  Future<void> _applyEffectsNow({bool force = false}) async {
    final filter = _buildAudioFilter();
    final preservePitch = !hasPitchShift(_pitch);
    final speed = effectiveEngineSpeed(pitchSemitones: _pitch, tempo: _tempo);
    if (filter != _audioFilter ||
        (force && (filter.isNotEmpty || _audioFilter.isNotEmpty))) {
      try {
        await _engine.setAudioFilter(filter);
        _audioFilter = filter;
      } catch (error) {
        // Keep the previous filter so the next settings change retries.
        _logProblem(
          ErrorLogCategory.effects,
          tr(
            'The audio effect filter could not be applied.',
            'Der Audio-Effektfilter konnte nicht angewendet werden.',
          ),
          error: error,
        );
      }
    }
    if (force ||
        (speed - _engineSpeed).abs() > 0.0005 ||
        preservePitch != _enginePreservePitch) {
      try {
        await _engine.setSpeed(speed, preservePitch: preservePitch);
        _engineSpeed = speed;
        _enginePreservePitch = preservePitch;
      } catch (error) {
        // Keep the previous speed so the next change retries.
        _logProblem(
          ErrorLogCategory.effects,
          tr(
            'The playback speed could not be changed.',
            'Die Wiedergabegeschwindigkeit konnte nicht geändert werden.',
          ),
          error: error,
        );
      }
    }
  }

  /// Jump to an item in the original queue order.
  Future<void> jumpToQueueIndex(int queueIndex) async {
    if (queueIndex < 0 || queueIndex >= _queue.length) return;
    _userInteracted = true;
    _cancelAutoSkip();
    _autoFailures = 0;
    if (_shuffle) {
      final position = _order.indexOf(queueIndex);
      if (position >= 0) {
        _cursor = position;
      } else {
        _buildOrder(anchor: queueIndex);
      }
    } else {
      _cursor = queueIndex;
    }
    await _openCurrent();
  }

  Future<void> clearQueue() async {
    _userInteracted = true;
    _openToken++;
    _sessionTimer?.cancel();
    _sessionTimer = null;
    _clearResumeGuard();
    _cancelAutoSkip();
    _autoFailures = 0;
    _youtubeRetryUsed = false;
    _cancelSleepTimer();
    _sleepAtEnd = false;
    _resumePending = false;
    _preparing = false;
    _needsReload = false;
    _ended = false;
    _queuedOnly = false;
    _queue = <Track>[];
    _order = <int>[];
    _cursor = 0;
    _playing = false;
    _position = Duration.zero;
    _duration = Duration.zero;
    notifyListeners();
    unawaited(_storage?.saveSession(null));
    unawaited(_clearNextTrackQuietly());
    try {
      await _engine.stop();
    } catch (_) {
      // Nothing to stop.
    }
  }

  /// Removes a waiting queue entry and keeps order and cursor consistent.
  void _removeQueuedTrackAt(int index) {
    _queue.removeAt(index);
    final orderPos = _order.indexOf(index);
    if (orderPos >= 0) _order.removeAt(orderPos);
    for (var i = 0; i < _order.length; i++) {
      if (_order[i] > index) _order[i] -= 1;
    }
  }

  /// Adds [track] to the top of the queue so it plays next.
  ///
  /// Every added track goes directly after the current track, before tracks
  /// that were added earlier. A track that is already waiting in the queue
  /// moves to the top instead of being listed twice. When the player is
  /// empty, the track becomes the current pending track; adding more tracks
  /// before playback keeps the newest one on top. The first Play starts it.
  AddToQueueResult addToQueue(Track track) {
    _userInteracted = true;
    final emptyBefore = _queue.isEmpty || _order.isEmpty;
    final repeatWasOne = _repeat == RepeatSetting.one;
    final result = _addToQueueState(track);
    if (result == AddToQueueResult.alreadyCurrent) return result;
    if (repeatWasOne && _repeat != RepeatSetting.one) {
      unawaited(_storage?.saveRepeatIndex(_repeat.index));
    }
    if (!emptyBefore) _syncGaplessNext();
    notifyListeners();
    unawaited(_saveSessionNow());
    return result;
  }

  /// Adds [tracks] to the top of the queue so they play in the given order.
  ///
  /// Returns how many tracks were queued; the current track is not counted.
  /// The queue is updated once, with one gapless refresh, notification and
  /// session save, also for long albums and playlists.
  int addTracksToQueue(List<Track> tracks) {
    if (tracks.isEmpty) return 0;
    _userInteracted = true;
    final emptyBefore = _queue.isEmpty || _order.isEmpty;
    final repeatWasOne = _repeat == RepeatSetting.one;
    var queued = 0;
    for (final track in tracks.reversed) {
      final result = _addToQueueState(track);
      if (result != AddToQueueResult.alreadyCurrent) queued++;
    }
    if (queued == 0) return 0;
    if (repeatWasOne && _repeat != RepeatSetting.one) {
      unawaited(_storage?.saveRepeatIndex(_repeat.index));
    }
    if (!emptyBefore) _syncGaplessNext();
    notifyListeners();
    unawaited(_saveSessionNow());
    return queued;
  }

  AddToQueueResult _addToQueueState(Track track) {
    if (_queue.isEmpty || _order.isEmpty) {
      _queue = <Track>[track];
      _order = <int>[0];
      _cursor = 0;
      _position = Duration.zero;
      _duration = track.duration;
      _playing = false;
      _preparing = false;
      _needsReload = false;
      _ended = false;
      _resumePending = true;
      _queuedOnly = true;
      _lastError = null;
      return AddToQueueResult.added;
    }

    _cursor = _cursor.clamp(0, _order.length - 1);
    var currentIndex = _order[_cursor];
    final existingIndex = _queue.indexWhere((item) => item.path == track.path);
    if (existingIndex == currentIndex) {
      return AddToQueueResult.alreadyCurrent;
    }

    var result = AddToQueueResult.added;
    if (existingIndex >= 0) {
      // Remove the waiting copy first so the track can move to the top.
      result = AddToQueueResult.movedToTop;
      _removeQueuedTrackAt(existingIndex);
      if (currentIndex > existingIndex) currentIndex -= 1;
      _cursor = _order.indexOf(currentIndex);
    }

    if (_queuedOnly) {
      // Nothing has played yet: the newest song takes the top spot and the
      // previous pending track becomes the first "up next" entry.
      _queue.insert(0, track);
      for (var i = 0; i < _order.length; i++) {
        _order[i] += 1;
      }
      _order.insert(0, 0);
      _cursor = 0;
      _position = Duration.zero;
      _duration = track.duration;
    } else {
      final current = _order[_cursor];
      final insertAt = current + 1;
      _queue.insert(insertAt, track);
      for (var i = 0; i < _order.length; i++) {
        if (_order[i] >= insertAt) _order[i] += 1;
      }
      _order.insert(_cursor + 1, insertAt);
    }

    if (_repeat == RepeatSetting.one) {
      // A single repeating track would never reach the queued track.
      _repeat = RepeatSetting.off;
    }
    return result;
  }

  /// Removes an entry from the "Als Nächstes" list shown in the queue panel.
  void removeUpcomingAt(int upNextIndex) {
    final orderPos = _orderPositionForUpNext(upNextIndex);
    if (orderPos == null) return;
    _userInteracted = true;
    _cancelAutoSkip();
    _autoFailures = 0;
    final queueIndex = _order[orderPos];
    _order.removeAt(orderPos);
    if (orderPos < _cursor) _cursor--;
    if (queueIndex >= 0 && queueIndex < _queue.length) {
      _queue.removeAt(queueIndex);
    }
    for (var i = 0; i < _order.length; i++) {
      if (_order[i] > queueIndex) _order[i] -= 1;
    }
    if (_order.isEmpty || _queue.isEmpty) return;
    _cursor = _cursor.clamp(0, _order.length - 1);
    _syncGaplessNext();
    notifyListeners();
    unawaited(_saveSessionNow());
  }

  /// Moves an entry of the "Als Nächstes" list to another position.
  ///
  /// [newIndex] follows the convention of a reorderable list: it names the
  /// position before the entry is removed.
  void moveUpcoming(int oldIndex, int newIndex) {
    if (_queue.isEmpty || _order.isEmpty || _repeat == RepeatSetting.one) {
      return;
    }
    final safeCursor = _cursor.clamp(0, _order.length - 1);
    final display = <int>[
      for (var i = safeCursor + 1; i < _order.length; i++) _order[i],
    ];
    if (_repeat == RepeatSetting.all) {
      for (var i = 0; i < safeCursor; i++) {
        display.add(_order[i]);
      }
    }
    if (oldIndex < 0 || oldIndex >= display.length) return;
    var target = newIndex > oldIndex ? newIndex - 1 : newIndex;
    target = target.clamp(0, display.length - 1);
    if (target == oldIndex) return;
    final moved = display.removeAt(oldIndex);
    display.insert(target, moved);
    _order = <int>[..._order.sublist(0, safeCursor + 1), ...display];
    _userInteracted = true;
    _cancelAutoSkip();
    _autoFailures = 0;
    _syncGaplessNext();
    notifyListeners();
    unawaited(_saveSessionNow());
  }

  /// Jumps to an entry of the "Als Nächstes" list shown in the queue panel.
  Future<void> jumpToUpNext(int upNextIndex) async {
    final orderPos = _orderPositionForUpNext(upNextIndex);
    if (orderPos == null) return;
    _userInteracted = true;
    _cancelAutoSkip();
    _autoFailures = 0;
    _cursor = orderPos;
    await _openCurrent();
  }

  int? _orderPositionForUpNext(int upNextIndex) {
    if (_queue.isEmpty || _order.isEmpty || upNextIndex < 0) return null;
    if (_repeat == RepeatSetting.one) return null;
    final safeCursor = _cursor.clamp(0, _order.length - 1);
    final remaining = _order.length - 1 - safeCursor;
    if (upNextIndex < remaining) return safeCursor + 1 + upNextIndex;
    if (_repeat != RepeatSetting.all) return null;
    final wrapped = upNextIndex - remaining;
    if (wrapped >= 0 && wrapped < safeCursor) return wrapped;
    return null;
  }

  /// Tells the engine which local track follows, so it can play it without
  /// a gap. YouTube streams need a fresh URL and are opened normally.
  void _syncGaplessNext() {
    if (_disposed) return;
    String? nextPath;
    if (!_resumePending &&
        !_needsReload &&
        !_preparing &&
        !_sleepAtEnd &&
        _order.isNotEmpty &&
        _repeat != RepeatSetting.one) {
      final safeCursor = _cursor.clamp(0, _order.length - 1);
      int? nextOrderPos;
      if (safeCursor + 1 < _order.length) {
        nextOrderPos = safeCursor + 1;
      } else if (_repeat == RepeatSetting.all && _order.length > 1) {
        nextOrderPos = 0;
      }
      if (nextOrderPos != null) {
        final candidate = _queue[_order[nextOrderPos]];
        if (candidate.isLocal) nextPath = candidate.path;
      }
    }
    if (nextPath == null) {
      unawaited(_clearNextTrackQuietly());
    } else {
      unawaited(_setNextTrackQuietly(nextPath));
    }
  }

  Future<void> _clearNextTrackQuietly() async {
    try {
      await _engine.clearNextTrack();
    } catch (_) {
      // Gapless playback is optional.
    }
  }

  Future<void> _setNextTrackQuietly(String path) async {
    try {
      await _engine.setNextTrack(path);
    } catch (_) {
      // Gapless playback is optional.
    }
  }

  void _cancelAutoSkip() {
    _autoSkipTimer?.cancel();
    _autoSkipTimer = null;
  }

  /// The engine played the next track by itself without a gap.
  void _onEngineAdvance(int playlistIndex) {
    if (_disposed || _preparing || _resumePending || _needsReload) return;
    if (currentTrack == null || _queue.isEmpty || _order.isEmpty) return;
    final int nextCursor;
    if (_cursor + 1 < _order.length) {
      nextCursor = _cursor + 1;
    } else if (_repeat == RepeatSetting.all && _order.length > 1) {
      nextCursor = 0;
    } else {
      return;
    }
    _cursor = nextCursor;
    final track = currentTrack;
    if (track == null) return;
    _position = Duration.zero;
    _duration = track.duration > Duration.zero ? track.duration : Duration.zero;
    _playing = true;
    _ended = false;
    _queuedOnly = false;
    _needsReload = false;
    _lastError = null;
    _autoFailures = 0;
    _youtubeRetryUsed = false;
    unawaited(_reassertEffects());
    onTrackStarted?.call(track);
    _syncGaplessNext();
    notifyListeners();
    unawaited(_saveSessionNow());
  }

  /// Returns and clears the last playback error for a snackbar.
  String? takeError() {
    final error = _lastError;
    _lastError = null;
    return error;
  }

  /// Returns and clears the last short notice, for example from the sleep timer.
  String? takeNotice() {
    final notice = _lastNotice;
    _lastNotice = null;
    return notice;
  }

  void _onPlaying(bool value) {
    if (_disposed || _preparing || currentTrack == null) return;
    if (_holdPausedSignal) {
      if (!value) return;
      _holdPausedSignal = false;
    }
    if (_playing != value) {
      _playing = value;
      notifyListeners();
      unawaited(_saveSessionNow());
    }
  }

  void _onPosition(Duration value) {
    if (_disposed || _preparing || currentTrack == null) return;
    if (value > const Duration(milliseconds: 150)) {
      _autoFailures = 0;
      _signalStarted();
    }
    final guardUntil = _resumeGuardUntil;
    if (guardUntil != null) {
      final active = DateTime.now().isBefore(guardUntil);
      final farBehind =
          value + const Duration(milliseconds: 1500) < _resumeFloor;
      if (active &&
          _resumeFloor > const Duration(milliseconds: 500) &&
          farBehind) {
        return;
      }
      _resumeGuardUntil = null;
      _resumeFloor = Duration.zero;
    }
    if (value != _position) {
      _position = value;
      notifyListeners();
      _scheduleSessionSave();
    }
  }

  void _onDuration(Duration value) {
    if (_disposed || currentTrack == null || value <= Duration.zero) return;
    if (value != _duration) {
      _duration = value;
      notifyListeners();
    }
  }

  void _onCompleted(bool completed) {
    if (_disposed || !completed || currentTrack == null) return;
    if (_completionPending) return;
    _completionPending = true;
    scheduleMicrotask(() => _completionPending = false);
    unawaited(next(auto: true));
  }

  void _onError(String message) {
    if (_disposed || _preparing || currentTrack == null) return;
    if (_audioEffectError.hasMatch(message)) {
      // A rejected filter or speed option must not mark the track as failed
      // and start the automatic skip loop. Log it as an effect problem.
      _logProblem(
        ErrorLogCategory.effects,
        tr(
          'The audio effect filter could not be applied.',
          'Der Audio-Effektfilter konnte nicht angewendet werden.',
        ),
        error: message,
      );
      return;
    }
    _signalStarted();
    _handleFailure(
      (currentTrack?.isYouTube ?? false)
          ? tr(
              'This YouTube video could not be played.',
              'Dieses YouTube-Video konnte nicht abgespielt werden.',
            )
          : tr(
              'This track could not be played.',
              'Dieser Titel konnte nicht abgespielt werden.',
            ),
      canRefreshYoutube: true,
      error: message,
    );
  }

  /// Saves the queue and position at most once per second while playing.
  void _scheduleSessionSave() {
    if (_storage == null || !_restoreDone || _disposed) return;
    if (_sessionTimer?.isActive ?? false) return;
    _sessionTimer = Timer(const Duration(milliseconds: 1000), () {
      _sessionTimer = null;
      unawaited(_saveSessionNow());
    });
  }

  Future<void> _saveSessionNow() async {
    final storage = _storage;
    if (storage == null) return;
    if (_queue.isEmpty || _order.isEmpty) {
      await storage.saveSession(null);
      return;
    }
    await storage.saveSession(
      PlaybackSession(
        queue: List<Track>.of(_queue),
        order: List<int>.of(_order),
        cursor: _cursor,
        position: _position,
        queuedOnly: _queuedOnly,
      ),
    );
  }

  /// Writes the current queue and position immediately. Used by tests.
  Future<void> flushSession() => _saveSessionNow();

  @override
  void dispose() {
    _disposed = true;
    _openToken++;
    _sessionTimer?.cancel();
    _sessionTimer = null;
    _cancelAutoSkip();
    _sleepTimer?.cancel();
    _sleepTimer = null;
    _sleepFadeTimer?.cancel();
    _sleepFadeTimer = null;
    _sleepFade = 1.0;
    if (_storage != null && _restoreDone) {
      unawaited(_saveSessionNow());
    }
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    unawaited(_engine.dispose());
    super.dispose();
  }
}
