import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

/// Access to local music on Android.
///
/// Android does not let apps scan arbitrary folders without asking. This class
/// asks for the audio permission and reads the music folder paths from
/// Android's media database (MediaStore) through the app's native side
/// (`rille/android` in `MainActivity.kt`).
class AndroidMedia {
  AndroidMedia();

  static const MethodChannel _channel = MethodChannel('rille/android');

  /// Folder names directly under shared storage that never hold user music
  /// that Rille may read.
  static const String _privateSegment = '/android/';

  /// True when Rille may read audio files. Asks for the permission if needed:
  /// `READ_MEDIA_AUDIO` on Android 13 and newer, `READ_EXTERNAL_STORAGE`
  /// before that.
  Future<bool> ensureAccess() async {
    if (!Platform.isAndroid) return true;
    try {
      final granted = await _channel.invokeMethod<bool>('ensureAudioAccess');
      return granted ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Asks for access and returns the music folders found on the device.
  /// An empty list means: no access or no music found. Use [ensureAccess] to
  /// tell the two apart.
  Future<List<String>> discoverFolders() async {
    if (!Platform.isAndroid) return const <String>[];
    if (!await ensureAccess()) return const <String>[];
    return musicFolders();
  }

  /// Folder paths of the audio files in Android's media database, with nested
  /// folders collapsed to their topmost folder.
  Future<List<String>> musicFolders() async {
    if (!Platform.isAndroid) return const <String>[];
    try {
      final result = await _channel.invokeMethod<List<Object?>>('audioFolders');
      if (result == null) return const <String>[];
      return collapseFolders(result.whereType<String>());
    } catch (_) {
      return const <String>[];
    }
  }

  /// Keeps only topmost folders: a folder inside another listed folder is
  /// dropped, and app-private folders under Android/data are skipped.
  static List<String> collapseFolders(Iterable<String> folders) {
    final unique = <String>{
      for (final folder in folders)
        if (folder.trim().isNotEmpty) p.posix.normalize(folder.trim()),
    }.toList()..sort((a, b) => a.length.compareTo(b.length));
    final kept = <String>[];
    for (final folder in unique) {
      final key = '${folder.toLowerCase()}/';
      if (key.contains(_privateSegment)) continue;
      if (kept.any((parent) => key.startsWith('${parent.toLowerCase()}/'))) {
        continue;
      }
      kept.add(folder);
    }
    return kept;
  }
}
