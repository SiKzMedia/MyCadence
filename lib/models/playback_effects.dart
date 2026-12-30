import 'dart:math' as math;

import '../core/l10n.dart';

/// Limits of the live pitch, tempo and reverb controls.
const double kMinPitchSemitones = -12;
const double kMaxPitchSemitones = 12;
const double kMinTempo = 0.5;
const double kMaxTempo = 1.5;
const double kMinReverb = 0;
const double kMaxReverb = 1;
const double kDefaultTempo = 1;

/// Sample rate used as the fixed base of the pitch shift. The audio is
/// resampled to this rate first, so the shift does not depend on the rate of
/// the source file or stream.
const int kEffectSampleRate = 44100;

/// Ratio between the shifted and the original pitch.
double pitchRatio(double semitones) {
  final safe = semitones.isFinite
      ? semitones.clamp(kMinPitchSemitones, kMaxPitchSemitones).toDouble()
      : 0.0;
  return math.pow(2, safe / 12).toDouble();
}

/// Filter that shifts the pitch by [semitones] without needing the
/// rubberband library: the sample rate is changed (which also changes the
/// speed) and the engine speed then brings the tempo back.
String buildPitchFilter(double semitones) {
  final ratio = pitchRatio(semitones);
  if ((ratio - 1).abs() < 0.0005) return '';
  final shifted = (kEffectSampleRate * ratio).round();
  return 'aresample=$kEffectSampleRate,asetrate=$shifted,'
      'aresample=$kEffectSampleRate';
}

/// Echo filter that gives the sound a simple reverb; an empty string for 0.
String buildReverbFilter(double amount) {
  final value = amount.isFinite
      ? amount.clamp(kMinReverb, kMaxReverb).toDouble()
      : 0.0;
  if (value < 0.005) return '';
  final delay = (45 + 55 * value).round();
  final decay = (0.2 + 0.35 * value).toStringAsFixed(2);
  return 'aecho=0.8:0.88:$delay:$decay';
}

/// Speed the engine has to play at: the wanted tempo divided by the pitch
/// ratio, because the resampling of the pitch shift also changes the speed.
/// The engine keeps the pitch unchanged (pitch correction), so the final
/// pitch is only the one from [buildPitchFilter].
double effectiveEngineSpeed({
  required double pitchSemitones,
  required double tempo,
}) {
  final ratio = pitchRatio(pitchSemitones);
  final safeTempo = tempo.isFinite
      ? tempo.clamp(kMinTempo, kMaxTempo).toDouble()
      : kDefaultTempo;
  return (safeTempo / ratio).clamp(0.25, 4.0).toDouble();
}

/// Ready-made effect combinations for the pitch and BPM panel.
enum PlaybackEffectPreset {
  slowedReverb('Slowed + Reverb', 'Slowed + Reverb', -2.0, 0.85, 0.6),
  nightcore('Nightcore', 'Nightcore', 3.0, 1.25, 0),
  neutral('Off', 'Aus', 0, kDefaultTempo, 0);

  const PlaybackEffectPreset(
    this.en,
    this.de,
    this.pitchSemitones,
    this.tempo,
    this.reverb,
  );

  final String en;
  final String de;
  final double pitchSemitones;
  final double tempo;
  final double reverb;

  String get label => tr(en, de);

  /// True when the current values match this preset.
  bool matches({
    required double pitchSemitones,
    required double tempo,
    required double reverb,
  }) {
    return (this.pitchSemitones - pitchSemitones).abs() < 0.01 &&
        (this.tempo - tempo).abs() < 0.005 &&
        (this.reverb - reverb).abs() < 0.01;
  }
}

/// Formats semitones for the panel, for example `+2` or `-1.5`.
String formatPitchSemitones(double semitones) {
  final rounded = (semitones * 2).round() / 2;
  if (rounded == 0) return '0';
  final text = rounded == rounded.roundToDouble()
      ? rounded.round().toString()
      : rounded.toStringAsFixed(1);
  return rounded > 0 ? '+$text' : text;
}

/// Formats the tempo factor for the panel, for example `1.00×`.
String formatTempo(double tempo) {
  final safe = tempo.isFinite
      ? tempo.clamp(kMinTempo, kMaxTempo).toDouble()
      : kDefaultTempo;
  return '${safe.toStringAsFixed(2)}×';
}

/// Formats the reverb amount for the panel, for example `60 %`.
String formatReverb(double amount) {
  final safe = amount.isFinite
      ? amount.clamp(kMinReverb, kMaxReverb).toDouble()
      : 0.0;
  return '${(safe * 100).round()} %';
}
