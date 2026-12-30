import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import '../core/l10n.dart';
import '../models/track.dart';

/// Extensions MyCadence lists in the library. Video containers are left out.
const Set<String> kAudioExtensions = <String>{
  '.mp3',
  '.flac',
  '.m4a',
  '.wav',
  '.ogg',
  '.opus',
  '.aac',
  '.aif',
  '.aiff',
  '.aifc',
  '.ape',
  '.wma',
};

const String _junkTagValues = '';

final Set<String> _junkTags = <String>{
  'unknown',
  'unknown artist',
  'unknown album',
  'unknown album artist',
  'unbekannt',
  'unbekannter künstler',
  'unbekanntes album',
  'unbekannter interpret',
  'kein künstler',
  'kein album',
  '[unknown]',
  '<unknown>',
  'various',
};

final List<RegExp> _decorationPatterns = <RegExp>[
  RegExp(r'\s*\[music\]', caseSensitive: false),
  RegExp(r'[_ ]*spotdown\.org', caseSensitive: false),
  // (Official Video), [Official Music Video], (Lyric Video), [Official Audio],
  // (Visualizer), [Visualizer], (Lyrics) and similar suffixes.
  RegExp(
    r'\s*[\[(](?:official\s+)?(?:(?:music|lyric)\s+)?(?:video|audio|visuali[sz]er|lyrics?)(?:\s+h[dr])?[\])]',
    caseSensitive: false,
  ),
];

/// Reads audio metadata from local folders in a background isolate.
class LibraryScanner {
  const LibraryScanner();

  /// Reads the folders. Files that are unchanged since [previous] was written
  /// keep their cached metadata, so only new or changed files are read.
  /// Pass `full: true` to read every file again.
  Future<List<Track>> scan({
    required List<String> folders,
    required String coverCacheDir,
    List<Map<String, dynamic>>? previous,
    bool full = false,
  }) async {
    final folderList = List<String>.of(folders);
    final cache = full ? null : previous;
    final rows = await Isolate.run(
      () => _scanSync(folderList, coverCacheDir, cache),
    );
    return rows.map(Track.fromJson).toList(growable: false);
  }

  /// Quickly checks whether a folder contains at least one audio file.
  static bool directoryHasAudio(String path) {
    final directory = Directory(path);
    if (!directory.existsSync()) return false;
    try {
      for (final entity in directory.listSync(
        recursive: true,
        followLinks: false,
      )) {
        if (entity is File &&
            kAudioExtensions.contains(p.extension(entity.path).toLowerCase())) {
          return true;
        }
      }
    } catch (_) {
      return false;
    }
    return false;
  }

  /// Image files that MyCadence accepts as cover next to the music.
  static const Set<String> coverImageExtensions = <String>{
    '.jpg',
    '.jpeg',
    '.png',
    '.webp',
    '.bmp',
  };

  /// Picks an image file that sits next to the music as fallback cover.
  ///
  /// Common names such as `cover.jpg` or `folder.jpg` win over an image named
  /// after the album or the audio file. Returns the matching file name.
  static String? pickFolderCover({
    required Iterable<String> fileNames,
    String? albumTitle,
    String? audioStem,
  }) {
    String norm(String value) => value
        .trim()
        .toLowerCase()
        .replaceAll('_', ' ')
        .replaceAll(RegExp(r'\s+'), ' ');
    final album = albumTitle == null ? '' : norm(albumTitle);
    final stem = audioStem == null ? '' : norm(audioStem);
    String? best;
    var bestScore = 0;
    var bestExtRank = 99;
    for (final name in fileNames) {
      final dot = name.lastIndexOf('.');
      if (dot <= 0) continue;
      final ext = name.substring(dot).toLowerCase();
      if (!coverImageExtensions.contains(ext)) continue;
      final base = norm(name.substring(0, dot));
      var score = 0;
      if (base == 'cover') {
        score = 60;
      } else if (base == 'folder') {
        score = 55;
      } else if (base == 'front') {
        score = 54;
      } else if (album.isNotEmpty && base == album) {
        score = 45;
      } else if (base == 'album') {
        score = 40;
      } else if (stem.isNotEmpty && base == stem) {
        score = 35;
      }
      if (score == 0) continue;
      final extRank = switch (ext) {
        '.jpg' || '.jpeg' => 0,
        '.png' => 1,
        '.webp' => 2,
        _ => 3,
      };
      final better =
          score > bestScore ||
          (score == bestScore && extRank < bestExtRank) ||
          (score == bestScore &&
              extRank == bestExtRank &&
              best != null &&
              name.compareTo(best) < 0);
      if (better) {
        best = name;
        bestScore = score;
        bestExtRank = extRank;
      }
    }
    return best;
  }

