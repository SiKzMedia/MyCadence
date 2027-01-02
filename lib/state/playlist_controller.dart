import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../core/l10n.dart';
import '../models/playlist.dart';
import '../models/track.dart';
import '../services/app_storage.dart';
import '../services/m3u_service.dart';

/// Outcome of reading an M3U file into a new playlist.
class PlaylistImportResult {
  const PlaylistImportResult({
    this.playlist,
    required this.imported,
    required this.skipped,
    this.error,
  });

  final Playlist? playlist;
  final int imported;
  final int skipped;
  final String? error;

  bool get ok => playlist != null;
}

/// Owns the user's playlists and stores every change.
class PlaylistController extends ChangeNotifier {
  PlaylistController({this.storage});

  final AppStorage? storage;
  final Random _random = Random();
  List<Playlist> _playlists = <Playlist>[];
  bool _ready = false;
  bool _disposed = false;
  int _counter = 0;

  List<Playlist> get playlists => List<Playlist>.unmodifiable(_playlists);
  bool get isReady => _ready;

  Playlist? playlistById(String id) {
    for (final playlist in _playlists) {
      if (playlist.id == id) return playlist;
    }
    return null;
  }

  bool containsTrack(String playlistId, String trackPath) {
    final playlist = playlistById(playlistId);
    if (playlist == null) return false;
    return playlist.tracks.any((track) => track.path == trackPath);
  }

  /// Number of playlists that contain [track].
  int countForTrack(Track track) {
    return _playlists
        .where((playlist) => playlist.tracks.any((t) => t.path == track.path))
        .length;
  }

  /// Loads saved playlists once on startup.
  Future<void> initialize() async {
    await reload();
    _ready = true;
    _notify();
  }

  /// Reads the playlists from storage again, for example after a backup was
  /// restored.
  Future<void> reload() async {
    final storage = this.storage;
    if (storage == null) {
      _notify();
      return;
    }
    try {
      _playlists = List<Playlist>.of(await storage.loadPlaylists());
    } catch (_) {
      _playlists = <Playlist>[];
    }
    _notify();
  }

  /// Returns [base] as a playlist name that is not used yet, adding a number
  /// in brackets when the name already exists.
  String uniqueName(String base) => _uniqueName(_cleanName(base));

  /// Creates a new playlist at the end of the list.
  Future<Playlist?> create(
    String name, {
    List<Track> tracks = const <Track>[],
  }) async {
    final now = DateTime.now();
    final seen = <String>{};
    final entries = <Track>[];
    for (final track in tracks) {
      if (seen.add(track.path)) entries.add(track);
    }
    final playlist = Playlist(
      id: _newId(now),
      name: _cleanName(name),
      tracks: List<Track>.unmodifiable(entries),
      createdAt: now,
      updatedAt: now,
    );
    _playlists = <Playlist>[..._playlists, playlist];
    await _persist();
    _notify();
    return playlist;
  }

  Future<bool> rename(String playlistId, String name) async {
    final index = _playlists.indexWhere((item) => item.id == playlistId);
    if (index < 0) return false;
    final clean = _cleanName(name);
    final playlist = _playlists[index];
    if (playlist.name == clean) return true;
    _replace(index, playlist.copyWith(name: clean, updatedAt: DateTime.now()));
    await _persist();
    _notify();
    return true;
  }

  Future<void> delete(String playlistId) async {
    final before = _playlists.length;
    _playlists = _playlists.where((item) => item.id != playlistId).toList();
    if (_playlists.length == before) return;
    // Remember the deletion so the shared folder does not bring the list
    // back from the other device.
    await storage?.addPlaylistTombstone(playlistId);
    await _persist();
    _notify();
  }

  /// Adds [track] at the end. Returns 1 when it was added, 0 when the track
  /// is already in the playlist or the playlist does not exist.
  Future<int> addTrack(String playlistId, Track track) async {
    final index = _playlists.indexWhere((item) => item.id == playlistId);
    if (index < 0) return 0;
    final playlist = _playlists[index];
    if (playlist.tracks.any((item) => item.path == track.path)) return 0;
    _replace(
      index,
      playlist.copyWith(
        tracks: List<Track>.unmodifiable(<Track>[...playlist.tracks, track]),
        updatedAt: DateTime.now(),
      ),
    );
    await _persist();
    _notify();
    return 1;
  }

  Future<void> removeTrackAt(String playlistId, int index) async {
    final playlistIndex = _playlists.indexWhere(
      (item) => item.id == playlistId,
    );
    if (playlistIndex < 0) return;
    final playlist = _playlists[playlistIndex];
    if (index < 0 || index >= playlist.tracks.length) return;
    final tracks = List<Track>.of(playlist.tracks)..removeAt(index);
    _replace(
      playlistIndex,
      playlist.copyWith(
        tracks: List<Track>.unmodifiable(tracks),
        updatedAt: DateTime.now(),
      ),
    );
    await _persist();
    _notify();
  }

  /// Moves a track inside a playlist. [newIndex] follows the convention of a
  /// reorderable list: it names the position before the track is removed.
  Future<void> moveTrack(String playlistId, int oldIndex, int newIndex) async {
    final playlistIndex = _playlists.indexWhere(
      (item) => item.id == playlistId,
    );
    if (playlistIndex < 0) return;
    final playlist = _playlists[playlistIndex];
    final tracks = List<Track>.of(playlist.tracks);
    if (oldIndex < 0 || oldIndex >= tracks.length) return;
    var target = newIndex > oldIndex ? newIndex - 1 : newIndex;
    target = target.clamp(0, tracks.length - 1);
    if (target == oldIndex) return;
    final moved = tracks.removeAt(oldIndex);
    tracks.insert(target, moved);
    _replace(
      playlistIndex,
      playlist.copyWith(
        tracks: List<Track>.unmodifiable(tracks),
        updatedAt: DateTime.now(),
      ),
    );
    await _persist();
    _notify();
  }

