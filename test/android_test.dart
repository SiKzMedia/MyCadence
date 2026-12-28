import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:rille/services/android_media.dart';
import 'package:rille/services/app_storage.dart';
import 'package:rille/state/library_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

  group('library first start with folder discovery', () {
    late Directory temp;
    late AppStorage storage;

    setUp(() async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      temp = await Directory.systemTemp.createTemp('rille_android_test_');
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
