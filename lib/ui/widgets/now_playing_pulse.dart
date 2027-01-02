import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/app_theme.dart';
import '../../models/app_settings.dart';
import '../../services/audio_analysis.dart';
import 'cover_art.dart';

/// A soft ambient pulse behind Now Playing, tinted by the current cover.
///
/// While [analyzeOutput] is true and an audio source is available, the glow
/// follows the measured audio level and flashes softly on detected beats.
/// Without an audio source (other systems, tests or remote Spotify devices)
/// it falls back to breathing at the playback tempo. Pausing freezes it,
/// muting hides it, and disabled animations or reduced motion keep it still.
class NowPlayingPulse extends StatefulWidget {
  const NowPlayingPulse({
    super.key,
    required this.seed,
    required this.playing,
    required this.volume,
    required this.tempo,
    this.analyzeOutput = true,
    this.audioSource,
    this.tuning,
  });

  final String seed;
  final bool playing;

  /// Playback volume from 0 to 1; scales how bright the glow gets. At 0 the
  /// glow is hidden and the pulse does not run.
  final double volume;

  /// Playback tempo factor; a faster tempo makes the fallback pulse quicker.
  final double tempo;

  /// Whether the audio output is analysed. False for Spotify playback on a
  /// device other than this one, where the capture hears no audio.
  final bool analyzeOutput;

  /// Source override for tests; defaults to the native platform capture.
  final AudioAnalysisSource? audioSource;

  /// Tuning for previews; null follows the Music pulse settings.
  final AudioPulseValues? tuning;

  static const Duration _basePeriod = Duration(milliseconds: 1200);

  @override
  State<NowPlayingPulse> createState() => NowPlayingPulseState();
}

double _clampVolume(double volume) {
  return volume.isFinite ? volume.clamp(0.0, 1.0).toDouble() : 1.0;
}

bool _isAudible(double volume) => _clampVolume(volume) > 0.001;

