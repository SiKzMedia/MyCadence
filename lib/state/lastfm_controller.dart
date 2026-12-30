import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/l10n.dart';
import '../models/track.dart';
import '../services/app_storage.dart';
import '../services/lastfm_service.dart';
import '../services/url_opener.dart';
import 'player_controller.dart';

/// How long a track must have played before it is sent as a scrobble, or
/// null when the track is too short for Last.fm (under 30 seconds).
Duration? scrobbleThreshold(Duration duration) {
  if (duration < const Duration(seconds: 30)) return null;
  final half = Duration(milliseconds: duration.inMilliseconds ~/ 2);
  const fourMinutes = Duration(minutes: 4);
  return half < fourMinutes ? half : fourMinutes;
}

/// Optional Last.fm scrobbling: sends played local tracks to a Last.fm
/// account. Off until the user connects one; played tracks wait in a local
/// queue while Last.fm or the network is away.
class LastfmController extends ChangeNotifier {
  LastfmController({
    AppStorage? persistence,
    LastfmService? service,
    Future<bool> Function(Uri url)? openUrl,
  }) : _storage = persistence,
       _service = service ?? LastfmService(),
       _openUrl = openUrl ?? openUrlExternally;

  final AppStorage? _storage;
  final LastfmService _service;
  final Future<bool> Function(Uri url) _openUrl;

  PlayerController? _player;
  String _apiKey = '';
  String _apiSecret = '';
  String _sessionKey = '';
  String _username = '';
  List<ScrobbleEntry> _pending = <ScrobbleEntry>[];
  String? _pendingToken;
  bool _awaitingConfirm = false;
  bool _busy = false;
  bool _flushing = false;
  bool _disposed = false;
  String? _error;
  String? _notice;
  String? _currentPath;
  String? _nowPlayingPath;
  String? _scrobbledPath;
  bool _nowPlayingAllowed = true;
  Timer? _flushTimer;
  bool _ready = false;

  bool get isReady => _ready;
  bool get connected => _sessionKey.isNotEmpty;
  String get username => _username;
  String get apiKey => _apiKey;
  String get apiSecret => _apiSecret;
  bool get awaitingConfirm => _awaitingConfirm;
  bool get busy => _busy;
  int get pendingCount => _pending.length;
  String? get error => _error;
  String? get notice => _notice;

  /// Loads saved keys and session, then binds to [player] to follow playback.
  Future<void> initialize({PlayerController? player}) async {
    if (player != null) bind(player);
    final storage = _storage;
    if (storage != null) {
      try {
        final credentials = await storage.loadLastfmCredentials();
        if (credentials != null) {
          _apiKey = credentials.apiKey;
          _apiSecret = credentials.apiSecret;
        }
        final session = await storage.loadLastfmSession();
        if (session != null) {
          _sessionKey = session.key;
          _username = session.username;
        }
        _pending = List<ScrobbleEntry>.of(await storage.loadLastfmPending());
      } catch (_) {
        // Defaults (not connected) stay active when storage fails.
      }
    }
    if (_disposed) return;
    _ready = true;
    notifyListeners();
    if (connected && _pending.isNotEmpty) unawaited(flush());
  }

  /// Switches "now playing" updates on or off. Scrobbles are not affected;
  /// MyCadence sends "now playing" only while it shows the track somewhere (in
  /// its window or in the Android media notification).
  void setNowPlayingEnabled(bool enabled) {
    if (_nowPlayingAllowed == enabled) return;
    _nowPlayingAllowed = enabled;
    if (!enabled) _nowPlayingPath = null;
  }

  /// Follows [player] and scrobbles local tracks once they played long enough.
  void bind(PlayerController player) {
    if (identical(_player, player)) return;
    _player?.removeListener(_onPlayerChanged);
    _player = player;
    player.addListener(_onPlayerChanged);
  }

