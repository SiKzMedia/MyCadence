import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../core/l10n.dart';
import '../models/album.dart';
import '../models/artist.dart';
import '../models/library_index.dart';
import '../models/play_stat.dart';
import '../models/track.dart';
import '../services/app_storage.dart';
import '../services/cover_lookup_service.dart';
import '../services/library_scanner.dart';

enum AddFolderResult {
  added,
  alreadyIncluded,
  insideExisting,
  notFound,
  failed,
}

extension AddFolderResultMessage on AddFolderResult {
  String? get message {
    return switch (this) {
      AddFolderResult.added => null,
      AddFolderResult.alreadyIncluded => tr(
        'This folder is already in your library.',
        'Dieser Ordner ist bereits in deiner Bibliothek.',
      ),
      AddFolderResult.insideExisting => tr(
        'This folder is already included through a parent folder.',
        'Dieser Ordner ist schon über einen übergeordneten Ordner eingebunden.',
      ),
      AddFolderResult.notFound => tr(
        'The folder was not found.',
        'Der Ordner wurde nicht gefunden.',
      ),
      AddFolderResult.failed => tr(
        'The folder could not be added.',
        'Der Ordner konnte nicht hinzugefügt werden.',
      ),
    };
  }
}

/// Owns the scanned library, folder list, favourites, history and covers.
class LibraryController extends ChangeNotifier {
  LibraryController({
    LibraryScanner? scanner,
    AppStorage? storage,
    CoverLookupService? coverLookup,
    bool autoFetchOnlineCovers = true,
    bool autoWatch = true,
    this.coverThrottle = const Duration(milliseconds: 220),
    this.discoverAndroidFolders,
  }) : _scanner = scanner ?? const LibraryScanner(),
       _storage = storage ?? AppStorage(),
       _coverLookup = coverLookup ?? CoverLookupService(),
       _onlineCoversEnabled = autoFetchOnlineCovers,
       _watchEnabled = autoWatch;

  final LibraryScanner _scanner;
  final AppStorage _storage;
  final CoverLookupService _coverLookup;
  final Duration coverThrottle;

  List<String> _folders = <String>[];
  List<Track> _tracks = <Track>[];
  LibraryIndex _index = buildLibraryIndex(const <Track>[]);
  final Set<String> _favorites = <String>{};
  final List<Track> _recentTracks = <Track>[];
  List<String> _legacyRecentPaths = <String>[];
  bool _legacyMerged = false;
  final Map<String, String> _onlineCovers = <String, String>{};
  final Set<String> _onlineCoverMisses = <String>{};
  final Map<String, PlayStat> _playStats = <String, PlayStat>{};

  bool _ready = false;
  bool _scanning = false;
  bool _hasScannedOnce = false;
  String? _error;
  int _scanToken = 0;
  bool _disposed = false;
  int _totalSizeBytes = 0;
  Duration _totalDuration = Duration.zero;

  final bool _watchEnabled;

  /// Finds the music folders on Android on the first start. Null on desktop
  /// and in tests.
  final Future<List<String>> Function()? discoverAndroidFolders;
  final List<StreamSubscription<FileSystemEvent>> _watchers =
      <StreamSubscription<FileSystemEvent>>[];
  Timer? _watchTimer;
  bool _watchPending = false;

  bool _onlineCoversEnabled;
  bool _fetchingCovers = false;
  int _coverRunFetched = 0;
  int _coverToken = 0;

  List<String> get folders => List.unmodifiable(_folders);
  List<Track> get tracks => _tracks;
  List<Album> get albums => _index.albums;
  List<Artist> get artists => _index.artists;
  int get totalSizeBytes => _totalSizeBytes;
  Duration get totalDuration => _totalDuration;
  int get favoriteCount =>
      _tracks.where((track) => _favorites.contains(track.path)).length;
  bool get isReady => _ready;
  bool get isScanning => _scanning;
  bool get hasScannedOnce => _hasScannedOnce;
  String? get scanError => _error;
  bool get isLoading => !_ready || (_scanning && !_hasScannedOnce);
  bool get isEmpty => _ready && !_scanning && _tracks.isEmpty && !isLoading;
  bool get hasFolders => _folders.isNotEmpty;

