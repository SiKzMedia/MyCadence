import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mycadence/core/l10n.dart';
import 'package:mycadence/services/audio_analysis.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('BeatDetector loudness', () {
    test('maps RMS to a 55 dB scale and rejects invalid input', () {
      expect(BeatDetector.loudness(1), closeTo(1, 0.0001));
      expect(BeatDetector.loudness(0), 0);
      expect(BeatDetector.loudness(-0.2), 0);
      expect(BeatDetector.loudness(double.nan), 0);
      expect(BeatDetector.loudness(0.001), lessThan(0.01));
      expect(BeatDetector.loudness(0.01), closeTo(0.2727, 0.001));
      expect(BeatDetector.loudness(0.1), closeTo(0.6364, 0.001));
    });
  });

  group('BeatDetector', () {
    const frame = Duration(milliseconds: 40);

    test('detects regular kicks and ignores the baseline between them', () {
      final detector = BeatDetector();
      var at = Duration.zero;
      var beats = 0;
      var kicks = 0;
      const periodFrames = 13; // About 115 BPM at 25 frames per second.
      for (var i = 0; i < 130; i++) {
        final kick = i > 0 && i % periodFrames == 6;
        if (kick) kicks++;
        final beat = detector.addSample(
          levelRms: kick ? 0.28 : 0.06,
          bassRms: kick ? 0.38 : 0.04,
          at: at,
        );
        if (beat) beats++;
        at += frame;
      }
      expect(kicks, 10);
      expect(beats, greaterThanOrEqualTo(kicks - 1));
      expect(beats, lessThanOrEqualTo(kicks));
      expect(detector.beatCount, beats);
      expect(detector.level, closeTo(BeatDetector.loudness(0.06), 0.15));
      expect(detector.bass, closeTo(BeatDetector.loudness(0.04), 0.2));
    });

    test('a steady loud tone does not repeat beats', () {
      final detector = BeatDetector();
      var at = Duration.zero;
      for (var i = 0; i < 100; i++) {
        detector.addSample(levelRms: 0.3, bassRms: 0.3, at: at);
        at += frame;
      }
      expect(detector.beatCount, 0);
      expect(detector.lastBeatAt, isNull);
    });

    test('silence and very quiet noise do not trigger beats', () {
      final detector = BeatDetector();
      var at = Duration.zero;
      for (var i = 0; i < 100; i++) {
        detector.addSample(levelRms: 0, bassRms: 0, at: at);
        at += frame;
      }
      for (var i = 0; i < 100; i++) {
        final wobble = i.isEven ? 0.003 : 0.001;
        detector.addSample(levelRms: wobble, bassRms: wobble, at: at);
        at += frame;
      }
      expect(detector.beatCount, 0);
    });

    test('one beat cannot retrigger inside the minimum gap', () {
      final detector = BeatDetector();
      var at = Duration.zero;
      var beats = 0;
      for (var i = 0; i < 30; i++) {
        final kick = i == 5 || i == 7 || i == 9 || i == 14;
        final beat = detector.addSample(
          levelRms: kick ? 0.3 : 0.06,
          bassRms: kick ? 0.4 : 0.04,
          at: at,
        );
        if (beat) beats++;
        at += frame;
      }
      // Frames 5, 7 and 9 are 80 ms apart, only frame 14 is past the gap.
      expect(beats, 2);
      expect(detector.lastBeatAt, const Duration(milliseconds: 560));
    });

    test('sensitivity presets make beats easier or harder to trigger', () {
      bool fires(BeatDetector detector) {
        var at = Duration.zero;
        for (var i = 0; i < 10; i++) {
          detector.addSample(levelRms: 0.06, bassRms: 0.04, at: at);
          at += frame;
        }
        return detector.addSample(levelRms: 0.2, bassRms: 0.18, at: at);
      }

      final strict = BeatDetector.forSensitivity(0);
      final normal = BeatDetector.forSensitivity(0.5);
      final eager = BeatDetector.forSensitivity(1);
      expect(fires(strict), isFalse);
      expect(fires(normal), isTrue);
      expect(fires(eager), isTrue);
      expect(strict.minBeatGap, const Duration(milliseconds: 320));
      expect(normal.minBeatGap, const Duration(milliseconds: 240));
      expect(eager.minBeatGap, const Duration(milliseconds: 160));
      expect(normal.minBass, closeTo(0.2, 0.0001));
      expect(normal.minLevel, closeTo(0.12, 0.0001));
      expect(normal.onsetThreshold, closeTo(0.05, 0.0001));
      expect(BeatDetector.forSensitivity(-4).minBeatGap, strict.minBeatGap);
      expect(BeatDetector.forSensitivity(9).minBeatGap, eager.minBeatGap);
      expect(
        BeatDetector.forSensitivity(double.nan).minBeatGap,
        normal.minBeatGap,
      );
    });

    test('retuned keeps envelopes and beat history', () {
      const step = Duration(milliseconds: 40);
      final strict = BeatDetector.forSensitivity(0);
      var at = Duration.zero;
      for (var i = 0; i < 6; i++) {
        strict.addSample(levelRms: 0.06, bassRms: 0.04, at: at);
        at += step;
      }
      strict.addSample(levelRms: 0.3, bassRms: 0.4, at: at);
      expect(strict.beatCount, 1);
      final level = strict.level;
      final bass = strict.bass;
      final lastBeatAt = strict.lastBeatAt;

      final eager = strict.retuned(1);
      expect(eager.minBeatGap, const Duration(milliseconds: 160));
      expect(eager.minBass, closeTo(0.08, 0.0001));
      expect(eager.minLevel, closeTo(0.03, 0.0001));
      expect(eager.onsetThreshold, closeTo(0.01, 0.0001));
      expect(eager.beatCount, 1);
      expect(eager.level, level);
      expect(eager.bass, bass);
      expect(eager.lastBeatAt, lastBeatAt);

      // The original detector keeps its own thresholds and history.
      expect(strict.minBeatGap, const Duration(milliseconds: 320));
      expect(strict.beatCount, 1);
    });

    test('reset clears envelopes and beat history', () {
      final detector = BeatDetector();
      detector.addSample(levelRms: 0.06, bassRms: 0.04, at: Duration.zero);
      detector.addSample(
        levelRms: 0.3,
        bassRms: 0.4,
        at: const Duration(milliseconds: 40),
      );
      expect(detector.beatCount, 1);
      expect(detector.level, greaterThan(0));

      detector.reset();
      expect(detector.beatCount, 0);
      expect(detector.level, 0);
      expect(detector.bass, 0);
      expect(detector.lastBeatAt, isNull);
      expect(
        detector.addSample(
          levelRms: 0.3,
          bassRms: 0.4,
          at: const Duration(milliseconds: 500),
        ),
        isFalse,
      );
    });
  });

  group('NativeAudioAnalysisSource', () {
    const channel = MethodChannel('mycadence/audio_test');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    tearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
    });

    test('forwards start and stop to the native runner', () async {
      final calls = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        return null;
      });
      final source = NativeAudioAnalysisSource(
        channel: channel,
        available: true,
      );

      await source.start();
      await source.stop();
      expect(calls, <String>[
        'startAudioLevelMonitor',
        'stopAudioLevelMonitor',
      ]);
    });

    test('turns native level maps into clamped samples', () async {
      messenger.setMockMethodCallHandler(channel, (call) async => null);
      final source = NativeAudioAnalysisSource(
        channel: channel,
        available: true,
      );
      final first = source.samples.first;
      await messenger.handlePlatformMessage(
        channel.name,
        const StandardMethodCodec().encodeMethodCall(
          const MethodCall('onAudioLevel', <String, Object>{
            'level': 0.42,
            'bass': 1.7,
          }),
        ),
        (_) {},
      );
      final sample = await first;
      expect(sample.level, closeTo(0.42, 0.0001));
      expect(sample.bass, 1);

      final next = source.samples.first;
      await messenger.handlePlatformMessage(
        channel.name,
        const StandardMethodCodec().encodeMethodCall(
          const MethodCall('onAudioLevel', <String, Object>{
            'level': double.nan,
            'bass': -0.5,
          }),
        ),
        (_) {},
      );
      final clamped = await next;
      expect(clamped.level, 0);
      expect(clamped.bass, 0);
    });

    test(
      'ignores unrelated calls and invalid payloads without a sample',
      () async {
        messenger.setMockMethodCallHandler(channel, (call) async => null);
        final source = NativeAudioAnalysisSource(
          channel: channel,
          available: true,
        );
        final samples = <AudioLevelSample>[];
        final subscription = source.samples.listen(samples.add);
        addTearDown(subscription.cancel);

        await messenger.handlePlatformMessage(
          channel.name,
          const StandardMethodCodec().encodeMethodCall(
            const MethodCall('onSomethingElse', <String, Object>{'level': 0.5}),
          ),
          (_) {},
        );
        await messenger.handlePlatformMessage(
          channel.name,
          const StandardMethodCodec().encodeMethodCall(
            const MethodCall('onAudioLevel', <String, Object>{'level': 'x'}),
          ),
          (_) {},
        );
        await Future<void>.delayed(Duration.zero);
        expect(samples, isEmpty);
      },
    );

    test('shares one native capture between overlapping consumers', () async {
      final calls = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        return null;
      });
      final source = NativeAudioAnalysisSource(
        channel: channel,
        available: true,
      );

      await source.start();
      await source.start();
      expect(calls, <String>['startAudioLevelMonitor']);

      // A retry asks the native side again without adding a consumer.
      await source.ensureStarted();
      expect(calls, <String>[
        'startAudioLevelMonitor',
        'startAudioLevelMonitor',
      ]);

      // Only the last consumer stops the native capture.
      await source.stop();
      expect(calls.length, 2);
      await source.stop();
      expect(calls, <String>[
        'startAudioLevelMonitor',
        'startAudioLevelMonitor',
        'stopAudioLevelMonitor',
      ]);
      await source.stop();
      expect(calls.length, 3);
    });

    test('ensureStarted does nothing without a consumer', () async {
      final calls = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        return null;
      });
      final source = NativeAudioAnalysisSource(
        channel: channel,
        available: true,
      );
      await source.ensureStarted();
      expect(calls, isEmpty);
    });

    test('does nothing when the platform has no native capture', () async {
      final calls = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        return null;
      });
      final source = NativeAudioAnalysisSource(
        channel: channel,
        available: false,
      );
      await source.start();
      await source.stop();
      expect(calls, isEmpty);
    });

    test('reports capture access and follows native status events', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'audioCaptureAccess') return 'needsAccess';
        return null;
      });
      final source = NativeAudioAnalysisSource(
        channel: channel,
        available: true,
      );
      addTearDown(source.dispose);
      expect(source.access, AudioCaptureAccess.ready);
      var notifications = 0;
      void listener() => notifications++;
      source.addListener(listener);
      addTearDown(() => source.removeListener(listener));

      await source.refreshAccess();
      expect(source.access, AudioCaptureAccess.needsAccess);
      expect(notifications, 1);

      Future<void> pushStatus(String status) async {
        await messenger.handlePlatformMessage(
          channel.name,
          const StandardMethodCodec().encodeMethodCall(
            MethodCall('onAudioCaptureStatus', <String, Object>{
              'status': status,
            }),
          ),
          (_) {},
        );
      }

      await pushStatus('needsConsent');
      expect(source.access, AudioCaptureAccess.needsConsent);
      expect(notifications, 2);
      await pushStatus('denied');
      expect(source.access, AudioCaptureAccess.denied);
      expect(notifications, 3);
      await pushStatus('deniedPermanently');
      expect(source.access, AudioCaptureAccess.deniedPermanently);
      expect(notifications, 4);
      await pushStatus('listening');
      expect(source.access, AudioCaptureAccess.listening);
      expect(notifications, 5);
      // Repeating the current state and unknown values do not notify.
      await pushStatus('listening');
      await pushStatus('somethingElse');
      expect(notifications, 5);
      expect(source.access, AudioCaptureAccess.listening);
    });

    test(
      'retryAccess asks the native side again with the app language',
      () async {
        final calls = <MethodCall>[];
        var status = 'denied';
        messenger.setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          if (call.method == 'audioCaptureAccess') return status;
          if (call.method == 'retryAudioCaptureAccess') {
            status = 'ready';
          }
          return null;
        });
        final source = NativeAudioAnalysisSource(
          channel: channel,
          available: true,
        );
        addTearDown(source.dispose);
        L10n.language = AppLanguage.de;
        addTearDown(() => L10n.language = AppLanguage.en);
        await source.refreshAccess();
        expect(source.access, AudioCaptureAccess.denied);

        var notifications = 0;
        source.addListener(() => notifications++);
        await source.retryAccess();
        final retry = calls.singleWhere(
          (call) => call.method == 'retryAudioCaptureAccess',
        );
        expect(retry.arguments, <String, Object?>{'language': 'de'});
        expect(source.access, AudioCaptureAccess.ready);
        expect(notifications, 1);

        await source.start();
        final start = calls.singleWhere(
          (call) => call.method == 'startAudioLevelMonitor',
        );
        expect(start.arguments, <String, Object?>{'language': 'de'});
        await source.stop();
      },
    );

    test(
      'without native capture access is unavailable and retry is a no-op',
      () async {
        final calls = <String>[];
        messenger.setMockMethodCallHandler(channel, (call) async {
          calls.add(call.method);
          return null;
        });
        final source = NativeAudioAnalysisSource(
          channel: channel,
          available: false,
        );
        addTearDown(source.dispose);
        expect(source.access, AudioCaptureAccess.unavailable);
        await source.refreshAccess();
        await source.retryAccess();
        await source.start();
        expect(source.access, AudioCaptureAccess.unavailable);
        expect(calls, isEmpty);
      },
    );
  });
}
