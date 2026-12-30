import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/l10n.dart';
import '../models/track.dart';
import 'library_scanner.dart';

/// User-facing error from YouTube search or stream resolution.
class YoutubeException implements Exception {
  const YoutubeException(this.message, {this.detail});

  final String message;

  /// Technical detail for the local error log, for example the last lines
  /// that yt-dlp printed. It is not shown to the user directly.
  final String? detail;

  @override
  String toString() => message;
}

/// What MyCadence knows about the local yt-dlp helper.
class YoutubeHelperInfo {
  const YoutubeHelperInfo({
    required this.ready,
    this.version,
    this.lastChecked,
  });

  /// True when the helper file exists and can be started.
  final bool ready;

  /// Version reported by `yt-dlp --version`, when it is known.
  final String? version;

  /// Date of the last successful or failed update attempt.
  final DateTime? lastChecked;
}

/// Result of an update attempt for the yt-dlp helper.
class YoutubeHelperUpdate {
  const YoutubeHelperUpdate({required this.ok, required this.message});

  final bool ok;
  final String message;
}

/// Boundary for YouTube search and stream resolution so widgets and the
/// player can be tested without the network.
abstract class YoutubeProvider {
  Future<List<Track>> search(String query);

  /// Resolves a fresh, playable audio URL for [videoId].
  Future<String> resolveAudioUrl(String videoId, {bool refresh = false});

  /// Reads the title and channel of a pasted link. Null when unsupported.
  Future<Track?> videoFromLink(String videoId) async => null;

  /// True when the provider has a local helper that can be shown and updated.
  bool get canManageHelper => false;

  /// Version and state of the helper for the settings page.
  Future<YoutubeHelperInfo> helperInfo() async =>
      const YoutubeHelperInfo(ready: false);

  /// Fetches the newest helper and reports the result in the UI language.
  Future<YoutubeHelperUpdate> updateHelper() async => YoutubeHelperUpdate(
    ok: false,
    message: tr(
      'The update is not available.',
      'Die Aktualisierung ist nicht verfügbar.',
    ),
  );

  void dispose();
}

/// Extracts the video id from a pasted YouTube link.
///
/// Accepts youtube.com/watch?v=..., youtu.be/..., /shorts/..., /embed/...,
/// /live/..., music./m. subdomains and links without a scheme. A bare
/// 11-character code only counts when it contains a digit, `-` or `_`, so a
/// normal search word is never mistaken for a video.
String? parseYouTubeVideoId(String input) {
  final raw = input.trim();
  if (raw.isEmpty) return null;
  if (_bareVideoIdPattern.hasMatch(raw) && RegExp(r'[0-9_-]').hasMatch(raw)) {
    return raw;
  }
  var candidate = raw;
  if (!candidate.contains('://')) candidate = 'https://$candidate';
  final Uri uri;
  try {
    uri = Uri.parse(candidate);
  } catch (_) {
    return null;
  }
  final host = uri.host.toLowerCase();
  final isYouTubeHost =
      host == 'youtu.be' ||
      host == 'youtube.com' ||
      host.endsWith('.youtube.com') ||
      host == 'youtube-nocookie.com' ||
      host.endsWith('.youtube-nocookie.com');
  if (!isYouTubeHost) return null;
  String? id;
  if (host == 'youtu.be') {
    if (uri.pathSegments.isNotEmpty) id = uri.pathSegments.first;
  } else if (uri.pathSegments.length >= 2 &&
      (uri.pathSegments.first == 'shorts' ||
          uri.pathSegments.first == 'embed' ||
          uri.pathSegments.first == 'live')) {
    id = uri.pathSegments[1];
  } else {
    id = uri.queryParameters['v'];
  }
  final trimmed = id?.trim();
  if (trimmed == null || trimmed.isEmpty) return null;
  return _bareVideoIdPattern.hasMatch(trimmed) ? trimmed : null;
}

final RegExp _bareVideoIdPattern = RegExp(r'^[A-Za-z0-9_-]{11}$');