  /// Recently played tracks, newest first. Local entries are resolved against
  /// the current library; YouTube entries come from the stored history.
  List<Track> get recentTracks {
    final result = <Track>[];
    for (final entry in _recentTracks) {
      if (entry.isYouTube) {
        result.add(entry);
      } else {
        final current = trackByPath(entry.path);
        if (current != null) result.add(current);
      }
    }
    return List<Track>.unmodifiable(result);
  }

  /// Albums and single tracks that still have no cover art.
  int get missingCoverCount =>
      _index.albums.where((album) => album.coverPath == null).length;
  bool get isFetchingCovers => _fetchingCovers;
  int get fetchedCoverCount => _coverRunFetched;
  int get onlineCoverCount => _onlineCovers.length;
  bool get onlineCoversEnabled => _onlineCoversEnabled;

  Album? albumById(String id) => _index.albumById[id];

  Artist? artistByName(String name) {
    for (final artist in _index.artists) {
      if (artist.name == name) return artist;
    }
    return null;
  }

  Track? trackByPath(String path) {
    for (final track in _tracks) {
      if (track.path == path) return track;
    }
    return null;
  }

  List<Track> tracksForAlbum(Album album) => album.tracks;

  /// Loads saved settings, auto-detects the Music folder on first run
  /// (Android's media library or the Windows Music folder) and restores the
  /// cached library before refreshing it in the background.
  Future<void> initialize() async {
    final storedFolders = await _storage.loadFolders();
    _favorites
      ..clear()
      ..addAll(await _storage.loadFavorites());
    _recentTracks
      ..clear()
      ..addAll(await _storage.loadRecentTracks());
    _legacyRecentPaths = await _storage.loadRecentPaths();
    _onlineCovers
      ..clear()
      ..addAll(await _storage.loadOnlineCovers());
    _onlineCoverMisses
      ..clear()
      ..addAll(await _storage.loadOnlineCoverMisses());
    _playStats
      ..clear()
      ..addAll(await _storage.loadPlayStats());

    var folders = _cleanFolders(storedFolders);
    if (!await _storage.loadFoldersConfigured()) {
      // First start only: pick up the Music folder automatically.
      if (folders.isEmpty) {
        folders = await _firstStartFolders();
      }
      await _storage.saveFolders(folders);
    }
    _folders = folders;
    _ready = true;
    _startWatchers();

    if (_folders.isEmpty) {
      _hasScannedOnce = true;
      _legacyMerged = true;
      _notify();
      return;
    }

    final cached = await _storage.loadLibraryCache(_folders);
    if (cached != null && cached.isNotEmpty) {
      _applyTracks(cached);
      _mergeLegacyRecent();
      _hasScannedOnce = true;
      _notify();
      await _scan();
      return;
    }

    _notify();
    await _scan();
  }

  /// Moves the path-only history of older builds into the track history.
  void _mergeLegacyRecent() {
    if (_legacyMerged) return;
    _legacyMerged = true;
    if (_legacyRecentPaths.isEmpty) return;
    final known = _recentTracks.map((track) => track.path).toSet();
    final merged = <Track>[];
    for (final path in _legacyRecentPaths.reversed) {
      if (!known.add(path)) continue;
      final track = trackByPath(path);
      if (track != null) merged.add(track);
    }
    if (merged.isNotEmpty) {
      _recentTracks.addAll(merged);
      if (_recentTracks.length > 24) {
        _recentTracks.removeRange(24, _recentTracks.length);
      }
      unawaited(_storage.saveRecentTracks(_recentTracks));
    }
    // The old key is migrated once and removed, so clearing the history later
    // cannot bring these entries back on the next start.
    _legacyRecentPaths = const <String>[];
    unawaited(_storage.clearRecentPaths());
  }

  Future<void> rescan() async {
    if (!_ready) return;
    if (_folders.isEmpty) {
      _scanToken++;
      _coverToken++;
      _fetchingCovers = false;
      _applyTracks(const <Track>[]);
      _hasScannedOnce = true;
      _scanning = false;
      _error = null;
      _notify();
      await _storage.saveLibraryCache(_folders, _tracks);
      return;
    }
    await _scan(full: true);
  }

  /// Reads the folders again without re-reading unchanged files. Used when
  /// the app returns to the foreground, so new music shows up by itself.
  Future<void> refresh() async {
    if (!_ready || _disposed) return;
    if (_folders.isEmpty) return;
    await _scan();
  }

