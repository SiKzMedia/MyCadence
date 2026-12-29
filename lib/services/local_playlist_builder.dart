import '../models/spotify.dart';
import '../models/track.dart';

/// Result of matching a Spotify track list against the local library.
class SpotifyLocalMatch {
  const SpotifyLocalMatch({required this.matched, required this.missing});

  /// Local tracks in Spotify order, without duplicates.
  final List<Track> matched;

  /// Spotify tracks that were not found in the local library.
  final List<SpotifyTrack> missing;

  int get total => matched.length + missing.length;
  int get missingCount => missing.length;
}

/// Finds local library tracks for Spotify tracks (title and artist).
SpotifyLocalMatch matchSpotifyToLibrary(
  Iterable<SpotifyTrack> spotifyTracks,
  Iterable<Track> library,
) {
  final byTitle = <String, List<Track>>{};
  for (final track in library) {
    if (track.isYouTube) continue;
    final key = _normalizeTitle(track.title);
    if (key.isEmpty) continue;
    (byTitle[key] ??= <Track>[]).add(track);
  }
  final matched = <Track>[];
  final missing = <SpotifyTrack>[];
  final used = <String>{};
  for (final item in spotifyTracks) {
    final candidates = byTitle[_normalizeTitle(item.title)];
    Track? best;
    var bestScore = 0;
    if (candidates != null) {
      for (final candidate in candidates) {
        final score = _artistScore(item, candidate);
        if (score > bestScore) {
          bestScore = score;
          best = candidate;
        }
      }
    }
    if (best != null && used.add(best.path.toLowerCase())) {
      matched.add(best);
    } else {
      missing.add(item);
    }
  }
  return SpotifyLocalMatch(matched: matched, missing: missing);
}

const Map<String, String> _foldings = <String, String>{
  'ä': 'a',
  'ö': 'o',
  'ü': 'u',
  'ß': 'ss',
  'á': 'a',
  'à': 'a',
  'â': 'a',
  'ã': 'a',
  'å': 'a',
  'é': 'e',
  'è': 'e',
  'ê': 'e',
  'ë': 'e',
  'í': 'i',
  'ì': 'i',
  'î': 'i',
  'ï': 'i',
  'ó': 'o',
  'ò': 'o',
  'ô': 'o',
  'õ': 'o',
  'ø': 'o',
  'ú': 'u',
  'ù': 'u',
  'û': 'u',
  'ñ': 'n',
  'ç': 'c',
  'æ': 'ae',
  'œ': 'oe',
  'ł': 'l',
};

String _fold(String value) {
  final buffer = StringBuffer();
  for (final rune in value.toLowerCase().runes) {
    final char = String.fromCharCode(rune);
    buffer.write(_foldings[char] ?? char);
  }
  return buffer.toString();
}

final RegExp _brackets = RegExp(r'[\(\[\{][^\)\]\}]*[\)\]\}]');
final RegExp _dashSuffix = RegExp(
  r'\s+-\s+(?:\d{4}\s+)?(?:remaster(?:ed)?|radio edit|single version|album version|edit|mono|stereo|live|acoustic|explicit|clean|feat\b.*|version|mix)\b.*$',
);
final RegExp _nonWord = RegExp(r'[^a-z0-9]+');

String _normalizeTitle(String raw) {
  var text = _fold(raw).replaceAll(_brackets, ' ');
  text = text.replaceAll(_dashSuffix, ' ');
  return text.replaceAll(_nonWord, ' ').trim();
}

String _normalizeArtist(String raw) {
  var text = _fold(raw);
  text = text.replaceAll(RegExp(r'\bfeat\.?\b.*$'), ' ');
  text = text.replaceAll(_nonWord, ' ').trim();
  return text;
}

const Set<String> _unknownArtists = <String>{
  'unbekannter kunstler',
  'unknown artist',
};

int _artistScore(SpotifyTrack item, Track track) {
  final localArtist = _normalizeArtist(track.artist);
  if (localArtist.isEmpty || _unknownArtists.contains(localArtist)) return 1;
  final spotifyArtists = item.artists
      .map(_normalizeArtist)
      .where((name) => name.isNotEmpty)
      .toList();
  if (spotifyArtists.isEmpty) return 1;
  for (final artist in spotifyArtists) {
    if (artist == localArtist) return 3;
  }
  for (final artist in spotifyArtists) {
    if (artist.contains(localArtist) || localArtist.contains(artist)) return 2;
  }
  final localTokens = localArtist.split(' ').toSet();
  for (final artist in spotifyArtists) {
    if (artist.split(' ').any(localTokens.contains)) return 1;
  }
  return 0;
}
