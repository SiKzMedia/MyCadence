import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/l10n.dart';
import '../models/spotify.dart';

/// User-facing error from the Spotify login or Web API.
class SpotifyException implements Exception {
  const SpotifyException(
    this.message, {
    this.statusCode,
    this.isUnauthorized = false,
    this.premiumRequired = false,
  });

  final String message;
  final int? statusCode;

  /// True when the session expired and the user has to connect again.
  final bool isUnauthorized;

  /// True when Spotify refused a player command with `PREMIUM_REQUIRED`.
  final bool premiumRequired;

  @override
  String toString() => message;
}

/// Access token and expiry returned by Spotify's token endpoint.
class SpotifyAuthTokens {
  const SpotifyAuthTokens({
    required this.accessToken,
    this.refreshToken,
    required this.expiresAt,
  });

  final String accessToken;
  final String? refreshToken;
  final DateTime expiresAt;
}

/// Result of a browser login: the authorization code and the redirect URI
/// that was actually used (needed again when exchanging the code).
class SpotifyAuthResult {
  const SpotifyAuthResult({required this.code, required this.redirectUri});

  final String code;
  final String redirectUri;
}

/// Recommended redirect URI shown in the setup steps.
const String kSpotifyRedirectUri = 'http://127.0.0.1:43827/callback';

/// Preferred local port for the login callback.
const int kSpotifyLoopbackPort = 43827;

/// Path of the login callback. Spotify accepts any loopback port with this
/// path once a loopback redirect URI is registered for the app.
const String kSpotifyCallbackPath = '/callback';

/// Permissions MyCadence asks for when connecting to Spotify.
const List<String> kSpotifyScopes = <String>[
  'user-read-private',
  'playlist-read-private',
  'playlist-read-collaborative',
  'user-library-read',
  'user-read-playback-state',
  'user-modify-playback-state',
  'user-read-currently-playing',
];

/// Creates a random PKCE code verifier (RFC 7636, 86 characters).
String createSpotifyCodeVerifier([Random? random]) {
  final rng = random ?? Random.secure();
  final bytes = List<int>.generate(64, (_) => rng.nextInt(256));
  return base64Url.encode(bytes).replaceAll('=', '');
}

/// Creates the S256 code challenge for [verifier].
String spotifyCodeChallenge(String verifier) {
  final digest = sha256.convert(utf8.encode(verifier));
  return base64Url.encode(digest.bytes).replaceAll('=', '');
}

/// Creates a random `state` value for the login request.
String createSpotifyState([Random? random]) {
  final rng = random ?? Random.secure();
  final bytes = List<int>.generate(24, (_) => rng.nextInt(256));
  return base64Url.encode(bytes).replaceAll('=', '');
}

/// Builds the Spotify login URL with PKCE parameters.
String buildSpotifyAuthorizeUrl({
  required String clientId,
  required String redirectUri,
  required String codeChallenge,
  required String state,
  Iterable<String> scopes = kSpotifyScopes,
}) {
  final params = <String, String>{
    'client_id': clientId.trim(),
    'response_type': 'code',
    'redirect_uri': redirectUri,
    'state': state,
    'scope': scopes.join(' '),
    'code_challenge_method': 'S256',
    'code_challenge': codeChallenge,
  };
  final query = params.entries
      .map(
        (entry) =>
            '${Uri.encodeComponent(entry.key)}=${Uri.encodeComponent(entry.value)}',
      )
      .join('&');
  return 'https://accounts.spotify.com/authorize?$query';
}

/// Opens [url] in the user's default browser. Returns false when that fails.
typedef SpotifyUrlOpener = Future<bool> Function(Uri url);

Future<bool> openSpotifyUrlExternally(Uri url) async {
  try {
    if (Platform.isAndroid || Platform.isIOS) {
      // Opens the phone's browser; it returns to MyCadence's loopback server.
      return await launchUrl(url, mode: LaunchMode.externalApplication);
    }
    if (Platform.isWindows) {
      await Process.start('rundll32', <String>[
        'url.dll,FileProtocolHandler',
        url.toString(),
      ], mode: ProcessStartMode.detached);
      return true;
    }
    if (Platform.isMacOS) {
      await Process.start('open', <String>[url.toString()]);
      return true;
    }
    await Process.start('xdg-open', <String>[url.toString()]);
    return true;
  } catch (_) {
    return false;
  }
}

/// Login flow with a local loopback listener. The browser sends the user
/// back to a small local page that MyCadence answers itself.
abstract class SpotifyAuthenticator {
  Future<SpotifyAuthResult> authorize({
    required String clientId,
    required String codeChallenge,
    required String state,
  });

  void cancel();
}

class LoopbackSpotifyAuthenticator implements SpotifyAuthenticator {
  LoopbackSpotifyAuthenticator({
    this.preferredPort = kSpotifyLoopbackPort,
    SpotifyUrlOpener? openUrl,
    this.timeout = const Duration(minutes: 5),
  }) : _openUrl = openUrl ?? openSpotifyUrlExternally;

  final int preferredPort;
  final SpotifyUrlOpener _openUrl;
  final Duration timeout;

  HttpServer? _server;
  Completer<String>? _pending;

