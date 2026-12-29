import '../core/l10n.dart';

/// Frequencies (Hz) of the ten graphic equalizer bands.
const List<double> kEqualizerFrequencies = <double>[
  31,
  62,
  125,
  250,
  500,
  1000,
  2000,
  4000,
  8000,
  16000,
];

/// Short axis labels under the equalizer sliders.
const List<String> kEqualizerLabels = <String>[
  '31',
  '62',
  '125',
  '250',
  '500',
  '1k',
  '2k',
  '4k',
  '8k',
  '16k',
];

/// Spoken and long labels for each equalizer band.
const List<String> kEqualizerFrequencyLabels = <String>[
  '31 Hz',
  '62 Hz',
  '125 Hz',
  '250 Hz',
  '500 Hz',
  '1 kHz',
  '2 kHz',
  '4 kHz',
  '8 kHz',
  '16 kHz',
];

const int kEqualizerBandCount = 10;
const double kEqualizerMinGain = -12;
const double kEqualizerMaxGain = 12;

/// All bands at 0 dB.
const List<double> kFlatEqualizerBands = <double>[0, 0, 0, 0, 0, 0, 0, 0, 0, 0];

/// Returns ten finite gains in dB, clamped to the supported range.
List<double> normalizeEqualizerBands(Object? raw) {
  final result = List<double>.filled(kEqualizerBandCount, 0);
  if (raw is! List) return result;
  for (var i = 0; i < kEqualizerBandCount && i < raw.length; i++) {
    final value = raw[i];
    if (value is num && value.isFinite) {
      result[i] = value
          .toDouble()
          .clamp(kEqualizerMinGain, kEqualizerMaxGain)
          .toDouble();
    }
  }
  return result;
}

/// Ready-made sound profiles plus the implicit custom profile.
enum EqualizerPreset {
  neutral('Neutral', 'Neutral', <double>[0, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
  bass('Bass', 'Bass', <double>[5, 5, 4, 2, 0, 0, 0, 0, 0, 0]),
  treble('Treble', 'Höhen', <double>[0, 0, 0, 0, 0, 1, 2, 4, 5, 5]),
  vShape('V-shape', 'V-Kurve', <double>[4, 3, 2, 0, -1, -1, 0, 2, 3, 4]),
  vocal('Vocals', 'Stimme', <double>[-2, -2, -1, 1, 3, 4, 3, 1, -1, -2]),
  warm('Warm', 'Warm', <double>[3, 3, 2, 1, 1, 0, -1, -2, -2, -3]),
  custom('Custom', 'Eigene', null);

  const EqualizerPreset(this.en, this.de, this.bands);

  final String en;
  final String de;

  String get label => tr(en, de);

  /// Band gains in dB, or null for the custom profile.
  final List<double>? bands;

  /// Finds the preset matching [gains], or [custom] when none fits.
  static EqualizerPreset forGains(List<double> gains) {
    final values = normalizeEqualizerBands(gains);
    for (final preset in EqualizerPreset.values) {
      final candidate = preset.bands;
      if (candidate == null) continue;
      var matches = true;
      for (var i = 0; i < kEqualizerBandCount; i++) {
        if ((candidate[i] - values[i]).abs() > 0.05) {
          matches = false;
          break;
        }
      }
      if (matches) return preset;
    }
    return custom;
  }
}

/// Formats a gain for the small labels above the sliders.
String formatEqualizerGain(double gain) {
  final rounded = gain.round();
  if (rounded == 0) return '0';
  return rounded > 0 ? '+$rounded' : '$rounded';
}

/// Builds the libmpv/FFmpeg audio filter chain for the current settings.
///
/// An empty string clears all filters, which is also the result for a
/// disabled or flat equalizer. When any band is boosted, a transparent
/// limiter catches peaks above full scale so the boost cannot distort.
String buildEqualizerFilter({
  required bool enabled,
  required List<double> gains,
}) {
  if (!enabled) return '';
  final values = normalizeEqualizerBands(gains);
  final filters = <String>[];
  var maxBoost = 0.0;
  for (var i = 0; i < kEqualizerBandCount; i++) {
    final gain = values[i];
    if (gain.abs() < 0.05) continue;
    if (gain > maxBoost) maxBoost = gain;
    final freq = kEqualizerFrequencies[i].toStringAsFixed(0);
    filters.add('equalizer=f=$freq:t=q:w=1.41:g=${gain.toStringAsFixed(1)}');
  }
  if (filters.isEmpty) return '';
  if (maxBoost > 0) {
    // level=0 keeps the limiter from raising quiet passages on its own;
    // asc=0 keeps the sound untouched below the threshold.
    filters.add('alimiter=limit=0.97:level=0:asc=0');
  }
  return filters.join(',');
}