/// Turns an oEmbed answer from YouTube into a playable [Track].
///
/// Returns null when [body] is not valid JSON.
Track? parseYouTubeOEmbed(String videoId, String body) {
  final Object? decoded;
  try {
    decoded = jsonDecode(body);
  } catch (_) {
    return null;
  }
  if (decoded is! Map) return null;
  final rawTitle = (decoded['title']?.toString() ?? '').trim();
  final rawAuthor = (decoded['author_name']?.toString() ?? '').trim();
  final thumbnail = (decoded['thumbnail_url']?.toString() ?? '').trim();
  final cleanedTitle = LibraryScanner.cleanTag(rawTitle);
  final title = cleanedTitle.isNotEmpty
      ? cleanedTitle
      : rawTitle.isNotEmpty
      ? rawTitle
      : tr('YouTube video', 'YouTube-Video');
  var artist = LibraryScanner.stripTopic(LibraryScanner.cleanTag(rawAuthor));
  if (artist.isEmpty) artist = 'YouTube';
  return Track(
    path: 'youtube:$videoId',
    title: title,
    artist: artist,
    albumTag: null,
    albumArtistTag: null,
    coverPath: null,
    duration: Duration.zero,
    year: null,
    trackNumber: null,
    discNumber: null,
    genre: 'YouTube',
    sizeBytes: 0,
    modifiedAt: DateTime.now(),
    rootFolder: 'YouTube',
    youtubeId: videoId,
    imageUrl: thumbnail.isNotEmpty
        ? thumbnail
        : 'https://i.ytimg.com/vi/$videoId/hqdefault.jpg',
  );
}

/// Day stamp written next to the helper after an update check.
String helperDayStamp(DateTime time) {
  final month = time.month.toString().padLeft(2, '0');
  final day = time.day.toString().padLeft(2, '0');
  return '${time.year.toString().padLeft(4, '0')}-$month-$day';
}

/// Searches the public YouTube web page and resolves audio streams with the
/// official yt-dlp helper (downloaded once from its GitHub release page).
class YoutubeService implements YoutubeProvider {
  YoutubeService({
    HttpClient? client,
    Future<Directory> Function()? helperDirectory,
  }) : _httpClient = client,
       _helperDirectory = helperDirectory ?? _defaultHelperDirectory;

  static const String _userAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0 Safari/537.36';

  static const String _helperDownloadUrl =
      'https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp.exe';

  /// Smaller files are treated as a broken or unfinished download.
  static const int _minHelperBytes = 5 * 1024 * 1024;

  final Future<Directory> Function() _helperDirectory;

  HttpClient? _httpClient;
  Future<String>? _helperFuture;
  Future<YoutubeHelperUpdate>? _helperUpdateFuture;
  final Map<String, _CachedStream> _streamCache = <String, _CachedStream>{};
  bool _disposed = false;

  static Future<Directory> _defaultHelperDirectory() async {
    final support = await getApplicationSupportDirectory();
    return Directory(p.join(support.path, 'bin'));
  }

  HttpClient get _http =>
      _httpClient ??= HttpClient()
        ..connectionTimeout = const Duration(seconds: 10);

  @override
  Future<List<Track>> search(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const <Track>[];
    final uri = Uri.https('www.youtube.com', '/results', <String, String>{
      'search_query': trimmed,
      'hl': 'de',
      'gl': 'DE',
    });
    try {
      final request = await _http
          .getUrl(uri)
          .timeout(const Duration(seconds: 15));
      request.headers.set(HttpHeaders.userAgentHeader, _userAgent);
      request.headers.set(
        HttpHeaders.acceptLanguageHeader,
        'de-DE,de;q=0.9,en;q=0.8',
      );
      final response = await request.close().timeout(
        const Duration(seconds: 15),
      );
      if (response.statusCode == 429) {
        await response.drain<void>();
        throw YoutubeException(
          tr(
            'YouTube is limiting requests right now. Try again later.',
            'YouTube begrenzt gerade die Anfragen. Versuche es später erneut.',
          ),
        );
      }
      if (response.statusCode != 200) {
        await response.drain<void>();
        throw YoutubeException(
          trf(
            'YouTube did not respond ({status}).',
            'YouTube hat nicht geantwortet ({status}).',
            <String, Object?>{'status': response.statusCode},
          ),
        );
      }
      final html = await response
          .transform(const Utf8Decoder(allowMalformed: true))
          .join()
          .timeout(const Duration(seconds: 15));
      return parseYouTubeSearchHtml(html);
    } on YoutubeException {
      rethrow;
    } on TimeoutException {
      throw YoutubeException(
        tr(
          'YouTube is not responding right now. Check your internet connection.',
          'YouTube antwortet gerade nicht. Prüfe deine Internetverbindung.',
        ),
      );
    } on SocketException {
      throw YoutubeException(
        tr(
          'No connection to YouTube. Check your internet connection.',
          'Keine Verbindung zu YouTube. Prüfe deine Internetverbindung.',
        ),
      );
    } on HandshakeException {
      throw YoutubeException(
        tr(
          'No secure connection to YouTube possible.',
          'Keine sichere Verbindung zu YouTube möglich.',
        ),
      );
    } on HttpException {
      throw YoutubeException(
        tr(
          'YouTube is not reachable right now. Try again later.',
          'YouTube ist gerade nicht erreichbar. Versuche es später erneut.',
        ),
      );
    } catch (_) {
      throw YoutubeException(
        tr(
          'YouTube search is not possible right now. Try again later.',
          'Die YouTube-Suche ist gerade nicht möglich. Versuche es später erneut.',
        ),
      );
    }
  }

