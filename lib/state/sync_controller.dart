import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../core/l10n.dart';
import '../services/app_storage.dart';
import '../services/library_sync.dart';
import 'library_controller.dart';
import 'playlist_controller.dart';

/// A sync problem with a message that can be shown to the user.
class SyncException implements Exception {
  const SyncException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Keeps favourites, playlists, history and play counts in step with another
/// MyCadence device through one shared folder (for example a cloud drive folder).
///
/// On desktop the folder is a normal path. On Android it is a folder chosen
/// with the system picker; the native side reads and writes the sync file
/// there (`mycadence/sync` in `MainActivity.kt`).
class SyncController extends ChangeNotifier {
  SyncController({
    AppStorage? storage,
    this.library,
    this.playlists,
    bool? android,
    MethodChannel? channel,
    Future<String?> Function()? pickDesktopFolder,
    this.debounceDelay = const Duration(seconds: 6),
  }) : _storage = storage ?? AppStorage(),
       _android = android ?? Platform.isAndroid,
       _channel = channel ?? const MethodChannel('mycadence/sync'),
       _pickDesktopFolder = pickDesktopFolder ?? _defaultPickDesktopFolder;

  final AppStorage _storage;
  final LibraryController? library;
  final PlaylistController? playlists;
  final bool _android;
  final MethodChannel _channel;
  final Future<String?> Function() _pickDesktopFolder;
  final Duration debounceDelay;

  String? _folder;
  DateTime? _lastSyncAt;
  bool _ready = false;
  bool _busy = false;
  bool _syncing = false;
  bool _syncAgain = false;
  bool _disposed = false;
  String? _error;
  String? _message;
  Timer? _debounce;

  bool get isReady => _ready;
  bool get configured => _folder != null && _folder!.isNotEmpty;
  String? get error => _error;
  String? get message => _message;
  bool get busy => _busy;
  DateTime? get lastSyncAt => _lastSyncAt;

  /// Short display name of the chosen folder, for example `MyCadence`.
  String get folderLabel {
    final folder = _folder;
    if (folder == null || folder.isEmpty) return '';
    if (!_android) {
      try {
        return p.basename(folder.replaceAll(RegExp(r'[\\/]+$'), ''));
      } catch (_) {
        return folder;
      }
    }
    try {
      final decoded = Uri.decodeComponent(folder);
      var segment = decoded;
      final tree = decoded.indexOf('/tree/');
      if (tree >= 0) {
        segment = decoded.substring(tree + '/tree/'.length);
      } else {
        final slash = decoded.lastIndexOf('/');
        if (slash >= 0) segment = decoded.substring(slash + 1);
      }
      final colon = segment.indexOf(':');
      if (colon >= 0) segment = segment.substring(colon + 1);
      final parts = segment
          .split('/')
          .where((part) => part.isNotEmpty)
          .toList();
      if (parts.isEmpty) return tr('Selected folder', 'Gewählter Ordner');
      return parts.last;
    } catch (_) {
      return tr('Selected folder', 'Gewählter Ordner');
    }
  }

  /// Loads the folder setting and syncs once on startup when configured.
  Future<void> initialize() async {
    try {
      _folder = await _storage.loadSyncFolder();
      _lastSyncAt = await _storage.loadSyncLastAt();
    } catch (_) {
      _folder = null;
    }
    library?.addListener(_onLocalChanged);
    playlists?.addListener(_onLocalChanged);
    _ready = true;
    _notify();
    if (configured) unawaited(_initialSync());
  }