/// State of [NowPlayingPulse], with read-only values for tests.
class NowPlayingPulseState extends State<NowPlayingPulse>
    with TickerProviderStateMixin {
  static const Duration _sampleTimeout = Duration(milliseconds: 350);
  static const Duration _silentFallbackDelay = Duration(milliseconds: 1500);
  static const Duration _restartInterval = Duration(seconds: 2);
  Duration _beatDecay = AudioPulseTuning.beatDecay(
    AudioPulseTuning.defaultSmoothness,
  );
  double _levelSmoothingSeconds = AudioPulseTuning.levelSmoothingSeconds(
    AudioPulseTuning.defaultSmoothness,
  );
  static const double _audibleRms = 0.002;

  BeatDetector _detector = BeatDetector();
  double _beatSensitivity = AudioPulseTuning.defaultBeatSensitivity;
  final _PulseSignal _signal = _PulseSignal();
  Ticker? _ticker;
  StreamSubscription<AudioLevelSample>? _sampleSubscription;
  AudioAnalysisSource? _source;

  Duration _period = NowPlayingPulse._basePeriod;
  Duration _playTime = Duration.zero;
  Duration _lastTickElapsed = Duration.zero;
  Duration? _lastPacketAt;
  Duration _lastAudibleAt = Duration.zero;
  Duration _lastRestartAttempt = Duration.zero;
  Duration? _lastBeatAt;
  double _phase = 0;
  double _targetLevel = 0;
  double _targetBass = 0;
  double _displayLevel = 0;
  double _displayBass = 0;
  double _beatValue = 0;
  bool _reduceMotion = false;
  bool _audioRunning = false;
  bool _live = false;

  /// Current position of the fallback breathing cycle, from 0 to 1.
  double get pulseValue => _phase;

  /// True while the pulse ticker is running.
  bool get isPulsing => _ticker?.isActive ?? false;

  /// Length of one fallback pulse cycle, scaled by motion pace and tempo.
  Duration get pulsePeriod => _period;

  /// True while the pulse follows measured audio instead of the fallback.
  bool get isAudioLive => _live;

  /// Smoothed full-band audio level from 0 to 1.
  double get audioLevel => _displayLevel;

  /// Smoothed bass level from 0 to 1.
  double get audioBass => _displayBass;

  /// Decaying beat envelope from 0 to 1; 1 right after a detected beat.
  double get beatValue => _live ? _beatValue : 0;

  /// Number of beats detected since the last reset.
  int get beatCount => _detector.beatCount;

  /// Time constant for level and bass smoothing, in seconds.
  double get levelSmoothingSeconds => _levelSmoothingSeconds;

  /// Decay time of a beat flash.
  Duration get beatDecay => _beatDecay;

  AudioPulseValues get _effectiveTuning =>
      widget.tuning ??
      AudioPulseValues(
        reactive: AppLook.audioReactive,
        strength: AppLook.audioPulseStrength,
        smoothness: AppLook.audioPulseSmoothness,
        beatSensitivity: AppLook.audioPulseBeatSensitivity,
      );

  /// Strength multiplier for the live glow; 1 at the default 70 % setting.
  double get reactionGain =>
      AudioPulseTuning.reactionGain(_effectiveTuning.strength);

  /// Live audio is only used while the reaction is on and not at 0 %.
  bool get _audioActive => _effectiveTuning.reactive && reactionGain > 0;

  bool get _shouldAnimate =>
      widget.playing && !_reduceMotion && _isAudible(widget.volume);

  AudioAnalysisSource? _resolveSource() {
    if (!widget.analyzeOutput) return null;
    return widget.audioSource ?? defaultAudioAnalysisSource();
  }

  @override
  void initState() {
    super.initState();
    _applyAudioTuning();
    _source = _resolveSource();
    _sampleSubscription = _source?.samples.listen(_onSample);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant NowPlayingPulse oldWidget) {
    super.didUpdateWidget(oldWidget);
    final sourceChanged =
        oldWidget.analyzeOutput != widget.analyzeOutput ||
        oldWidget.audioSource != widget.audioSource;
    final seedChanged = oldWidget.seed != widget.seed;
    final tuningChanged = oldWidget.tuning != widget.tuning;
    if (seedChanged) _phase = 0;
    if (sourceChanged) {
      _resetAudioVisuals();
      _reattachSource();
    } else if (seedChanged) {
      _resetAudioVisuals();
    }
    if (sourceChanged ||
        seedChanged ||
        tuningChanged ||
        oldWidget.playing != widget.playing ||
        oldWidget.tempo != widget.tempo ||
        _isAudible(oldWidget.volume) != _isAudible(widget.volume)) {
      _sync();
    }
  }

  void _reattachSource() {
    final wasRunning = _audioRunning;
    _audioRunning = false;
    final previousSubscription = _sampleSubscription;
    _sampleSubscription = null;
    if (previousSubscription != null) {
      unawaited(previousSubscription.cancel());
    }
    final previousSource = _source;
    if (wasRunning && previousSource != null) {
      _fireAndForget(previousSource.stop());
    }
    _source = _resolveSource();
    _sampleSubscription = _source?.samples.listen(_onSample);
  }

  void _sync() {
    _applyAudioTuning();
    _reduceMotion =
        !AppMotion.enabled ||
        (MediaQuery.maybeOf(context)?.disableAnimations ?? false);
    final tempo = widget.tempo.isFinite
        ? widget.tempo.clamp(0.5, 1.5).toDouble()
        : 1.0;
    final pace = AppMotion.pace.isFinite && AppMotion.pace > 0
        ? AppMotion.pace
        : 1.0;
    _period = Duration(
      milliseconds: (NowPlayingPulse._basePeriod.inMilliseconds * pace / tempo)
          .round()
          .clamp(450, 10000),
    );
    if (!_shouldAnimate) {
      _ticker?.stop();
      if (_reduceMotion || !_isAudible(widget.volume)) {
        _phase = 0;
        _resetAudioVisuals();
      }
      _syncAudioRunning();
      return;
    }
    _ticker ??= createTicker(_onTick);
    if (!_ticker!.isActive) {
      _lastTickElapsed = Duration.zero;
      _ticker!.start();
    }
    _syncAudioRunning();
  }

  void _applyAudioTuning() {
    final tuning = _effectiveTuning;
    _levelSmoothingSeconds = AudioPulseTuning.levelSmoothingSeconds(
      tuning.smoothness,
    );
    _beatDecay = AudioPulseTuning.beatDecay(tuning.smoothness);
    final sensitivity = AudioPulseTuning.clampUnit(
      tuning.beatSensitivity,
      fallback: AudioPulseTuning.defaultBeatSensitivity,
    );
    if ((sensitivity - _beatSensitivity).abs() > 0.0001) {
      _beatSensitivity = sensitivity;
      // Keep the live envelopes and beat history while the thresholds change.
      _detector = _detector.retuned(sensitivity);
    }
  }

  void _syncAudioRunning() {
    if (!_audioActive &&
        (_live || _beatValue != 0 || _displayLevel != 0 || _displayBass != 0)) {
      _resetAudioVisuals();
    }
    final wantAudio = _shouldAnimate && _audioActive && _source != null;
    if (wantAudio == _audioRunning) return;
    _audioRunning = wantAudio;
    final source = _source;
    if (source == null) return;
    _lastPacketAt = null;
    if (wantAudio) {
      _lastRestartAttempt = _playTime;
      _fireAndForget(source.start());
    } else {
      _fireAndForget(source.stop());
    }
  }

  void _fireAndForget(Future<void> action) {
    unawaited(action.catchError((Object _) {}));
  }

  void _leaveLiveForFallback() {
    _detector.reset();
    _lastBeatAt = null;
    _lastAudibleAt = Duration.zero;
    _beatValue = 0;
    _targetLevel = 0;
    _targetBass = 0;
    _displayLevel = 0;
    _displayBass = 0;
    _live = false;
  }

  void _resetAudioVisuals() {
    _leaveLiveForFallback();
    _publishSignal();
  }

  void _restartAudioIfNeeded() {
    final source = _source;
    if (!_audioRunning || source == null) return;
    if (_playTime - _lastRestartAttempt < _restartInterval) return;
    _lastRestartAttempt = _playTime;
    _fireAndForget(source.ensureStarted());
  }

  void _publishSignal() {
    _signal.update(
      live: _live,
      phase: _phase,
      drift: _playTime.inMicroseconds / 1e6,
      level: _displayLevel,
      bass: _displayBass,
      beat: _live ? _beatValue : 0,
    );
  }

  void _onSample(AudioLevelSample sample) {
    if (!_audioRunning || !_shouldAnimate || !_audioActive) return;
    _lastPacketAt = _playTime;
    final audible = sample.level >= _audibleRms || sample.bass >= _audibleRms;
    final wasLive = _live;
    if (!wasLive) {
      if (!audible) return;
      _detector.reset();
    }
    final beat = _detector.addSample(
      levelRms: sample.level,
      bassRms: sample.bass,
      at: _playTime,
    );
    _targetLevel = _detector.level;
    _targetBass = _detector.bass;
    if (audible) _lastAudibleAt = _playTime;
    if (!wasLive) {
      _live = true;
      _displayLevel = _detector.level;
      _displayBass = _detector.bass;
    }
    if (beat) {
      _lastBeatAt = _playTime;
      _beatValue = 1;
    }
  }

  double _beatEnvelopeAt(Duration now) {
    final beatAt = _lastBeatAt;
    if (beatAt == null) return 0;
    final elapsed = now - beatAt;
    if (elapsed <= Duration.zero) return 1;
    return math.exp(-elapsed.inMicroseconds / _beatDecay.inMicroseconds);
  }

  void _onTick(Duration elapsed) {
    final dt = elapsed - _lastTickElapsed;
    _lastTickElapsed = elapsed;
    final seconds = dt.inMicroseconds > 0 ? dt.inMicroseconds / 1e6 : 0.0;
    if (seconds > 0) {
      _playTime += dt;
      final periodSeconds = _period.inMicroseconds / 1e6;
      if (periodSeconds > 0) {
        _phase = (_phase + seconds / periodSeconds) % 1.0;
      }
      final lastPacket = _lastPacketAt;
      if (_live) {
        if (lastPacket != null && _playTime - lastPacket > _sampleTimeout) {
          _resetAudioVisuals();
          _restartAudioIfNeeded();
        } else if (_playTime - _lastAudibleAt > _silentFallbackDelay) {
          _leaveLiveForFallback();
        } else {
          final smoothing = 1 - math.exp(-seconds / _levelSmoothingSeconds);
          _displayLevel += (_targetLevel - _displayLevel) * smoothing;
          _displayBass += (_targetBass - _displayBass) * smoothing;
          _beatValue = _beatEnvelopeAt(_playTime);
        }
      } else if (_audioRunning &&
          (lastPacket == null || _playTime - lastPacket > _sampleTimeout)) {
        _restartAudioIfNeeded();
      }
    }
    _publishSignal();
  }

  @override
  void dispose() {
    _ticker?.dispose();
    _ticker = null;
    final subscription = _sampleSubscription;
    _sampleSubscription = null;
    if (subscription != null) {
      unawaited(subscription.cancel());
    }
    if (_audioRunning) {
      _audioRunning = false;
      final source = _source;
      if (source != null) _fireAndForget(source.stop());
    }
    _signal.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = coverThemeFor(widget.seed);
    final strength = math.sqrt(_clampVolume(widget.volume));
    final secondary = Color.lerp(
      theme.palette.colors[4],
      AppColors.accent,
      0.4,
    )!;
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _PulsePainter(
            signal: _signal,
            primary: theme.palette.glow,
            secondary: secondary,
            strength: strength,
            reaction: reactionGain,
            style: theme.style,
          ),
        ),
      ),
    );
  }
}

