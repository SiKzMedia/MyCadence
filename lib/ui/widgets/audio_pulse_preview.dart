import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/app_theme.dart';
import '../../core/l10n.dart';
import '../../models/app_settings.dart';
import '../../services/audio_analysis.dart';
import 'now_playing_pulse.dart';

/// Small live glow preview for the Music pulse settings.
///
/// It renders [NowPlayingPulse] with a built-in steady beat source and the
/// given [tuning], so the reaction switch, strength, smoothness and beat
/// sensitivity show the same glow reaction as in Now Playing. No audio is
/// captured and no permission is needed.
class AudioPulsePreview extends StatefulWidget {
  const AudioPulsePreview({super.key, required this.tuning});

  /// Current music pulse settings shown by the preview.
  final AudioPulseValues tuning;

  @override
  State<AudioPulsePreview> createState() => _AudioPulsePreviewState();
}

class _AudioPulsePreviewState extends State<AudioPulsePreview> {
  final _DemoPulseSource _source = _DemoPulseSource();

  @override
  void dispose() {
    _source.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: tr('Pulse preview', 'Puls-Vorschau'),
      hint: tr(
        'Shows how the glow reacts to the current music pulse settings.',
        'Zeigt, wie das Leuchten auf die aktuellen Einstellungen des Musik-Pulses reagiert.',
      ),
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              tr('Pulse preview', 'Puls-Vorschau'),
              style: AppText.smallStrong.copyWith(fontSize: 11.5),
            ),
            const SizedBox(height: 6),
            Container(
              key: const ValueKey<String>('audio-pulse-preview'),
              height: 104,
              decoration: BoxDecoration(
                color: AppColors.canvas,
                borderRadius: BorderRadius.circular(
                  AppLook.minimal ? AppRadii.minimalCard : 16,
                ),
                border: Border.all(color: AppColors.lineSoft),
              ),
              clipBehavior: Clip.antiAlias,
              child: NowPlayingPulse(
                key: const ValueKey<String>('audio-pulse-preview-pulse'),
                seed: 'audio-pulse-preview',
                playing: true,
                volume: 1,
                tempo: 1,
                tuning: widget.tuning,
                audioSource: _source,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Steady 125 BPM demo signal for the preview: a soft musical bed with a kick
/// on every beat and a quiet off-beat between the beats. Strength scales the
/// glow, smoothness eases the level and beat decay, and a higher beat
/// sensitivity lets the off-beat trigger extra flashes as well.
class _DemoPulseSource implements AudioAnalysisSource {
  static const Duration _window = Duration(milliseconds: 40);
  static const int _beatTicks = 12;

  /// Starts in the quiet part before a beat, so the analysis begins calm and
  /// the first beat flashes cleanly.
  static const int _leadTicks = 5;

  final StreamController<AudioLevelSample> _samples =
      StreamController<AudioLevelSample>.broadcast();
  Timer? _timer;
  int _tick = 0;

  @override
  Stream<AudioLevelSample> get samples => _samples.stream;

  @override
  Future<void> start() async {
    if (_timer != null || _samples.isClosed) return;
    _tick = 0;
    _emit();
    _timer = Timer.periodic(_window, (_) {
      _tick++;
      _emit();
    });
  }

  @override
  Future<void> stop() async {
    _timer?.cancel();
    _timer = null;
  }

  @override
  Future<void> ensureStarted() => start();

  void dispose() {
    _timer?.cancel();
    _timer = null;
    if (!_samples.isClosed) unawaited(_samples.close());
  }

  void _emit() {
    if (_samples.isClosed) return;
    final phase = (_tick + _leadTicks) % _beatTicks;
    final double levelLoudness;
    final double bassLoudness;
    if (phase == 0) {
      // Main beat: a full kick with a short level lift.
      bassLoudness = 0.8;
      levelLoudness = 0.7;
    } else if (phase == 1) {
      bassLoudness = 0.44;
      levelLoudness = 0.62;
    } else if (phase == 2) {
      bassLoudness = 0.22;
      levelLoudness = 0.56;
    } else if (phase == 3) {
      bassLoudness = 0.13;
      levelLoudness = 0.52;
    } else if (phase == 6) {
      // Off-beat: only an eager beat sensitivity flashes here.
      bassLoudness = 0.38;
      levelLoudness = 0.5;
    } else if (phase == 7) {
      bassLoudness = 0.14;
      levelLoudness = 0.5;
    } else {
      bassLoudness = 0.1;
      levelLoudness = 0.5;
    }
    _samples.add(
      AudioLevelSample(level: _rms(levelLoudness), bass: _rms(bassLoudness)),
    );
  }

  /// Raw RMS for a 0..1 loudness on the 55 dB scale of [BeatDetector].
  static double _rms(double loudness) {
    return math.pow(10, (loudness * 55 - 55) / 20).toDouble();
  }
}
