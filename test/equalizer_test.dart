import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:mycadence/core/app_theme.dart';
import 'package:mycadence/models/equalizer.dart';
import 'package:mycadence/services/app_storage.dart';
import 'package:mycadence/state/library_controller.dart';
import 'package:mycadence/state/player_controller.dart';
import 'package:mycadence/state/settings_bindings.dart';
import 'package:mycadence/state/settings_controller.dart';
import 'package:mycadence/ui/settings_dialog.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/dialog_pump.dart';
import 'support/fake_playback_engine.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Equalizer filter', () {
    test('disabled or flat equalizer clears the audio filter', () {
      expect(
        buildEqualizerFilter(
          enabled: false,
          gains: EqualizerPreset.bass.bands!,
        ),
        '',
      );
      expect(
        buildEqualizerFilter(enabled: true, gains: kFlatEqualizerBands),
        '',
      );
      expect(
        buildEqualizerFilter(
          enabled: true,
          gains: EqualizerPreset.neutral.bands!,
        ),
        '',
      );
    });

    test('bass preset builds the expected ten-band filter chain', () {
      final filter = buildEqualizerFilter(
        enabled: true,
        gains: EqualizerPreset.bass.bands!,
      );
      expect(
        filter,
        'format=format=floatp,lavfi=['
        'equalizer=f=31:t=q:w=1.41:g=5.0,'
        'equalizer=f=62:t=q:w=1.41:g=5.0,'
        'equalizer=f=125:t=q:w=1.41:g=4.0,'
        'equalizer=f=250:t=q:w=1.41:g=2.0]',
      );
      expect(filter, isNot(contains('alimiter')));
    });

    test('boosts and cuts run in the same float filter graph', () {
      final boosted = List<double>.filled(kEqualizerBandCount, 0);
      boosted[0] = -3.5;
      boosted[9] = 2;
      expect(
        buildEqualizerFilter(enabled: true, gains: boosted),
        'format=format=floatp,lavfi=['
        'equalizer=f=31:t=q:w=1.41:g=-3.5,'
        'equalizer=f=16000:t=q:w=1.41:g=2.0]',
      );
      final cut = List<double>.filled(kEqualizerBandCount, 0);
      cut[2] = -4;
      expect(
        buildEqualizerFilter(enabled: true, gains: cut),
        'format=format=floatp,lavfi=[equalizer=f=125:t=q:w=1.41:g=-4.0]',
      );
    });

    test('gains are clamped and broken values become zero', () {
      final normalized = normalizeEqualizerBands(<Object?>[
        99,
        -99,
        double.nan,
        'x',
        null,
        1.5,
      ]);
      expect(normalized, hasLength(kEqualizerBandCount));
      expect(normalized[0], 12);
      expect(normalized[1], -12);
      expect(normalized[2], 0);
      expect(normalized[3], 0);
      expect(normalized[4], 0);
      expect(normalized[5], 1.5);
      expect(normalized[6], 0);
      expect(
        buildEqualizerFilter(enabled: true, gains: <double>[30, -30]),
        'format=format=floatp,lavfi=['
        'equalizer=f=31:t=q:w=1.41:g=12.0,'
        'equalizer=f=62:t=q:w=1.41:g=-12.0]',
      );
      expect(normalizeEqualizerBands('kaputt'), kFlatEqualizerBands);
    });
  });

  group('Equalizer presets', () {
    test('every named preset recognizes its own bands', () {
      for (final preset in EqualizerPreset.values) {
        final bands = preset.bands;
        if (bands == null) continue;
        expect(EqualizerPreset.forGains(bands), preset);
      }
      expect(
        EqualizerPreset.forGains(<double>[1, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
        EqualizerPreset.custom,
      );
    });

    test('gain labels show sign and omit plus for zero', () {
      expect(formatEqualizerGain(0), '0');
      expect(formatEqualizerGain(4.6), '+5');
      expect(formatEqualizerGain(-3), '-3');
    });
  });

  group('Equalizer settings', () {
    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
    });

    test('preset, custom bands and on/off state are persisted', () async {
      final storage = AppStorage();
      final controller = SettingsController(storage: storage);
      addTearDown(controller.dispose);

      await controller.setEqualizerPreset(EqualizerPreset.vShape);
      expect(controller.equalizerEnabled, isTrue);
      expect(controller.equalizerPreset, EqualizerPreset.vShape);
      expect(controller.equalizerBands, EqualizerPreset.vShape.bands);

      await controller.setEqualizerBand(0, 1.0);
      expect(controller.equalizerPreset, EqualizerPreset.custom);
      expect(controller.equalizerBands.first, 1.0);
      await controller.setEqualizerBand(1, 99);
      expect(controller.equalizerBands[1], kEqualizerMaxGain);
      await controller.setEqualizerBand(99, 4); // ignored, out of range.

      // Band drags are saved after a short pause, not on every tick.
      final beforePause = await storage.loadAppSettings();
      expect(beforePause!.equalizerBands, EqualizerPreset.vShape.bands);
      await Future<void>.delayed(const Duration(milliseconds: 320));
      await pumpEventQueue();

      final stored = await storage.loadAppSettings();
      expect(stored, isNotNull);
      expect(stored!.equalizerEnabled, isTrue);
      expect(stored.equalizerPreset, EqualizerPreset.custom);
      expect(stored.equalizerBands[0], 1.0);
      expect(stored.equalizerBands[1], kEqualizerMaxGain);

      final restored = SettingsController(storage: storage);
      addTearDown(restored.dispose);
      await restored.initialize();
      expect(restored.equalizerEnabled, isTrue);
      expect(restored.equalizerPreset, EqualizerPreset.custom);
      expect(restored.equalizerBands[0], 1.0);

      await restored.setEqualizerEnabled(false);
      await restored.resetEqualizer();
      expect(restored.equalizerEnabled, isFalse);
      expect(restored.equalizerBands, kFlatEqualizerBands);
      expect(restored.equalizerPreset, EqualizerPreset.neutral);

      await restored.reset();
      expect(restored.equalizerEnabled, isFalse);
      expect(restored.equalizerPreset, EqualizerPreset.neutral);
    });

    test('old or broken setting files fall back safely', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'flutter.mycadence.settings.v1': '{"accent":"mint"}',
      });
      final old = await AppStorage().loadAppSettings();
      expect(old!.equalizerEnabled, isFalse);
      expect(old.equalizerBands, kFlatEqualizerBands);
      expect(old.equalizerPreset, EqualizerPreset.neutral);

      SharedPreferences.setMockInitialValues(<String, Object>{
        'flutter.mycadence.settings.v1':
            '{"equalizerEnabled":true,"equalizerBands":"kaputt"}',
      });
      final broken = await AppStorage().loadAppSettings();
      expect(broken!.equalizerEnabled, isTrue);
      expect(broken.equalizerBands, kFlatEqualizerBands);

      SharedPreferences.setMockInitialValues(<String, Object>{
        'flutter.mycadence.settings.v1':
            '{"equalizerBands":[3,"x",99,-99,null,1.5]}',
      });
      final partial = await AppStorage().loadAppSettings();
      expect(partial!.equalizerBands, hasLength(kEqualizerBandCount));
      expect(partial.equalizerBands[0], 3);
      expect(partial.equalizerBands[1], 0);
      expect(partial.equalizerBands[2], 12);
      expect(partial.equalizerBands[3], -12);
      expect(partial.equalizerBands[5], 1.5);
      expect(partial.equalizerPreset, EqualizerPreset.custom);
    });
  });

  group('PlayerController equalizer', () {
    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
    });

    test(
      'applies changed filters once and clears them when disabled',
      () async {
        final engine = FakePlaybackEngine();
        final player = PlayerController(engine);
        addTearDown(player.dispose);
        await player.ready;

        final bass = buildEqualizerFilter(
          enabled: true,
          gains: EqualizerPreset.bass.bands!,
        );
        await player.setEqualizer(
          enabled: true,
          gains: EqualizerPreset.bass.bands!,
        );
        expect(engine.audioFilters, <String>[bass]);

        // The same filter is not sent twice.
        await player.setEqualizer(
          enabled: true,
          gains: EqualizerPreset.bass.bands!,
        );
        expect(engine.audioFilters, hasLength(1));

        await player.setEqualizer(enabled: false, gains: kFlatEqualizerBands);
        expect(engine.audioFilters, <String>[bass, '']);
      },
    );

    test(
      'settings changes drive the player equalizer and cover switch',
      () async {
        final engine = FakePlaybackEngine();
        final player = PlayerController(engine);
        addTearDown(player.dispose);
        await player.ready;
        final storage = AppStorage();
        final settings = SettingsController(storage: storage);
        addTearDown(settings.dispose);
        final library = LibraryController(
          storage: storage,
          autoFetchOnlineCovers: false,
        );
        addTearDown(library.dispose);

        bindSettingsEffects(
          settings: settings,
          library: library,
          player: player,
        );
        await pumpEventQueue();
        // The default settings are flat/off, so no filter is sent.
        expect(engine.audioFilters, isEmpty);
        expect(library.onlineCoversEnabled, isTrue);

        await settings.setEqualizerPreset(EqualizerPreset.warm);
        await pumpEventQueue();
        expect(
          engine.audioFilters.last,
          buildEqualizerFilter(
            enabled: true,
            gains: EqualizerPreset.warm.bands!,
          ),
        );

        await settings.setEqualizerEnabled(false);
        await pumpEventQueue();
        expect(engine.audioFilters.last, '');

        await settings.setOnlineCovers(false);
        await pumpEventQueue();
        expect(library.onlineCoversEnabled, isFalse);
      },
    );

    test('engine errors do not throw and the next change retries', () async {
      final engine = FakePlaybackEngine();
      final player = PlayerController(engine);
      addTearDown(player.dispose);
      await player.ready;

      await player.setEqualizer(
        enabled: true,
        gains: EqualizerPreset.bass.bands!,
      );
      expect(engine.audioFilters, hasLength(1));

      engine.failAudioFilter = true;
      await player.setEqualizer(enabled: false, gains: kFlatEqualizerBands);
      expect(engine.audioFilters, hasLength(1));
      expect(engine.calls.where((call) => call == 'audioFilter'), hasLength(2));

      engine.failAudioFilter = false;
      await player.setEqualizer(enabled: false, gains: kFlatEqualizerBands);
      expect(engine.audioFilters, hasLength(2));
      expect(engine.audioFilters.last, '');
    });
  });

  group('Equalizer settings dialog', () {
    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      AppColors.apply();
    });

    testWidgets('preset pills and sliders update and persist the equalizer', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1200, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final storage = AppStorage();
      final settings = SettingsController(storage: storage);
      final library = LibraryController();
      addTearDown(settings.dispose);
      addTearDown(library.dispose);

      await tester.pumpWidget(
        MultiProvider(
          providers: <ChangeNotifierProvider<dynamic>>[
            ChangeNotifierProvider<SettingsController>.value(value: settings),
            ChangeNotifierProvider<LibraryController>.value(value: library),
          ],
          child: MaterialApp(
            theme: buildAppTheme(),
            home: const Scaffold(body: SettingsDialog()),
          ),
        ),
      );
      await pumpDialogFrames(tester);

      expect(find.text('Sound'), findsOneWidget);
      final bandSliders = find.byWidgetPredicate(
        (widget) =>
            widget is Slider &&
            widget.min == kEqualizerMinGain &&
            widget.max == kEqualizerMaxGain,
      );
      expect(bandSliders, findsNWidgets(kEqualizerBandCount));
      expect(find.text('Sound profile'), findsOneWidget);

      // Turning the equalizer on and choosing a profile.
      await tester.ensureVisible(find.text('Bass'));
      await pumpDialogFrames(tester);
      await tester.tap(find.text('Bass'));
      await pumpDialogFrames(tester);
      expect(settings.equalizerEnabled, isTrue);
      expect(settings.equalizerPreset, EqualizerPreset.bass);
      expect(find.text('Bass'), findsWidgets);

      // Dragging a band upwards switches to the custom profile and boosts it.
      final firstSlider = bandSliders.first;
      await tester.ensureVisible(firstSlider);
      await pumpDialogFrames(tester);
      await tester.drag(firstSlider, const Offset(0, -30));
      await pumpDialogFrames(tester);
      expect(settings.equalizerEnabled, isTrue);
      expect(settings.equalizerPreset, EqualizerPreset.custom);
      expect(settings.equalizerBands.first, greaterThan(5));
      expect(find.text('Custom'), findsOneWidget);

      // The section link flattens the bands again.
      await tester.ensureVisible(find.text('Reset equalizer'));
      await pumpDialogFrames(tester);
      await tester.tap(find.text('Reset equalizer'));
      await pumpDialogFrames(tester);
      expect(settings.equalizerPreset, EqualizerPreset.neutral);
      expect(settings.equalizerBands, kFlatEqualizerBands);

      // Selecting a profile switches a disabled equalizer back on.
      final toggle = find.byKey(const ValueKey<String>('equalizer-toggle'));
      await tester.ensureVisible(toggle);
      await pumpDialogFrames(tester);
      await tester.tap(toggle);
      await pumpDialogFrames(tester);
      expect(settings.equalizerEnabled, isFalse);
      await tester.ensureVisible(find.text('Treble'));
      await pumpDialogFrames(tester);
      await tester.tap(find.text('Treble'));
      await pumpDialogFrames(tester);
      expect(settings.equalizerEnabled, isTrue);
      expect(settings.equalizerPreset, EqualizerPreset.treble);

      await tester.runAsync(() async {
        await pumpEventQueue();
        final stored = await storage.loadAppSettings();
        expect(stored!.equalizerEnabled, isTrue);
        expect(stored.equalizerPreset, EqualizerPreset.treble);
        expect(stored.equalizerBands, EqualizerPreset.treble.bands);
      });
    });
  });
}
