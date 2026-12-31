import 'dart:ui' show SemanticsAction;

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:mycadence/core/app_theme.dart';
import 'package:mycadence/core/l10n.dart';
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
    test('pitch filter uses scaletempo to keep the tempo', () {
      expect(buildPitchFilter(pitchSemitones: 0, tempo: 1), '');
      expect(buildPitchFilter(pitchSemitones: 0, tempo: 0.8), '');
      expect(
        buildPitchFilter(pitchSemitones: 12, tempo: 1),
        'scaletempo=scale=0.500000',
      );
      expect(
        buildPitchFilter(pitchSemitones: -12, tempo: 1),
        'scaletempo=scale=2.000000',
      );
      expect(
        buildPitchFilter(pitchSemitones: 2, tempo: 0.85),
        'scaletempo=scale=${(0.85 / pitchRatio(2)).toStringAsFixed(6)}',
      );
      expect(
        buildPitchFilter(pitchSemitones: 100, tempo: 1),
        buildPitchFilter(pitchSemitones: 12, tempo: 1),
      );
      expect(
        buildPitchFilter(pitchSemitones: -100, tempo: 1),
        buildPitchFilter(pitchSemitones: -12, tempo: 1),
      );
      expect(
        buildPitchFilter(pitchSemitones: 2, tempo: 99),
        buildPitchFilter(pitchSemitones: 2, tempo: 1.5),
      );
    });

    test('engine speed shifts pitch or keeps it for tempo only', () {
      expect(hasPitchShift(0), isFalse);
      expect(hasPitchShift(0.5), isTrue);
      expect(effectiveEngineSpeed(pitchSemitones: 0, tempo: 1), 1.0);
      expect(
        effectiveEngineSpeed(pitchSemitones: 0, tempo: 0.85),
        closeTo(0.85, 1e-9),
      );
      expect(
        effectiveEngineSpeed(pitchSemitones: 0, tempo: 9),
        closeTo(1.5, 1e-9),
      );
      // A pitch shift resamples with the pitch ratio; scaletempo restores
      // the tempo, so the engine speed does not depend on the tempo.
      expect(
        effectiveEngineSpeed(pitchSemitones: 12, tempo: 1),
        closeTo(2.0, 1e-9),
      );
      expect(
        effectiveEngineSpeed(pitchSemitones: -12, tempo: 1),
        closeTo(0.5, 1e-9),
      );
      expect(
        effectiveEngineSpeed(pitchSemitones: 12, tempo: 0.5),
        closeTo(2.0, 1e-9),
      );
      expect(
        effectiveEngineSpeed(pitchSemitones: -12, tempo: 1.5),
        closeTo(0.5, 1e-9),
      );
    });

    test('presets match only their own values', () {
      const slowed = PlaybackEffectPreset.slowed;
      expect(slowed.pitchSemitones, -2.0);
      expect(slowed.tempo, 0.85);
      expect(slowed.matches(pitchSemitones: -2, tempo: 0.85), isTrue);
      expect(slowed.matches(pitchSemitones: 0, tempo: 0.85), isFalse);
      expect(
        PlaybackEffectPreset.neutral.matches(pitchSemitones: 0, tempo: 1),
        isTrue,
      );
      expect(PlaybackEffectPreset.nightcore.label, 'Nightcore');
    });

    test('formatters show pitch sign and tempo factor', () {
      expect(formatPitchSemitones(0), '0');
      expect(formatPitchSemitones(2), '+2');
      expect(formatPitchSemitones(-1.5), '-1.5');
      expect(formatTempo(0.85), '0.85×');
      expect(formatTempo(9), '1.50×');
    });

    test('beat grid steps move the tempo on the slider grid', () {
      expect(kBeatGridStepPercents, <double>[1, 2, 5, 10]);
      expect(stepTempo(1, stepPercent: 1, increase: true), 1.01);
      expect(stepTempo(1, stepPercent: 2, increase: true), 1.02);
      expect(stepTempo(1, stepPercent: 5, increase: false), 0.95);
      expect(stepTempo(0.85, stepPercent: 10, increase: true), 0.95);
      expect(stepTempo(1.45, stepPercent: 10, increase: true), 1.5);
      expect(stepTempo(0.55, stepPercent: 10, increase: false), 0.5);
      expect(stepTempo(1.5, stepPercent: 1, increase: true), 1.5);
      expect(stepTempo(0.5, stepPercent: 1, increase: false), 0.5);
      expect(stepTempo(1, stepPercent: double.nan, increase: true), 1.0);
    });
  });

  group('PlayerController effects', () {
    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
    });

    test('applies pitch and tempo live and resets them', () async {
      final engine = FakePlaybackEngine();
      final player = PlayerController(engine);
      addTearDown(player.dispose);
      await player.ready;
      expect(player.effectsActive, isFalse);

      await player.applyEffectPreset(PlaybackEffectPreset.slowed);
      expect(player.pitchSemitones, -2.0);
      expect(player.tempo, 0.85);
      expect(player.effectsActive, isTrue);
      final slowed = engine.audioFilters.last;
      expect(slowed, buildPitchFilter(pitchSemitones: -2, tempo: 0.85));
      expect(slowed, contains('scaletempo=scale='));
      expect(slowed, isNot(contains('asetrate=')));
      expect(engine.speeds.last, closeTo(pitchRatio(-2), 1e-9));
      expect(engine.speedPitchCorrections.last, isFalse);

      // With a pitch shift, tempo changes the scaletempo filter only.
      await player.setTempo(1.0);
      expect(player.tempo, 1.0);
      expect(
        engine.audioFilters.last,
        buildPitchFilter(pitchSemitones: -2, tempo: 1),
      );
      expect(engine.speeds.last, closeTo(pitchRatio(-2), 1e-9));
      expect(engine.speedPitchCorrections.last, isFalse);

      await player.resetEffects();
      expect(player.effectsActive, isFalse);
      expect(player.pitchSemitones, 0);
      expect(player.tempo, 1.0);
      expect(engine.audioFilters.last, '');
      expect(engine.speeds.last, closeTo(1.0, 1e-9));
      expect(engine.speedPitchCorrections.last, isTrue);
    });

    test(
      'tempo without a pitch shift uses the engine pitch correction',
      () async {
        final engine = FakePlaybackEngine();
        final player = PlayerController(engine);
        addTearDown(player.dispose);
        await player.ready;

        await player.setTempo(0.8);
        expect(player.tempo, 0.8);
        expect(engine.audioFilters, isEmpty);
        expect(engine.speeds.last, closeTo(0.8, 1e-9));
        expect(engine.speedPitchCorrections.last, isTrue);

        await player.setPitch(2);
        expect(engine.audioFilters.last, contains('scaletempo=scale='));
        expect(engine.speeds.last, closeTo(pitchRatio(2), 1e-9));
        expect(engine.speedPitchCorrections.last, isFalse);

        await player.setPitch(0);
        expect(engine.audioFilters.last, '');
        expect(engine.speeds.last, closeTo(0.8, 1e-9));
        expect(engine.speedPitchCorrections.last, isTrue);
      },
    );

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
      expect(filter, contains('scaletempo=scale='));
      expect(filter, contains('equalizer=f=31'));
      expect(
        filter.indexOf('scaletempo='),
        lessThan(filter.indexOf('equalizer=')),
      );
      expect(engine.speeds.last, closeTo(pitchRatio(2), 1e-9));

      await player.setEqualizer(enabled: false, gains: kFlatEqualizerBands);
      expect(engine.audioFilters.last, contains('scaletempo=scale='));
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

      final filters = engine.audioFilters.length;
      final speeds = engine.speeds.length;
      await player.setPitch(kMaxPitchSemitones);
      await player.setTempo(kMinTempo);
      expect(engine.audioFilters.length, filters);
      expect(engine.speeds.length, speeds);
    });

    test('engine errors do not throw and the next change retries', () async {
      final engine = FakePlaybackEngine();
      final player = PlayerController(engine);
      addTearDown(player.dispose);
      await player.ready;

      await player.setPitch(2);
      expect(engine.audioFilters, hasLength(1));
      engine.failAudioFilter = true;
      await player.setPitch(4);
      expect(engine.audioFilters, hasLength(1));
      engine.failAudioFilter = false;
      await player.setPitch(5);
      expect(engine.audioFilters, hasLength(2));
      expect(
        engine.audioFilters.last,
        buildPitchFilter(pitchSemitones: 5, tempo: 1),
      );
    });

    test('keeps filter and tempo when a track starts or advances', () async {
      final engine = FakePlaybackEngine();
      final player = PlayerController(engine);
      addTearDown(player.dispose);
      await player.ready;

      await player.applyEffectPreset(PlaybackEffectPreset.slowed);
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
        expect(find.byTooltip('Pitch & BPM'), findsOneWidget);
        await tester.tap(button);
        await tester.pumpAndSettle();

        expect(find.byType(PlaybackEffectsPanel), findsOneWidget);
        expect(find.text('Pitch & BPM'), findsOneWidget);
        expect(find.byKey(const Key('effects-pitch')), findsOneWidget);
        expect(find.byKey(const Key('effects-bpm')), findsOneWidget);
        expect(find.byKey(const Key('effects-reverb')), findsNothing);

        // The Slowed preset applies at once.
        await tester.tap(
          find.byKey(const ValueKey<String>('effect-preset-slowed')),
        );
        await tester.pumpAndSettle();
        expect(player.pitchSemitones, -2.0);
        expect(player.tempo, 0.85);
        expect(engine.audioFilters.last, contains('scaletempo=scale='));
        expect(engine.audioFilters.last, isNot(contains('aecho=')));
        expect(engine.speeds.last, closeTo(pitchRatio(-2), 1e-9));
        expect(engine.speedPitchCorrections.last, isFalse);
        expect(find.text('-2 st'), findsOneWidget);
        expect(find.text('0.85×'), findsOneWidget);
        expect(find.text('Slowed'), findsOneWidget);

        // The beat grid changes BPM in steps and keeps the pitch.
        expect(find.text('Beat grid'), findsOneWidget);
        expect(find.byKey(const Key('beatgrid-decrease-1')), findsOneWidget);
        await tester.tap(find.byKey(const Key('beatgrid-increase-5')));
        await tester.pumpAndSettle();
        expect(player.tempo, 0.9);
        expect(player.pitchSemitones, -2.0);
        expect(find.text('0.90×'), findsOneWidget);
        await tester.tap(find.byKey(const Key('beatgrid-decrease-10')));
        await tester.pumpAndSettle();
        expect(player.tempo, 0.8);
        expect(find.text('0.80×'), findsOneWidget);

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
        expect(
          engine.audioFilters.last,
          buildPitchFilter(pitchSemitones: 4, tempo: 1.2),
        );

        // At the tempo limit the beat grid cannot move past it.
        tester.widget<Slider>(find.byKey(const Key('effects-bpm'))).onChanged!(
          1.5,
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('beatgrid-increase-1')),
          warnIfMissed: false,
        );
        await tester.pumpAndSettle();
        expect(player.tempo, 1.5);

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

    testWidgets('beat grid fits a phone width and works with a screen reader', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(320, 568));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      L10n.language = AppLanguage.de;
      addTearDown(() => L10n.language = AppLanguage.en);
      final semantics = tester.ensureSemantics();
      final engine = FakePlaybackEngine();
      final player = PlayerController(engine);
      addTearDown(player.dispose);
      await player.ready;

      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: PlaybackEffectsPanel(player: player, onClose: () {}),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Beatgrid'), findsOneWidget);
      expect(find.text('in % des Original-BPM'), findsOneWidget);
      for (final direction in <String>['decrease', 'increase']) {
        for (final percent in <int>[1, 2, 5, 10]) {
          final key = ValueKey<String>('beatgrid-$direction-$percent');
          expect(find.byKey(key), findsOneWidget);
          expect(tester.getSize(find.byKey(key)).height, 40);
        }
      }

      // A screen reader gets the translated label and can activate it.
      final increase5 = find.byKey(
        const ValueKey<String>('beatgrid-increase-5'),
      );
      final enabledData = tester.getSemantics(increase5).getSemanticsData();
      expect(enabledData.label, 'BPM um 5 % erhöhen');
      expect(enabledData.hasAction(SemanticsAction.tap), isTrue);
      tester.semantics.performAction(
        find.semantics.byLabel('BPM um 5 % erhöhen'),
        SemanticsAction.tap,
      );
      await tester.pumpAndSettle();
      expect(player.tempo, 1.05);

      // At the upper limit the button is disabled for touch and readers.
      tester.widget<Slider>(find.byKey(const Key('effects-bpm'))).onChanged!(
        1.5,
      );
      await tester.pumpAndSettle();
      final increase1 = find.byKey(
        const ValueKey<String>('beatgrid-increase-1'),
      );
      final disabledData = tester.getSemantics(increase1).getSemanticsData();
      expect(disabledData.hasAction(SemanticsAction.tap), isFalse);
      final ink = tester.widget<InkWell>(
        find.descendant(of: increase1, matching: find.byType(InkWell)),
      );
      expect(ink.onTap, isNull);
      await tester.tap(increase1, warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(player.tempo, 1.5);
      expect(tester.takeException(), isNull);
      semantics.dispose();
    });
  });
}