  /// Reads the folders. Without [full], files that did not change since the
  /// last scan keep their cached metadata, which keeps the start fast.
  Future<void> _scan({bool full = false}) async {
    final token = ++_scanToken;
    _coverToken++;
    _fetchingCovers = false;
    _scanning = true;
    _error = null;
    _notify();

    try {
      final coverDir = await _storage.coverCacheDir();
      final previous = full || _tracks.isEmpty
          ? null
          : _tracks.map((track) => track.toJson()).toList(growable: false);
      final scanned = await _scanner.scan(
        folders: List<String>.of(_folders),
        coverCacheDir: coverDir,
        previous: previous,
        full: full,
      );
      if (token != _scanToken || _disposed) return;
      _applyTracks(scanned);
      _mergeLegacyRecent();
      _hasScannedOnce = true;
      _pruneOnlineCovers();
      await _storage.saveLibraryCache(_folders, _tracks);
      await _storage.saveOnlineCovers(_onlineCovers);
      await _storage.saveOnlineCoverMisses(_onlineCoverMisses);
      _cleanupCoverCache(coverDir);
      if (_onlineCoversEnabled && !_disposed) {
        unawaited(fetchMissingCovers());
      }
    } catch (_) {
      if (token != _scanToken || _disposed) return;
      _error = tr(
        'The library could not be read.',
        'Die Bibliothek konnte nicht gelesen werden.',
      );
      _hasScannedOnce = true;
    } finally {
      if (token == _scanToken && !_disposed) {
        _scanning = false;
        _notify();
      }
    }
  }

  Track _withKnownCover(Track track) {
    if (!track.isLocal || track.coverPath != null) return track;
    final cached = _onlineCovers[track.albumKey];
    return cached == null ? track : track.withCover(cached);
  }

  void _applyTracks(List<Track> input) {
    final unique = <String, Track>{};
    for (final track in input) {
      unique.putIfAbsent(
        track.path.toLowerCase(),
        () => _withKnownCover(track),
      );
    }
    final sorted = unique.values.toList()
      ..sort((a, b) {
        final byTitle = a.title.toLowerCase().compareTo(b.title.toLowerCase());
        if (byTitle != 0) return byTitle;
        return a.artist.toLowerCase().compareTo(b.artist.toLowerCase());
      });
    _tracks = List.unmodifiable(sorted);
    _index = buildLibraryIndex(_tracks);
    _totalSizeBytes = _tracks.fold(0, (sum, track) => sum + track.sizeBytes);
    _totalDuration = _tracks.fold(
      Duration.zero,
      (sum, track) => sum + track.duration,
    );
  }

  void _refreshCoverIndex() {
    _tracks = List.unmodifiable(_tracks.map(_withKnownCover));
    _index = buildLibraryIndex(_tracks);
  }

  /// Switches automatic online cover lookup on or off at runtime.
  void setOnlineCoversEnabled(bool enabled) {
    if (_onlineCoversEnabled == enabled) return;
    _onlineCoversEnabled = enabled;
    if (!enabled) {
      _coverToken++;
      _fetchingCovers = false;
      _notify();
      return;
    }
    _notify();
    if (_hasScannedOnce) unawaited(fetchMissingCovers());
  }

