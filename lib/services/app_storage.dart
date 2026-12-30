import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/l10n.dart';
import '../models/app_settings.dart';
import '../models/error_log_entry.dart';
import '../models/play_stat.dart';
import '../models/playback_session.dart';
import '../models/playlist.dart';
import '../models/track.dart';
import 'lastfm_service.dart';

/// Summary of a restored user backup.
class BackupImportResult {
  const BackupImportResult({
    required this.favorites,
    required this.playlists,
    required this.recent,
    required this.settings,
  });

  final int favorites;
  final int playlists;
  final int recent;
  final bool settings;

  bool get isEmpty =>
      favorites == 0 && playlists == 0 && recent == 0 && !settings;
}

/// Persists library settings, favourites, history and a compact cache.
class AppStorage {
  AppStorage({Future<Directory> Function()? supportDirectory})
    : _supportDirectory = supportDirectory ?? getApplicationSupportDirectory;

  final Future<Directory> Function() _supportDirectory;

  static const _kFolders = 'mycadence.folders.v1';
  static const _kFoldersConfigured = 'mycadence.foldersConfigured.v1';
  static const _kFavorites = 'mycadence.favorites.v1';
  static const _kRecent = 'mycadence.recent.v1';
  static const _kRecentTracks = 'mycadence.recentTracks.v1';
  static const _kLibraryCache = 'mycadence.libraryCache.v1';
  static const _kVolume = 'mycadence.volume.v1';
  static const _kShuffle = 'mycadence.shuffle.v1';
  static const _kRepeat = 'mycadence.repeat.v1';
  static const _kSettings = 'mycadence.settings.v1';
  static const _kSession = 'mycadence.session.v1';
  static const _kOnlineCovers = 'mycadence.onlineCovers.v1';
  static const _kOnlineCoverMisses = 'mycadence.onlineCoverMisses.v1';
  static const _kPlaylists = 'mycadence.playlists.v1';
  static const _kSpotifyClientId = 'mycadence.spotify.clientId.v1';
  static const _kSpotifyRefreshToken = 'mycadence.spotify.refreshToken.v1';
  static const _kSpotifyAccessToken = 'mycadence.spotify.accessToken.v1';
  static const _kSpotifyExpiresAt = 'mycadence.spotify.expiresAt.v1';
  static const _kPlayStats = 'mycadence.playStats.v1';
  static const _kSyncFolder = 'mycadence.syncFolder.v1';
  static const _kSyncLastAt = 'mycadence.syncLastAt.v1';
  static const _kPlaylistTombstones = 'mycadence.playlistTombstones.v1';
  static const _kLastfmApiKey = 'mycadence.lastfm.apiKey.v1';
  static const _kLastfmApiSecret = 'mycadence.lastfm.apiSecret.v1';
  static const _kLastfmSessionKey = 'mycadence.lastfm.sessionKey.v1';
  static const _kLastfmUsername = 'mycadence.lastfm.username.v1';
  static const _kLastfmPending = 'mycadence.lastfm.pending.v1';
  static const _kErrorLog = 'mycadence.errorLog.v1';

  /// Version of the JSON layout written by [exportUserBackup].
  static const int backupVersion = 1;

  /// Folder and key names used by builds that were called "Rille".
  static const String _legacyVendorFolder = 'de.rille';
  static const String _legacyAppFolder = 'Rille';
  static const String _legacyKeyPrefix = 'rille.';
  static const String _keyPrefix = 'mycadence.';
  static const String _diskKeyPrefix = 'flutter.';
  static const String _prefsFileName = 'shared_preferences.json';

  /// Moves data from builds named "Rille" to the new name.
  ///
  /// Call once at startup before anything reads preferences. On Windows the
  /// app data folder changed with the name: files that are missing under the
  /// new name are copied from the old folder (covers, the yt-dlp helper,
  /// `window.ini`) and stored values that are missing are taken over from the
  /// old preferences file. Existing data under the new name wins; stored
  /// values with the old key prefix move to the new prefix.
  static Future<void> migrateLegacyName({
    Future<Directory> Function()? supportDirectory,
    Map<String, String>? environment,
    bool? isWindows,
  }) async {
    File? legacyPrefs;
    if (isWindows ?? Platform.isWindows) {
      legacyPrefs = await _mergeLegacyFolder(
        supportDirectory ?? getApplicationSupportDirectory,
        environment ?? Platform.environment,
      );
    }
    await _migrateLegacyPrefs(legacyPrefs);
  }