  @override
  Future<Track?> videoFromLink(String videoId) async {
    final id = videoId.trim();
    if (!_bareVideoIdPattern.hasMatch(id)) return null;
    if (_disposed) {
      throw YoutubeException(
        tr('YouTube is not available.', 'YouTube ist nicht verfügbar.'),
      );
    }
    final watch = Uri.https('www.youtube.com', '/watch', <String, String>{
      'v': id,
    });
    final uri = Uri.https('www.youtube.com', '/oembed', <String, String>{
      'url': watch.toString(),
      'format': 'json',
    });
    try {
      final request = await _http
          .getUrl(uri)
          .timeout(const Duration(seconds: 10));
      request.headers.set(HttpHeaders.userAgentHeader, _userAgent);
      request.headers.set(
        HttpHeaders.acceptLanguageHeader,
        'de-DE,de;q=0.9,en;q=0.8',
      );
      final response = await request.close().timeout(
        const Duration(seconds: 10),
      );
      if (response.statusCode == 404 ||
          response.statusCode == 401 ||
          response.statusCode == 403) {
        await response.drain<void>();
        throw YoutubeException(
          tr(
            'This YouTube video cannot be played.',
            'Dieses YouTube-Video ist nicht abspielbar.',
          ),
        );
      }
      if (response.statusCode != 200) {
        await response.drain<void>();
        throw YoutubeException(
          trf(
            'YouTube did not respond ({status}).',
            'YouTube hat nicht geantwortet ({status}).',
            <String, Object?>{'status': response.statusCode},
          ),
        );
      }
      final body = await response
          .transform(const Utf8Decoder(allowMalformed: true))
          .join()
          .timeout(const Duration(seconds: 10));
      final track = parseYouTubeOEmbed(id, body);
      if (track == null) {
        throw YoutubeException(
          tr(
            'MyCadence could not read this YouTube link.',
            'Diesen YouTube-Link konnte ich nicht lesen.',
          ),
        );
      }
      return track;
    } on YoutubeException {
      rethrow;
    } on TimeoutException {
      throw YoutubeException(
        tr(
          'YouTube is not responding right now. Check your internet connection.',
          'YouTube antwortet gerade nicht. Prüfe deine Internetverbindung.',
        ),
      );
    } on SocketException {
      throw YoutubeException(
        tr(
          'No connection to YouTube. Check your internet connection.',
          'Keine Verbindung zu YouTube. Prüfe deine Internetverbindung.',
        ),
      );
    } on HandshakeException {
      throw YoutubeException(
        tr(
          'No secure connection to YouTube possible.',
          'Keine sichere Verbindung zu YouTube möglich.',
        ),
      );
    } on HttpException {
      throw YoutubeException(
        tr(
          'YouTube is not reachable right now. Try again later.',
          'YouTube ist gerade nicht erreichbar. Versuche es später erneut.',
        ),
      );
    } catch (_) {
      throw YoutubeException(
        tr(
          'MyCadence could not read this YouTube link.',
          'Diesen YouTube-Link konnte ich nicht lesen.',
        ),
      );
    }
  }

