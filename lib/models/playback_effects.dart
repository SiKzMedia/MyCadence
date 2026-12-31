import 'dart:math' as math;

import '../core/l10n.dart';

/// Limits of the live pitch and tempo controls.
const double kMinPitchSemitones = -12;
const double kMaxPitchSemitones = 12;
const double kMinTempo = 0.5;
const double kMaxTempo = 1.5;
const double kDefaultTempo = 1;

/// Ratio between the shifted and the original pitch.
double pitchRatio(double semitones) {
  final safe = semitones.isFinite
      ? semitones.clamp(kMinPitchSemitones, kMaxPitchSemitones).toDouble()
      : 0.0;
  return math.pow(2, safe / 12).toDouble();
}

/// Wanted tempo, clamped to the supported range.
double clampTempo(double tempo) {
  return tempo.isFinite
      ? tempo.clamp(kMinTempo, kMaxTempo).toDouble()
      : kDefaultTempo;
}

bool _pitchShifted(double ratio) => (ratio - 1).abs() >= 0.0005;

/// True when [semitones] changes the pitch away from the original.
bool hasPitchShift(double semitones) => _pitchShifted(pitchRatio(semitones));

/// Speed the engine plays at.
///
/// Without a pitch shift (~=1) the engine's pitch correction keeps the pitch
/// and changes only the tempo: speed = tempo.
/// With a pitch shift the engine speed resamples pitch and tempo together:
/// speed = pitchRatio. [buildPitchFilter] adds a scaletempo filter that brings
/// the tempo back.
double effectiveEngineSpeed({
  required double pitchSemitones,
  required double tempo,
}) {
  final ratio = pitchRatio(pitchSemitones);
  final safeTempo = clampTempo(tempo);
  if (!_pitchShifted(ratio)) return safeTempo;
  return ratio.clamp(0.25, 4.0).toDouble();
}

/// Filter chain that shifts the pitch by [pitchSemitones] while keeping
/// [tempo]. An empty string means no pitch shift.
///
/// Uses mpv's built-in scaletempo filter. The bundled libmpv builds do not
/// include the libavfilter pitch filters (aresample/asetrate), so changing
/// the sample rate is not an option.
String buildPitchFilter({
  required double pitchSemitones,
  required double tempo,
}) {
  final ratio = pitchRatio(pitchSemitones);
  if (!_pitchShifted(ratio)) return '';
  final scale = (clampTempo(tempo) / ratio).clamp(0.05, 20.0).toDouble();
  return 'scaletempo=scale=${scale.toStringAsFixed(6)}';
}

/// Ready-made effect combinations for the pitch and BPM panel.
enum PlaybackEffectPreset {
  slowed('Slowed', 'Verlangsamt', -2.0, 0.85),
  nightcore('Nightcore', 'Nightcore', 3.0, 1.25),
  neutral('Off', 'Aus', 0, kDefaultTempo);

  const PlaybackEffectPreset(this.en, this.de, this.pitchSemitones, this.tempo);

  final String en;
  final String de;
  final double pitchSemitones;
  final double tempo;

  String get label => tr(en, de);

  /// True when the current values match this preset.
  bool matches({required double pitchSemitones, required double tempo}) {
    return (this.pitchSemitones - pitchSemitones).abs() < 0.01 &&
        (this.tempo - tempo).abs() < 0.005;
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
  return '${clampTempo(tempo).toStringAsFixed(2)}×';
}

/// Step sizes of the beat grid, in percent of the original BPM.
const List<double> kBeatGridStepPercents = <double>[1, 2, 5, 10];

/// Moves [tempo] by [stepPercent] percent of the original BPM.
///
/// The result stays on the slider grid (steps of 0.01) and inside the
/// supported tempo range, so repeated taps do not drift or pass the limits.
double stepTempo(
  double tempo, {
  required double stepPercent,
  required bool increase,
}) {
  final safe = clampTempo(tempo);
  final percent = stepPercent.isFinite ? stepPercent.abs() : 0.0;
  final delta = percent / 100;
  final next = clampTempo(increase ? safe + delta : safe - delta);
  return (next * 100).round() / 100;
}
