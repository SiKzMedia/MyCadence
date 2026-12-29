import '../core/l10n.dart';
import 'equalizer.dart';

/// Accent colours offered in the appearance settings.
enum AccentPreset {
  lime('Lime', 'Limette'),
  mint('Mint', 'Minze'),
  sky('Sky blue', 'Himmelblau'),
  amber('Amber', 'Amber'),
  coral('Coral', 'Koralle'),
  lilac('Lilac', 'Flieder');

  const AccentPreset(this.en, this.de);

  final String en;
  final String de;

  String get label => tr(en, de);
}

/// Dark background tones offered in the appearance settings.
enum BackdropPreset {
  forest('Forest', 'Wald'),
  midnight('Midnight', 'Mitternacht'),
  graphite('Graphite', 'Graphit'),
  sand('Sand', 'Sand');

  const BackdropPreset(this.en, this.de);

  final String en;
  final String de;

  String get label => tr(en, de);
}

/// Shape used for album, track and queue artwork.
enum CoverShape {
  rounded('Rounded', 'Abgerundet'),
  square('Square', 'Eckig'),
  circle('Round', 'Rund');

  const CoverShape(this.en, this.de);

  final String en;
  final String de;

  String get label => tr(en, de);
}

/// Speed of the interface animations.
enum MotionPace {
  calm('Calm', 'Ruhig', 1.35),
  normal('Normal', 'Normal', 1.0),
  fast('Fast', 'Schnell', 0.65);

  const MotionPace(this.en, this.de, this.factor);

  final String en;
  final String de;
  final double factor;

  String get label => tr(en, de);
}

/// User-adjustable interface, motion and online settings.
class AppSettings {
  const AppSettings({
    this.language = AppLanguage.en,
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

  /// Interface language. English is the main language.
  final AppLanguage language;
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
    AppLanguage? language,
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
      language: language ?? this.language,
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
    'language': language.name,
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
      language: pick(
        AppLanguage.values,
        json['language'] as String?,
        defaults.language,
      ),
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