  /// True when the provider has a local helper that can be shown and updated.
  @override
  bool get canManageHelper => Platform.isWindows;

  @override
  Future<YoutubeHelperInfo> helperInfo() async {
    if (!Platform.isWindows) {
      return const YoutubeHelperInfo(ready: true, version: 'System');
    }
    File executable;
    try {
      executable = await _helperExecutable();
    } catch (_) {
      return const YoutubeHelperInfo(ready: false);
    }
    final ready = await _helperUsable(executable);
    final lastChecked = await _readStamp(executable);
    if (!ready) {
      return YoutubeHelperInfo(ready: false, lastChecked: lastChecked);
    }
    return YoutubeHelperInfo(
      ready: true,
      version: await _helperVersion(executable.path),
      lastChecked: lastChecked,
    );
  }

  @override
  Future<YoutubeHelperUpdate> updateHelper() {
    if (!Platform.isWindows) {
      return Future<YoutubeHelperUpdate>.value(
        YoutubeHelperUpdate(
          ok: true,
          message: tr(
            'Your system provides the YouTube helper.',
            'Den YouTube-Helfer stellt dein System bereit.',
          ),
        ),
      );
    }
    final pending = _helperUpdateFuture;
    if (pending != null) return pending;
    final future = _runUpdateHelper();
    _helperUpdateFuture = future;
    return future.whenComplete(() {
      if (identical(_helperUpdateFuture, future)) _helperUpdateFuture = null;
    });
  }

  @override
  Future<String> resolveAudioUrl(String videoId, {bool refresh = false}) async {
    if (_disposed) {
      throw YoutubeException(
        tr('YouTube is not available.', 'YouTube ist nicht verfügbar.'),
      );
    }
    final cached = _streamCache[videoId];
    if (!refresh &&
        cached != null &&
        DateTime.now().isBefore(cached.expiresAt)) {
      return cached.url;
    }
    try {
      final url = await _extractWithHelper(videoId);
      _streamCache[videoId] = _CachedStream(
        url: url,
        expiresAt: DateTime.now().add(const Duration(minutes: 30)),
      );
      return url;
    } on YoutubeException {
      rethrow;
    } on TimeoutException {
      throw YoutubeException(
        tr(
          'YouTube is not responding right now. Check your internet connection.',
          'YouTube antwortet gerade nicht. Prüfe deine Internetverbindung.',
        ),
      );
    } on SocketException {
      throw YoutubeException(
        tr(
          'No connection to YouTube. Check your internet connection.',
          'Keine Verbindung zu YouTube. Prüfe deine Internetverbindung.',
        ),
      );
    } catch (_) {
      throw YoutubeException(
        tr(
          'YouTube could not deliver this video. Try again later.',
          'YouTube konnte dieses Video nicht liefern. Versuche es später erneut.',
        ),
      );
    }
  }

  Future<String> _extractWithHelper(String videoId) async {
    final helper = await _ensureHelper();
    if (_disposed) {
      throw YoutubeException(
        tr('YouTube is not available.', 'YouTube ist nicht verfügbar.'),
      );
    }
    final watchUrl = 'https://www.youtube.com/watch?v=$videoId';
    try {
      return await _runExtraction(helper, watchUrl);
    } on YoutubeException catch (error) {
      // An outdated helper is the most common reason for a sudden failure.
      if (!_shouldRefreshAfter(error.message)) rethrow;
      final refreshed = await _refreshHelper(helper);
      if (!refreshed || _disposed) rethrow;
      return _runExtraction(helper, watchUrl);
    }
  }

  bool _shouldRefreshAfter(String message) {
    // Compare against the localized messages so the check works in both
    // languages.
    return message ==
            tr(
              'YouTube could not deliver this video. Try again later.',
              'YouTube konnte dieses Video nicht liefern. Versuche es später erneut.',
            ) ||
        message ==
            tr(
              'YouTube denied access to this video.',
              'YouTube hat den Zugriff auf dieses Video abgelehnt.',
            ) ||
        message ==
            tr(
              'The YouTube helper could not be started.',
              'Der YouTube-Helfer konnte nicht gestartet werden.',
            );
  }

