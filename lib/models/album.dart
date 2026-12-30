import '../core/l10n.dart';
import 'track.dart';

/// A release made of one or more tracks.
class Album {
  const Album({
    required this.id,
    required this.title,
    required this.artist,
    required this.tracks,
    required this.isSingle,
    required this.coverPath,
    required this.year,
    required this.newestAt,
  });

  final String id;
  final String title;
  final String artist;
  final List<Track> tracks;

  /// True when the tracks have no album tag and the album is built per track.
  final bool isSingle;
  final String? coverPath;
  final int? year;
  final DateTime newestAt;

  String get seed => 'album:$id';

  Duration get duration =>
      tracks.fold(Duration.zero, (sum, track) => sum + track.duration);

  String get kindLabel {
    if (isSingle) return tr('Single track', 'Einzeltitel');
    if (tracks.length == 1) return 'Single';
    return 'Album';
  }

  String get metaLine {
    final parts = <String>[
      kindLabel,
      if (year != null && year! > 0) '$year',
      if (tracks.length > 1)
        trPlural(
          tracks.length,
          '{count} track',
          '{count} tracks',
          '{count} Titel',
          '{count} Titel',
          <String, Object?>{'count': tracks.length},
        ),
    ];
    return parts.join(' · ');
  }
}
