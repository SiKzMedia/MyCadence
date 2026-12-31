import 'dart:async';
import 'dart:convert';
import 'dart:ui' show Color;

import 'package:flutter/widgets.dart' show Widget;
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../core/l10n.dart';
import '../services/error_log.dart';
import 'playback_engine.dart';

/// Prefix of the pseudo URL that sends YouTube tracks to the embedded player.
const String kYoutubePseudoUrlPrefix = 'mycadence-youtube:';

/// Resolver used on Android: the embedded YouTube player loads the video id
/// itself, so no stream URL has to be extracted.
Future<String> androidYoutubeResolver(
  String videoId, {
  bool refresh = false,
}) async {
  return '$kYoutubePseudoUrlPrefix$videoId';
}

/// The embedded YouTube player attached to the Android app, or null on other
/// systems. [AppShell] mounts its view so the player can run.
YoutubeWebPlayer? androidYoutubePlayer;

/// A YouTube player that can load a video and play its sound.
abstract class YoutubeWebPlayer {
  Stream<bool> get playingStream;
  Stream<Duration> get positionStream;
  Stream<Duration> get durationStream;
  Stream<void> get completedStream;
  Stream<String> get errorStream;

  bool get playing;
  Future<void> load(String videoId, {bool play = true});
  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration position);
  Future<void> stop();
  Future<void> setVolume(double volume);
  Future<void> dispose();
}

/// Routes local files to [local] (libmpv) and YouTube videos to [web].
///
/// On Android there is no yt-dlp helper. Local files keep playing through
/// libmpv with equalizer and gapless support; YouTube videos play in an
/// embedded web player, which needs the network and has no equalizer.
class AndroidYoutubeEngine implements PlaybackEngine {
  AndroidYoutubeEngine(this._local, this._web) {
    _subscriptions.addAll(<StreamSubscription<dynamic>>[
      _local.playingStream.listen((value) {
        _localPlaying = value;
        if (!_youtube && !_playing.isClosed) _playing.add(value);
      }),
      _web.playingStream.listen((value) {
        if (_youtube && !_playing.isClosed) _playing.add(value);
      }),
      _local.positionStream.listen((value) {
        if (!_youtube && !_position.isClosed) _position.add(value);
      }),
      _web.positionStream.listen((value) {
        if (_youtube && !_position.isClosed) _position.add(value);
      }),
      _local.durationStream.listen((value) {
        if (!_youtube && !_duration.isClosed) _duration.add(value);
      }),
      _web.durationStream.listen((value) {
        if (_youtube && !_duration.isClosed) _duration.add(value);
      }),
      _local.completedStream.listen((value) {
        if (!_youtube && value && !_completed.isClosed) _completed.add(true);
      }),
      _web.completedStream.listen((value) {
        if (_youtube && !_completed.isClosed) _completed.add(true);
      }),
      _local.errorStream.listen((message) {
        if (!_youtube && !_error.isClosed) _error.add(message);
      }),
      _web.errorStream.listen((message) {
        if (_youtube && !_error.isClosed) _error.add(message);
      }),
      _local.advanceStream.listen((value) {
        if (!_youtube && !_advance.isClosed) _advance.add(value);
      }),
    ]);
  }

  final PlaybackEngine _local;
  final YoutubeWebPlayer _web;
  final StreamController<bool> _playing = StreamController<bool>.broadcast();
  final StreamController<Duration> _position =
      StreamController<Duration>.broadcast();
  final StreamController<Duration> _duration =
      StreamController<Duration>.broadcast();
  final StreamController<bool> _completed = StreamController<bool>.broadcast();
  final StreamController<String> _error = StreamController<String>.broadcast();
  final StreamController<int> _advance = StreamController<int>.broadcast();
  final List<StreamSubscription<dynamic>> _subscriptions =
      <StreamSubscription<dynamic>>[];
  bool _youtube = false;
  bool _localPlaying = false;
  double _volume = 100;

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
  bool get playing => _youtube ? _web.playing : _localPlaying;

  /// The embedded web player has no audio filter or tempo control; local
  /// tracks through libmpv keep both.
  @override
  bool get supportsAudioEffects => !_youtube;

