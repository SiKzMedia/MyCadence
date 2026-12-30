import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mycadence/core/l10n.dart';
import 'package:mycadence/models/track.dart';
import 'package:mycadence/services/app_storage.dart';
import 'package:mycadence/services/lastfm_service.dart';
import 'package:mycadence/state/lastfm_controller.dart';
import 'package:mycadence/state/player_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_playback_engine.dart';

class _FakeHttp {
  final List<Map<String, String>> calls = <Map<String, String>>[];
  Object? Function(Map<String, String> form)? respond;

  /// When set, requests wait for this before they answer.
  Future<void>? gate;

  Future<String> call(Uri url, Map<String, String> form) async {
    calls.add(Map<String, String>.of(form));
    final waiting = gate;
    if (waiting != null) await waiting;
    final result = respond == null
        ? <String, dynamic>{'ok': true}
        : respond!(form);
    if (result is Exception) throw result;
    return jsonEncode(result);
  }

  Map<String, String>? lastCall(String method) {
    for (final call in calls.reversed) {
      if (call['method'] == method) return call;
    }
    return null;
  }

  int count(String method) =>
      calls.where((call) => call['method'] == method).length;
}

Map<String, dynamic> _okScrobbles(Map<String, String> form) {
  final count = form.keys.where((key) => key.startsWith('track[')).length;
  return <String, dynamic>{
    'scrobbles': <String, dynamic>{
      '@attr': <String, dynamic>{'accepted': count, 'ignored': 0},
    },
  };
}

Track _track(String title, {Duration duration = const Duration(minutes: 10)}) {
  return Track(
    path: 'C:/Musik/$title.mp3',
    title: title,
    artist: 'Ada',
    albumTag: 'Album',
    albumArtistTag: 'Ada',
    coverPath: null,
    duration: duration,
    year: 2024,
    trackNumber: null,
    discNumber: null,
    genre: null,
    sizeBytes: 1024,
    modifiedAt: DateTime(2024, 1, 1),
    rootFolder: 'C:/Musik',
  );
}