  /// Resolves local entries against the library and keeps YouTube entries.
  /// Entries whose file is gone are left out.
  List<Track> resolveTracks(
    Playlist playlist,
    Track? Function(String path) lookup,
  ) {
    final result = <Track>[];
    final seen = <String>{};
    for (final entry in playlist.tracks) {
      final track = entry.isYouTube ? entry : lookup(entry.path);
      if (track != null && seen.add(track.path)) result.add(track);
    }
    return result;
  }

  /// Reads an M3U file and creates a new playlist from the matching tracks.
  Future<PlaylistImportResult> importM3uFile(
    String filePath, {
    Iterable<Track> libraryTracks = const <Track>[],
  }) async {
    try {
      final file = File(filePath);
      if (!await file.exists()) {
        return PlaylistImportResult(
          imported: 0,
          skipped: 0,
          error: tr(
            'The file was not found.',
            'Die Datei wurde nicht gefunden.',
          ),
        );
      }
      final content = utf8.decode(
        await file.readAsBytes(),
        allowMalformed: true,
      );
      final result = await importM3uContent(
        content,
        baseDirectory: p.dirname(filePath),
        libraryTracks: libraryTracks,
        name: p.basenameWithoutExtension(filePath),
      );
      return result;
    } catch (_) {
      return PlaylistImportResult(
        imported: 0,
        skipped: 0,
        error: tr(
          'The M3U file could not be read.',
          'Die M3U-Datei konnte nicht gelesen werden.',
        ),
      );
    }
  }

  /// Creates a new playlist from M3U text.
  Future<PlaylistImportResult> importM3uContent(
    String content, {
    String? baseDirectory,
    Iterable<Track> libraryTracks = const <Track>[],
    String? name,
  }) async {
    final byKey = <String, Track>{};
    for (final track in libraryTracks) {
      if (track.isYouTube) continue;
      byKey[_key(track.path)] = track;
    }
    final entries = M3uService.parse(content, baseDirectory: baseDirectory);
    final tracks = <Track>[];
    final seen = <String>{};
    var skipped = 0;
    for (final entry in entries) {
      final match = byKey[_key(entry.path)];
      if (match == null || !seen.add(match.path)) {
        skipped++;
        continue;
      }
      tracks.add(match);
    }
    if (tracks.isEmpty) {
      return PlaylistImportResult(
        imported: 0,
        skipped: skipped,
        error: entries.isEmpty
            ? tr(
                'The file contains no tracks.',
                'Die Datei enthält keine Titel.',
              )
            : tr(
                'None of the tracks are in your library.',
                'Keiner der Titel ist in deiner Bibliothek.',
              ),
      );
    }
    final baseName = _cleanName(
      name ?? tr('Imported list', 'Importierte Liste'),
    );
    final playlist = await create(_uniqueName(baseName), tracks: tracks);
    return PlaylistImportResult(
      playlist: playlist,
      imported: tracks.length,
      skipped: skipped,
    );
  }

  /// M3U text for the playlist, or null when it is missing or has no local
  /// tracks.
  String? buildM3uExport(String playlistId) {
    final playlist = playlistById(playlistId);
    if (playlist == null) return null;
    if (!playlist.tracks.any((track) => track.isLocal)) return null;
    return M3uService.build(playlist.tracks);
  }

  /// Writes the playlist as M3U file to [filePath]. Returns null on success
  /// or an error message in the active UI language.
  Future<String?> exportM3uFile(String playlistId, String filePath) async {
    if (playlistById(playlistId) == null) {
      return tr(
        'The playlist was not found.',
        'Die Wiedergabeliste wurde nicht gefunden.',
      );
    }
    final content = buildM3uExport(playlistId);
    if (content == null) {
      return tr(
        'The list contains no local tracks.',
        'Die Liste enthält keine lokalen Titel.',
      );
    }
    try {
      final file = File(filePath);
      await file.parent.create(recursive: true);
      await file.writeAsString(content, encoding: utf8, flush: true);
      return null;
    } catch (_) {
      return tr(
        'The M3U file could not be saved.',
        'Die M3U-Datei konnte nicht gespeichert werden.',
      );
    }
  }

  String _uniqueName(String base) {
    final names = _playlists.map((item) => item.name.toLowerCase()).toSet();
    if (!names.contains(base.toLowerCase())) return base;
    var suffix = 2;
    while (names.contains('$base ($suffix)'.toLowerCase())) {
      suffix++;
    }
    return '$base ($suffix)';
  }

  String _cleanName(String raw) {
    final value = raw.trim().replaceAll(RegExp(r'\s+'), ' ');
    return value.isEmpty ? tr('New playlist', 'Neue Wiedergabeliste') : value;
  }

  String _newId(DateTime now) {
    _counter++;
    final stamp = now.microsecondsSinceEpoch.toRadixString(36);
    final random = _random.nextInt(1 << 30).toRadixString(36);
    return 'pl-$stamp-${_counter.toRadixString(36)}-$random';
  }

  String _key(String path) {
    try {
      return p.normalize(p.absolute(path)).toLowerCase();
    } catch (_) {
      return path.toLowerCase();
    }
  }

  void _replace(int index, Playlist playlist) {
    final next = List<Playlist>.of(_playlists);
    next[index] = playlist;
    _playlists = next;
  }

  Future<void> _persist() async {
    final storage = this.storage;
    if (storage == null) return;
    await storage.savePlaylists(_playlists);
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
