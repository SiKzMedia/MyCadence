// Data from the Spotify Web API shown on the Spotify page.
import '../core/l10n.dart';

/// The connected Spotify account.
class SpotifyProfile {
  const SpotifyProfile({
    required this.id,
    required this.displayName,
    this.product,
    this.imageUrl,
  });

  final String id;
  final String displayName;

  /// Subscription level reported by Spotify, for example `premium` or `free`.
  /// Null when Spotify left it out: Development Mode apps get no `product`
  /// field since February 2026, so the plan is simply unknown.
  final String? product;
  final String? imageUrl;

  /// True when Spotify named the plan ([product] is known).
  bool get planKnown => product != null && product!.isNotEmpty;

  /// True only when Spotify named `premium`; false when the plan is unknown.
  bool get isPremium => product?.toLowerCase() == 'premium';
}

/// A Spotify Connect device that can play music.
class SpotifyDevice {
  const SpotifyDevice({
    required this.id,
    required this.name,
    required this.type,
    this.isActive = false,
    this.volumePercent,
    this.supportsVolume = true,
  });

  final String id;
  final String name;
  final String type;
  final bool isActive;
  final int? volumePercent;

  /// Whether the device accepts volume commands. Some TVs and game consoles
  /// play at a fixed volume.
  final bool supportsVolume;

  String get typeLabel => switch (type) {
    'Computer' => 'Computer',
    'Smartphone' => 'Smartphone',
    'Tablet' => 'Tablet',
    'Speaker' => tr('Speaker', 'Lautsprecher'),
    'TV' => tr('TV', 'Fernseher'),
    'GameConsole' => tr('Game console', 'Spielkonsole'),
    'CastVideo' || 'CastAudio' => tr('Cast device', 'Cast-Gerät'),
    'Automobile' => tr('Car', 'Auto'),
    _ => tr('Device', 'Gerät'),
  };
}

/// A playlist of the Spotify account.
class SpotifyPlaylist {
  const SpotifyPlaylist({
    required this.id,
    required this.name,
    required this.uri,
    this.description = '',
    this.ownerId = '',
    this.ownerName = '',
    this.trackCount = 0,
    this.imageUrl,
    this.isOwn = false,
  });

  final String id;
  final String name;
  final String uri;
  final String description;
  final String ownerId;
  final String ownerName;
  final int trackCount;
  final String? imageUrl;
  final bool isOwn;

  /// Returns a copy that knows whether [userId] owns this playlist.
  SpotifyPlaylist forUser(String? userId) {
    final own = ownerId.isNotEmpty && userId != null && ownerId == userId;
    if (own == isOwn) return this;
    return SpotifyPlaylist(
      id: id,
      name: name,
      uri: uri,
      description: description,
      ownerId: ownerId,
      ownerName: ownerName,
      trackCount: trackCount,
      imageUrl: imageUrl,
      isOwn: own,
    );
  }

  String get coverSeed => 'spotify-playlist:$name $ownerName';

  String get subtitle {
    final count = trPlural(
      trackCount,
      '{count} track',
      '{count} tracks',
      '{count} Titel',
      '{count} Titel',
      <String, Object?>{'count': trackCount},
    );
    if (isOwn) {
      return trf('{count} · By you', '{count} · Von dir', <String, Object?>{
        'count': count,
      });
    }
    if (ownerName.isNotEmpty) return '$count · $ownerName';
    return count;
  }
}

/// A playable Spotify track.
class SpotifyTrack {
  const SpotifyTrack({
    required this.id,
    required this.uri,
    required this.title,
    required this.artists,
    required this.album,
    this.coverUrl,
    required this.duration,
    this.explicit = false,
  });

  final String id;
  final String uri;
  final String title;
  final List<String> artists;
  final String album;
  final String? coverUrl;
  final Duration duration;
  final bool explicit;

  String get artistLine => artists.isEmpty
      ? tr('Unknown artist', 'Unbekannter Künstler')
      : artists.join(', ');

  String get coverSeed => 'spotify:$title $artistLine';

  /// Text for MyCadence's own library search.
  String get searchQuery => '$title $artistLine';
}

/// What is playing on Spotify right now.
class SpotifyPlayback {
  const SpotifyPlayback({
    required this.isPlaying,
    this.track,
    this.contextUri,
    this.device,
    required this.progress,
    required this.duration,
    this.shuffle = false,
    this.repeatMode = 'off',
  });

  final bool isPlaying;
  final SpotifyTrack? track;
  final String? contextUri;
  final SpotifyDevice? device;
  final Duration progress;
  final Duration duration;
  final bool shuffle;
  final String repeatMode;

  double get progressRatio {
    if (duration <= Duration.zero) return 0;
    return (progress.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0);
  }
}

/// One page of a paged Spotify list.
class SpotifyPage<T> {
  const SpotifyPage({
    required this.items,
    required this.hasNext,
    this.nextOffset,
  });

  final List<T> items;
  final bool hasNext;

  /// Raw item offset for the next request. This can differ from [items].length
  /// when the parser skipped entries such as podcast episodes or local files.
  final int? nextOffset;
}
