import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:mycadence/core/l10n.dart';
import 'package:mycadence/models/app_settings.dart';
import 'package:mycadence/models/playlist.dart';
import 'package:mycadence/models/track.dart';
import 'package:mycadence/services/app_storage.dart';
import 'package:mycadence/services/library_scanner.dart';
import 'package:mycadence/state/settings_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

Track _track(String title) {
  return Track(
    path: 'C:/Musik/$title.mp3',
    title: title,
    artist: 'Künstler',
    albumTag: 'Album',
    albumArtistTag: 'Künstler',
    coverPath: null,
    duration: const Duration(minutes: 3),
    year: 2024,
    trackNumber: null,
    discNumber: null,
    genre: null,
    sizeBytes: 1024,
    modifiedAt: DateTime(2024, 1, 1),
    rootFolder: 'C:/Musik',
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('backup export and import', () {
    test('round-trips favourites, history, playlists and settings', () async {
      final storage = AppStorage();
      await storage.saveFolders(<String>['C:/Musik']);
      await storage.saveFavorites(<String>['C:/Musik/A.mp3', 'C:/Musik/B.mp3']);
      await storage.saveRecentTracks(<Track>[_track('A'), _track('B')]);
      final playlist = Playlist(
        id: 'pl-1',
        name: 'Meine Liste',
        tracks: <Track>[_track('A')],
        createdAt: DateTime(2024, 5, 1),
        updatedAt: DateTime(2024, 5, 2),
      );
      await storage.savePlaylists(<Playlist>[playlist]);
      await storage.saveAppSettings(
        const AppSettings(
          accent: AccentPreset.amber,
          normalizeVolume: true,
          onlineCovers: false,
        ),
      );
      await storage.saveVolume(0.42);
      await storage.saveShuffle(true);
      await storage.saveRepeatIndex(2);

      final raw = await storage.exportUserBackup();

      SharedPreferences.setMockInitialValues(<String, Object>{});
      final fresh = AppStorage();
      expect(await fresh.loadFolders(), isEmpty);

      final result = await fresh.importUserBackup(raw);

      expect(result.favorites, 2);
      expect(result.recent, 2);
      expect(result.playlists, 1);
      expect(result.settings, isTrue);
      expect(await fresh.loadFavorites(), <String>[
        'C:/Musik/A.mp3',
        'C:/Musik/B.mp3',
      ]);
      expect(
        (await fresh.loadRecentTracks()).map((track) => track.title),
        <String>['A', 'B'],
      );
      final restored = await fresh.loadPlaylists();
      expect(restored.single.name, 'Meine Liste');
      expect(restored.single.tracks.single.title, 'A');
      final settings = await fresh.loadAppSettings();
      expect(settings, isNotNull);
      expect(settings!.normalizeVolume, isTrue);
      expect(settings.accent, AccentPreset.amber);
      expect(settings.onlineCovers, isFalse);
      expect(await fresh.loadVolume(), closeTo(0.42, 0.0001));
      expect(await fresh.loadShuffle(), isTrue);
      expect(await fresh.loadRepeatIndex(), 2);
      // Folders are never part of a backup.
      expect(await fresh.loadFolders(), isEmpty);
    });

    test('rejects text that is not a MyCadence backup', () async {
      final storage = AppStorage();
      await expectLater(
        storage.importUserBackup('kein json'),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            'The file is not a valid backup.',
          ),
        ),
      );
      await expectLater(
        storage.importUserBackup('{"app":"Other","version":1}'),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            'The file is not a MyCadence backup.',
          ),
        ),
      );
      await expectLater(
        storage.importUserBackup('{"app":"MyCadence","version":99}'),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            'This backup comes from a newer version of MyCadence.',
          ),
        ),
      );

      // The messages are localized: German comes back after switching.
      L10n.language = AppLanguage.de;
      addTearDown(() => L10n.language = AppLanguage.en);
      await expectLater(
        storage.importUserBackup('kein json'),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            'Die Datei ist keine gültige Sicherung.',
          ),
        ),
      );
      await expectLater(
        storage.importUserBackup('{"app":"Other","version":1}'),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            'Die Datei ist keine MyCadence-Sicherung.',
          ),
        ),
      );
    });

    test('exports the new name and still imports a Rille backup', () async {
      final storage = AppStorage();
      await storage.saveFavorites(<String>['C:/Musik/A.mp3']);
      final exported = await storage.exportUserBackup();
      expect(exported, contains('"app": "MyCadence"'));
      final legacy = exported.replaceFirst(
        '"app": "MyCadence"',
        '"app": "Rille"',
      );
      expect(legacy, contains('"app": "Rille"'));

      SharedPreferences.setMockInitialValues(<String, Object>{});
      final fresh = AppStorage();
      final result = await fresh.importUserBackup(legacy);
      expect(result.favorites, 1);
      expect(await fresh.loadFavorites(), <String>['C:/Musik/A.mp3']);
    });

    test('importing an empty backup resets to empty data', () async {
      final storage = AppStorage();
      final raw = await storage.exportUserBackup();

      await storage.saveFavorites(<String>['C:/Musik/B.mp3']);
      final result = await storage.importUserBackup(raw);

      expect(result.favorites, 0);
      expect(await storage.loadFavorites(), isEmpty);
    });
  });

  group('settings', () {
    test('normalizeVolume defaults to off and survives JSON', () {
      expect(const AppSettings().normalizeVolume, isFalse);
      const settings = AppSettings(normalizeVolume: true);
      expect(settings.toJson()['normalizeVolume'], isTrue);
      expect(AppSettings.fromJson(settings.toJson()).normalizeVolume, isTrue);
      expect(
        AppSettings.fromJson(<String, dynamic>{'accent': 'amber'})
            .normalizeVolume,
        isFalse,
      );
      expect(settings.copyWith(onlineCovers: false).normalizeVolume, isTrue);
    });

    test('SettingsController stores and reloads normalizeVolume', () async {
      final storage = AppStorage();
      final controller = SettingsController(storage: storage);
      await controller.initialize();
      expect(controller.normalizeVolume, isFalse);

      await controller.setNormalizeVolume(true);
      expect(controller.normalizeVolume, isTrue);

      final reloaded = SettingsController(storage: storage);
      await reloaded.initialize();
      expect(reloaded.normalizeVolume, isTrue);

      await controller.setNormalizeVolume(false);
      expect(controller.normalizeVolume, isFalse);
    });
  });

  group('search text', () {
    test('includes genre and year', () {
      final track = Track(
        path: 'C:/Musik/x.mp3',
        title: 'Nachtlied',
        artist: 'Ada',
        albumTag: null,
        albumArtistTag: null,
        coverPath: null,
        duration: const Duration(minutes: 2),
        year: 1999,
        trackNumber: null,
        discNumber: null,
        genre: 'Jazz',
        sizeBytes: 1,
        modifiedAt: DateTime(2024, 1, 1),
        rootFolder: 'C:/Musik',
      );
      expect(track.searchText, contains('jazz'));
      expect(track.searchText, contains('1999'));
      expect(track.searchText, contains('nachtlied'));
      expect(track.searchText, isNot(contains('1998')));
    });
  });

  group('folder cover images', () {
    test('common cover names win over album and audio file names', () {
      expect(
        LibraryScanner.pickFolderCover(
          fileNames: <String>['lied.mp3', 'Cover.JPG', 'Album.png'],
          albumTitle: 'Album',
          audioStem: 'lied',
        ),
        'Cover.JPG',
      );
      expect(
        LibraryScanner.pickFolderCover(
          fileNames: <String>['cover.png', 'folder.jpg'],
          albumTitle: 'Album',
          audioStem: 'lied',
        ),
        'cover.png',
      );
      // At the same score the JPEG file wins over other formats.
      expect(
        LibraryScanner.pickFolderCover(
          fileNames: <String>['Cover.png', 'cover.jpg'],
          albumTitle: 'Album',
          audioStem: 'lied',
        ),
        'cover.jpg',
      );
      expect(
        LibraryScanner.pickFolderCover(
          fileNames: <String>['lied.mp3', 'Mein Album.png', 'lied.jpg'],
          albumTitle: 'Mein Album',
          audioStem: 'lied',
        ),
        'Mein Album.png',
      );
      expect(
        LibraryScanner.pickFolderCover(
          fileNames: <String>['lied.mp3', 'lied.png', 'notiz.txt'],
          audioStem: 'lied',
        ),
        'lied.png',
      );
    });

    test('an incremental scan picks up a folder cover added later', () async {
      final temp = await Directory.systemTemp.createTemp(
        'mycadence-scan-test-',
      );
      addTearDown(() async {
        if (await temp.exists()) await temp.delete(recursive: true);
      });
      final music = Directory(p.join(temp.path, 'music'))..createSync();
      final cache = Directory(p.join(temp.path, 'covers'))
        ..createSync(recursive: true);
      File(p.join(music.path, 'Mein Lied.mp3'))
          .writeAsBytesSync(List<int>.filled(64, 0));
      const scanner = LibraryScanner();

      final first = await scanner.scan(
        folders: <String>[music.path],
        coverCacheDir: cache.path,
      );
      expect(first, hasLength(1));
      expect(first.single.coverPath, isNull);
      final previous = <Map<String, dynamic>>[first.single.toJson()];

      // An unchanged incremental scan reuses the cached entry.
      final second = await scanner.scan(
        folders: <String>[music.path],
        coverCacheDir: cache.path,
        previous: previous,
      );
      expect(second.single.coverPath, isNull);

      // The user adds a cover image while MyCadence is running.
      File(p.join(music.path, 'cover.jpg')).writeAsBytesSync(<int>[1, 2, 3, 4]);
      final third = await scanner.scan(
        folders: <String>[music.path],
        coverCacheDir: cache.path,
        previous: previous,
      );
      expect(third.single.coverPath, isNotNull);
      expect(File(third.single.coverPath!).existsSync(), isTrue);

      // Once cached, later scans keep the cover without reading again.
      final fourth = await scanner.scan(
        folders: <String>[music.path],
        coverCacheDir: cache.path,
        previous: <Map<String, dynamic>>[third.single.toJson()],
      );
      expect(fourth.single.coverPath, third.single.coverPath);
    });

    test('returns null when no usable image is next to the music', () {
      expect(
        LibraryScanner.pickFolderCover(
          fileNames: <String>['lied.mp3', 'notiz.txt', 'lied.mp4'],
          albumTitle: 'Album',
          audioStem: 'lied',
        ),
        isNull,
      );
      expect(
        LibraryScanner.pickFolderCover(
          fileNames: <String>['andere.jpg'],
          albumTitle: 'Album',
          audioStem: 'lied',
        ),
        isNull,
      );
    });
  });
}
