import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:mycadence/core/app_theme.dart';
import 'package:mycadence/core/l10n.dart';
import 'package:mycadence/services/app_storage.dart';
import 'package:mycadence/services/spotify_service.dart';
import 'package:mycadence/state/search_controller.dart';
import 'package:mycadence/state/spotify_controller.dart';
import 'package:mycadence/ui/screens/spotify_screen.dart';
import 'package:mycadence/ui/widgets/controls.dart';
import 'package:mycadence/ui/widgets/now_playing_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String _validId = '0123456789abcdef0123456789abcdef';

Map<String, dynamic> _trackJson(
  String id,
  String title, {
  List<String> artists = const <String>['Künstler'],
  String album = 'Album',
  int durationMs = 180000,
  bool explicit = false,
}) {
  return <String, dynamic>{
    'type': 'track',
    'id': id,
    'uri': 'spotify:track:$id',
    'name': title,
    'artists': <Map<String, dynamic>>[
      for (final artist in artists) <String, dynamic>{'name': artist},
    ],
    'album': <String, dynamic>{
      'name': album,
      'images': <Map<String, dynamic>>[
        <String, dynamic>{
          'url': 'https://img.example/$id.jpg',
          'width': 300,
          'height': 300,
        },
      ],
    },
    'duration_ms': durationMs,
    'explicit': explicit,
    'is_local': false,
  };
}

/// Yields to the microtask queue so chained fake-network futures finish.
/// Microtasks also run inside testWidgets' fake-async zone without a timer.
Future<void> _settle() async {
  for (var i = 0; i < 24; i++) {
    await Future<void>.microtask(() {});
  }
}

/// Pumps a bounded number of frames instead of waiting for all animations.
Future<void> _settleUi(WidgetTester tester, {int frames = 8}) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 80));
  }
}

// ---------------------------------------------------------------------------
// Fake Spotify backend behind the real SpotifyService and a fake transport.
// ---------------------------------------------------------------------------

class _Req {
  _Req(this.method, this.url, this.headers, this.body);

  final String method;
  final Uri url;
  final Map<String, String> headers;
  final String? body;

  Map<String, String> get form => Uri.splitQueryString(body ?? '');

  Map<String, dynamic>? get json {
    final raw = body?.trim() ?? '';
    if (raw.isEmpty) return null;
    final decoded = jsonDecode(raw);
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
    return null;
  }
}

class _FakeBackend {
  final List<_Req> requests = <_Req>[];

  /// Plan in `/me`; null leaves the field out like Spotify does for
  /// Development Mode apps since February 2026.
  String? product = 'premium';
  String displayName = 'Mara';
  String currentAccess = 'access-1';
  String refreshTokenValue = 'refresh-1';
  int refreshCalls = 0;
  int tokenCalls = 0;
  bool refreshInvalid = false;
  bool rejectAccessOnce = false;
  bool playlistsNext = false;
  bool playlistItemsNext = false;
  bool likedNext = false;
  bool searchNext = false;
  int playStatus = 204;
  int profileStatus = 200;

  /// Failure reason of player commands when [playStatus] is 403, for example
  /// `PREMIUM_REQUIRED` or `RESTRICTION_VIOLATED`.
  String? playErrorReason;
  int playlistItemsStatus = 200;
  int searchStatus = 200;
  String? lastVerifier;
  String? lastRedirectUri;
  String? playingTrackId = 'track-1';
  bool isPlaying = true;
  int progressMs = 42000;
  bool shuffleState = false;
  String repeatState = 'off';
  String? playbackDeviceId = 'phone-1';
  final Map<String, int> volumes = <String, int>{'phone-1': 70, 'pc-1': 45};
  bool supportsVolume = true;

  /// Devices that reject a play command, for example a stale phone entry.
  List<String> unavailableDevices = <String>[];
  int unavailableStatus = 404;

  /// True while no Spotify app is open anywhere.
  bool noDevices = false;

  /// HTTP status of the device list endpoint; 500 simulates a failure.
  int devicesStatus = 200;
  Completer<void>? refreshGate;
  Completer<void>? profileGate;
  Completer<void>? volumeGate;
  int staleVolumeResponses = 0;
  int? staleVolumePercent;

  late final Map<String, Map<String, dynamic>>
  tracks = <String, Map<String, dynamic>>{
    'track-1': _trackJson('track-1', 'Song A', artists: <String>['Artist A']),
    'track-2': _trackJson('track-2', 'Song B', artists: <String>['Artist B']),
    'track-3': _trackJson('track-3', 'Song C', artists: <String>['Artist C']),
    'followed-1': _trackJson(
      'followed-1',
      'Fokuslied',
      artists: <String>['Lena'],
    ),
    'liked-1': _trackJson('liked-1', 'Herzlied', artists: <String>['Lena']),
    'liked-2': _trackJson('liked-2', 'Zweites Herz'),
    'search-1': _trackJson(
      'search-1',
      'Suchergebnis',
      artists: <String>['Suchkünstler'],
    ),
    'search-2': _trackJson('search-2', 'Zweiter Treffer'),
  };

  static const Map<String, String> _contextFirst = <String, String>{
    'spotify:playlist:pl-own': 'track-1',
    'spotify:playlist:pl-followed': 'followed-1',
  };

  List<Map<String, dynamic>> get _devices => <Map<String, dynamic>>[
    <String, dynamic>{
      'id': 'phone-1',
      'name': 'Handy',
      'type': 'Smartphone',
      'is_active': playbackDeviceId == 'phone-1',
      'volume_percent': volumes['phone-1'],
      'supports_volume': supportsVolume,
    },
    <String, dynamic>{
      'id': 'pc-1',
      'name': 'Büro-PC',
      'type': 'Computer',
      'is_active': playbackDeviceId == 'pc-1',
      'volume_percent': volumes['pc-1'],
      'supports_volume': supportsVolume,
    },
  ];

  static SpotifyHttpResponse _json(int status, Object body) =>
      SpotifyHttpResponse(statusCode: status, body: jsonEncode(body));

  static SpotifyHttpResponse _error(int status) =>
      _json(status, <String, dynamic>{
        'error': <String, dynamic>{'status': status},
      });

  static const SpotifyHttpResponse _noContent = SpotifyHttpResponse(
    statusCode: 204,
    body: '',
  );

  List<_Req> callsTo(String path, {String? method}) {
    return requests
        .where(
          (request) =>
              request.url.path == path &&
              (method == null || request.method == method),
        )
        .toList();
  }

  Map<String, dynamic> _playlist(String id) {
    return switch (id) {
      'pl-own' => <String, dynamic>{
        'id': 'pl-own',
        'name': 'Meine Liste',
        'uri': 'spotify:playlist:pl-own',
        'description': 'Meine Auswahl',
        'owner': <String, dynamic>{'id': 'u1', 'display_name': 'Mara'},
        'items': <String, dynamic>{'total': 2},
        'images': <Map<String, dynamic>>[
          <String, dynamic>{
            'url': 'https://img.example/own.jpg',
            'width': 300,
            'height': 300,
          },
        ],
      },
      'pl-followed' => <String, dynamic>{
        'id': 'pl-followed',
        'name': 'Fokus',
        'uri': 'spotify:playlist:pl-followed',
        'description': '',
        'owner': <String, dynamic>{'id': 'u2', 'display_name': 'Lena'},
        'items': <String, dynamic>{'total': 1},
        'images': <Object>[],
      },
      _ => <String, dynamic>{
        'id': 'pl-locked',
        'name': 'Gesperrt',
        'uri': 'spotify:playlist:pl-locked',
        'owner': <String, dynamic>{'id': 'u3', 'display_name': 'Studio'},
        'tracks': <String, dynamic>{'total': 3},
        'images': <Object>[],
      },
    };
  }

  SpotifyHttpResponse _handleToken(_Req req) {
    final form = req.form;
    final grant = form['grant_type'];
    if (grant == 'authorization_code') {
      lastVerifier = form['code_verifier'];
      lastRedirectUri = form['redirect_uri'];
      if (form['code'] == 'bad-code') {
        return _json(400, <String, dynamic>{'error': 'invalid_grant'});
      }
      if (form['code'] == 'bad-client' || form['client_id'] == 'f' * 32) {
        return _json(400, <String, dynamic>{'error': 'invalid_client'});
      }
      tokenCalls++;
      currentAccess = 'access-1';
      return _json(200, <String, dynamic>{
        'access_token': currentAccess,
        'token_type': 'Bearer',
        'expires_in': 3600,
        'refresh_token': refreshTokenValue,
        'scope': kSpotifyScopes.join(' '),
      });
    }
    if (grant == 'refresh_token') {
      refreshCalls++;
      if (refreshInvalid || form['refresh_token'] != refreshTokenValue) {
        return _json(400, <String, dynamic>{'error': 'invalid_grant'});
      }
      currentAccess = 'access-r$refreshCalls';
      return _json(200, <String, dynamic>{
        'access_token': currentAccess,
        'token_type': 'Bearer',
        'expires_in': 3600,
      });
    }
    return _json(400, <String, dynamic>{'error': 'unsupported_grant_type'});
  }

  SpotifyHttpResponse _playbackResponse() {
    final id = playingTrackId;
    if (id == null) return _noContent;
    final track = tracks[id] ?? tracks['track-1']!;
    final device = _devices.firstWhere(
      (entry) => entry['id'] == playbackDeviceId,
      orElse: () => _devices.first,
    );
    if (staleVolumeResponses > 0 && staleVolumePercent != null) {
      staleVolumeResponses--;
      device['volume_percent'] = staleVolumePercent;
    }
    return _json(200, <String, dynamic>{
      'is_playing': isPlaying,
      'progress_ms': progressMs,
      'currently_playing_type': 'track',
      'item': track,
      'device': device,
      'context': <String, dynamic>{
        'uri': 'spotify:playlist:pl-own',
        'type': 'playlist',
      },
      'shuffle_state': shuffleState,
      'repeat_state': repeatState,
    });
  }

  SpotifyHttpResponse _playerError() {
    final reason = playErrorReason;
    if (playStatus == 403 && reason != null) {
      final premium = reason == 'PREMIUM_REQUIRED';
      return _json(403, <String, dynamic>{
        'error': <String, dynamic>{
          'status': 403,
          'message': premium
              ? 'Player command failed: Premium required'
              : 'Player command failed: Restriction violated',
          'reason': reason,
        },
      });
    }
    return _error(playStatus);
  }

  SpotifyHttpResponse _handlePlay(_Req req) {
    if (playStatus >= 300) return _playerError();
    final deviceId = req.url.queryParameters['device_id'];
    if (deviceId != null && deviceId.isNotEmpty) {
      if (unavailableDevices.contains(deviceId)) {
        if (unavailableStatus == 403) {
          return _json(403, <String, dynamic>{
            'error': <String, dynamic>{
              'status': 403,
              'message': 'Player command failed: Restriction violated',
              'reason': 'RESTRICTION_VIOLATED',
            },
          });
        }
        return _error(404);
      }
      playbackDeviceId = deviceId;
    } else if (noDevices ||
        playbackDeviceId == null ||
        playbackDeviceId!.isEmpty) {
      // Without a device id Spotify needs an active device.
      return _error(404);
    }
    final body = req.json;
    if (body == null || body.isEmpty) {
      // Without a body Spotify resumes the current track.
      playingTrackId ??= 'track-1';
      isPlaying = true;
      return _noContent;
    }
    final context = body['context_uri'];
    if (context is String) {
      var id = _contextFirst[context];
      final offset = body['offset'];
      if (offset is Map && offset['uri'] is String) {
        id = _idFromUri(offset['uri'] as String);
      }
      if (id != null) playingTrackId = id;
      isPlaying = true;
      return _noContent;
    }
    final uris = body['uris'];
    if (uris is List && uris.isNotEmpty) {
      playingTrackId = _idFromUri(uris.first.toString());
      isPlaying = true;
      return _noContent;
    }
    return _error(400);
  }

  static String _idFromUri(String uri) => uri.split(':').last;