  /// Copies files of the old app data folder that are missing in the new
  /// folder and returns the old preferences file, if there is one.
  static Future<File?> _mergeLegacyFolder(
    Future<Directory> Function() supportDirectory,
    Map<String, String> environment,
  ) async {
    final appData = environment['APPDATA'];
    if (appData == null || appData.isEmpty) return null;
    final legacy = Directory(
      p.join(appData, _legacyVendorFolder, _legacyAppFolder),
    );
    if (!await legacy.exists()) return null;
    final legacyPrefs = File(p.join(legacy.path, _prefsFileName));
    try {
      final target = await supportDirectory();
      await for (final entity in legacy.list(
        recursive: true,
        followLinks: false,
      )) {
        final dest = p.join(
          target.path,
          p.relative(entity.path, from: legacy.path),
        );
        if (entity is Directory) {
          await Directory(dest).create(recursive: true);
        } else if (entity is File) {
          final file = File(dest);
          if (!await file.exists()) {
            await Directory(p.dirname(dest)).create(recursive: true);
            await entity.copy(dest);
          }
        }
      }
    } catch (_) {
      // A failed copy only means parts of the old data are not carried over.
    }
    return legacyPrefs;
  }

  static Future<void> _migrateLegacyPrefs(File? legacyPrefs) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      // 1. Values already stored under the old prefix in the new data store.
      final legacyKeys = prefs
          .getKeys()
          .where((key) => key.startsWith(_legacyKeyPrefix))
          .toList(growable: false);
      for (final key in legacyKeys) {
        final newKey = _newKey(key);
        if (!prefs.containsKey(newKey)) {
          await _setPref(prefs, newKey, prefs.get(key));
        }
        await prefs.remove(key);
      }
      // 2. Values from the old preferences file that are still missing, for
      // example when the new folder got its own preferences file first.
      if (legacyPrefs == null || !await legacyPrefs.exists()) return;
      final decoded = jsonDecode(await legacyPrefs.readAsString());
      if (decoded is! Map) return;
      for (final entry in decoded.entries) {
        final key = entry.key;
        if (key is! String) continue;
        // The Windows preferences file prefixes every key with `flutter.`.
        final dartKey = key.startsWith(_diskKeyPrefix)
            ? key.substring(_diskKeyPrefix.length)
            : key;
        if (!dartKey.startsWith(_legacyKeyPrefix)) continue;
        final newKey = _newKey(dartKey);
        if (!prefs.containsKey(newKey)) {
          await _setPref(prefs, newKey, entry.value);
        }
      }
    } catch (_) {
      // Unreadable stored values fall back to defaults.
    }
  }

  static String _newKey(String legacyKey) =>
      '$_keyPrefix${legacyKey.substring(_legacyKeyPrefix.length)}';

  static Future<void> _setPref(
    SharedPreferences prefs,
    String key,
    Object? value,
  ) async {
    if (value is String) {
      await prefs.setString(key, value);
    } else if (value is bool) {
      await prefs.setBool(key, value);
    } else if (value is int) {
      await prefs.setInt(key, value);
    } else if (value is double) {
      await prefs.setDouble(key, value);
    } else if (value is List) {
      await prefs.setStringList(
        key,
        value.whereType<String>().toList(growable: false),
      );
    }
  }

  /// Accepts backups written under the new name and under "Rille".
  static bool _isAppMarker(Object? value) =>
      value == 'MyCadence' || value == _legacyAppFolder;

  Future<SharedPreferences> get _prefs => SharedPreferences.getInstance();

  Future<List<String>> loadFolders() async {
    return (await _prefs).getStringList(_kFolders) ?? const <String>[];
  }

  /// True once folders were saved (even an empty list), so removing every
  /// folder is remembered and the Music folder is not detected again.
  Future<bool> loadFoldersConfigured() async {
    return (await _prefs).getBool(_kFoldersConfigured) ?? false;
  }

  Future<void> saveFolders(List<String> folders) async {
    final prefs = await _prefs;
    await prefs.setStringList(_kFolders, folders);
    await prefs.setBool(_kFoldersConfigured, true);
  }

  Future<List<String>> loadFavorites() async {
    return (await _prefs).getStringList(_kFavorites) ?? const <String>[];
  }

  Future<void> saveFavorites(Iterable<String> paths) async {
    final prefs = await _prefs;
    await prefs.setStringList(_kFavorites, paths.toList());
  }

  /// Legacy list from builds before history stored full track data.
  Future<List<String>> loadRecentPaths() async {
    return (await _prefs).getStringList(_kRecent) ?? const <String>[];
  }

  Future<void> saveRecentPaths(Iterable<String> paths) async {
    final prefs = await _prefs;
    await prefs.setStringList(_kRecent, paths.toList());
  }

  /// Removes the path-only history of older builds after migrating it.
  Future<void> clearRecentPaths() async {
    final prefs = await _prefs;
    if (prefs.containsKey(_kRecent)) await prefs.remove(_kRecent);
  }

  /// Recently played tracks, newest first. Includes YouTube items.
  Future<List<Track>> loadRecentTracks() async {
    final raw = (await _prefs).getString(_kRecentTracks);
    if (raw == null || raw.isEmpty) return const <Track>[];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const <Track>[];
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(Track.fromJson)
          .toList(growable: false);
    } catch (_) {
      return const <Track>[];
    }
  }

  Future<void> saveRecentTracks(Iterable<Track> tracks) async {
    final prefs = await _prefs;
    final payload = jsonEncode(
      tracks.map((track) => track.toJson()).toList(growable: false),
    );
    await prefs.setString(_kRecentTracks, payload);
  }

  Future<double> loadVolume() async {
    final value = (await _prefs).getDouble(_kVolume);
    if (value == null || value.isNaN) return 0.85;
    return value.clamp(0.0, 1.0);
  }

  Future<void> saveVolume(double value) async {
    final prefs = await _prefs;
    await prefs.setDouble(_kVolume, value);
  }

  Future<bool> loadShuffle() async {
    return (await _prefs).getBool(_kShuffle) ?? false;
  }

  Future<void> saveShuffle(bool value) async {
    final prefs = await _prefs;
    await prefs.setBool(_kShuffle, value);
  }

  Future<int> loadRepeatIndex() async {
    return (await _prefs).getInt(_kRepeat) ?? 0;
  }

  Future<void> saveRepeatIndex(int value) async {
    final prefs = await _prefs;
    await prefs.setInt(_kRepeat, value);
  }

  Future<AppSettings?> loadAppSettings() async {
    final raw = (await _prefs).getString(_kSettings);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      return AppSettings.fromJson(decoded);
    } catch (_) {
      return null;
    }
  }

  Future<void> saveAppSettings(AppSettings settings) async {
    try {
      final prefs = await _prefs;
      await prefs.setString(_kSettings, jsonEncode(settings.toJson()));
    } catch (_) {
      // Settings fall back to defaults on the next start.
    }
  }

  Future<PlaybackSession?> loadSession() async {
    final raw = (await _prefs).getString(_kSession);
    if (raw == null || raw.isEmpty) return null;
    try {
      return PlaybackSession.fromJson(jsonDecode(raw));
    } catch (_) {
      return null;
    }
  }

  Future<void> saveSession(PlaybackSession? session) async {
    try {
      final prefs = await _prefs;
      if (session == null || session.queue.isEmpty) {
        await prefs.remove(_kSession);
      } else {
        await prefs.setString(_kSession, jsonEncode(session.toJson()));
      }
    } catch (_) {
      // A failed session save only means the next start has no queue.
    }
  }

  /// Album id to locally cached cover file path.
  Future<Map<String, String>> loadOnlineCovers() async {
    final raw = (await _prefs).getString(_kOnlineCovers);
    if (raw == null || raw.isEmpty) return <String, String>{};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return <String, String>{};
      final result = <String, String>{};
      decoded.forEach((key, value) {
        if (key is String && value is String) result[key] = value;
      });
      return result;
    } catch (_) {
      return <String, String>{};
    }
  }

  Future<void> saveOnlineCovers(Map<String, String> covers) async {
    try {
      final prefs = await _prefs;
      await prefs.setString(_kOnlineCovers, jsonEncode(covers));
    } catch (_) {
      // Covers are still used for this session.
    }
  }

  /// Album ids for which no online cover was found.
  Future<List<String>> loadOnlineCoverMisses() async {
    return (await _prefs).getStringList(_kOnlineCoverMisses) ??
        const <String>[];
  }

  Future<void> saveOnlineCoverMisses(Iterable<String> albumIds) async {
    try {
      final prefs = await _prefs;
      await prefs.setStringList(
        _kOnlineCoverMisses,
        albumIds.toSet().toList(growable: false),
      );
    } catch (_) {
      // Not fatal: the next run simply tries again.
    }
  }

  /// Saved playlists in their display order.
  Future<List<Playlist>> loadPlaylists() async {
    final raw = (await _prefs).getString(_kPlaylists);
    if (raw == null || raw.isEmpty) return const <Playlist>[];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const <Playlist>[];
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(Playlist.fromJson)
          .where((playlist) => playlist.id.isNotEmpty)
          .toList(growable: false);
    } catch (_) {
      return const <Playlist>[];
    }
  }

  Future<void> savePlaylists(Iterable<Playlist> playlists) async {
    try {
      final prefs = await _prefs;
      await prefs.setString(
        _kPlaylists,
        jsonEncode(
          playlists
              .map((playlist) => playlist.toJson())
              .toList(growable: false),
        ),
      );
    } catch (_) {
      // Lists stay in memory for this session when saving fails.
    }
  }

  Future<String?> loadSpotifyClientId() async {
    final value = (await _prefs).getString(_kSpotifyClientId)?.trim();
    return value == null || value.isEmpty ? null : value;
  }

  /// Saves the Spotify Client ID; null or empty removes it.
  Future<void> saveSpotifyClientId(String? clientId) async {
    final prefs = await _prefs;
    final value = clientId?.trim() ?? '';
    if (value.isEmpty) {
      await prefs.remove(_kSpotifyClientId);
    } else {
      await prefs.setString(_kSpotifyClientId, value);
    }
  }

  Future<String?> loadSpotifyRefreshToken() async {
    final value = (await _prefs).getString(_kSpotifyRefreshToken)?.trim();
    return value == null || value.isEmpty ? null : value;
  }

  Future<String?> loadSpotifyAccessToken() async {
    final value = (await _prefs).getString(_kSpotifyAccessToken)?.trim();
    return value == null || value.isEmpty ? null : value;
  }

  Future<int?> loadSpotifyTokenExpiresAt() async {
    final value = (await _prefs).get(_kSpotifyExpiresAt);
    return value is int ? value : null;
  }

  /// Stores a Spotify session. A null [refreshToken] keeps the saved one.
  Future<void> saveSpotifyTokens({
    required String accessToken,
    required int expiresAtMs,
    String? refreshToken,
  }) async {
    final prefs = await _prefs;
    await prefs.setString(_kSpotifyAccessToken, accessToken);
    await prefs.setInt(_kSpotifyExpiresAt, expiresAtMs);
    if (refreshToken != null && refreshToken.isNotEmpty) {
      await prefs.setString(_kSpotifyRefreshToken, refreshToken);
    }
  }

  /// Removes the stored Spotify session. The Client ID stays saved.
  Future<void> clearSpotifyTokens() async {
    final prefs = await _prefs;
    await prefs.remove(_kSpotifyRefreshToken);
    await prefs.remove(_kSpotifyAccessToken);
    await prefs.remove(_kSpotifyExpiresAt);
  }

  /// Play counts and last-played dates keyed by track path.
  Future<Map<String, PlayStat>> loadPlayStats() async {
    final raw = (await _prefs).getString(_kPlayStats);
    if (raw == null || raw.isEmpty) return <String, PlayStat>{};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return <String, PlayStat>{};
      final result = <String, PlayStat>{};
      decoded.forEach((key, value) {
        if (key is String && value is Map) {
          result[key] = PlayStat.fromJson(value.cast<String, dynamic>());
        }
      });
      return result;
    } catch (_) {
      return <String, PlayStat>{};
    }
  }

  Future<void> savePlayStats(Map<String, PlayStat> stats) async {
    try {
      final prefs = await _prefs;
      await prefs.setString(
        _kPlayStats,
        jsonEncode(stats.map((path, stat) => MapEntry(path, stat.toJson()))),
      );
    } catch (_) {
      // Counts stay in memory for this session when saving fails.
    }
  }

  /// Folder used to sync lists between devices: a path on desktop and a
  /// `content://` folder address on Android.
  Future<String?> loadSyncFolder() async {
    final value = (await _prefs).getString(_kSyncFolder)?.trim();
    return value == null || value.isEmpty ? null : value;
  }

  Future<void> saveSyncFolder(String? folder) async {
    final prefs = await _prefs;
    final value = folder?.trim() ?? '';
    if (value.isEmpty) {
      await prefs.remove(_kSyncFolder);
    } else {
      await prefs.setString(_kSyncFolder, value);
    }
  }

  Future<DateTime?> loadSyncLastAt() async {
    final raw = (await _prefs).getString(_kSyncLastAt);
    return raw == null ? null : DateTime.tryParse(raw);
  }

  /// Ids of deleted playlists with their deletion time. They travel through
  /// the sync file so the other device deletes the list too instead of
  /// sending it back on the next sync.
  Future<Map<String, DateTime>> loadPlaylistTombstones() async {
    final raw = (await _prefs).getString(_kPlaylistTombstones);
    if (raw == null || raw.isEmpty) return <String, DateTime>{};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return <String, DateTime>{};
      final result = <String, DateTime>{};
      decoded.forEach((key, value) {
        final time = DateTime.tryParse(value?.toString() ?? '');
        if (key is String && key.isNotEmpty && time != null) {
          result[key] = time;
        }
      });
      return result;
    } catch (_) {
      return <String, DateTime>{};
    }
  }

  Future<void> savePlaylistTombstones(Map<String, DateTime> tombstones) async {
    try {
      final prefs = await _prefs;
      if (tombstones.isEmpty) {
        await prefs.remove(_kPlaylistTombstones);
      } else {
        await prefs.setString(
          _kPlaylistTombstones,
          jsonEncode(
            tombstones.map((id, time) => MapEntry(id, time.toIso8601String())),
          ),
        );
      }
    } catch (_) {
      // The deletion still reaches the other device on a later sync.
    }
  }

  Future<void> addPlaylistTombstone(String id, {DateTime? at}) async {
    if (id.isEmpty) return;
    final tombstones = await loadPlaylistTombstones();
    tombstones[id] = at ?? DateTime.now();
    await savePlaylistTombstones(tombstones);
  }

  Future<void> saveSyncLastAt(DateTime value) async {
    try {
      await (await _prefs).setString(_kSyncLastAt, value.toIso8601String());
    } catch (_) {
      // Only the status line loses its date.
    }
  }

  /// Last.fm API key and shared secret entered by the user.
  Future<({String apiKey, String apiSecret})?> loadLastfmCredentials() async {
    final prefs = await _prefs;
    final key = prefs.getString(_kLastfmApiKey)?.trim() ?? '';
    final secret = prefs.getString(_kLastfmApiSecret)?.trim() ?? '';
    if (key.isEmpty || secret.isEmpty) return null;
    return (apiKey: key, apiSecret: secret);
  }

  Future<void> saveLastfmCredentials(String apiKey, String apiSecret) async {
    final prefs = await _prefs;
    await prefs.setString(_kLastfmApiKey, apiKey.trim());
    await prefs.setString(_kLastfmApiSecret, apiSecret.trim());
  }

  Future<({String key, String username})?> loadLastfmSession() async {
    final prefs = await _prefs;
    final key = prefs.getString(_kLastfmSessionKey)?.trim() ?? '';
    if (key.isEmpty) return null;
    return (
      key: key,
      username: prefs.getString(_kLastfmUsername)?.trim() ?? '',
    );
  }

  Future<void> saveLastfmSession(String key, String username) async {
    final prefs = await _prefs;
    await prefs.setString(_kLastfmSessionKey, key);
    await prefs.setString(_kLastfmUsername, username);
  }

  Future<void> clearLastfmSession() async {
    final prefs = await _prefs;
    await prefs.remove(_kLastfmSessionKey);
    await prefs.remove(_kLastfmUsername);
  }

  /// Played tracks that still have to be sent to Last.fm.
  Future<List<ScrobbleEntry>> loadLastfmPending() async {
    final raw = (await _prefs).getStringList(_kLastfmPending) ?? const [];
    final result = <ScrobbleEntry>[];
    for (final line in raw) {
      try {
        final decoded = jsonDecode(line);
        if (decoded is Map) {
          final entry = ScrobbleEntry.tryFromJson(
            decoded.cast<String, dynamic>(),
          );
          if (entry != null) result.add(entry);
        }
      } catch (_) {
        // Skip a broken queue entry.
      }
    }
    return result;
  }

  Future<void> saveLastfmPending(List<ScrobbleEntry> entries) async {
    try {
      final prefs = await _prefs;
      await prefs.setStringList(
        _kLastfmPending,
        entries.map((entry) => jsonEncode(entry.toJson())).toList(),
      );
    } catch (_) {
      // The queue stays in memory for this session.
    }
  }

  /// Local problem log, oldest entry first.
  Future<List<ErrorLogEntry>> loadErrorLog() async {
    final raw = (await _prefs).getString(_kErrorLog);
    if (raw == null || raw.isEmpty) return const <ErrorLogEntry>[];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const <ErrorLogEntry>[];
      return decoded
          .map(ErrorLogEntry.tryFromJson)
          .whereType<ErrorLogEntry>()
          .toList(growable: false);
    } catch (_) {
      return const <ErrorLogEntry>[];
    }
  }

  Future<void> saveErrorLog(Iterable<ErrorLogEntry> entries) async {
    try {
      final prefs = await _prefs;
      await prefs.setString(
        _kErrorLog,
        jsonEncode(
          entries.map((entry) => entry.toJson()).toList(growable: false),
        ),
      );
    } catch (_) {
      // The log stays in memory for this session when saving fails.
    }
  }

  /// Writes favourites, history, playlists, settings and playback settings
  /// into one readable JSON document. Library folders stay untouched.
  Future<String> exportUserBackup() async {
    final prefs = await _prefs;
    final data = <String, dynamic>{
      'app': 'MyCadence',
      'version': backupVersion,
      'exportedAt': DateTime.now().toIso8601String(),
      'favorites': prefs.getStringList(_kFavorites) ?? <String>[],
      'recentTracks': prefs.getString(_kRecentTracks),
      'playlists': prefs.getString(_kPlaylists),
      'settings': prefs.getString(_kSettings),
      'volume': prefs.getDouble(_kVolume),
      'shuffle': prefs.getBool(_kShuffle),
      'repeat': prefs.getInt(_kRepeat),
      'playStats': prefs.getString(_kPlayStats),
    };
    return const JsonEncoder.withIndent('  ').convert(data);
  }

  /// Restores a document written by [exportUserBackup].
  ///
  /// Throws a [FormatException] when [raw] is not a MyCadence backup. Parts that
  /// are missing or broken are skipped; the result tells what was restored.
  Future<BackupImportResult> importUserBackup(String raw) async {
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } catch (_) {
      throw FormatException(
        tr(
          'The file is not a valid backup.',
          'Die Datei ist keine gültige Sicherung.',
        ),
      );
    }
    if (decoded is! Map || !_isAppMarker(decoded['app'])) {
      throw FormatException(
        tr(
          'The file is not a MyCadence backup.',
          'Die Datei ist keine MyCadence-Sicherung.',
        ),
      );
    }
    final version = decoded['version'];
    if (version is! int || version < 1 || version > backupVersion) {
      throw FormatException(
        tr(
          'This backup comes from a newer version of MyCadence.',
          'Diese Sicherung stammt aus einer neueren Version von MyCadence.',
        ),
      );
    }

    final prefs = await _prefs;
    var favorites = 0;
    var playlists = 0;
    var recent = 0;
    var settings = false;

    final rawFavorites = decoded['favorites'];
    if (rawFavorites is List) {
      final values = rawFavorites.whereType<String>().toList(growable: false);
      await prefs.setStringList(_kFavorites, values);
      favorites = values.length;
    }

    final rawRecent = decoded['recentTracks'];
    if (rawRecent is String && _isJsonList(rawRecent)) {
      await prefs.setString(_kRecentTracks, rawRecent);
      recent = (jsonDecode(rawRecent) as List).length;
    }

    final rawPlaylists = decoded['playlists'];
    if (rawPlaylists is String && _isJsonList(rawPlaylists)) {
      final list = jsonDecode(rawPlaylists) as List;
      final valid = list.whereType<Map<String, dynamic>>().toList();
      await prefs.setString(_kPlaylists, jsonEncode(valid));
      playlists = valid.length;
    }

    final rawSettings = decoded['settings'];
    if (rawSettings is String && _isJsonMap(rawSettings)) {
      await prefs.setString(_kSettings, rawSettings);
      settings = true;
    }

    final volume = decoded['volume'];
    if (volume is num && volume.isFinite) {
      await prefs.setDouble(_kVolume, volume.toDouble().clamp(0.0, 1.0));
    }
    final shuffle = decoded['shuffle'];
    if (shuffle is bool) await prefs.setBool(_kShuffle, shuffle);
    final repeat = decoded['repeat'];
    if (repeat is int && repeat >= 0 && repeat <= 2) {
      await prefs.setInt(_kRepeat, repeat);
    }
    final rawStats = decoded['playStats'];
    if (rawStats is String && _isJsonMap(rawStats)) {
      await prefs.setString(_kPlayStats, rawStats);
    }

    return BackupImportResult(
      favorites: favorites,
      playlists: playlists,
      recent: recent,
      settings: settings,
    );
  }

  bool _isJsonList(String raw) {
    try {
      return jsonDecode(raw) is List;
    } catch (_) {
      return false;
    }
  }

  bool _isJsonMap(String raw) {
    try {
      return jsonDecode(raw) is Map;
    } catch (_) {
      return false;
    }
  }

  Future<String> coverCacheDir() async {
    final support = await _supportDirectory();
    final directory = Directory(p.join(support.path, 'covers'));
    await directory.create(recursive: true);
    return directory.path;
  }

  Future<List<Track>?> loadLibraryCache(List<String> folders) async {
    final raw = (await _prefs).getString(_kLibraryCache);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      if (decoded['version'] != 1) return null;
      final storedFolders = (decoded['folders'] as List<dynamic>? ?? const [])
          .whereType<String>()
          .toList();
      if (!_sameFolders(storedFolders, folders)) return null;
      final rawTracks = decoded['tracks'];
      if (rawTracks is! List) return null;
      return rawTracks
          .whereType<Map<String, dynamic>>()
          .map(Track.fromJson)
          .toList(growable: false);
    } catch (_) {
      return null;
    }
  }

  Future<void> saveLibraryCache(
    List<String> folders,
    List<Track> tracks,
  ) async {
    try {
      final payload = jsonEncode(<String, dynamic>{
        'version': 1,
        'folders': folders,
        'tracks': tracks.map((track) => track.toJson()).toList(),
      });
      final prefs = await _prefs;
      await prefs.setString(_kLibraryCache, payload);
    } catch (_) {
      // A missing cache only means the next start scans again.
    }
  }

  bool _sameFolders(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    final left = a.map((path) => path.toLowerCase()).toSet();
    final right = b.map((path) => path.toLowerCase()).toSet();
    return left.length == right.length && left.containsAll(right);
  }
}
