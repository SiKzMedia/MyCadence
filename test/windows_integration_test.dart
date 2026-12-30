import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mycadence/services/windows_integration.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('mycadence/test_windows');

  Future<void> receive(String method, Object? arguments) async {
    final message = const StandardMethodCodec().encodeMethodCall(
      MethodCall(method, arguments),
    );
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(channel.name, message, (ByteData? _) {});
  }

  test('sends media controls state and clears it again', () async {
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return null;
        });
    final integration = WindowsIntegration(channel: channel)..start();
    addTearDown(integration.dispose);

    await integration.updateMediaControls(
      const MediaControlsState(
        title: 'Titel',
        artist: 'Künstler',
        album: 'Album',
        coverPath: 'C:/cover.jpg',
        playing: true,
        canNext: true,
        canPrevious: false,
        position: Duration(seconds: 12),
        duration: Duration(minutes: 3),
      ),
    );
    await integration.updateMediaControls(
      const MediaControlsState(
        title: 'Ohne Cover',
        artist: 'Kanal',
        album: '',
        playing: false,
        canNext: false,
        canPrevious: false,
        position: Duration.zero,
        duration: Duration.zero,
      ),
    );
    await integration.clearMediaControls();

    expect(calls.map((call) => call.method), <String>[
      'updateMediaControls',
      'updateMediaControls',
      'clearMediaControls',
    ]);
    final first = Map<String, Object?>.from(calls[0].arguments as Map);
    expect(first['title'], 'Titel');
    expect(first['artist'], 'Künstler');
    expect(first['album'], 'Album');
    expect(first['coverPath'], 'C:/cover.jpg');
    expect(first['playing'], isTrue);
    expect(first['canNext'], isTrue);
    expect(first['canPrevious'], isFalse);
    expect(first['positionMs'], 12000);
    expect(first['durationMs'], 180000);
    final second = Map<String, Object?>.from(calls[1].arguments as Map);
    expect(second['coverPath'], '');
    expect(second['playing'], isFalse);
    expect(second['positionMs'], 0);
    expect(calls[2].arguments, isNull);
  });

  test('tells the runner which language is active', () async {
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );
    final integration = WindowsIntegration(channel: channel);
    addTearDown(integration.dispose);

    await integration.setLanguage('en');
    await integration.setLanguage('de');
    await integration.setLanguage('fr');

    expect(calls.map((call) => call.method), <String>[
      'setLanguage',
      'setLanguage',
      'setLanguage',
    ]);
    expect(
      Map<String, Object?>.from(calls[0].arguments as Map)['language'],
      'en',
    );
    expect(
      Map<String, Object?>.from(calls[1].arguments as Map)['language'],
      'de',
    );
    expect(
      Map<String, Object?>.from(calls[2].arguments as Map)['language'],
      'fr',
    );
  });

  test('reports dropped paths and system media buttons', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async => null);
    final integration = WindowsIntegration(channel: channel)..start();
    addTearDown(integration.dispose);
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    final dropped = <List<String>>[];
    final buttons = <String>[];
    final positions = <Duration?>[];
    integration.onPathsDropped = dropped.add;
    integration.onMediaButton = (button, {position}) {
      buttons.add(button);
      positions.add(position);
    };

    await receive('onPathsDropped', <String>['C:/Musik', 'D:/Song.mp3']);
    await receive('onMediaButton', <String, Object>{'button': 'toggle'});
    await receive('onMediaButton', <String, Object>{
      'button': 'seek',
      'positionMs': 4500,
    });
    await pumpEventQueue();

    expect(dropped.single, <String>['C:/Musik', 'D:/Song.mp3']);
    expect(buttons, <String>['toggle', 'seek']);
    expect(positions, <Duration?>[null, const Duration(milliseconds: 4500)]);
  });

  test('switches to the mini player window and back', () async {
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return null;
        });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });
    final integration = WindowsIntegration(channel: channel);
    addTearDown(integration.dispose);

    await integration.setMiniMode(true);
    await integration.setMiniMode(false, width: 500, height: 160);

    expect(calls.map((call) => call.method), <String>[
      'setMiniMode',
      'setMiniMode',
    ]);
    final first = Map<String, Object?>.from(calls[0].arguments as Map);
    expect(first['enabled'], isTrue);
    expect(first['width'], 470.0);
    expect(first['height'], 140.0);
    final second = Map<String, Object?>.from(calls[1].arguments as Map);
    expect(second['enabled'], isFalse);
    expect(second['width'], 500.0);
    expect(second['height'], 160.0);
  });

  test('stays quiet when the native runner is missing', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    final integration = WindowsIntegration(channel: channel)..start();
    addTearDown(integration.dispose);

    await integration.updateMediaControls(
      const MediaControlsState(
        title: 'Titel',
        artist: 'Künstler',
        album: 'Album',
        playing: true,
        canNext: false,
        canPrevious: false,
        position: Duration.zero,
        duration: Duration.zero,
      ),
    );
    await integration.clearMediaControls();
  });
}