  /// Cleans a tag value and rejects generic placeholder names.
  static String cleanTag(Object? value) {
    if (value == null) return _junkTagValues;
    var text = value
        .toString()
        .replaceAll('\u0000', '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (text.isEmpty) return '';
    if (_junkTags.contains(text.toLowerCase())) return '';
    text = _stripDecorations(text);
    if (text.isEmpty) return '';
    if (_junkTags.contains(text.toLowerCase())) return '';
    return text;
  }

  /// Removes auto-generated `- Topic` suffixes from artist names.
  static String stripTopic(String artist) {
    var value = artist.trim();
    if (value.toLowerCase().endsWith(' - topic')) {
      value = value.substring(0, value.length - 8).trim();
    }
    return value;
  }

  /// Derives a title and artist from a file name when tags are missing.
  static ({String title, String artist}) parseFileName(
    String path, {
    Set<String> knownArtists = const <String>{},
  }) {
    var stem = p.basenameWithoutExtension(path);
    stem = _stripDecorations(stem);
    stem = stem.replaceAll('_', ' ');
    stem = stem.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (stem.isEmpty) {
      return (title: tr('Untitled track', 'Unbenannter Titel'), artist: '');
    }

    final separator = RegExp(r'\s+[-–—]\s+').firstMatch(stem);
    if (separator != null) {
      final left = stem.substring(0, separator.start).trim();
      final right = stem.substring(separator.end).trim();
      if (left.isNotEmpty && right.isNotEmpty) {
        final leftKey = left.toLowerCase();
        final rightKey = right.toLowerCase();
        final leftKnown = knownArtists.contains(leftKey);
        final rightKnown = knownArtists.contains(rightKey);
        if (leftKnown && !rightKnown) {
          return (title: right, artist: stripTopic(left));
        }
        if (rightKnown && !leftKnown) {
          return (title: left, artist: stripTopic(right));
        }
        final handlePattern = RegExp(r'^[a-z0-9._$]+$');
        if (handlePattern.hasMatch(right) && !handlePattern.hasMatch(left)) {
          return (title: left, artist: stripTopic(right));
        }
        return (title: right, artist: stripTopic(left));
      }
    }
    return (title: stem, artist: '');
  }

  static String _stripDecorations(String input) {
    var out = input;
    for (final pattern in _decorationPatterns) {
      out = out.replaceAll(pattern, ' ');
    }
    out = out.replaceAll(RegExp(r'\s+'), ' ').trim();
    out = out.replaceAll(RegExp(r'[\s\-–—]+$'), '').trim();
    return out;
  }
}

List<Map<String, dynamic>> _scanSync(
  List<String> folders,
  String coverDir,
  List<Map<String, dynamic>>? previous,
) {
  final files = <_ScannedFile>[];
  final reused = <Map<String, dynamic>>[];
  final seenPaths = <String>{};
  final previousByPath = <String, Map<String, dynamic>>{};
  if (previous != null) {
    for (final row in previous) {
      final path = row['path'];
      if (path is! String || path.isEmpty) continue;
      previousByPath[p.normalize(p.absolute(path)).toLowerCase()] = row;
    }
  }
  final folderImages = <String, Map<String, String>>{};

  Map<String, String> imagesOf(String directoryPath) {
    return folderImages.putIfAbsent(directoryPath, () {
      final images = <String, String>{};
      try {
        for (final entity in Directory(directoryPath).listSync()) {
          if (entity is! File) continue;
          final name = p.basename(entity.path);
          final dot = name.lastIndexOf('.');
          if (dot <= 0) continue;
          final ext = name.substring(dot).toLowerCase();
          if (!LibraryScanner.coverImageExtensions.contains(ext)) continue;
          images.putIfAbsent(name.toLowerCase(), () => entity.path);
        }
      } catch (_) {
        // A folder without read access simply has no fallback images.
      }
      return images;
    });
  }

  for (final rootFolder in folders) {
    final directory = Directory(rootFolder);
    if (!directory.existsSync()) continue;
    List<FileSystemEntity> entities;
    try {
      entities = directory.listSync(recursive: true, followLinks: false);
    } catch (_) {
      continue;
    }
    for (final entity in entities) {
      if (entity is! File) continue;
      final extension = p.extension(entity.path).toLowerCase();
      if (!kAudioExtensions.contains(extension)) continue;
      final normalizedKey = p.normalize(p.absolute(entity.path)).toLowerCase();
      if (!seenPaths.add(normalizedKey)) continue;

      int sizeBytes;
      DateTime modifiedAt;
      try {
        final stat = entity.statSync();
        sizeBytes = stat.size;
        modifiedAt = stat.modified;
      } catch (_) {
        continue;
      }

      final cached = previousByPath[normalizedKey];
      if (cached != null &&
          cached['sizeBytes'] == sizeBytes &&
          cached['modifiedAt'] == modifiedAt.toIso8601String() &&
          _cachedCoverAvailable(cached['coverPath']) &&
          (cached['coverPath'] != null ||
              !_folderCoverAppeared(
                imagesOf(p.dirname(entity.path)),
                cached['albumTag'],
                p.basenameWithoutExtension(entity.path),
              ))) {
        final row = Map<String, dynamic>.of(cached);
        row['rootFolder'] = rootFolder;
        reused.add(row);
        continue;
      }

      AudioMetadata? metadata;
      try {
        metadata = readMetadata(entity, getImage: true);
      } catch (_) {
        metadata = null;
      }

      final pictures = metadata?.pictures ?? const <Picture>[];
      final rawTitle = LibraryScanner.cleanTag(metadata?.title);
      final rawAlbum = LibraryScanner.cleanTag(metadata?.album);
      var coverPath = _persistCover(_pickCover(pictures), coverDir);
      coverPath ??= _persistFolderCover(
        imagesOf(p.dirname(entity.path)),
        albumTitle: rawAlbum,
        audioStem: p.basenameWithoutExtension(entity.path),
        coverDir: coverDir,
      );

      DateTime? year;
      if (metadata != null &&
          metadata.year != null &&
          metadata.year!.year > 0 &&
          metadata.year!.year < 3000) {
        year = metadata.year;
      }

      var trackNumber = metadata?.trackNumber;
      if (trackNumber != null && trackNumber <= 0) trackNumber = null;
      var discNumber = metadata?.discNumber;
      if (discNumber != null && discNumber <= 0) discNumber = null;

      String? genre;
      if (metadata != null && metadata.genres.isNotEmpty) {
        final cleaned = metadata.genres
            .map(LibraryScanner.cleanTag)
            .where((value) => value.isNotEmpty)
            .take(2)
            .join(', ');
        if (cleaned.isNotEmpty) genre = cleaned;
      }

      final rawArtist = LibraryScanner.stripTopic(
        LibraryScanner.cleanTag(metadata?.artist),
      );

      files.add(
        _ScannedFile(
          path: entity.path,
          rootFolder: rootFolder,
          sizeBytes: sizeBytes,
          modifiedAt: modifiedAt,
          rawTitle: rawTitle,
          rawArtist: rawArtist,
          rawAlbum: rawAlbum,
          rawAlbumArtist: LibraryScanner.stripTopic(
            LibraryScanner.cleanTag(metadata?.albumArtist),
          ),
          coverPath: coverPath,
          durationMs: metadata?.duration?.inMilliseconds ?? 0,
          year: year?.year,
          trackNumber: trackNumber,
          discNumber: discNumber,
          genre: genre,
        ),
      );
    }
  }

  files.sort((a, b) => a.path.toLowerCase().compareTo(b.path.toLowerCase()));

  final knownArtists = <String>{
    for (final file in files)
      if (file.rawArtist.isNotEmpty) file.rawArtist.toLowerCase(),
  };

  final result = <Map<String, dynamic>>[...reused];
  for (final file in files) {
    final parsed = LibraryScanner.parseFileName(
      file.path,
      knownArtists: knownArtists,
    );

    var title = file.rawTitle;
    var artist = file.rawArtist;

    if (title.isEmpty) {
      title = parsed.title;
      if (artist.isEmpty) artist = parsed.artist;
    } else if (artist.isEmpty) {
      final parsedMatchesTitle =
          parsed.title.toLowerCase() == title.toLowerCase();
      if (parsedMatchesTitle ||
          knownArtists.contains(parsed.artist.toLowerCase())) {
        artist = parsed.artist;
      }
    }
    if (title.isEmpty) title = tr('Untitled track', 'Unbenannter Titel');
    if (artist.isEmpty) {
      artist = tr('Unknown artist', 'Unbekannter Künstler');
    }

    final album = file.rawAlbum.isNotEmpty ? file.rawAlbum : null;
    final albumArtist = file.rawAlbumArtist.isNotEmpty
        ? file.rawAlbumArtist
        : null;

    result.add(<String, dynamic>{
      'path': file.path,
      'title': title,
      'artist': artist,
      'albumTag': album,
      'albumArtistTag': album == null ? null : albumArtist,
      'coverPath': file.coverPath,
      'durationMs': file.durationMs,
      'year': file.year,
      'trackNumber': file.trackNumber,
      'discNumber': file.discNumber,
      'genre': file.genre,
      'sizeBytes': file.sizeBytes,
      'modifiedAt': file.modifiedAt.toIso8601String(),
      'rootFolder': file.rootFolder,
    });
  }
  result.sort(
    (a, b) => (a['path'] as String).toLowerCase().compareTo(
      (b['path'] as String).toLowerCase(),
    ),
  );
  return result;
}

bool _cachedCoverAvailable(Object? coverPath) {
  if (coverPath == null) return true;
  if (coverPath is! String || coverPath.isEmpty) return false;
  try {
    return File(coverPath).existsSync();
  } catch (_) {
    return false;
  }
}

/// True when the folder now holds a cover image that fits the track. A cached
/// track without cover is then read again, for example after the user added
/// `cover.jpg` while MyCadence was running.
bool _folderCoverAppeared(
  Map<String, String> images,
  Object? albumTag,
  String audioStem,
) {
  if (images.isEmpty) return false;
  return LibraryScanner.pickFolderCover(
        fileNames: images.values.map(p.basename),
        albumTitle: albumTag is String ? albumTag : null,
        audioStem: audioStem,
      ) !=
      null;
}

class _ScannedFile {
  const _ScannedFile({
    required this.path,
    required this.rootFolder,
    required this.sizeBytes,
    required this.modifiedAt,
    required this.rawTitle,
    required this.rawArtist,
    required this.rawAlbum,
    required this.rawAlbumArtist,
    required this.coverPath,
    required this.durationMs,
    required this.year,
    required this.trackNumber,
    required this.discNumber,
    required this.genre,
  });

