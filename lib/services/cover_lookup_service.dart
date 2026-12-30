import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// The catalogue could not be reached; the result is not a definitive miss.
class CoverLookupUnavailable implements Exception {
  const CoverLookupUnavailable();
}

/// One catalogue hit with the fields needed to rank it.
class CoverCandidate {
  const CoverCandidate({
    required this.title,
    required this.artist,
    required this.artworkUrl,
  });

  final String title;
  final String artist;
  final String artworkUrl;
}

/// Looks up a matching album or track cover on keyless public catalogues.
///
/// iTunes Search is asked first, Deezer is the fallback. A hit is accepted
/// when both title and artist match closely enough. When no catalogue lists
/// the exact song or album, the search falls back to the most plausible cover
/// from the same artist: the closest song hit (its artwork is the album
/// cover) or the artist's closest album. Tribute and karaoke acts never
/// count as the same artist.
class CoverLookupService {
  CoverLookupService({
    HttpClient? httpClient,
    Future<void> Function(Duration)? delay,
    this.fetchJson,
    this.fetchImage,
  }) : _client = httpClient,
       _delay = delay ?? Future<void>.delayed;

  HttpClient? _client;
  final Future<void> Function(Duration) _delay;

  /// Optional replacements for the catalogue requests (tests, previews).
  final Future<Map<String, dynamic>> Function(Uri uri)? fetchJson;
  final Future<Uint8List?> Function(String url)? fetchImage;

  HttpClient get _http =>
      _client ??= HttpClient()..connectionTimeout = const Duration(seconds: 8);

  void dispose() {
    _client?.close(force: true);
    _client = null;
  }

  static const String _userAgent = 'MyCadence/1.0 (local music player)';

  /// Returns the cover image bytes or `null` when no plausible match exists.
  ///
  /// Pass [albumTitle] for a release, or only [trackTitle] for untagged files.
  Future<Uint8List?> lookup({
    required String artist,
    String? albumTitle,
    required String trackTitle,
  }) async {
    if (!_artistIsUsable(artist)) return null;
    final album = albumTitle != null && albumTitle.trim().isNotEmpty
        ? albumTitle
        : null;
    final isAlbum = album != null;
    final wantedTitle = isAlbum ? album : trackTitle;
    var itunesDown = false;
    var deezerDown = false;

    Future<Uint8List?> downloadItunes(String? url) async {
      if (url == null) return null;
      try {
        return await _downloadImage(url);
      } on CoverLookupUnavailable {
        itunesDown = true;
        return null;
      }
    }

    Future<Uint8List?> downloadDeezer(String? url) async {
      if (url == null) return null;
      try {
        return await _downloadImage(url);
      } on CoverLookupUnavailable {
        deezerDown = true;
        return null;
      }
    }

    // 1. A confident match for the exact song or album, iTunes first.
    final itunes = await _itunesSearch(
      artist: artist,
      albumTitle: album,
      trackTitle: trackTitle,
    );
    itunesDown = itunes.down;
    var bytes = await downloadItunes(
      bestMatch(
        candidates: itunes.hits,
        wantedTitle: wantedTitle,
        wantedArtist: artist,
      )?.artworkUrl,
    );
    var deezer = (hits: const <CoverCandidate>[], down: false);
    if (bytes == null) {
      await _delay(const Duration(milliseconds: 180));
      deezer = await _deezerSearch(
        artist: artist,
        albumTitle: album,
        trackTitle: trackTitle,
      );
      deezerDown = deezer.down;
      bytes = await downloadDeezer(
        bestMatch(
          candidates: deezer.hits,
          wantedTitle: wantedTitle,
          wantedArtist: artist,
        )?.artworkUrl,
      );
    }
    if (bytes != null) return bytes;
    if (itunesDown && deezerDown) throw const CoverLookupUnavailable();

    // 2. No confident match: the most plausible cover from the same artist.
    //    The fallback reuses the hits of the first round, so no search runs
    //    twice.
    if (!itunesDown) {
      await _delay(const Duration(milliseconds: 180));
      final fallback = await _itunesFallback(
        artist: artist,
        albumTitle: album,
        trackTitle: trackTitle,
        hits: itunes.hits,
      );
      if (fallback.down) itunesDown = true;
      bytes = await downloadItunes(fallback.url);
      if (bytes != null) return bytes;
    }
    if (!deezerDown) {
      await _delay(const Duration(milliseconds: 180));
      final fallback = await _deezerFallback(
        artist: artist,
        albumTitle: album,
        trackTitle: trackTitle,
        hits: deezer.hits,
      );
      if (fallback.down) deezerDown = true;
      bytes = await downloadDeezer(fallback.url);
      if (bytes != null) return bytes;
    }
    // Only a definitive "no match" from the reachable catalogues is a miss.
    if (itunesDown || deezerDown) throw const CoverLookupUnavailable();
    return null;
  }

