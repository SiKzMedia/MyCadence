import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:path/path.dart' as p;

/// One line of lyrics and, when timed, the moment it starts.
class LyricLine {
  const LyricLine(this.time, this.text);

  final Duration time;
  final String text;
}

/// Lyrics of a track: either timed (LRC) or plain text.
class Lyrics {
  const Lyrics({required this.lines, required this.synced});

  final List<LyricLine> lines;

  /// True when the lines carry timestamps and can follow playback.
  final bool synced;

  bool get isEmpty => lines.isEmpty;

  /// Index of the line shown at [position], or -1 before the first line.
  int indexAt(Duration position) {
    if (!synced || lines.isEmpty) return -1;
    var low = 0;
    var high = lines.length - 1;
    var result = -1;
    while (low <= high) {
      final mid = (low + high) >> 1;
      if (lines[mid].time <= position) {
        result = mid;
        low = mid + 1;
      } else {
        high = mid - 1;
      }
    }
    return result;
  }
}

final RegExp _timeTag = RegExp(r'\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\]');
final RegExp _metaTag = RegExp(r'^\[([a-zA-Z#]+):(.*)\]$');

/// Parses LRC text (timed lines such as `[01:02.50]Text`) or plain lyrics.
///
/// Returns null when the text holds no usable line.
Lyrics? parseLyrics(String raw) {
  final text = raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  if (text.trim().isEmpty) return null;
  final timed = <LyricLine>[];
  final plain = <String>[];
  for (final rawLine in text.split('\n')) {
    final line = rawLine.trim();
    if (line.isEmpty) continue;
    if (_metaTag.hasMatch(line)) continue;
    // A line may start with several timestamps, for example when a chorus
    // repeats: `[00:12.00][00:45.00]Refrain`. Collect them all first, then
    // read the text after the last one.
    final starts = <Duration>[];
    var cursor = 0;
    for (final match in _timeTag.allMatches(line)) {
      if (match.start != cursor) break;
      cursor = match.end;
      final minutes = int.parse(match.group(1)!);
      final seconds = int.parse(match.group(2)!);
      final fraction = match.group(3);
      var millis = 0;
      if (fraction != null) {
        millis = switch (fraction.length) {
          1 => int.parse(fraction) * 100,
          2 => int.parse(fraction) * 10,
          _ => int.parse(fraction.substring(0, 3)),
        };
      }
      starts.add(
        Duration(minutes: minutes, seconds: seconds, milliseconds: millis),
      );
    }
    if (starts.isEmpty) {
      plain.add(line);
      continue;
    }
    final content = line.substring(cursor).trim();
    if (content.isEmpty) continue;
    for (final time in starts) {
      timed.add(LyricLine(time, content));
    }
  }
  if (timed.isNotEmpty) {
    timed.sort((a, b) => a.time.compareTo(b.time));
    return Lyrics(lines: List<LyricLine>.unmodifiable(timed), synced: true);
  }
  if (plain.isNotEmpty) {
    return Lyrics(
      lines: List<LyricLine>.unmodifiable(
        plain.map((line) => LyricLine(Duration.zero, line)),
      ),
      synced: false,
    );
  }
  return null;
}

/// Fetches the body of an HTTP GET answer. Returns null when the request
/// fails or the server answers with a status other than 200.
typedef LyricsFetch = Future<String?> Function(Uri url);

/// Finds lyrics for a local track: a `.lrc` (or `.txt`) file next to the
/// audio file, or lyrics embedded in the file's tags. For Spotify tracks the
/// lyrics come from the public LRCLIB database.
class LyricsService {
  const LyricsService({this.fetch});

  final LyricsFetch? fetch;

  /// Loads lyrics for [audioPath]. Returns null when none were found.
  Future<Lyrics?> load(String audioPath) async {
    if (audioPath.isEmpty) return null;
    try {
      final raw = await Isolate.run(() => _readRawLyrics(audioPath));
      if (raw == null) return null;
      return parseLyrics(raw);
    } catch (_) {
      return null;
    }
  }

  /// Looks up lyrics for a track that has no local file, as with Spotify
  /// playback. Uses LRCLIB (`lrclib.net`): first an exact lookup, then a
  /// search. Returns null when no lyrics were found or the network failed.
  Future<Lyrics?> loadOnline({
    required String title,
    required String artist,
    String album = '',
    Duration duration = Duration.zero,
  }) async {
    final trackName = title.trim();
    if (trackName.isEmpty) return null;
    final artistName = artist.trim();
    final albumName = album.trim();
    final hasDuration = duration > Duration.zero;

    final getBody = await _getJson(
      Uri.https('lrclib.net', '/api/get', <String, String>{
        'track_name': trackName,
        if (artistName.isNotEmpty) 'artist_name': artistName,
        if (albumName.isNotEmpty) 'album_name': albumName,
        if (hasDuration) 'duration': '${duration.inSeconds}',
      }),
    );
    if (getBody != null) {
      final lyrics = parseLrcLibGet(getBody);
      if (lyrics != null) return lyrics;
    }

    final searchBody = await _getJson(
      Uri.https('lrclib.net', '/api/search', <String, String>{
        'track_name': trackName,
        if (artistName.isNotEmpty) 'artist_name': artistName,
      }),
    );
    if (searchBody == null) return null;
    return parseLrcLibSearch(
      searchBody,
      duration: hasDuration ? duration : null,
    );
  }

