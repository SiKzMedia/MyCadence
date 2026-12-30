import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

/// Path of the internal storage on Android.
const String kAndroidInternalStorage = '/storage/emulated/0';

/// What happened when the Android system folder picker closed.
enum AndroidFolderPickStatus {
  /// The user picked a folder; [AndroidFolderPick.path] holds its path.
  picked,

  /// The user closed the picker without picking a folder.
  cancelled,

  /// The picked folder has no readable path on the device, for example a
  /// folder on a cloud drive.
  unsupported,

  /// The user picked the top of the internal storage or an SD card instead
  /// of a folder inside.
  root,

  /// The folder picker could not be opened.
  failed,
}

/// Outcome of the Android system folder picker.
class AndroidFolderPick {
  const AndroidFolderPick(this.status, {this.path});

  final AndroidFolderPickStatus status;

  /// Folder path; set when [status] is [AndroidFolderPickStatus.picked].
  final String? path;
}

/// Access to local music on Android.
///
/// Android does not let apps scan arbitrary folders without asking. This class
/// asks for the audio permission, opens Android's system folder picker, and
/// reads the music folders from Android's media database (MediaStore) through
/// the app's native side (`mycadence/android` in `MainActivity.kt`).
class AndroidMedia {
  AndroidMedia({MethodChannel? channel, bool? android})
    : _channel = channel ?? const MethodChannel('mycadence/android'),
      _android = android ?? Platform.isAndroid;

  final MethodChannel _channel;
  final bool _android;

  /// Folder names directly under shared storage that never hold user music
  /// that MyCadence may read.
  static const String _privateSegment = '/android/';

  /// Top of the internal storage or an SD card, for example
  /// `/storage/emulated/0` or `/storage/1A2B-3C4D`. Scanning a whole storage
  /// volume is slow and unreliable, so it is never added as a folder.
  static final RegExp _storageRoot = RegExp(
    r'^/storage/(?:emulated/\d+|[^/]+)$',
  );

  /// True when MyCadence may read audio files. Asks for the permission if needed:
  /// `READ_MEDIA_AUDIO` on Android 13 and newer, `READ_EXTERNAL_STORAGE`
  /// before that.
  Future<bool> ensureAccess() async {
    if (!_android) return true;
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
    if (!_android) return const <String>[];
    if (!await ensureAccess()) return const <String>[];
    return musicFolders();
  }

  /// Folder paths of the audio files in Android's media database, with nested
  /// folders collapsed to their topmost folder.
  Future<List<String>> musicFolders() async {
    if (!_android) return const <String>[];
    try {
      final result = await _channel.invokeMethod<List<Object?>>('audioFolders');
      if (result == null) return const <String>[];
      return collapseFolders(result.whereType<String>());
    } catch (_) {
      return const <String>[];
    }
  }

  /// Opens Android's system folder picker. The user can pick a folder in the
  /// internal storage or on an SD card; the picker answers with the folder's
  /// path. Cloud folders and the top of a storage volume are reported as
  /// [AndroidFolderPickStatus.unsupported] and [AndroidFolderPickStatus.root]
  /// because MyCadence cannot scan them as a folder.
  Future<AndroidFolderPick> pickFolder() async {
    if (!_android) {
      return const AndroidFolderPick(AndroidFolderPickStatus.cancelled);
    }
    try {
      final path = await _channel.invokeMethod<String>('pickFolder');
      if (path == null || path.trim().isEmpty) {
        return const AndroidFolderPick(AndroidFolderPickStatus.cancelled);
      }
      return AndroidFolderPick(AndroidFolderPickStatus.picked, path: path);
    } on PlatformException catch (error) {
      return switch (error.code) {
        'unsupported_folder' => const AndroidFolderPick(
          AndroidFolderPickStatus.unsupported,
        ),
        'root_folder' => const AndroidFolderPick(AndroidFolderPickStatus.root),
        // The picker is already open (a second tap); nothing to add.
        'picker_pending' => const AndroidFolderPick(
          AndroidFolderPickStatus.cancelled,
        ),
        _ => const AndroidFolderPick(AndroidFolderPickStatus.failed),
      };
    } catch (_) {
      return const AndroidFolderPick(AndroidFolderPickStatus.failed);
    }
  }

  /// Opens the system settings page of MyCadence, where the user can allow
  /// audio access again after denying it for good.
  Future<bool> openAppSettings() async {
    if (!_android) return false;
    try {
      final opened = await _channel.invokeMethod<bool>('openAppSettings');
      return opened ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Storage roots the folder browser offers: the internal storage and any SD
  /// card found in [knownFolders], in the environment or in `/storage`.
  /// [exists] tells whether a root is a folder on this device; tests replace
  /// it.
  static Future<List<String>> storageRoots(
    Iterable<String> knownFolders, {
    bool Function(String path)? exists,
  }) async {
    bool has(String path) {
      if (exists != null) return exists(path);
      try {
        return Directory(path).existsSync();
      } catch (_) {
        return false;
      }
    }

    final roots = <String>[];
    void add(String raw) {
      final clean = _cleanRoot(raw);
      if (clean == null || roots.contains(clean) || !has(clean)) return;
      roots.add(clean);
    }

    for (final folder in knownFolders) {
      final match = _rootPrefix.firstMatch(folder.trim());
      if (match != null) add(match.group(0)!);
    }
    add(kAndroidInternalStorage);
    final environment = Platform.environment['EXTERNAL_STORAGE'];
    if (environment != null) add(environment);
    try {
      for (final entity in Directory('/storage').listSync(followLinks: false)) {
        if (entity is Directory) add(entity.path);
      }
    } catch (_) {
      // Listing /storage is not allowed on every Android version.
    }
    roots.sort((a, b) {
      final aInternal = a == kAndroidInternalStorage ? 0 : 1;
      final bInternal = b == kAndroidInternalStorage ? 0 : 1;
      if (aInternal != bInternal) return aInternal - bInternal;
      return a.toLowerCase().compareTo(b.toLowerCase());
    });
    return roots;
  }

  static final RegExp _rootPrefix = RegExp(r'^/storage/(?:emulated/\d+|[^/]+)');

  /// Normalizes a storage root path and drops paths that are not a volume.
  static String? _cleanRoot(String raw) {
    var value = p.posix.normalize(raw.trim());
    if (!value.startsWith('/')) return null;
    while (value.length > 1 && value.endsWith('/')) {
      value = value.substring(0, value.length - 1);
    }
    if (value == '/storage' ||
        value == '/storage/emulated' ||
        value == '/storage/self') {
      return null;
    }
    return value;
  }

  /// Keeps only topmost folders: a folder inside another listed folder is
  /// dropped, storage roots and app-private folders under Android/data are
  /// skipped.
  static List<String> collapseFolders(Iterable<String> folders) {
    final unique = <String>{
      for (final folder in folders)
        if (folder.trim().isNotEmpty) p.posix.normalize(folder.trim()),
    }.toList()..sort((a, b) => a.length.compareTo(b.length));
    final kept = <String>[];
    for (final folder in unique) {
      final key = '${folder.toLowerCase()}/';
      if (key.contains(_privateSegment)) continue;
      if (_storageRoot.hasMatch(folder)) continue;
      if (kept.any((parent) => key.startsWith('${parent.toLowerCase()}/'))) {
        continue;
      }
      kept.add(folder);
    }
    return kept;
  }
}