  void _onPlayerChanged() {
    final player = _player;
    if (player == null || _disposed) return;
    final track = player.currentTrack;
    if (track == null) {
      _currentPath = null;
      _nowPlayingPath = null;
      _scrobbledPath = null;
      return;
    }
    if (track.path != _currentPath) {
      _currentPath = track.path;
      _nowPlayingPath = null;
      _scrobbledPath = null;
    }
    if (!connected || !track.isLocal || !player.playing) return;
    if (_nowPlayingAllowed && _nowPlayingPath != track.path) {
      _nowPlayingPath = track.path;
      if (_scrobbledPath != track.path) unawaited(_sendNowPlaying(track));
    }
    final threshold = scrobbleThreshold(track.duration);
    if (threshold == null) return;
    if (_scrobbledPath == track.path) {
      // Played again from the start or seeked back before the threshold:
      // the track may be scrobbled once more.
      if (player.position >= threshold) return;
      _scrobbledPath = null;
    }
    if (player.position < threshold) return;
    _scrobbledPath = track.path;
    unawaited(
      _enqueue(
        ScrobbleEntry(
          artist: track.artist,
          track: track.title,
          timestamp: DateTime.now().subtract(player.position),
          album: track.albumTag,
          duration: track.duration,
        ),
      ),
    );
  }

  Future<void> _enqueue(ScrobbleEntry entry) async {
    _pending.add(entry);
    await _persistPending();
    if (!_disposed) notifyListeners();
    unawaited(flush());
  }

  Future<void> _sendNowPlaying(Track track) async {
    if (_apiKey.isEmpty || _apiSecret.isEmpty || !connected) return;
    try {
      await _service.updateNowPlaying(
        apiKey: _apiKey,
        apiSecret: _apiSecret,
        sessionKey: _sessionKey,
        artist: track.artist,
        track: track.title,
        album: track.albumTag,
        duration: track.duration,
      );
    } on LastfmException catch (error) {
      if (error.isSessionInvalid) await _clearSession(error.message);
    } catch (_) {
      // "Now playing" is best effort; the scrobble queue retries later.
    }
  }

