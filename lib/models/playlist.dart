import '../core/l10n.dart';
import 'track.dart';

/// A named list of songs that the user put together.
class Playlist {
  const Playlist({
    required this.id,
    required this.name,
    required this.tracks,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final List<Track> tracks;
  final DateTime createdAt;
  final DateTime updatedAt;

  String get seed => 'playlist:$id';

  Playlist copyWith({String? name, List<Track>? tracks, DateTime? updatedAt}) {
    return Playlist(
      id: id,
      name: name ?? this.name,
      tracks: tracks ?? this.tracks,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'name': name,
    'tracks': tracks.map((track) => track.toJson()).toList(growable: false),
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
  };

  factory Playlist.fromJson(Map<String, dynamic> json) {
    final rawTracks = json['tracks'];
    return Playlist(
      id: json['id'] as String? ?? '',
      name:
          json['name'] as String? ?? tr('Playlist', 'Wiedergabeliste'),
      tracks: rawTracks is List
          ? List<Track>.unmodifiable(
              rawTracks.whereType<Map<String, dynamic>>().map(Track.fromJson),
            )
          : const <Track>[],
      createdAt:
          DateTime.tryParse(json['createdAt'] as String? ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
      updatedAt:
          DateTime.tryParse(json['updatedAt'] as String? ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
    );
  }
}
