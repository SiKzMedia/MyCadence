import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mycadence/core/app_theme.dart';
import 'package:mycadence/models/app_settings.dart';
import 'package:mycadence/models/spotify.dart';
import 'package:mycadence/models/track.dart';
import 'package:mycadence/services/audio_analysis.dart';
import 'package:mycadence/state/library_controller.dart';
import 'package:mycadence/state/playback_source_controller.dart';
import 'package:mycadence/state/player_controller.dart';
import 'package:mycadence/state/spotify_controller.dart';
import 'package:mycadence/ui/widgets/now_playing_pulse.dart';
import 'package:mycadence/ui/widgets/now_playing_view.dart';

import 'support/fake_playback_engine.dart';

const Key _pulseKey = Key('now-playing-pulse');

Track _track(String title) {
  final slug = title.toLowerCase();
  return Track(
    path: 'C:/music/$slug.mp3',
    title: title,
    artist: 'Artist',
    albumTag: 'Album $title',
    albumArtistTag: 'Artist',
    coverPath: null,
    duration: const Duration(minutes: 3),
    year: 2024,
    trackNumber: null,
    discNumber: null,
    genre: null,
    sizeBytes: 1024,
    modifiedAt: DateTime(2024, 1, 1),
    rootFolder: 'C:/music',
  );
}

/// Minimal library stub: Now Playing only asks for the favourite flag.
class _FakeLibrary extends ChangeNotifier implements LibraryController {
  @override
  bool isFavorite(Track track) => false;

  @override
  void toggleFavorite(Track track) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Minimal Spotify controller stub for the Now Playing view.
class _FakeSpotify extends ChangeNotifier implements SpotifyController {
  _FakeSpotify(this.playback, {this.volumePercent = 40});

  @override
  SpotifyPlayback? playback;

  @override
  int? volumePercent;

  @override
  bool commandBusy = false;

  @override
  List<SpotifyDevice> devices = const <SpotifyDevice>[];

  @override
  SpotifyDevice? selectedDevice;

  @override
  bool freePlan = false;

  @override
  bool get canSetVolume => volumePercent != null;

  @override
  Duration get liveProgress => const Duration(seconds: 12);

  @override
  Future<void> refreshDevices() async {}

