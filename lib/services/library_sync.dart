import 'dart:convert';

import '../models/play_stat.dart';
import '../models/playlist.dart';
import '../models/track.dart';

/// File name of the shared sync document inside the sync folder.
const String kSyncFileName = 'mycadence-abgleich.json';

/// File name used by builds called "Rille"; still read when no new file exists.
const String kLegacySyncFileName = 'rille-abgleich.json';

/// Newest history entries kept in the sync document (same cap as local).
const int kSyncRecentLimit = 24;

/// Content exchanged between devices through the sync folder: favourites,
/// history, playlists, play counts and deleted playlist ids. Library folders
/// stay untouched.
class SyncData {
  const SyncData({
    required this.favorites,
    required this.recent,
    required this.playlists,
    required this.stats,
    this.removedPlaylists = const <String, DateTime>{},
  });

  final List<String> favorites;
  final List<Track> recent;
  final List<Playlist> playlists;
  final Map<String, PlayStat> stats;

  /// Ids of deleted playlists with their deletion time. They travel through
  /// the shared file so a deleted list does not come back from the other
  /// device on the next sync.
  final Map<String, DateTime> removedPlaylists;

  bool get isEmpty =>
      favorites.isEmpty &&
      recent.isEmpty &&
      playlists.isEmpty &&
      stats.isEmpty &&
      removedPlaylists.isEmpty;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'app': 'MyCadence',
    'version': 1,
    'favorites': favorites,
    'recentTracks': jsonEncode(
      recent.map((track) => track.toJson()).toList(growable: false),
    ),
    'playlists': jsonEncode(
      playlists.map((playlist) => playlist.toJson()).toList(growable: false),
    ),
    'playStats': jsonEncode(
      stats.map((path, stat) => MapEntry(path, stat.toJson())),
    ),
    if (removedPlaylists.isNotEmpty)
      'removedPlaylists': <String, String>{
        for (final entry in removedPlaylists.entries)
          entry.key: entry.value.toIso8601String(),
      },
  };

  String encode() => const JsonEncoder.withIndent('  ').convert(toJson());

  /// Reads a sync document. Returns null when [raw] is not MyCadence sync data.
  /// Documents written by builds named "Rille" are accepted as well.
  static SyncData? tryParse(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      if (decoded['app'] != 'MyCadence' && decoded['app'] != 'Rille') {
        return null;
      }
      final version = decoded['version'];
      if (version is! int || version < 1 || version > 1) return null;
      return SyncData.fromJson(decoded.cast<String, dynamic>());
    } catch (_) {
      return null;
    }
  }

  factory SyncData.fromJson(Map<String, dynamic> json) {
    final favorites =
        (json['favorites'] as List?)?.whereType<String>().toList() ??
        <String>[];
    final recent = <Track>[];
    final rawRecent = _decode(json['recentTracks']);
    if (rawRecent is List) {
      for (final item in rawRecent.whereType<Map>()) {
        try {
          recent.add(Track.fromJson(item.cast<String, dynamic>()));
        } catch (_) {
          // A broken entry is skipped; the rest still syncs.
        }
      }
    }
    final playlists = <Playlist>[];
    final rawPlaylists = _decode(json['playlists']);
    if (rawPlaylists is List) {
      for (final item in rawPlaylists.whereType<Map>()) {
        try {
          final playlist = Playlist.fromJson(item.cast<String, dynamic>());
          if (playlist.id.isNotEmpty) playlists.add(playlist);
        } catch (_) {
          // Skip broken playlists.
        }
      }
    }
    final stats = <String, PlayStat>{};
    final rawStats = _decode(json['playStats']);
    if (rawStats is Map) {
      rawStats.forEach((key, value) {
        if (key is String && value is Map) {
          stats[key] = PlayStat.fromJson(value.cast<String, dynamic>());
        }
      });
    }
    final removedPlaylists = <String, DateTime>{};
    final rawRemoved = _decode(json['removedPlaylists']);
    if (rawRemoved is Map) {
      rawRemoved.forEach((key, value) {
        final time = DateTime.tryParse(value?.toString() ?? '');
        if (key is String && key.isNotEmpty && time != null) {
          removedPlaylists[key] = time;
        }
      });
    }
    return SyncData(
      favorites: favorites,
      recent: recent,
      playlists: playlists,
      stats: stats,
      removedPlaylists: removedPlaylists,
    );
  }

  static Object? _decode(Object? value) {
    if (value is String) {
      if (value.trim().isEmpty) return null;
      try {
        return jsonDecode(value);
      } catch (_) {
        return null;
      }
    }
    return value;
  }
}