  @override
  Future<SpotifyAuthResult> authorize({
    required String clientId,
    required String codeChallenge,
    required String state,
  }) async {
    await _closeServer();
    _cancelPending();
    HttpServer server;
    try {
      server = await HttpServer.bind(
        InternetAddress.loopbackIPv4,
        preferredPort,
      );
    } on SocketException {
      // The preferred port may be taken by another program. Spotify accepts
      // any loopback port in PKCE requests, so a free port also works.
      try {
        server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      } catch (_) {
        throw SpotifyException(
          tr(
            'MyCadence could not open a local sign-in port. Check your firewall and try again.',
            'MyCadence konnte keinen lokalen Anmelde-Port öffnen. Prüfe deine Firewall und versuche es erneut.',
          ),
        );
      }
    }
    _server = server;
    final redirectUri = 'http://127.0.0.1:${server.port}$kSpotifyCallbackPath';
    final url = buildSpotifyAuthorizeUrl(
      clientId: clientId,
      redirectUri: redirectUri,
      codeChallenge: codeChallenge,
      state: state,
    );

    final completer = Completer<String>();
    _pending = completer;
    server.listen((request) async {
      if (request.uri.path != kSpotifyCallbackPath) {
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
        return;
      }
      final params = request.uri.queryParameters;
      if (params['state'] != state) {
        await _respond(
          request,
          status: HttpStatus.badRequest,
          title: tr('Sign-in not recognized', 'Anmeldung nicht erkannt'),
          message: tr(
            'This response does not belong to your sign-in attempt. Start the sign-in in MyCadence again.',
            'Diese Antwort gehört nicht zu deinem Anmeldeversuch. Bitte starte die Anmeldung in MyCadence erneut.',
          ),
        );
        return;
      }
      final error = params['error'];
      final code = params['code'];
      if (error != null || code == null || code.isEmpty) {
        final cancelled = error == 'access_denied';
        await _respond(
          request,
          status: HttpStatus.ok,
          title: cancelled
              ? tr('Sign-in cancelled', 'Anmeldung abgebrochen')
              : tr('Sign-in failed', 'Anmeldung gescheitert'),
          message: cancelled
              ? tr(
                  'You cancelled the Spotify sign-in. You can close this window.',
                  'Du hast die Spotify-Anmeldung abgebrochen. Du kannst dieses Fenster schließen.',
                )
              : tr(
                  'Spotify did not deliver a sign-in. You can close this window and try again in MyCadence.',
                  'Spotify hat keine Anmeldung geliefert. Du kannst dieses Fenster schließen und es in MyCadence erneut versuchen.',
                ),
        );
        if (!completer.isCompleted) {
          completer.completeError(
            SpotifyException(
              cancelled
                  ? tr(
                      'Spotify sign-in was cancelled.',
                      'Die Spotify-Anmeldung wurde abgebrochen.',
                    )
                  : tr(
                      'Spotify did not deliver a sign-in. Try again.',
                      'Spotify hat keine Anmeldung geliefert. Versuche es erneut.',
                    ),
            ),
          );
        }
        return;
      }
      await _respond(
        request,
        status: HttpStatus.ok,
        title: tr('Connected to Spotify', 'Mit Spotify verbunden'),
        message: tr(
          'MyCadence signs you in now. You can close this browser window.',
          'MyCadence meldet dich jetzt an. Du kannst dieses Browser-Fenster schließen.',
        ),
      );
      if (!completer.isCompleted) completer.complete(code);
    }, onError: (_) {});

    final resultFuture = completer.future.timeout(timeout);
    // The user can cancel while the browser is still opening. Mark errors as
    // handled here; they still surface through the await below.
    resultFuture.ignore();
    final opened = await _openUrl(Uri.parse(url));
    if (!opened) {
      await _closeServer();
      _cancelPending();
      throw SpotifyException(
        tr(
          'MyCadence could not open the browser. Try again.',
          'MyCadence konnte den Browser nicht öffnen. Versuche es erneut.',
        ),
      );
    }
    try {
      final code = await resultFuture;
      return SpotifyAuthResult(code: code, redirectUri: redirectUri);
    } on TimeoutException {
      throw SpotifyException(
        tr(
          'Spotify sign-in took too long. Try again.',
          'Die Spotify-Anmeldung hat zu lange gedauert. Versuche es erneut.',
        ),
      );
    } finally {
      _pending = null;
      await _closeServer();
    }
  }

  @override
  void cancel() {
    _cancelPending();
    unawaited(_closeServer());
  }

  void _cancelPending() {
    final pending = _pending;
    _pending = null;
    if (pending != null && !pending.isCompleted) {
      pending.completeError(
        SpotifyException(
          tr(
            'Spotify sign-in was cancelled.',
            'Die Spotify-Anmeldung wurde abgebrochen.',
          ),
        ),
      );
    }
  }

  Future<void> _closeServer() async {
    final server = _server;
    _server = null;
    if (server == null) return;
    try {
      await server.close(force: true);
    } catch (_) {
      // The listener is already closed.
    }
  }