/// Checks that `api_sig` in [form] is the correct signature of the call.
void _expectValidSignature(
  Map<String, String> form, {
  String secret = 'secret',
}) {
  final unsigned = Map<String, String>.of(form)..remove('api_sig');
  expect(form['api_sig'], lastfmSignature(unsigned, secret));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('lastfmSignature', () {
    test('hashes sorted key/value pairs plus the secret with MD5', () {
      final params = <String, String>{
        'method': 'auth.getToken',
        'api_key': 'abc',
        'format': 'json',
        'empty': '',
      };
      // api_keyabc + methodauth.getToken + secret
      final expected = md5
          .convert(
            utf8.encode(
              'api_keyabc'
              'methodauth.getToken'
              'secret',
            ),
          )
          .toString();
      expect(lastfmSignature(params, 'secret'), expected);
    });

    test('ignores format, callback, api_sig and empty values', () {
      final a = lastfmSignature(<String, String>{
        'method': 'x',
        'api_key': 'k',
      }, 's');
      final b = lastfmSignature(<String, String>{
        'api_sig': 'old',
        'callback': 'cb',
        'format': 'json',
        'api_key': 'k',
        'empty': '',
        'method': 'x',
      }, 's');
      expect(a, b);
    });
  });

  group('scrobbleThreshold', () {
    test('follows the Last.fm rule', () {
      expect(scrobbleThreshold(const Duration(seconds: 29)), isNull);
      expect(
        scrobbleThreshold(const Duration(seconds: 30)),
        const Duration(seconds: 15),
      );
      expect(
        scrobbleThreshold(const Duration(seconds: 200)),
        const Duration(seconds: 100),
      );
      expect(
        scrobbleThreshold(const Duration(minutes: 10)),
        const Duration(minutes: 4),
      );
    });
  });

  group('LastfmService', () {
    test('signs requests and parses token, session and scrobbles', () async {
      final http = _FakeHttp();
      final service = LastfmService(http: http.call);
      http.respond = (form) {
        switch (form['method']) {
          case 'auth.getToken':
            return <String, dynamic>{'token': 'tok1'};
          case 'auth.getSession':
            return <String, dynamic>{
              'session': <String, dynamic>{'name': 'ada', 'key': 'sk1'},
            };
          case 'track.updateNowPlaying':
            return <String, dynamic>{'nowplaying': <String, dynamic>{}};
          default:
            return _okScrobbles(form);
        }
      };

      final token = await service.getToken(apiKey: 'key', apiSecret: 'secret');
      expect(token, 'tok1');
      final tokenCall = http.lastCall('auth.getToken')!;
      expect(tokenCall['api_key'], 'key');
      expect(tokenCall['format'], 'json');
      _expectValidSignature(tokenCall);

      final auth = service.authUri(apiKey: 'key', token: 'tok1');
      expect(
        auth.toString(),
        'https://www.last.fm/api/auth/?api_key=key&token=tok1',
      );

      final session = await service.getSession(
        apiKey: 'key',
        apiSecret: 'secret',
        token: 'tok1',
      );
      expect(session.key, 'sk1');
      expect(session.username, 'ada');
      _expectValidSignature(http.lastCall('auth.getSession')!);

      await service.updateNowPlaying(
        apiKey: 'key',
        apiSecret: 'secret',
        sessionKey: 'sk1',
        artist: 'Ada',
        track: 'Lied',
        album: 'Album',
        duration: const Duration(minutes: 3),
      );
      final nowPlaying = http.lastCall('track.updateNowPlaying')!;
      expect(nowPlaying['sk'], 'sk1');
      expect(nowPlaying['artist'], 'Ada');
      expect(nowPlaying['track'], 'Lied');
      expect(nowPlaying['album'], 'Album');
      expect(nowPlaying['duration'], '180');
      _expectValidSignature(nowPlaying);

      final accepted = await service.scrobble(
        apiKey: 'key',
        apiSecret: 'secret',
        sessionKey: 'sk1',
        entries: <ScrobbleEntry>[
          ScrobbleEntry(
            artist: 'Ada',
            track: 'Eins',
            timestamp: DateTime.utc(2025, 1, 2, 3, 4, 5),
            album: 'Album',
            duration: const Duration(minutes: 3),
          ),
          ScrobbleEntry(
            artist: 'Bora',
            track: 'Zwei',
            timestamp: DateTime.utc(2025, 1, 2, 3, 8, 0),
          ),
        ],
      );
      expect(accepted, 2);
      final scrobble = http.lastCall('track.scrobble')!;
      expect(scrobble['sk'], 'sk1');
      expect(scrobble['artist[0]'], 'Ada');
      expect(scrobble['track[0]'], 'Eins');
      expect(scrobble['album[0]'], 'Album');
      expect(scrobble['duration[0]'], '180');
      expect(
        scrobble['timestamp[0]'],
        '${DateTime.utc(2025, 1, 2, 3, 4, 5).millisecondsSinceEpoch ~/ 1000}',
      );
      expect(scrobble['artist[1]'], 'Bora');
      expect(scrobble['track[1]'], 'Zwei');
      expect(scrobble.containsKey('album[1]'), isFalse);
      _expectValidSignature(scrobble);
    });

    test('maps API errors to localized messages', () async {
      final http = _FakeHttp();
      final service = LastfmService(http: http.call);
      Object sessionError(Map<String, String> form) => <String, dynamic>{
        'error': 9,
        'message': 'Invalid session key - Please re-authenticate',
      };
      Object authError(Map<String, String> form) => <String, dynamic>{
        'error': 4,
        'message': 'Invalid authentication',
      };

      // English is the default language.
      http.respond = sessionError;
      try {
        await service.getToken(apiKey: 'key', apiSecret: 'secret');
        fail('expected LastfmException');
      } on LastfmException catch (error) {
        expect(error.code, 9);
        expect(error.isSessionInvalid, isTrue);
        expect(
          error.message,
          'The Last.fm session has expired. Connect MyCadence again.',
        );
      }

      http.respond = authError;
      try {
        await service.getToken(apiKey: 'key', apiSecret: 'secret');
        fail('expected LastfmException');
      } on LastfmException catch (error) {
        expect(error.isSessionInvalid, isFalse);
        expect(error.message, 'The API key or the secret is wrong.');
      }

      // The same errors come back in German after switching the language.
      L10n.language = AppLanguage.de;
      addTearDown(() => L10n.language = AppLanguage.en);

      http.respond = sessionError;
      try {
        await service.getToken(apiKey: 'key', apiSecret: 'secret');
        fail('expected LastfmException');
      } on LastfmException catch (error) {
        expect(error.message, contains('abgelaufen'));
      }

      http.respond = authError;
      try {
        await service.getToken(apiKey: 'key', apiSecret: 'secret');
        fail('expected LastfmException');
      } on LastfmException catch (error) {
        expect(error.message, contains('API-Schlüssel'));
      }
    });

    test('turns network failures into a spoken error', () async {
      final http = _FakeHttp();
      final service = LastfmService(http: http.call);
      http.respond = (form) => const LastfmException('offline');
      await expectLater(
        service.getToken(apiKey: 'key', apiSecret: 'secret'),
        throwsA(isA<LastfmException>()),
      );
    });
  });

  group('LastfmController', () {
    late _FakeHttp http;
    late LastfmService service;
    late AppStorage storage;
    late List<Uri> opened;
    late bool openSucceeds;

    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      http = _FakeHttp();
      service = LastfmService(http: http.call);
      storage = AppStorage();
      opened = <Uri>[];
      openSucceeds = true;
      http.respond = (form) {
        switch (form['method']) {
          case 'auth.getToken':
            return <String, dynamic>{'token': 'tok1'};
          case 'auth.getSession':
            return <String, dynamic>{
              'session': <String, dynamic>{'name': 'ada', 'key': 'sk1'},
            };
          case 'track.updateNowPlaying':
            return <String, dynamic>{'nowplaying': <String, dynamic>{}};
          default:
            return _okScrobbles(form);
        }
      };
    });

    LastfmController buildController() {
      return LastfmController(
        persistence: storage,
        service: service,
        openUrl: (uri) async {
          opened.add(uri);
          return openSucceeds;
        },
      );
    }

    Future<(PlayerController, FakePlaybackEngine)> connectAndBind(
      LastfmController controller,
    ) async {
      await controller.initialize();
      await controller.connect('key', 'secret');
      await controller.finishConnect();
      expect(controller.connected, isTrue);
      final engine = FakePlaybackEngine();
      final player = PlayerController(engine);
      addTearDown(player.dispose);
      addTearDown(engine.dispose);
      await player.ready;
      controller.bind(player);
      return (player, engine);
    }

    test('connects through the browser approval flow', () async {
      final controller = buildController();
      addTearDown(controller.dispose);
      await controller.initialize();
      await controller.connect(' key ', ' secret ');
      expect(controller.awaitingConfirm, isTrue);
      expect(controller.connected, isFalse);
      expect(opened, hasLength(1));
      expect(opened.single.queryParameters['token'], 'tok1');
      expect(opened.single.queryParameters['api_key'], 'key');
      expect(controller.notice, contains('Approve MyCadence in the browser'));
      expect(controller.notice, contains('Finish connection'));
      final stored = await storage.loadLastfmCredentials();
      expect(stored?.apiKey, 'key');
      expect(stored?.apiSecret, 'secret');

      await controller.finishConnect();
      expect(controller.connected, isTrue);
      expect(controller.awaitingConfirm, isFalse);
      expect(controller.username, 'ada');
      expect(controller.notice, contains('ada'));
      final session = await storage.loadLastfmSession();
      expect(session?.key, 'sk1');

      // A fresh controller loads the saved connection.
      final next = buildController();
      addTearDown(next.dispose);
      await next.initialize();
      expect(next.connected, isTrue);
      expect(next.username, 'ada');
    });

    test(
      'reconnects as a new controller after the session was saved',
      () async {
        final first = buildController();
        addTearDown(first.dispose);
        await first.initialize();
        await first.connect('key', 'secret');
        await first.finishConnect();

        final second = buildController();
        addTearDown(second.dispose);
        await second.initialize();
        expect(second.connected, isTrue);
        await second.disconnect();
        expect(second.connected, isFalse);
        expect(await storage.loadLastfmSession(), isNull);
      },
    );

    test('rejects empty keys and a failing browser start', () async {
      final controller = buildController();
      addTearDown(controller.dispose);
      await controller.initialize();
      await controller.connect('  ', '');
      expect(controller.error, 'Enter the API key and secret.');
      expect(opened, isEmpty);
      expect(controller.awaitingConfirm, isFalse);

      openSucceeds = false;
      await controller.connect('key', 'secret');
      expect(controller.awaitingConfirm, isFalse);
      expect(controller.error, contains('could not open the browser'));
    });

    test('sends now playing and scrobbles after the threshold', () async {
      final controller = buildController();
      addTearDown(controller.dispose);
      final (player, engine) = await connectAndBind(controller);
      final longTrack = _track('Langes Lied');
      await player.playTracks(<Track>[longTrack]);
      await pumpEventQueue(times: 20);

      expect(http.count('track.updateNowPlaying'), 1);
      final nowPlaying = http.lastCall('track.updateNowPlaying')!;
      expect(nowPlaying['track'], 'Langes Lied');
      expect(nowPlaying['artist'], 'Ada');
      expect(nowPlaying['duration'], '600');

      // 10 minute track: scrobble threshold is 4 minutes.
      engine.emitPosition(const Duration(seconds: 230));
      await pumpEventQueue(times: 20);
      expect(http.count('track.scrobble'), 0);
      expect(controller.pendingCount, 0);

      engine.emitPosition(const Duration(seconds: 240));
      await pumpEventQueue(times: 30);
      expect(http.count('track.scrobble'), 1);
      final scrobble = http.lastCall('track.scrobble')!;
      expect(scrobble['artist[0]'], 'Ada');
      expect(scrobble['track[0]'], 'Langes Lied');
      expect(controller.pendingCount, 0);
      expect(await storage.loadLastfmPending(), isEmpty);

      // Short tracks never scrobble.
      final shortTrack = _track(
        'Kurzes Lied',
        duration: const Duration(seconds: 20),
      );
      await player.playTracks(<Track>[shortTrack]);
      await pumpEventQueue(times: 20);
      engine.emitPosition(const Duration(seconds: 19));
      await pumpEventQueue(times: 20);
      expect(http.count('track.scrobble'), 1);
      expect(http.lastCall('track.updateNowPlaying')!['track'], 'Kurzes Lied');
    });

    test('scrobbles a track again when it is replayed', () async {
      final controller = buildController();
      addTearDown(controller.dispose);
      final (player, engine) = await connectAndBind(controller);
      await player.playTracks(<Track>[_track('Wiederholung')]);
      await pumpEventQueue(times: 20);
      engine.emitPosition(const Duration(seconds: 300));
      await pumpEventQueue(times: 30);
      expect(http.count('track.scrobble'), 1);
      // Replay: the position falls back to the start, then reaches the
      // threshold again.
      engine.emitPosition(const Duration(seconds: 2));
      await pumpEventQueue(times: 10);
      engine.emitPosition(const Duration(seconds: 260));
      await pumpEventQueue(times: 30);
      expect(http.count('track.scrobble'), 2);
      expect(controller.pendingCount, 0);
    });

    test('disconnecting during a running scrobble request is safe', () async {
      final controller = buildController();
      addTearDown(controller.dispose);
      final (player, engine) = await connectAndBind(controller);
      await player.playTracks(<Track>[_track('Unterwegs')]);
      await pumpEventQueue(times: 20);
      final gate = Completer<void>();
      http.gate = gate.future;
      engine.emitPosition(const Duration(seconds: 300));
      await pumpEventQueue(times: 20);
      expect(http.count('track.scrobble'), 1);
      await controller.disconnect();
      expect(controller.connected, isFalse);
      gate.complete();
      await pumpEventQueue(times: 30);
      expect(controller.pendingCount, 0);
      expect(await storage.loadLastfmPending(), isEmpty);
    });

    test('pauses now playing updates but keeps scrobbling', () async {
      final controller = buildController();
      addTearDown(controller.dispose);
      final (player, engine) = await connectAndBind(controller);
      await player.playTracks(<Track>[_track('Erster')]);
      await pumpEventQueue(times: 20);
      final before = http.count('track.updateNowPlaying');

      controller.setNowPlayingEnabled(false);
      await player.playTracks(<Track>[_track('Zweiter')]);
      await pumpEventQueue(times: 20);
      expect(http.count('track.updateNowPlaying'), before);
      engine.emitPosition(const Duration(seconds: 300));
      await pumpEventQueue(times: 30);
      expect(http.count('track.scrobble'), 1);
      expect(http.lastCall('track.scrobble')!['track[0]'], 'Zweiter');
    });

    test('keeps failed scrobbles and sends them on the next try', () async {
      final controller = buildController();
      addTearDown(controller.dispose);
      final (player, engine) = await connectAndBind(controller);
      http.respond = (form) {
        if (form['method'] == 'track.scrobble') {
          return const LastfmException('offline');
        }
        return <String, dynamic>{'nowplaying': <String, dynamic>{}};
      };
      await player.playTracks(<Track>[_track('Offline')]);
      await pumpEventQueue(times: 20);
      engine.emitPosition(const Duration(seconds: 300));
      await pumpEventQueue(times: 40);
      expect(controller.pendingCount, 1);
      expect((await storage.loadLastfmPending()).single.track, 'Offline');
      expect(controller.connected, isTrue);

      http.respond = _okScrobbles;
      await controller.flush();
      await pumpEventQueue(times: 20);
      expect(controller.pendingCount, 0);
      expect(await storage.loadLastfmPending(), isEmpty);

      // Disconnecting drops waiting entries.
      http.respond = (form) => const LastfmException('offline');
      await player.playTracks(<Track>[_track('Wartet')]);
      await pumpEventQueue(times: 20);
      engine.emitPosition(const Duration(seconds: 300));
      await pumpEventQueue(times: 40);
      expect(controller.pendingCount, 1);
      await controller.disconnect();
      expect(controller.connected, isFalse);
      expect(controller.pendingCount, 0);
      expect(await storage.loadLastfmPending(), isEmpty);
    });

    test('drops an expired session and keeps the queue', () async {
      final controller = buildController();
      addTearDown(controller.dispose);
      final (player, engine) = await connectAndBind(controller);
      http.respond = (form) {
        if (form['method'] == 'track.scrobble') {
          return <String, dynamic>{
            'error': 9,
            'message': 'Invalid session key',
          };
        }
        return <String, dynamic>{'nowplaying': <String, dynamic>{}};
      };
      await player.playTracks(<Track>[_track('Abgelaufen')]);
      await pumpEventQueue(times: 20);
      engine.emitPosition(const Duration(seconds: 300));
      await pumpEventQueue(times: 40);
      expect(controller.connected, isFalse);
      expect(controller.error, contains('session has expired'));
      expect(controller.pendingCount, 1);
      expect(await storage.loadLastfmSession(), isNull);
    });
  });
}