  final String path;
  final String rootFolder;
  final int sizeBytes;
  final DateTime modifiedAt;
  final String rawTitle;
  final String rawArtist;
  final String rawAlbum;
  final String rawAlbumArtist;
  final String? coverPath;
  final int durationMs;
  final int? year;
  final int? trackNumber;
  final int? discNumber;
  final String? genre;
}

Picture? _pickCover(List<Picture> pictures) {
  for (final picture in pictures) {
    if (picture.pictureType == PictureType.coverFront &&
        picture.bytes.isNotEmpty) {
      return picture;
    }
  }
  for (final picture in pictures) {
    if (picture.bytes.isNotEmpty) return picture;
  }
  return null;
}

String? _persistCover(Picture? picture, String coverDir) {
  if (picture == null || picture.bytes.isEmpty) return null;
  if (picture.bytes.length > 14 * 1024 * 1024) return null;
  return _persistCoverBytes(
    picture.bytes,
    picture.mimetype.toLowerCase(),
    coverDir,
  );
}

String? _persistFolderCover(
  Map<String, String> images, {
  required String? albumTitle,
  required String audioStem,
  required String coverDir,
}) {
  if (images.isEmpty) return null;
  final chosen = LibraryScanner.pickFolderCover(
    fileNames: images.keys,
    albumTitle: albumTitle,
    audioStem: audioStem,
  );
  if (chosen == null) return null;
  final path = images[chosen];
  if (path == null) return null;
  try {
    final file = File(path);
    final length = file.lengthSync();
    if (length <= 0 || length > 14 * 1024 * 1024) return null;
    final ext = p.extension(path).toLowerCase();
    final mime = ext == '.png'
        ? 'image/png'
        : ext == '.webp'
        ? 'image/webp'
        : ext == '.bmp'
        ? 'image/bmp'
        : 'image/jpeg';
    return _persistCoverBytes(file.readAsBytesSync(), mime, coverDir);
  } catch (_) {
    return null;
  }
}

String? _persistCoverBytes(Uint8List bytes, String mime, String coverDir) {
  if (bytes.isEmpty || bytes.length > 14 * 1024 * 1024) return null;
  try {
    final digest = sha1.convert(bytes).toString();
    final extension = mime.contains('png')
        ? '.png'
        : mime.contains('webp')
        ? '.webp'
        : mime.contains('bmp')
        ? '.bmp'
        : '.jpg';
    final directory = Directory(coverDir);
    if (!directory.existsSync()) directory.createSync(recursive: true);
    final target = File(p.join(coverDir, '$digest$extension'));
    if (!target.existsSync()) target.writeAsBytesSync(bytes);
    return target.path;
  } catch (_) {
    return null;
  }
}
