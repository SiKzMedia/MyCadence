import 'album.dart';
import 'artist.dart';
import 'track.dart';

/// Pre-computed groupings for the library.
class LibraryIndex {
  const LibraryIndex({
    required this.albums,
    required this.artists,
    required this.albumById,
    required this.albumByTrackPath,
  });

  final List<Album> albums;
  final List<Artist> artists;
  final Map<String, Album> albumById;
  final Map<String, Album> albumByTrackPath;
}

String _norm(String value) => value.trim().toLowerCase();

int _compareAlbums(Album a, Album b) {
  if (a.isSingle != b.isSingle) return a.isSingle ? 1 : -1;
  final byTitle = _norm(a.title).compareTo(_norm(b.title));
  if (byTitle != 0) return byTitle;
  return _norm(a.artist).compareTo(_norm(b.artist));
}

int _compareAlbumTracks(Track a, Track b) {
  final discA = a.discNumber ?? 0;
  final discB = b.discNumber ?? 0;
  if (discA != discB) return discA.compareTo(discB);
  final numberA = a.trackNumber;
  final numberB = b.trackNumber;
  if (numberA != null && numberB != null && numberA != numberB) {
    return numberA.compareTo(numberB);
  }
  if (numberA != null && numberB == null) return -1;
  if (numberA == null && numberB != null) return 1;
  return _norm(a.title).compareTo(_norm(b.title));
}

/// Builds albums and artists from a flat track list.
LibraryIndex buildLibraryIndex(List<Track> tracks) {
  final groups = <String, List<Track>>{};
  for (final track in tracks) {
    final key = track.albumTag == null
        ? 'single:${track.path.toLowerCase()}'
        : 'tag:${_norm(track.albumTag!)}|${_norm(track.albumArtistTag ?? track.artist)}';
    groups.putIfAbsent(key, () => <Track>[]).add(track);
  }

  final albums = <Album>[];
  final albumByTrackPath = <String, Album>{};
  for (final entry in groups.entries) {
    final grouped = List<Track>.of(entry.value)..sort(_compareAlbumTracks);
    final first = grouped.first;
    final isSingle = first.albumTag == null;

    String artist;
    if (isSingle) {
      artist = first.artist;
    } else {
      final taggedAlbumArtist = grouped
          .map((track) => track.albumArtistTag)
          .whereType<String>()
          .firstOrNull;
      if (taggedAlbumArtist != null) {
        artist = taggedAlbumArtist;
      } else {
        final counts = <String, int>{};
        for (final track in grouped) {
          counts[track.artist] = (counts[track.artist] ?? 0) + 1;
        }
        artist = counts.entries.reduce((a, b) => b.value > a.value ? b : a).key;
      }
    }

    String? coverPath;
    int? year;
    var newestAt = first.modifiedAt;
    for (final track in grouped) {
      coverPath ??= track.coverPath;
      if (year == null && track.year != null && track.year! > 0) {
        year = track.year;
      }
      if (track.modifiedAt.isAfter(newestAt)) newestAt = track.modifiedAt;
    }

    final album = Album(
      id: entry.key,
      title: isSingle ? first.title : first.albumTag!,
      artist: artist,
      tracks: List.unmodifiable(grouped),
      isSingle: isSingle,
      coverPath: coverPath,
      year: year,
      newestAt: newestAt,
    );
    albums.add(album);
    for (final track in grouped) {
      albumByTrackPath[track.path] = album;
    }
  }
  albums.sort(_compareAlbums);

  final albumOrder = <String, int>{
    for (var i = 0; i < albums.length; i++) albums[i].id: i,
  };
  final albumById = <String, Album>{
    for (final album in albums) album.id: album,
  };

  final tracksByArtist = <String, List<Track>>{};
  final albumsByArtist = <String, Set<Album>>{};
  for (final track in tracks) {
    tracksByArtist.putIfAbsent(track.artist, () => <Track>[]).add(track);
    final album = albumByTrackPath[track.path];
    if (album != null) {
      albumsByArtist.putIfAbsent(track.artist, () => <Album>{}).add(album);
    }
  }

  final artists = <Artist>[];
  for (final entry in tracksByArtist.entries) {
    final artistTracks = List<Track>.of(entry.value)
      ..sort((a, b) => _norm(a.title).compareTo(_norm(b.title)));
    final artistAlbums = (albumsByArtist[entry.key] ?? <Album>{}).toList()
      ..sort(
        (a, b) => (albumOrder[a.id] ?? 0).compareTo(albumOrder[b.id] ?? 0),
      );
    String? coverPath;
    for (final track in artistTracks) {
      if (track.coverPath != null) {
        coverPath = track.coverPath;
        break;
      }
    }
    artists.add(
      Artist(
        name: entry.key,
        tracks: List.unmodifiable(artistTracks),
        albums: List.unmodifiable(artistAlbums),
        coverPath: coverPath,
      ),
    );
  }
  artists.sort((a, b) {
    // Fallback artist names in both UI languages sort to the end.
    const unknown = <String>{'unbekannter künstler', 'unknown artist'};
    final aUnknown = unknown.contains(_norm(a.name));
    final bUnknown = unknown.contains(_norm(b.name));
    if (aUnknown != bUnknown) return aUnknown ? 1 : -1;
    return _norm(a.name).compareTo(_norm(b.name));
  });

  return LibraryIndex(
    albums: List.unmodifiable(albums),
    artists: List.unmodifiable(artists),
    albumById: Map.unmodifiable(albumById),
    albumByTrackPath: Map.unmodifiable(albumByTrackPath),
  );
}