  Future<void> _respond(
    HttpRequest request, {
    required int status,
    required String title,
    required String message,
  }) async {
    final response = request.response;
    response.statusCode = status;
    response.headers.contentType = ContentType(
      'text',
      'html',
      charset: 'utf-8',
    );
    response.write(
      '<!doctype html><html lang="${L10n.language.name}"><head><meta charset="utf-8">'
      '<meta name="viewport" content="width=device-width, initial-scale=1">'
      '<title>$title · MyCadence</title><style>'
      'body{margin:0;min-height:100vh;display:flex;align-items:center;'
      'justify-content:center;background:#12140f;color:#f4f1e8;'
      'font-family:Segoe UI,Arial,sans-serif}'
      'main{max-width:460px;padding:32px;border-radius:20px;'
      'background:#1b1e16;border:1px solid #33382a}'
      'h1{margin:0 0 12px;font-size:24px}p{margin:0;line-height:1.5;color:#c9c6b8}'
      '</style></head><body><main><h1>$title</h1><p>$message</p></main></body></html>',
    );
    try {
      await response.close();
    } catch (_) {
      // The browser may have closed the connection already.
    }
  }
}

/// One HTTP answer, kept small so the service can be tested without network.
class SpotifyHttpResponse {
  const SpotifyHttpResponse({required this.statusCode, required this.body});

  final int statusCode;
  final String body;
}

/// Sends one HTTP request. The default implementation uses [HttpClient].
typedef SpotifyTransport = Future<SpotifyHttpResponse> Function(
  String method,
  Uri url, {
  Map<String, String>? headers,
  String? body,
});

Future<SpotifyHttpResponse> defaultSpotifyTransport(
  String method,
  Uri url, {
  Map<String, String>? headers,
  String? body,
}) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
  try {
    final request = await client
        .openUrl(method, url)
        .timeout(const Duration(seconds: 15));
    headers?.forEach(request.headers.set);
    if (body != null && body.isNotEmpty) request.write(body);
    final response = await request.close().timeout(const Duration(seconds: 20));
    final text = await response
        .transform(utf8.decoder)
        .join()
        .timeout(const Duration(seconds: 20));
    return SpotifyHttpResponse(statusCode: response.statusCode, body: text);
  } on TimeoutException {
    throw SpotifyException(
      tr(
        'Spotify is not responding right now. Check your internet connection.',
        'Spotify antwortet gerade nicht. Prüfe deine Internetverbindung.',
      ),
    );
  } on SocketException {
    throw SpotifyException(
      tr(
        'Spotify cannot be reached right now. Check your internet connection.',
        'Spotify ist gerade nicht erreichbar. Prüfe deine Internetverbindung.',
      ),
    );
  } on HandshakeException {
    throw SpotifyException(
      tr(
        'The secure connection to Spotify failed.',
        'Die sichere Verbindung zu Spotify ist gescheitert.',
      ),
    );
  } on HttpException {
    throw SpotifyException(
      tr(
        'The connection to Spotify was interrupted.',
        'Die Verbindung zu Spotify wurde unterbrochen.',
      ),
    );
  } finally {
    client.close(force: true);
  }
}

/// Boundary for the Spotify Web API so the page can be tested offline.
abstract class SpotifyApi {
  Future<SpotifyAuthTokens> exchangeAuthorizationCode({
    required String clientId,
    required String code,
    required String codeVerifier,
    required String redirectUri,
  });

  Future<SpotifyAuthTokens> refreshAccessToken({
    required String clientId,
    required String refreshToken,
  });

  Future<SpotifyProfile> fetchProfile(String accessToken);

  Future<SpotifyPage<SpotifyPlaylist>> fetchPlaylists(
    String accessToken, {
    int offset = 0,
  });

  Future<SpotifyPage<SpotifyTrack>> fetchPlaylistTracks(
    String accessToken,
    String playlistId, {
    int offset = 0,
  });

  Future<SpotifyPage<SpotifyTrack>> fetchLikedTracks(
    String accessToken, {
    int offset = 0,
  });

  Future<SpotifyPage<SpotifyTrack>> searchTracks(
    String accessToken,
    String query, {
    int offset = 0,
  });

  /// Current playback, or null when nothing is playing on any device.
  Future<SpotifyPlayback?> fetchPlayback(String accessToken);

  Future<List<SpotifyDevice>> fetchDevices(String accessToken);

  Future<void> play(
    String accessToken, {
    String? contextUri,
    List<String>? uris,
    String? offsetUri,
    String? deviceId,
  });

  Future<void> pause(String accessToken, {String? deviceId});

  Future<void> skipNext(String accessToken);

  Future<void> skipPrevious(String accessToken);

  /// Jumps to [position] in the current track.
  Future<void> seek(String accessToken, Duration position);

  /// Sets the volume of the active playback device to [volumePercent] (0-100).
  Future<void> setVolume(
    String accessToken,
    int volumePercent, {
    String? deviceId,
  });

  /// Turns shuffle on or off.
  Future<void> setShuffle(String accessToken, bool shuffle);

  /// Sets the repeat mode: `off`, `context` (playlist or album) or `track`.
  Future<void> setRepeat(String accessToken, String state);

  /// Moves the playback to [deviceId] and keeps its current state.
  Future<void> transfer(String accessToken, String deviceId);
}

class _SpotifyErrorBody {
  const _SpotifyErrorBody(this.message, this.reason);

  final String message;
  final String reason;
}

