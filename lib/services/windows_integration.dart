import 'package:flutter/services.dart';

/// Playback state that Windows shows in its media controls.
class MediaControlsState {
  const MediaControlsState({
    required this.title,
    required this.artist,
    required this.album,
    this.coverPath,
    required this.playing,
    required this.canNext,
    required this.canPrevious,
    required this.position,
    required this.duration,
  });

  final String title;
  final String artist;
  final String album;
  final String? coverPath;
  final bool playing;
  final bool canNext;
  final bool canPrevious;
  final Duration position;
  final Duration duration;
}

/// Bridge to the Windows runner: media controls and dropped files.
///
/// On other systems and in tests every outbound call is a quiet no-op.
class WindowsIntegration {
  WindowsIntegration({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('mycadence/windows');

  final MethodChannel _channel;
  bool _started = false;

  /// Called when files or folders are dropped onto the window.
  void Function(List<String> paths)? onPathsDropped;

  /// Called when a system media button is pressed, for example `toggle`.
  void Function(String button, {Duration? position})? onMediaButton;

  /// Starts listening for messages from the native runner.
  void start() {
    if (_started) return;
    _started = true;
    _channel.setMethodCallHandler(_handleCall);
  }

  Future<Object?> _handleCall(MethodCall call) async {
    final raw = call.arguments;
    switch (call.method) {
      case 'onPathsDropped':
        if (raw is List) {
          final paths = raw.whereType<String>().toList(growable: false);
          if (paths.isNotEmpty) onPathsDropped?.call(paths);
        }
        break;
      case 'onMediaButton':
        if (raw is Map) {
          final button = raw['button'];
          if (button is String && button.isNotEmpty) {
            final ms = raw['positionMs'];
            onMediaButton?.call(
              button,
              position: ms is num ? Duration(milliseconds: ms.round()) : null,
            );
          }
        }
        break;
    }
    return null;
  }

  /// Shows the current track in the Windows media controls.
  Future<void> updateMediaControls(MediaControlsState state) async {
    try {
      await _channel.invokeMethod<void>('updateMediaControls', <String, Object>{
        'title': state.title,
        'artist': state.artist,
        'album': state.album,
        'coverPath': state.coverPath ?? '',
        'playing': state.playing,
        'canNext': state.canNext,
        'canPrevious': state.canPrevious,
        'positionMs': state.position.inMilliseconds,
        'durationMs': state.duration.inMilliseconds,
      });
    } on MissingPluginException {
      // Not running on Windows or without the native runner.
    } on PlatformException {
      // Media controls are optional.
    }
  }

  /// Removes MyCadence's entry from the Windows media controls.
  Future<void> clearMediaControls() async {
    try {
      await _channel.invokeMethod<void>('clearMediaControls');
    } on MissingPluginException {
      // Not running on Windows or without the native runner.
    } on PlatformException {
      // Media controls are optional.
    }
  }

  /// Switches the window into the small always-on-top mini player, or back
  /// to the normal size. [width] and [height] are the wanted client size in
  /// logical pixels.
  Future<void> setMiniMode(
    bool enabled, {
    double width = 470,
    double height = 140,
  }) async {
    try {
      await _channel.invokeMethod<void>('setMiniMode', <String, Object>{
        'enabled': enabled,
        'width': width,
        'height': height,
      });
    } on MissingPluginException {
      // Not running on Windows or without the native runner.
    } on PlatformException {
      // The mini player is optional.
    }
  }

  /// Tells the runner which UI language is active, so the window title and
  /// the tray menu use the same language as the app.
  Future<void> setLanguage(String language) async {
    try {
      await _channel.invokeMethod<void>('setLanguage', <String, Object>{
        'german': language == 'de',
      });
    } on MissingPluginException {
      // Not running on Windows or without the native runner.
    } on PlatformException {
      // The window keeps its default title.
    }
  }

  void dispose() {
    if (!_started) return;
    _started = false;
    _channel.setMethodCallHandler(null);
  }
}
