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

/// Finds lyrics for a local track: a `.lrc` (or `.txt`) file next to the
/// audio file, or lyrics embedded in the file's tags.
class LyricsService {
  const LyricsService();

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
