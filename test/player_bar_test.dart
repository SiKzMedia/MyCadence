import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';
import 'package:rille/app.dart';
import 'package:rille/core/app_theme.dart';
import 'package:rille/models/spotify.dart';
import 'package:rille/models/track.dart';
import 'package:rille/services/app_storage.dart';
import 'package:rille/services/spotify_service.dart';
import 'package:rille/state/library_controller.dart';
import 'package:rille/state/navigation_controller.dart';
import 'package:rille/state/playback_source_controller.dart';
import 'package:rille/state/player_controller.dart';
import 'package:rille/state/playlist_controller.dart';
import 'package:rille/state/settings_controller.dart';
import 'package:rille/state/spotify_controller.dart';
import 'package:rille/ui/widgets/controls.dart';
import 'package:rille/ui/widgets/player_bar.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_playback_engine.dart';

const String _validId = '0123456789abcdef0123456789abcdef';

/// Yields to the microtask queue so chained fake-network futures finish.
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

/// In-memory Spotify Web API for the player bar tests.
class _FakeSpotifyApi implements SpotifyApi {
  _FakeSpotifyApi({
    this.playing = true,
    this.withTrack = true,
    this.premium = false,
  });

  bool playing;
  bool withTrack;
  bool premium;

  /// Simulates an expired sign-in: commands and token refreshes fail with 401.
  bool sessionExpired = false;
  bool shuffle = false;
  String repeatMode = 'off';
  String deviceId = 'phone-1';
  final List<String> calls = <String>[];
  Duration? lastSeek;

  /// Device id of the last play command, null when none was sent.
  String? lastPlayDeviceId;

  static const Duration _length = Duration(minutes: 3);

  static const SpotifyTrack _track = SpotifyTrack(
    id: 'track-1',
    uri: 'spotify:track:track-1',
    title: 'Song A',
    artists: <String>['Artist A'],
    album: 'Album A',
    duration: _length,
  );

  List<SpotifyDevice> get _devices => <SpotifyDevice>[
    SpotifyDevice(
      id: 'phone-1',
      name: 'Handy',
      type: 'Smartphone',
      isActive: deviceId == 'phone-1',
    ),
    SpotifyDevice(
      id: 'pc-1',
      name: 'Büro-PC',
      type: 'Computer',
      isActive: deviceId == 'pc-1',
    ),
  ];

  @override
  Future<SpotifyAuthTokens> exchangeAuthorizationCode({
    required String clientId,
    required String code,
    required String codeVerifier,
    required String redirectUri,
  }) async {
    return SpotifyAuthTokens(
      accessToken: 'access-1',
      refreshToken: 'refresh-1',
      expiresAt: DateTime.now().add(const Duration(hours: 1)),
    );
  }

  @override
  Future<SpotifyAuthTokens> refreshAccessToken({
    required String clientId,
    required String refreshToken,
  }) async {
    _checkSession();
    return SpotifyAuthTokens(
      accessToken: 'access-1',
      expiresAt: DateTime.now().add(const Duration(hours: 1)),
    );
  }

  @override
  Future<SpotifyProfile> fetchProfile(String accessToken) async {
    return SpotifyProfile(
      id: 'u1',
      displayName: 'Mara',
      product: premium ? 'free' : 'premium',
    );
  }

  @override
  Future<SpotifyPage<SpotifyPlaylist>> fetchPlaylists(
    String accessToken, {
    int offset = 0,
  }) async {
    return const SpotifyPage<SpotifyPlaylist>(
      items: <SpotifyPlaylist>[],
      hasNext: false,
    );
  }

  @override
  Future<SpotifyPage<SpotifyTrack>> fetchPlaylistTracks(
    String accessToken,
    String playlistId, {
    int offset = 0,
  }) async {
    return const SpotifyPage<SpotifyTrack>(
      items: <SpotifyTrack>[],
      hasNext: false,
    );
  }