  /// Looks up covers for non-single albums that have none yet.
  ///
  /// Found covers are cached in the app folder and applied immediately.
  /// Failed lookups are remembered so a rescan does not retry them; pass
  /// [retryMisses] to try them again.
  Future<void> fetchMissingCovers({bool retryMisses = false}) async {
    if (!_onlineCoversEnabled ||
        _disposed ||
        _fetchingCovers ||
        !_hasScannedOnce) {
      return;
    }
    final candidates =
        _index.albums
            .where(
              (album) =>
                  album.coverPath == null &&
                  (retryMisses || !_onlineCoverMisses.contains(album.id)),
            )
            .toList()
          ..sort((a, b) {
            final byYear = (b.year ?? 0).compareTo(a.year ?? 0);
            if (byYear != 0) return byYear;
            return b.newestAt.compareTo(a.newestAt);
          });
    if (candidates.isEmpty) return;

    final token = ++_coverToken;
    _fetchingCovers = true;
    _coverRunFetched = 0;
    _notify();

    String coverDir;
    try {
      coverDir = await _storage.coverCacheDir();
    } catch (_) {
      if (token == _coverToken) {
        _fetchingCovers = false;
        _notify();
      }
      return;
    }

    var coversChanged = false;
    var missesChanged = false;
    try {
      for (final album in candidates) {
        if (_disposed || token != _coverToken || !_onlineCoversEnabled) break;
        Uint8List? bytes;
        try {
          bytes = album.isSingle
              ? await _coverLookup.lookup(
                  artist: album.artist,
                  trackTitle: album.title,
                )
              : await _coverLookup.lookup(
                  artist: album.artist,
                  albumTitle: album.title,
                  trackTitle: album.tracks.isEmpty
                      ? album.title
                      : album.tracks.first.title,
                );
        } catch (_) {
          // Network trouble is not a permanent miss. Stop the run and try
          // again on the next start, rescan or "Jetzt suchen".
          break;
        }
        if (_disposed || token != _coverToken) break;
        if (bytes == null || bytes.isEmpty) {
          if (_onlineCoverMisses.add(album.id)) missesChanged = true;
        } else {
          final path = _storeOnlineCover(album.id, bytes, coverDir);
          if (path != null) {
            _onlineCovers[album.id] = path;
            coversChanged = true;
            _coverRunFetched++;
            _refreshCoverIndex();
            _notify();
          }
        }
        if (coverThrottle > Duration.zero) {
          await Future<void>.delayed(coverThrottle);
        }
      }
    } finally {
      if (token == _coverToken) _fetchingCovers = false;
      if (coversChanged) await _storage.saveOnlineCovers(_onlineCovers);
      if (missesChanged) {
        await _storage.saveOnlineCoverMisses(_onlineCoverMisses);
      }
      if (!_disposed) _notify();
    }
  }

  String? _storeOnlineCover(String albumId, Uint8List bytes, String coverDir) {
    try {
      final digest = sha1.convert(bytes).toString();
      final directory = Directory(coverDir);
      if (!directory.existsSync()) directory.createSync(recursive: true);
      final target = File(p.join(coverDir, 'online_$digest.jpg'));
      if (!target.existsSync() || target.lengthSync() != bytes.length) {
        target.writeAsBytesSync(bytes, flush: true);
      }
      return target.path;
    } catch (_) {
      return null;
    }
  }

  Future<AddFolderResult> addFolder(String rawPath) async {
    if (!_ready) return AddFolderResult.failed;
    final folder = _normalizeFolder(rawPath);
    if (folder.isEmpty || !Directory(folder).existsSync()) {
      return AddFolderResult.notFound;
    }
    final key = _folderKey(folder);
    for (final existing in _folders) {
      final existingKey = _folderKey(existing);
      if (existingKey == key) return AddFolderResult.alreadyIncluded;
      if (_isSubPath(key, existingKey)) {
        return AddFolderResult.insideExisting;
      }
    }

    final nested = _folders
        .where((existing) => _isSubPath(_folderKey(existing), key))
        .toSet();
    _folders = <String>[
      ..._folders.where((existing) => !nested.contains(existing)),
      folder,
    ];
    await _storage.saveFolders(_folders);
    _startWatchers();
    _notify();
    await _scan(full: true);
    return AddFolderResult.added;
  }

  Future<void> removeFolder(String path) async {
    final key = _folderKey(path);
    final remaining = _folders
        .where((folder) => _folderKey(folder) != key)
        .toList();
    if (remaining.length == _folders.length) return;
    _folders = remaining;
    await _storage.saveFolders(_folders);
    _startWatchers();
    if (_folders.isEmpty) {
      _scanToken++;
      _coverToken++;
      _fetchingCovers = false;
      _applyTracks(const <Track>[]);
      _hasScannedOnce = true;
      _scanning = false;
      _error = null;
      _notify();
      _pruneOnlineCovers();
      await _storage.saveLibraryCache(_folders, _tracks);
      await _storage.saveOnlineCovers(_onlineCovers);
      try {
        _cleanupCoverCache(await _storage.coverCacheDir());
      } catch (_) {
        // Cover cleanup is optional.
      }
      return;
    }
    _notify();
    await _scan(full: true);
  }

  bool isFavorite(Track track) => _favorites.contains(track.path);