  Future<void> _initialSync() async {
    final library = this.library;
    for (var i = 0; i < 100 && !_disposed; i++) {
      if (library == null || library.isReady) break;
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    if (_disposed) return;
    await syncNow();
  }

  /// Lets the user pick the shared folder and syncs right away.
  Future<void> chooseFolder() async {
    if (_busy) return;
    _busy = true;
    _error = null;
    _message = null;
    _notify();
    String? folder;
    try {
      folder = _android
          ? await _channel.invokeMethod<String>('pickFolder')
          : await _pickDesktopFolder();
    } on MissingPluginException {
      _error = tr(
        'Sync is not supported on this device.',
        'Der Abgleich wird auf diesem Gerät nicht unterstützt.',
      );
    } on PlatformException catch (error) {
      _error = _platformSyncError(
        error,
        tr(
          'The folder could not be selected.',
          'Der Ordner konnte nicht gewählt werden.',
        ),
      );
    } catch (_) {
      _error = tr(
        'The folder could not be selected.',
        'Der Ordner konnte nicht gewählt werden.',
      );
    }
    _busy = false;
    if (folder == null || folder.trim().isEmpty) {
      _notify();
      return;
    }
    _folder = folder.trim();
    await _storage.saveSyncFolder(_folder);
    await syncNow(manual: true);
  }

  /// Forgets the folder; the files in it stay untouched.
  Future<void> clearFolder() async {
    _folder = null;
    _error = null;
    _message = null;
    _debounce?.cancel();
    _debounce = null;
    await _storage.saveSyncFolder(null);
    _notify();
  }

  /// Called when the app returns to the foreground: picks up changes made on
  /// the other device.
  void onResumed() {
    if (!configured || _disposed) return;
    unawaited(syncNow());
  }

  /// Reads local data and the shared file, merges both and writes the result
  /// to both sides. [manual] shows a short confirmation in the settings.
  Future<void> syncNow({bool manual = false}) async {
    final folder = _folder;
    if (folder == null || folder.isEmpty || _disposed) return;
    if (_syncing) {
      _syncAgain = true;
      return;
    }
    if ((library?.isScanning ?? false) && !manual) {
      // The library is still being read; its end-of-scan change triggers a
      // new debounced sync.
      return;
    }
    _syncing = true;
    _busy = true;
    _error = null;
    if (manual) _message = null;
    _notify();
    try {
      final local = await _localData();
      final raw = await _readRemote(folder);
      SyncData? remote;
      if (raw != null && raw.trim().isNotEmpty) {
        remote = SyncData.tryParse(raw);
        if (remote == null) {
          throw SyncException(
            tr(
              'The file in the sync folder is not a MyCadence sync file.',
              'Die Datei im Abgleich-Ordner ist keine MyCadence-Abgleichdatei.',
            ),
          );
        }
      }
      final merged = remote == null ? local : mergeSyncData(local, remote);
      if (!syncDataEquals(merged, local)) {
        await _applyLocal(merged);
      }
      if (remote == null || !syncDataEquals(merged, remote)) {
        await _writeRemote(folder, merged.encode());
      }
      _lastSyncAt = DateTime.now();
      await _storage.saveSyncLastAt(_lastSyncAt!);
      if (manual) _message = tr('Synced.', 'Abgeglichen.');
    } on SyncException catch (error) {
      _error = error.message;
    } catch (_) {
      _error = tr(
        'Sync failed. Check that the folder is reachable.',
        'Abgleich fehlgeschlagen. Prüfe, ob der Ordner erreichbar ist.',
      );
    } finally {
      _syncing = false;
      _busy = false;
      _notify();
      if (_syncAgain && !_disposed) {
        _syncAgain = false;
        unawaited(syncNow());
      }
    }
  }

  Future<SyncData> _localData() async {
    return SyncData(
      favorites: await _storage.loadFavorites(),
      recent: await _storage.loadRecentTracks(),
      playlists: await _storage.loadPlaylists(),
      stats: await _storage.loadPlayStats(),
      removedPlaylists: await _storage.loadPlaylistTombstones(),
    );
  }

  Future<void> _applyLocal(SyncData data) async {
    await _storage.saveFavorites(data.favorites);
    await _storage.saveRecentTracks(data.recent);
    await _storage.savePlaylists(data.playlists);
    await _storage.savePlayStats(data.stats);
    await _storage.savePlaylistTombstones(data.removedPlaylists);
    await library?.reloadUserData();
    await playlists?.reload();
  }

  Future<String?> _readRemote(String folder) async {
    if (_android) {
      try {
        return await _channel.invokeMethod<String>('readFile', <String, Object>{
          'folder': folder,
        });
      } on MissingPluginException {
        throw SyncException(
          tr(
            'Sync is not supported on this device.',
            'Der Abgleich wird auf diesem Gerät nicht unterstützt.',
          ),
        );
      } on PlatformException catch (error) {
        throw SyncException(
          _platformSyncError(
            error,
            tr(
              'The folder is no longer reachable. Select it again.',
              'Der Ordner ist nicht mehr erreichbar. Wähle ihn neu.',
            ),
          ),
        );
      }
    }
    try {
      var file = File(p.join(folder, kSyncFileName));
      if (!await file.exists()) {
        // Builds named Rille wrote the sync document under the old file name.
        file = File(p.join(folder, kLegacySyncFileName));
        if (!await file.exists()) return null;
      }
      return await file.readAsString();
    } on FormatException {
      throw SyncException(
        tr('The sync file is damaged.', 'Die Abgleichdatei ist beschädigt.'),
      );
    } on FileSystemException {
      throw SyncException(
        tr(
          'The folder is not reachable. Check that it still exists.',
          'Der Ordner ist nicht erreichbar. Prüfe, ob er noch existiert.',
        ),
      );
    }
  }

  Future<void> _writeRemote(String folder, String content) async {
    if (_android) {
      try {
        final ok = await _channel.invokeMethod<bool>(
          'writeFile',
          <String, Object>{'folder': folder, 'content': content},
        );
        if (ok != true) {
          throw SyncException(
            tr(
              'The sync file could not be written.',
              'Die Abgleichdatei konnte nicht geschrieben werden.',
            ),
          );
        }
        return;
      } on MissingPluginException {
        throw SyncException(
          tr(
            'Sync is not supported on this device.',
            'Der Abgleich wird auf diesem Gerät nicht unterstützt.',
          ),
        );
      } on PlatformException catch (error) {
        throw SyncException(
          _platformSyncError(
            error,
            tr(
              'The sync file could not be written.',
              'Die Abgleichdatei konnte nicht geschrieben werden.',
            ),
          ),
        );
      }
    }
    try {
      final file = File(p.join(folder, kSyncFileName));
      await file.parent.create(recursive: true);
      await file.writeAsString(content, encoding: utf8, flush: true);
    } on FileSystemException {
      throw SyncException(
        tr(
          'The sync file could not be written.',
          'Die Abgleichdatei konnte nicht geschrieben werden.',
        ),
      );
    }
  }

  void _onLocalChanged() {
    if (_disposed || !configured || _syncing || !_ready) return;
    _debounce?.cancel();
    _debounce = Timer(debounceDelay, () {
      _debounce = null;
      if (!_disposed) unawaited(syncNow());
    });
  }

  static Future<String?> _defaultPickDesktopFolder() async {
    final uri = await FilePicker.pickDirectory(
      dialogTitle: tr('Select sync folder', 'Abgleich-Ordner auswählen'),
    );
    if (uri == null) return null;
    final path = uri.scheme == 'file'
        ? uri.toFilePath(windows: Platform.isWindows)
        : uri.path;
    return path.trim().isEmpty ? null : path;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _debounce?.cancel();
    _debounce = null;
    library?.removeListener(_onLocalChanged);
    playlists?.removeListener(_onLocalChanged);
    super.dispose();
  }
}

/// Turns the error codes of the Android sync channel into text in the
/// current UI language; unknown codes fall back to the native message.
String _platformSyncError(PlatformException error, String fallback) {
  switch (error.code) {
    case 'sync_read_failed':
      return tr(
        'The folder is no longer reachable. Select it again.',
        'Der Ordner ist nicht mehr erreichbar. Wähle ihn neu.',
      );
    case 'sync_write_failed':
      return tr(
        'The sync file could not be written.',
        'Die Abgleichdatei konnte nicht geschrieben werden.',
      );
    case 'picker_failed':
      return tr(
        'The folder picker could not be opened.',
        'Die Ordnerauswahl konnte nicht geöffnet werden.',
      );
  }
  return error.message ?? fallback;
}
