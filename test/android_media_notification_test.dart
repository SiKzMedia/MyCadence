import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mycadence/services/android_media_notification.dart';

const MethodChannel _channel = MethodChannel('mycadence/media_notification');

AndroidMediaNotificationState _state({
  String title = 'Song A',
  String artist = 'Ada',
  String album = 'Album Eins',
  bool playing = false,
  String? coverPath,
  Duration position = Duration.zero,
  Duration duration = Duration.zero,
}) {
  return AndroidMediaNotificationState(
    title: title,
    artist: artist,
    album: album,
    playing: playing,
    coverPath: coverPath,
    position: position,
    duration: duration,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<MethodCall> calls;
  late List<String> commands;
  late List<Duration?> positions;
  late List<bool> blocked;
  late AndroidMediaNotification notification;

  Future<void> receive(Object? arguments) async {
    final done = Completer<void>();
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
          _channel.name,
          const StandardMethodCodec().encodeMethodCall(
            MethodCall('onCommand', arguments),
          ),
          (_) => done.complete(),
        );
    await done.future;
  }

  setUp(() {
    calls = <MethodCall>[];
    commands = <String>[];
    positions = <Duration?>[];
    blocked = <bool>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, (call) async {
          calls.add(call);
          if (call.method == 'ensureNotificationPermission') return true;
          return null;
        });
    notification = AndroidMediaNotification(channel: _channel, enabled: true)
      ..onCommand = (command, {position}) {
        commands.add(command);
        positions.add(position);
      }
      ..onNotificationBlocked = blocked.add
      ..start();
  });

  tearDown(() {
    notification.dispose();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, null);
  });

  test(
    'update sends the track state with position and stop removes it',
    () async {
      await notification.update(
        _state(
          coverPath: '/covers/a.jpg',
          position: const Duration(seconds: 42),
          duration: const Duration(minutes: 3),
        ),
      );
      final sent = calls.where((call) => call.method == 'update').toList();
      expect(sent, hasLength(1));
      expect(sent.single.arguments, <String, Object?>{
        'title': 'Song A',
        'artist': 'Ada',
        'album': 'Album Eins',
        'playing': false,
        'coverPath': '/covers/a.jpg',
        'positionMs': 42000,
        'durationMs': 180000,
        'language': 'en',
      });
      // A paused update does not ask for the notification permission.
      expect(
        calls.where((call) => call.method == 'ensureNotificationPermission'),
        isEmpty,
      );

      await notification.update(_state(title: 'Song B', playing: true));
      await pumpEventQueue();
      expect(
        calls.where((call) => call.method == 'ensureNotificationPermission'),
        hasLength(1),
      );
      expect(blocked, <bool>[false]);

      await notification.stop();
      expect(calls.last.method, 'stop');
    },
  );

  test(
    'asks for the notification permission only once and refreshes',
    () async {
      await notification.update(_state(playing: true));
      await pumpEventQueue();
      // Playing update, permission request result, refresh after the grant.
      expect(
        calls.where((call) => call.method == 'ensureNotificationPermission'),
        hasLength(1),
      );
      expect(calls.where((call) => call.method == 'update'), hasLength(2));

      await notification.update(_state(title: 'Song B', playing: true));
      await notification.update(_state(title: 'Song C', playing: false));
      await pumpEventQueue();
      expect(
        calls.where((call) => call.method == 'ensureNotificationPermission'),
        hasLength(1),
      );
      expect(calls.where((call) => call.method == 'update'), hasLength(4));
    },
  );

  test(
    'a denied notification permission still sends the update and reports it',
    () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_channel, (call) async {
            calls.add(call);
            if (call.method == 'ensureNotificationPermission') return false;
            return null;
          });
      await notification.update(_state(playing: true));
      await pumpEventQueue();
      expect(calls.where((call) => call.method == 'update'), hasLength(1));
      expect(blocked, <bool>[true]);
    },
  );

  test('notification and media session commands reach the callback', () async {
    await receive('toggle');
    await receive('play');
    await receive('pause');
    await receive('next');
    await receive('previous');
    await receive('stop');
    await receive('duck');
    await receive('unduck');
    await pumpEventQueue();
    expect(commands, <String>[
      'toggle',
      'play',
      'pause',
      'next',
      'previous',
      'stop',
      'duck',
      'unduck',
    ]);
    expect(positions, everyElement(isNull));
  });

  test('a seek command carries the target position', () async {
    await receive(<String, Object>{'command': 'seek', 'positionMs': 61500});
    await pumpEventQueue();
    expect(commands, <String>['seek']);
    expect(positions, <Duration?>[const Duration(milliseconds: 61500)]);
  });

  test(
    'disabled instances (other platforms) send nothing and get no commands',
    () async {
      final off = AndroidMediaNotification(channel: _channel, enabled: false)
        ..onCommand = (command, {position}) {
          commands.add(command);
        }
        ..start();
      await off.update(_state(playing: true));
      await off.stop();
      await pumpEventQueue();
      expect(calls, isEmpty);
      expect(commands, isEmpty);
      off.dispose();
    },
  );
}