  Future<void> _switchToYoutube() async {
    if (_youtube) return;
    _youtube = true;
    try {
      await _local.stop();
    } catch (_) {
      // The local engine had nothing loaded.
    }
    try {
      await _web.setVolume(_volume);
    } catch (_) {
      // Volume is applied again when the player is ready.
    }
  }

  Future<void> _switchToLocal() async {
    if (!_youtube) return;
    _youtube = false;
    try {
      await _web.stop();
    } catch (_) {
      // Nothing is playing in the web player.
    }
    try {
      await _local.setVolume(_volume);
    } catch (_) {
      // The local engine keeps its volume.
    }
  }

  @override
  Future<void> open(String path, {bool play = true}) async {
    await _switchToLocal();
    return _local.open(path, play: play);
  }

  @override
  Future<void> openUrl(String url, {bool play = true}) async {
    if (url.startsWith(kYoutubePseudoUrlPrefix)) {
      await _switchToYoutube();
      final id = url.substring(kYoutubePseudoUrlPrefix.length);
      return _web.load(id, play: play);
    }
    await _switchToLocal();
    return _local.openUrl(url, play: play);
  }

  @override
  Future<void> play() => _youtube ? _web.play() : _local.play();

  @override
  Future<void> pause() => _youtube ? _web.pause() : _local.pause();

  @override
  Future<void> playOrPause() async {
    if (_youtube) {
      return _web.playing ? _web.pause() : _web.play();
    }
    return _local.playOrPause();
  }

  @override
  Future<void> seek(Duration position) =>
      _youtube ? _web.seek(position) : _local.seek(position);

  @override
  Future<void> stop() => _youtube ? _web.stop() : _local.stop();

  @override
  Future<void> setVolume(double volume) async {
    _volume = volume.clamp(0.0, 100.0);
    if (_youtube) {
      await _web.setVolume(_volume);
    } else {
      await _local.setVolume(_volume);
    }
  }

  @override
  Future<void> setAudioFilter(String filter) => _local.setAudioFilter(filter);

  @override
  Future<void> setSpeed(double speed, {bool preservePitch = true}) =>
      _local.setSpeed(speed, preservePitch: preservePitch);

  @override
  Future<void> setNextTrack(String path) => _local.setNextTrack(path);

  @override
  Future<void> clearNextTrack() => _local.clearNextTrack();

  @override
  Future<void> setNormalizeVolume(bool enabled) =>
      _local.setNormalizeVolume(enabled);

  @override
  Future<void> dispose() async {
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    _subscriptions.clear();
    await _web.dispose();
    await _local.dispose();
    if (!_playing.isClosed) await _playing.close();
    if (!_position.isClosed) await _position.close();
    if (!_duration.isClosed) await _duration.close();
    if (!_completed.isClosed) await _completed.close();
    if (!_error.isClosed) await _error.close();
    if (!_advance.isClosed) await _advance.close();
  }
}