class _PulseSignal extends ChangeNotifier {
  bool live = false;
  double phase = 0;
  double drift = 0;
  double level = 0;
  double bass = 0;
  double beat = 0;

  void update({
    required bool live,
    required double phase,
    required double drift,
    required double level,
    required double bass,
    required double beat,
  }) {
    this.live = live;
    this.phase = phase;
    this.drift = drift;
    this.level = level;
    this.bass = bass;
    this.beat = beat;
    notifyListeners();
  }
}

class _PulsePainter extends CustomPainter {
  _PulsePainter({
    required this.signal,
    required this.primary,
    required this.secondary,
    required this.strength,
    required this.reaction,
    required this.style,
  }) : super(repaint: signal);

  final _PulseSignal signal;
  final Color primary;
  final Color secondary;
  final double strength;
  final double reaction;
  final int style;

  static double _swell(double phase) {
    final wave = 0.5 - 0.5 * math.cos(phase * 2 * math.pi);
    return wave * wave * (3 - 2 * wave);
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || strength <= 0) return;
    final live = signal.live && reaction > 0;
    final phase = signal.phase;
    final level = live ? signal.level.clamp(0.0, 1.0).toDouble() : 0.0;
    final bass = live ? signal.bass.clamp(0.0, 1.0).toDouble() : 0.0;
    final beat = live ? signal.beat.clamp(0.0, 1.0).toDouble() : 0.0;
    final wide = size.width >= 1060;
    final maxDim = math.max(size.width, size.height);
    final drift = live
        ? math.sin(signal.drift * 0.55 + style * 0.8)
        : math.sin((phase + style * 0.125) * math.pi * 2);
    final first = live ? level * 0.55 + beat * 0.65 : _swell(phase);
    final second = live
        ? bass * 0.7 + beat * 0.35
        : _swell((phase + 0.3) % 1.0);