  Future<String?> _getJson(Uri url) async {
    try {
      return await (fetch ?? _defaultLyricsFetch)(url);
    } catch (_) {
      return null;
    }
  }
}

Future<String?> _defaultLyricsFetch(Uri url) async {
  final client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 10);
  try {
    final request = await client
        .getUrl(url)
        .timeout(const Duration(seconds: 12));
    request.headers.set(HttpHeaders.acceptHeader, 'application/json');
    request.headers.set(HttpHeaders.userAgentHeader, 'MyCadence/1.0');
    final response = await request.close().timeout(const Duration(seconds: 15));
    final text = await response
        .transform(utf8.decoder)
        .join()
        .timeout(const Duration(seconds: 15));
    if (response.statusCode < 200 || response.statusCode >= 300) return null;
    return text;
  } catch (_) {
    return null;
  } finally {
    client.close(force: true);
  }
}

/// One entry of an LRCLIB answer.
class _LrcLibEntry {
  const _LrcLibEntry({
    required this.duration,
    required this.synced,
    required this.plain,
    required this.instrumental,
  });

  final Duration? duration;
  final String synced;
  final String plain;
  final bool instrumental;

  Lyrics? toLyrics() {
    if (instrumental) return null;
    if (synced.isNotEmpty) {
      final parsed = parseLyrics(synced);
      if (parsed != null) return parsed;
    }
    if (plain.isNotEmpty) return parseLyrics(plain);
    return null;
  }
}

_LrcLibEntry? _parseLrcLibEntry(Object? raw) {
  if (raw is! Map) return null;
  String text(String key) => (raw[key]?.toString() ?? '').trim();
  final duration = raw['duration'];
  return _LrcLibEntry(
    duration: duration is num
        ? Duration(milliseconds: (duration * 1000).round())
        : null,
    synced: text('syncedLyrics'),
    plain: text('plainLyrics'),
    instrumental: raw['instrumental'] == true,
  );
}

/// Parses one LRCLIB `/api/get` answer. Returns null when it holds no lyrics.
Lyrics? parseLrcLibGet(String body) {
  try {
    final decoded = jsonDecode(body);
    return _parseLrcLibEntry(decoded)?.toLyrics();
  } catch (_) {
    return null;
  }
}

/// Picks the best lyrics from one LRCLIB `/api/search` answer. Timed lyrics
/// win over plain ones, and a matching duration wins over a far-off entry.
Lyrics? parseLrcLibSearch(String body, {Duration? duration}) {
  final Object? decoded;
  try {
    decoded = jsonDecode(body);
  } catch (_) {
    return null;
  }
  if (decoded is! List) return null;
  _LrcLibEntry? best;
  Lyrics? bestLyrics;
  var bestScore = double.negativeInfinity;
  for (final raw in decoded) {
    final entry = _parseLrcLibEntry(raw);
    if (entry == null) continue;
    final lyrics = entry.toLyrics();
    if (lyrics == null) continue;
    var score = 0.0;
    score += lyrics.synced ? 100 : 10;
    if (duration != null && entry.duration != null) {
      final diff =
          (entry.duration!.inMilliseconds - duration.inMilliseconds).abs() /
          1000.0;
      score += diff <= 3 ? 50 : -diff;
    }
    // Earlier entries win ties, as LRCLIB sorts by relevance.
    if (score > bestScore) {
      bestScore = score;
      best = entry;
      bestLyrics = lyrics;
    }
  }
  if (best == null) return null;
  return bestLyrics;
}

/// Runs in a background isolate: sidecar file first, then embedded tags.
String? _readRawLyrics(String audioPath) {
  try {
    final dir = p.dirname(audioPath);
    final stem = p.basenameWithoutExtension(audioPath);
    for (final name in <String>['$stem.lrc', '$stem.LRC', '$stem.txt']) {
      final file = File(p.join(dir, name));
      if (file.existsSync()) {
        final bytes = file.readAsBytesSync();
        var text = _decodeText(bytes);
        if (text.trim().isNotEmpty) return text;
      }
    }
  } catch (_) {
    // Fall through to the embedded lyrics.
  }
  try {
    final embedded = readMetadata(File(audioPath)).lyrics;
    if (embedded != null && embedded.trim().isNotEmpty) return embedded;
  } catch (_) {
    // Unsupported format or unreadable tags.
  }
  return null;
}

String _decodeText(List<int> bytes) {
  var start = 0;
  if (bytes.length >= 3 &&
      bytes[0] == 0xEF &&
      bytes[1] == 0xBB &&
      bytes[2] == 0xBF) {
    start = 3;
  }
  return utf8.decode(bytes.sublist(start), allowMalformed: true).trim();
}
