import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:mycadence/services/android_media.dart';
import 'package:mycadence/services/app_storage.dart';
import 'package:mycadence/state/library_controller.dart';
import 'package:mycadence/ui/folder_actions.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Fake Android media access that answers the permission and picker calls.
class _FakeAndroidMedia extends AndroidMedia {
  _FakeAndroidMedia({
    this.access = true,
    this.pick = const AndroidFolderPick(AndroidFolderPickStatus.cancelled),
  }) : super(channel: const MethodChannel('mycadence/android'), android: true);

  final bool access;
  final AndroidFolderPick pick;
  bool pickerOpened = false;

  @override
  Future<bool> ensureAccess() async => access;

  @override
  Future<AndroidFolderPick> pickFolder() async {
    pickerOpened = true;
    return pick;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AndroidMedia.collapseFolders', () {
    test('keeps topmost folders and skips app-private folders', () {
      final result = AndroidMedia.collapseFolders(<String>[
        '/storage/emulated/0/Music/Rock/Album',
        '/storage/emulated/0/Music',
        '/storage/emulated/0/Download/Telegram',
        '/storage/emulated/0/Download/Telegram/Audio',
        '/storage/emulated/0/Android/data/com.example/files',
        '/storage/emulated/0/Android/media/com.whatsapp/WhatsApp/Audio',
        '/storage/1A2B-3C4D/Music/Album',
        '  ',
        '',
      ]);
      expect(result, hasLength(3));
      expect(result, <String>[
        '/storage/emulated/0/Music',
        '/storage/1A2B-3C4D/Music/Album',
        '/storage/emulated/0/Download/Telegram',
      ]);
    });

    test('skips storage roots so the folders inside stay', () {
      final result = AndroidMedia.collapseFolders(<String>[
        '/storage/emulated/0',
        '/storage/emulated/0/Music/Rock',
        '/storage/1A2B-3C4D',
        '/storage/1A2B-3C4D/Music',
      ]);
      expect(
        result,
        unorderedEquals(<String>[
          '/storage/emulated/0/Music/Rock',
          '/storage/1A2B-3C4D/Music',
        ]),
      );
    });

    test('normalizes paths and keeps a folder with a similar name', () {
      final result = AndroidMedia.collapseFolders(<String>[
        '/storage/emulated/0/Music',
        '/storage/emulated/0/Music2/Album',
        '/storage/emulated/0/./Music/../Music/Rock',
      ]);
      expect(result, <String>[
        '/storage/emulated/0/Music',
        '/storage/emulated/0/Music2/Album',
      ]);
    });
  });

  group('AndroidMedia.pickFolder', () {
    const channel = MethodChannel('mycadence/android');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    late List<String> calls;

    void mock(Future<Object?> Function(MethodCall call) handler) {
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        return handler(call);
      });
    }

    setUp(() {
      calls = <String>[];
    });

    tearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
    });

    test('returns the folder picked in the system picker', () async {
      mock((_) async => '/storage/emulated/0/Music/Rock');
      final media = AndroidMedia(channel: channel, android: true);
      final pick = await media.pickFolder();
      expect(pick.status, AndroidFolderPickStatus.picked);
      expect(pick.path, '/storage/emulated/0/Music/Rock');
      expect(calls, <String>['pickFolder']);
    });

    test('treats a closed picker as cancelled', () async {
      mock((_) async => null);
      final pick = await AndroidMedia(
        channel: channel,
        android: true,
      ).pickFolder();
      expect(pick.status, AndroidFolderPickStatus.cancelled);
      expect(pick.path, isNull);
    });

    test('maps the picker errors to clear outcomes', () async {
      Future<AndroidFolderPick> pickFor(Object error) async {
        mock((_) async => throw error);
        return AndroidMedia(channel: channel, android: true).pickFolder();
      }

      expect(
        (await pickFor(PlatformException(code: 'unsupported_folder'))).status,
        AndroidFolderPickStatus.unsupported,
      );
      expect(
        (await pickFor(PlatformException(code: 'root_folder'))).status,
        AndroidFolderPickStatus.root,
      );
      expect(
        (await pickFor(PlatformException(code: 'picker_pending'))).status,
        AndroidFolderPickStatus.cancelled,
      );
      expect(
        (await pickFor(PlatformException(code: 'picker_failed'))).status,
        AndroidFolderPickStatus.failed,
      );
      expect(
        (await pickFor(MissingPluginException())).status,
        AndroidFolderPickStatus.failed,
      );
    });

    test('does not open a picker on other systems', () async {
      mock((_) async => '/storage/emulated/0/Music');
      final pick = await AndroidMedia(
        channel: channel,
        android: false,
      ).pickFolder();
      expect(pick.status, AndroidFolderPickStatus.cancelled);
      expect(calls, isEmpty);
    });

    test('opens the Android app settings for denied audio access', () async {
      mock((_) async => true);
      final media = AndroidMedia(channel: channel, android: true);
      expect(await media.openAppSettings(), isTrue);
      expect(calls, <String>['openAppSettings']);

      mock((_) async => throw PlatformException(code: 'settings_failed'));
      expect(await media.openAppSettings(), isFalse);
      expect(
        await AndroidMedia(channel: channel, android: false).openAppSettings(),
        isFalse,
      );
    });
  });

  group('addAndroidFolder', () {
    late Directory temp;
    late LibraryController library;

    setUp(() async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      temp = await Directory.systemTemp.createTemp('mycadence_android_pick_');
      final storage = AppStorage(supportDirectory: () async => temp);
      library = LibraryController(
        storage: storage,
        autoFetchOnlineCovers: false,
        autoWatch: false,
        // First start on Android: the fake media layer finds nothing yet.
        discoverAndroidFolders: () async => const <String>[],
      );
      addTearDown(library.dispose);
      await library.initialize();
    });

    tearDown(() async {
      if (await temp.exists()) await temp.delete(recursive: true);
    });

    test('adds the picked folder to the library', () async {
      final music = p.join(temp.path, 'Download', 'Rock');
      Directory(music).createSync(recursive: true);
      final song = p.join(music, 'Lied.mp3');
      File(song).writeAsBytesSync(List<int>.filled(64, 0));
      final media = _FakeAndroidMedia(
        pick: AndroidFolderPick(AndroidFolderPickStatus.picked, path: music),
      );
      final message = await addAndroidFolder(library, media: media);
      expect(message, isNull);
      expect(media.pickerOpened, isTrue);
      expect(library.folders, <String>[music]);
      expect(library.tracks.map((track) => track.path), <String>[song]);
    });

    test('adds the picked SD card folder', () async {
      final music = p.join(temp.path, '1A2B-3C4D', 'Music');
      Directory(music).createSync(recursive: true);
      final song = p.join(music, 'Lied.mp3');
      File(song).writeAsBytesSync(List<int>.filled(64, 0));
      final media = _FakeAndroidMedia(
        pick: AndroidFolderPick(AndroidFolderPickStatus.picked, path: music),
      );
      expect(await addAndroidFolder(library, media: media), isNull);
      expect(library.folders, <String>[music]);
      expect(library.tracks.map((track) => track.path), <String>[song]);
    });

    test('uses the folder picked in the in-app folder browser', () async {
      final music = p.join(temp.path, 'Download', 'Rock');
      Directory(music).createSync(recursive: true);
      final song = p.join(music, 'Lied.mp3');
      File(song).writeAsBytesSync(List<int>.filled(64, 0));
      final media = _FakeAndroidMedia();
      final message = await addAndroidFolder(
        library,
        media: media,
        pick: () async =>
            AndroidFolderPick(AndroidFolderPickStatus.picked, path: music),
      );
      expect(message, isNull);
      expect(media.pickerOpened, isFalse);
      expect(library.folders, <String>[music]);
      expect(library.tracks.map((track) => track.path), <String>[song]);
    });

    test('says when the picked folder is already in the library', () async {
      final music = p.join(temp.path, 'Music');
      Directory(music).createSync(recursive: true);
      File(p.join(music, 'Lied.mp3')).writeAsBytesSync(List<int>.filled(64, 0));
      final media = _FakeAndroidMedia(
        pick: AndroidFolderPick(AndroidFolderPickStatus.picked, path: music),
      );
      expect(await addAndroidFolder(library, media: media), isNull);
      expect(
        await addAndroidFolder(library, media: media),
        'This folder is already in your library.',
      );
    });

    test('says when the picked folder has no music', () async {
      final notes = p.join(temp.path, 'Notes');
      Directory(notes).createSync(recursive: true);
      File(p.join(notes, 'readme.txt')).writeAsStringSync('no music here');
      final media = _FakeAndroidMedia(
        pick: AndroidFolderPick(AndroidFolderPickStatus.picked, path: notes),
      );
      final message = await addAndroidFolder(library, media: media);
      expect(message, 'No music files were found in this folder.');
      // An empty folder is not kept, so the user can try another folder.
      expect(library.folders, isEmpty);
      expect(library.tracks, isEmpty);
    });

    test('returns no message when the picker is cancelled', () async {
      final media = _FakeAndroidMedia();
      expect(await addAndroidFolder(library, media: media), isNull);
      expect(media.pickerOpened, isTrue);
      expect(library.folders, isEmpty);
    });

    test('asks for audio access before opening the picker', () async {
      final media = _FakeAndroidMedia(access: false);
      final message = await addAndroidFolder(library, media: media);
      expect(message, contains('needs access to your audio files'));
      expect(media.pickerOpened, isFalse);
      expect(library.folders, isEmpty);
    });

    test('tells denied audio access apart from other messages', () {
      expect(
        isAndroidAudioAccessMessage(
          'MyCadence needs access to your audio files. Allow it in the Android settings.',
        ),
        isTrue,
      );
      expect(
        isAndroidAudioAccessMessage('The folder could not be opened.'),
        isFalse,
      );
    });

    test('returns a message when the folder browser fails', () async {
      final media = _FakeAndroidMedia();
      final message = await addAndroidFolder(
        library,
        media: media,
        pick: () async => throw StateError('browser broke'),
      );
      expect(message, 'The folder could not be opened.');
      expect(media.pickerOpened, isFalse);
      expect(library.folders, isEmpty);
    });

    test('explains why a picked folder cannot be added', () async {
      var media = _FakeAndroidMedia(
        pick: const AndroidFolderPick(AndroidFolderPickStatus.unsupported),
      );
      expect(
        await addAndroidFolder(library, media: media),
        contains('internal storage or on the SD card'),
      );

      media = _FakeAndroidMedia(
        pick: const AndroidFolderPick(AndroidFolderPickStatus.root),
      );
      expect(
        await addAndroidFolder(library, media: media),
        contains('Pick a folder inside the storage'),
      );

      media = _FakeAndroidMedia(
        pick: const AndroidFolderPick(AndroidFolderPickStatus.failed),
      );
      expect(
        await addAndroidFolder(library, media: media),
        'The folder could not be opened.',
      );
      expect(library.folders, isEmpty);
    });
  });

  group('library first start with folder discovery', () {
    late Directory temp;
    late AppStorage storage;

    setUp(() async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      temp = await Directory.systemTemp.createTemp('mycadence_android_test_');
      storage = AppStorage(supportDirectory: () async => temp);
    });

    tearDown(() async {
      if (await temp.exists()) await temp.delete(recursive: true);
    });

    test('adds discovered folders once and reuses them next time', () async {
      final music = p.join(temp.path, 'Music');
      final downloads = p.join(temp.path, 'Download');
      Directory(music).createSync(recursive: true);
      Directory(downloads).createSync(recursive: true);
      var calls = 0;
      final library = LibraryController(
        storage: storage,
        autoFetchOnlineCovers: false,
        autoWatch: false,
        discoverAndroidFolders: () async {
          calls++;
          // AndroidMedia already collapses nested folders and removes
          // duplicates; the controller cleans the list once more.
          return <String>[music, downloads, '$music/'];
        },
      );
      addTearDown(library.dispose);
      await library.initialize();
      expect(calls, 1);
      expect(library.folders, <String>[music, downloads]);
      expect(await storage.loadFoldersConfigured(), isTrue);

      final next = LibraryController(
        storage: storage,
        autoFetchOnlineCovers: false,
        autoWatch: false,
        discoverAndroidFolders: () async {
          calls++;
          return const <String>[];
        },
      );
      addTearDown(next.dispose);
      await next.initialize();
      expect(calls, 1);
      expect(next.folders, <String>[music, downloads]);
    });

    test('keeps an empty library when discovery fails', () async {
      final library = LibraryController(
        storage: storage,
        autoFetchOnlineCovers: false,
        autoWatch: false,
        discoverAndroidFolders: () async => throw StateError('kein Zugriff'),
      );
      addTearDown(library.dispose);
      await library.initialize();
      expect(library.folders, isEmpty);
      expect(library.isLoading, isFalse);
      expect(await storage.loadFoldersConfigured(), isTrue);
    });
  });
}