/// YouTube player backed by an invisible Android WebView running the official
/// YouTube IFrame player. Sound keeps playing while the app is in the
/// background because the media notification's foreground service keeps the
/// app process alive.
class WebViewYoutubePlayer implements YoutubeWebPlayer {
  WebViewYoutubePlayer() {
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0x00000000))
      ..setUserAgent(
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
        '(KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36',
      )
      ..addJavaScriptChannel('MyCadenceYT', onMessageReceived: _onMessage)
      ..loadHtmlString(_playerHtml, baseUrl: 'https://www.youtube.com');
    unawaited(_configurePlatform());
  }

  late final WebViewController _controller;
  final StreamController<bool> _playing = StreamController<bool>.broadcast();
  final StreamController<Duration> _position =
      StreamController<Duration>.broadcast();
  final StreamController<Duration> _duration =
      StreamController<Duration>.broadcast();
  final StreamController<void> _completed = StreamController<void>.broadcast();
  final StreamController<String> _error = StreamController<String>.broadcast();
  bool _isPlaying = false;
  String? _currentVideoId;
  Duration _lastDuration = Duration.zero;
  int _volume = 100;
  bool _disposed = false;

  /// The widget to mount, for example 1×1 pixels in a corner of the shell.
  Widget buildView() => WebViewWidget(controller: _controller);

  Future<void> _configurePlatform() async {
    try {
      final platform = _controller.platform;
      if (platform is AndroidWebViewController) {
        await platform.setMediaPlaybackRequiresUserGesture(false);
      }
    } catch (_) {
      // Older Android WebViews fall back to the default setting.
    }
  }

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

  void _setPlaying(bool value) {
    if (_isPlaying == value) return;
    _isPlaying = value;
    if (!_playing.isClosed) _playing.add(value);
  }

  Future<void> _run(String script) async {
    if (_disposed) return;
    try {
      await _controller.runJavaScript(script);
    } catch (_) {
      // The web view is not ready yet; the next call tries again.
    }
  }

  void _onMessage(JavaScriptMessage message) {
    if (_disposed) return;
    final Object? decoded;
    try {
      decoded = jsonDecode(message.message);
    } catch (_) {
      return;
    }
    if (decoded is! Map) return;
    final type = decoded['type'];
    if (type == 'state') {
      final state = decoded['state'];
      final time = decoded['time'];
      if (time is num) {
        if (!_position.isClosed) {
          _position.add(Duration(milliseconds: (time * 1000).round()));
        }
      }
      final duration = decoded['duration'];
      _emitDuration(duration);
      if (state == 0) {
        _setPlaying(false);
        if (!_completed.isClosed) _completed.add(null);
      } else if (state == 1) {
        _setPlaying(true);
      } else if (state == 2 || state == 5 || state == -1) {
        _setPlaying(false);
      }
      // 3 (buffering) keeps the current playing state.
    } else if (type == 'time') {
      final time = decoded['time'];
      if (time is num) {
        if (!_position.isClosed) {
          _position.add(Duration(milliseconds: (time * 1000).round()));
        }
      }
      _emitDuration(decoded['duration']);
    } else if (type == 'error') {
      final code = decoded['code'];
      _setPlaying(false);
      final text = (code == 101 || code == 150 || code == 100)
          ? tr(
              'This YouTube video cannot play in MyCadence.',
              'Dieses YouTube-Video lässt sich nicht in MyCadence abspielen.',
            )
          : tr(
              'This YouTube video could not be played.',
              'Dieses YouTube-Video konnte nicht abgespielt werden.',
            );
      // The hidden player reports a timeout at app start even when no video
      // was requested; only log errors that belong to a video.
      if (_currentVideoId != null) {
        ErrorLog.instance.add(
          ErrorLogCategory.youtube,
          _youtubePlayerErrorText(code, _currentVideoId),
        );
      }
      if (!_error.isClosed) _error.add(text);
    }
  }

  void _emitDuration(Object? raw) {
    if (raw is! num) return;
    final value = Duration(milliseconds: (raw * 1000).round());
    if (value <= Duration.zero || value == _lastDuration) return;
    _lastDuration = value;
    if (!_duration.isClosed) _duration.add(value);
  }

  @override
  Future<void> load(String videoId, {bool play = true}) async {
    if (!RegExp(r'^[A-Za-z0-9_-]{6,20}$').hasMatch(videoId)) {
      if (!_error.isClosed) {
        _error.add(
          tr(
            'This YouTube video could not be played.',
            'Dieses YouTube-Video konnte nicht abgespielt werden.',
          ),
        );
      }
      return;
    }
    _lastDuration = Duration.zero;
    _currentVideoId = videoId;
    _setPlaying(false);
    if (!_position.isClosed) _position.add(Duration.zero);
    final safe = jsonEncode(videoId);
    await _run('ytLoad($safe, ${play ? 'true' : 'false'});');
  }

  @override
  Future<void> play() async {
    await _run('ytPlay();');
  }

  @override
  Future<void> pause() async {
    await _run('ytPause();');
  }

  @override
  Future<void> seek(Duration position) async {
    final seconds = position.inMilliseconds / 1000.0;
    await _run('ytSeek(${seconds.toStringAsFixed(2)});');
  }

  @override
  Future<void> stop() async {
    _setPlaying(false);
    await _run('ytStop();');
  }

  @override
  Future<void> setVolume(double volume) async {
    _volume = volume.round().clamp(0, 100);
    await _run('ytVolume($_volume);');
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    if (!_playing.isClosed) await _playing.close();
    if (!_position.isClosed) await _position.close();
    if (!_duration.isClosed) await _duration.close();
    if (!_completed.isClosed) await _completed.close();
    if (!_error.isClosed) await _error.close();
  }
}

