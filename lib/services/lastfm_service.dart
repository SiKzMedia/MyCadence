import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import '../core/l10n.dart';

/// User-facing error from the Last.fm API.
class LastfmException implements Exception {
  const LastfmException(this.message, {this.code});

  final String message;

  /// Last.fm error code, for example 9 for an expired session.
  final int? code;

  /// True when the stored session is no longer valid and must be renewed.
  bool get isSessionInvalid => code == 9 || code == 26;

  @override
  String toString() => message;
}

/// A Last.fm session created after the user approved MyCadence in the browser.
class LastfmSession {
  const LastfmSession({required this.key, required this.username});

  final String key;
  final String username;
}

/// A played track waiting to be sent to Last.fm.
class ScrobbleEntry {
  const ScrobbleEntry({
    required this.artist,
    required this.track,
    required this.timestamp,
    this.album,
    this.duration,
  });

  final String artist;
  final String track;

  /// When the track started playing.
  final DateTime timestamp;
  final String? album;
  final Duration? duration;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'artist': artist,
    'track': track,
    'timestamp': timestamp.millisecondsSinceEpoch,
    if (album != null && album!.isNotEmpty) 'album': album,
    if (duration != null) 'durationMs': duration!.inMilliseconds,
  };

  static ScrobbleEntry? tryFromJson(Map<String, dynamic> json) {
    final artist = json['artist'];
    final track = json['track'];
    final timestamp = json['timestamp'];
    if (artist is! String || artist.isEmpty) return null;
    if (track is! String || track.isEmpty) return null;
    if (timestamp is! num) return null;
    final durationMs = json['durationMs'];
    return ScrobbleEntry(
      artist: artist,
      track: track,
      timestamp: DateTime.fromMillisecondsSinceEpoch(timestamp.toInt()),
      album: json['album'] as String?,
      duration: durationMs is num
          ? Duration(milliseconds: durationMs.toInt())
          : null,
    );
  }
}

/// Sends the form data to Last.fm and returns the response body.
/// Replaceable in tests.
typedef LastfmHttp = Future<String> Function(Uri url, Map<String, String> form);

Future<String> lastfmHttpPost(Uri url, Map<String, String> form) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
  try {
    final request = await client.postUrl(url);
    request.headers.set(
      HttpHeaders.contentTypeHeader,
      'application/x-www-form-urlencoded',
    );
    request.write(
      form.entries
          .map(
            (entry) =>
                '${Uri.encodeQueryComponent(entry.key)}=${Uri.encodeQueryComponent(entry.value)}',
          )
          .join('&'),
    );
    final response = await request.close().timeout(const Duration(seconds: 15));
    final body = await response.transform(utf8.decoder).join();
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw LastfmException(
        trf(
          'Last.fm did not respond ({status}).',
          'Last.fm hat nicht geantwortet ({status}).',
          <String, Object?>{'status': response.statusCode},
        ),
      );
    }
    return body;
  } on LastfmException {
    rethrow;
  } catch (_) {
    throw LastfmException(
      tr(
        'Last.fm is not reachable right now.',
        'Last.fm ist gerade nicht erreichbar.',
      ),
    );
  } finally {
    client.close(force: true);
  }
}

/// Signature of a Last.fm API call: sorted `key + value` pairs followed by
/// the shared secret, hashed with MD5.
String lastfmSignature(Map<String, String> params, String secret) {
  final keys =
      params.keys
          .where(
            (key) =>
                key != 'format' &&
                key != 'callback' &&
                key != 'api_sig' &&
                (params[key] ?? '').isNotEmpty,
          )
          .toList()
        ..sort();
  final buffer = StringBuffer();
  for (final key in keys) {
    buffer
      ..write(key)
      ..write(params[key]);
  }
  buffer.write(secret);
  return md5.convert(utf8.encode(buffer.toString())).toString();
}

/// Client for the signed Last.fm 2.0 API (scrobbling and now playing).
class LastfmService {
  LastfmService({
    LastfmHttp? http,
    this.apiUrl = 'https://ws.audioscrobbler.com/2.0/',
    this.authUrl = 'https://www.last.fm/api/auth/',
  }) : _http = http ?? lastfmHttpPost;

  final LastfmHttp _http;
  final String apiUrl;
  final String authUrl;

  Future<Map<String, dynamic>> _call(
    Map<String, String> params, {
    required String apiSecret,
    bool signed = true,
  }) async {
    final all = <String, String>{...params, 'format': 'json'};
    if (signed) all['api_sig'] = lastfmSignature(all, apiSecret);
    final body = await _http(Uri.parse(apiUrl), all);
    final Object? decoded;
    try {
      decoded = jsonDecode(body);
    } catch (_) {
      throw LastfmException(
        tr(
          'Unexpected response from Last.fm.',
          'Unerwartete Antwort von Last.fm.',
        ),
      );
    }
    if (decoded is! Map) {
      throw LastfmException(
        tr(
          'Unexpected response from Last.fm.',
          'Unerwartete Antwort von Last.fm.',
        ),
      );
    }
    final error = decoded['error'];
    if (error is num) {
      final code = error.toInt();
      throw LastfmException(
        _errorMessage(code, decoded['message']?.toString()),
        code: code,
      );
    }
    return decoded.map((key, value) => MapEntry(key.toString(), value));
  }