  Future<String> _runExtraction(String helper, String watchUrl) async {
    Process process;
    try {
      process = await Process.start(helper, <String>[
        '--no-playlist',
        '--no-warnings',
        '--no-progress',
        '--no-color',
        '-f',
        'bestaudio[ext=m4a]/bestaudio/best',
        '-g',
        watchUrl,
      ], runInShell: false);
    } on ProcessException {
      if (Platform.isWindows) _helperFuture = null;
      throw YoutubeException(
        tr(
          'The YouTube helper could not be started.',
          'Der YouTube-Helfer konnte nicht gestartet werden.',
        ),
      );
    }
    final stdoutFuture = process.stdout
        .transform(const Utf8Decoder(allowMalformed: true))
        .join();
    final stderrFuture = process.stderr
        .transform(const Utf8Decoder(allowMalformed: true))
        .join();
    int exitCode;
    try {
      exitCode = await process.exitCode.timeout(const Duration(seconds: 45));
    } on TimeoutException {
      process.kill();
      throw YoutubeException(
        tr(
          'YouTube is not responding right now. Check your internet connection.',
          'YouTube antwortet gerade nicht. Prüfe deine Internetverbindung.',
        ),
      );
    }
    final output = await stdoutFuture;
    final errors = await stderrFuture;
    if (exitCode != 0) {
      throw YoutubeException(
        _helperErrorMessage(errors),
        detail: _helperErrorDetail(errors),
      );
    }
    for (final rawLine in output.split(RegExp(r'\r?\n'))) {
      final line = rawLine.trim();
      if (line.startsWith('https://') || line.startsWith('http://')) {
        return line;
      }
    }
    throw YoutubeException(
      tr(
        'YouTube could not deliver this video. Try again later.',
        'YouTube konnte dieses Video nicht liefern. Versuche es später erneut.',
      ),
    );
  }

  String _helperErrorMessage(String stderr) {
    final text = stderr.toLowerCase();
    if (text.contains('sign in to confirm') ||
        text.contains('not a bot') ||
        text.contains('login required') ||
        text.contains('please sign in') ||
        text.contains('cookies')) {
      return tr(
        'YouTube requires a sign-in for this video.',
        'YouTube verlangt für dieses Video eine Anmeldung.',
      );
    }
    if (text.contains('video unavailable') ||
        text.contains('private video') ||
        text.contains('members-only') ||
        text.contains('not available') ||
        text.contains('has been removed') ||
        text.contains('age-restricted') ||
        text.contains('inappropriate') ||
        text.contains('requested format is not available')) {
      return tr(
        'This YouTube video cannot be played.',
        'Dieses YouTube-Video ist nicht abspielbar.',
      );
    }
    if (text.contains('getaddrinfo') ||
        text.contains('no such host') ||
        text.contains('timed out') ||
        text.contains('connection') ||
        text.contains('network')) {
      return tr(
        'No connection to YouTube. Check your internet connection.',
        'Keine Verbindung zu YouTube. Prüfe deine Internetverbindung.',
      );
    }
    if (text.contains('403') || text.contains('forbidden')) {
      return tr(
        'YouTube denied access to this video.',
        'YouTube hat den Zugriff auf dieses Video abgelehnt.',
      );
    }
    return tr(
      'YouTube could not deliver this video. Try again later.',
      'YouTube konnte dieses Video nicht liefern. Versuche es später erneut.',
    );
  }

  /// Compact excerpt of the helper output for the local error log, for
  /// example the last lines yt-dlp printed. Null when there is no text.
  String? _helperErrorDetail(String stderr) {
    final lines = stderr
        .split(RegExp(r'\r?\n'))
        .map((line) => line.replaceAll(RegExp(r'\s+'), ' ').trim())
        .where((line) => line.isNotEmpty)
        .toList(growable: false);
    if (lines.isEmpty) return null;
    final recent = lines.length <= 3 ? lines : lines.sublist(lines.length - 3);
    final text = recent.join(' | ');
    return text.length <= 240 ? text : '${text.substring(0, 239).trimRight()}…';
  }