  @override
  Future<SpotifyPage<SpotifyTrack>> fetchLikedTracks(
    String accessToken, {
    int offset = 0,
  }) async {
    return const SpotifyPage<SpotifyTrack>(
      items: <SpotifyTrack>[],
      hasNext: false,
    );
  }

  @override
  Future<SpotifyPage<SpotifyTrack>> searchTracks(
    String accessToken,
    String query, {
    int offset = 0,
  }) async {
    return const SpotifyPage<SpotifyTrack>(
      items: <SpotifyTrack>[],
      hasNext: false,
    );
  }

  @override
  Future<SpotifyPlayback?> fetchPlayback(String accessToken) async {
    if (!withTrack) return null;
    return SpotifyPlayback(
      isPlaying: playing,
      track: _track,
      device: _devices.firstWhere(
        (device) => device.id == deviceId,
        orElse: () => _devices.first,
      ),
      progress: const Duration(seconds: 42),
      duration: _length,
      shuffle: shuffle,
      repeatMode: repeatMode,
    );
  }

  @override
  Future<List<SpotifyDevice>> fetchDevices(String accessToken) async {
    calls.add('devices');
    return _devices;
  }

  void _checkSession() {
    if (sessionExpired) {
      throw const SpotifyException(
        'Your Spotify session has expired. Connect again.',
        statusCode: 401,
        isUnauthorized: true,
      );
    }
  }

  @override
  Future<void> play(
    String accessToken, {
    String? contextUri,
    List<String>? uris,
    String? offsetUri,
    String? deviceId,
  }) async {
    _checkSession();
    calls.add('play');
    lastPlayDeviceId = deviceId;
    if (deviceId != null && deviceId.isNotEmpty) this.deviceId = deviceId;
    // Without uris Spotify resumes the current track on the device.
    playing = true;
    withTrack = true;
  }

  @override
  Future<void> pause(String accessToken, {String? deviceId}) async {
    _checkSession();
    calls.add('pause');
    playing = false;
  }

  @override
  Future<void> skipNext(String accessToken) async {
    _checkSession();
    calls.add('next');
  }

  @override
  Future<void> skipPrevious(String accessToken) async {
    _checkSession();
    calls.add('previous');
  }

  @override
  Future<void> seek(String accessToken, Duration position) async {
    _checkSession();
    calls.add('seek');
    lastSeek = position;
  }

  @override
  Future<void> setShuffle(String accessToken, bool shuffle) async {
    _checkSession();
    calls.add('shuffle:$shuffle');
    this.shuffle = shuffle;
  }

  @override
  Future<void> setRepeat(String accessToken, String state) async {
    _checkSession();
    calls.add('repeat:$state');
    repeatMode = state;
  }

  @override
  Future<void> transfer(String accessToken, String deviceId) async {
    _checkSession();
    calls.add('transfer:$deviceId');
    this.deviceId = deviceId;
  }
}

class _FakeAuthenticator implements SpotifyAuthenticator {
  @override
  Future<SpotifyAuthResult> authorize({
    required String clientId,
    required String codeChallenge,
    required String state,
  }) async {
    return const SpotifyAuthResult(
      code: 'code',
      redirectUri: kSpotifyRedirectUri,
    );
  }

  @override
  void cancel() {}
}

Future<SpotifyController> _connect(_FakeSpotifyApi api) async {
  final spotify = SpotifyController(
    provider: api,
    authenticator: _FakeAuthenticator(),
    storage: AppStorage(),
  );
  await spotify.initialize();
  await spotify.connect(clientId: _validId);
  await _settle();
  return spotify;
}