  void update({SpotifyPlayback? playback, int? volumePercent}) {
    if (playback != null) this.playback = playback;
    if (volumePercent != null) this.volumePercent = volumePercent;
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAudioSource implements AudioAnalysisSource {
  final StreamController<AudioLevelSample> _controller =
      StreamController<AudioLevelSample>.broadcast(sync: true);
  int starts = 0;
  int stops = 0;

  @override
  Stream<AudioLevelSample> get samples => _controller.stream;

  @override
  Future<void> start() async {
    starts++;
  }

  @override
  Future<void> stop() async {
    stops++;
  }

  @override
  Future<void> ensureStarted() async {
    starts++;
  }

  void emit({required double level, required double bass}) {
    _controller.add(AudioLevelSample(level: level, bass: bass));
  }

  Future<void> close() => _controller.close();
}

Future<void> _pumpPulse(
  WidgetTester tester, {
  required _FakeAudioSource audioSource,
  required bool playing,
}) async {
  const size = Size(800, 600);
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      theme: buildAppTheme(),
      home: MediaQuery(
        data: const MediaQueryData(size: size),
        child: SizedBox.expand(
          child: NowPlayingPulse(
            key: _pulseKey,
            seed: 'pulse-test-seed',
            playing: playing,
            volume: 0.85,
            tempo: 1,
            audioSource: audioSource,
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

Future<PlayerController> _player() async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final player = PlayerController(FakePlaybackEngine());
  addTearDown(player.dispose);
  await player.ready;
  await player.playTracks(<Track>[_track('Alpha')]);
  expect(player.playing, isTrue);
  return player;
}

Future<void> _pumpLocal(
  WidgetTester tester,
  PlayerController player, {
  Size size = const Size(1400, 900),
  bool reduceSystemMotion = false,
  AudioAnalysisSource? audioSource,
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MultiProvider(
      providers: <ChangeNotifierProvider<dynamic>>[
        ChangeNotifierProvider<PlayerController>.value(value: player),
        ChangeNotifierProvider<LibraryController>.value(value: _FakeLibrary()),
        ChangeNotifierProvider<PlaybackSourceController>(
          create: (_) => PlaybackSourceController(),
        ),
      ],
      child: MaterialApp(
        theme: buildAppTheme(),
        home: MediaQuery(
          data: MediaQueryData(
            size: size,
            disableAnimations: reduceSystemMotion,
          ),
          child: NowPlayingView(audioSource: audioSource),
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    AppLook.coverShape = CoverShape.rounded;
    AppLook.design = UiDesign.minimal;
    AppMotion.enabled = true;
    AppMotion.pace = 1.0;
    AppLook.audioReactive = true;
    AppLook.audioPulseStrength = 0.7;
    AppLook.audioPulseSmoothness = 0.4;
    AppLook.audioPulseBeatSensitivity = 0.5;
  });

  tearDown(() {
    AppLook.coverShape = CoverShape.rounded;
    AppLook.design = UiDesign.minimal;
    AppMotion.enabled = true;
    AppMotion.pace = 1.0;
    AppLook.audioReactive = true;
    AppLook.audioPulseStrength = 0.7;
    AppLook.audioPulseSmoothness = 0.4;
    AppLook.audioPulseBeatSensitivity = 0.5;
  });

  testWidgets('pulse follows local playback, volume, tempo and track changes', (
    tester,
  ) async {
    final player = await _player();
    await _pumpLocal(tester, player);

    final finder = find.byKey(_pulseKey);
    expect(finder, findsOneWidget);
    final state = tester.state<NowPlayingPulseState>(finder);
    NowPlayingPulse pulse() => tester.widget<NowPlayingPulse>(finder);

    expect(pulse().seed, _track('Alpha').coverSeed);
    expect(pulse().volume, closeTo(0.85, 0.001));
    expect(state.pulsePeriod, const Duration(milliseconds: 1200));
    expect(state.isPulsing, isTrue);
    expect(state.pulseValue, 0);

    await tester.pump(const Duration(milliseconds: 300));
    final first = state.pulseValue;
    expect(first, greaterThan(0));

    // Pausing freezes the pulse at its current position.
    await player.togglePlay();
    await tester.pump();
    expect(player.playing, isFalse);
    expect(state.isPulsing, isFalse);
    final pausedAt = state.pulseValue;
    expect(pausedAt, first);
    await tester.pump(const Duration(seconds: 1));
    expect(state.pulseValue, pausedAt);

    // Resuming continues from the paused position.
    await player.togglePlay();
    await tester.pump();
    expect(state.isPulsing, isTrue);
    await tester.pump(const Duration(milliseconds: 300));
    expect(state.pulseValue, greaterThan(pausedAt));

    // Changing the volume updates the pulse strength without restarting it.
    player.setVolume(0.2);
    await tester.pump();
    expect(pulse().volume, closeTo(0.2, 0.001));
    expect(state.isPulsing, isTrue);

    // Muting stops and hides the pulse; unmuting starts it again.
    player.toggleMute();
    await tester.pump();
    expect(pulse().volume, 0);
    expect(state.isPulsing, isFalse);
    expect(state.pulseValue, 0);
    await tester.pump(const Duration(milliseconds: 500));
    expect(state.pulseValue, 0);
    player.toggleMute();
    await tester.pump();
    expect(pulse().volume, closeTo(0.2, 0.001));
    expect(state.isPulsing, isTrue);
    await tester.pump(const Duration(milliseconds: 300));
    expect(state.pulseValue, greaterThan(0));

    // A faster tempo shortens the pulse period.
    await player.setTempo(1.25);
    await tester.pump();
    expect(pulse().tempo, closeTo(1.25, 0.001));
    expect(state.pulsePeriod, const Duration(milliseconds: 960));
    expect(state.isPulsing, isTrue);

    // A new track resets the phase and brings its own cover colours.
    await player.playTracks(<Track>[_track('Beta')]);
    await tester.pump();
    expect(pulse().seed, _track('Beta').coverSeed);
    expect(pulse().volume, closeTo(0.2, 0.001));
    final nextState = tester.state<NowPlayingPulseState>(finder);
    expect(nextState.pulseValue, 0);
    expect(nextState.isPulsing, isTrue);
    await tester.pump(const Duration(milliseconds: 300));
    expect(nextState.pulseValue, greaterThan(0));
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('pulse stays still when animations are disabled or reduced', (
    tester,
  ) async {
    final player = await _player();
    AppMotion.enabled = false;
    await _pumpLocal(tester, player);

    final finder = find.byKey(_pulseKey);
    expect(finder, findsOneWidget);
    final state = tester.state<NowPlayingPulseState>(finder);
    expect(state.isPulsing, isFalse);
    expect(state.pulseValue, 0);
    await tester.pump(const Duration(seconds: 1));
    expect(state.isPulsing, isFalse);
    expect(state.pulseValue, 0);

    // The system reduce-motion setting stops the pulse as well.
    await tester.pumpWidget(const SizedBox.shrink());
    AppMotion.enabled = true;
    await _pumpLocal(tester, player, reduceSystemMotion: true);
    final reduced = tester.state<NowPlayingPulseState>(find.byKey(_pulseKey));
    expect(reduced.isPulsing, isFalse);
    expect(reduced.pulseValue, 0);
    await tester.pump(const Duration(seconds: 1));
    expect(reduced.isPulsing, isFalse);
    expect(reduced.pulseValue, 0);

    // The motion pace setting slows the pulse down.
    await tester.pumpWidget(const SizedBox.shrink());
    AppMotion.pace = 1.35;
    await _pumpLocal(tester, player);
    final calm = tester.state<NowPlayingPulseState>(find.byKey(_pulseKey));
    expect(calm.pulsePeriod, const Duration(milliseconds: 1620));
    expect(calm.isPulsing, isTrue);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('pulse follows Spotify playback and its device volume', (
    tester,
  ) async {
    const trackA = SpotifyTrack(
      id: 'track-a',
      uri: 'spotify:track:track-a',
      title: 'Song A',
      artists: <String>['Artist A'],
      album: 'Album A',
      duration: Duration(minutes: 3),
    );
    const trackB = SpotifyTrack(
      id: 'track-b',
      uri: 'spotify:track:track-b',
      title: 'Song B',
      artists: <String>['Artist B'],
      album: 'Album B',
      duration: Duration(minutes: 3),
    );
    const device = SpotifyDevice(
      id: 'pc-1',
      name: 'PC',
      type: 'Computer',
      isActive: true,
      volumePercent: 40,
      supportsVolume: true,
    );
    const playingA = SpotifyPlayback(
      isPlaying: true,
      track: trackA,
      device: device,
      progress: Duration(seconds: 12),
      duration: Duration(minutes: 3),
    );
    const pausedA = SpotifyPlayback(
      isPlaying: false,
      track: trackA,
      device: device,
      progress: Duration(seconds: 15),
      duration: Duration(minutes: 3),
    );
    const playingB = SpotifyPlayback(
      isPlaying: true,
      track: trackB,
      device: device,
      progress: Duration.zero,
      duration: Duration(minutes: 3),
    );
    final spotify = _FakeSpotify(playingA, volumePercent: 40);
    addTearDown(spotify.dispose);
    final source = _FakeAudioSource();
    addTearDown(source.close);

    const size = Size(1400, 900);
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MultiProvider(
        providers: <ChangeNotifierProvider<dynamic>>[
          ChangeNotifierProvider<SpotifyController>.value(value: spotify),
        ],
        child: MaterialApp(
          theme: buildAppTheme(),
          home: MediaQuery(
            data: const MediaQueryData(size: size),
            child: NowPlayingView(
              source: PlaybackSource.spotify,
              audioSource: source,
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final finder = find.byKey(_pulseKey);
    expect(finder, findsOneWidget);
    final state = tester.state<NowPlayingPulseState>(finder);
    NowPlayingPulse pulse() => tester.widget<NowPlayingPulse>(finder);
    expect(pulse().seed, trackA.coverSeed);
    expect(pulse().volume, closeTo(0.4, 0.001));
    expect(pulse().analyzeOutput, isTrue);
    expect(state.isPulsing, isTrue);
    expect(state.pulseValue, 0);
    expect(source.starts, 1);

    await tester.pump(const Duration(milliseconds: 300));
    final first = state.pulseValue;
    expect(first, greaterThan(0));

    source.emit(level: 0.3, bass: 0.2);
    await tester.pump(const Duration(milliseconds: 40));
    expect(state.isAudioLive, isTrue);
    expect(state.audioLevel, greaterThan(0.5));

    // Pausing Spotify stops the pulse and the audio monitor.
    spotify.update(playback: pausedA);
    await tester.pump();
    expect(pulse().playing, isFalse);
    expect(state.isPulsing, isFalse);
    expect(source.stops, 1);
    final pausedAt = state.pulseValue;
    await tester.pump(const Duration(seconds: 1));
    expect(state.pulseValue, pausedAt);

    // Resuming with a new track and a louder device restarts both.
    spotify.update(playback: playingB, volumePercent: 80);
    await tester.pump();
    expect(pulse().playing, isTrue);
    expect(pulse().seed, trackB.coverSeed);
    expect(pulse().volume, closeTo(0.8, 0.001));
    expect(state.pulseValue, 0);
    expect(state.isPulsing, isTrue);
    expect(source.starts, 2);
    await tester.pump(const Duration(milliseconds: 300));
    expect(state.pulseValue, greaterThan(0));

    // A remote Spotify device cannot be heard by the PC loopback: the pulse
    // stops the monitor and uses its fallback breathing.
    const remoteDevice = SpotifyDevice(
      id: 'phone-1',
      name: 'Phone',
      type: 'Smartphone',
      isActive: true,
      volumePercent: 50,
      supportsVolume: true,
    );
    const playingRemote = SpotifyPlayback(
      isPlaying: true,
      track: trackB,
      device: remoteDevice,
      progress: Duration.zero,
      duration: Duration(minutes: 3),
    );
    spotify.update(playback: playingRemote, volumePercent: 50);
    await tester.pump();
    expect(pulse().playing, isTrue);
    expect(pulse().analyzeOutput, isFalse);
    expect(state.isPulsing, isTrue);
    expect(state.isAudioLive, isFalse);
    expect(source.stops, 2);
    final fallbackAt = state.pulseValue;
    source.emit(level: 0.4, bass: 0.4);
    await tester.pump(const Duration(milliseconds: 300));
    expect(state.isAudioLive, isFalse);
    expect(state.audioLevel, 0);
    expect(state.pulseValue, isNot(fallbackAt));
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('pulse follows measured audio level and beats', (tester) async {
    final source = _FakeAudioSource();
    addTearDown(source.close);
    await _pumpPulse(tester, audioSource: source, playing: true);

    final finder = find.byKey(_pulseKey);
    final state = tester.state<NowPlayingPulseState>(finder);
    expect(source.starts, 1);
    expect(state.isPulsing, isTrue);
    expect(state.isAudioLive, isFalse);
    expect(state.beatCount, 0);

    Future<void> feed(double level, double bass) async {
      source.emit(level: level, bass: bass);
      await tester.pump(const Duration(milliseconds: 40));
    }

    // A steady quiet baseline raises the live level without beats.
    for (var i = 0; i < 10; i++) {
      await feed(0.06, 0.04);
    }
    expect(state.isAudioLive, isTrue);
    final baseline = state.audioLevel;
    expect(baseline, greaterThan(0.45));
    expect(state.audioBass, greaterThan(0.4));
    expect(state.beatCount, 0);

    // Quiet audio lowers the glow level.
    for (var i = 0; i < 8; i++) {
      await feed(0.012, 0.006);
    }
    expect(state.audioLevel, lessThan(baseline - 0.12));

    // Loud audio raises it again.
    for (var i = 0; i < 12; i++) {
      await feed(0.5, 0.1);
    }
    expect(state.audioLevel, greaterThan(baseline + 0.15));
    expect(state.audioBass, greaterThan(0.5));

    // Regular bass kicks flash the beat envelope and are counted.
    for (var i = 0; i < 10; i++) {
      await feed(0.05, 0.03);
    }
    final beatsBefore = state.beatCount;
    var beats = 0;
    for (var cycle = 0; cycle < 4; cycle++) {
      for (var i = 0; i < 12; i++) {
        await feed(0.05, 0.03);
      }
      final before = state.beatCount;
      await feed(0.6, 0.5);
      if (state.beatCount > before) beats++;
      if (cycle == 0) expect(state.beatValue, greaterThan(0.5));
    }
    expect(beats, 4);
    expect(state.beatCount - beatsBefore, 4);

    // Without new kicks the beat envelope fades back down.
    for (var i = 0; i < 10; i++) {
      await feed(0.05, 0.03);
    }
    expect(state.beatValue, lessThan(0.15));

    // Pausing stops the source and freezes the live values.
    final levelBeforePause = state.audioLevel;
    final beatBeforePause = state.beatValue;
    await _pumpPulse(tester, audioSource: source, playing: false);
    expect(source.stops, 1);
    expect(state.isPulsing, isFalse);
    await tester.pump(const Duration(seconds: 1));
    expect(state.audioLevel, levelBeforePause);
    expect(state.beatValue, beatBeforePause);

    // Resuming restarts the source and follows new samples again.
    await _pumpPulse(tester, audioSource: source, playing: true);
    expect(source.starts, 2);
    expect(state.isPulsing, isTrue);
    await feed(0.012, 0.006);
    expect(state.isAudioLive, isTrue);
    expect(state.audioLevel, lessThan(levelBeforePause));

    await tester.pumpWidget(const SizedBox.shrink());
    expect(source.stops, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Now Playing starts and stops audio analysis with playback', (
    tester,
  ) async {
    final player = await _player();
    final source = _FakeAudioSource();
    addTearDown(source.close);
    await _pumpLocal(tester, player, audioSource: source);

    final finder = find.byKey(_pulseKey);
    final state = tester.state<NowPlayingPulseState>(finder);
    expect(source.starts, 1);
    source.emit(level: 0.3, bass: 0.2);
    await tester.pump(const Duration(milliseconds: 40));
    expect(state.isAudioLive, isTrue);
    expect(state.audioLevel, greaterThan(0.5));

    await player.togglePlay();
    await tester.pump();
    expect(source.stops, 1);
    expect(state.isPulsing, isFalse);

    await player.togglePlay();
    await tester.pump();
    expect(source.starts, 2);
    expect(state.isPulsing, isTrue);

    await tester.pumpWidget(const SizedBox.shrink());
    expect(source.stops, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('pulse falls back when audio stays silent and resumes on sound', (
    tester,
  ) async {
    final source = _FakeAudioSource();
    addTearDown(source.close);
    await _pumpPulse(tester, audioSource: source, playing: true);
    final state = tester.state<NowPlayingPulseState>(find.byKey(_pulseKey));

    Future<void> feed(double level, double bass) async {
      source.emit(level: level, bass: bass);
      await tester.pump(const Duration(milliseconds: 40));
    }

    for (var i = 0; i < 10; i++) {
      await feed(0.06, 0.04);
    }
    expect(state.isAudioLive, isTrue);
    expect(state.audioLevel, greaterThan(0.4));

    // Sustained silence sends the pulse back to its fallback breathing.
    for (var i = 0; i < 45; i++) {
      await feed(0, 0);
    }
    expect(state.isAudioLive, isFalse);
    expect(state.audioLevel, 0);
    expect(state.beatCount, 0);
    expect(state.isPulsing, isTrue);
    final fallbackAt = state.pulseValue;
    await tester.pump(const Duration(milliseconds: 300));
    expect(state.pulseValue, isNot(fallbackAt));

    // Sound coming back switches to live analysis again.
    await feed(0.3, 0.2);
    expect(state.isAudioLive, isTrue);
    expect(state.audioLevel, greaterThan(0.5));
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('pulse retries the audio capture after samples stop', (
    tester,
  ) async {
    final source = _FakeAudioSource();
    addTearDown(source.close);
    await _pumpPulse(tester, audioSource: source, playing: true);
    final state = tester.state<NowPlayingPulseState>(find.byKey(_pulseKey));
    expect(source.starts, 1);

    for (var i = 0; i < 6; i++) {
      source.emit(level: 0.2, bass: 0.1);
      await tester.pump(const Duration(milliseconds: 40));
    }
    expect(state.isAudioLive, isTrue);

    // Without samples the pulse falls back after 350 ms and retries the
    // capture only after the 2 s cooldown.
    await tester.pump(const Duration(milliseconds: 400));
    expect(state.isAudioLive, isFalse);
    expect(state.isPulsing, isTrue);
    expect(source.starts, 1);
    await tester.pump(const Duration(milliseconds: 1500));
    expect(source.starts, 2);
    expect(state.isAudioLive, isFalse);

    source.emit(level: 0.2, bass: 0.1);
    await tester.pump(const Duration(milliseconds: 40));
    expect(state.isAudioLive, isTrue);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'pulse can switch off audio reaction and falls back to breathing',
    (tester) async {
      final source = _FakeAudioSource();
      addTearDown(source.close);
      AppLook.audioReactive = false;
      await _pumpPulse(tester, audioSource: source, playing: true);

      final state = tester.state<NowPlayingPulseState>(find.byKey(_pulseKey));
      expect(source.starts, 0);
      expect(state.isAudioLive, isFalse);
      expect(state.isPulsing, isTrue);

      source.emit(level: 0.4, bass: 0.3);
      await tester.pump(const Duration(milliseconds: 40));
      expect(state.isAudioLive, isFalse);
      expect(state.audioLevel, 0);

      final at = state.pulseValue;
      await tester.pump(const Duration(milliseconds: 300));
      expect(state.pulseValue, isNot(at));
      await tester.pumpWidget(const SizedBox.shrink());
      expect(source.stops, 0);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('zero strength uses calm breathing without audio capture', (
    tester,
  ) async {
    final source = _FakeAudioSource();
    addTearDown(source.close);
    AppLook.audioPulseStrength = 0;
    await _pumpPulse(tester, audioSource: source, playing: true);

    final state = tester.state<NowPlayingPulseState>(find.byKey(_pulseKey));
    expect(source.starts, 0);
    expect(state.isAudioLive, isFalse);
    expect(state.reactionGain, 0);
    expect(state.isPulsing, isTrue);

    source.emit(level: 0.4, bass: 0.3);
    await tester.pump(const Duration(milliseconds: 40));
    expect(state.isAudioLive, isFalse);
    expect(state.audioLevel, 0);

    final at = state.pulseValue;
    await tester.pump(const Duration(milliseconds: 300));
    expect(state.pulseValue, isNot(at));
    await tester.pumpWidget(const SizedBox.shrink());
    expect(source.stops, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('pulse strength scales the live reaction', (tester) async {
    Future<double> gainAt(double strength) async {
      AppLook.audioPulseStrength = strength;
      final source = _FakeAudioSource();
      await _pumpPulse(tester, audioSource: source, playing: true);
      final gain = tester
          .state<NowPlayingPulseState>(find.byKey(_pulseKey))
          .reactionGain;
      await tester.pumpWidget(const SizedBox.shrink());
      await source.close();
      return gain;
    }

    expect(await gainAt(0.7), closeTo(1, 0.001));
    expect(await gainAt(0.35), closeTo(0.5, 0.001));
    expect(await gainAt(1), closeTo(1.4286, 0.001));
    expect(await gainAt(0), 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('pulse smoothness changes how fast the glow follows a jump', (
    tester,
  ) async {
    Future<double> levelAfterJump(double smoothness) async {
      AppLook.audioPulseSmoothness = smoothness;
      final source = _FakeAudioSource();
      await _pumpPulse(tester, audioSource: source, playing: true);
      for (var i = 0; i < 8; i++) {
        source.emit(level: 0.06, bass: 0.04);
        await tester.pump(const Duration(milliseconds: 40));
      }
      source.emit(level: 0.5, bass: 0.1);
      await tester.pump(const Duration(milliseconds: 40));
      final level = tester
          .state<NowPlayingPulseState>(find.byKey(_pulseKey))
          .audioLevel;
      await tester.pumpWidget(const SizedBox.shrink());
      await source.close();
      return level;
    }

    final direct = await levelAfterJump(0);
    final soft = await levelAfterJump(1);
    expect(direct, greaterThan(soft + 0.03));
    expect(tester.takeException(), isNull);
  });

  testWidgets('pulse beat sensitivity follows the setting', (tester) async {
    Future<int> beatsAt(double sensitivity) async {
      AppLook.audioPulseBeatSensitivity = sensitivity;
      final source = _FakeAudioSource();
      await _pumpPulse(tester, audioSource: source, playing: true);
      for (var i = 0; i < 10; i++) {
        source.emit(level: 0.06, bass: 0.04);
        await tester.pump(const Duration(milliseconds: 40));
      }
      source.emit(level: 0.2, bass: 0.18);
      await tester.pump(const Duration(milliseconds: 40));
      final beats = tester
          .state<NowPlayingPulseState>(find.byKey(_pulseKey))
          .beatCount;
      await tester.pumpWidget(const SizedBox.shrink());
      await source.close();
      return beats;
    }

    expect(await beatsAt(0), 0);
    expect(await beatsAt(1), 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('phone layout keeps the pulse full screen without overflow', (
    tester,
  ) async {
    const size = Size(390, 844);
    final player = await _player();
    await _pumpLocal(tester, player, size: size);

    final finder = find.byKey(_pulseKey);
    expect(finder, findsOneWidget);
    expect(tester.getSize(finder), size);
    final state = tester.state<NowPlayingPulseState>(finder);
    expect(state.isPulsing, isTrue);
    await tester.pump(const Duration(milliseconds: 300));
    expect(state.pulseValue, greaterThan(0));
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
