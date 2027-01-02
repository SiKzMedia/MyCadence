import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mycadence/core/app_theme.dart';
import 'package:mycadence/models/app_settings.dart';
import 'package:mycadence/ui/widgets/audio_pulse_preview.dart';
import 'package:mycadence/ui/widgets/now_playing_pulse.dart';

const Key _previewKey = Key('audio-pulse-preview');

Widget _previewApp({
  bool reactive = true,
  double strength = 0.7,
  double smoothness = 0.4,
  double beatSensitivity = 0.5,
}) {
  return MaterialApp(
    theme: buildAppTheme(),
    home: Scaffold(
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: AudioPulsePreview(
          tuning: AudioPulseValues(
            reactive: reactive,
            strength: strength,
            smoothness: smoothness,
            beatSensitivity: beatSensitivity,
          ),
        ),
      ),
    ),
  );
}

Finder _pulseFinder() => find.descendant(
  of: find.byKey(_previewKey),
  matching: find.byType(NowPlayingPulse),
);

Future<NowPlayingPulseState> _pumpPreview(
  WidgetTester tester, {
  bool reactive = true,
  double strength = 0.7,
  double smoothness = 0.4,
  double beatSensitivity = 0.5,
}) async {
  await tester.pumpWidget(
    _previewApp(
      reactive: reactive,
      strength: strength,
      smoothness: smoothness,
      beatSensitivity: beatSensitivity,
    ),
  );
  await tester.pump();
  return tester.state<NowPlayingPulseState>(_pulseFinder());
}

Future<void> _step(WidgetTester tester, int frames) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 40));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    AppMotion.enabled = true;
    AppMotion.pace = 1.0;
    AppLook.design = UiDesign.minimal;
    AppLook.audioReactive = true;
    AppLook.audioPulseStrength = 0.7;
    AppLook.audioPulseSmoothness = 0.4;
    AppLook.audioPulseBeatSensitivity = 0.5;
  });

  tearDown(() {
    AppMotion.enabled = true;
    AppMotion.pace = 1.0;
    AppLook.design = UiDesign.minimal;
    AppLook.audioReactive = true;
    AppLook.audioPulseStrength = 0.7;
    AppLook.audioPulseSmoothness = 0.4;
    AppLook.audioPulseBeatSensitivity = 0.5;
  });

  testWidgets('shows the live glow driven by the built-in beat source', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final state = await _pumpPreview(tester);

    expect(find.byKey(_previewKey), findsOneWidget);
    expect(find.text('Pulse preview'), findsOneWidget);
    final previewNode = find.bySemanticsLabel('Pulse preview');
    expect(previewNode, findsOneWidget);
    expect(
      tester.getSemantics(previewNode).getSemanticsData().hint,
      contains('glow reacts'),
    );
    expect(state.isPulsing, isTrue);
    expect(state.reactionGain, closeTo(1, 0.0001));
    expect(
      state.levelSmoothingSeconds,
      closeTo(AudioPulseTuning.levelSmoothingSeconds(0.4), 1e-9),
    );
    expect(state.beatDecay, AudioPulseTuning.beatDecay(0.4));

    // The demo beats drive the live reaction without audio capture.
    await _step(tester, 2);
    expect(state.isAudioLive, isTrue);
    expect(state.audioLevel, greaterThan(0.3));
    await _step(tester, 30);
    expect(state.beatCount, greaterThanOrEqualTo(2));
    expect(state.beatValue, greaterThan(0));
    expect(state.audioBass, greaterThan(0));
    semantics.dispose();
    expect(tester.takeException(), isNull);
  });

  testWidgets('beat sensitivity and strength change the preview reaction', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final state = await _pumpPreview(tester, beatSensitivity: 0);
    NowPlayingPulse pulse() => tester.widget<NowPlayingPulse>(_pulseFinder());

    // Strict beat sensitivity: only the main beats flash.
    await _step(tester, 60);
    final strictBeats = state.beatCount;
    expect(strictBeats, greaterThanOrEqualTo(3));

    // Raising the sensitivity on the same preview adds off-beat flashes at
    // once and keeps the live reaction and the beat count.
    await tester.pumpWidget(_previewApp(beatSensitivity: 1));
    await tester.pump();
    expect(pulse().tuning?.beatSensitivity, 1);
    expect(state.beatCount, strictBeats);
    expect(state.isAudioLive, isTrue);
    await _step(tester, 30);
    expect(state.beatCount - strictBeats, greaterThanOrEqualTo(4));

    // Strength 0 % returns to calm breathing.
    await tester.pumpWidget(_previewApp(strength: 0, beatSensitivity: 1));
    await tester.pump();
    expect(pulse().tuning?.strength, 0);
    expect(state.reactionGain, 0);
    expect(state.isAudioLive, isFalse);
    expect(state.audioLevel, 0);
    expect(state.isPulsing, isTrue);
    await _step(tester, 4);
    expect(state.isAudioLive, isFalse);

    // A switched-off reaction returns to calm breathing as well.
    await tester.pumpWidget(_previewApp(reactive: false, beatSensitivity: 1));
    await tester.pump();
    expect(pulse().tuning?.reactive, isFalse);
    expect(state.reactionGain, closeTo(1, 0.0001));
    expect(state.isAudioLive, isFalse);
    expect(state.audioLevel, 0);
    expect(state.isPulsing, isTrue);
    await _step(tester, 4);
    expect(state.isAudioLive, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('stays still when animations are disabled', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    AppMotion.enabled = false;
    final state = await _pumpPreview(tester);

    expect(find.byKey(_previewKey), findsOneWidget);
    expect(state.isPulsing, isFalse);
    expect(state.isAudioLive, isFalse);
    expect(state.pulseValue, 0);
    await _step(tester, 10);
    expect(state.isPulsing, isFalse);
    expect(state.pulseValue, 0);
    expect(state.isAudioLive, isFalse);
    expect(tester.takeException(), isNull);
  });
}