  Future<String> _ensureHelper() async {
    if (Platform.isAndroid) {
      // yt-dlp is a desktop program; Android has no helper yet.
      throw YoutubeException(
        tr(
          'YouTube tracks cannot play on Android yet. Search works.',
          'YouTube-Titel lassen sich auf Android noch nicht abspielen. Die Suche funktioniert.',
        ),
      );
    }
    if (!Platform.isWindows) return 'yt-dlp';
    final pending = _helperFuture;
    if (pending != null) return pending;
    final future = _prepareHelper();
    _helperFuture = future;
    try {
      return await future;
    } catch (_) {
      if (identical(_helperFuture, future)) _helperFuture = null;
      rethrow;
    }
  }

  Future<File> _helperExecutable() async {
    final directory = await _helperDirectory();
    return File(p.join(directory.path, 'yt-dlp.exe'));
  }

  File _stampFile(File executable) => File('${executable.path}.checked');

  Future<bool> _helperUsable(File executable) async {
    try {
      return await executable.exists() &&
          await executable.length() > _minHelperBytes;
    } catch (_) {
      return false;
    }
  }

  Future<DateTime?> _readStamp(File executable) async {
    try {
      final stamp = _stampFile(executable);
      if (!await stamp.exists()) return null;
      return DateTime.tryParse((await stamp.readAsString()).trim());
    } catch (_) {
      return null;
    }
  }

  Future<bool> _stampIsCurrent(File executable) async {
    try {
      final stamp = _stampFile(executable);
      if (!await stamp.exists()) return false;
      return (await stamp.readAsString()).trim() ==
          helperDayStamp(DateTime.now());
    } catch (_) {
      return false;
    }
  }

  Future<void> _writeStamp(File executable) async {
    try {
      await _stampFile(executable)
          .writeAsString(helperDayStamp(DateTime.now()), flush: true);
    } catch (_) {
      // A missing stamp only means MyCadence checks again on the next start.
    }
  }

  Future<String?> _helperVersion(String helperPath) async {
    try {
      final result = await Process.run(helperPath, <String>[
        '--version',
      ], runInShell: false).timeout(const Duration(seconds: 10));
      if (result.exitCode != 0) return null;
      final output = result.stdout?.toString().trim() ?? '';
      if (output.isEmpty) return null;
      return output.split(RegExp(r'\r?\n')).first.trim();
    } catch (_) {
      return null;
    }
  }