/// Merges two sync documents without losing entries from either side.
///
/// The result does not depend on which document is passed as [local] and
/// which as [remote]: both devices compute the same document, so the shared
/// file is only rewritten when something actually changed.
///
/// - Favourites and playlist tracks are combined.
/// - History keeps its newest entries; entries are ordered by their best
///   (smallest) position on either device.
/// - Playlists with the same id are combined; the newer name and track edits
///   win, an equal time falls back to a fixed name order.
/// - Play counts take the higher count and the later play time.
/// - Deleted playlist ids from both sides win over every copy of that list.
SyncData mergeSyncData(SyncData local, SyncData remote) {
  final removedPlaylists = <String, DateTime>{};
  for (final source in <Map<String, DateTime>>[
    local.removedPlaylists,
    remote.removedPlaylists,
  ]) {
    source.forEach((id, time) {
      final existing = removedPlaylists[id];
      if (existing == null || time.isAfter(existing)) {
        removedPlaylists[id] = time;
      }
    });
  }

  final favorites = _orderedUnion<String>(
    local.favorites,
    remote.favorites,
    (path) => path.toLowerCase(),
  );

  final recent = _orderedUnion<Track>(
    local.recent,
    remote.recent,
    _trackKey,
  ).take(kSyncRecentLimit).toList(growable: false);

  final localPlaylists = <String, Playlist>{
    for (final playlist in local.playlists)
      if (!removedPlaylists.containsKey(playlist.id)) playlist.id: playlist,
  };
  final remotePlaylists = <String, Playlist>{
    for (final playlist in remote.playlists)
      if (!removedPlaylists.containsKey(playlist.id)) playlist.id: playlist,
  };
  final playlistIds = _mergedKeyOrder(
    localPlaylists.keys.toList(growable: false),
    remotePlaylists.keys.toList(growable: false),
  );
  final playlists = <Playlist>[];
  for (final id in playlistIds) {
    final mine = localPlaylists[id];
    final incoming = remotePlaylists[id];
    if (mine == null) {
      playlists.add(incoming!);
    } else if (incoming == null) {
      playlists.add(mine);
    } else {
      playlists.add(_mergePlaylist(mine, incoming));
    }
  }

  final stats = <String, PlayStat>{};
  for (final source in <Map<String, PlayStat>>[local.stats, remote.stats]) {
    source.forEach((path, stat) {
      final existing = stats[path];
      if (existing == null) {
        stats[path] = stat;
        return;
      }
      final lastA = existing.lastPlayed;
      final lastB = stat.lastPlayed;
      DateTime? last;
      if (lastA == null) {
        last = lastB;
      } else if (lastB == null) {
        last = lastA;
      } else {
        last = lastA.isAfter(lastB) ? lastA : lastB;
      }
      stats[path] = PlayStat(
        count: existing.count >= stat.count ? existing.count : stat.count,
        lastPlayed: last,
      );
    });
  }

  return SyncData(
    favorites: favorites,
    recent: recent,
    playlists: playlists,
    stats: stats,
    removedPlaylists: removedPlaylists,
  );
}

