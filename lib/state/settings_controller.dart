import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/app_theme.dart';
import '../core/l10n.dart';
import '../models/app_settings.dart';
import '../models/equalizer.dart';
import '../services/app_storage.dart';

/// Holds the live appearance and behaviour settings and persists every change.
class SettingsController extends ChangeNotifier {
  SettingsController({this.storage, AppSettings initial = const AppSettings()})
    : _value = initial {
    _apply();
  }

  final AppStorage? storage;
  AppSettings _value;
  bool _disposed = false;
  Timer? _eqSaveTimer;

  AppSettings get value => _value;
  AppLanguage get language => _value.language;
  AccentPreset get accent => _value.accent;
  BackdropPreset get backdrop => _value.backdrop;
  UiDesign get uiDesign => _value.uiDesign;
  GlassFrost get glassFrost => _value.glassFrost;
  bool get accentGlow => _value.accentGlow;
  TextSize get textSize => _value.textSize;
  ListSpacing get listSpacing => _value.listSpacing;
  CoverShape get coverShape => _value.coverShape;
  bool get animationsEnabled => _value.animationsEnabled;
  MotionPace get motionPace => _value.motionPace;
  bool get ambientMotion => _value.ambientMotion;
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

  Future<void> setAccent(AccentPreset value) =>
      _set(_value.copyWith(accent: value));

  Future<void> setBackdrop(BackdropPreset value) =>
      _set(_value.copyWith(backdrop: value));

  Future<void> setUiDesign(UiDesign value) =>
      _set(_value.copyWith(uiDesign: value));

  Future<void> setGlassFrost(GlassFrost value) =>
      _set(_value.copyWith(glassFrost: value));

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

  Future<void> setAmbientMotion(bool value) =>
      _set(_value.copyWith(ambientMotion: value));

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
    _eqSaveTimer?.cancel();
    _eqSaveTimer = Timer(const Duration(milliseconds: 220), () {
      _eqSaveTimer = null;
      if (!_disposed) unawaited(storage?.saveAppSettings(_value));
    });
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
    _eqSaveTimer?.cancel();
    _eqSaveTimer = null;
    _value = next;
    _apply();
    if (!_disposed) notifyListeners();
    unawaited(storage?.saveAppSettings(next));
  }

  void _apply() {
    L10n.language = _value.language;
    AppColors.apply(
      accentPreset: _value.accent,
      backdrop: _value.backdrop,
      glass: _value.uiDesign == UiDesign.liquidGlass,
      frost: _value.glassFrost,
    );
    AppLook.coverShape = _value.coverShape;
    AppLook.design = _value.uiDesign;
    AppLook.glassFrost = _value.glassFrost;
    AppLook.accentGlow = _value.accentGlow;
    AppLook.textSize = _value.textSize;
    AppLook.listSpacing = _value.listSpacing;
    AppMotion.enabled = _value.animationsEnabled;
    AppMotion.pace = _value.motionPace.factor;
    AppMotion.ambient = _value.ambientMotion;
  }

  @override
  void dispose() {
    _disposed = true;
    final pendingSave = _eqSaveTimer;
    _eqSaveTimer?.cancel();
    _eqSaveTimer = null;
    if (pendingSave != null) unawaited(storage?.saveAppSettings(_value));
    super.dispose();
  }
}