/// Reads Spotify's error object `{"error": {"status", "message", "reason"}}`.
/// Returns empty strings when the body has another shape.
_SpotifyErrorBody _spotifyErrorBody(String body) {
  try {
    final decoded = jsonDecode(body);
    if (decoded is Map) {
      final error = decoded['error'];
      if (error is Map) {
        return _SpotifyErrorBody(
          error['message']?.toString().trim() ?? '',
          (error['reason']?.toString() ?? '').trim().toUpperCase(),
        );
      }
    }
  } catch (_) {
    // Not JSON: the caller uses a general message.
  }
  return const _SpotifyErrorBody('', '');
}

/// Talks to `accounts.spotify.com` and `api.spotify.com`.
class SpotifyService implements SpotifyApi {
  SpotifyService({SpotifyTransport? transport})
    : _transport = transport ?? defaultSpotifyTransport;

  final SpotifyTransport _transport;

  static const String apiBase = 'https://api.spotify.com/v1';
  static const String accountsBase = 'https://accounts.spotify.com';

  Future<SpotifyHttpResponse> _apiRequest(
    String method,
    String path, {
    String? accessToken,
    Map<String, String>? query,
    Object? jsonBody,
  }) {
    var url = Uri.parse('$apiBase$path');
    if (query != null && query.isNotEmpty) {
      url = url.replace(queryParameters: query);
    }
    final headers = <String, String>{'Accept': 'application/json'};
    if (accessToken != null && accessToken.isNotEmpty) {
      headers['Authorization'] = 'Bearer $accessToken';
    }
    String? body;
    if (jsonBody != null) {
      headers['Content-Type'] = 'application/json';
      body = jsonEncode(jsonBody);
    }
    return _transport(method, url, headers: headers, body: body);
  }

  Future<SpotifyHttpResponse> _postToken(Map<String, String> form) {
    final body = form.entries
        .map(
          (entry) =>
              '${Uri.encodeQueryComponent(entry.key)}=${Uri.encodeQueryComponent(entry.value)}',
        )
        .join('&');
    return _transport(
      'POST',
      Uri.parse('$accountsBase/api/token'),
      headers: const <String, String>{
        'Content-Type': 'application/x-www-form-urlencoded',
        'Accept': 'application/json',
      },
      body: body,
    );
  }

  void _ensureOk(SpotifyHttpResponse response, {bool playerCommand = false}) {
    final status = response.statusCode;
    if (status >= 200 && status < 300) return;
    if (status == 401) {
      throw SpotifyException(
        tr(
          'Your Spotify session has expired. Connect again.',
          'Deine Spotify-Sitzung ist abgelaufen. Bitte verbinde dich neu.',
        ),
        statusCode: 401,
        isUnauthorized: true,
      );
    }
    if (status == 403) {
      final error = _spotifyErrorBody(response.body);
      final detail = error.message.toLowerCase();
      if (playerCommand) {
        // Spotify names the cause in the error reason: PREMIUM_REQUIRED for
        // Free accounts, RESTRICTION_VIOLATED when the device is offline or
        // does not accept the command.
        if (error.reason == 'PREMIUM_REQUIRED' || detail.contains('premium')) {
          throw SpotifyException(
            tr(
              'Playback control requires Spotify Premium on your Spotify account. Playlists, favorites and search also work without it.',
              'Für die Wiedergabe-Steuerung braucht dein Spotify-Konto Spotify Premium. Playlists, Favoriten und Suche funktionieren auch ohne.',
            ),
            statusCode: 403,
            premiumRequired: true,
          );
        }
        if (error.reason == 'RESTRICTION_VIOLATED' ||
            detail.contains('restriction')) {
          throw SpotifyException(
            tr(
              'Spotify does not allow this command right now. Check that the Spotify app is open on the device and online.',
              'Spotify erlaubt diesen Befehl gerade nicht. Prüfe, ob die Spotify-App auf dem Gerät geöffnet und online ist.',
            ),
            statusCode: 403,
          );
        }
        throw SpotifyException(
          tr(
            'Spotify rejected playback. Check that your Spotify device is online and that your account is allowed to control playback.',
            'Spotify hat die Wiedergabe abgelehnt. Prüfe, ob dein Spotify-Gerät online ist und dein Konto die Wiedergabe steuern darf.',
          ),
          statusCode: 403,
        );
      }
      throw SpotifyException(
        tr(
          'Spotify denied access. Check that your account is allowed under “User Management” in the app and that the app owner has Spotify Premium.',
          'Spotify hat den Zugriff abgelehnt. Prüfe, ob dein Konto in der App unter „User Management“ freigegeben ist und ob der App-Inhaber Spotify Premium hat.',
        ),
        statusCode: 403,
      );
    }
    if (status == 404 && playerCommand) {
      throw SpotifyException(
        tr(
          'No active Spotify device found. Open the Spotify app on a device, then try again.',
          'Kein aktives Spotify-Gerät gefunden. Öffne die Spotify-App auf einem Gerät und versuche es erneut.',
        ),
        statusCode: 404,
      );
    }
    if (status == 429) {
      throw SpotifyException(
        tr(
          'Spotify is rate-limiting requests. Wait a moment and try again.',
          'Spotify bremst gerade. Warte einen Moment und versuche es erneut.',
        ),
        statusCode: 429,
      );
    }
    throw SpotifyException(
      trf(
        'Spotify cannot be reached right now (error {status}).',
        'Spotify ist gerade nicht erreichbar (Fehler {status}).',
        <String, Object?>{'status': status},
      ),
      statusCode: status,
    );
  }

