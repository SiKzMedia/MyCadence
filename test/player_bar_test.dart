import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';
import 'package:mycadence/app.dart';
import 'package:mycadence/core/app_theme.dart';
import 'package:mycadence/models/app_settings.dart';
import 'package:mycadence/models/spotify.dart';
import 'package:mycadence/models/track.dart';
import 'package:mycadence/services/app_storage.dart';
import 'package:mycadence/services/spotify_service.dart';
import 'package:mycadence/state/library_controller.dart';
import 'package:mycadence/state/navigation_controller.dart';
import 'package:mycadence/state/playback_source_controller.dart';
import 'package:mycadence/state/player_controller.dart';
import 'package:mycadence/state/playlist_controller.dart';
import 'package:mycadence/state/settings_controller.dart';
import 'package:mycadence/state/spotify_controller.dart';
import 'package:mycadence/ui/widgets/controls.dart';
import 'package:mycadence/ui/widgets/now_playing_view.dart';
import 'package:mycadence/ui/widgets/player_bar.dart';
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
    this.album = 'Album A',
    this.primaryDevice = 'Handy',
    this.supportsVolume = true,
  });

  bool playing;
  bool withTrack;
  bool premium;

  /// Album name of the playing track, replaceable to test long names.
  final String album;

  /// Name of the phone device, replaceable to test long names.
  final String primaryDevice;

  /// Simulates an expired sign-in: commands and token refreshes fail with 401.
  bool sessionExpired = false;
  bool shuffle = false;
  String repeatMode = 'off';
  String deviceId = 'phone-1';
  bool supportsVolume;
  final Map<String, int> _volumes = <String, int>{'phone-1': 70, 'pc-1': 45};
  final List<String> calls = <String>[];
  Duration? lastSeek;
  int? lastVolumePercent;

  /// Device id of the last play command, null when none was sent.
  String? lastPlayDeviceId;

  static const Duration _length = Duration(minutes: 3);

  SpotifyTrack get _track => SpotifyTrack(
    id: 'track-1',
    uri: 'spotify:track:track-1',
    title: 'Song A',
    artists: const <String>['Artist A'],
    album: album,
    duration: _length,
  );

  List<SpotifyDevice> get _devices => <SpotifyDevice>[
    SpotifyDevice(
      id: 'phone-1',
      name: primaryDevice,
      type: 'Smartphone',
      isActive: deviceId == 'phone-1',
      volumePercent: _volumes['phone-1'],
      supportsVolume: supportsVolume,
    ),
    SpotifyDevice(
      id: 'pc-1',
      name: 'Büro-PC',
      type: 'Computer',
      isActive: deviceId == 'pc-1',
      volumePercent: _volumes['pc-1'],
      supportsVolume: supportsVolume,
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
  Future<void> setVolume(
    String accessToken,
    int volumePercent, {
    String? deviceId,
  }) async {
    _checkSession();
    final target = deviceId == null || deviceId.isEmpty
        ? this.deviceId
        : deviceId;
    calls.add('volume:$volumePercent');
    lastVolumePercent = volumePercent;
    _volumes[target] = volumePercent;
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
  YoutubeResolver? youtubeResolver,
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final player = PlayerController(
    FakePlaybackEngine(),
    youtubeResolver: youtubeResolver,
  );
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
    MultiProvider(
      providers: <ChangeNotifierProvider<dynamic>>[
        ChangeNotifierProvider<PlayerController>.value(value: player),
        ChangeNotifierProvider<SpotifyController>.value(value: spotify),
        ChangeNotifierProvider<PlaybackSourceController>.value(value: source),
        ChangeNotifierProvider<LibraryController>.value(value: library),
        ChangeNotifierProvider<NavigationController>(
          create: (_) => NavigationController(),
        ),
      ],
      child: MaterialApp(
        theme: buildAppTheme(),
        home: const Scaffold(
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
    temp = await Directory.systemTemp.createTemp('mycadence_bar_test_');
    storage = AppStorage(supportDirectory: () async => temp);
    library = LibraryController(
      storage: storage,
      autoFetchOnlineCovers: false,
      autoWatch: false,
    );
    addTearDown(library.dispose);
    await library.initialize();
    // MyCadenceApp hands settings and playlists to providers that dispose them,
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
    MyCadenceApp(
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

      // Spotify starts while MyCadence is idle: the bar follows Spotify.
      source.update(
        spotifyConnected: true,
        spotifyPlaying: true,
        localPlaying: false,
      );
      expect(source.showsSpotify, isTrue);
      expect(notifications, 1);

      // Local playback starts: the bar goes back to MyCadence.
      source.update(
        spotifyConnected: true,
        spotifyPlaying: true,
        localPlaying: true,
      );
      expect(source.source, PlaybackSource.local);
      expect(source.showsSpotify, isFalse);

      // Spotify starting again does not steal the bar while MyCadence plays.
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

      // MyCadence stops and Spotify starts: the bar follows Spotify again.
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

      // When Spotify playback disappears and MyCadence has a track, the bar
      // returns to MyCadence. An empty Spotify pane picked by hand stays.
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

      // Disconnecting Spotify returns the bar to MyCadence.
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
      final slider = tester.widget<Slider>(
        find.descendant(
          of: find.byKey(const Key('spotify-bar-seek')),
          matching: find.byType(Slider),
        ),
      );
      slider.onChanged!(0.5);
      slider.onChangeEnd!(0.5);
      await _settleUi(tester);
      expect(api.lastSeek, const Duration(milliseconds: 90000));

      // Back to MyCadence's own player.
      await tester.tap(find.byKey(const Key('player-source-local')));
      await _settleUi(tester);
      expect(source.showsSpotify, isFalse);
      expect(find.text('Song A'), findsNothing);
      expect(find.byTooltip('Open queue'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('adjusts the Spotify volume from the player bar', (
      tester,
    ) async {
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
      final volume = find.byKey(const Key('spotify-bar-volume'));
      expect(volume, findsOneWidget);
      final sliderFinder = find.descendant(
        of: volume,
        matching: find.byType(Slider),
      );
      expect(tester.widget<Slider>(sliderFinder).value, closeTo(0.7, 0.001));

      // Dragging moves the thumb at once, without sending every step.
      tester.widget<Slider>(sliderFinder).onChanged!(0.35);
      await tester.pump();
      expect(tester.widget<Slider>(sliderFinder).value, closeTo(0.35, 0.001));
      expect(api.calls, isNot(contains('volume:35')));

      tester.widget<Slider>(sliderFinder).onChangeEnd!(0.35);
      await _settleUi(tester);
      expect(api.calls, contains('volume:35'));
      expect(api.lastVolumePercent, 35);
      expect(spotify.volumePercent, 35);
      expect(tester.widget<Slider>(sliderFinder).value, closeTo(0.35, 0.001));

      // A refresh from Spotify keeps the new volume.
      await spotify.refreshPlayback();
      await _settleUi(tester);
      expect(tester.widget<Slider>(sliderFinder).value, closeTo(0.35, 0.001));
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('hides the volume slider when Spotify cannot set volume', (
      tester,
    ) async {
      final api = _FakeSpotifyApi(supportsVolume: false);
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
      expect(find.byKey(const Key('spotify-bar-volume')), findsNothing);
      expect(
        find.byKey(const Key('spotify-bar-volume-unavailable')),
        findsOneWidget,
      );
      expect(
        find.byTooltip('The volume cannot be changed on this Spotify device.'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('spotify-bar-device')), findsOneWidget);

      // The full-window view says the same instead of hiding the reason.
      await tester.tap(find.byTooltip('Open now playing'));
      await _settleUi(tester);
      final fullscreen = find.byType(NowPlayingView);
      expect(
        find.descendant(
          of: fullscreen,
          matching: find.text(
            'The volume cannot be changed on this Spotify device.',
          ),
        ),
        findsOneWidget,
      );
      expect(find.byKey(const Key('spotify-now-playing-volume')), findsNothing);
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
      expect(find.byKey(const Key('spotify-bar-volume')), findsNothing);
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
      expect(find.byKey(const Key('spotify-bar-volume')), findsOneWidget);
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

      // Back to MyCadence's own player, then to Spotify again.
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

        // MyCadence plays a local track: the bar switches to MyCadence's player.
        await player.playTracks(<Track>[
          _localTrack(p.join(shell.tempPath, 'Lied.mp3')),
        ]);
        await _settleUi(tester);
        expect(find.text('Lied'), findsOneWidget);
        expect(find.text('Song A'), findsNothing);
        expect(find.byTooltip('Open queue'), findsOneWidget);

        // MyCadence pauses: the bar stays with MyCadence's player.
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

      // MyCadence plays local music; the bar shows MyCadence's player.
      await player.playTracks(<Track>[
        _localTrack(p.join(shell.tempPath, 'Lied.mp3')),
      ]);
      await _settleUi(tester);
      expect(player.playing, isTrue);
      expect(find.text('Lied'), findsOneWidget);

      // The user switches the bar to Spotify and starts it there: MyCadence's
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

  group('Now playing fullscreen', () {
    testWidgets(
      'Spotify cover opens the fullscreen now playing and controls Spotify',
      (tester) async {
        final api = _FakeSpotifyApi();
        final spotify = await _connect(api);
        addTearDown(spotify.dispose);
        final source = PlaybackSourceController();
        addTearDown(source.dispose);
        AppLook.coverShape = CoverShape.circle;
        addTearDown(() => AppLook.coverShape = CoverShape.rounded);

        await _pumpBar(
          tester,
          spotify: spotify,
          source: source,
          showSpotify: true,
        );
        final cover = find.byTooltip('Open now playing');
        expect(cover, findsOneWidget);

        await tester.tap(cover);
        await _settleUi(tester);
        expect(tester.takeException(), isNull);
        final fullscreen = find.byType(NowPlayingView);
        expect(fullscreen, findsOneWidget);
        Finder inFullscreen(Finder matching) =>
            find.descendant(of: fullscreen, matching: matching);
        expect(inFullscreen(find.text('Song A')), findsOneWidget);
        expect(inFullscreen(find.text('Artist A')), findsOneWidget);
        expect(inFullscreen(find.text('Spotify')), findsOneWidget);
        expect(inFullscreen(find.text('Album A')), findsOneWidget);

        // The round cover turns while Spotify plays.
        final rotation = inFullscreen(
          find.byKey(const Key('now-playing-cover-rotation')),
        );
        expect(rotation, findsOneWidget);
        double turns() =>
            tester.widget<RotationTransition>(rotation).turns.value;
        final before = turns();
        await tester.pump(const Duration(seconds: 2));
        expect(turns(), greaterThan(before));

        // Pause and resume.
        await tester.tap(find.byKey(const Key('spotify-now-playing-toggle')));
        await _settleUi(tester);
        expect(api.calls, contains('pause'));
        expect(spotify.playback!.isPlaying, isFalse);
        final paused = turns();
        await tester.pump(const Duration(seconds: 2));
        expect(turns(), paused);
        await tester.tap(find.byKey(const Key('spotify-now-playing-toggle')));
        await _settleUi(tester);
        expect(api.calls, contains('play'));
        expect(spotify.playback!.isPlaying, isTrue);
        final resumed = turns();
        await tester.pump(const Duration(seconds: 2));
        expect(turns(), greaterThan(resumed));

        // Previous and next.
        await tester.tap(find.byKey(const Key('spotify-now-playing-next')));
        await _settleUi(tester);
        expect(api.calls, contains('next'));
        await tester.tap(find.byKey(const Key('spotify-now-playing-previous')));
        await _settleUi(tester);
        expect(api.calls, contains('previous'));

        // Shuffle and repeat.
        await tester.tap(find.byKey(const Key('spotify-now-playing-shuffle')));
        await _settleUi(tester);
        expect(api.calls, contains('shuffle:true'));
        expect(spotify.playback!.shuffle, isTrue);
        await tester.tap(find.byKey(const Key('spotify-now-playing-repeat')));
        await _settleUi(tester);
        expect(api.calls, contains('repeat:context'));
        await tester.tap(find.byKey(const Key('spotify-now-playing-repeat')));
        await _settleUi(tester);
        expect(api.calls, contains('repeat:track'));
        expect(
          inFullscreen(find.byIcon(Icons.repeat_one_rounded)),
          findsOneWidget,
        );

        // Seek with the progress slider of the fullscreen view.
        final slider = tester.widget<Slider>(
          find.descendant(
            of: inFullscreen(find.byKey(const Key('spotify-now-playing-seek'))),
            matching: find.byType(Slider),
          ),
        );
        slider.onChanged!(0.5);
        slider.onChangeEnd!(0.5);
        await _settleUi(tester);
        expect(api.lastSeek, const Duration(milliseconds: 90000));

        // Volume shows the device level and changes it on Spotify.
        final volume = inFullscreen(
          find.byKey(const Key('spotify-now-playing-volume')),
        );
        expect(volume, findsOneWidget);
        expect(inFullscreen(find.text('70%')), findsOneWidget);
        final volumeSlider = find.descendant(
          of: volume,
          matching: find.byType(Slider),
        );
        tester.widget<Slider>(volumeSlider).onChanged!(0.4);
        await tester.pump();
        expect(inFullscreen(find.text('40%')), findsOneWidget);
        expect(api.calls, isNot(contains('volume:40')));
        tester.widget<Slider>(volumeSlider).onChangeEnd!(0.4);
        await _settleUi(tester);
        expect(api.calls, contains('volume:40'));
        expect(spotify.volumePercent, 40);
        expect(inFullscreen(find.text('40%')), findsOneWidget);

        // Escape closes the view again.
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await _settleUi(tester);
        expect(find.byType(NowPlayingView), findsNothing);
        expect(tester.takeException(), isNull);
        await _unmount(tester);
      },
    );

    testWidgets('fullscreen Spotify view switches the device', (tester) async {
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
      await tester.tap(find.byTooltip('Open now playing'));
      await _settleUi(tester);
      final fullscreen = find.byType(NowPlayingView);
      expect(spotify.devices, hasLength(2));
      expect(
        find.descendant(of: fullscreen, matching: find.text('Handy · active')),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(const Key('spotify-now-playing-device-pc-1')),
      );
      await _settleUi(tester);
      expect(api.calls, contains('transfer:pc-1'));
      expect(spotify.noticeIsError, isFalse);
      expect(spotify.playback!.device!.name, 'Büro-PC');
      expect(
        find.descendant(
          of: fullscreen,
          matching: find.text('Büro-PC · active'),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets(
      'fullscreen Spotify view fits the phone layout from the compact bar',
      (tester) async {
        const longAlbum =
            'A Very Long Album Name That Would Not Fit On A Phone Screen '
            '(Deluxe Remastered Edition)';
        const longDevice = 'Living Room Speaker With A Long Device Name';
        final api = _FakeSpotifyApi(
          album: longAlbum,
          primaryDevice: longDevice,
        );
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

        // The cover of the compact bar opens the fullscreen view.
        await tester.tap(find.byTooltip('Open now playing'));
        await _settleUi(tester);
        expect(tester.takeException(), isNull);
        final fullscreen = find.byType(NowPlayingView);
        expect(fullscreen, findsOneWidget);
        Finder inFullscreen(Finder matching) =>
            find.descendant(of: fullscreen, matching: matching);
        expect(inFullscreen(find.text('Song A')), findsOneWidget);
        expect(inFullscreen(find.text('Spotify')), findsOneWidget);
        // Long album and device names stay inside the phone width.
        expect(inFullscreen(find.text(longAlbum)), findsOneWidget);
        expect(inFullscreen(find.text('$longDevice · active')), findsOneWidget);
        expect(
          inFullscreen(find.byKey(const Key('spotify-now-playing-volume'))),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);

        await tester.tap(find.byKey(const Key('spotify-now-playing-toggle')));
        await _settleUi(tester);
        expect(api.calls, contains('pause'));
        await tester.tap(find.byKey(const Key('spotify-now-playing-toggle')));
        await _settleUi(tester);
        expect(api.calls, contains('play'));

        // Device pills sit below the controls and scroll into view.
        final pc = find.byKey(const Key('spotify-now-playing-device-pc-1'));
        await tester.ensureVisible(pc);
        await tester.pump();
        await tester.tap(pc);
        await _settleUi(tester);
        expect(api.calls, contains('transfer:pc-1'));
        expect(spotify.playback!.device!.name, 'Büro-PC');
        expect(tester.takeException(), isNull);

        // Escape closes the view and the compact bar is back.
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await _settleUi(tester);
        expect(find.byType(NowPlayingView), findsNothing);
        expect(find.byKey(const Key('spotify-bar-toggle')), findsOneWidget);
        expect(tester.takeException(), isNull);
        await _unmount(tester);
      },
    );

    testWidgets(
      'fullscreen Spotify view explains Free limits and shows rejected commands',
      (tester) async {
        final api = _FakeSpotifyApi(premium: true);
        final spotify = await _connect(api);
        addTearDown(spotify.dispose);
        final source = PlaybackSourceController();
        addTearDown(source.dispose);
        expect(spotify.freePlan, isTrue);

        await _pumpBar(
          tester,
          spotify: spotify,
          source: source,
          showSpotify: true,
        );
        await tester.tap(find.byTooltip('Open now playing'));
        await _settleUi(tester);
        final fullscreen = find.byType(NowPlayingView);
        expect(
          find.textContaining('With Spotify Free you can use playlists'),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const Key('spotify-now-playing-toggle')));
        await _settleUi(tester);
        expect(api.calls, isNot(contains('pause')));
        expect(spotify.noticeIsError, isTrue);
        // The snackbar is shown in the fullscreen view as well as behind it.
        expect(
          find.descendant(
            of: fullscreen,
            matching: find.textContaining('requires Spotify Premium'),
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        await _unmount(tester);
      },
    );

    testWidgets(
      'fullscreen Spotify shortcuts work and the idle view starts playback',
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
        await tester.tap(find.byTooltip('Open now playing'));
        await _settleUi(tester);
        final fullscreen = find.byType(NowPlayingView);
        expect(fullscreen, findsOneWidget);

        // Space pauses and resumes, Ctrl+Right skips to the next track.
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await _settleUi(tester);
        expect(api.calls, contains('pause'));
        expect(spotify.playback!.isPlaying, isFalse);
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await _settleUi(tester);
        expect(api.calls, contains('play'));
        expect(spotify.playback!.isPlaying, isTrue);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await _settleUi(tester);
        expect(api.calls, contains('next'));

        // Arrow keys seek and change the device volume.
        api.calls.clear();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await _settleUi(tester);
        expect(api.calls, contains('seek'));
        expect(api.lastSeek, isNotNull);
        expect(api.lastSeek!, greaterThan(const Duration(seconds: 42)));
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await _settleUi(tester);
        expect(api.lastVolumePercent, 75);

        // Playback disappears (for example the Spotify app restarted): the
        // view explains it and its play button starts Spotify again.
        api.withTrack = false;
        api.playing = false;
        await spotify.refreshPlayback();
        await _settle();
        await _settleUi(tester);
        expect(
          find.descendant(
            of: fullscreen,
            matching: find.text('Nothing playing on Spotify'),
          ),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const Key('spotify-now-playing-toggle')));
        await _settle();
        await _settleUi(tester);
        expect(api.calls, contains('play'));
        expect(spotify.playback!.isPlaying, isTrue);
        expect(
          find.descendant(of: fullscreen, matching: find.text('Song A')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        await _unmount(tester);
        await _settle();
      },
    );

    testWidgets('YouTube tracks open the fullscreen now playing from the bar', (
      tester,
    ) async {
      final spotify = SpotifyController(
        provider: _FakeSpotifyApi(),
        authenticator: _FakeAuthenticator(),
        storage: AppStorage(),
      );
      await spotify.initialize();
      addTearDown(spotify.dispose);
      final source = PlaybackSourceController();
      addTearDown(source.dispose);
      final player = await _pumpBar(
        tester,
        spotify: spotify,
        source: source,
        youtubeResolver: (id, {bool refresh = false}) async =>
            'https://example.test/$id.webm',
      );
      final video = Track(
        path: 'youtube:abc123',
        title: 'Video Song',
        artist: 'Kanal',
        albumTag: null,
        albumArtistTag: null,
        coverPath: null,
        duration: const Duration(minutes: 3),
        year: null,
        trackNumber: null,
        discNumber: null,
        genre: 'YouTube',
        sizeBytes: 0,
        modifiedAt: DateTime(2024, 1, 1),
        rootFolder: 'YouTube',
        youtubeId: 'abc123',
        imageUrl: 'https://i.ytimg.com/vi/abc123/hqdefault.jpg',
      );
      await player.playTracks(<Track>[video]);
      await _settleUi(tester);
      expect(find.text('Video Song'), findsOneWidget);
      expect(source.showsSpotify, isFalse);

      await tester.tap(find.byTooltip('Open now playing'));
      await _settleUi(tester);
      expect(tester.takeException(), isNull);
      final fullscreen = find.byType(NowPlayingView);
      expect(fullscreen, findsOneWidget);
      Finder inFullscreen(Finder matching) =>
          find.descendant(of: fullscreen, matching: matching);
      expect(inFullscreen(find.text('Video Song')), findsOneWidget);
      expect(inFullscreen(find.text('Kanal')), findsOneWidget);
      expect(inFullscreen(find.text('YouTube')), findsOneWidget);
      expect(find.text('Single track'), findsNothing);
      expect(find.text('Album'), findsNothing);
      expect(inFullscreen(find.text('Lyrics')), findsOneWidget);

      // Lyrics open inline in the cover area and explain that YouTube videos
      // have no lyrics.
      final lyricsButton = inFullscreen(
        find.byKey(const Key('now-playing-lyrics')),
      );
      await tester.ensureVisible(lyricsButton);
      await tester.pump();
      await tester.tap(lyricsButton);
      await _settleUi(tester);
      expect(tester.takeException(), isNull);
      expect(
        inFullscreen(find.byKey(const Key('now-playing-inline-lyrics'))),
        findsOneWidget,
      );
      expect(find.byType(Dialog), findsNothing);
      expect(
        inFullscreen(find.text('No lyrics for YouTube videos.')),
        findsOneWidget,
      );
      await tester.tap(
        inFullscreen(find.byKey(const Key('now-playing-lyrics-close'))),
      );
      await _settleUi(tester);
      expect(
        inFullscreen(find.byKey(const Key('now-playing-inline-lyrics'))),
        findsNothing,
      );
      expect(tester.takeException(), isNull);

      // The controls drive the YouTube track like a local one.
      await tester.tap(inFullscreen(find.byIcon(Icons.pause_rounded)));
      await _settleUi(tester);
      expect(player.playing, isFalse);
      await tester.tap(inFullscreen(find.byIcon(Icons.play_arrow_rounded)));
      await _settleUi(tester);
      expect(player.playing, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await _settleUi(tester);
      expect(find.byType(NowPlayingView), findsNothing);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets(
      'the local cover keeps showing MyCadence\'s playback while Spotify is connected',
      (tester) async {
        final api = _FakeSpotifyApi();
        final spotify = await _connect(api);
        addTearDown(spotify.dispose);
        final source = PlaybackSourceController();
        addTearDown(source.dispose);
        final player = await _pumpBar(tester, spotify: spotify, source: source);
        await player.playTracks(<Track>[_localTrack('C:/Musik/Lied.mp3')]);
        await _settleUi(tester);
        expect(find.text('Lied'), findsOneWidget);
        expect(source.showsSpotify, isFalse);

        await tester.tap(find.byTooltip('Open now playing'));
        await _settleUi(tester);
        final fullscreen = find.byType(NowPlayingView);
        expect(fullscreen, findsOneWidget);
        expect(
          find.descendant(of: fullscreen, matching: find.text('Lied')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: fullscreen, matching: find.text('Song A')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('spotify-now-playing-toggle')),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
        await _unmount(tester);
      },
    );
  });

  testWidgets('transport shortcuts seek, change volume and mute', (
    tester,
  ) async {
    final api = _FakeSpotifyApi();
    final shell = await _pumpShell(tester, api);
    final path = p.join(shell.tempPath, 'song.mp3');
    File(path).writeAsStringSync('');
    await shell.player.playTracks(<Track>[_localTrack(path)]);
    await _settleUi(tester);
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    expect(shell.player.currentTrack?.title, 'Lied');

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await _settleUi(tester, frames: 2);
    expect(shell.player.position, const Duration(seconds: 5));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await _settleUi(tester, frames: 2);
    expect(shell.player.position, const Duration(seconds: 10));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await _settleUi(tester, frames: 2);
    expect(shell.player.position, const Duration(seconds: 40));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await _settleUi(tester, frames: 2);
    expect(shell.player.position, const Duration(seconds: 35));

    shell.player.setVolume(0.5);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    expect(shell.player.volume, closeTo(0.55, 0.0001));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    expect(shell.player.volume, closeTo(0.5, 0.0001));
    await tester.sendKeyEvent(LogicalKeyboardKey.keyM);
    expect(shell.player.muted, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyM);
    expect(shell.player.volume, closeTo(0.5, 0.0001));

    // The same keys work in the full-window Now playing view.
    await tester.tap(find.byTooltip('Open now playing'));
    await _settleUi(tester);
    expect(find.byType(NowPlayingView), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await _settleUi(tester, frames: 2);
    expect(shell.player.position, const Duration(seconds: 40));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    expect(shell.player.volume, closeTo(0.45, 0.0001));
    await tester.sendKeyEvent(LogicalKeyboardKey.keyM);
    expect(shell.player.muted, isTrue);
    expect(tester.takeException(), isNull);
    await _unmount(tester);
    await _settle();
  });
}
