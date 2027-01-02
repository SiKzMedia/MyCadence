import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/app_theme.dart';
import '../core/l10n.dart';
import '../models/app_settings.dart';
import '../models/equalizer.dart';
import '../services/app_storage.dart';

/// Holds the live appearance and behaviour settings and persists every change.
class SettingsController extends ChangeNotifier {
  SettingsController({
    this.storage,
    AppSettings initial = const AppSettings(),
    AppLanguage Function()? systemLanguage,
  }) : _value = initial,
       _systemLanguage = systemLanguage ?? L10n.systemLanguage {
    _apply();
  }

  final AppStorage? storage;
  final AppLanguage Function() _systemLanguage;
  AppSettings _value;
  bool _disposed = false;
  Timer? _saveTimer;

  AppSettings get value => _value;

  /// The language of the device. Used while no language is chosen.
  AppLanguage get systemLanguage => _systemLanguage();

  /// The active interface language: the chosen language, or [systemLanguage]
  /// when the user has not picked one.
  AppLanguage get language => _value.language ?? systemLanguage;

  /// True while the interface follows the system language.
  bool get followsSystemLanguage => _value.language == null;
  AccentPreset get accent => _value.accent;
  BackdropPreset get backdrop => _value.backdrop;
  UiDesign get uiDesign => _value.uiDesign;
  bool get accentGlow => _value.accentGlow;
  TextSize get textSize => _value.textSize;
  ListSpacing get listSpacing => _value.listSpacing;
  CoverShape get coverShape => _value.coverShape;
  bool get animationsEnabled => _value.animationsEnabled;
  MotionPace get motionPace => _value.motionPace;
  bool get audioReactive => _value.audioReactive;
  double get audioPulseStrength => _value.audioPulseStrength;
  double get audioPulseSmoothness => _value.audioPulseSmoothness;
  double get audioPulseBeatSensitivity => _value.audioPulseBeatSensitivity;
  bool get sidebarCollapsed => _value.sidebarCollapsed;
  bool get onlineCovers => _value.onlineCovers;
  bool get equalizerEnabled => _value.equalizerEnabled;
  List<double> get equalizerBands => _value.equalizerBands;
  EqualizerPreset get equalizerPreset => _value.equalizerPreset;
  bool get normalizeVolume => _value.normalizeVolume;

  Future<void> initialize() async {
    final storage = this.storage;
    if (storage == null) return;
    try {
      final loaded = await storage.loadAppSettings();
      if (loaded == null || _disposed) return;
      _value = loaded;
      _apply();
      notifyListeners();
    } catch (_) {
      // Defaults stay active when settings cannot be read.
    }
  }

  Future<void> setLanguage(AppLanguage value) =>
      _set(_value.copyWith(language: value));

  /// Follows the system language again.
  Future<void> useSystemLanguage() =>
      _set(_value.copyWith(useSystemLanguage: true));

  /// Re-reads the device language. While no language is chosen, a changed
  /// device language applies at once; a chosen language stays.
  void refreshSystemLanguage() {
    if (!followsSystemLanguage) return;
    if (systemLanguage == L10n.language) return;
    _apply();
    if (!_disposed) notifyListeners();
  }

  Future<void> setAccent(AccentPreset value) =>
      _set(_value.copyWith(accent: value));

  Future<void> setBackdrop(BackdropPreset value) =>
      _set(_value.copyWith(backdrop: value));

  Future<void> setUiDesign(UiDesign value) =>
      _set(_value.copyWith(uiDesign: value));

  Future<void> setAccentGlow(bool value) =>
      _set(_value.copyWith(accentGlow: value));

  Future<void> setTextSize(TextSize value) =>
      _set(_value.copyWith(textSize: value));

  Future<void> setListSpacing(ListSpacing value) =>
      _set(_value.copyWith(listSpacing: value));

  Future<void> setCoverShape(CoverShape value) =>
      _set(_value.copyWith(coverShape: value));

  Future<void> setAnimationsEnabled(bool value) =>
      _set(_value.copyWith(animationsEnabled: value));

  Future<void> setMotionPace(MotionPace value) =>
      _set(_value.copyWith(motionPace: value));

  Future<void> setAudioReactive(bool value) =>
      _set(_value.copyWith(audioReactive: value));

  Future<void> setAudioPulseStrength(double value) {
    _setPulse(
      _value.copyWith(audioPulseStrength: AudioPulseTuning.clampUnit(value)),
    );
    return Future<void>.value();
  }