    final firstCenter = wide
        ? Offset(
            size.width * (0.32 + 0.02 * drift),
            size.height * (0.50 + 0.015 * drift),
          )
        : Offset(
            size.width * (0.50 + 0.015 * drift),
            size.height * (0.32 + 0.01 * drift),
          );
    _drawGlow(
      canvas,
      firstCenter,
      maxDim *
          (live
              ? 0.54 + reaction * (0.04 * level + 0.09 * beat)
              : 0.56 + 0.07 * first),
      primary,
      (live
              ? 0.025 + reaction * (0.13 * level + 0.13 * beat)
              : 0.10 + 0.12 * first) *
          strength,
    );

    final secondCenter = wide
        ? Offset(
            size.width * (0.80 - 0.025 * drift),
            size.height * (0.76 + 0.02 * second),
          )
        : Offset(
            size.width * (0.84 - 0.03 * drift),
            size.height * (0.70 + 0.015 * second),
          );
    _drawGlow(
      canvas,
      secondCenter,
      maxDim *
          (live
              ? 0.38 + reaction * (0.05 * bass + 0.045 * beat)
              : 0.40 + 0.06 * second),
      secondary,
      (live
              ? 0.018 + reaction * (0.075 * bass + 0.055 * level)
              : 0.05 + 0.07 * second) *
          strength,
    );
  }

  void _drawGlow(
    Canvas canvas,
    Offset center,
    double radius,
    Color color,
    double alpha,
  ) {
    if (radius <= 0 || alpha <= 0) return;
    final shade = RadialGradient(
      colors: <Color>[
        color.withValues(alpha: alpha.clamp(0.0, 1.0)),
        color.withValues(alpha: (alpha * 0.45).clamp(0.0, 1.0)),
        color.withValues(alpha: 0),
      ],
      stops: const <double>[0, 0.45, 1],
    ).createShader(Rect.fromCircle(center: center, radius: radius));
    canvas.drawCircle(center, radius, Paint()..shader = shade);
  }

  @override
  bool shouldRepaint(covariant _PulsePainter oldDelegate) {
    return oldDelegate.primary != primary ||
        oldDelegate.secondary != secondary ||
        oldDelegate.strength != strength ||
        oldDelegate.reaction != reaction ||
        oldDelegate.style != style;
  }
}