  void toggleFavorite(Track track) {
    if (!_favorites.remove(track.path)) {
      _favorites.add(track.path);
    }
    unawaited(_storage.saveFavorites(_favorites));
    _notify();
  }

  /// Records a play in the locally stored history (newest first) and counts
  /// it for the smart views.
  void markPlayed(Track track) {
    _recentTracks.removeWhere((entry) => entry.path == track.path);
    _recentTracks.insert(0, track);
    if (_recentTracks.length > 24) {
      _recentTracks.removeRange(24, _recentTracks.length);
    }
    unawaited(_storage.saveRecentTracks(_recentTracks));
    final stat = _playStats[track.path];
    _playStats[track.path] = PlayStat(
      count: (stat?.count ?? 0) + 1,
      lastPlayed: DateTime.now(),
    );
    unawaited(_storage.savePlayStats(_playStats));
    _notify();
  }

  /// How often [path] was played on this device (after syncing: on any).
  int playCount(String path) => _playStats[path]?.count ?? 0;

  /// Tracks added to the library most recently.
  List<Track> recentlyAddedTracks({int limit = 100}) {
    final sorted = List<Track>.of(_tracks)
      ..sort((a, b) => b.modifiedAt.compareTo(a.modifiedAt));
    return sorted.take(limit).toList(growable: false);
  }

  /// Tracks with the highest play count first.
  List<Track> mostPlayedTracks({int limit = 100}) {
    final played = _tracks.where((track) => playCount(track.path) > 0).toList()
      ..sort((a, b) {
        final byCount = playCount(b.path).compareTo(playCount(a.path));
        if (byCount != 0) return byCount;
        return a.title.toLowerCase().compareTo(b.title.toLowerCase());
      });
    return played.take(limit).toList(growable: false);
  }

  /// Tracks that were never played yet.
  List<Track> neverPlayedTracks({int limit = 200}) {
    final unplayed =
        _tracks.where((track) => playCount(track.path) == 0).toList()
          ..sort((a, b) {
            final byArtist = a.artist.toLowerCase().compareTo(
              b.artist.toLowerCase(),
            );
            if (byArtist != 0) return byArtist;
            return a.title.toLowerCase().compareTo(b.title.toLowerCase());
          });
    return unplayed.take(limit).toList(growable: false);
  }

  /// Local tracks grouped by genre name, sorted by name.
  Map<String, List<Track>> genreTracks() {
    final groups = <String, List<Track>>{};
    for (final track in _tracks) {
      final raw = track.genre;
      if (raw == null) continue;
      final seen = <String>{};
      for (final part in raw.split(',')) {
        final name = part.trim();
        if (name.isEmpty) continue;
        if (!seen.add(name.toLowerCase())) continue;
        (groups[name] ??= <Track>[]).add(track);
      }
    }
    final names = groups.keys.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return <String, List<Track>>{
      for (final name in names) name: List<Track>.unmodifiable(groups[name]!),
    };
  }

  /// Local tracks grouped by release year, newest year first.
  Map<int, List<Track>> yearTracks() {
    final groups = <int, List<Track>>{};
    for (final track in _tracks) {
      final year = track.year;
      if (year == null || year <= 0) continue;
      (groups[year] ??= <Track>[]).add(track);
    }
    final years = groups.keys.toList()..sort((a, b) => b.compareTo(a));
    return <int, List<Track>>{
      for (final year in years) year: List<Track>.unmodifiable(groups[year]!),
    };
  }

  /// Clears the recent history without touching favourites or the queue.
  void clearRecent() {
    if (_recentTracks.isEmpty && _legacyRecentPaths.isEmpty) return;
    _recentTracks.clear();
    _legacyRecentPaths = const <String>[];
    unawaited(_storage.saveRecentTracks(_recentTracks));
    unawaited(_storage.clearRecentPaths());
    _notify();
  }

  List<Track> get favoriteTracks {
    return _tracks.where((track) => _favorites.contains(track.path)).toList();
  }