/// Pumps the player bar in a minimal shell. [showSpotify] starts the bar on
/// the Spotify side, as if the user had picked it.
Future<PlayerController> _pumpBar(
  WidgetTester tester, {
  required SpotifyController spotify,
  required PlaybackSourceController source,
  bool showSpotify = false,
  Size size = const Size(1280, 800),
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final player = PlayerController(FakePlaybackEngine());
  await player.ready;
  addTearDown(player.dispose);
  final library = LibraryController();
  addTearDown(library.dispose);
  source.update(
    spotifyConnected: spotify.isConnected,
    spotifyPlaying: false,
    localPlaying: false,
  );
  if (showSpotify) source.select(PlaybackSource.spotify);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildAppTheme(),
      home: MultiProvider(
        providers: <ChangeNotifierProvider<dynamic>>[
          ChangeNotifierProvider<PlayerController>.value(value: player),
          ChangeNotifierProvider<SpotifyController>.value(value: spotify),
          ChangeNotifierProvider<PlaybackSourceController>.value(value: source),
          ChangeNotifierProvider<LibraryController>.value(value: library),
          ChangeNotifierProvider<NavigationController>(
            create: (_) => NavigationController(),
          ),
        ],
        child: const Scaffold(
          body: Align(alignment: Alignment.bottomCenter, child: PlayerBar()),
        ),
      ),
    ),
  );
  await _settleUi(tester);
  return player;
}

Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
}

/// Pumps the full app shell with a temp library and the fake Spotify API.
Future<({SpotifyController spotify, PlayerController player, String tempPath})>
_pumpShell(WidgetTester tester, _FakeSpotifyApi api) async {
  late final Directory temp;
  late final AppStorage storage;
  late final LibraryController library;
  late final SettingsController settings;
  late final PlaylistController playlists;
  late final PlayerController player;
  late final SpotifyController spotify;
  await tester.runAsync(() async {
    temp = await Directory.systemTemp.createTemp('rille_bar_test_');
    storage = AppStorage(supportDirectory: () async => temp);
    library = LibraryController(
      storage: storage,
      autoFetchOnlineCovers: false,
      autoWatch: false,
    );
    addTearDown(library.dispose);
    await library.initialize();
    // RilleApp hands settings and playlists to providers that dispose them,
    // and the same for Spotify.
    settings = SettingsController(storage: storage);
    await settings.initialize();
    playlists = PlaylistController(storage: storage);
    await playlists.initialize();
    player = PlayerController(FakePlaybackEngine());
    await player.ready;
    addTearDown(player.dispose);
    spotify = SpotifyController(
      provider: api,
      authenticator: _FakeAuthenticator(),
      storage: storage,
    );
    await spotify.initialize();
  });
  addTearDown(() async {
    if (await temp.exists()) await temp.delete(recursive: true);
  });
  await tester.binding.setSurfaceSize(const Size(1280, 800));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    RilleApp(
      library: library,
      player: player,
      settings: settings,
      playlists: playlists,
      spotify: spotify,
    ),
  );
  await _settleUi(tester);
  return (spotify: spotify, player: player, tempPath: temp.path);
}