/// Plain description of an error code reported by the embedded YouTube
/// player, for the local error log.
String _youtubePlayerErrorText(Object? code, String? videoId) {
  final video = videoId == null || videoId.isEmpty ? '' : ' (Video $videoId)';
  switch (code) {
    case 2:
      return tr(
            'The YouTube player rejected the video address',
            'Der YouTube-Player hat die Video-Adresse abgelehnt',
          ) +
          video;
    case 5:
      return tr(
            'The YouTube player could not play the video in this WebView',
            'Der YouTube-Player konnte das Video in dieser WebView nicht abspielen',
          ) +
          video;
    case 100:
      return tr(
            'The YouTube video was not found',
            'Das YouTube-Video wurde nicht gefunden',
          ) +
          video;
    case 101:
    case 150:
      return tr(
            'The video owner does not allow playback outside YouTube',
            'Der Eigentümer erlaubt die Wiedergabe nicht außerhalb von YouTube',
          ) +
          video;
    case -2:
      return tr(
            'The YouTube player did not become ready in time',
            'Der YouTube-Player war nicht rechtzeitig bereit',
          ) +
          video;
    default:
      return trf(
            'The YouTube player reported error code {code}',
            'Der YouTube-Player meldete Fehlercode {code}',
            <String, Object?>{'code': code},
          ) +
          video;
  }
}

const String _playerHtml = r'''<!DOCTYPE html>
<html><head><meta charset="utf-8"><style>
html,body{margin:0;padding:0;background:transparent;overflow:hidden}
#player{width:1px;height:1px;overflow:hidden}
</style></head><body>
<div id="player"></div>
<script>
var player = null;
var ready = false;
var tick = null;
var current = null;
var wantPlay = false;
function send(obj) {
  try { MyCadenceYT.postMessage(JSON.stringify(obj)); } catch (e) {}
}
function now() {
  try { return player && player.getCurrentTime ? player.getCurrentTime() : 0; } catch (e) { return 0; }
}
function dur() {
  try { return player && player.getDuration ? player.getDuration() : 0; } catch (e) { return 0; }
}
function st() {
  try { return player && player.getPlayerState ? player.getPlayerState() : -1; } catch (e) { return -1; }
}
function startTick() {
  if (tick) return;
  tick = setInterval(function() {
    send({ type: 'time', time: now(), duration: dur() });
  }, 500);
}
function onReady() {
  ready = true;
  if (current) { var id = current; var p = wantPlay; current = null; ytLoad(id, p); }
}
function onState(e) {
  send({ type: 'state', state: e.data, time: now(), duration: dur() });
}
function onErr(e) {
  send({ type: 'error', code: e.data });
}
function onYouTubeIframeAPIReady() {
  player = new YT.Player('player', {
    height: '1', width: '1', videoId: '',
    playerVars: { autoplay: 0, controls: 0, disablekb: 1, playsinline: 1, rel: 0, fs: 0, iv_load_policy: 3, origin: 'https://www.youtube.com' },
    events: { onReady: onReady, onStateChange: onState, onError: onErr }
  });
}
function ytLoad(id, play) {
  wantPlay = !!play;
  if (!ready || !player) { current = id; return; }
  try {
    if (wantPlay) { player.loadVideoById(id); }
    else { player.cueVideoById(id); }
    startTick();
  } catch (e) { send({ type: 'error', code: -1 }); }
}
function ytPlay() { wantPlay = true; try { if (player && player.playVideo) player.playVideo(); } catch (e) {} }
function ytPause() { wantPlay = false; try { if (player && player.pauseVideo) player.pauseVideo(); } catch (e) {} }
function ytSeek(s) { try { if (player && player.seekTo) player.seekTo(s, true); } catch (e) {} }
function ytStop() { wantPlay = false; try { if (player && player.stopVideo) player.stopVideo(); } catch (e) {} }
function ytVolume(v) { try { if (player && player.setVolume) player.setVolume(v); } catch (e) {} }
setTimeout(function() { if (!ready) send({ type: 'error', code: -2 }); }, 20000);
</script>
<script src="https://www.youtube.com/iframe_api"></script>
</body></html>''';