  SpotifyAuthTokens _parseTokenResponse(
    SpotifyHttpResponse response, {
    required bool refresh,
  }) {
    final status = response.statusCode;
    if (status < 200 || status >= 300) {
      String? error;
      try {
        final decoded = jsonDecode(response.body);
        if (decoded is Map) error = decoded['error']?.toString();
      } catch (_) {
        // The body is not JSON; use the general message below.
      }
      if (error == 'invalid_grant' && refresh) {
        throw SpotifyException(
          tr(
            'Your Spotify sign-in has expired. Connect again.',
            'Deine Spotify-Anmeldung ist abgelaufen. Bitte verbinde dich neu.',
          ),
          statusCode: 401,
          isUnauthorized: true,
        );
      }
      if (error == 'invalid_client') {
        throw SpotifyException(
          tr(
            'Spotify does not know this Client ID. Check the Client ID in your developer dashboard.',
            'Spotify kennt diese Client-ID nicht. Prüfe die Client-ID in deinem Entwickler-Dashboard.',
          ),
          statusCode: status,
        );
      }
      throw SpotifyException(
        refresh
            ? tr(
                'The Spotify sign-in could not be renewed. Connect again.',
                'Die Spotify-Anmeldung konnte nicht erneuert werden. Verbinde dich bitte neu.',
              )
            : tr(
                'Spotify sign-in failed. Check the Client ID and redirect URI.',
                'Die Spotify-Anmeldung ist gescheitert. Prüfe Client-ID und Redirect-URI.',
              ),
        statusCode: status,
      );
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(response.body);
    } catch (_) {
      throw SpotifyException(
        tr(
          'Spotify returned an unreadable response.',
          'Spotify hat eine unlesbare Antwort geliefert.',
        ),
      );
    }
    if (decoded is! Map) {
      throw SpotifyException(
        tr(
          'Spotify returned an unexpected response.',
          'Spotify hat eine unerwartete Antwort geliefert.',
        ),
      );
    }
    final access = decoded['access_token']?.toString() ?? '';
    if (access.isEmpty) {
      throw SpotifyException(
        tr(
          'Spotify did not return an access token.',
          'Spotify hat kein Zugangs-Token geliefert.',
        ),
      );
    }
    final expiresIn = decoded['expires_in'];
    final seconds = expiresIn is num ? expiresIn.toInt() : 3600;
    return SpotifyAuthTokens(
      accessToken: access,
      refreshToken: decoded['refresh_token']?.toString(),
      expiresAt: DateTime.now().add(Duration(seconds: seconds)),
    );
  }

  T _parse<T>(T Function() parse) {
    try {
      return parse();
    } on SpotifyException {
      rethrow;
    } on FormatException {
      throw SpotifyException(
        tr(
          'Spotify returned an unexpected response.',
          'Spotify hat eine unerwartete Antwort geliefert.',
        ),
      );
    }
  }

  @override
  Future<SpotifyAuthTokens> exchangeAuthorizationCode({
    required String clientId,
    required String code,
    required String codeVerifier,
    required String redirectUri,
  }) async {
    final response = await _postToken(<String, String>{
      'grant_type': 'authorization_code',
      'code': code,
      'redirect_uri': redirectUri,
      'client_id': clientId,
      'code_verifier': codeVerifier,
    });
    return _parseTokenResponse(response, refresh: false);
  }

  @override
  Future<SpotifyAuthTokens> refreshAccessToken({
    required String clientId,
    required String refreshToken,
  }) async {
    final response = await _postToken(<String, String>{
      'grant_type': 'refresh_token',
      'refresh_token': refreshToken,
      'client_id': clientId,
    });
    return _parseTokenResponse(response, refresh: true);
  }

  @override
  Future<SpotifyProfile> fetchProfile(String accessToken) async {
    final response = await _apiRequest('GET', '/me', accessToken: accessToken);
    _ensureOk(response);
    return _parse(() => parseSpotifyProfile(response.body));
  }

  @override
  Future<SpotifyPage<SpotifyPlaylist>> fetchPlaylists(
    String accessToken, {
    int offset = 0,
  }) async {
    final response = await _apiRequest(
      'GET',
      '/me/playlists',
      accessToken: accessToken,
      query: <String, String>{'limit': '50', 'offset': '$offset'},
    );
    _ensureOk(response);
    return _parse(() => parseSpotifyPlaylists(response.body));
  }

  @override
  Future<SpotifyPage<SpotifyTrack>> fetchPlaylistTracks(
    String accessToken,
    String playlistId, {
    int offset = 0,
  }) async {
    final response = await _apiRequest(
      'GET',
      '/playlists/${Uri.encodeComponent(playlistId)}/items',
      accessToken: accessToken,
      query: <String, String>{
        'limit': '50',
        'offset': '$offset',
        'additional_types': 'track',
      },
    );
    _ensureOk(response);
    return _parse(() => parseSpotifyPlaylistItems(response.body));
  }

