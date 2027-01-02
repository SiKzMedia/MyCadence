import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../core/l10n.dart';
import '../models/app_settings.dart';

/// One analysed window of the audio output. Both values are raw RMS values
/// from 0 to 1.
class AudioLevelSample {
  const AudioLevelSample({required this.level, required this.bass});

  final double level;
  final double bass;
}

/// Whether the pulse can listen to the audio this device plays. Shown in
/// Settings → Music pulse.
enum AudioCaptureAccess {
  /// Capture is running now; the pulse follows this device's audio output.
  listening,

  /// Access is ready without another prompt; capture starts while music plays.
  ready,

  /// Android has not asked yet. It asks for microphone and screen capture
  /// access when music plays.
  needsAccess,

  /// Android has the microphone permission; it asks for the screen capture
  /// consent when music plays.
  needsConsent,

  /// The user denied microphone access or screen capture. The pulse falls
  /// back to calm breathing until the user tries again.
  denied,

  /// Android will not show the microphone prompt again; the user must allow
  /// it in the app settings.
  deniedPermanently,

  /// This system cannot capture device audio.
  unavailable,
}

/// Source of audio level windows. On Windows the runner captures the default
/// audio output in loopback mode; on Android the app captures device playback
/// through a MediaProjection. Tests inject a fake source.
abstract class AudioAnalysisSource {
  Stream<AudioLevelSample> get samples;
  Future<void> start();
  Future<void> stop();

  /// Asks a running source to resume capture after a timeout, without
  /// adding another consumer. The default starts the source again.
  Future<void> ensureStarted() => start();
}

