import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:mycadence/core/app_theme.dart';
import 'package:mycadence/models/app_settings.dart';
import 'package:mycadence/models/equalizer.dart';
import 'package:mycadence/models/playback_effects.dart';
import 'package:mycadence/models/track.dart';
import 'package:mycadence/state/library_controller.dart';
import 'package:mycadence/state/playback_source_controller.dart';
import 'package:mycadence/state/player_controller.dart';
import 'package:mycadence/state/spotify_controller.dart';
import 'package:mycadence/ui/widgets/playback_effects_panel.dart';
import 'package:mycadence/ui/widgets/player_bar.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_playback_engine.dart';

Track _effectTrack(String title) {
  return Track(
    path: 'C:/music/${title.toLowerCase()}.mp3',
    title: title,
    artist: 'Artist',
    albumTag: 'Album',
    albumArtistTag: 'Artist',
    coverPath: null,
    duration: const Duration(minutes: 2),
    year: 2024,
    trackNumber: null,
    discNumber: null,
    genre: null,
    sizeBytes: 1024,
    modifiedAt: DateTime(2024, 1, 1),
    rootFolder: 'C:/music',
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Playback effect filters', () {
    test('pitch filter resamples first and shifts the rate', () {
      expect(buildPitchFilter(0), '');
      expect(
        buildPitchFilter(12),
        'aresample=44100,asetrate=88200,aresample=44100',
      );
      expect(
        buildPitchFilter(-12),
        'aresample=44100,asetrate=22050,aresample=44100',
      );
      expect(buildPitchFilter(100), buildPitchFilter(12));
      expect(buildPitchFilter(-100), buildPitchFilter(-12));
    });

    test('reverb filter grows with the amount', () {
      expect(buildReverbFilter(0), '');
      expect(buildReverbFilter(0.6), 'aecho=0.8:0.88:78:0.41');
      expect(buildReverbFilter(1), 'aecho=0.8:0.88:100:0.55');
      expect(buildReverbFilter(2), buildReverbFilter(1));
      expect(buildReverbFilter(-1), '');
    });

    test('engine speed compensates the speed change of the pitch shift', () {
      expect(effectiveEngineSpeed(pitchSemitones: 0, tempo: 1), 1.0);
      expect(
        effectiveEngineSpeed(pitchSemitones: 0, tempo: 0.85),
        closeTo(0.85, 1e-9),
      );
      // One octave up doubles the speed, so the engine plays at half speed
      // for tempo 1 and the pitch stays one octave higher.
      expect(
        effectiveEngineSpeed(pitchSemitones: 12, tempo: 1),
        closeTo(0.5, 1e-9),
      );
      expect(
        effectiveEngineSpeed(pitchSemitones: -12, tempo: 1),
        closeTo(2.0, 1e-9),
      );
      // One octave down already halves the speed, so tempo 0.5 needs the
      // engine's normal speed; tempo 0.5 with an octave up needs a quarter.
      expect(
        effectiveEngineSpeed(pitchSemitones: -12, tempo: 0.5),
        closeTo(1.0, 1e-9),
      );
      expect(
        effectiveEngineSpeed(pitchSemitones: 12, tempo: 0.5),
        closeTo(0.25, 1e-9),
      );
    });

    test('presets match only their own values', () {
      const slowed = PlaybackEffectPreset.slowedReverb;
      expect(
        slowed.matches(pitchSemitones: -2, tempo: 0.85, reverb: 0.6),
        isTrue,
      );
      expect(
        slowed.matches(pitchSemitones: 0, tempo: 0.85, reverb: 0.6),
        isFalse,
      );
      expect(
        PlaybackEffectPreset.neutral.matches(
          pitchSemitones: 0,
          tempo: 1,
          reverb: 0,
        ),
        isTrue,
      );
    });

    test('formatters show sign, tempo and percent', () {
      expect(formatPitchSemitones(0), '0');
      expect(formatPitchSemitones(2), '+2');
      expect(formatPitchSemitones(-1.5), '-1.5');
      expect(formatTempo(0.85), '0.85×');
      expect(formatTempo(9), '1.50×');
      expect(formatReverb(0.6), '60 %');
    });
  });

  group('PlayerController effects', () {
    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
    });

    test('applies pitch, tempo and reverb live and resets them', () async {
      final engine = FakePlaybackEngine();
      final player = PlayerController(engine);
      addTearDown(player.dispose);
      await player.ready;
      expect(player.effectsActive, isFalse);

      await player.applyEffectPreset(PlaybackEffectPreset.slowedReverb);
      expect(player.pitchSemitones, -2.0);
      expect(player.tempo, 0.85);
      expect(player.reverb, 0.6);
      expect(player.effectsActive, isTrue);
      final slowed = engine.audioFilters.last;
      expect(slowed, contains('asetrate=${(44100 * pitchRatio(-2)).round()}'));
      expect(slowed, contains('aecho='));
      expect(engine.speeds.last, closeTo(0.85 / pitchRatio(-2), 1e-9));

      // A tempo change only moves the engine speed, not the filter chain.
      await player.setTempo(1.0);
      expect(player.tempo, 1.0);
      expect(engine.speeds.last, closeTo(1.0 / pitchRatio(-2), 1e-9));
      expect(engine.audioFilters.last, slowed);

      await player.setReverb(0);
      expect(player.reverb, 0);
      expect(engine.audioFilters.last, isNot(contains('aecho=')));
      expect(engine.audioFilters.last, contains('asetrate='));

      await player.resetEffects();
      expect(player.effectsActive, isFalse);
      expect(player.pitchSemitones, 0);
      expect(player.tempo, 1.0);
      expect(player.reverb, 0);
      expect(engine.audioFilters.last, '');
      expect(engine.speeds.last, closeTo(1.0, 1e-9));
    });

    test('works together with the equalizer', () async {
      final engine = FakePlaybackEngine();
      final player = PlayerController(engine);
      addTearDown(player.dispose);
      await player.ready;

      await player.setEqualizer(
        enabled: true,
        gains: EqualizerPreset.bass.bands!,
      );
      await player.setPitch(2);
      final filter = engine.audioFilters.last;
      expect(filter, contains('asetrate='));
      expect(filter, contains('equalizer=f=31'));
      expect(
        filter.indexOf('asetrate='),
        lessThan(filter.indexOf('equalizer=')),
      );
      expect(engine.speeds.last, closeTo(1.0 / pitchRatio(2), 1e-9));

      await player.setEqualizer(enabled: false, gains: kFlatEqualizerBands);
      expect(engine.audioFilters.last, contains('asetrate='));
      expect(engine.audioFilters.last, isNot(contains('equalizer=')));
    });

    test('clamps values to the supported range and ignores repeats', () async {
      final engine = FakePlaybackEngine();
      final player = PlayerController(engine);
      addTearDown(player.dispose);
      await player.ready;

      await player.setPitch(99);
      expect(player.pitchSemitones, kMaxPitchSemitones);
      await player.setTempo(0.1);
      expect(player.tempo, kMinTempo);
      await player.setReverb(5);
      expect(player.reverb, kMaxReverb);

      final filters = engine.audioFilters.length;
      final speeds = engine.speeds.length;
      await player.setPitch(kMaxPitchSemitones);
      await player.setTempo(kMinTempo);
      await player.setReverb(kMaxReverb);
      expect(engine.audioFilters.length, filters);
      expect(engine.speeds.length, speeds);
    });

    test('engine errors do not throw and the next change retries', () async {
      final engine = FakePlaybackEngine();
      final player = PlayerController(engine);
      addTearDown(player.dispose);
      await player.ready;

      await player.setReverb(0.5);
      expect(engine.audioFilters, hasLength(1));
      engine.failAudioFilter = true;
      await player.setReverb(1);
      expect(engine.audioFilters, hasLength(1));
      engine.failAudioFilter = false;
      await player.setReverb(0.2);
      expect(engine.audioFilters, hasLength(2));
      expect(engine.audioFilters.last, 'aecho=0.8:0.88:56:0.27');
    });

    test('keeps filter and tempo when a track starts or advances', () async {
      final engine = FakePlaybackEngine();
      final player = PlayerController(engine);
      addTearDown(player.dispose);
      await player.ready;

      await player.applyEffectPreset(PlaybackEffectPreset.slowedReverb);
      final filter = engine.audioFilters.last;
      final speed = engine.speeds.last;

      await player.playTracks([_effectTrack('one'), _effectTrack('two')]);
      await pumpEventQueue();
      final filtersAfterOpen = engine.audioFilters.length;
      final speedsAfterOpen = engine.speeds.length;
      expect(filtersAfterOpen, greaterThan(1));
      expect(engine.audioFilters.last, filter);
      expect(speedsAfterOpen, greaterThan(1));
      expect(engine.speeds.last, closeTo(speed, 1e-9));

      // Gapless playback hands over to the next track without a gap.
      engine.emitAdvance();
      await pumpEventQueue();
      expect(player.currentTrack?.title, 'two');
      expect(engine.audioFilters, hasLength(filtersAfterOpen + 1));
      expect(engine.audioFilters.last, filter);
      expect(engine.speeds, hasLength(speedsAfterOpen + 1));
      expect(engine.speeds.last, closeTo(speed, 1e-9));
    });

    test('without effects nothing extra is sent when a track starts', () async {
      final engine = FakePlaybackEngine();
      final player = PlayerController(engine);
      addTearDown(player.dispose);
      await player.ready;

      await player.playTracks([_effectTrack('one'), _effectTrack('two')]);
      await pumpEventQueue();
      expect(engine.audioFilters, isEmpty);
      expect(engine.speeds, isEmpty);
    });
  });

  group('Effects panel in the player bar', () {
    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      AppColors.apply(design: UiDesign.classic);
      AppLook.design = UiDesign.classic;
    });

    tearDown(() {
      AppColors.apply(design: UiDesign.classic);
      AppLook.design = UiDesign.classic;
    });

    testWidgets(
      'opens from the bar, applies presets and sliders and moves with the mouse',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final engine = FakePlaybackEngine();
        final player = PlayerController(engine);
        addTearDown(player.dispose);
        await player.ready;
        final library = LibraryController();
        addTearDown(library.dispose);
        final source = PlaybackSourceController();
        addTearDown(source.dispose);
        final spotify = SpotifyController();
        addTearDown(spotify.dispose);

        await tester.pumpWidget(
          MultiProvider(
            providers: <ChangeNotifierProvider<dynamic>>[
              ChangeNotifierProvider<PlayerController>.value(value: player),
              ChangeNotifierProvider<SpotifyController>.value(value: spotify),
              ChangeNotifierProvider<PlaybackSourceController>.value(
                value: source,
              ),
              ChangeNotifierProvider<LibraryController>.value(value: library),
            ],
            child: MaterialApp(
              theme: buildAppTheme(),
              home: const Scaffold(
                body: Align(
                  alignment: Alignment.bottomCenter,
                  child: PlayerBar(),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final button = find.byKey(const Key('effects-button'));
        expect(button, findsOneWidget);
        expect(find.byTooltip('Pitch, BPM & reverb'), findsOneWidget);
        await tester.tap(button);
        await tester.pumpAndSettle();

        expect(find.byType(PlaybackEffectsPanel), findsOneWidget);
        expect(find.text('Pitch & BPM'), findsOneWidget);
        expect(find.byKey(const Key('effects-pitch')), findsOneWidget);
        expect(find.byKey(const Key('effects-bpm')), findsOneWidget);
        expect(find.byKey(const Key('effects-reverb')), findsOneWidget);

        // The Slowed + Reverb preset applies at once.
        await tester.tap(
          find.byKey(const ValueKey<String>('effect-preset-slowedReverb')),
        );
        await tester.pumpAndSettle();
        expect(player.pitchSemitones, -2.0);
        expect(player.tempo, 0.85);
        expect(player.reverb, 0.6);
        expect(engine.audioFilters.last, contains('aecho='));
        expect(engine.speeds.last, closeTo(0.85 / pitchRatio(-2), 1e-9));
        expect(find.text('-2 st'), findsOneWidget);
        expect(find.text('0.85×'), findsOneWidget);
        expect(find.text('60 %'), findsOneWidget);

        // Sliders update the running playback directly.
        tester
            .widget<Slider>(find.byKey(const Key('effects-pitch')))
            .onChanged!(4);
        await tester.pumpAndSettle();
        expect(player.pitchSemitones, 4);
        tester.widget<Slider>(find.byKey(const Key('effects-bpm'))).onChanged!(
          1.2,
        );
        await tester.pumpAndSettle();
        expect(player.tempo, 1.2);
        tester
            .widget<Slider>(find.byKey(const Key('effects-reverb')))
            .onChanged!(0.2);
        await tester.pumpAndSettle();
        expect(player.reverb, closeTo(0.2, 1e-9));

        // The panel can be dragged freely with the mouse by its header.
        final anchor = find.byKey(
          const ValueKey<String>('effect-preset-neutral'),
        );
        final before = tester.getTopLeft(anchor);
        await tester.drag(
          find.byIcon(Icons.drag_indicator_rounded),
          const Offset(-120, -60),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pumpAndSettle();
        final after = tester.getTopLeft(anchor);
        expect(after.dx, lessThan(before.dx - 60));
        expect(after.dy, lessThan(before.dy - 20));

        // Tapping outside closes the panel.
        await tester.tapAt(const Offset(40, 40));
        await tester.pumpAndSettle();
        expect(find.byType(PlaybackEffectsPanel), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