  static String _errorMessage(int code, String? fallback) {
    return switch (code) {
      4 => tr(
        'The API key or the secret is wrong.',
        'Der API-Schlüssel oder das Geheimnis stimmt nicht.',
      ),
      6 => tr(
        'The confirmation code is invalid. Start the connection again.',
        'Der Bestätigungscode ist ungültig. Starte die Verbindung neu.',
      ),
      9 => tr(
        'The Last.fm session has expired. Connect MyCadence again.',
        'Die Last.fm-Sitzung ist abgelaufen. Verbinde MyCadence neu.',
      ),
      10 => tr('The API key is invalid.', 'Der API-Schlüssel ist ungültig.'),
      13 => tr(
        'The Last.fm sign-in is invalid. Try again.',
        'Die Last.fm-Anmeldung ist ungültig. Versuche es erneut.',
      ),
      14 => tr(
        'Approve the sign-in in the browser first.',
        'Bestätige die Anmeldung zuerst im Browser.',
      ),
      26 => tr(
        'This API key is blocked.',
        'Dieser API-Schlüssel ist gesperrt.',
      ),
      _ =>
        fallback == null || fallback.isEmpty
            ? trf(
                'Last.fm rejected the request (code {code}).',
                'Last.fm hat die Anfrage abgelehnt (Code {code}).',
                <String, Object?>{'code': code},
              )
            : 'Last.fm: $fallback',
    };
  }

  /// First step of the browser login: a request token.
  Future<String> getToken({
    required String apiKey,
    required String apiSecret,
  }) async {
    final result = await _call(<String, String>{
      'method': 'auth.getToken',
      'api_key': apiKey,
    }, apiSecret: apiSecret);
    final token = result['token'];
    if (token is! String || token.isEmpty) {
      throw LastfmException(
        tr(
          'Last.fm did not return a confirmation code.',
          'Last.fm hat keinen Bestätigungscode geliefert.',
        ),
      );
    }
    return token;
  }

  /// Page where the user approves MyCadence for [token].
  Uri authUri({required String apiKey, required String token}) {
    return Uri.parse(
      '$authUrl?api_key=${Uri.encodeQueryComponent(apiKey)}'
      '&token=${Uri.encodeQueryComponent(token)}',
    );
  }

  /// Second step: trades the approved token for a session key.
  Future<LastfmSession> getSession({
    required String apiKey,
    required String apiSecret,
    required String token,
  }) async {
    final result = await _call(<String, String>{
      'method': 'auth.getSession',
      'api_key': apiKey,
      'token': token,
    }, apiSecret: apiSecret);
    final session = result['session'];
    if (session is! Map || session['key'] is! String) {
      throw LastfmException(
        tr(
          'Last.fm did not return a session.',
          'Last.fm hat keine Sitzung geliefert.',
        ),
      );
    }
    return LastfmSession(
      key: session['key'] as String,
      username: (session['name'] ?? '').toString(),
    );
  }

  /// Tells Last.fm what is playing right now.
  Future<void> updateNowPlaying({
    required String apiKey,
    required String apiSecret,
    required String sessionKey,
    required String artist,
    required String track,
    String? album,
    Duration? duration,
  }) async {
    await _call(<String, String>{
      'method': 'track.updateNowPlaying',
      'api_key': apiKey,
      'sk': sessionKey,
      'artist': artist,
      'track': track,
      if (album != null && album.isNotEmpty) 'album': album,
      if (duration != null && duration.inSeconds > 0)
        'duration': '${duration.inSeconds}',
    }, apiSecret: apiSecret);
  }

  /// Sends up to 50 played tracks. Returns how many Last.fm accepted.
  Future<int> scrobble({
    required String apiKey,
    required String apiSecret,
    required String sessionKey,
    required List<ScrobbleEntry> entries,
  }) async {
    if (entries.isEmpty) return 0;
    final params = <String, String>{
      'method': 'track.scrobble',
      'api_key': apiKey,
      'sk': sessionKey,
    };
    for (var i = 0; i < entries.length; i++) {
      final entry = entries[i];
      params['artist[$i]'] = entry.artist;
      params['track[$i]'] = entry.track;
      params['timestamp[$i]'] =
          '${entry.timestamp.millisecondsSinceEpoch ~/ 1000}';
      if (entry.album != null && entry.album!.isNotEmpty) {
        params['album[$i]'] = entry.album!;
      }
      if (entry.duration != null && entry.duration!.inSeconds > 0) {
        params['duration[$i]'] = '${entry.duration!.inSeconds}';
      }
    }
    final result = await _call(params, apiSecret: apiSecret);
    final scrobbles = result['scrobbles'];
    if (scrobbles is Map) {
      final attr = scrobbles['@attr'];
      if (attr is Map) {
        final accepted = attr['accepted'];
        if (accepted is num) return accepted.toInt();
        if (accepted is String) return int.tryParse(accepted) ?? entries.length;
      }
    }
    return entries.length;
  }
}