  @override
  Future<SpotifyPage<SpotifyTrack>> fetchLikedTracks(
    String accessToken, {
    int offset = 0,
  }) async {
    final response = await _apiRequest(
      'GET',
      '/me/tracks',
      accessToken: accessToken,
      query: <String, String>{'limit': '50', 'offset': '$offset'},
    );
    _ensureOk(response);
    return _parse(() => parseSpotifySavedTracks(response.body));
  }

  @override
  Future<SpotifyPage<SpotifyTrack>> searchTracks(
    String accessToken,
    String query, {
    int offset = 0,
  }) async {
    // Spotify reduced the search page size to 10 in February 2026.
    final response = await _apiRequest(
      'GET',
      '/search',
      accessToken: accessToken,
      query: <String, String>{
        'q': query,
        'type': 'track',
        'limit': '10',
        'offset': '$offset',
      },
    );
    _ensureOk(response);
    return _parse(() => parseSpotifySearchTracks(response.body));
  }

  @override
  Future<SpotifyPlayback?> fetchPlayback(String accessToken) async {
    final response = await _apiRequest(
      'GET',
      '/me/player',
      accessToken: accessToken,
    );
    if (response.statusCode == 204) return null;
    if (response.statusCode >= 200 && response.statusCode < 300) {
      if (response.body.trim().isEmpty) return null;
      return _parse(() => parseSpotifyPlayback(response.body));
    }
    _ensureOk(response);
    return null;
  }

  @override
  Future<List<SpotifyDevice>> fetchDevices(String accessToken) async {
    final response = await _apiRequest(
      'GET',
      '/me/player/devices',
      accessToken: accessToken,
    );
    _ensureOk(response);
    return _parse(() => parseSpotifyDevices(response.body));
  }

  @override
  Future<void> play(
    String accessToken, {
    String? contextUri,
    List<String>? uris,
    String? offsetUri,
    String? deviceId,
  }) async {
    final body = <String, Object>{};
    if (contextUri != null) {
      body['context_uri'] = contextUri;
      if (offsetUri != null) {
        body['offset'] = <String, String>{'uri': offsetUri};
      }
    } else if (uris != null && uris.isNotEmpty) {
      body['uris'] = uris;
    }
    final response = await _apiRequest(
      'PUT',
      '/me/player/play',
      accessToken: accessToken,
      query: deviceId == null || deviceId.isEmpty
          ? null
          : <String, String>{'device_id': deviceId},
      jsonBody: body.isEmpty ? null : body,
    );
    _ensureOk(response, playerCommand: true);
  }

  @override
  Future<void> pause(String accessToken, {String? deviceId}) async {
    final response = await _apiRequest(
      'PUT',
      '/me/player/pause',
      accessToken: accessToken,
      query: deviceId == null || deviceId.isEmpty
          ? null
          : <String, String>{'device_id': deviceId},
    );
    _ensureOk(response, playerCommand: true);
  }

  @override
  Future<void> skipNext(String accessToken) async {
    final response = await _apiRequest(
      'POST',
      '/me/player/next',
      accessToken: accessToken,
    );
    _ensureOk(response, playerCommand: true);
  }

  @override
  Future<void> skipPrevious(String accessToken) async {
    final response = await _apiRequest(
      'POST',
      '/me/player/previous',
      accessToken: accessToken,
    );
    _ensureOk(response, playerCommand: true);
  }

  @override
  Future<void> seek(String accessToken, Duration position) async {
    final ms = position.isNegative ? 0 : position.inMilliseconds;
    final response = await _apiRequest(
      'PUT',
      '/me/player/seek',
      accessToken: accessToken,
      query: <String, String>{'position_ms': '$ms'},
    );
    _ensureOk(response, playerCommand: true);
  }

  @override
  Future<void> setVolume(
    String accessToken,
    int volumePercent, {
    String? deviceId,
  }) async {
    final query = <String, String>{
      'volume_percent': '${volumePercent.clamp(0, 100)}',
    };
    if (deviceId != null && deviceId.isNotEmpty) {
      query['device_id'] = deviceId;
    }
    final response = await _apiRequest(
      'PUT',
      '/me/player/volume',
      accessToken: accessToken,
      query: query,
    );
    _ensureOk(response, playerCommand: true);
  }

  @override
  Future<void> setShuffle(String accessToken, bool shuffle) async {
    final response = await _apiRequest(
      'PUT',
      '/me/player/shuffle',
      accessToken: accessToken,
      query: <String, String>{'state': shuffle ? 'true' : 'false'},
    );
    _ensureOk(response, playerCommand: true);
  }

  @override
  Future<void> setRepeat(String accessToken, String state) async {
    final response = await _apiRequest(
      'PUT',
      '/me/player/repeat',
      accessToken: accessToken,
      query: <String, String>{'state': state},
    );
    _ensureOk(response, playerCommand: true);
  }

  @override
  Future<void> transfer(String accessToken, String deviceId) async {
    final response = await _apiRequest(
      'PUT',
      '/me/player',
      accessToken: accessToken,
      jsonBody: <String, Object>{
        'device_ids': <String>[deviceId],
      },
    );
    _ensureOk(response, playerCommand: true);
  }
}

// ---------------------------------------------------------------------------
// Parsing helpers. They are pure functions so tests can feed real Spotify
// answer shapes without network access.
// ---------------------------------------------------------------------------

