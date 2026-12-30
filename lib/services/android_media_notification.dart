import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import '../core/l10n.dart';

/// Playback state shown in the Android status bar notification and the
/// system media controls (lock screen, quick settings).
class AndroidMediaNotificationState {
  const AndroidMediaNotificationState({
    required this.title,
    required this.artist,
    required this.album,
    required this.playing,
    this.coverPath,
    this.position = Duration.zero,
    this.duration = Duration.zero,
  });

  final String title;
  final String artist;
  final String album;
  final bool playing;
  final String? coverPath;

  /// Playback position and length for the progress bar of the system
  /// media controls.
  final Duration position;
  final Duration duration;
}

/// Bridge to the Android media notification: a foreground service with a
/// media session in `MediaPlaybackService.kt`.
///
/// On other systems and in tests every call is a quiet no-op unless [enabled]
/// is passed explicitly.
class AndroidMediaNotification {
  AndroidMediaNotification({MethodChannel? channel, bool? enabled})
    : _channel = channel ?? const MethodChannel('mycadence/media_notification'),
      _enabled = enabled ?? Platform.isAndroid;

  final MethodChannel _channel;
  final bool _enabled;
  bool _listening = false;
  bool _askedNotificationPermission = false;

  /// Called when the notification or the system media controls send a
  /// command: `toggle`, `play`, `pause`, `next`, `previous`, `stop`, `seek`,
  /// `duck` or `unduck`. `seek` carries the target position.
  void Function(String command, {Duration? position})? onCommand;

  /// Called after the notification permission dialog closed: `true` when the
  /// user denied it, so nothing is shown in the status bar.
  void Function(bool blocked)? onNotificationBlocked;

  /// Starts listening for commands from the notification.
  void start() {
    if (_listening || !_enabled) return;
    _listening = true;
    _channel.setMethodCallHandler(_handleCall);
  }

  Future<Object?> _handleCall(MethodCall call) async {
    if (call.method == 'onCommand') {
      final raw = call.arguments;
      String command = '';
      Duration? position;
      if (raw is String) {
        command = raw;
      } else if (raw is Map) {
        command = raw['command']?.toString() ?? '';
        final ms = raw['positionMs'];
        if (ms is num) {
          position = Duration(milliseconds: ms.round());
        }
      }
      if (command.isNotEmpty) onCommand?.call(command, position: position);
    }
    return null;
  }

  /// Shows or updates the notification. The first time playback starts on
  /// Android 13 and newer, MyCadence also asks for the notification permission.
  Future<void> update(AndroidMediaNotificationState state) async {
    if (!_enabled) return;
    if (state.playing && !_askedNotificationPermission) {
      _askedNotificationPermission = true;
      unawaited(_askPermissionThenUpdate(state));
    }
    await _send(state);
  }

  Future<void> _askPermissionThenUpdate(
    AndroidMediaNotificationState state,
  ) async {
    final granted = await _ensurePermission();
    onNotificationBlocked?.call(!granted);
    // The notification may have been held back until the user allowed it:
    // send the state again so it appears right away.
    if (granted && _enabled) await _send(state);
  }

  Future<void> _send(AndroidMediaNotificationState state) async {
    try {
      await _channel.invokeMethod<void>('update', <String, Object?>{
        'title': state.title,
        'artist': state.artist,
        'album': state.album,
        'playing': state.playing,
        'coverPath': state.coverPath,
        'positionMs': state.position.inMilliseconds,
        'durationMs': state.duration.inMilliseconds,
        'language': L10n.language.name,
      });
    } catch (_) {
      // The notification is optional; playback keeps working without it.
    }
  }

  /// Removes the notification and stops the foreground service.
  Future<void> stop() async {
    if (!_enabled) return;
    try {
      await _channel.invokeMethod<void>('stop');
    } catch (_) {
      // Nothing to stop.
    }
  }

  Future<bool> _ensurePermission() async {
    try {
      return await _channel.invokeMethod<bool>(
            'ensureNotificationPermission',
          ) ??
          false;
    } catch (_) {
      return false;
    }
  }

  void dispose() {
    if (_listening) {
      _channel.setMethodCallHandler(null);
      _listening = false;
    }
    onCommand = null;
    onNotificationBlocked = null;
  }
}
