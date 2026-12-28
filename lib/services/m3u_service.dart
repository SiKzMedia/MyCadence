import 'package:path/path.dart' as p;

import '../models/track.dart';

/// One entry read from an M3U file.
class M3uEntry {
  const M3uEntry({required this.path, this.title, this.artist, this.duration});

  final String path;
  final String? title;
  final String? artist;
  final Duration? duration;
}

/// Reads and writes the M3U playlist format used by most music players.
class M3uService {
  const M3uService._();

  static const String header = '#EXTM3U';

  /// Parses M3U text. Relative paths are resolved against [baseDirectory].
  static List<M3uEntry> parse(String content, {String? baseDirectory}) {
    final entries = <M3uEntry>[];
    String? pendingTitle;
    String? pendingArtist;
    Duration? pendingDuration;
    for (final rawLine in content.split(RegExp(r'\r\n|\r|\n'))) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;
      if (line.startsWith('#EXTINF:')) {
        final body = line.substring('#EXTINF:'.length);
        final comma = body.indexOf(',');
        var seconds = 0;
        var display = '';
        if (comma >= 0) {
          final number = body.substring(0, comma).trim().split(RegExp(r'\s+'));
          seconds = number.isEmpty ? 0 : (int.tryParse(number.first) ?? 0);
          display = body.substring(comma + 1).trim();
        } else {
          display = body.trim();
        }
        pendingDuration = seconds > 0 ? Duration(seconds: seconds) : null;
        final dash = display.indexOf(' - ');
        if (dash > 0) {
          pendingArtist = display.substring(0, dash).trim();
          pendingTitle = display.substring(dash + 3).trim();
        } else if (display.isNotEmpty) {
          pendingTitle = display;
          pendingArtist = null;
        }
        continue;
      }
      if (line.startsWith('#')) continue;
      entries.add(
        M3uEntry(
          path: _resolve(line, baseDirectory),
          title: pendingTitle,
          artist: pendingArtist,
          duration: pendingDuration,
        ),
      );
      pendingTitle = null;
      pendingArtist = null;
      pendingDuration = null;
    }
    return entries;
  }

  static String _resolve(String raw, String? baseDirectory) {
    var value = raw;
    if (value.toLowerCase().startsWith('file://')) {
      try {
        value = Uri.parse(value).toFilePath();
      } catch (_) {
        // Keep the raw value when the URI is malformed.
      }
    }
    try {
      if (p.isAbsolute(value) ||
          baseDirectory == null ||
          baseDirectory.isEmpty) {
        return p.normalize(value);
      }
      return p.normalize(p.join(baseDirectory, value));
    } catch (_) {
      return value;
    }
  }

  /// M3U text for [tracks]. YouTube entries have no file and are left out.
  static String build(Iterable<Track> tracks) {
    final buffer = StringBuffer('$header\n');
    for (final track in tracks) {
      if (track.isYouTube) continue;
      final label = track.artist.trim().isEmpty
          ? track.title
          : '${track.artist} - ${track.title}';
      buffer.writeln('#EXTINF:${track.duration.inSeconds},$label');
      buffer.writeln(track.path);
    }
    return buffer.toString();
  }
}