Map<String, dynamic> _decodeMap(String body) {
  final trimmed = body.trim();
  if (trimmed.isEmpty) {
    throw FormatException(
      tr('Empty Spotify response.', 'Leere Spotify-Antwort.'),
    );
  }
  final Object? decoded;
  try {
    decoded = jsonDecode(trimmed);
  } catch (_) {
    throw FormatException(
      tr('Invalid Spotify response.', 'Ungültige Spotify-Antwort.'),
    );
  }
  if (decoded is! Map) {
    throw FormatException(tr('Unexpected response.', 'Unerwartete Antwort.'));
  }
  return Map<String, dynamic>.from(decoded);
}

List<dynamic> _listField(Object? value) =>
    value is List ? value : const <dynamic>[];

Map<String, dynamic>? _mapField(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : null;

String? _firstImageUrl(Object? rawImages, {int preferredWidth = 300}) {
  String? best;
  var bestDelta = 1 << 30;
  for (final entry in _listField(rawImages)) {
    final map = _mapField(entry);
    if (map == null) continue;
    final url = map['url']?.toString().trim() ?? '';
    if (url.isEmpty) continue;
    final width = map['width'];
    final w = width is num ? width.toInt() : 0;
    if (w <= 0) {
      best ??= url;
      continue;
    }
    final delta = (w - preferredWidth).abs();
    if (delta < bestDelta) {
      bestDelta = delta;
      best = url;
    }
  }
  return best;
}

/// Parses `GET /me`.
SpotifyProfile parseSpotifyProfile(String body) {
  final map = _decodeMap(body);
  final id = map['id']?.toString().trim() ?? '';
  if (id.isEmpty) {
    throw FormatException(tr('Profile without ID.', 'Profil ohne ID.'));
  }
  final name = (map['display_name']?.toString() ?? '').trim();
  final product = (map['product']?.toString() ?? '').trim().toLowerCase();
  return SpotifyProfile(
    id: id,
    displayName: name.isEmpty ? tr('Spotify user', 'Spotify-Nutzer') : name,
    // Development Mode apps get no `product` since February 2026: keep the
    // plan unknown instead of assuming Spotify Free.
    product: product.isEmpty ? null : product,
    imageUrl: _firstImageUrl(map['images'], preferredWidth: 160),
  );
}

SpotifyDevice? parseSpotifyDevice(Object? raw) {
  final map = _mapField(raw);
  if (map == null) return null;
  final id = map['id']?.toString().trim() ?? '';
  if (id.isEmpty) return null;
  final name = (map['name']?.toString() ?? '').trim();
  final volume = map['volume_percent'];
  final supportsVolume = map['supports_volume'];
  return SpotifyDevice(
    id: id,
    name: name.isEmpty ? tr('Spotify device', 'Spotify-Gerät') : name,
    type: map['type']?.toString() ?? '',
    isActive: map['is_active'] == true,
    volumePercent: volume is num ? volume.round().clamp(0, 100) : null,
    supportsVolume: supportsVolume is bool ? supportsVolume : volume is num,
  );
}

SpotifyTrack? parseSpotifyTrack(Object? raw) {
  final map = _mapField(raw);
  if (map == null) return null;
  final type = map['type']?.toString();
  if (type != null && type != 'track') return null;
  if (map['is_local'] == true) return null;
  final id = map['id']?.toString().trim() ?? '';
  var uri = map['uri']?.toString().trim() ?? '';
  if (uri.isEmpty && id.isNotEmpty) uri = 'spotify:track:$id';
  if (uri.isEmpty) return null;
  final title = (map['name']?.toString() ?? '').trim();
  if (title.isEmpty) return null;
  final artists = <String>[];
  for (final entry in _listField(map['artists'])) {
    final artist = _mapField(entry);
    if (artist == null) continue;
    final name = artist['name']?.toString().trim() ?? '';
    if (name.isNotEmpty && !artists.contains(name)) artists.add(name);
  }
  final album = _mapField(map['album']);
  final durationMs = map['duration_ms'];
  return SpotifyTrack(
    id: id.isNotEmpty ? id : uri,
    uri: uri,
    title: title,
    artists: List<String>.unmodifiable(artists),
    album: (album?['name']?.toString() ?? '').trim(),
    coverUrl: _firstImageUrl(album?['images']),
    duration: durationMs is num
        ? Duration(milliseconds: durationMs.round())
        : Duration.zero,
    explicit: map['explicit'] == true,
  );
}

SpotifyPlaylist? parseSpotifyPlaylist(Object? raw, {String? currentUserId}) {
  final map = _mapField(raw);
  if (map == null) return null;
  final id = map['id']?.toString().trim() ?? '';
  if (id.isEmpty) return null;
  var uri = map['uri']?.toString().trim() ?? '';
  if (uri.isEmpty) uri = 'spotify:playlist:$id';
  final owner = _mapField(map['owner']);
  final ownerId = owner?['id']?.toString() ?? '';
  final ownerName = (owner?['display_name']?.toString() ?? '').trim();
  // February 2026 renamed `tracks` to `items` on playlists.
  final items = _mapField(map['items']) ?? _mapField(map['tracks']);
  final total = items?['total'];
  return SpotifyPlaylist(
    id: id,
    name: (map['name']?.toString() ?? '').trim().isEmpty
        ? tr('Untitled playlist', 'Unbenannte Playlist')
        : map['name'].toString().trim(),
    uri: uri,
    description: (map['description']?.toString() ?? '').trim(),
    ownerId: ownerId,
    ownerName: ownerName.isNotEmpty ? ownerName : ownerId,
    trackCount: total is num ? total.toInt() : 0,
    imageUrl: _firstImageUrl(map['images']),
    isOwn:
        currentUserId != null &&
        currentUserId.isNotEmpty &&
        ownerId == currentUserId,
  );
}

/// Parses `GET /me/playlists`.
SpotifyPage<SpotifyPlaylist> parseSpotifyPlaylists(
  String body, {
  String? currentUserId,
}) {
  final map = _decodeMap(body);
  final rawItems = map['items'];
  if (rawItems is! List) {
    throw FormatException(tr('Playlists missing.', 'Playlists fehlen.'));
  }
  final playlists = <SpotifyPlaylist>[];
  for (final entry in rawItems) {
    final playlist = parseSpotifyPlaylist(entry, currentUserId: currentUserId);
    if (playlist != null) playlists.add(playlist);
  }
  return SpotifyPage<SpotifyPlaylist>(
    items: List<SpotifyPlaylist>.unmodifiable(playlists),
    hasNext: map['next'] != null,
  );
}

SpotifyPage<SpotifyTrack> _trackPage({
  required Object? rawItems,
  required bool hasNext,
  required SpotifyTrack? Function(Object? entry) pick,
  Object? rawOffset,
}) {
  if (rawItems is! List) {
    throw FormatException(tr('Tracks missing.', 'Titel fehlen.'));
  }
  final tracks = <SpotifyTrack>[];
  for (final entry in rawItems) {
    final track = pick(entry);
    if (track != null) tracks.add(track);
  }
  final base = rawOffset is num ? rawOffset.toInt() : 0;
  return SpotifyPage<SpotifyTrack>(
    items: List<SpotifyTrack>.unmodifiable(tracks),
    hasNext: hasNext,
    // Skipped entries still count for the API offset of the next page.
    nextOffset: hasNext ? base + rawItems.length : null,
  );
}

/// Parses `GET /playlists/{id}/items` (also accepts the older `track` field).
SpotifyPage<SpotifyTrack> parseSpotifyPlaylistItems(String body) {
  final map = _decodeMap(body);
  // Playlists of other users may come back with metadata only (no `items`):
  // show those as an empty list instead of an error.
  return _trackPage(
    rawItems: map.containsKey('items') ? map['items'] : const <Object?>[],
    rawOffset: map['offset'],
    hasNext: map['next'] != null,
    pick: (entry) {
      final item = _mapField(entry);
      if (item == null) return null;
      return parseSpotifyTrack(item['item'] ?? item['track']);
    },
  );
}

/// Parses `GET /me/tracks`.
SpotifyPage<SpotifyTrack> parseSpotifySavedTracks(String body) {
  final map = _decodeMap(body);
  return _trackPage(
    rawItems: map['items'],
    rawOffset: map['offset'],
    hasNext: map['next'] != null,
    pick: (entry) {
      final item = _mapField(entry);
      return item == null ? null : parseSpotifyTrack(item['track']);
    },
  );
}

/// Parses `GET /search?type=track`.
SpotifyPage<SpotifyTrack> parseSpotifySearchTracks(String body) {
  final map = _decodeMap(body);
  final tracks = _mapField(map['tracks']);
  if (tracks == null) {
    throw FormatException(tr('Search result missing.', 'Suchergebnis fehlt.'));
  }
  return _trackPage(
    rawItems: tracks['items'],
    rawOffset: tracks['offset'],
    hasNext: tracks['next'] != null,
    pick: parseSpotifyTrack,
  );
}

/// Parses `GET /me/player`. Returns null when nothing is playing.
SpotifyPlayback? parseSpotifyPlayback(String body) {
  if (body.trim().isEmpty) return null;
  final map = _decodeMap(body);
  final rawItem = map['item'];
  final type = map['currently_playing_type']?.toString();
  SpotifyTrack? track;
  if (rawItem is Map && (type == null || type == 'track')) {
    track = parseSpotifyTrack(rawItem);
  }
  if (track == null && rawItem == null && map['is_playing'] != true) {
    return null;
  }
  final progress = map['progress_ms'];
  final context = _mapField(map['context']);
  return SpotifyPlayback(
    isPlaying: map['is_playing'] == true,
    track: track,
    contextUri: context?['uri']?.toString(),
    device: parseSpotifyDevice(map['device']),
    progress: progress is num
        ? Duration(milliseconds: progress.round().clamp(0, 1 << 40))
        : Duration.zero,
    duration: track?.duration ?? Duration.zero,
    shuffle: map['shuffle_state'] == true,
    repeatMode: map['repeat_state']?.toString() ?? 'off',
  );
}

/// Parses `GET /me/player/devices`.
List<SpotifyDevice> parseSpotifyDevices(String body) {
  final map = _decodeMap(body);
  final devices = <SpotifyDevice>[];
  for (final entry in _listField(map['devices'])) {
    final device = parseSpotifyDevice(entry);
    if (device != null) devices.add(device);
  }
  return List<SpotifyDevice>.unmodifiable(devices);
}