  /// Recent albums first, then fresh albums with cover art, then the rest.
  List<Album> quickPickAlbums({int limit = 6}) {
    final result = <Album>[];
    final seen = <String>{};
    void add(Album? album) {
      if (album == null || result.length >= limit) return;
      if (seen.add(album.id)) result.add(album);
    }

    for (final track in recentTracks) {
      add(_index.albumByTrackPath[track.path]);
      if (result.length >= limit) break;
    }

    final withCover =
        _index.albums
            .where((album) => !album.isSingle && album.coverPath != null)
            .toList()
          ..sort((a, b) => b.newestAt.compareTo(a.newestAt));
    for (final album in withCover) {
      add(album);
      if (result.length >= limit) break;
    }
    for (final album in _index.albums.where((album) => !album.isSingle)) {
      add(album);
      if (result.length >= limit) break;
    }
    for (final album in _index.albums) {
      add(album);
      if (result.length >= limit) break;
    }
    return result;
  }

  /// Albums for the home shelf: cover art first, then newest additions.
  List<Album> homeAlbums({int limit = 12}) {
    final tagged = _index.albums.where((album) => !album.isSingle).toList();
    final pool = tagged.isNotEmpty ? tagged : _index.albums;
    final sorted = List<Album>.of(pool)
      ..sort((a, b) {
        final aCover = a.coverPath != null ? 0 : 1;
        final bCover = b.coverPath != null ? 0 : 1;
        if (aCover != bCover) return aCover.compareTo(bCover);
        final byDate = b.newestAt.compareTo(a.newestAt);
        if (byDate != 0) return byDate;
        return a.title.toLowerCase().compareTo(b.title.toLowerCase());
      });
    return sorted.take(limit).toList();
  }

  List<Track> newestTracks({int limit = 6}) {
    final sorted = List<Track>.of(_tracks)
      ..sort((a, b) => b.modifiedAt.compareTo(a.modifiedAt));
    return sorted.take(limit).toList();
  }