  bool _artistIsUsable(String artist) {
    final normalized = _normalize(artist);
    if (normalized.isEmpty) return false;
    const blocked = <String>{
      'unbekannter kunstler',
      'unknown artist',
      'unknown',
      'various artists',
      'verschiedene kunstler',
      'verschiedene interpreten',
      'various',
    };
    return !blocked.contains(normalized);
  }

  /// Primary iTunes search for the album or the song.
  Future<({List<CoverCandidate> hits, bool down})> _itunesSearch({
    required String artist,
    String? albumTitle,
    required String trackTitle,
  }) async {
    final isAlbum = albumTitle != null && albumTitle.trim().isNotEmpty;
    final term = isAlbum ? '$artist $albumTitle' : '$artist $trackTitle';
    final uri = Uri.https('itunes.apple.com', '/search', <String, String>{
      'term': term,
      'entity': isAlbum ? 'album' : 'song',
      'limit': '8',
      'media': 'music',
      'country': 'DE',
    });
    try {
      return (
        hits: _itunesCandidates(await _getJson(uri), isAlbum: isAlbum),
        down: false,
      );
    } on CoverLookupUnavailable {
      return (hits: const <CoverCandidate>[], down: true);
    }
  }

  /// Most plausible iTunes cover by the same artist when no confident hit
  /// exists.
  Future<({String? url, bool down})> _itunesFallback({
    required String artist,
    String? albumTitle,
    required String trackTitle,
    required List<CoverCandidate> hits,
  }) async {
    final isAlbum = albumTitle != null && albumTitle.trim().isNotEmpty;
    final wantedTitle = isAlbum ? albumTitle : trackTitle;
    if (!isAlbum) {
      // A song hit carries its album cover: the song by the same artist with
      // the closest title gives the most likely album cover.
      final closestSong = closestMatch(
        candidates: hits,
        wantedTitle: trackTitle,
        wantedArtist: artist,
      );
      if (closestSong != null) {
        return (url: closestSong.artworkUrl, down: false);
      }
    } else {
      final closestAlbum = closestMatch(
        candidates: hits,
        wantedTitle: wantedTitle,
        wantedArtist: artist,
      );
      if (closestAlbum != null) {
        return (url: closestAlbum.artworkUrl, down: false);
      }
    }
    // Nothing suitable among the hits: choose the artist's closest album.
    try {
      final albums = await _itunesArtistAlbums(artist);
      return (
        url: closestMatch(
          candidates: albums,
          wantedTitle: wantedTitle,
          wantedArtist: artist,
        )?.artworkUrl,
        down: false,
      );
    } on CoverLookupUnavailable {
      return (url: null, down: true);
    }
  }

  /// Albums of [artist] in iTunes relevance order.
  Future<List<CoverCandidate>> _itunesArtistAlbums(String artist) async {
    final uri = Uri.https('itunes.apple.com', '/search', <String, String>{
      'term': artist,
      'entity': 'album',
      'attribute': 'artistTerm',
      'limit': '12',
      'media': 'music',
      'country': 'DE',
    });
    return _itunesCandidates(await _getJson(uri), isAlbum: true);
  }

  List<CoverCandidate> _itunesCandidates(
    Map<String, dynamic> json, {
    required bool isAlbum,
  }) {
    final rawResults = json['results'];
    if (rawResults is! List) throw const CoverLookupUnavailable();
    final candidates = <CoverCandidate>[];
    for (final raw in rawResults) {
      if (raw is! Map) continue;
      final title =
          (isAlbum ? raw['collectionName'] : raw['trackName'])?.toString() ??
          '';
      final artist = raw['artistName']?.toString() ?? '';
      final artwork = raw['artworkUrl100']?.toString() ?? '';
      if (title.isEmpty || artwork.isEmpty) continue;
      candidates.add(
        CoverCandidate(
          title: title,
          artist: artist,
          artworkUrl: artwork.replaceAll('100x100bb', '600x600bb'),
        ),
      );
    }
    return candidates;
  }