  Future<void> setAudioPulseSmoothness(double value) {
    _setPulse(
      _value.copyWith(audioPulseSmoothness: AudioPulseTuning.clampUnit(value)),
    );
    return Future<void>.value();
  }

  Future<void> setAudioPulseBeatSensitivity(double value) {
    _setPulse(
      _value.copyWith(
        audioPulseBeatSensitivity: AudioPulseTuning.clampUnit(value),
      ),
    );
    return Future<void>.value();
  }

  Future<void> setSidebarCollapsed(bool value) =>
      _set(_value.copyWith(sidebarCollapsed: value));

  Future<void> toggleSidebar() => setSidebarCollapsed(!_value.sidebarCollapsed);

  Future<void> setOnlineCovers(bool value) =>
      _set(_value.copyWith(onlineCovers: value));

  Future<void> setEqualizerEnabled(bool value) =>
      _set(_value.copyWith(equalizerEnabled: value));

  Future<void> setNormalizeVolume(bool value) =>
      _set(_value.copyWith(normalizeVolume: value));

  /// Selects a sound profile and switches the equalizer on.
  Future<void> setEqualizerPreset(EqualizerPreset preset) {
    final bands = preset.bands;
    if (bands == null) return Future<void>.value();
    return _set(
      _value.copyWith(
        equalizerEnabled: true,
        equalizerBands: List<double>.unmodifiable(bands),
        equalizerPreset: preset,
      ),
    );
  }

  /// Moves one band and derives the matching profile (or custom).
  ///
  /// A drag fires many changes; the value is applied live but only saved
  /// once the drag pauses for a moment.
  Future<void> setEqualizerBand(int index, double gain) {
    if (index < 0 || index >= kEqualizerBandCount) return Future<void>.value();
    final next = List<double>.of(_value.equalizerBands);
    final safe = gain.isFinite
        ? gain.clamp(kEqualizerMinGain, kEqualizerMaxGain).toDouble()
        : 0.0;
    next[index] = safe;
    _value = _value.copyWith(
      equalizerBands: List<double>.unmodifiable(next),
      equalizerPreset: EqualizerPreset.forGains(next),
    );
    _apply();
    if (!_disposed) notifyListeners();
    _scheduleSave();
    return Future<void>.value();
  }

  /// Flattens all bands without switching the equalizer off.
  Future<void> resetEqualizer() => _set(
    _value.copyWith(
      equalizerBands: kFlatEqualizerBands,
      equalizerPreset: EqualizerPreset.neutral,
    ),
  );

  Future<void> reset() => _set(const AppSettings());

  Future<void> _set(AppSettings next) async {
    _saveTimer?.cancel();
    _saveTimer = null;
    _value = next;
    _apply();
    if (!_disposed) notifyListeners();
    unawaited(storage?.saveAppSettings(next));
  }

  /// Applies a pulse slider value at once and saves once the drag pauses.
  void _setPulse(AppSettings next) {
    _value = next;
    _apply();
    if (!_disposed) notifyListeners();
    _scheduleSave();
  }

  void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 220), () {
      _saveTimer = null;
      if (!_disposed) unawaited(storage?.saveAppSettings(_value));
    });
  }

  void _apply() {
    L10n.language = language;
    AppColors.apply(
      accentPreset: _value.accent,
      backdrop: _value.backdrop,
      design: _value.uiDesign,
    );
    AppLook.coverShape = _value.coverShape;
    AppLook.design = _value.uiDesign;
    AppLook.accentGlow = _value.accentGlow;
    AppLook.textSize = _value.textSize;
    AppLook.listSpacing = _value.listSpacing;
    AppMotion.enabled = _value.animationsEnabled;
    AppMotion.pace = _value.motionPace.factor;
    AppLook.audioReactive = _value.audioReactive;
    AppLook.audioPulseStrength = _value.audioPulseStrength;
    AppLook.audioPulseSmoothness = _value.audioPulseSmoothness;
    AppLook.audioPulseBeatSensitivity = _value.audioPulseBeatSensitivity;
  }

  @override
  void dispose() {
    _disposed = true;
    final pendingSave = _saveTimer;
    _saveTimer?.cancel();
    _saveTimer = null;
    if (pendingSave != null) unawaited(storage?.saveAppSettings(_value));
    super.dispose();
  }
}