  Future<SpotifyHttpResponse> handle(
    String method,
    Uri url, {
    Map<String, String>? headers,
    String? body,
  }) async {
    final req = _Req(
      method,
      url,
      Map<String, String>.from(headers ?? const <String, String>{}),
      body,
    );
    requests.add(req);
    if (url.host == 'accounts.spotify.com' && url.path == '/api/token') {
      final gate = refreshGate;
      if (gate != null && (body ?? '').contains('grant_type=refresh_token')) {
        await gate.future;
      }
      return _handleToken(req);
    }
    if (url.host != 'api.spotify.com') return _error(404);
    if (rejectAccessOnce) {
      rejectAccessOnce = false;
      return _error(401);
    }
    if (req.headers['Authorization'] != 'Bearer $currentAccess') {
      return _error(401);
    }
    final path = url.path;
    if (method == 'GET' && path == '/v1/me') {
      final gate = profileGate;
      if (gate != null) await gate.future;
      if (profileStatus >= 300) return _error(profileStatus);
      return _json(200, <String, dynamic>{
        'id': 'u1',
        'display_name': displayName,
        if (product != null) 'product': product,
        'images': <Map<String, dynamic>>[
          <String, dynamic>{
            'url': 'https://img.example/avatar.jpg',
            'width': 160,
            'height': 160,
          },
        ],
      });
    }
    if (method == 'GET' && path == '/v1/me/playlists') {
      final offset = int.tryParse(url.queryParameters['offset'] ?? '0') ?? 0;
      final first = <Map<String, dynamic>>[
        _playlist('pl-own'),
        _playlist('pl-followed'),
      ];
      if (playlistsNext) {
        if (offset == 0) {
          return _json(200, <String, dynamic>{
            'items': first,
            'next': 'https://api.spotify.com/v1/me/playlists?offset=2',
            'limit': 50,
            'offset': 0,
            'total': 3,
          });
        }
        return _json(200, <String, dynamic>{
          'items': <Map<String, dynamic>>[_playlist('pl-locked')],
          'next': null,
          'limit': 50,
          'offset': offset,
          'total': 3,
        });
      }
      return _json(200, <String, dynamic>{
        'items': <Map<String, dynamic>>[...first, _playlist('pl-locked')],
        'next': null,
        'limit': 50,
        'offset': offset,
        'total': 3,
      });
    }
    if (method == 'GET' &&
        path.startsWith('/v1/playlists/') &&
        path.endsWith('/items')) {
      final id = path.split('/')[3];
      if (id == 'pl-locked') return _error(403);
      if (playlistItemsStatus >= 300) return _error(playlistItemsStatus);
      final offset = int.tryParse(url.queryParameters['offset'] ?? '0') ?? 0;
      final ids = id == 'pl-followed'
          ? <String>['followed-1']
          : <String>['track-1', 'track-2', 'track-3'];
      Map<String, dynamic> entry(String trackId) => <String, dynamic>{
        'added_at': '2026-01-01T00:00:00Z',
        'item': tracks[trackId],
      };
      if (id == 'pl-own' && playlistItemsNext) {
        if (offset == 0) {
          // Two playable tracks with an episode and a local file in between.
          return _json(200, <String, dynamic>{
            'items': <Map<String, dynamic>>[
              entry('track-1'),
              <String, dynamic>{
                'added_at': '2026-01-01T00:00:00Z',
                'item': <String, dynamic>{
                  'type': 'episode',
                  'id': 'ep-1',
                  'uri': 'spotify:episode:ep-1',
                  'name': 'Folge',
                },
              },
              <String, dynamic>{
                'added_at': '2026-01-01T00:00:00Z',
                'item': <String, dynamic>{
                  ..._trackJson('loc-1', 'Lokal'),
                  'is_local': true,
                },
              },
              entry('track-2'),
            ],
            'next':
                'https://api.spotify.com/v1/playlists/pl-own/items?offset=4',
            'limit': 50,
            'offset': 0,
          });
        }
        if (offset != 4) {
          // Counting only shown tracks would request offset 2 here.
          return _error(400);
        }
        return _json(200, <String, dynamic>{
          'items': <Map<String, dynamic>>[entry('track-3')],
          'next': null,
          'limit': 50,
          'offset': offset,
        });
      }
      return _json(200, <String, dynamic>{
        'items': ids.map(entry).toList(),
        'next': null,
        'limit': 50,
        'offset': offset,
      });
    }
    if (method == 'GET' && path == '/v1/me/tracks') {
      final offset = int.tryParse(url.queryParameters['offset'] ?? '0') ?? 0;
      Map<String, dynamic> entry(String id) => <String, dynamic>{
        'added_at': '2026-01-01T00:00:00Z',
        'track': tracks[id],
      };
      if (likedNext) {
        if (offset == 0) {
          return _json(200, <String, dynamic>{
            'items': <Map<String, dynamic>>[entry('liked-1')],
            'next': 'https://api.spotify.com/v1/me/tracks?offset=1',
            'limit': 50,
            'offset': 0,
          });
        }
        return _json(200, <String, dynamic>{
          'items': <Map<String, dynamic>>[entry('liked-2')],
          'next': null,
          'limit': 50,
          'offset': offset,
        });
      }
      return _json(200, <String, dynamic>{
        'items': <Map<String, dynamic>>[entry('liked-1')],
        'next': null,
        'limit': 50,
        'offset': offset,
      });
    }
    if (method == 'GET' && path == '/v1/search') {
      if (searchStatus >= 300) return _error(searchStatus);
      final offset = int.tryParse(url.queryParameters['offset'] ?? '0') ?? 0;
      final query = url.queryParameters['q'] ?? '';
      if (query == 'leer') {
        return _json(200, <String, dynamic>{
          'tracks': <String, dynamic>{
            'items': <Object>[],
            'next': null,
            'limit': 10,
            'offset': offset,
          },
        });
      }
      if (searchNext) {
        if (offset == 0) {
          return _json(200, <String, dynamic>{
            'tracks': <String, dynamic>{
              'items': <Map<String, dynamic>>[tracks['search-1']!],
              'next': 'https://api.spotify.com/v1/search?offset=10',
              'limit': 10,
              'offset': 0,
            },
          });
        }
        return _json(200, <String, dynamic>{
          'tracks': <String, dynamic>{
            'items': <Map<String, dynamic>>[tracks['search-2']!],
            'next': null,
            'limit': 10,
            'offset': offset,
          },
        });
      }
      return _json(200, <String, dynamic>{
        'tracks': <String, dynamic>{
          'items': <Map<String, dynamic>>[tracks['search-1']!],
          'next': null,
          'limit': 10,
          'offset': offset,
        },
      });
    }
    if (path == '/v1/me/player') {
      if (method == 'GET') return _playbackResponse();
      if (method == 'PUT') {
        if (playStatus >= 300) return _playerError();
        final ids = req.json?['device_ids'];
        if (ids is List && ids.isNotEmpty) {
          playbackDeviceId = ids.first.toString();
        }
        return _noContent;
      }
    }
    if (method == 'GET' && path == '/v1/me/player/devices') {
      if (devicesStatus >= 300) return _error(devicesStatus);
      return _json(200, <String, dynamic>{
        'devices': noDevices ? <Object>[] : _devices,
      });
    }
    if (method == 'PUT' && path == '/v1/me/player/play') {
      return _handlePlay(req);
    }
    if (method == 'PUT' && path == '/v1/me/player/pause') {
      if (playStatus >= 300) return _playerError();
      final deviceId = url.queryParameters['device_id'];
      if (deviceId != null && deviceId.isNotEmpty) playbackDeviceId = deviceId;
      isPlaying = false;
      return _noContent;
    }
    if (method == 'POST' &&
        (path == '/v1/me/player/next' || path == '/v1/me/player/previous')) {
      if (playStatus >= 300) return _playerError();
      return _noContent;
    }
    if (method == 'PUT' && path == '/v1/me/player/seek') {
      if (playStatus >= 300) return _playerError();
      final ms = int.tryParse(url.queryParameters['position_ms'] ?? '');
      if (ms == null || ms < 0) return _error(400);
      progressMs = ms;
      return _noContent;
    }
    if (method == 'PUT' && path == '/v1/me/player/volume') {
      final gate = volumeGate;
      if (gate != null) {
        volumeGate = null;
        await gate.future;
      }
      if (playStatus >= 300) return _playerError();
      final volume = int.tryParse(url.queryParameters['volume_percent'] ?? '');
      if (volume == null || volume < 0 || volume > 100) return _error(400);
      final requested = url.queryParameters['device_id'];
      final target = requested == null || requested.isEmpty
          ? playbackDeviceId
          : requested;
      if (target == null || noDevices || !volumes.containsKey(target)) {
        return _error(404);
      }
      if (!supportsVolume) {
        return _json(403, <String, dynamic>{
          'error': <String, dynamic>{
            'status': 403,
            'message': 'Player command failed: Restriction violated',
            'reason': 'RESTRICTION_VIOLATED',
          },
        });
      }
      volumes[target] = volume;
      return _noContent;
    }
    if (method == 'PUT' && path == '/v1/me/player/shuffle') {
      if (playStatus >= 300) return _playerError();
      final state = url.queryParameters['state'];
      if (state != 'true' && state != 'false') return _error(400);
      shuffleState = state == 'true';
      return _noContent;
    }
    if (method == 'PUT' && path == '/v1/me/player/repeat') {
      if (playStatus >= 300) return _playerError();
      final state = url.queryParameters['state'];
      if (state != 'off' && state != 'context' && state != 'track') {
        return _error(400);
      }
      repeatState = state!;
      return _noContent;
    }
    return _error(404);
  }
}

class _FakeAuthenticator implements SpotifyAuthenticator {
  String code = 'good-code';
  String? errorMessage;
  Completer<SpotifyAuthResult>? pending;
  bool cancelled = false;
  int calls = 0;
  String? lastClientId;
  String? lastCodeChallenge;
  String? lastState;

  @override
  Future<SpotifyAuthResult> authorize({
    required String clientId,
    required String codeChallenge,
    required String state,
  }) async {
    calls++;
    lastClientId = clientId;
    lastCodeChallenge = codeChallenge;
    lastState = state;
    if (pending != null) return pending!.future;
    if (errorMessage != null) throw SpotifyException(errorMessage!);
    return SpotifyAuthResult(code: code, redirectUri: kSpotifyRedirectUri);
  }

  @override
  void cancel() {
    cancelled = true;
    final current = pending;
    if (current != null && !current.isCompleted) {
      current.completeError(
        SpotifyException(
          tr(
            'Spotify sign-in was cancelled.',
            'Die Spotify-Anmeldung wurde abgebrochen.',
          ),
        ),
      );
    }
  }
}

SpotifyController _controller(
  _FakeBackend backend, {
  _FakeAuthenticator? authenticator,
  AppStorage? storage,
}) {
  return SpotifyController(
    provider: SpotifyService(transport: backend.handle),
    authenticator: authenticator ?? _FakeAuthenticator(),
    storage: storage ?? AppStorage(),
  );
}

// ---------------------------------------------------------------------------
// Widget test helpers.
// ---------------------------------------------------------------------------

Future<LibrarySearchController> _pump(
  WidgetTester tester,
  SpotifyController controller,
) async {
  final search = LibrarySearchController();
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<SpotifyController>.value(value: controller),
        ChangeNotifierProvider<LibrarySearchController>.value(value: search),
      ],
      child: MaterialApp(
        theme: buildAppTheme(),
        home: const Scaffold(body: SpotifyScreen()),
      ),
    ),
  );
  await _settleUi(tester);
  return search;
}

Future<void> _reveal(WidgetTester tester, Finder finder) async {
  final scrollable = find
      .descendant(
        of: find.byType(CustomScrollView),
        matching: find.byType(Scrollable),
      )
      .first;
  for (var i = 0; i < 40 && finder.evaluate().isEmpty; i++) {
    final position = tester.state<ScrollableState>(scrollable).position;
    final next = (position.pixels + 220).clamp(0.0, position.maxScrollExtent);
    if (next == position.pixels) break;
    position.jumpTo(next);
    await tester.pump();
  }
  await tester.ensureVisible(finder);
  await _settleUi(tester);
}

Future<void> _scrollToTop(WidgetTester tester) async {
  final scrollable = find
      .descendant(
        of: find.byType(CustomScrollView),
        matching: find.byType(Scrollable),
      )
      .first;
  tester.state<ScrollableState>(scrollable).position.jumpTo(0);
  await _settleUi(tester);
}