  /// Primary Deezer search for the album or the song.
  Future<({List<CoverCandidate> hits, bool down})> _deezerSearch({
    required String artist,
    String? albumTitle,
    required String trackTitle,
  }) async {
    final isAlbum = albumTitle != null && albumTitle.trim().isNotEmpty;
    final term = isAlbum ? '$artist $albumTitle' : '$artist $trackTitle';
    final path = isAlbum ? '/search/album' : '/search';
    final uri = Uri.https('api.deezer.com', path, <String, String>{
      'q': term,
      'limit': '8',
    });
    try {
      return (
        hits: _deezerCandidates(await _getJson(uri), isAlbum: isAlbum),
        down: false,
      );
    } on CoverLookupUnavailable {
      return (hits: const <CoverCandidate>[], down: true);
    }
  }

  /// Most plausible Deezer cover by the same artist when no confident hit
  /// exists.
  Future<({String? url, bool down})> _deezerFallback({
    required String artist,
    String? albumTitle,
    required String trackTitle,
    required List<CoverCandidate> hits,
  }) async {
    final isAlbum = albumTitle != null && albumTitle.trim().isNotEmpty;
    final wantedTitle = isAlbum ? albumTitle : trackTitle;
    if (!isAlbum) {
      final closestSong = closestMatch(
        candidates: hits,
        wantedTitle: trackTitle,
        wantedArtist: artist,
      );
      if (closestSong != null) {
        return (url: closestSong.artworkUrl, down: false);
      }
    } else {
      final closestAlbum = closestMatch(
        candidates: hits,
        wantedTitle: wantedTitle,
        wantedArtist: artist,
      );
      if (closestAlbum != null) {
        return (url: closestAlbum.artworkUrl, down: false);
      }
    }
    // Nothing suitable among the hits: choose the artist's closest album.
    try {
      final albums = await _deezerArtistAlbums(artist);
      return (
        url: closestMatch(
          candidates: albums,
          wantedTitle: wantedTitle,
          wantedArtist: artist,
        )?.artworkUrl,
        down: false,
      );
    } on CoverLookupUnavailable {
      return (url: null, down: true);
    }
  }

  /// Albums of [artist] in Deezer relevance order.
  Future<List<CoverCandidate>> _deezerArtistAlbums(String artist) async {
    final uri = Uri.https('api.deezer.com', '/search/album', <String, String>{
      'q': artist,
      'limit': '12',
    });
    return _deezerCandidates(await _getJson(uri), isAlbum: true);
  }

  List<CoverCandidate> _deezerCandidates(
    Map<String, dynamic> json, {
    required bool isAlbum,
  }) {
    final rawResults = json['data'];
    if (rawResults is! List) throw const CoverLookupUnavailable();
    final candidates = <CoverCandidate>[];
    for (final raw in rawResults) {
      if (raw is! Map) continue;
      String title;
      String artist;
      String artwork;
      if (isAlbum) {
        title = raw['title']?.toString() ?? '';
        final rawArtist = raw['artist'];
        artist = rawArtist is Map ? (rawArtist['name']?.toString() ?? '') : '';
        artwork = (raw['cover_big'] ?? raw['cover_xl'])?.toString() ?? '';
      } else {
        final rawAlbum = raw['album'];
        title = raw['title']?.toString() ?? '';
        final rawArtist = raw['artist'];
        artist = rawArtist is Map ? (rawArtist['name']?.toString() ?? '') : '';
        artwork = rawAlbum is Map
            ? ((rawAlbum['cover_big'] ?? rawAlbum['cover_xl'])?.toString() ??
                  '')
            : '';
      }
      if (title.isEmpty || artwork.isEmpty) continue;
      candidates.add(
        CoverCandidate(title: title, artist: artist, artworkUrl: artwork),
      );
    }
    return candidates;
  }