/// Combines two lists without duplicates. Shared entries keep the order of
/// the side where they rank higher; ties are broken by the key, so both
/// devices end up with the same order.
List<T> _orderedUnion<T>(
  List<T> local,
  List<T> remote,
  String Function(T item) keyOf,
) {
  final items = <String, T>{};
  for (final item in local) {
    items.putIfAbsent(keyOf(item), () => item);
  }
  for (final item in remote) {
    items.putIfAbsent(keyOf(item), () => item);
  }
  final order = _mergedKeyOrder(
    local.map(keyOf).toList(growable: false),
    remote.map(keyOf).toList(growable: false),
  );
  return <T>[for (final key in order) items[key]!];
}

List<String> _mergedKeyOrder(List<String> localKeys, List<String> remoteKeys) {
  final rank = <String, int>{};
  void scan(List<String> keys) {
    final first = <String, int>{};
    for (var i = 0; i < keys.length; i++) {
      first.putIfAbsent(keys[i], () => i);
    }
    first.forEach((key, index) {
      final existing = rank[key];
      if (existing == null || index < existing) rank[key] = index;
    });
  }

  scan(localKeys);
  scan(remoteKeys);
  final keys = rank.keys.toList()
    ..sort((a, b) {
      final byRank = rank[a]!.compareTo(rank[b]!);
      return byRank != 0 ? byRank : a.compareTo(b);
    });
  return keys;
}

Playlist _mergePlaylist(Playlist mine, Playlist incoming) {
  final comparison = mine.updatedAt.compareTo(incoming.updatedAt);
  final String name;
  if (comparison > 0) {
    name = mine.name;
  } else if (comparison < 0) {
    name = incoming.name;
  } else {
    name = mine.name.compareTo(incoming.name) <= 0 ? mine.name : incoming.name;
  }
  final tracks = _orderedUnion<Track>(mine.tracks, incoming.tracks, _trackKey);
  return Playlist(
    id: mine.id,
    name: name,
    tracks: List<Track>.unmodifiable(tracks),
    createdAt: mine.createdAt.isBefore(incoming.createdAt)
        ? mine.createdAt
        : incoming.createdAt,
    updatedAt: mine.updatedAt.isAfter(incoming.updatedAt)
        ? mine.updatedAt
        : incoming.updatedAt,
  );
}

/// True when both documents hold the same content.
bool syncDataEquals(SyncData a, SyncData b) {
  if (a.favorites.length != b.favorites.length) return false;
  for (var i = 0; i < a.favorites.length; i++) {
    if (a.favorites[i] != b.favorites[i]) return false;
  }
  if (a.recent.length != b.recent.length) return false;
  for (var i = 0; i < a.recent.length; i++) {
    if (_trackKey(a.recent[i]) != _trackKey(b.recent[i])) return false;
  }
  if (a.playlists.length != b.playlists.length) return false;
  for (var i = 0; i < a.playlists.length; i++) {
    final left = a.playlists[i];
    final right = b.playlists[i];
    if (left.id != right.id || left.name != right.name) return false;
    if (left.updatedAt != right.updatedAt) return false;
    if (left.tracks.length != right.tracks.length) return false;
    for (var j = 0; j < left.tracks.length; j++) {
      if (_trackKey(left.tracks[j]) != _trackKey(right.tracks[j])) {
        return false;
      }
    }
  }
  if (a.stats.length != b.stats.length) return false;
  for (final entry in a.stats.entries) {
    final other = b.stats[entry.key];
    if (other == null) return false;
    if (other.count != entry.value.count) return false;
    if (other.lastPlayed != entry.value.lastPlayed) return false;
  }
  if (a.removedPlaylists.length != b.removedPlaylists.length) return false;
  for (final entry in a.removedPlaylists.entries) {
    if (b.removedPlaylists[entry.key] != entry.value) return false;
  }
  return true;
}

String _trackKey(Track track) =>
    track.isYouTube ? 'yt:${track.youtubeId}' : track.path.toLowerCase();