  /// Lets yt-dlp update itself. The standalone exe supports this and exits
  /// quickly when it is already current.
  Future<bool> _runSelfUpdate(String helperPath) async {
    try {
      final result = await Process.run(helperPath, <String>[
        '-U',
      ], runInShell: false).timeout(const Duration(seconds: 60));
      return result.exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  /// Brings the helper to the newest release. Returns false when neither the
  /// self update nor a fresh download worked.
  Future<bool> _refreshHelper(String helperPath) async {
    final executable = File(helperPath);
    try {
      if (!await _helperUsable(executable)) return false;
    } catch (_) {
      return false;
    }
    if (await _runSelfUpdate(helperPath)) {
      _helperFuture = null;
      _streamCache.clear();
      await _writeStamp(executable);
      return true;
    }
    try {
      await _downloadHelper(executable);
      _helperFuture = null;
      _streamCache.clear();
      await _writeStamp(executable);
      return true;
    } catch (_) {
      await _writeStamp(executable);
      return false;
    }
  }

  Future<YoutubeHelperUpdate> _runUpdateHelper() async {
    File executable;
    try {
      executable = await _helperExecutable();
      await executable.parent.create(recursive: true);
    } catch (_) {
      return YoutubeHelperUpdate(
        ok: false,
        message: tr(
          'The YouTube helper could not be saved.',
          'Der YouTube-Helfer konnte nicht gespeichert werden.',
        ),
      );
    }
    var ok = false;
    if (await _helperUsable(executable)) {
      ok = await _refreshHelper(executable.path);
    } else {
      try {
        await _downloadHelper(executable);
        ok = true;
      } on YoutubeException catch (error) {
        await _writeStamp(executable);
        return YoutubeHelperUpdate(ok: false, message: error.message);
      } catch (_) {
        ok = false;
      }
    }
    await _writeStamp(executable);
    if (!ok) {
      return YoutubeHelperUpdate(
        ok: false,
        message: tr(
          'The YouTube helper could not be kept up to date. Try again later.',
          'Der YouTube-Helfer konnte nicht aktuell gehalten werden. Versuche es später erneut.',
        ),
      );
    }
    _helperFuture = null;
    _streamCache.clear();
    final version = await _helperVersion(executable.path);
    return YoutubeHelperUpdate(
      ok: true,
      message: version == null
          ? tr(
              'The YouTube helper is up to date.',
              'Der YouTube-Helfer ist aktuell.',
            )
          : trf(
              'The YouTube helper is up to date (version {version}).',
              'Der YouTube-Helfer ist aktuell (Version {version}).',
              <String, Object?>{'version': version},
            ),
    );
  }

  Future<String> _prepareHelper() async {
    final Directory directory;
    try {
      directory = await _helperDirectory();
      await directory.create(recursive: true);
    } catch (_) {
      throw YoutubeException(
        tr(
          'The YouTube helper could not be saved.',
          'Der YouTube-Helfer konnte nicht gespeichert werden.',
        ),
      );
    }
    final executable = File(p.join(directory.path, 'yt-dlp.exe'));
    if (!await _helperUsable(executable)) {
      await _downloadHelper(executable);
      await _writeStamp(executable);
      return executable.path;
    }
    // Once a day: keep the helper current while YouTube changes.
    if (!await _stampIsCurrent(executable)) {
      await _refreshHelper(executable.path);
    }
    return executable.path;
  }

  Future<void> _downloadHelper(File executable) async {
    final partial = File('${executable.path}.download');
    try {
      final request = await _http
          .getUrl(Uri.parse(_helperDownloadUrl))
          .timeout(const Duration(seconds: 20));
      request.headers.set(HttpHeaders.userAgentHeader, _userAgent);
      request.followRedirects = true;
      final response = await request.close().timeout(
        const Duration(seconds: 25),
      );
      if (response.statusCode != 200) {
        await response.drain<void>();
        throw YoutubeException(
          tr(
            'The YouTube helper could not be loaded. Try again later.',
            'Der YouTube-Helfer konnte nicht geladen werden. Versuche es später erneut.',
          ),
        );
      }
      if (await partial.exists()) await partial.delete();
      final sink = partial.openWrite();
      var total = 0;
      try {
        await for (final chunk in response.timeout(
          const Duration(seconds: 30),
        )) {
          total += chunk.length;
          if (total > 90 * 1024 * 1024) {
            throw YoutubeException(
              tr(
                'The YouTube helper could not be loaded.',
                'Der YouTube-Helfer konnte nicht geladen werden.',
              ),
            );
          }
          sink.add(chunk);
        }
      } finally {
        await sink.flush();
        await sink.close();
      }
      if (total < _minHelperBytes) {
        throw YoutubeException(
          tr(
            'The YouTube helper was loaded incompletely. Try again.',
            'Der YouTube-Helfer wurde unvollständig geladen. Versuche es erneut.',
          ),
        );
      }
      if (await executable.exists()) await executable.delete();
      await partial.rename(executable.path);
    } on YoutubeException {
      rethrow;
    } on TimeoutException {
      throw YoutubeException(
        tr(
          'The YouTube helper could not be loaded. Check your internet connection.',
          'Der YouTube-Helfer konnte nicht geladen werden. Prüfe deine Internetverbindung.',
        ),
      );
    } on SocketException {
      throw YoutubeException(
        tr(
          'The YouTube helper could not be loaded. Check your internet connection.',
          'Der YouTube-Helfer konnte nicht geladen werden. Prüfe deine Internetverbindung.',
        ),
      );
    } catch (_) {
      throw YoutubeException(
        tr(
          'The YouTube helper could not be loaded. Try again later.',
          'Der YouTube-Helfer konnte nicht geladen werden. Versuche es später erneut.',
        ),
      );
    } finally {
      try {
        if (await partial.exists()) await partial.delete();
      } catch (_) {
        // A leftover download is replaced on the next attempt.
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _httpClient?.close(force: true);
    _httpClient = null;
  }
}

class _CachedStream {
  const _CachedStream({required this.url, required this.expiresAt});

  final String url;
  final DateTime expiresAt;
}

/// Extracts video search results from a YouTube results page.
///
/// Live streams and entries without a duration are skipped because the player
/// cannot resolve them reliably as audio-only streams.
List<Track> parseYouTubeSearchHtml(String html) {
  final data = _extractInitialData(html);
  if (data == null) return const <Track>[];

  final renderers = <Map<String, dynamic>>[];
  void walk(Object? node) {
    if (node is Map) {
      final renderer = node['videoRenderer'];
      if (renderer is Map) {
        renderers.add(renderer.cast<String, dynamic>());
      }
      for (final value in node.values) {
        walk(value);
      }
    } else if (node is List) {
      for (final value in node) {
        walk(value);
      }
    }
  }

  walk(data);
  final results = <Track>[];
  final seen = <String>{};
  final now = DateTime.now();
  for (final renderer in renderers) {
    final id = renderer['videoId']?.toString() ?? '';
    if (id.isEmpty || !seen.add(id)) continue;
    if (_isLive(renderer)) continue;
    final duration = _parseDuration(_textFromRuns(renderer['lengthText']));
    if (duration == null) continue;
    final rawTitle = _textFromRuns(renderer['title']).trim();
    if (rawTitle.isEmpty) continue;
    final cleanedTitle = LibraryScanner.cleanTag(rawTitle);
    final title = cleanedTitle.isEmpty ? rawTitle : cleanedTitle;
    final rawAuthor = _textFromRuns(
      renderer['ownerText'] ??
          renderer['longBylineText'] ??
          renderer['shortBylineText'],
    ).trim();
    var artist = LibraryScanner.stripTopic(LibraryScanner.cleanTag(rawAuthor));
    if (artist.isEmpty) artist = 'YouTube';

    results.add(
      Track(
        path: 'youtube:$id',
        title: title,
        artist: artist,
        albumTag: null,
        albumArtistTag: null,
        coverPath: null,
        duration: duration,
        year: null,
        trackNumber: null,
        discNumber: null,
        genre: 'YouTube',
        sizeBytes: 0,
        modifiedAt: now,
        rootFolder: 'YouTube',
        youtubeId: id,
        imageUrl: 'https://i.ytimg.com/vi/$id/hqdefault.jpg',
      ),
    );
  }
  return List<Track>.unmodifiable(results);
}

Map<String, dynamic>? _extractInitialData(String html) {
  const markers = <String>[
    'var ytInitialData = ',
    'window["ytInitialData"] = ',
    'ytInitialData = ',
  ];
  for (final marker in markers) {
    final start = html.indexOf(marker);
    if (start < 0) continue;
    final jsonStart = start + marker.length;
    final end = html.indexOf(';</script>', jsonStart);
    if (end < 0) continue;
    try {
      final decoded = jsonDecode(html.substring(jsonStart, end));
      if (decoded is Map<String, dynamic>) return decoded;
    } catch (_) {
      continue;
    }
  }
  return null;
}

String _textFromRuns(Object? node) {
  if (node == null) return '';
  if (node is String) return node;
  if (node is Map) {
    final simple = node['simpleText'];
    if (simple is String) return simple;
    final runs = node['runs'];
    if (runs is List) {
      final buffer = StringBuffer();
      for (final run in runs) {
        if (run is Map && run['text'] != null) {
          buffer.write(run['text']);
        }
      }
      return buffer.toString();
    }
  }
  return '';
}

bool _isLive(Map<String, dynamic> renderer) {
  if (renderer['lengthText'] == null) return true;
  final badges = renderer['badges'];
  if (badges is List) {
    for (final badge in badges) {
      if (badge is Map) {
        final meta = badge['metadataBadgeRenderer'];
        if (meta is Map) {
          final style = meta['style']?.toString() ?? '';
          final label = meta['label']?.toString().toLowerCase() ?? '';
          if (style.contains('LIVE') || label == 'live') return true;
        }
      }
    }
  }
  return false;
}

Duration? _parseDuration(String raw) {
  final value = raw.trim();
  if (value.isEmpty) return null;
  final parts = value.split(':');
  if (parts.length < 2 || parts.length > 3) return null;
  final numbers = <int>[];
  for (final part in parts) {
    final parsed = int.tryParse(part.trim());
    if (parsed == null || parsed < 0) return null;
    numbers.add(parsed);
  }
  if (numbers.length == 2) {
    return Duration(minutes: numbers[0], seconds: numbers[1]);
  }
  return Duration(hours: numbers[0], minutes: numbers[1], seconds: numbers[2]);
}
