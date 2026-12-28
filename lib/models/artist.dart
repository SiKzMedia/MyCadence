import 'album.dart';
import 'track.dart';

/// An artist built from tags and file-name fallbacks.
class Artist {
  const Artist({
    required this.name,
    required this.tracks,
    required this.albums,
    required this.coverPath,
  });

  final String name;
  final List<Track> tracks;
  final List<Album> albums;
  final String? coverPath;

  String get seed => 'artist:$name';
}
