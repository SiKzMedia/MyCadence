import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// The catalogue could not be reached; the result is not a definitive miss.
class CoverLookupUnavailable implements Exception {
  const CoverLookupUnavailable();
}

/// Looks up a matching album or track cover on keyless public catalogues.
///
/// iTunes Search is asked first, Deezer is the fallback. Results are only
/// accepted when both title and artist match closely enough.
class CoverLookupService {
  CoverLookupService({
    HttpClient? httpClient,
    Future<void> Function(Duration)? delay,
  }) : _client = httpClient,
       _delay = delay ?? Future<void>.delayed;

  HttpClient? _client;
  final Future<void> Function(Duration) _delay;

  HttpClient get _http =>
      _client ??= HttpClient()..connectionTimeout = const Duration(seconds: 8);

  void dispose() {
    _client?.close(force: true);
    _client = null;
  }

  static const String _userAgent = 'Rille/1.0 (local music player)';

  /// Returns the cover image bytes or `null` when no confident match exists.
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
    var unavailable = false;
    Uint8List? bytes;
    try {
      bytes = album != null
          ? await _fromItunes(
              artist: artist,
              albumTitle: album,
              trackTitle: trackTitle,
            )
          : await _fromItunes(artist: artist, trackTitle: trackTitle);
    } on CoverLookupUnavailable {
      unavailable = true;
    }
    if (bytes != null) return bytes;
    await _delay(const Duration(milliseconds: 180));
    try {
      bytes = album != null
          ? await _fromDeezer(
              artist: artist,
              albumTitle: album,
              trackTitle: trackTitle,
            )
          : await _fromDeezer(artist: artist, trackTitle: trackTitle);
    } on CoverLookupUnavailable {
      unavailable = true;
    }
    if (bytes != null) return bytes;
    // Only a definitive "no match" from both catalogues is a miss.
    if (unavailable) throw const CoverLookupUnavailable();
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

  Future<Uint8List?> _fromItunes({
    required String artist,
    String? albumTitle,
    required String trackTitle,
  }) async {
    final isAlbum = albumTitle != null && albumTitle.trim().isNotEmpty;
    final wantedTitle = isAlbum ? albumTitle : trackTitle;
    final term = isAlbum ? '$artist $albumTitle' : '$artist $trackTitle';
    final uri = Uri.https('itunes.apple.com', '/search', <String, String>{
      'term': term,
      'entity': isAlbum ? 'album' : 'song',
      'limit': '8',
      'media': 'music',
      'country': 'DE',
    });
    final json = await _getJson(uri);
    final rawResults = json['results'];
    if (rawResults is! List) throw const CoverLookupUnavailable();

    _Candidate? best;
    var bestScore = 0.0;
    for (final raw in rawResults) {
      if (raw is! Map) continue;
      final candidateTitle =
          (isAlbum ? raw['collectionName'] : raw['trackName'])?.toString() ??
          '';
      final candidateArtist = raw['artistName']?.toString() ?? '';
      final artwork = raw['artworkUrl100']?.toString() ?? '';
      if (candidateTitle.isEmpty || artwork.isEmpty) continue;
      final score = _matchScore(
        wantedTitle: wantedTitle,
        candidateTitle: candidateTitle,
        wantedArtist: artist,
        candidateArtist: candidateArtist,
      );
      if (score > bestScore) {
        bestScore = score;
        best = _Candidate(artwork.replaceAll('100x100bb', '600x600bb'));
      }
    }
    if (best == null || bestScore < 0.78) return null;
    return _downloadImage(best.artworkUrl);
  }

  Future<Uint8List?> _fromDeezer({
    required String artist,
    String? albumTitle,
    required String trackTitle,
  }) async {
    final isAlbum = albumTitle != null && albumTitle.trim().isNotEmpty;
    final wantedTitle = isAlbum ? albumTitle : trackTitle;
    final term = isAlbum ? '$artist $albumTitle' : '$artist $trackTitle';
    final path = isAlbum ? '/search/album' : '/search';
    final uri = Uri.https('api.deezer.com', path, <String, String>{
      'q': term,
      'limit': '8',
    });
    final json = await _getJson(uri);
    final rawResults = json['data'];
    if (rawResults is! List) throw const CoverLookupUnavailable();

    _Candidate? best;
    var bestScore = 0.0;
    for (final raw in rawResults) {
      if (raw is! Map) continue;
      String candidateTitle;
      String candidateArtist;
      String artwork;
      if (isAlbum) {
        candidateTitle = raw['title']?.toString() ?? '';
        final rawArtist = raw['artist'];
        candidateArtist = rawArtist is Map
            ? (rawArtist['name']?.toString() ?? '')
            : '';
        artwork = (raw['cover_big'] ?? raw['cover_xl'])?.toString() ?? '';
      } else {
        final rawAlbum = raw['album'];
        candidateTitle = raw['title']?.toString() ?? '';
        final rawArtist = raw['artist'];
        candidateArtist = rawArtist is Map
            ? (rawArtist['name']?.toString() ?? '')
            : '';
        artwork = rawAlbum is Map
            ? ((rawAlbum['cover_big'] ?? rawAlbum['cover_xl'])?.toString() ??
                  '')
            : '';
      }
      if (candidateTitle.isEmpty || artwork.isEmpty) continue;
      final score = _matchScore(
        wantedTitle: wantedTitle,
        candidateTitle: candidateTitle,
        wantedArtist: artist,
        candidateArtist: candidateArtist,
      );
      if (score > bestScore) {
        bestScore = score;
        best = _Candidate(artwork);
      }
    }
    if (best == null || bestScore < 0.78) return null;
    return _downloadImage(best.artworkUrl);
  }

  Future<Map<String, dynamic>> _getJson(Uri uri) async {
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

class _Candidate {
  const _Candidate(this.artworkUrl);

  final String artworkUrl;
}