  List<Track> searchTracks(String query, {int? limit}) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return const <Track>[];
    final matches = _tracks.where((track) => track.searchText.contains(q));
    return (limit == null ? matches : matches.take(limit)).toList();
  }

  List<Album> searchAlbums(String query, {int? limit}) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return const <Album>[];
    final matches = _index.albums.where(
      (album) =>
          album.title.toLowerCase().contains(q) ||
          album.artist.toLowerCase().contains(q),
    );
    return (limit == null ? matches : matches.take(limit)).toList();
  }

  List<Artist> searchArtists(String query, {int? limit}) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return const <Artist>[];
    final matches = _index.artists.where(
      (artist) => artist.name.toLowerCase().contains(q),
    );
    return (limit == null ? matches : matches.take(limit)).toList();
  }

  int folderTrackCount(String folder) {
    final key = _folderKey(folder);
    return _tracks.where((track) => _folderKey(track.rootFolder) == key).length;
  }

  String folderDisplayName(String folder) {
    final base = p.basename(folder);
    return base.isEmpty ? folder : base;
  }

  List<String> _cleanFolders(List<String> raw) {
    final result = <String>[];
    final seen = <String>{};
    for (final item in raw) {
      final normalized = _normalizeFolder(item);
      if (normalized.isEmpty) continue;
      if (seen.add(_folderKey(normalized))) result.add(normalized);
    }
    return result;
  }

  /// Folders for the very first start: the music folders found by
  /// [discoverAndroidFolders] on Android, otherwise the Music folder in the
  /// home directory.
  Future<List<String>> _firstStartFolders() async {
    final discover = discoverAndroidFolders;
    if (discover != null) {
      try {
        return _cleanFolders(await discover());
      } catch (_) {
        return const <String>[];
      }
    }
    final detected = _detectDefaultMusicFolder();
    return detected == null ? const <String>[] : <String>[detected];
  }

  String? _detectDefaultMusicFolder() {
    final home =
        Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'];
    if (home == null || home.isEmpty) return null;
    final candidate = p.join(home, 'Music');
    if (!Directory(candidate).existsSync()) return null;
    if (!LibraryScanner.directoryHasAudio(candidate)) return null;
    return _normalizeFolder(candidate);
  }

  String _normalizeFolder(String raw) {
    var value = raw.trim();
    if (value.length >= 2 &&
        ((value.startsWith('"') && value.endsWith('"')) ||
            (value.startsWith("'") && value.endsWith("'")))) {
      value = value.substring(1, value.length - 1).trim();
    }
    if (value.isEmpty) return '';
    try {
      var normalized = p.normalize(p.absolute(value));
      if (normalized.length > 1 &&
          !RegExp(r'^[A-Za-z]:[\\/]$').hasMatch(normalized)) {
        while (normalized.length > 1 &&
            (normalized.endsWith(p.separator) || normalized.endsWith('/'))) {
          normalized = normalized.substring(0, normalized.length - 1);
        }
      }
      return normalized;
    } catch (_) {
      return '';
    }
  }

  String _folderKey(String path) {
    var key = p.normalize(path).toLowerCase();
    if (!RegExp(r'^[a-z]:[\\/]$').hasMatch(key)) {
      while (key.length > 1 &&
          (key.endsWith(p.separator) || key.endsWith('/'))) {
        key = key.substring(0, key.length - 1);
      }
    }
    return key;
  }

  bool _isSubPath(String childKey, String parentKey) {
    if (childKey == parentKey) return false;
    final parentWithSeparator = parentKey.endsWith(p.separator)
        ? parentKey
        : '$parentKey${p.separator}';
    return childKey.startsWith(parentWithSeparator);
  }

  /// Reloads favourites, history and covers from storage, for example after
  /// the user restored a backup file.
  Future<void> reloadUserData() async {
    try {
      _favorites
        ..clear()
        ..addAll(await _storage.loadFavorites());
      _recentTracks
        ..clear()
        ..addAll(await _storage.loadRecentTracks());
      _onlineCovers
        ..clear()
        ..addAll(await _storage.loadOnlineCovers());
      _onlineCoverMisses
        ..clear()
        ..addAll(await _storage.loadOnlineCoverMisses());
      _playStats
        ..clear()
        ..addAll(await _storage.loadPlayStats());
      _refreshCoverIndex();
      _notify();
    } catch (_) {
      // Keep the current data when the stored data cannot be read.
    }
  }

  void _pruneOnlineCovers() {
    final knownIds = _index.albumById.keys.toSet();
    _onlineCovers.removeWhere((id, _) => !knownIds.contains(id));
    _onlineCoverMisses.removeWhere((id) => !knownIds.contains(id));
  }

  /// Removes cached cover images that no track or online cover points to.
  void _cleanupCoverCache(String coverDir) {
    try {
      final directory = Directory(coverDir);
      if (!directory.existsSync()) return;
      final referenced = <String>{
        for (final track in _tracks)
          if (track.coverPath != null)
            p.normalize(track.coverPath!).toLowerCase(),
        for (final path in _onlineCovers.values)
          p.normalize(path).toLowerCase(),
      };
      for (final entity in directory.listSync()) {
        if (entity is! File) continue;
        if (referenced.contains(p.normalize(entity.path).toLowerCase())) {
          continue;
        }
        try {
          entity.deleteSync();
        } catch (_) {
          // A cover that is still in use stays for now.
        }
      }
    } catch (_) {
      // Cleanup is optional; the cache still works.
    }
  }

  void _startWatchers() {
    for (final watcher in _watchers) {
      unawaited(watcher.cancel());
    }
    _watchers.clear();
    _watchTimer?.cancel();
    _watchTimer = null;
    _watchPending = false;
    if (!_watchEnabled || _disposed) return;
    for (final folder in _folders) {
      try {
        final directory = Directory(folder);
        if (!directory.existsSync()) continue;
        final watcher = directory
            .watch(recursive: true)
            .listen(
              (_) => _onFolderEvent(),
              onError: (Object _) {},
              cancelOnError: false,
            );
        _watchers.add(watcher);
      } catch (_) {
        // Folders without change notifications are scanned on start and on
        // "Neu einlesen" as before.
      }
    }
  }

  void _onFolderEvent() {
    if (_disposed) return;
    _watchPending = true;
    _watchTimer?.cancel();
    _watchTimer = Timer(const Duration(seconds: 2), _runWatchedScan);
  }

  void _runWatchedScan() {
    if (_disposed || !_watchPending) return;
    if (_scanning || !_ready) {
      _watchTimer = Timer(const Duration(milliseconds: 600), _runWatchedScan);
      return;
    }
    _watchPending = false;
    unawaited(_scan());
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _scanToken++;
    _coverToken++;
    _watchTimer?.cancel();
    _watchTimer = null;
    for (final watcher in _watchers) {
      unawaited(watcher.cancel());
    }
    _watchers.clear();
    _coverLookup.dispose();
    super.dispose();
  }
}