  /// First step of the connection: gets a token and opens the browser page
  /// where the user approves MyCadence.
  Future<void> connect(String rawKey, String rawSecret) async {
    if (_busy) return;
    final apiKey = rawKey.trim();
    final apiSecret = rawSecret.trim();
    _error = null;
    _notice = null;
    if (apiKey.isEmpty || apiSecret.isEmpty) {
      _error = tr(
        'Enter the API key and secret.',
        'Bitte API-Schlüssel und Geheimnis eintragen.',
      );
      notifyListeners();
      return;
    }
    _busy = true;
    notifyListeners();
    try {
      await _storage?.saveLastfmCredentials(apiKey, apiSecret);
      _apiKey = apiKey;
      _apiSecret = apiSecret;
      final token = await _service.getToken(
        apiKey: apiKey,
        apiSecret: apiSecret,
      );
      _pendingToken = token;
      final opened = await _openUrl(
        _service.authUri(apiKey: apiKey, token: token),
      );
      if (_disposed) return;
      if (!opened) {
        _pendingToken = null;
        _error = tr(
          'MyCadence could not open the browser. Try again.',
          'MyCadence konnte den Browser nicht öffnen. Versuche es erneut.',
        );
        return;
      }
      _awaitingConfirm = true;
      _notice = tr(
        'Approve MyCadence in the browser, then tap “Finish connection”.',
        'Bestätige MyCadence im Browser und tippe danach auf „Verbindung abschließen“.',
      );
    } on LastfmException catch (error) {
      _pendingToken = null;
      _error = error.message;
    } catch (_) {
      _pendingToken = null;
      _error = tr(
        'Last.fm is not reachable right now.',
        'Last.fm ist gerade nicht erreichbar.',
      );
    } finally {
      _busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  /// Second step: trades the approved token for the session key.
  Future<void> finishConnect() async {
    final token = _pendingToken;
    if (_busy || token == null) return;
    _busy = true;
    _error = null;
    _notice = null;
    notifyListeners();
    try {
      final session = await _service.getSession(
        apiKey: _apiKey,
        apiSecret: _apiSecret,
        token: token,
      );
      _sessionKey = session.key;
      _username = session.username;
      _pendingToken = null;
      _awaitingConfirm = false;
      _currentPath = null;
      _nowPlayingPath = null;
      _scrobbledPath = null;
      await _storage?.saveLastfmSession(session.key, session.username);
      _notice = session.username.isEmpty
          ? tr('Connected to Last.fm.', 'Mit Last.fm verbunden.')
          : trf(
              'Connected to Last.fm as {name}.',
              'Mit Last.fm verbunden als {name}.',
              <String, Object?>{'name': session.username},
            );
    } on LastfmException catch (error) {
      _error = error.message;
      if (error.code == 6) {
        // The token is used up: start over next time.
        _pendingToken = null;
        _awaitingConfirm = false;
      }
    } catch (_) {
      _error = tr(
        'Last.fm is not reachable right now.',
        'Last.fm ist gerade nicht erreichbar.',
      );
    } finally {
      _busy = false;
      if (!_disposed) notifyListeners();
    }
    if (!_disposed && connected) unawaited(flush());
  }

  /// Stops waiting for the browser confirmation.
  void cancelConnect() {
    if (_busy) return;
    _awaitingConfirm = false;
    _pendingToken = null;
    _notice = null;
    _error = null;
    notifyListeners();
  }

  /// Forgets the session and the waiting scrobbles. Keys stay saved.
  Future<void> disconnect() async {
    await _storage?.clearLastfmSession();
    _sessionKey = '';
    _username = '';
    _pendingToken = null;
    _awaitingConfirm = false;
    _pending = <ScrobbleEntry>[];
    await _persistPending();
    _flushTimer?.cancel();
    _flushTimer = null;
    _currentPath = null;
    _nowPlayingPath = null;
    _scrobbledPath = null;
    _error = null;
    _notice = tr('Disconnected from Last.fm.', 'Last.fm getrennt.');
    notifyListeners();
  }

  Future<void> _clearSession(String message) async {
    _sessionKey = '';
    _username = '';
    _currentPath = null;
    _nowPlayingPath = null;
    _scrobbledPath = null;
    _error = message;
    await _storage?.clearLastfmSession();
    if (!_disposed) notifyListeners();
  }

  /// Sends waiting scrobbles to Last.fm in batches of 50.
  Future<void> flush() async {
    if (!connected || _flushing || _disposed) return;
    if (_apiKey.isEmpty || _apiSecret.isEmpty) return;
    _flushing = true;
    _flushTimer?.cancel();
    _flushTimer = null;
    var failed = false;
    try {
      while (connected && !_disposed) {
        // Keep the list reference: disconnect() replaces _pending with a new
        // list while the request is on its way.
        final waiting = _pending;
        if (waiting.isEmpty) break;
        final batch = waiting.take(50).toList(growable: false);
        try {
          await _service.scrobble(
            apiKey: _apiKey,
            apiSecret: _apiSecret,
            sessionKey: _sessionKey,
            entries: batch,
          );
        } on LastfmException catch (error) {
          failed = true;
          if (error.isSessionInvalid) {
            await _clearSession(error.message);
          }
          break;
        } catch (_) {
          failed = true;
          break;
        }
        // Disconnected while the request was running: the entries are gone
        // and nothing must be removed from the new list.
        if (!identical(waiting, _pending)) break;
        if (waiting.length < batch.length) break;
        waiting.removeRange(0, batch.length);
        await _persistPending();
      }
      if (failed && connected && _pending.isNotEmpty && !_disposed) {
        _scheduleRetry();
      }
    } finally {
      _flushing = false;
      if (!_disposed) notifyListeners();
    }
  }

  void _scheduleRetry() {
    if (_flushTimer != null || _disposed) return;
    _flushTimer = Timer(const Duration(minutes: 1), () {
      _flushTimer = null;
      unawaited(flush());
    });
  }

  Future<void> _persistPending() async {
    await _storage?.saveLastfmPending(_pending);
  }

  @override
  void dispose() {
    _disposed = true;
    _flushTimer?.cancel();
    _flushTimer = null;
    _player?.removeListener(_onPlayerChanged);
    _player = null;
    super.dispose();
  }
}