Track _localTrack(String path) {
  return Track(
    path: path,
    title: 'Lied',
    artist: 'Ada',
    albumTag: 'Album Eins',
    albumArtistTag: 'Ada',
    coverPath: null,
    duration: const Duration(minutes: 3),
    year: 2024,
    trackNumber: 1,
    discNumber: 1,
    genre: null,
    sizeBytes: 1024,
    modifiedAt: DateTime(2024, 1, 1),
    rootFolder: p.dirname(path),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('PlaybackSourceController', () {
    test('follows local and Spotify playback when either one starts', () {
      final source = PlaybackSourceController();
      addTearDown(source.dispose);
      var notifications = 0;
      source.addListener(() => notifications++);

      expect(source.source, PlaybackSource.local);
      expect(source.showsSpotify, isFalse);

      // A connected but idle Spotify does not take the bar over.
      source.update(
        spotifyConnected: true,
        spotifyPlaying: false,
        localPlaying: false,
      );
      expect(source.showsSpotify, isFalse);
      expect(notifications, 0);

      // Spotify starts while Rille is idle: the bar follows Spotify.
      source.update(
        spotifyConnected: true,
        spotifyPlaying: true,
        localPlaying: false,
      );
      expect(source.showsSpotify, isTrue);
      expect(notifications, 1);

      // Local playback starts: the bar goes back to Rille.
      source.update(
        spotifyConnected: true,
        spotifyPlaying: true,
        localPlaying: true,
      );
      expect(source.source, PlaybackSource.local);
      expect(source.showsSpotify, isFalse);

      // Spotify starting again does not steal the bar while Rille plays.
      source.update(
        spotifyConnected: true,
        spotifyPlaying: false,
        localPlaying: true,
      );
      source.update(
        spotifyConnected: true,
        spotifyPlaying: true,
        localPlaying: true,
      );
      expect(source.showsSpotify, isFalse);

      // Rille stops and Spotify starts: the bar follows Spotify again.
      source.update(
        spotifyConnected: true,
        spotifyPlaying: false,
        localPlaying: false,
      );
      source.update(
        spotifyConnected: true,
        spotifyPlaying: true,
        localPlaying: false,
      );
      expect(source.showsSpotify, isTrue);

      // When Spotify playback disappears and Rille has a track, the bar
      // returns to Rille. An empty Spotify pane picked by hand stays.
      source.update(
        spotifyConnected: true,
        spotifyPlaying: false,
        localPlaying: false,
        spotifyHasTrack: false,
        localHasTrack: true,
      );
      expect(source.showsSpotify, isFalse);
      source
        ..update(
          spotifyConnected: true,
          spotifyPlaying: false,
          localPlaying: false,
          spotifyHasTrack: false,
          localHasTrack: true,
        )
        ..select(PlaybackSource.spotify)
        ..update(
          spotifyConnected: true,
          spotifyPlaying: false,
          localPlaying: false,
          spotifyHasTrack: false,
          localHasTrack: true,
        );
      expect(source.showsSpotify, isTrue);

      // Disconnecting Spotify returns the bar to Rille.
      source.update(
        spotifyConnected: false,
        spotifyPlaying: false,
        localPlaying: false,
      );
      expect(source.showsSpotify, isFalse);
    });

    test('select switches sources and ignores Spotify while disconnected', () {
      final source = PlaybackSourceController();
      addTearDown(source.dispose);

      source.select(PlaybackSource.spotify);
      expect(source.source, PlaybackSource.local);

      source.update(
        spotifyConnected: true,
        spotifyPlaying: false,
        localPlaying: false,
      );
      source.select(PlaybackSource.spotify);
      expect(source.showsSpotify, isTrue);
      source.select(PlaybackSource.local);
      expect(source.showsSpotify, isFalse);
    });
  });

  group('PlayerBar', () {
    testWidgets('has no source switch while Spotify is not connected', (
      tester,
    ) async {
      final api = _FakeSpotifyApi();
      final spotify = SpotifyController(
        provider: api,
        authenticator: _FakeAuthenticator(),
        storage: AppStorage(),
      );
      await spotify.initialize();
      addTearDown(spotify.dispose);
      final source = PlaybackSourceController();
      addTearDown(source.dispose);

      await _pumpBar(tester, spotify: spotify, source: source);

      expect(find.text('Nothing playing'), findsOneWidget);
      expect(find.byTooltip('Open queue'), findsOneWidget);
      expect(find.byKey(const Key('player-source-local')), findsNothing);
      expect(find.byKey(const Key('player-source-spotify')), findsNothing);
      expect(find.text('Song A'), findsNothing);
      await _unmount(tester);
    });

    testWidgets('shows Spotify from the switch and controls playback', (
      tester,
    ) async {
      final api = _FakeSpotifyApi();
      final spotify = await _connect(api);
      addTearDown(spotify.dispose);
      final source = PlaybackSourceController();
      addTearDown(source.dispose);

      await _pumpBar(tester, spotify: spotify, source: source);
      expect(find.text('Nothing playing'), findsOneWidget);
      expect(find.text('Song A'), findsNothing);
      expect(find.byKey(const Key('player-source-spotify')), findsOneWidget);
      expect(find.byKey(const Key('player-source-local')), findsOneWidget);

      await tester.tap(find.byKey(const Key('player-source-spotify')));
      await _settleUi(tester);
      expect(source.showsSpotify, isTrue);
      expect(find.text('Song A'), findsOneWidget);
      expect(find.text('Artist A'), findsOneWidget);
      expect(find.text('Spotify'), findsOneWidget);
      expect(find.text('· Handy'), findsOneWidget);
      expect(find.byTooltip('Open queue'), findsNothing);
      expect(find.byKey(const Key('spotify-bar-device')), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Pause and resume.
      await tester.tap(find.byKey(const Key('spotify-bar-toggle')));
      await _settleUi(tester);
      expect(api.calls, contains('pause'));
      expect(spotify.playback!.isPlaying, isFalse);
      expect(find.byTooltip('Play'), findsOneWidget);
      await tester.tap(find.byKey(const Key('spotify-bar-toggle')));
      await _settleUi(tester);
      expect(api.calls, contains('play'));
      expect(spotify.playback!.isPlaying, isTrue);

      // Previous and next.
      await tester.tap(find.byKey(const Key('spotify-bar-next')));
      await _settleUi(tester);
      expect(api.calls, contains('next'));
      await tester.tap(find.byKey(const Key('spotify-bar-previous')));
      await _settleUi(tester);
      expect(api.calls, contains('previous'));

      // Shuffle and repeat.
      await tester.tap(find.byKey(const Key('spotify-bar-shuffle')));
      await _settleUi(tester);
      expect(api.calls, contains('shuffle:true'));
      expect(spotify.playback!.shuffle, isTrue);
      await tester.tap(find.byKey(const Key('spotify-bar-repeat')));
      await _settleUi(tester);
      expect(api.calls, contains('repeat:context'));
      expect(spotify.playback!.repeatMode, 'context');
      await tester.tap(find.byKey(const Key('spotify-bar-repeat')));
      await _settleUi(tester);
      expect(api.calls, contains('repeat:track'));
      expect(find.byIcon(Icons.repeat_one_rounded), findsOneWidget);

      // Seek with the progress slider.
      final slider = tester.widget<Slider>(find.byType(Slider));
      slider.onChanged!(0.5);
      slider.onChangeEnd!(0.5);
      await _settleUi(tester);
      expect(api.lastSeek, const Duration(milliseconds: 90000));

      // Back to Rille's own player.
      await tester.tap(find.byKey(const Key('player-source-local')));
      await _settleUi(tester);
      expect(source.showsSpotify, isFalse);
      expect(find.text('Song A'), findsNothing);
      expect(find.byTooltip('Open queue'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('device menu moves playback to another Spotify device', (
      tester,
    ) async {
      final api = _FakeSpotifyApi();
      final spotify = await _connect(api);
      addTearDown(spotify.dispose);
      final source = PlaybackSourceController();
      addTearDown(source.dispose);
      expect(spotify.devices, hasLength(2));

      await _pumpBar(
        tester,
        spotify: spotify,
        source: source,
        showSpotify: true,
      );
      expect(find.byTooltip('Device: Handy'), findsOneWidget);

      await tester.tap(find.byKey(const Key('spotify-bar-device')));
      await _settleUi(tester);
      expect(find.text('Büro-PC'), findsOneWidget);
      expect(find.text('Computer'), findsOneWidget);
      await tester.tap(find.text('Büro-PC'));
      await _settleUi(tester);

      expect(api.calls, contains('transfer:pc-1'));
      expect(spotify.noticeIsError, isFalse);
      expect(spotify.playback!.device!.name, 'Büro-PC');
      expect(find.text('· Büro-PC'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('device menu picks the device for the next play while idle', (
      tester,
    ) async {
      final api = _FakeSpotifyApi(withTrack: false);
      final spotify = await _connect(api);
      addTearDown(spotify.dispose);
      final source = PlaybackSourceController();
      addTearDown(source.dispose);
      expect(spotify.playback, isNull);

      await _pumpBar(
        tester,
        spotify: spotify,
        source: source,
        showSpotify: true,
      );
      // The device that play will use is marked right away.
      expect(find.byTooltip('Device: Handy'), findsOneWidget);

      await tester.tap(find.byKey(const Key('spotify-bar-device')));
      await _settleUi(tester);
      await tester.tap(find.text('Büro-PC'));
      await _settleUi(tester);

      // Nothing is playing, so there is nothing to move: the device is only
      // remembered and marked for the next play.
      expect(api.calls, isNot(contains('transfer:pc-1')));
      expect(spotify.selectedDevice!.id, 'pc-1');
      expect(find.byTooltip('Device: Büro-PC'), findsOneWidget);
      expect(
        spotify.notice,
        'Playback starts on “Büro-PC” when you press play.',
      );

      await tester.tap(find.byKey(const Key('spotify-bar-toggle')));
      await _settleUi(tester);
      expect(api.lastPlayDeviceId, 'pc-1');
      expect(spotify.playback!.isPlaying, isTrue);
      expect(spotify.playback!.device!.name, 'Büro-PC');
      expect(find.text('Song A'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('rejected Spotify commands show a snackbar above the bar', (
      tester,
    ) async {
      final api = _FakeSpotifyApi(premium: true);
      final spotify = await _connect(api);
      addTearDown(spotify.dispose);
      final source = PlaybackSourceController();
      addTearDown(source.dispose);

      await _pumpBar(
        tester,
        spotify: spotify,
        source: source,
        showSpotify: true,
      );

      await tester.tap(find.byKey(const Key('spotify-bar-toggle')));
      await _settleUi(tester);
      expect(api.calls, isNot(contains('pause')));
      expect(spotify.noticeIsError, isTrue);
      expect(find.textContaining('requires Spotify Premium'), findsOneWidget);
      await _unmount(tester);
    });

    testWidgets(
      'an expired Spotify session in the bar says why controls stop',
      (tester) async {
        final api = _FakeSpotifyApi();
        final spotify = await _connect(api);
        addTearDown(spotify.dispose);
        final source = PlaybackSourceController();
        addTearDown(source.dispose);

        await _pumpBar(
          tester,
          spotify: spotify,
          source: source,
          showSpotify: true,
        );
        expect(find.text('Song A'), findsOneWidget);

        api.sessionExpired = true;
        await tester.tap(find.byKey(const Key('spotify-bar-toggle')));
        await _settleUi(tester);
        expect(spotify.isConnected, isFalse);
        expect(find.textContaining('session has expired'), findsOneWidget);
        await _unmount(tester);
      },
    );

    testWidgets('starts Spotify from the bar while nothing is playing', (
      tester,
    ) async {
      final api = _FakeSpotifyApi(withTrack: false);
      final spotify = await _connect(api);
      addTearDown(spotify.dispose);
      final source = PlaybackSourceController();
      addTearDown(source.dispose);
      expect(spotify.playback, isNull);

      await _pumpBar(
        tester,
        spotify: spotify,
        source: source,
        showSpotify: true,
      );

      expect(find.text('Nothing playing on Spotify'), findsOneWidget);
      expect(
        find.text('Press play to start Spotify on your device.'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('spotify-bar-device')), findsOneWidget);
      final toggle = tester.widget<PlayCircleButton>(
        find.byKey(const Key('spotify-bar-toggle')),
      );
      expect(toggle.onPressed, isNotNull);

      // Play starts playback on the available device, without opening the
      // Spotify app and pressing play there first.
      await tester.tap(find.byKey(const Key('spotify-bar-toggle')));
      await _settleUi(tester);
      expect(api.calls, contains('play'));
      expect(api.lastPlayDeviceId, 'phone-1');
      expect(spotify.noticeIsError, isFalse);
      expect(spotify.playback!.isPlaying, isTrue);
      expect(find.text('Song A'), findsOneWidget);
      expect(find.text('Nothing playing on Spotify'), findsNothing);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('compact bar starts Spotify from idle too', (tester) async {
      final api = _FakeSpotifyApi(withTrack: false);
      final spotify = await _connect(api);
      addTearDown(spotify.dispose);
      final source = PlaybackSourceController();
      addTearDown(source.dispose);

      await _pumpBar(
        tester,
        spotify: spotify,
        source: source,
        showSpotify: true,
        size: const Size(390, 844),
      );
      expect(find.text('Nothing playing on Spotify'), findsOneWidget);
      final toggle = tester.widget<PlayCircleButton>(
        find.byKey(const Key('spotify-bar-toggle')),
      );
      expect(toggle.onPressed, isNotNull);

      await tester.tap(find.byKey(const Key('spotify-bar-toggle')));
      await _settleUi(tester);
      expect(api.lastPlayDeviceId, 'phone-1');
      expect(spotify.playback!.isPlaying, isTrue);
      expect(find.text('Song A'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('compact bar shows Spotify and switches sources cleanly', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final api = _FakeSpotifyApi();
      final spotify = await _connect(api);
      addTearDown(spotify.dispose);
      final source = PlaybackSourceController();
      addTearDown(source.dispose);

      await _pumpBar(
        tester,
        spotify: spotify,
        source: source,
        showSpotify: true,
        size: const Size(390, 844),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Song A'), findsOneWidget);
      expect(find.text('Spotify'), findsOneWidget);
      expect(find.byTooltip('Open queue'), findsNothing);
      expect(find.byKey(const Key('player-source-toggle')), findsOneWidget);

      await tester.tap(find.byKey(const Key('spotify-bar-next')));
      await _settleUi(tester);
      expect(api.calls, contains('next'));
      await tester.tap(find.byKey(const Key('spotify-bar-toggle')));
      await _settleUi(tester);
      expect(api.calls, contains('pause'));
      expect(spotify.playback!.isPlaying, isFalse);
      expect(tester.takeException(), isNull);

      // Back to Rille's own player, then to Spotify again.
      await tester.tap(find.byKey(const Key('player-source-toggle')));
      await _settleUi(tester);
      expect(source.showsSpotify, isFalse);
      expect(find.byTooltip('Open queue'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const Key('player-source-toggle')));
      await _settleUi(tester);
      expect(source.showsSpotify, isTrue);
      expect(find.text('Song A'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Very large system fonts keep title and artist without overflow; the
      // source line makes room for them.
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      await _settleUi(tester);
      expect(find.text('Song A'), findsOneWidget);
      expect(find.text('Spotify'), findsNothing);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });
  });

  group('AppShell player bar', () {
    testWidgets(
      'follows Spotify and local playback automatically and routes keys',
      (tester) async {
        final api = _FakeSpotifyApi(playing: true);
        final shell = await _pumpShell(tester, api);
        final spotify = shell.spotify;
        final player = shell.player;
        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('player-source-spotify')), findsNothing);

        // Connect while Spotify plays: the bar shows Spotify on its own.
        await spotify.connect(clientId: _validId);
        await _settle();
        await _settleUi(tester);
        expect(spotify.isConnected, isTrue);
        expect(find.text('Song A'), findsOneWidget);
        expect(find.byKey(const Key('spotify-bar-toggle')), findsOneWidget);
        expect(find.text('Nothing playing'), findsNothing);

        // Spotify pauses: the bar keeps showing the paused track.
        api.playing = false;
        await spotify.refreshPlayback();
        await _settle();
        await _settleUi(tester);
        expect(find.text('Song A'), findsOneWidget);

        // Rille plays a local track: the bar switches to Rille's player.
        await player.playTracks(<Track>[
          _localTrack(p.join(shell.tempPath, 'Lied.mp3')),
        ]);
        await _settleUi(tester);
        expect(find.text('Lied'), findsOneWidget);
        expect(find.text('Song A'), findsNothing);
        expect(find.byTooltip('Open queue'), findsOneWidget);

        // Rille pauses: the bar stays with Rille's player.
        await player.togglePlay();
        await _settleUi(tester);
        expect(find.text('Lied'), findsOneWidget);

        // Spotify starts playing again: the bar follows Spotify.
        api.playing = true;
        await spotify.refreshPlayback();
        await _settle();
        await _settleUi(tester);
        expect(find.text('Song A'), findsOneWidget);
        expect(find.text('Lied'), findsNothing);

        // Space controls the Spotify playback while the bar shows Spotify.
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pump();
        api.calls.clear();
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await _settle();
        await _settleUi(tester);
        expect(api.calls, contains('pause'));
        expect(spotify.playback!.isPlaying, isFalse);

        // Unmount so the shell's periodic timers are cancelled.
        await _unmount(tester);
        await _settle();
      },
    );

    testWidgets('starts idle Spotify from the bar and with the space key', (
      tester,
    ) async {
      final api = _FakeSpotifyApi(withTrack: false);
      final shell = await _pumpShell(tester, api);
      final spotify = shell.spotify;
      expect(tester.takeException(), isNull);

      // Connected, but nothing has played on Spotify yet.
      await spotify.connect(clientId: _validId);
      await _settle();
      await _settleUi(tester);
      expect(spotify.isConnected, isTrue);
      expect(spotify.playback, isNull);
      expect(find.text('Nothing playing'), findsOneWidget);

      // The user picks Spotify in the bar: the play button is enabled and
      // starts playback on the available device.
      await tester.tap(find.byKey(const Key('player-source-spotify')));
      await _settleUi(tester);
      expect(find.text('Nothing playing on Spotify'), findsOneWidget);
      expect(
        find.text('Press play to start Spotify on your device.'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<PlayCircleButton>(
              find.byKey(const Key('spotify-bar-toggle')),
            )
            .onPressed,
        isNotNull,
      );

      await tester.tap(find.byKey(const Key('spotify-bar-toggle')));
      await _settle();
      await _settleUi(tester);
      expect(api.calls, contains('play'));
      expect(api.lastPlayDeviceId, 'phone-1');
      expect(spotify.noticeIsError, isFalse);
      expect(spotify.playback!.isPlaying, isTrue);
      expect(find.text('Song A'), findsOneWidget);

      // Spotify loses its playback state (for example the app restarted):
      // the bar stays on Spotify and the space bar starts it again.
      api.withTrack = false;
      api.playing = false;
      await spotify.refreshPlayback();
      await _settle();
      await _settleUi(tester);
      expect(spotify.playback, isNull);
      expect(find.text('Nothing playing on Spotify'), findsOneWidget);

      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      api.calls.clear();
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await _settle();
      await _settleUi(tester);
      expect(api.calls, contains('play'));
      expect(api.lastPlayDeviceId, 'phone-1');
      expect(spotify.playback!.isPlaying, isTrue);
      expect(find.text('Song A'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Unmount so the shell's periodic timers are cancelled.
      await _unmount(tester);
      await _settle();
    });

    testWidgets('starting Spotify from the bar pauses local playback', (
      tester,
    ) async {
      final api = _FakeSpotifyApi(withTrack: false);
      final shell = await _pumpShell(tester, api);
      final spotify = shell.spotify;
      final player = shell.player;
      await spotify.connect(clientId: _validId);
      await _settle();
      await _settleUi(tester);
      expect(spotify.playback, isNull);

      // Rille plays local music; the bar shows Rille's player.
      await player.playTracks(<Track>[
        _localTrack(p.join(shell.tempPath, 'Lied.mp3')),
      ]);
      await _settleUi(tester);
      expect(player.playing, isTrue);
      expect(find.text('Lied'), findsOneWidget);

      // The user switches the bar to Spotify and starts it there: Rille's
      // own playback stops so both never play at the same time.
      await tester.tap(find.byKey(const Key('player-source-spotify')));
      await _settleUi(tester);
      expect(find.text('Nothing playing on Spotify'), findsOneWidget);
      await tester.tap(find.byKey(const Key('spotify-bar-toggle')));
      await _settle();
      await _settleUi(tester);
      expect(api.lastPlayDeviceId, 'phone-1');
      expect(spotify.noticeIsError, isFalse);
      expect(spotify.playback!.isPlaying, isTrue);
      expect(player.playing, isFalse);
      expect(find.text('Song A'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await _unmount(tester);
      await _settle();
    });
  });
}