/// Native audio capture over the channel `mycadence/audio`: WASAPI loopback
/// of the Windows default output, and Android playback capture after the user
/// grants the microphone permission and the screen capture consent.
///
/// On other systems, and in tests without the native runner, start and stop
/// do nothing and the stream stays empty, so the pulse keeps its fallback
/// animation.
class NativeAudioAnalysisSource extends ChangeNotifier
    implements AudioAnalysisSource {
  NativeAudioAnalysisSource({MethodChannel? channel, bool? available})
    : _channel = channel ?? const MethodChannel('mycadence/audio'),
      _available = available ?? (Platform.isWindows || Platform.isAndroid) {
    _access = !_available
        ? AudioCaptureAccess.unavailable
        : Platform.isAndroid
        ? AudioCaptureAccess.needsAccess
        : AudioCaptureAccess.ready;
    _channel.setMethodCallHandler(_handleCall);
  }

  static final NativeAudioAnalysisSource instance = NativeAudioAnalysisSource();

  final MethodChannel _channel;
  final StreamController<AudioLevelSample> _samples =
      StreamController<AudioLevelSample>.broadcast();
  bool _available;
  int _activeConsumers = 0;
  AudioCaptureAccess _access = AudioCaptureAccess.unavailable;

  @override
  Stream<AudioLevelSample> get samples => _samples.stream;

  /// Current state of the device audio capture, as last reported by the
  /// native runner. Listeners are notified when it changes.
  AudioCaptureAccess get access => _access;

  /// Reads the current capture state from the native side. Runners without
  /// this call (the Windows runner) keep their current state.
  Future<void> refreshAccess() async {
    if (!_available) {
      _setAccess(AudioCaptureAccess.unavailable);
      return;
    }
    try {
      final raw = await _channel.invokeMethod<Object?>('audioCaptureAccess');
      _applyNativeAccess(raw);
    } on MissingPluginException {
      // The native runner has no status call; keep the current state.
    } on PlatformException {
      // Keep the last known state.
    }
  }

  /// Asks Android for audio capture access again after a denial. The native
  /// side shows its note, then the microphone and screen capture prompts.
  Future<void> retryAccess() async {
    if (!_available) return;
    try {
      await _channel.invokeMethod<void>(
        'retryAudioCaptureAccess',
        <String, Object?>{'language': L10n.language.name},
      );
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
    await refreshAccess();
  }

  @override
  Future<void> start() async {
    _activeConsumers++;
    if (_activeConsumers > 1 || !_available) return;
    await _invokeStart();
  }

  @override
  Future<void> ensureStarted() async {
    if (_activeConsumers == 0 || !_available) return;
    await _invokeStart();
  }

  Future<void> _invokeStart() async {
    try {
      await _channel.invokeMethod<void>(
        'startAudioLevelMonitor',
        <String, Object?>{'language': L10n.language.name},
      );
    } on MissingPluginException {
      _available = false;
      _setAccess(AudioCaptureAccess.unavailable);
    } on PlatformException {
      // Keep the silent fallback pulse.
    }
  }

  @override
  Future<void> stop() async {
    if (_activeConsumers == 0) return;
    _activeConsumers--;
    if (_activeConsumers > 0 || !_available) return;
    try {
      await _channel.invokeMethod<void>('stopAudioLevelMonitor');
    } on MissingPluginException {
      _available = false;
    } on PlatformException {
      // Nothing to stop.
    }
  }

  Future<Object?> _handleCall(MethodCall call) async {
    if (call.method == 'onAudioCaptureStatus') {
      _applyNativeAccess(call.arguments);
      return null;
    }
    if (call.method != 'onAudioLevel') return null;
    final raw = call.arguments;
    if (raw is! Map) return null;
    final level = raw['level'];
    final bass = raw['bass'];
    if (level is! num || bass is! num) return null;
    if (_samples.isClosed) return null;
    _samples.add(
      AudioLevelSample(
        level: AudioPulseTuning.fromJson(level, 0),
        bass: AudioPulseTuning.fromJson(bass, 0),
      ),
    );
    return null;
  }

  void _applyNativeAccess(Object? raw) {
    final value = raw is Map ? raw['status'] : raw;
    final access = switch (value) {
      'listening' => AudioCaptureAccess.listening,
      'ready' => AudioCaptureAccess.ready,
      'needsAccess' => AudioCaptureAccess.needsAccess,
      'needsConsent' => AudioCaptureAccess.needsConsent,
      'denied' => AudioCaptureAccess.denied,
      'deniedPermanently' => AudioCaptureAccess.deniedPermanently,
      'unavailable' => AudioCaptureAccess.unavailable,
      _ => null,
    };
    if (access != null) _setAccess(access);
  }

  void _setAccess(AudioCaptureAccess value) {
    if (_access == value) return;
    _access = value;
    notifyListeners();
  }
}

/// The source used by the app: native capture on Windows and Android, null on
/// other systems.
NativeAudioAnalysisSource? defaultAudioAnalysisSource() {
  if (!Platform.isWindows && !Platform.isAndroid) return null;
  return NativeAudioAnalysisSource.instance;
}

/// Turns raw RMS level windows into smoothed 0..1 values and beat events.
///
/// Level and bass are mapped to a 0..1 loudness scale over 55 dB. A beat is a
/// fast rise of the bass or full-band energy above its slower average, with a
/// minimum gap so one hit cannot trigger twice.
class BeatDetector {
  BeatDetector({
    this.minBeatGap = const Duration(milliseconds: 240),
    this.minBass = 0.2,
    this.minLevel = 0.12,
    this.onsetThreshold = 0.05,
  });

  /// Builds a detector whose thresholds follow [sensitivity] from 0 (strict)
  /// to 1 (eager). 0.5 matches the default thresholds.
  factory BeatDetector.forSensitivity(double sensitivity) {
    final thresholds = AudioPulseTuning.beatThresholds(sensitivity);
    return BeatDetector(
      minBeatGap: thresholds.minBeatGap,
      minBass: thresholds.minBass,
      minLevel: thresholds.minLevel,
      onsetThreshold: thresholds.onsetThreshold,
    );
  }

  /// Returns a copy with the thresholds of [sensitivity] that keeps the
  /// current envelopes and beat history. A tuning change then keeps the live
  /// reaction and the beat count.
  BeatDetector retuned(double sensitivity) {
    final thresholds = AudioPulseTuning.beatThresholds(sensitivity);
    return BeatDetector(
        minBeatGap: thresholds.minBeatGap,
        minBass: thresholds.minBass,
        minLevel: thresholds.minLevel,
        onsetThreshold: thresholds.onsetThreshold,
      )
      .._level = _level
      .._bass = _bass
      .._slowLevel = _slowLevel
      .._fastLevel = _fastLevel
      .._slowBass = _slowBass
      .._fastBass = _fastBass
      .._previousLevel = _previousLevel
      .._previousBass = _previousBass
      .._lastSampleAt = _lastSampleAt
      .._lastBeatAt = _lastBeatAt
      .._beatCount = _beatCount;
  }

  final Duration minBeatGap;
  final double minBass;
  final double minLevel;
  final double onsetThreshold;

  double _level = 0;
  double _bass = 0;
  double _slowLevel = 0;
  double _fastLevel = 0;
  double _slowBass = 0;
  double _fastBass = 0;
  double _previousLevel = 0;
  double _previousBass = 0;
  Duration? _lastSampleAt;
  Duration? _lastBeatAt;
  int _beatCount = 0;

  /// Smoothed full-band level from 0 to 1.
  double get level => _level;

  /// Smoothed low-band level from 0 to 1.
  double get bass => _bass;

  /// Time of the most recent detected beat.
  Duration? get lastBeatAt => _lastBeatAt;

  /// Number of beats since the last [reset].
  int get beatCount => _beatCount;

  /// Maps raw RMS (0..1) to a loudness value (0..1) over 55 dB.
  static double loudness(double rms) {
    if (!rms.isFinite || rms <= 0) return 0;
    final db = 20 * math.log(rms) / math.ln10;
    return ((db + 55.0) / 55.0).clamp(0.0, 1.0).toDouble();
  }

  /// Clears the envelopes and the beat history.
  void reset() {
    _level = 0;
    _bass = 0;
    _slowLevel = 0;
    _fastLevel = 0;
    _slowBass = 0;
    _fastBass = 0;
    _previousLevel = 0;
    _previousBass = 0;
    _lastSampleAt = null;
    _lastBeatAt = null;
    _beatCount = 0;
  }

  /// Adds one window and returns true when it starts a new beat.
  bool addSample({
    required double levelRms,
    required double bassRms,
    required Duration at,
  }) {
    final targetLevel = loudness(levelRms);
    final targetBass = loudness(bassRms);
    final first = _lastSampleAt == null;
    final backwards = !first && at < _lastSampleAt!;
    _lastSampleAt = at;
    if (first) {
      // Start from the current level instead of treating it as a beat.
      _level = targetLevel;
      _bass = targetBass;
      _slowLevel = targetLevel;
      _fastLevel = targetLevel;
      _slowBass = targetBass;
      _fastBass = targetBass;
      _previousLevel = targetLevel;
      _previousBass = targetBass;
      return false;
    }

    _level += (targetLevel - _level) * 0.45;
    _bass += (targetBass - _bass) * 0.55;
    _slowLevel += (targetLevel - _slowLevel) * 0.06;
    _fastLevel += (targetLevel - _fastLevel) * 0.36;
    _slowBass += (targetBass - _slowBass) * 0.06;
    _fastBass += (targetBass - _fastBass) * 0.38;

    final levelOnset = _fastLevel - _slowLevel;
    final bassOnset = _fastBass - _slowBass;
    final onset = math.max(bassOnset, levelOnset * 0.75);
    final rising =
        targetBass > _previousBass + 0.012 ||
        targetLevel > _previousLevel + 0.02;
    _previousLevel = targetLevel;
    _previousBass = targetBass;
    if (backwards) return false;

    final audible =
        targetLevel >= minLevel &&
        (targetBass >= minBass || targetLevel >= 0.42);
    final lastBeat = _lastBeatAt;
    final gapOk = lastBeat == null || at - lastBeat >= minBeatGap;
    final isBeat = audible && rising && onset >= onsetThreshold && gapOk;
    if (isBeat) {
      _lastBeatAt = at;
      _beatCount++;
    }
    return isBeat;
  }
}
