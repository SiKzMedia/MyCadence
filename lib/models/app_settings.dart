import 'equalizer.dart';

/// Accent colours offered in the appearance settings.
enum AccentPreset {
  lime('Limette'),
  mint('Minze'),
  sky('Himmelblau'),
  amber('Amber'),
  coral('Koralle'),
  lilac('Flieder');

  const AccentPreset(this.label);

  final String label;
}

/// Dark background tones offered in the appearance settings.
enum BackdropPreset {
  forest('Wald'),
  midnight('Mitternacht'),
  graphite('Graphit'),
  sand('Sand');

  const BackdropPreset(this.label);

  final String label;
}

/// Shape used for album, track and queue artwork.
enum CoverShape {
  rounded('Abgerundet'),
  square('Eckig'),
  circle('Rund');

  const CoverShape(this.label);

  final String label;
}

/// Speed of the interface animations.
enum MotionPace {
  calm('Ruhig', 1.35),
  normal('Normal', 1.0),
  fast('Schnell', 0.65);

  const MotionPace(this.label, this.factor);

  final String label;
  final double factor;
}

/// User-adjustable interface, motion and online settings.
class AppSettings {
  const AppSettings({
    this.accent = AccentPreset.lime,
    this.backdrop = BackdropPreset.forest,
    this.coverShape = CoverShape.rounded,
    this.animationsEnabled = true,
    this.motionPace = MotionPace.normal,
    this.ambientMotion = true,
    this.sidebarCollapsed = false,
    this.onlineCovers = true,
    this.equalizerEnabled = false,
    this.equalizerBands = kFlatEqualizerBands,
    this.equalizerPreset = EqualizerPreset.neutral,
    this.normalizeVolume = false,
  });

  final AccentPreset accent;
  final BackdropPreset backdrop;
  final CoverShape coverShape;
  final bool animationsEnabled;
  final MotionPace motionPace;
  final bool ambientMotion;
  final bool sidebarCollapsed;
  final bool onlineCovers;
  final bool equalizerEnabled;
  final List<double> equalizerBands;
  final EqualizerPreset equalizerPreset;

  /// Matches the loudness of tracks with ReplayGain tags.
  final bool normalizeVolume;

  AppSettings copyWith({
    AccentPreset? accent,
    BackdropPreset? backdrop,
    CoverShape? coverShape,
    bool? animationsEnabled,
    MotionPace? motionPace,
    bool? ambientMotion,
    bool? sidebarCollapsed,
    bool? onlineCovers,
    bool? equalizerEnabled,
    List<double>? equalizerBands,
    EqualizerPreset? equalizerPreset,
    bool? normalizeVolume,
  }) {
    return AppSettings(
      accent: accent ?? this.accent,
      backdrop: backdrop ?? this.backdrop,
      coverShape: coverShape ?? this.coverShape,
      animationsEnabled: animationsEnabled ?? this.animationsEnabled,
      motionPace: motionPace ?? this.motionPace,
      ambientMotion: ambientMotion ?? this.ambientMotion,
      sidebarCollapsed: sidebarCollapsed ?? this.sidebarCollapsed,
      onlineCovers: onlineCovers ?? this.onlineCovers,
      equalizerEnabled: equalizerEnabled ?? this.equalizerEnabled,
      equalizerBands: equalizerBands ?? this.equalizerBands,
      equalizerPreset: equalizerPreset ?? this.equalizerPreset,
      normalizeVolume: normalizeVolume ?? this.normalizeVolume,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'version': 1,
    'accent': accent.name,
    'backdrop': backdrop.name,
    'coverShape': coverShape.name,
    'animationsEnabled': animationsEnabled,
    'motionPace': motionPace.name,
    'ambientMotion': ambientMotion,
    'sidebarCollapsed': sidebarCollapsed,
    'onlineCovers': onlineCovers,
    'equalizerEnabled': equalizerEnabled,
    'equalizerBands': equalizerBands,
    'normalizeVolume': normalizeVolume,
  };

  factory AppSettings.fromJson(Map<String, dynamic> json) {
    T pick<T extends Enum>(List<T> values, String? raw, T fallback) {
      if (raw == null) return fallback;
      for (final value in values) {
        if (value.name == raw) return value;
      }
      return fallback;
    }

    const defaults = AppSettings();
    final equalizerBands = normalizeEqualizerBands(json['equalizerBands']);
    return AppSettings(
      accent: pick(
        AccentPreset.values,
        json['accent'] as String?,
        defaults.accent,
      ),
      backdrop: pick(
        BackdropPreset.values,
        json['backdrop'] as String?,
        defaults.backdrop,
      ),
      coverShape: pick(
        CoverShape.values,
        json['coverShape'] as String?,
        defaults.coverShape,
      ),
      animationsEnabled: json['animationsEnabled'] as bool? ?? true,
      motionPace: pick(
        MotionPace.values,
        json['motionPace'] as String?,
        defaults.motionPace,
      ),
      ambientMotion: json['ambientMotion'] as bool? ?? true,
      sidebarCollapsed: json['sidebarCollapsed'] as bool? ?? false,
      onlineCovers: json['onlineCovers'] as bool? ?? true,
      equalizerEnabled: json['equalizerEnabled'] as bool? ?? false,
      equalizerBands: List<double>.unmodifiable(equalizerBands),
      equalizerPreset: EqualizerPreset.forGains(equalizerBands),
      normalizeVolume: json['normalizeVolume'] as bool? ?? false,
    );
  }
}