Future<void> _unmount(WidgetTester tester, SpotifyController controller) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 5));
  controller.dispose();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('PKCE and login URL', () {
    test('derives the RFC 7636 challenge from the verifier', () {
      expect(
        spotifyCodeChallenge('dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk'),
        'E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM',
      );
    });

    test('creates URL-safe verifier and state values', () {
      final verifier = createSpotifyCodeVerifier(Random(7));
      expect(verifier, createSpotifyCodeVerifier(Random(7)));
      expect(verifier.length, 86);
      expect(verifier, isNot(contains('=')));
      expect(verifier, matches(RegExp(r'^[A-Za-z0-9_-]+$')));
      final challenge = spotifyCodeChallenge(verifier);
      expect(challenge.length, 43);
      expect(challenge, matches(RegExp(r'^[A-Za-z0-9_-]+$')));
      final state = createSpotifyState(Random(3));
      expect(state, createSpotifyState(Random(3)));
      expect(state.length, greaterThanOrEqualTo(16));
      expect(createSpotifyCodeVerifier(), isNot(createSpotifyCodeVerifier()));
    });

    test('builds the authorize URL with encoded values', () {
      final url = buildSpotifyAuthorizeUrl(
        clientId: _validId,
        redirectUri: kSpotifyRedirectUri,
        codeChallenge: 'E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM',
        state: 'state-123',
      );
      expect(url, startsWith('https://accounts.spotify.com/authorize?'));
      expect(url, contains('scope=user-read-private%20playlist-read-private'));
      expect(url, isNot(contains(' ')));
      expect(url, isNot(contains('+')));
      final uri = Uri.parse(url);
      final params = uri.queryParameters;
      expect(params['client_id'], _validId);
      expect(params['response_type'], 'code');
      expect(params['redirect_uri'], 'http://127.0.0.1:43827/callback');
      expect(params['state'], 'state-123');
      expect(params['code_challenge_method'], 'S256');
      expect(
        params['code_challenge'],
        'E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM',
      );
      expect(
        params['scope']!.split(' '),
        contains('user-modify-playback-state'),
      );
      expect(
        params['scope']!.split(' '),
        contains('playlist-read-collaborative'),
      );
      expect(params.containsKey('client_secret'), isFalse);
    });
  });

  group('parsers', () {
    test('profile picks the avatar near 160 px and falls back to a name', () {
      final profile = parseSpotifyProfile(
        jsonEncode(<String, dynamic>{
          'id': 'u1',
          'display_name': 'Mara',
          'product': 'premium',
          'images': <Map<String, dynamic>>[
            <String, dynamic>{'url': 'https://img.example/64.jpg', 'width': 64},
            <String, dynamic>{
              'url': 'https://img.example/160.jpg',
              'width': 160,
            },
            <String, dynamic>{
              'url': 'https://img.example/640.jpg',
              'width': 640,
            },
          ],
        }),
      );
      expect(profile.id, 'u1');
      expect(profile.displayName, 'Mara');
      expect(profile.planKnown, isTrue);
      expect(profile.isPremium, isTrue);
      expect(profile.product, 'premium');
      expect(profile.imageUrl, 'https://img.example/160.jpg');

      final open = parseSpotifyProfile(
        jsonEncode(<String, dynamic>{
          'id': 'u2',
          'display_name': ' ',
          'product': 'open',
        }),
      );
      expect(open.displayName, 'Spotify user');
      expect(open.planKnown, isTrue);
      expect(open.isPremium, isFalse);
      expect(open.product, 'open');
      expect(open.imageUrl, isNull);

      // February 2026: Development Mode apps get no product field at all.
      final unknown = parseSpotifyProfile(
        jsonEncode(<String, dynamic>{'id': 'u3', 'display_name': 'Nora'}),
      );
      expect(unknown.displayName, 'Nora');
      expect(unknown.product, isNull);
      expect(unknown.planKnown, isFalse);
      expect(unknown.isPremium, isFalse);
      expect(() => parseSpotifyProfile('kein json'), throwsFormatException);
      expect(() => parseSpotifyProfile('{}'), throwsFormatException);
    });

    test('playlist page reads new and legacy counts and ownership', () {
      final page = parseSpotifyPlaylists(
        jsonEncode(<String, dynamic>{
          'items': <Object?>[
            <String, dynamic>{
              'id': 'pl-1',
              'name': 'Meine Liste',
              'uri': 'spotify:playlist:pl-1',
              'description': 'Beschreibung',
              'owner': <String, dynamic>{'id': 'u1', 'display_name': 'Mara'},
              'items': <String, dynamic>{'total': 12},
              'images': <Map<String, dynamic>>[
                <String, dynamic>{
                  'url': 'https://img.example/small.jpg',
                  'width': 64,
                },
                <String, dynamic>{
                  'url': 'https://img.example/mid.jpg',
                  'width': 300,
                },
              ],
            },
            <String, dynamic>{
              'id': 'pl-2',
              'name': 'Alt',
              'owner': <String, dynamic>{'id': 'u2', 'display_name': 'Lena'},
              'tracks': <String, dynamic>{'total': 4},
            },
            <String, dynamic>{'name': 'Ohne ID'},
            null,
          ],
          'next': 'https://api.spotify.com/v1/me/playlists?offset=50',
        }),
        currentUserId: 'u1',
      );
      expect(page.hasNext, isTrue);
      expect(page.items, hasLength(2));
      final own = page.items[0];
      expect(own.name, 'Meine Liste');
      expect(own.trackCount, 12);
      expect(own.isOwn, isTrue);
      expect(own.ownerName, 'Mara');
      expect(own.imageUrl, 'https://img.example/mid.jpg');
      expect(own.subtitle, '12 tracks · By you');
      final other = page.items[1];
      expect(other.trackCount, 4);
      expect(other.uri, 'spotify:playlist:pl-2');
      expect(other.isOwn, isFalse);
      expect(other.subtitle, '4 tracks · Lena');
      expect(other.forUser('u2').isOwn, isTrue);
      expect(other.forUser('u1').isOwn, isFalse);
      expect(() => parseSpotifyPlaylists('{}'), throwsFormatException);
    });

    test(
      'playlist items prefer the new field and skip episodes and local files',
      () {
        final custom =
            Map<String, dynamic>.from(
                _trackJson(
                  'x',
                  'Mit Extras',
                  artists: const <String>['A', 'B', 'A'],
                  explicit: true,
                  durationMs: 205000,
                ),
              )
              ..['id'] = null
              ..['uri'] = 'spotify:track:custom';
        final page = parseSpotifyPlaylistItems(
          jsonEncode(<String, dynamic>{
            'items': <Object?>[
              <String, dynamic>{'item': _trackJson('t1', 'Neu')},
              <String, dynamic>{'track': _trackJson('t2', 'Alt')},
              <String, dynamic>{
                'item': <String, dynamic>{
                  'type': 'episode',
                  'id': 'e1',
                  'uri': 'spotify:episode:e1',
                  'name': 'Folge',
                },
              },
              <String, dynamic>{
                'item': <String, dynamic>{
                  ..._trackJson('t3', 'Lokal'),
                  'is_local': true,
                },
              },
              <String, dynamic>{'item': null},
              <String, dynamic>{'item': custom},
            ],
            'offset': 10,
            'next': 'https://api.spotify.com/v1/playlists/x/items?offset=16',
          }),
        );
        expect(page.hasNext, isTrue);
        // Six raw entries, skipped ones included, counted from offset 10.
        expect(page.nextOffset, 16);
        expect(page.items.map((track) => track.title), <String>[
          'Neu',
          'Alt',
          'Mit Extras',
        ]);
        final extra = page.items.last;
        expect(extra.id, 'spotify:track:custom');
        expect(extra.uri, 'spotify:track:custom');
        expect(extra.artists, <String>['A', 'B']);
        expect(extra.artistLine, 'A, B');
        expect(extra.explicit, isTrue);
        expect(extra.duration, const Duration(milliseconds: 205000));
        expect(extra.album, 'Album');
        expect(extra.coverUrl, 'https://img.example/x.jpg');
        expect(extra.searchQuery, 'Mit Extras A, B');
        // Playlists of other users can come back with metadata only.
        final metadataOnly = parseSpotifyPlaylistItems(
          '{"offset": 0, "next": null}',
        );
        expect(metadataOnly.items, isEmpty);
        expect(metadataOnly.hasNext, isFalse);
        expect(
          () => parseSpotifyPlaylistItems('{"items": 3}'),
          throwsFormatException,
        );
      },
    );

    test('saved tracks, search and devices parse real answer shapes', () {
      final liked = parseSpotifySavedTracks(
        jsonEncode(<String, dynamic>{
          'items': <Object?>[
            <String, dynamic>{
              'added_at': '2026-01-01',
              'track': _trackJson('l1', 'Herz'),
            },
            <String, dynamic>{'added_at': '2026-01-01', 'track': null},
          ],
          'next': 'https://api.spotify.com/v1/me/tracks?offset=50',
        }),
      );
      expect(liked.items.single.title, 'Herz');
      expect(liked.hasNext, isTrue);
      expect(liked.nextOffset, 2);

      final search = parseSpotifySearchTracks(
        jsonEncode(<String, dynamic>{
          'tracks': <String, dynamic>{
            'items': <Map<String, dynamic>>[_trackJson('s1', 'Treffer')],
            'next': null,
          },
        }),
      );
      expect(search.items.single.title, 'Treffer');
      expect(search.hasNext, isFalse);
      expect(search.nextOffset, isNull);
      expect(
        () => parseSpotifySearchTracks(
          jsonEncode(<String, dynamic>{
            'tracks': <String, dynamic>{'items': <Object>[]},
          }),
        ),
        isNot(throwsFormatException),
      );
      expect(() => parseSpotifySearchTracks('{}'), throwsFormatException);

      final devices = parseSpotifyDevices(
        jsonEncode(<String, dynamic>{
          'devices': <Object?>[
            <String, dynamic>{
              'id': 'd1',
              'name': 'Handy',
              'type': 'Smartphone',
              'is_active': true,
              'volume_percent': 73.4,
              'supports_volume': true,
            },
            <String, dynamic>{'id': '', 'name': 'Kaputt'},
            <String, dynamic>{
              'id': 'd2',
              'name': 'Wohnzimmer',
              'type': 'Speaker',
              'supports_volume': false,
            },
            <String, dynamic>{
              'id': 'd3',
              'name': 'Küche',
              'type': 'Speaker',
              'volume_percent': 30,
            },
          ],
        }),
      );
      expect(devices, hasLength(3));
      expect(devices.first.name, 'Handy');
      expect(devices.first.typeLabel, 'Smartphone');
      expect(devices.first.isActive, isTrue);
      expect(devices.first.volumePercent, 73);
      expect(devices.first.supportsVolume, isTrue);
      expect(devices[1].typeLabel, 'Speaker');
      expect(devices[1].isActive, isFalse);
      expect(devices[1].volumePercent, isNull);
      expect(devices[1].supportsVolume, isFalse);
      expect(devices.last.volumePercent, 30);
      expect(devices.last.supportsVolume, isTrue);
    });

    test('playback parses a playing track and handles empty states', () {
      expect(parseSpotifyPlayback(''), isNull);
      expect(parseSpotifyPlayback('{}'), isNull);
      expect(parseSpotifyPlayback('   '), isNull);

      final playing = parseSpotifyPlayback(
        jsonEncode(<String, dynamic>{
          'is_playing': true,
          'progress_ms': 90000,
          'currently_playing_type': 'track',
          'item': _trackJson('t1', 'Lied', durationMs: 200000),
          'device': <String, dynamic>{
            'id': 'phone-1',
            'name': 'Handy',
            'type': 'Smartphone',
            'is_active': true,
            'volume_percent': 50,
          },
          'context': <String, dynamic>{'uri': 'spotify:playlist:pl-1'},
          'shuffle_state': true,
          'repeat_state': 'context',
        }),
      )!;
      expect(playing.isPlaying, isTrue);
      expect(playing.track!.title, 'Lied');
      expect(playing.device!.name, 'Handy');
      expect(playing.contextUri, 'spotify:playlist:pl-1');
      expect(playing.duration, const Duration(milliseconds: 200000));
      expect(playing.progress, const Duration(milliseconds: 90000));
      expect(playing.progressRatio, closeTo(0.45, 0.001));
      expect(playing.shuffle, isTrue);
      expect(playing.repeatMode, 'context');

      final episode = parseSpotifyPlayback(
        jsonEncode(<String, dynamic>{
          'is_playing': true,
          'currently_playing_type': 'episode',
          'item': <String, dynamic>{
            'type': 'episode',
            'uri': 'spotify:episode:e1',
            'name': 'Folge',
          },
          'progress_ms': 5000,
        }),
      )!;
      expect(episode.isPlaying, isTrue);
      expect(episode.track, isNull);
      expect(episode.duration, Duration.zero);
      expect(episode.progressRatio, 0);
    });
  });

  group('SpotifyService', () {
    late _FakeBackend backend;
    late SpotifyService service;

    setUp(() {
      backend = _FakeBackend();
      service = SpotifyService(transport: backend.handle);
    });

    test(
      'exchanges the code and refreshes tokens with the right forms',
      () async {
        final tokens = await service.exchangeAuthorizationCode(
          clientId: _validId,
          code: 'good-code',
          codeVerifier: 'verifier-123',
          redirectUri: kSpotifyRedirectUri,
        );
        expect(tokens.accessToken, 'access-1');
        expect(tokens.refreshToken, 'refresh-1');
        expect(tokens.expiresAt.isAfter(DateTime.now()), isTrue);
        final tokenCall = backend.callsTo('/api/token', method: 'POST').single;
        expect(tokenCall.url.host, 'accounts.spotify.com');
        expect(tokenCall.headers.containsKey('Authorization'), isFalse);
        expect(
          tokenCall.headers['Content-Type'],
          'application/x-www-form-urlencoded',
        );
        expect(tokenCall.form['grant_type'], 'authorization_code');
        expect(tokenCall.form['code'], 'good-code');
        expect(tokenCall.form['client_id'], _validId);
        expect(tokenCall.form['redirect_uri'], kSpotifyRedirectUri);
        expect(tokenCall.form['code_verifier'], 'verifier-123');
        expect(tokenCall.form.containsKey('client_secret'), isFalse);

        final refreshed = await service.refreshAccessToken(
          clientId: _validId,
          refreshToken: 'refresh-1',
        );
        expect(refreshed.accessToken, 'access-r1');
        expect(refreshed.refreshToken, isNull);
        final refreshCall = backend.callsTo('/api/token', method: 'POST').last;
        expect(refreshCall.form['grant_type'], 'refresh_token');
        expect(refreshCall.form['refresh_token'], 'refresh-1');
        expect(refreshCall.form['client_id'], _validId);
      },
    );

    test('maps token errors to localized messages', () async {
      Future<void> expectTokenErrors({
        required String badClient,
        required String badCode,
        required String expired,
      }) async {
        await expectLater(
          service.exchangeAuthorizationCode(
            clientId: _validId,
            code: 'bad-client',
            codeVerifier: 'v',
            redirectUri: kSpotifyRedirectUri,
          ),
          throwsA(
            isA<SpotifyException>()
                .having(
                  (error) => error.message,
                  'message',
                  contains(badClient),
                )
                .having(
                  (error) => error.isUnauthorized,
                  'unauthorized',
                  isFalse,
                ),
          ),
        );
        await expectLater(
          service.exchangeAuthorizationCode(
            clientId: _validId,
            code: 'bad-code',
            codeVerifier: 'v',
            redirectUri: kSpotifyRedirectUri,
          ),
          throwsA(
            isA<SpotifyException>()
                .having((error) => error.message, 'message', contains(badCode))
                .having(
                  (error) => error.isUnauthorized,
                  'unauthorized',
                  isFalse,
                ),
          ),
        );
        await service.exchangeAuthorizationCode(
          clientId: _validId,
          code: 'good-code',
          codeVerifier: 'v',
          redirectUri: kSpotifyRedirectUri,
        );
        backend.refreshInvalid = true;
        await expectLater(
          service.refreshAccessToken(
            clientId: _validId,
            refreshToken: 'refresh-1',
          ),
          throwsA(
            isA<SpotifyException>()
                .having((error) => error.message, 'message', contains(expired))
                .having(
                  (error) => error.isUnauthorized,
                  'unauthorized',
                  isTrue,
                ),
          ),
        );
      }

      await expectTokenErrors(
        badClient: 'does not know this Client ID',
        badCode: 'sign-in failed',
        expired: 'expired',
      );
      L10n.language = AppLanguage.de;
      addTearDown(() => L10n.language = AppLanguage.en);
      backend.refreshInvalid = false;
      await expectTokenErrors(
        badClient: 'kennt diese Client-ID nicht',
        badCode: 'gescheitert',
        expired: 'abgelaufen',
      );
    });

    test(
      'calls the API endpoints with bearer token and query parameters',
      () async {
        await service.exchangeAuthorizationCode(
          clientId: _validId,
          code: 'good-code',
          codeVerifier: 'v',
          redirectUri: kSpotifyRedirectUri,
        );
        backend.playlistsNext = true;
        backend.playlistItemsNext = true;

        final profile = await service.fetchProfile('access-1');
        expect(profile.displayName, 'Mara');

        final playlists = await service.fetchPlaylists('access-1', offset: 0);
        expect(playlists.items, hasLength(2));
        expect(playlists.hasNext, isTrue);
        final playlistsCall = backend.callsTo('/v1/me/playlists').last;
        expect(playlistsCall.method, 'GET');
        expect(playlistsCall.url.host, 'api.spotify.com');
        expect(playlistsCall.headers['Authorization'], 'Bearer access-1');
        expect(playlistsCall.url.queryParameters['limit'], '50');
        expect(playlistsCall.url.queryParameters['offset'], '0');
        final more = await service.fetchPlaylists('access-1', offset: 2);
        expect(more.items.single.name, 'Gesperrt');
        expect(more.hasNext, isFalse);
        expect(
          backend
              .callsTo('/v1/me/playlists')
              .last
              .url
              .queryParameters['offset'],
          '2',
        );

        final items = await service.fetchPlaylistTracks('access-1', 'pl-own');
        expect(items.items, hasLength(2));
        expect(items.hasNext, isTrue);
        final itemsCall = backend.requests.last;
        expect(itemsCall.url.path, '/v1/playlists/pl-own/items');
        expect(itemsCall.url.queryParameters['additional_types'], 'track');
        expect(itemsCall.url.queryParameters['limit'], '50');
        final encoded = await service.fetchPlaylistTracks('access-1', 'a b');
        expect(encoded.items, isNotEmpty);
        expect(
          backend.requests.last.url.toString(),
          contains('/v1/playlists/a%20b/items'),
        );

        final liked = await service.fetchLikedTracks('access-1');
        expect(liked.items.single.title, 'Herzlied');
        expect(
          backend.callsTo('/v1/me/tracks').last.url.queryParameters['limit'],
          '50',
        );

        backend.searchNext = true;
        final search = await service.searchTracks('access-1', 'adele hallo');
        expect(search.items.single.title, 'Suchergebnis');
        expect(search.hasNext, isTrue);
        final searchCall = backend.callsTo('/v1/search').last;
        expect(searchCall.url.queryParameters['q'], 'adele hallo');
        expect(searchCall.url.queryParameters['type'], 'track');
        expect(searchCall.url.queryParameters['limit'], '10');
        expect(searchCall.url.queryParameters['offset'], '0');
        final moreResults = await service.searchTracks(
          'access-1',
          'adele hallo',
          offset: 10,
        );
        expect(moreResults.items.single.title, 'Zweiter Treffer');
        expect(
          backend.callsTo('/v1/search').last.url.queryParameters['offset'],
          '10',
        );

        final playback = await service.fetchPlayback('access-1');
        expect(playback!.track!.title, 'Song A');
        final devices = await service.fetchDevices('access-1');
        expect(devices, hasLength(2));

        backend.playingTrackId = null;
        expect(await service.fetchPlayback('access-1'), isNull);
      },
    );

    test(
      'sends playback commands with correct bodies and maps failures',
      () async {
        await service.exchangeAuthorizationCode(
          clientId: _validId,
          code: 'good-code',
          codeVerifier: 'v',
          redirectUri: kSpotifyRedirectUri,
        );

        await service.play(
          'access-1',
          contextUri: 'spotify:playlist:pl-own',
          offsetUri: 'spotify:track:track-2',
          deviceId: 'phone-1',
        );
        var call = backend.callsTo('/v1/me/player/play').last;
        expect(call.method, 'PUT');
        expect(call.url.queryParameters['device_id'], 'phone-1');
        expect(call.headers['Content-Type'], 'application/json');
        expect(call.json, <String, dynamic>{
          'context_uri': 'spotify:playlist:pl-own',
          'offset': <String, String>{'uri': 'spotify:track:track-2'},
        });

        await service.play('access-1', uris: <String>['spotify:track:track-1']);
        call = backend.callsTo('/v1/me/player/play').last;
        expect(call.url.queryParameters.containsKey('device_id'), isFalse);
        expect(call.json, <String, dynamic>{
          'uris': <String>['spotify:track:track-1'],
        });

        await service.play('access-1');
        call = backend.callsTo('/v1/me/player/play').last;
        expect(call.body, isNull);

        await service.pause('access-1', deviceId: 'pc-1');
        call = backend.callsTo('/v1/me/player/pause').last;
        expect(call.method, 'PUT');
        expect(call.url.queryParameters['device_id'], 'pc-1');

        await service.setVolume('access-1', 64);
        call = backend.callsTo('/v1/me/player/volume').last;
        expect(call.method, 'PUT');
        expect(call.url.queryParameters, <String, String>{
          'volume_percent': '64',
        });
        await service.setVolume('access-1', 120, deviceId: 'pc-1');
        call = backend.callsTo('/v1/me/player/volume').last;
        expect(call.url.queryParameters, <String, String>{
          'volume_percent': '100',
          'device_id': 'pc-1',
        });

        await service.skipNext('access-1');
        expect(
          backend.callsTo('/v1/me/player/next', method: 'POST'),
          hasLength(1),
        );
        await service.skipPrevious('access-1');
        expect(
          backend.callsTo('/v1/me/player/previous', method: 'POST'),
          hasLength(1),
        );

        await service.transfer('access-1', 'pc-1');
        call = backend.callsTo('/v1/me/player', method: 'PUT').last;
        expect(call.json, <String, dynamic>{
          'device_ids': <String>['pc-1'],
        });

        backend.playStatus = 404;
        await expectLater(
          service.pause('access-1'),
          throwsA(
            isA<SpotifyException>().having(
              (error) => error.message,
              'message',
              contains('No active Spotify device found'),
            ),
          ),
        );
        backend.playStatus = 403;
        await expectLater(
          service.skipNext('access-1'),
          throwsA(
            isA<SpotifyException>()
                .having(
                  (error) => error.message,
                  'message',
                  contains('Spotify rejected playback'),
                )
                .having(
                  (error) => error.premiumRequired,
                  'premiumRequired',
                  isFalse,
                ),
          ),
        );
        backend.playErrorReason = 'PREMIUM_REQUIRED';
        await expectLater(
          service.play('access-1'),
          throwsA(
            isA<SpotifyException>()
                .having(
                  (error) => error.premiumRequired,
                  'premiumRequired',
                  isTrue,
                )
                .having(
                  (error) => error.message,
                  'message',
                  contains('Spotify Premium'),
                ),
          ),
        );
        backend.playErrorReason = 'RESTRICTION_VIOLATED';
        await expectLater(
          service.pause('access-1'),
          throwsA(
            isA<SpotifyException>()
                .having(
                  (error) => error.premiumRequired,
                  'premiumRequired',
                  isFalse,
                )
                .having(
                  (error) => error.message,
                  'message',
                  contains('does not allow this command right now'),
                ),
          ),
        );
        backend.playErrorReason = null;
        backend.playStatus = 204;
        backend.searchStatus = 429;
        await expectLater(
          service.searchTracks('access-1', 'test'),
          throwsA(
            isA<SpotifyException>().having(
              (error) => error.message,
              'message',
              contains('rate-limiting'),
            ),
          ),
        );
        backend.searchStatus = 500;
        await expectLater(
          service.searchTracks('access-1', 'test'),
          throwsA(
            isA<SpotifyException>().having(
              (error) => error.message,
              'message',
              contains('(error 500)'),
            ),
          ),
        );
        backend.searchStatus = 200;
        await expectLater(
          service.fetchProfile('wrong-token'),
          throwsA(
            isA<SpotifyException>()
                .having((error) => error.isUnauthorized, 'unauthorized', isTrue)
                .having(
                  (error) => error.message,
                  'message',
                  contains('expired'),
                ),
          ),
        );
      },
    );

    test(
      'turns broken JSON into a SpotifyException and fails softly offline',
      () async {
        final broken = SpotifyService(
          transport: (method, url, {headers, body}) async =>
              const SpotifyHttpResponse(
                statusCode: 200,
                body: '<html>nein</html>',
              ),
        );
        await expectLater(
          broken.fetchProfile('token'),
          throwsA(
            isA<SpotifyException>().having(
              (error) => error.message,
              'message',
              contains('unexpected response'),
            ),
          ),
        );
      },
    );
  });

  group('LoopbackSpotifyAuthenticator', () {
    late HttpOverrides? previousOverrides;

    setUp(() {
      previousOverrides = HttpOverrides.current;
      // flutter_test blocks real HTTP by default; the loopback login and the
      // transport check need real sockets on 127.0.0.1.
      HttpOverrides.global = null;
    });

    tearDown(() {
      HttpOverrides.global = previousOverrides;
    });

    test('maps a refused connection to a German Spotify error', () async {
      await expectLater(
        defaultSpotifyTransport('GET', Uri.parse('http://127.0.0.1:1/')),
        throwsA(
          isA<SpotifyException>().having(
            (error) => error.message,
            'message',
            contains('Spotify'),
          ),
        ),
      );
    });

    test(
      'answers the callback, validates state and closes the server',
      () async {
        late Uri opened;
        String? pageTitle;
        int? pageStatus;
        final authenticator = LoopbackSpotifyAuthenticator(
          preferredPort: 0,
          openUrl: (url) async {
            opened = url;
            final redirect = Uri.parse(url.queryParameters['redirect_uri']!);
            final callback = redirect.replace(
              queryParameters: <String, String>{
                'code': 'test-code',
                'state': url.queryParameters['state']!,
              },
            );
            final client = HttpClient();
            try {
              final request = await client.getUrl(callback);
              final response = await request.close();
              pageStatus = response.statusCode;
              final body = await response.transform(utf8.decoder).join();
              expect(body, contains('Connected to Spotify'));
              pageTitle = response.statusCode == 200 ? 'ok' : 'bad';
            } finally {
              client.close(force: true);
            }
            return true;
          },
        );
        final result = await authenticator.authorize(
          clientId: _validId,
          codeChallenge: 'challenge-123',
          state: 'state-abc',
        );
        expect(result.code, 'test-code');
        final redirect = Uri.parse(opened.queryParameters['redirect_uri']!);
        expect(redirect.host, '127.0.0.1');
        expect(redirect.path, '/callback');
        expect(redirect.port, greaterThan(0));
        expect(redirect.port, isNot(kSpotifyLoopbackPort));
        expect(result.redirectUri, redirect.toString());
        expect(opened.queryParameters['client_id'], _validId);
        expect(opened.queryParameters['code_challenge'], 'challenge-123');
        expect(opened.queryParameters['code_challenge_method'], 'S256');
        expect(opened.queryParameters['response_type'], 'code');
        expect(opened.queryParameters['state'], 'state-abc');
        expect(pageStatus, 200);
        expect(pageTitle, 'ok');
      },
    );

    test('reports access_denied and rejects a wrong state', () async {
      final authenticator = LoopbackSpotifyAuthenticator(
        preferredPort: 0,
        openUrl: (url) async {
          final redirect = Uri.parse(url.queryParameters['redirect_uri']!);
          final client = HttpClient();
          try {
            // Wrong state is answered with 400 and does not finish the login.
            final wrong = redirect.replace(
              queryParameters: <String, String>{
                'code': 'evil',
                'state': 'anderer-state',
              },
            );
            final wrongRequest = await client.getUrl(wrong);
            final wrongResponse = await wrongRequest.close();
            final wrongBody = await wrongResponse
                .transform(utf8.decoder)
                .join();
            expect(wrongResponse.statusCode, 400);
            expect(wrongBody, contains('not recognized'));

            // The real answer denies access.
            final denied = redirect.replace(
              queryParameters: <String, String>{
                'error': 'access_denied',
                'state': url.queryParameters['state']!,
              },
            );
            final deniedRequest = await client.getUrl(denied);
            final deniedResponse = await deniedRequest.close();
            final deniedBody = await deniedResponse
                .transform(utf8.decoder)
                .join();
            expect(deniedResponse.statusCode, 200);
            expect(deniedBody, contains('Sign-in cancelled'));
          } finally {
            client.close(force: true);
          }
          return true;
        },
      );
      await expectLater(
        authenticator.authorize(
          clientId: _validId,
          codeChallenge: 'c',
          state: 'state-abc',
        ),
        throwsA(
          isA<SpotifyException>().having(
            (error) => error.message,
            'message',
            contains('cancelled'),
          ),
        ),
      );
    });

    test('cancel stops a pending login and a busy port falls back', () async {
      late final LoopbackSpotifyAuthenticator authenticator;
      authenticator = LoopbackSpotifyAuthenticator(
        preferredPort: 0,
        openUrl: (url) async {
          authenticator.cancel();
          return true;
        },
      );
      await expectLater(
        authenticator.authorize(
          clientId: _validId,
          codeChallenge: 'c',
          state: 's',
        ),
        throwsA(
          isA<SpotifyException>().having(
            (error) => error.message,
            'message',
            contains('cancelled'),
          ),
        ),
      );

      final blocker = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(blocker.close);
      Uri? redirectUsed;
      final fallback = LoopbackSpotifyAuthenticator(
        preferredPort: blocker.port,
        openUrl: (url) async {
          final redirect = Uri.parse(url.queryParameters['redirect_uri']!);
          redirectUsed = redirect;
          final callback = redirect.replace(
            queryParameters: <String, String>{
              'code': 'fallback-code',
              'state': url.queryParameters['state']!,
            },
          );
          final client = HttpClient();
          try {
            final request = await client.getUrl(callback);
            final response = await request.close();
            await response.transform(utf8.decoder).join();
          } finally {
            client.close(force: true);
          }
          return true;
        },
      );
      final result = await fallback.authorize(
        clientId: _validId,
        codeChallenge: 'c',
        state: 's',
      );
      expect(result.code, 'fallback-code');
      expect(redirectUsed!.port, isNot(blocker.port));
      expect(redirectUsed!.host, '127.0.0.1');
    });

    test('returns localized errors when the browser cannot open', () async {
      Future<void> expectOpenError(String message) async {
        final authenticator = LoopbackSpotifyAuthenticator(
          preferredPort: 0,
          openUrl: (url) async => false,
        );
        await expectLater(
          authenticator.authorize(
            clientId: _validId,
            codeChallenge: 'c',
            state: 's',
          ),
          throwsA(
            isA<SpotifyException>().having(
              (error) => error.message,
              'message',
              contains(message),
            ),
          ),
        );
      }

      await expectOpenError('could not open the browser');
      L10n.language = AppLanguage.de;
      addTearDown(() => L10n.language = AppLanguage.en);
      await expectOpenError('Browser nicht öffnen');
    });
  });

  group('Spotify storage', () {
    test(
      'round-trips Client ID and tokens and keeps tokens out of backups',
      () async {
        final storage = AppStorage();
        expect(await storage.loadSpotifyClientId(), isNull);
        expect(await storage.loadSpotifyRefreshToken(), isNull);
        await storage.saveSpotifyClientId('  $_validId  ');
        expect(await storage.loadSpotifyClientId(), _validId);
        await storage.saveSpotifyTokens(
          accessToken: 'secret-access',
          expiresAtMs: 123456789,
          refreshToken: 'secret-refresh',
        );
        expect(await storage.loadSpotifyAccessToken(), 'secret-access');
        expect(await storage.loadSpotifyRefreshToken(), 'secret-refresh');
        expect(await storage.loadSpotifyTokenExpiresAt(), 123456789);

        // A refresh without a new refresh token keeps the stored one.
        await storage.saveSpotifyTokens(
          accessToken: 'secret-access-2',
          expiresAtMs: 222222222,
        );
        expect(await storage.loadSpotifyRefreshToken(), 'secret-refresh');
        expect(await storage.loadSpotifyAccessToken(), 'secret-access-2');

        final backup = await storage.exportUserBackup();
        expect(backup, isNot(contains('secret-access')));
        expect(backup, isNot(contains('secret-refresh')));
        expect(backup, isNot(contains('spotify.clientId')));

        await storage.clearSpotifyTokens();
        expect(await storage.loadSpotifyRefreshToken(), isNull);
        expect(await storage.loadSpotifyAccessToken(), isNull);
        expect(await storage.loadSpotifyTokenExpiresAt(), isNull);
        expect(await storage.loadSpotifyClientId(), _validId);

        await storage.saveSpotifyClientId(null);
        expect(await storage.loadSpotifyClientId(), isNull);
      },
    );
  });

  group('SpotifyController', () {
    late _FakeBackend backend;
    late _FakeAuthenticator auth;
    late SpotifyController controller;

    setUp(() {
      backend = _FakeBackend();
      auth = _FakeAuthenticator();
      controller = _controller(backend, authenticator: auth);
    });

    tearDown(() {
      controller.dispose();
    });

    test(
      'validates the Client ID, logs in with PKCE and loads the account',
      () async {
        expect(controller.isConfigured, isFalse);
        expect(controller.isConnected, isFalse);
        expect(
          await controller.saveClientId('   '),
          contains('Enter your Spotify Client ID.'),
        );
        expect(
          await controller.saveClientId('xyz'),
          contains('32 hex characters'),
        );
        await controller.connect(clientId: 'xyz');
        expect(controller.error, contains('32 hex characters'));
        expect(auth.calls, 0);

        await controller.connect(clientId: '  $_validId  ');
        await _settle();

        expect(controller.isConfigured, isTrue);
        expect(controller.clientId, _validId);
        expect(controller.isConnected, isTrue);
        expect(controller.isPremium, isTrue);
        expect(controller.authorizing, isFalse);
        expect(controller.error, isNull);
        expect(auth.calls, 1);
        expect(auth.lastClientId, _validId);
        expect(
          spotifyCodeChallenge(backend.lastVerifier!),
          auth.lastCodeChallenge,
        );
        expect(backend.lastVerifier!.length, 86);
        expect(backend.lastRedirectUri, kSpotifyRedirectUri);
        expect(auth.lastState, isNotEmpty);
        expect(controller.profile!.displayName, 'Mara');
        expect(controller.profile!.imageUrl, 'https://img.example/avatar.jpg');
        expect(controller.playlists, hasLength(3));
        expect(controller.playlists.first.isOwn, isTrue);
        expect(controller.playlists[1].isOwn, isFalse);
        expect(controller.likedTracks.single.title, 'Herzlied');
        expect(controller.playback!.track!.title, 'Song A');
        expect(controller.playback!.device!.name, 'Handy');
        expect(controller.devices, hasLength(2));
        expect(controller.notice, 'Connected to Spotify as Mara.');
        expect(controller.noticeIsError, isFalse);

        final storage = AppStorage();
        expect(await storage.loadSpotifyClientId(), _validId);
        expect(await storage.loadSpotifyRefreshToken(), 'refresh-1');
        expect(await storage.loadSpotifyAccessToken(), 'access-1');
        expect(await storage.loadSpotifyTokenExpiresAt(), isNotNull);
      },
    );

    test('shows localized errors for cancelled and rejected logins', () async {
      Future<void> expectLoginErrors({
        required String cancelledText,
        required String cancelledError,
        required String clientId,
        required String failed,
      }) async {
        auth.errorMessage = cancelledError;
        await controller.connect(clientId: _validId);
        expect(controller.error, contains(cancelledText));
        expect(controller.authorizing, isFalse);
        expect(controller.isConnected, isFalse);

        auth.errorMessage = null;
        auth.code = 'bad-client';
        await controller.connect(clientId: _validId);
        expect(controller.error, contains(clientId));
        expect(controller.isConnected, isFalse);

        auth.code = 'bad-code';
        await controller.connect(clientId: _validId);
        expect(controller.error, contains(failed));
        expect(controller.isConnected, isFalse);
        expect(await AppStorage().loadSpotifyRefreshToken(), isNull);

        auth.code = 'good-code';
        auth.pending = Completer<SpotifyAuthResult>();
        final pending = controller.connect(clientId: _validId);
        await _settle();
        expect(controller.authorizing, isTrue);
        controller.cancelAuthorization();
        await pending;
        await _settle();
        expect(auth.cancelled, isTrue);
        expect(controller.authorizing, isFalse);
        expect(controller.error, contains(cancelledText));
        expect(controller.isConnected, isFalse);
        auth.pending = null;
      }

      await expectLoginErrors(
        cancelledText: 'cancelled',
        cancelledError: 'Spotify sign-in was cancelled.',
        clientId: 'does not know this Client ID',
        failed: 'sign-in failed',
      );
      L10n.language = AppLanguage.de;
      addTearDown(() => L10n.language = AppLanguage.en);
      await expectLoginErrors(
        cancelledText: 'abgebrochen',
        cancelledError: 'Die Spotify-Anmeldung wurde abgebrochen.',
        clientId: 'kennt diese Client-ID nicht',
        failed: 'gescheitert',
      );
    });

    test(
      'restores a session from storage and refreshes expired tokens',
      () async {
        final storage = AppStorage();
        await storage.saveSpotifyClientId(_validId);
        await storage.saveSpotifyTokens(
          accessToken: 'access-1',
          expiresAtMs: DateTime.now()
              .subtract(const Duration(minutes: 5))
              .millisecondsSinceEpoch,
          refreshToken: 'refresh-1',
        );
        await controller.initialize();
        await _settle();
        expect(controller.isConnected, isTrue);
        expect(auth.calls, 0);
        expect(backend.refreshCalls, 1);
        expect(
          backend.callsTo('/v1/me').first.headers['Authorization'],
          'Bearer access-r1',
        );
        expect(controller.profile!.displayName, 'Mara');

        // A valid token is used without a refresh.
        backend = _FakeBackend();
        final second = _controller(backend, authenticator: auth);
        addTearDown(second.dispose);
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final secondStorage = AppStorage();
        await secondStorage.saveSpotifyClientId(_validId);
        await secondStorage.saveSpotifyTokens(
          accessToken: 'access-1',
          expiresAtMs: DateTime.now()
              .add(const Duration(hours: 1))
              .millisecondsSinceEpoch,
          refreshToken: 'refresh-1',
        );
        await second.initialize();
        await _settle();
        expect(second.isConnected, isTrue);
        expect(auth.calls, 0);
        expect(backend.refreshCalls, 0);
      },
    );

    test('refreshes once after a 401 and retries the call', () async {
      await controller.connect(clientId: _validId);
      await _settle();
      backend.currentAccess = 'abgelaufen';
      await controller.reloadAccount();
      await _settle();
      expect(controller.isConnected, isTrue);
      expect(controller.error, isNull);
      expect(backend.refreshCalls, 1);
      // Initial load, the rejected call and the successful retry.
      final meCalls = backend.callsTo('/v1/me');
      expect(meCalls, hasLength(3));
      expect(meCalls[0].headers['Authorization'], 'Bearer access-1');
      expect(meCalls[1].headers['Authorization'], 'Bearer access-1');
      expect(meCalls[2].headers['Authorization'], 'Bearer access-r1');
      // The new token is used for the following calls.
      await controller.refreshPlayback();
      await _settle();
      expect(controller.playback!.track!.title, 'Song A');
      expect(
        backend.callsTo('/v1/me/player').last.headers['Authorization'],
        'Bearer access-r1',
      );
      backend.currentAccess = 'schon-wieder-weg';
      await controller.refreshPlayback();
      await _settle();
      expect(controller.playback, isNotNull);
      expect(backend.refreshCalls, 2);
      expect(controller.isConnected, isTrue);
    });

    test(
      'an expired session clears tokens and asks to connect again',
      () async {
        await controller.connect(clientId: _validId);
        await _settle();
        backend.currentAccess = 'ungültig';
        backend.refreshInvalid = true;
        await controller.reloadAccount();
        await _settle();
        expect(controller.isConnected, isFalse);
        expect(controller.isConfigured, isTrue);
        expect(controller.hasStoredSession, isFalse);
        expect(controller.error, contains('expired'));
        final storage = AppStorage();
        expect(await storage.loadSpotifyRefreshToken(), isNull);
        expect(await storage.loadSpotifyAccessToken(), isNull);
        expect(await storage.loadSpotifyClientId(), _validId);
      },
    );

    test('disconnect keeps the Client ID, forget removes it too', () async {
      await controller.connect(clientId: _validId);
      await _settle();
      await controller.disconnect();
      expect(controller.isConnected, isFalse);
      expect(controller.isConfigured, isTrue);
      expect(controller.error, isNull);
      expect(controller.notice, isNull);
      expect(controller.playlists, isEmpty);
      expect(controller.playback, isNull);
      expect(controller.devices, isEmpty);
      expect(await AppStorage().loadSpotifyRefreshToken(), isNull);
      expect(await AppStorage().loadSpotifyClientId(), _validId);

      await controller.forgetClientId();
      expect(controller.isConfigured, isFalse);
      expect(await AppStorage().loadSpotifyClientId(), isNull);
    });

    test(
      'signing out ignores answers from running refreshes and loads',
      () async {
        await controller.connect(clientId: _validId);
        await _settle();
        final storage = AppStorage();

        // A token refresh is running when the user signs out.
        backend.currentAccess = 'abgelaufen';
        backend.refreshGate = Completer<void>();
        final reload = controller.reloadAccount();
        await _settle();
        expect(
          backend
              .callsTo('/api/token')
              .where((call) => call.form['grant_type'] == 'refresh_token'),
          hasLength(1),
        );
        await controller.disconnect();
        backend.refreshGate!.complete();
        backend.refreshGate = null;
        await reload;
        await _settle();
        expect(controller.isConnected, isFalse);
        expect(controller.hasStoredSession, isFalse);
        expect(controller.error, isNull);
        expect(await storage.loadSpotifyRefreshToken(), isNull);
        expect(await storage.loadSpotifyAccessToken(), isNull);

        // The profile is still loading when the user signs out.
        await controller.connect(clientId: _validId);
        await _settle();
        backend.profileGate = Completer<void>();
        final secondReload = controller.reloadAccount();
        await _settle();
        await controller.disconnect();
        backend.profileGate!.complete();
        backend.profileGate = null;
        await secondReload;
        await _settle();
        expect(controller.isConnected, isFalse);
        expect(controller.hasStoredSession, isFalse);
        expect(controller.error, isNull);
        expect(await storage.loadSpotifyRefreshToken(), isNull);
      },
    );

    test(
      'free accounts browse and search but cannot control playback',
      () async {
        backend.product = 'free';
        await controller.connect(clientId: _validId);
        await _settle();
        expect(controller.isConnected, isTrue);
        expect(controller.isPremium, isFalse);
        expect(controller.profile!.product, 'free');

        await controller.openPlaylist(controller.playlists.first);
        await _settle();
        final track = controller.playlistTracks.first;
        await controller.playTrack(track);
        await _settle();
        expect(controller.noticeIsError, isTrue);
        expect(controller.notice, contains('Spotify Premium'));
        await controller.playPlaylist(controller.playlists.first);
        await controller.transferTo(controller.devices.first);
        await controller.togglePlayback();
        await controller.skipNext();
        expect(backend.callsTo('/v1/me/player/play'), isEmpty);
        expect(backend.callsTo('/v1/me/player', method: 'PUT'), isEmpty);
        expect(backend.callsTo('/v1/me/player/next'), isEmpty);
        expect(controller.noticeIsError, isTrue);

        await controller.search('adele');
        await _settle();
        expect(controller.searchResults.single.title, 'Suchergebnis');
        expect(controller.searchError, isNull);
      },
    );

    test(
      'accounts without a product field can still control playback',
      () async {
        // February 2026: Development Mode apps get no product from /me.
        backend.product = null;
        await controller.connect(clientId: _validId);
        await _settle();
        expect(controller.isConnected, isTrue);
        expect(controller.planKnown, isFalse);
        expect(controller.isPremium, isFalse);
        expect(controller.freePlan, isFalse);

        await controller.openPlaylist(controller.playlists.first);
        await _settle();
        await controller.playTrack(controller.playlistTracks.first);
        await _settle();
        expect(backend.callsTo('/v1/me/player/play'), hasLength(1));
        expect(controller.noticeIsError, isFalse);
        expect(controller.notice, '“Song A” is playing on Spotify.');
        expect(controller.freePlan, isFalse);
      },
    );

    test(
      'a PREMIUM_REQUIRED rejection marks the account as Free until reload',
      () async {
        backend.product = null;
        backend.playStatus = 403;
        backend.playErrorReason = 'PREMIUM_REQUIRED';
        await controller.connect(clientId: _validId);
        await _settle();
        expect(controller.freePlan, isFalse);

        await controller.openPlaylist(controller.playlists.first);
        await _settle();
        await controller.playTrack(controller.playlistTracks.first);
        await _settle();
        expect(controller.noticeIsError, isTrue);
        expect(controller.notice, contains('Spotify Premium'));
        expect(controller.premiumRequired, isTrue);
        expect(controller.freePlan, isTrue);

        // Further commands are blocked right away instead of failing again.
        final callsAfterRejection = backend
            .callsTo('/v1/me/player/play')
            .length;
        await controller.playTrack(controller.playlistTracks.first);
        await controller.skipNext();
        await _settle();
        expect(
          backend.callsTo('/v1/me/player/play'),
          hasLength(callsAfterRejection),
        );
        expect(backend.callsTo('/v1/me/player/next'), isEmpty);
        expect(controller.notice, contains('Spotify Premium'));

        // A failed reload keeps the Free state: Spotify gave no new answer.
        backend.profileStatus = 500;
        await controller.reloadAccount();
        await _settle();
        expect(controller.premiumRequired, isTrue);
        expect(controller.freePlan, isTrue);
        backend.profileStatus = 200;

        // A reload (plan or subscription changed) lets the controls try again.
        backend.playStatus = 204;
        backend.playErrorReason = null;
        await controller.reloadAccount();
        await _settle();
        expect(controller.premiumRequired, isFalse);
        expect(controller.freePlan, isFalse);
        await controller.playTrack(controller.playlistTracks.first);
        await _settle();
        expect(
          backend.callsTo('/v1/me/player/play'),
          hasLength(callsAfterRejection + 1),
        );
        expect(controller.noticeIsError, isFalse);
      },
    );

    test(
      'premium playback controls tracks, playlists, toggles, skips and devices',
      () async {
        await controller.connect(clientId: _validId);
        await _settle();
        await controller.openPlaylist(controller.playlists.first);
        await _settle();
        expect(controller.playlistOpen, isTrue);
        expect(controller.selectedPlaylist!.name, 'Meine Liste');
        final tracks = controller.playlistTracks;
        expect(tracks.map((track) => track.title), <String>[
          'Song A',
          'Song B',
          'Song C',
        ]);

        await controller.playTrack(tracks[1], queue: tracks);
        await _settle();
        var play = backend.callsTo('/v1/me/player/play').last;
        expect(play.url.queryParameters['device_id'], 'phone-1');
        expect(play.json, <String, dynamic>{
          'uris': <String>['spotify:track:track-2', 'spotify:track:track-3'],
        });
        expect(
          controller.notice,
          '“Song B” and the following tracks are playing on Spotify.',
        );
        expect(controller.noticeIsError, isFalse);
        expect(controller.playback!.track!.title, 'Song B');
        expect(controller.playback!.isPlaying, isTrue);

        await controller.playPlaylist(
          controller.playlists.first,
          track: tracks[2],
        );
        await _settle();
        play = backend.callsTo('/v1/me/player/play').last;
        expect(play.json, <String, dynamic>{
          'context_uri': 'spotify:playlist:pl-own',
          'offset': <String, String>{'uri': 'spotify:track:track-3'},
        });
        expect(controller.notice, '“Song C” is playing on Spotify.');
        expect(controller.playback!.track!.title, 'Song C');

        await controller.togglePlayback();
        await _settle();
        expect(
          backend.callsTo('/v1/me/player/pause', method: 'PUT'),
          hasLength(1),
        );
        expect(controller.notice, 'Playback paused.');
        expect(controller.playback!.isPlaying, isFalse);

        await controller.togglePlayback();
        await _settle();
        play = backend.callsTo('/v1/me/player/play').last;
        expect(play.url.queryParameters['device_id'], 'phone-1');
        expect(play.body, isNull);
        expect(controller.notice, 'Playback is running on Spotify.');
        expect(controller.playback!.isPlaying, isTrue);

        await controller.skipNext();
        await _settle();
        expect(
          backend.callsTo('/v1/me/player/next', method: 'POST'),
          hasLength(1),
        );
        expect(controller.notice, 'Next track.');
        await controller.skipPrevious();
        await _settle();
        expect(
          backend.callsTo('/v1/me/player/previous', method: 'POST'),
          hasLength(1),
        );
        expect(controller.notice, 'Previous track.');

        await controller.transferTo(controller.devices[1]);
        await _settle();
        final transfer = backend.callsTo('/v1/me/player', method: 'PUT').last;
        expect(transfer.json, <String, dynamic>{
          'device_ids': <String>['pc-1'],
        });
        expect(controller.notice, 'Playback is now running on “Büro-PC”.');
        expect(controller.playback!.device!.name, 'Büro-PC');

        backend.playStatus = 404;
        await controller.pausePlayback();
        await _settle();
        expect(controller.noticeIsError, isTrue);
        expect(controller.notice, contains('No active Spotify device found'));
        expect(controller.commandBusy, isFalse);

        backend.playStatus = 403;
        await controller.skipNext();
        await _settle();
        expect(controller.notice, contains('Spotify rejected playback'));

        backend.playStatus = 204;
        await controller.refreshPlayback();
        await _settle();
        expect(controller.playback, isNotNull);
        expect(controller.notice, contains('Spotify rejected playback'));
      },
    );

    test(
      'starts Spotify from idle on an available device without opening the app',
      () async {
        backend.playingTrackId = null;
        backend.playbackDeviceId = null;
        await controller.connect(clientId: _validId);
        await _settle();
        expect(controller.isConnected, isTrue);
        expect(controller.playback, isNull);
        expect(controller.devices, hasLength(2));
        // The device menu marks the device that play will use.
        expect(controller.selectedDevice!.name, 'Handy');

        // The play button in the player bar starts playback on the first
        // device; nothing has to play in the Spotify app first.
        await controller.togglePlayback();
        await _settle();
        final play = backend.callsTo('/v1/me/player/play').single;
        expect(play.method, 'PUT');
        expect(play.url.queryParameters['device_id'], 'phone-1');
        expect(play.body, isNull);
        expect(controller.notice, 'Playback is running on Spotify.');
        expect(controller.noticeIsError, isFalse);
        expect(controller.playback!.isPlaying, isTrue);
        expect(controller.playback!.track!.title, 'Song A');
        expect(controller.playback!.device!.name, 'Handy');
        expect(controller.selectedDevice!.name, 'Handy');
      },
    );

    test('remembers the device picked while Spotify is idle', () async {
      backend.playingTrackId = null;
      backend.playbackDeviceId = null;
      await controller.connect(clientId: _validId);
      await _settle();
      expect(controller.playback, isNull);

      // There is nothing to move, so the device is only remembered.
      await controller.transferTo(controller.devices[1]);
      await _settle();
      expect(backend.callsTo('/v1/me/player', method: 'PUT'), isEmpty);
      expect(
        controller.notice,
        'Playback starts on “Büro-PC” when you press play.',
      );
      expect(controller.noticeIsError, isFalse);
      expect(controller.selectedDevice!.name, 'Büro-PC');

      await controller.togglePlayback();
      await _settle();
      final play = backend.callsTo('/v1/me/player/play').single;
      expect(play.url.queryParameters['device_id'], 'pc-1');
      expect(controller.playback!.isPlaying, isTrue);
      expect(controller.playback!.device!.name, 'Büro-PC');
      expect(controller.selectedDevice!.name, 'Büro-PC');
    });

    test('skips a stale Spotify device and starts on the next one', () async {
      backend.playingTrackId = null;
      backend.playbackDeviceId = null;
      backend.unavailableDevices = <String>['phone-1'];
      await controller.connect(clientId: _validId);
      await _settle();

      await controller.togglePlayback();
      await _settle();
      final plays = backend.callsTo('/v1/me/player/play');
      expect(
        plays.map((call) => call.url.queryParameters['device_id']),
        <String>['phone-1', 'pc-1'],
      );
      expect(controller.noticeIsError, isFalse);
      expect(controller.notice, 'Playback is running on Spotify.');
      expect(controller.playback!.isPlaying, isTrue);
      expect(controller.playback!.device!.name, 'Büro-PC');
    });

    test('reports when no Spotify device accepts the play command', () async {
      backend.playingTrackId = null;
      backend.playbackDeviceId = null;
      backend.unavailableDevices = <String>['phone-1', 'pc-1'];
      backend.unavailableStatus = 403;
      await controller.connect(clientId: _validId);
      await _settle();

      await controller.togglePlayback();
      await _settle();
      expect(backend.callsTo('/v1/me/player/play'), hasLength(2));
      expect(controller.commandBusy, isFalse);
      expect(controller.noticeIsError, isTrue);
      expect(
        controller.notice,
        contains('does not allow this command right now'),
      );
      expect(controller.playback, isNull);
    });

    test(
      'finds a Spotify device that appeared after MyCadence started',
      () async {
        backend.playingTrackId = null;
        backend.playbackDeviceId = null;
        backend.noDevices = true;
        await controller.connect(clientId: _validId);
        await _settle();
        expect(controller.devices, isEmpty);

        await controller.togglePlayback();
        await _settle();
        // Without a device list the command goes out without a device id and
        // Spotify answers that no device is active.
        var plays = backend.callsTo('/v1/me/player/play');
        expect(plays, hasLength(1));
        expect(
          plays.single.url.queryParameters.containsKey('device_id'),
          isFalse,
        );
        expect(controller.commandBusy, isFalse);
        expect(controller.noticeIsError, isTrue);
        expect(controller.notice, contains('No active Spotify device found'));
        expect(controller.playback, isNull);
        expect(controller.selectedDevice, isNull);

        // The user opens Spotify on the phone: the same button now starts it.
        backend.noDevices = false;
        await controller.togglePlayback();
        await _settle();
        plays = backend.callsTo('/v1/me/player/play');
        expect(plays, hasLength(2));
        expect(plays.last.url.queryParameters['device_id'], 'phone-1');
        expect(controller.noticeIsError, isFalse);
        expect(controller.playback!.isPlaying, isTrue);
        expect(controller.playback!.device!.name, 'Handy');
      },
    );

    test(
      'plays on the active device when the device list is unavailable',
      () async {
        backend.playingTrackId = null;
        backend.devicesStatus = 500;
        await controller.connect(clientId: _validId);
        await _settle();
        expect(controller.playback, isNull);
        expect(controller.devices, isEmpty);

        // The device list fails, but play still reaches the active device
        // ('phone-1' is active on Spotify's side).
        await controller.togglePlayback();
        await _settle();
        final play = backend.callsTo('/v1/me/player/play').single;
        expect(play.url.queryParameters.containsKey('device_id'), isFalse);
        expect(play.body, isNull);
        expect(controller.notice, 'Playback is running on Spotify.');
        expect(controller.noticeIsError, isFalse);
        expect(controller.playback!.isPlaying, isTrue);
        expect(controller.playback!.device!.name, 'Handy');
      },
    );

    test(
      'seeks, changes shuffle and repeat and extrapolates the position',
      () async {
        await controller.connect(clientId: _validId);
        await _settle();
        expect(controller.playback!.progress, const Duration(seconds: 42));
        expect(controller.playback!.shuffle, isFalse);
        expect(controller.playback!.repeatMode, 'off');

        // While Spotify plays, the position moves on between the polls.
        final now = DateTime.now();
        expect(
          controller
              .playbackPositionAt(now.add(const Duration(seconds: 10)))
              .inMilliseconds,
          inInclusiveRange(52000, 54500),
        );
        // It never runs past the end of the track.
        expect(
          controller.playbackPositionAt(now.add(const Duration(minutes: 9))),
          const Duration(minutes: 3),
        );

        await controller.seekPlayback(const Duration(seconds: 75));
        await _settle();
        final seek = backend.callsTo('/v1/me/player/seek').single;
        expect(seek.method, 'PUT');
        expect(seek.url.queryParameters['position_ms'], '75000');
        expect(controller.notice, 'Position changed.');
        expect(controller.noticeIsError, isFalse);
        expect(controller.playback!.progress, const Duration(seconds: 75));

        await controller.toggleShuffle();
        await _settle();
        expect(
          backend.callsTo('/v1/me/player/shuffle').single.url.queryParameters,
          <String, String>{'state': 'true'},
        );
        expect(controller.notice, 'Shuffle on.');
        expect(controller.playback!.shuffle, isTrue);
        await controller.toggleShuffle();
        await _settle();
        expect(
          backend.callsTo('/v1/me/player/shuffle').last.url.queryParameters,
          <String, String>{'state': 'false'},
        );
        expect(controller.notice, 'Shuffle off.');
        expect(controller.playback!.shuffle, isFalse);

        await controller.cycleRepeat();
        await _settle();
        expect(
          backend.callsTo('/v1/me/player/repeat').single.url.queryParameters,
          <String, String>{'state': 'context'},
        );
        expect(controller.notice, 'Repeat all.');
        expect(controller.playback!.repeatMode, 'context');
        await controller.cycleRepeat();
        await _settle();
        expect(
          backend.callsTo('/v1/me/player/repeat').last.url.queryParameters,
          <String, String>{'state': 'track'},
        );
        expect(controller.notice, 'Repeat one track.');
        expect(controller.playback!.repeatMode, 'track');
        await controller.cycleRepeat();
        await _settle();
        expect(
          backend.callsTo('/v1/me/player/repeat').last.url.queryParameters,
          <String, String>{'state': 'off'},
        );
        expect(controller.notice, 'Repeat off.');
        expect(controller.playback!.repeatMode, 'off');

        // A paused track keeps the exact position.
        backend.isPlaying = false;
        await controller.refreshPlayback();
        await _settle();
        final pausedAt = DateTime.now();
        expect(
          controller.playbackPositionAt(
            pausedAt.add(const Duration(seconds: 30)),
          ),
          const Duration(seconds: 75),
        );
        expect(
          controller.playbackPositionAt(pausedAt),
          const Duration(seconds: 75),
        );

        // Rejected commands are reported like the other player commands.
        backend.playStatus = 404;
        await controller.seekPlayback(const Duration(seconds: 10));
        await _settle();
        expect(controller.noticeIsError, isTrue);
        expect(controller.notice, contains('No active Spotify device found'));
        backend.playStatus = 204;
      },
    );

    test('changes the Spotify device volume and reports limits', () async {
      await controller.connect(clientId: _validId);
      await _settle();
      expect(controller.canSetVolume, isTrue);
      expect(controller.volumePercent, 70);

      await controller.setPlaybackVolume(55);
      await _settle();
      final call = backend.callsTo('/v1/me/player/volume').single;
      expect(call.method, 'PUT');
      expect(call.url.queryParameters, <String, String>{
        'volume_percent': '55',
      });
      expect(controller.volumePercent, 55);
      expect(controller.playback!.device!.volumePercent, 55);
      expect(controller.notice, 'Volume set to 55%.');
      expect(controller.noticeIsError, isFalse);

      // Values outside Spotify's range are clamped.
      await controller.setPlaybackVolume(140);
      await _settle();
      expect(
        backend.callsTo('/v1/me/player/volume').last.url.queryParameters,
        <String, String>{'volume_percent': '100'},
      );
      expect(controller.volumePercent, 100);

      // Switching to another device shows that device's volume.
      await controller.transferTo(
        controller.devices.firstWhere((device) => device.id == 'pc-1'),
      );
      await _settle();
      expect(controller.volumePercent, 45);

      // A device that does not support volume control hides the option.
      backend.supportsVolume = false;
      await controller.refreshPlayback();
      await _settle();
      expect(controller.canSetVolume, isFalse);

      // Rejected commands keep the last real value.
      backend.supportsVolume = true;
      await controller.refreshPlayback();
      await _settle();
      expect(controller.canSetVolume, isTrue);
      expect(controller.volumePercent, 45);
      backend.playStatus = 403;
      backend.playErrorReason = 'RESTRICTION_VIOLATED';
      await controller.setPlaybackVolume(20);
      await _settle();
      expect(controller.volumePercent, 45);
      expect(controller.noticeIsError, isTrue);
      expect(controller.notice, contains('does not allow this command'));
    });

    test(
      'serializes rapid Spotify volume changes and keeps the newest',
      () async {
        await controller.connect(clientId: _validId);
        await _settle();
        final gate = Completer<void>();
        backend.volumeGate = gate;

        // The first request is held open; two more values arrive meanwhile.
        final first = controller.setPlaybackVolume(40);
        await _settle();
        expect(controller.volumePercent, 40);
        expect(backend.callsTo('/v1/me/player/volume'), hasLength(1));
        final second = controller.setPlaybackVolume(60);
        final third = controller.setPlaybackVolume(80);
        await _settle();
        expect(controller.volumePercent, 80);
        expect(backend.callsTo('/v1/me/player/volume'), hasLength(1));

        gate.complete();
        await Future.wait(<Future<void>>[first, second, third]);
        await _settle();
        final calls = backend.callsTo('/v1/me/player/volume');
        expect(calls, hasLength(2));
        expect(
          calls
              .map((call) => call.url.queryParameters['volume_percent'])
              .toList(),
          <String>['40', '80'],
        );
        expect(backend.volumes['phone-1'], 80);
        expect(controller.volumePercent, 80);
        expect(controller.playback!.device!.volumePercent, 80);
        expect(controller.notice, 'Volume set to 80%.');
        expect(controller.noticeIsError, isFalse);

        // A poll that started before the change still reports the old value:
        // the slider keeps the new value until Spotify confirms it.
        backend
          ..staleVolumePercent = 80
          ..staleVolumeResponses = 1;
        await controller.setPlaybackVolume(30);
        await _settle();
        expect(controller.volumePercent, 30);
        expect(controller.playback!.device!.volumePercent, 80);
        await controller.refreshPlayback();
        await _settle();
        expect(controller.volumePercent, 30);
        expect(controller.playback!.device!.volumePercent, 30);
      },
    );

    test(
      'playlist detail handles 403 and pagination; lists load more pages',
      () async {
        backend.playlistsNext = true;
        backend.playlistItemsNext = true;
        backend.likedNext = true;
        await controller.connect(clientId: _validId);
        await _settle();
        expect(controller.playlists, hasLength(2));
        expect(controller.playlistsHasMore, isTrue);
        expect(controller.likedTracks, hasLength(1));
        expect(controller.likedHasMore, isTrue);

        await controller.loadMorePlaylists();
        await _settle();
        expect(controller.playlists, hasLength(3));
        expect(controller.playlistsHasMore, isFalse);
        expect(
          backend
              .callsTo('/v1/me/playlists')
              .last
              .url
              .queryParameters['offset'],
          '2',
        );

        await controller.loadMoreLiked();
        await _settle();
        expect(controller.likedTracks.map((track) => track.title), <String>[
          'Herzlied',
          'Zweites Herz',
        ]);
        expect(controller.likedHasMore, isFalse);

        await controller.openPlaylist(controller.playlists[1]);
        await _settle();
        expect(controller.playlistTracks.single.title, 'Fokuslied');
        expect(controller.playlistHasMore, isFalse);

        await controller.openPlaylist(controller.playlists.first);
        await _settle();
        expect(controller.playlistTracks, hasLength(2));
        expect(controller.playlistHasMore, isTrue);
        await controller.loadMorePlaylistTracks();
        await _settle();
        expect(controller.playlistTracks.map((track) => track.title), <String>[
          'Song A',
          'Song B',
          'Song C',
        ]);
        expect(controller.playlistHasMore, isFalse);
        expect(controller.playlistError, isNull);
        // The first page held two playable tracks plus two skipped entries.
        expect(
          backend
              .callsTo('/v1/playlists/pl-own/items')
              .last
              .url
              .queryParameters['offset'],
          '4',
        );

        await controller.openPlaylist(controller.playlists[2]);
        await _settle();
        expect(controller.selectedPlaylist!.name, 'Gesperrt');
        expect(controller.playlistTracks, isEmpty);
        expect(
          controller.playlistError,
          contains('does not allow reading this playlist'),
        );
        expect(controller.playlistLoading, isFalse);
        await controller.retryPlaylist();
        await _settle();
        expect(
          controller.playlistError,
          contains('does not allow reading this playlist'),
        );

        controller.closePlaylist();
        expect(controller.selectedPlaylist, isNull);
        expect(controller.playlistOpen, isFalse);
        expect(controller.playlistTracks, isEmpty);
      },
    );

    test('search paginates, clears and reports errors', () async {
      await controller.connect(clientId: _validId);
      await _settle();
      backend.searchNext = true;
      await controller.search('  adele  ');
      await _settle();
      expect(controller.searchQuery, 'adele');
      expect(controller.hasSearched, isTrue);
      expect(controller.searching, isFalse);
      expect(controller.searchResults.single.title, 'Suchergebnis');
      expect(controller.searchHasMore, isTrue);
      expect(
        backend.callsTo('/v1/search').last.url.queryParameters['limit'],
        '10',
      );

      await controller.loadMoreSearch();
      await _settle();
      expect(controller.searchResults.map((track) => track.title), <String>[
        'Suchergebnis',
        'Zweiter Treffer',
      ]);
      expect(controller.searchHasMore, isFalse);
      expect(
        backend.callsTo('/v1/search').last.url.queryParameters['offset'],
        '1',
      );

      await controller.search('');
      expect(controller.searchQuery, 'adele');

      backend.searchNext = false;
      await controller.search('leer');
      await _settle();
      expect(controller.searchResults, isEmpty);
      expect(controller.hasSearched, isTrue);
      expect(controller.searchError, isNull);

      controller.clearSearch();
      expect(controller.searchQuery, isEmpty);
      expect(controller.hasSearched, isFalse);
      expect(controller.searchResults, isEmpty);

      backend.searchStatus = 500;
      await controller.search('adele');
      await _settle();
      expect(controller.searchError, contains('(error 500)'));
      expect(controller.searchResults, isEmpty);
      expect(controller.searching, isFalse);

      backend.searchStatus = 200;
      await controller.retrySearch();
      await _settle();
      expect(controller.searchError, isNull);
      expect(controller.searchResults.single.title, 'Suchergebnis');
    });
  });

  group('SpotifyScreen', () {
    testWidgets(
      'shows setup steps, copies the redirect URI and validates input',
      (tester) async {
        final backend = _FakeBackend();
        final auth = _FakeAuthenticator();
        final controller = _controller(backend, authenticator: auth);
        String? copiedText;
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(SystemChannels.platform, (
          call,
        ) async {
          if (call.method == 'Clipboard.setData') {
            final args = call.arguments;
            if (args is Map) copiedText = args['text']?.toString();
          }
          return null;
        });
        addTearDown(
          () =>
              messenger.setMockMethodCallHandler(SystemChannels.platform, null),
        );
        await controller.initialize();
        await _pump(tester, controller);

        expect(find.text('Connect Spotify'), findsOneWidget);
        expect(
          find.textContaining('developer.spotify.com/dashboard'),
          findsOneWidget,
        );
        expect(find.textContaining('127.0.0.1:43827/callback'), findsOneWidget);
        expect(
          find.byKey(const Key('spotify-client-id-field')),
          findsOneWidget,
        );

        await _reveal(
          tester,
          find.byKey(const Key('spotify-copy-redirect-button')),
        );
        await tester.tap(find.byKey(const Key('spotify-copy-redirect-button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(copiedText, kSpotifyRedirectUri);
        expect(find.text('Redirect URI copied.'), findsOneWidget);

        await _reveal(tester, find.byKey(const Key('spotify-connect-button')));
        await tester.enterText(
          find.byKey(const Key('spotify-client-id-field')),
          'abc',
        );
        await tester.tap(find.byKey(const Key('spotify-connect-button')));
        await _settleUi(tester);
        expect(find.textContaining('32 hex characters'), findsWidgets);
        expect(auth.calls, 0);
        expect(controller.error, contains('32 hex characters'));

        await _unmount(tester, controller);
      },
    );

    testWidgets(
      'connects through the form, shows the account and disconnects',
      (tester) async {
        final backend = _FakeBackend();
        final auth = _FakeAuthenticator();
        final controller = _controller(backend, authenticator: auth);
        await controller.initialize();
        await _pump(tester, controller);

        await _reveal(tester, find.byKey(const Key('spotify-client-id-field')));
        await tester.enterText(
          find.byKey(const Key('spotify-client-id-field')),
          _validId,
        );
        await tester.tap(find.byKey(const Key('spotify-connect-button')));
        await _settleUi(tester);

        expect(auth.calls, 1);
        expect(find.text('Connected as Mara'), findsOneWidget);
        expect(find.text('Spotify Premium'), findsOneWidget);
        expect(find.text('PLAYING ON SPOTIFY'), findsOneWidget);
        expect(find.text('Song A'), findsOneWidget);
        expect(find.text('Handy · active'), findsOneWidget);
        expect(find.byKey(const Key('spotify-tab-playlists')), findsOneWidget);

        await _scrollToTop(tester);
        await tester.tap(find.byKey(const Key('spotify-disconnect-button')));
        await _settleUi(tester);
        expect(controller.isConnected, isFalse);
        expect(find.text('Connect with Spotify'), findsWidgets);
        expect(find.byKey(const Key('spotify-forget-button')), findsOneWidget);
        expect(find.textContaining('127.0.0.1:43827/callback'), findsNothing);

        // The connect card shows the saved Client ID in its field.
        expect(
          tester
              .widget<TextField>(
                find.byKey(const Key('spotify-client-id-field')),
              )
              .controller!
              .text,
          _validId,
        );

        await _reveal(tester, find.byKey(const Key('spotify-forget-button')));
        await tester.tap(find.byKey(const Key('spotify-forget-button')));
        await _settleUi(tester);
        expect(controller.isConfigured, isFalse);
        expect(find.text('Connect Spotify'), findsOneWidget);
        expect(
          tester
              .widget<TextField>(
                find.byKey(const Key('spotify-client-id-field')),
              )
              .controller!
              .text,
          isEmpty,
        );

        await _unmount(tester, controller);
      },
    );

    testWidgets('opens a playlist, searches in MyCadence and plays a track', (
      tester,
    ) async {
      final backend = _FakeBackend();
      final controller = _controller(backend);
      await controller.initialize();
      await controller.connect(clientId: _validId);
      await _settle();
      const tileA = Key('spotify-track-spotify:track:track-1');
      const tileB = Key('spotify-track-spotify:track:track-2');
      final search = await _pump(tester, controller);
      expect(find.text('Connected as Mara'), findsOneWidget);

      await _reveal(tester, find.text('Meine Liste'));
      await tester.tap(find.text('Meine Liste'));
      await _settleUi(tester);
      expect(find.byKey(const Key('spotify-back-button')), findsOneWidget);
      expect(find.text('Play on Spotify'), findsOneWidget);
      expect(controller.selectedPlaylist!.name, 'Meine Liste');

      await _reveal(tester, find.byKey(tileA));
      await tester.tap(
        find.descendant(
          of: find.byKey(tileA),
          matching: find.byTooltip('Search in MyCadence'),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(search.query, 'Song A Artist A');
      expect(
        find.text('MyCadence searches for “Song A Artist A”.'),
        findsOneWidget,
      );

      await _reveal(tester, find.byKey(tileB));
      await tester.tap(
        find.descendant(of: find.byKey(tileB), matching: find.text('Song B')),
      );
      await _settleUi(tester);
      final play = backend.callsTo('/v1/me/player/play').last;
      expect(play.json, <String, dynamic>{
        'uris': <String>['spotify:track:track-2', 'spotify:track:track-3'],
      });
      expect(play.url.queryParameters['device_id'], 'phone-1');
      expect(controller.playback!.track!.title, 'Song B');
      expect(controller.noticeIsError, isFalse);
      expect(
        controller.notice,
        '“Song B” and the following tracks are playing on Spotify.',
      );

      await _scrollToTop(tester);
      expect(find.text('PLAYING ON SPOTIFY'), findsOneWidget);
      expect(find.text('Song B'), findsOneWidget);
      await tester.tap(find.byKey(const Key('spotify-next-button')));
      await _settleUi(tester);
      expect(
        backend.callsTo('/v1/me/player/next', method: 'POST'),
        hasLength(1),
      );
      expect(find.text('Next track.'), findsOneWidget);

      await _reveal(tester, find.byKey(const Key('spotify-back-button')));
      await tester.tap(find.byKey(const Key('spotify-back-button')));
      await _settleUi(tester);
      expect(controller.selectedPlaylist, isNull);
      expect(find.byKey(const Key('spotify-tab-playlists')), findsOneWidget);

      await _unmount(tester, controller);
    });

    testWidgets('switches between favourites and search tabs', (tester) async {
      final backend = _FakeBackend();
      final controller = _controller(backend);
      await controller.initialize();
      await controller.connect(clientId: _validId);
      await _settle();
      final search = await _pump(tester, controller);

      await _reveal(tester, find.byKey(const Key('spotify-tab-liked')));
      await tester.tap(find.byKey(const Key('spotify-tab-liked')));
      await _settleUi(tester);
      await _reveal(tester, find.text('Herzlied'));
      expect(find.text('Your favorites'), findsOneWidget);
      expect(find.text('Herzlied'), findsOneWidget);

      await _scrollToTop(tester);
      await _reveal(tester, find.byKey(const Key('spotify-tab-search')));
      await tester.tap(find.byKey(const Key('spotify-tab-search')));
      await _settleUi(tester);
      expect(find.text('Search Spotify for tracks'), findsOneWidget);

      await _reveal(tester, find.byKey(const Key('spotify-search-field')));
      await tester.enterText(
        find.byKey(const Key('spotify-search-field')),
        'adele',
      );
      await tester.pump();
      await tester.tap(find.widgetWithText(PillButton, 'Search'));
      await _settleUi(tester);
      expect(backend.callsTo('/v1/search'), hasLength(1));
      expect(
        backend.callsTo('/v1/search').last.url.queryParameters['q'],
        'adele',
      );
      await _reveal(tester, find.text('Suchergebnis'));
      expect(find.text('Suchergebnis'), findsOneWidget);

      await tester.tap(find.byTooltip('Search in MyCadence').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(search.query, 'Suchergebnis Suchkünstler');

      await _reveal(tester, find.byTooltip('Clear search'));
      await tester.tap(find.byTooltip('Clear search'));
      await _settleUi(tester);
      expect(controller.searchQuery, isEmpty);
      expect(controller.hasSearched, isFalse);
      expect(find.text('Search Spotify for tracks'), findsOneWidget);

      await _unmount(tester, controller);
    });

    testWidgets('free accounts see the Premium note and cannot play tracks', (
      tester,
    ) async {
      final backend = _FakeBackend()..product = 'free';
      final controller = _controller(backend);
      await controller.initialize();
      await controller.connect(clientId: _validId);
      await _settle();
      await _pump(tester, controller);

      expect(find.textContaining('Spotify Free'), findsWidgets);
      expect(find.text('Spotify Free'), findsOneWidget);
      expect(find.text('PLAYING ON SPOTIFY'), findsOneWidget);

      await _reveal(tester, find.text('Meine Liste'));
      await tester.tap(find.text('Meine Liste'));
      await _settleUi(tester);
      const tileA = Key('spotify-track-spotify:track:track-1');
      await _reveal(tester, find.byKey(tileA));
      await tester.tap(
        find.descendant(of: find.byKey(tileA), matching: find.text('Song A')),
      );
      await _settleUi(tester);

      expect(backend.callsTo('/v1/me/player/play'), isEmpty);
      expect(controller.noticeIsError, isTrue);
      expect(controller.notice, contains('Spotify Premium'));
      await _scrollToTop(tester);
      expect(find.textContaining('requires Spotify Premium'), findsWidgets);

      await _unmount(tester, controller);
    });

    testWidgets(
      'accounts without a plan field see no Free note and can play tracks',
      (tester) async {
        final backend = _FakeBackend()..product = null;
        final controller = _controller(backend);
        await controller.initialize();
        await controller.connect(clientId: _validId);
        await _settle();
        await _pump(tester, controller);

        expect(find.text('Spotify Free'), findsNothing);
        expect(find.text('Spotify Premium'), findsNothing);
        expect(find.textContaining('requires Spotify Premium'), findsNothing);
        expect(
          find.text('Playback controllable on your devices'),
          findsOneWidget,
        );
        expect(find.text('PLAYING ON SPOTIFY'), findsOneWidget);

        await _reveal(tester, find.text('Meine Liste'));
        await tester.tap(find.text('Meine Liste'));
        await _settleUi(tester);
        const tileA = Key('spotify-track-spotify:track:track-1');
        await _reveal(tester, find.byKey(tileA));
        await tester.tap(
          find.descendant(of: find.byKey(tileA), matching: find.text('Song A')),
        );
        await _settleUi(tester);

        expect(backend.callsTo('/v1/me/player/play'), hasLength(1));
        expect(controller.noticeIsError, isFalse);
        expect(
          controller.notice,
          '“Song A” and the following tracks are playing on Spotify.',
        );
        await _scrollToTop(tester);
        expect(find.textContaining('Spotify Premium'), findsNothing);

        // A real rejection by Spotify shows the notice and the Free badge,
        // and no second Free banner with the same message.
        backend.playStatus = 403;
        backend.playErrorReason = 'PREMIUM_REQUIRED';
        const tileB = Key('spotify-track-spotify:track:track-2');
        await _reveal(tester, find.byKey(tileB));
        await tester.tap(
          find.descendant(of: find.byKey(tileB), matching: find.text('Song B')),
        );
        await _settleUi(tester);
        expect(controller.premiumRequired, isTrue);
        expect(controller.freePlan, isTrue);
        await _scrollToTop(tester);
        expect(
          find.textContaining('Spotify Free: you can view playlists'),
          findsNothing,
        );
        expect(
          find.textContaining(
            'requires Spotify Premium on your Spotify account',
          ),
          findsOneWidget,
        );
        expect(find.text('Spotify Free'), findsOneWidget);

        await _unmount(tester, controller);
      },
    );

    testWidgets('starts playback from the idle card on the available device', (
      tester,
    ) async {
      final backend = _FakeBackend()
        ..playingTrackId = null
        ..playbackDeviceId = null;
      final controller = _controller(backend);
      await controller.initialize();
      await controller.connect(clientId: _validId);
      await _settle();
      await _pump(tester, controller);

      expect(find.text('Nothing is playing on Spotify'), findsOneWidget);
      expect(
        find.textContaining('Press play to start Spotify on your device'),
        findsOneWidget,
      );
      expect(find.text('Handy · active'), findsNothing);
      expect(find.byKey(const Key('spotify-toggle-button')), findsOneWidget);

      await tester.tap(find.byKey(const Key('spotify-toggle-button')));
      await _settleUi(tester);
      final play = backend.callsTo('/v1/me/player/play').single;
      expect(play.url.queryParameters['device_id'], 'phone-1');
      expect(controller.noticeIsError, isFalse);
      expect(find.text('PLAYING ON SPOTIFY'), findsOneWidget);
      expect(find.text('Song A'), findsOneWidget);
      expect(find.text('Handy · active'), findsOneWidget);

      await _unmount(tester, controller);
    });

    testWidgets('now playing card adjusts the Spotify device volume', (
      tester,
    ) async {
      final backend = _FakeBackend();
      final controller = _controller(backend);
      await controller.initialize();
      await controller.connect(clientId: _validId);
      await _settle();
      await _pump(tester, controller);

      final volume = find.byKey(const Key('spotify-card-volume'));
      expect(volume, findsOneWidget);
      expect(find.text('70%'), findsOneWidget);
      final sliderFinder = find.descendant(
        of: volume,
        matching: find.byType(Slider),
      );
      tester.widget<Slider>(sliderFinder).onChanged!(0.25);
      await tester.pump();
      expect(find.text('25%'), findsOneWidget);
      expect(backend.callsTo('/v1/me/player/volume'), isEmpty);

      tester.widget<Slider>(sliderFinder).onChangeEnd!(0.25);
      await _settleUi(tester);
      final call = backend.callsTo('/v1/me/player/volume').single;
      expect(call.method, 'PUT');
      expect(call.url.queryParameters, <String, String>{
        'volume_percent': '25',
      });
      expect(controller.volumePercent, 25);
      expect(find.text('25%'), findsOneWidget);

      // A refresh from Spotify keeps the new value.
      await controller.refreshPlayback();
      await _settleUi(tester);
      expect(find.text('25%'), findsOneWidget);

      // A device that cannot set its volume shows a hint instead.
      backend.supportsVolume = false;
      await controller.refreshPlayback();
      await _settleUi(tester);
      expect(find.byKey(const Key('spotify-card-volume')), findsNothing);
      expect(
        find.text('The volume cannot be changed on this Spotify device.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await _unmount(tester, controller);
    });

    testWidgets('the now playing card opens the full-screen now playing view', (
      tester,
    ) async {
      final backend = _FakeBackend();
      final controller = _controller(backend);
      await controller.initialize();
      await controller.connect(clientId: _validId);
      await _settle();
      await _pump(tester, controller);

      expect(find.text('PLAYING ON SPOTIFY'), findsOneWidget);
      expect(find.byTooltip('Open now playing'), findsOneWidget);
      await tester.tap(find.byTooltip('Open now playing'));
      await _settleUi(tester);
      expect(tester.takeException(), isNull);
      final fullscreen = find.byType(NowPlayingView);
      expect(fullscreen, findsOneWidget);
      expect(
        find.descendant(of: fullscreen, matching: find.text('Song A')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: fullscreen, matching: find.text('Artist A')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('spotify-now-playing-toggle')),
        findsOneWidget,
      );

      // The close button returns to the Spotify page.
      await tester.tap(find.text('Close'));
      await _settleUi(tester);
      expect(find.byType(NowPlayingView), findsNothing);
      expect(find.text('PLAYING ON SPOTIFY'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await _unmount(tester, controller);
    });

    testWidgets('shows the waiting state and cancels the login', (
      tester,
    ) async {
      final backend = _FakeBackend();
      final auth = _FakeAuthenticator();
      final controller = _controller(backend, authenticator: auth);
      await controller.initialize();
      await controller.saveClientId(_validId);
      auth.pending = Completer<SpotifyAuthResult>();
      await _pump(tester, controller);

      await _reveal(tester, find.byKey(const Key('spotify-connect-button')));
      await tester.tap(find.byKey(const Key('spotify-connect-button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Waiting for sign-in in the browser…'), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);
      expect(controller.authorizing, isTrue);

      await tester.tap(find.text('Cancel'));
      await _settleUi(tester);
      expect(auth.cancelled, isTrue);
      expect(controller.authorizing, isFalse);
      expect(controller.isConnected, isFalse);
      expect(find.textContaining('cancelled'), findsOneWidget);
      expect(find.text('Connect with Spotify'), findsWidgets);

      await _unmount(tester, controller);
    });
  });
}
