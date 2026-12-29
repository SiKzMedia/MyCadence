import '../core/l10n.dart';

/// One playable item: a local audio file or a YouTube video.
class Track {
  const Track({
    required this.path,
    required this.title,
    required this.artist,
    required this.albumTag,
    required this.albumArtistTag,
    required this.coverPath,
    required this.duration,
    required this.year,
    required this.trackNumber,
    required this.discNumber,
    required this.genre,
    required this.sizeBytes,
    required this.modifiedAt,
    required this.rootFolder,
    this.youtubeId,
    this.imageUrl,
  });

  final String path;
  final String title;
  final String artist;

  /// `null` means the file has no usable album tag and is shown as a single.
  final String? albumTag;
  final String? albumArtistTag;
  final String? coverPath;
  final Duration duration;
  final int? year;
  final int? trackNumber;
  final int? discNumber;
  final String? genre;
  final int sizeBytes;
  final DateTime modifiedAt;
  final String rootFolder;

  /// Set for YouTube items. Their stream URL is resolved fresh on play.
  final String? youtubeId;

  /// Optional remote artwork (YouTube thumbnails).
  final String? imageUrl;

  bool get isSingle => albumTag == null;
  bool get isYouTube => youtubeId != null;
  bool get isLocal => youtubeId == null;
  String get albumTitle => albumTag ?? title;
  String get id => path;

  /// Matches the album grouping key in `buildLibraryIndex`.
  String get albumKey {
    if (albumTag == null) return 'single:${path.toLowerCase()}';
    final albumName = albumTag!.trim().toLowerCase();
    final artistName = (albumArtistTag ?? artist).trim().toLowerCase();
    return 'tag:$albumName|$artistName';
  }

  /// Seed used for generated artwork, identical to the album's seed.
  String get coverSeed => 'album:$albumKey';

  String get searchText =>
      '$title $artist ${albumTag ?? ''} ${genre ?? ''} ${year ?? ''} $path'
          .toLowerCase();

  /// Returns a copy that points at a different (cached) cover image.
  Track withCover(String? newCoverPath) {
    return Track(
      path: path,
      title: title,
      artist: artist,
      albumTag: albumTag,
      albumArtistTag: albumArtistTag,
      coverPath: newCoverPath,
      duration: duration,
      year: year,
      trackNumber: trackNumber,
      discNumber: discNumber,
      genre: genre,
      sizeBytes: sizeBytes,
      modifiedAt: modifiedAt,
      rootFolder: rootFolder,
      youtubeId: youtubeId,
      imageUrl: imageUrl,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'path': path,
      'title': title,
      'artist': artist,
      'albumTag': albumTag,
      'albumArtistTag': albumArtistTag,
      'coverPath': coverPath,
      'durationMs': duration.inMilliseconds,
      'year': year,
      'trackNumber': trackNumber,
      'discNumber': discNumber,
      'genre': genre,
      'sizeBytes': sizeBytes,
      'modifiedAt': modifiedAt.toIso8601String(),
      'rootFolder': rootFolder,
      'youtubeId': youtubeId,
      'imageUrl': imageUrl,
    };
  }

  factory Track.fromJson(Map<String, dynamic> json) {
    return Track(
      path: json['path'] as String,
      title:
          (json['title'] as String?) ??
          tr('Untitled track', 'Unbenannter Titel'),
      artist:
          (json['artist'] as String?) ??
          tr('Unknown artist', 'Unbekannter Künstler'),
      albumTag: json['albumTag'] as String?,
      albumArtistTag: json['albumArtistTag'] as String?,
      coverPath: json['coverPath'] as String?,
      duration: Duration(
        milliseconds: (json['durationMs'] as num?)?.toInt() ?? 0,
      ),
      year: (json['year'] as num?)?.toInt(),
      trackNumber: (json['trackNumber'] as num?)?.toInt(),
      discNumber: (json['discNumber'] as num?)?.toInt(),
      genre: json['genre'] as String?,
      sizeBytes: (json['sizeBytes'] as num?)?.toInt() ?? 0,
      modifiedAt:
          DateTime.tryParse((json['modifiedAt'] as String?) ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
      rootFolder: (json['rootFolder'] as String?) ?? '',
      youtubeId: json['youtubeId'] as String?,
      imageUrl: json['imageUrl'] as String?,
    );
  }
}