  Future<Map<String, dynamic>> _getJson(Uri uri) async {
    final custom = fetchJson;
    if (custom != null) {
      try {
        return await custom(uri);
      } catch (_) {
        throw const CoverLookupUnavailable();
      }
    }
    try {
      final request = await _http
          .getUrl(uri)
          .timeout(const Duration(seconds: 8));
      request.headers.set(HttpHeaders.userAgentHeader, _userAgent);
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final response = await request.close().timeout(
        const Duration(seconds: 8),
      );
      if (response.statusCode != 200) {
        await response.drain<void>();
        throw const CoverLookupUnavailable();
      }
      final body = await response
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 8));
      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) {
        throw const CoverLookupUnavailable();
      }
      return decoded;
    } on CoverLookupUnavailable {
      rethrow;
    } catch (_) {
      throw const CoverLookupUnavailable();
    }
  }

  Future<Uint8List?> _downloadImage(String url) async {
    final custom = fetchImage;
    if (custom != null) {
      try {
        return await custom(url);
      } catch (_) {
        throw const CoverLookupUnavailable();
      }
    }
    final uri = Uri.tryParse(url);
    if (uri == null) return null;
    try {
      final request = await _http
          .getUrl(uri)
          .timeout(const Duration(seconds: 8));
      request.headers.set(HttpHeaders.userAgentHeader, _userAgent);
      final response = await request.close().timeout(
        const Duration(seconds: 8),
      );
      if (response.statusCode != 200) {
        await response.drain<void>();
        throw const CoverLookupUnavailable();
      }
      final contentType = response.headers.contentType?.mimeType ?? '';
      if (!contentType.startsWith('image/')) {
        await response.drain<void>();
        return null;
      }
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in response.timeout(const Duration(seconds: 10))) {
        bytes.add(chunk);
        if (bytes.length > 8 * 1024 * 1024) return null;
      }
      if (bytes.isEmpty) return null;
      return bytes.takeBytes();
    } on CoverLookupUnavailable {
      rethrow;
    } catch (_) {
      throw const CoverLookupUnavailable();
    }
  }

  double _matchScore({
    required String wantedTitle,
    required String candidateTitle,
    required String wantedArtist,
    required String candidateArtist,
  }) {
    final title = titleSimilarity(wantedTitle, candidateTitle);
    if (title < 0.8) return 0;
    final artist = artistSimilarity(wantedArtist, candidateArtist);
    if (artist < 0.55) return 0;
    return title * 0.65 + artist * 0.35;
  }

  /// Picks the best confident hit: title and artist must both match closely.
  CoverCandidate? bestMatch({
    required List<CoverCandidate> candidates,
    required String wantedTitle,
    required String wantedArtist,
  }) {
    CoverCandidate? best;
    var bestScore = 0.0;
    for (final candidate in candidates) {
      final score = _matchScore(
        wantedTitle: wantedTitle,
        candidateTitle: candidate.title,
        wantedArtist: wantedArtist,
        candidateArtist: candidate.artist,
      );
      if (score > bestScore) {
        bestScore = score;
        best = candidate;
      }
    }
    if (best == null || bestScore < 0.78) return null;
    return best;
  }

  /// Picks the most plausible cover from the same artist when no confident
  /// match exists.
  ///
  /// Only hits whose artist name equals or contains the wanted artist count;
  /// single shared words, tribute and karaoke acts are out, so the fallback
  /// never shows another artist's cover. Among the hits the closest title
  /// wins; when no title is close, the first one stays because the
  /// catalogues return hits by relevance.
  CoverCandidate? closestMatch({
    required List<CoverCandidate> candidates,
    required String wantedTitle,
    required String wantedArtist,
  }) {
    CoverCandidate? best;
    var bestScore = 0.0;
    for (final candidate in candidates) {
      final artist = _fallbackArtistScore(wantedArtist, candidate.artist);
      if (artist <= 0) continue;
      final title = titleSimilarity(wantedTitle, candidate.title);
      final score = artist * 0.55 + title * 0.45;
      if (score > bestScore) {
        bestScore = score;
        best = candidate;
      }
    }
    return best;
  }

  /// Artist match for the fallback cover: the names must be equal or one
  /// must contain the other. Names that only share a word ("Linkin Karaoke"
  /// for "Linkin Park") or add tribute wording do not count.
  double _fallbackArtistScore(String wanted, String candidate) {
    final left = _normalize(wanted);
    final right = _normalize(candidate);
    if (left.isEmpty || right.isEmpty) return 0;
    if (left == right) return 1;
    final shorter = left.length <= right.length ? left : right;
    final longer = left.length <= right.length ? right : left;
    final ratio = shorter.length / longer.length;
    if (!longer.contains(shorter) || ratio < 0.6) return 0;
    final extra = longer
        .replaceFirst(shorter, ' ')
        .split(' ')
        .where((word) => word.isNotEmpty);
    const blocked = <String>{
      'tribute',
      'karaoke',
      'cover',
      'covers',
      'lullaby',
      'parody',
      'made',
      'famous',
      'originally',
      'performed',
      'style',
      'sounds',
      'versus',
      'vs',
      'instrumental',
      'piano',
      'acoustic',
      'remix',
    };
    if (extra.any(blocked.contains)) return 0;
    return artistSimilarity(wanted, candidate);
  }

  /// Similarity of two release or track titles in the range 0..1.
  double titleSimilarity(String a, String b) {
    final left = _stripEdition(a);
    final right = _stripEdition(b);
    if (left.isEmpty || right.isEmpty) return 0;
    if (left == right) return 1;
    final shorter = left.length <= right.length ? left : right;
    final longer = left.length <= right.length ? right : left;
    final ratio = shorter.length / longer.length;
    if (longer.startsWith(shorter) && ratio >= 0.55) {
      return 0.72 + 0.23 * ratio;
    }
    final jaccard = _wordOverlap(left, right);
    if (jaccard >= 0.6) return 0.55 + 0.35 * jaccard;
    return 0;
  }

  /// Similarity of two artist names in the range 0..1.
  double artistSimilarity(String a, String b) {
    final left = _normalize(a);
    final right = _normalize(b);
    if (left.isEmpty || right.isEmpty) return 0;
    if (left == right) return 1;
    if (left.contains(right) || right.contains(left)) {
      final ratio =
          (left.length < right.length ? left.length : right.length) /
          (left.length > right.length ? left.length : right.length);
      return 0.6 + 0.3 * ratio;
    }
    final leftWords = left.split(' ');
    final rightWords = right.split(' ');
    if (leftWords.isNotEmpty &&
        rightWords.isNotEmpty &&
        (leftWords.first == rightWords.first ||
            leftWords.last == rightWords.last)) {
      return 0.62;
    }
    return 0;
  }

  double _wordOverlap(String a, String b) {
    final left = a.split(' ').where((w) => w.isNotEmpty).toSet();
    final right = b.split(' ').where((w) => w.isNotEmpty).toSet();
    if (left.isEmpty || right.isEmpty) return 0;
    final intersection = left.intersection(right).length;
    final union = left.union(right).length;
    if (union == 0) return 0;
    return intersection / union;
  }

  /// Lowercases, removes diacritics, punctuation and feature credits.
  String _normalize(String input) {
    var value = input.toLowerCase().trim();
    value = value
        .replaceAll('ä', 'a')
        .replaceAll('ö', 'o')
        .replaceAll('ü', 'u')
        .replaceAll('ß', 'ss')
        .replaceAll('é', 'e')
        .replaceAll('è', 'e')
        .replaceAll('ê', 'e')
        .replaceAll('á', 'a')
        .replaceAll('à', 'a')
        .replaceAll('í', 'i')
        .replaceAll('ó', 'o')
        .replaceAll('ú', 'u')
        .replaceAll('ñ', 'n')
        .replaceAll('ç', 'c');
    value = value.replaceAll(RegExp(r'\b(feat|ft|featuring)\b\.?.*$'), '');
    value = value.replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ');
    return value.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  /// Drops edition suffixes such as "(Deluxe Edition)" or "- Single".
  String _stripEdition(String input) {
    var value = input;
    value = value.replaceAll(
      RegExp(
        r'\s*[\(\[][^)\]]*(edition|deluxe|remaster\w*|version|bonus|explicit|clean|single|ep)[^)\]]*[\)\]]',
        caseSensitive: false,
      ),
      ' ',
    );
    value = value.replaceAll(
      RegExp(r'\s+[-–—]\s+(single|ep)\s*$', caseSensitive: false),
      ' ',
    );
    return _normalize(value);
  }
}
