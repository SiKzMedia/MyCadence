import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:mycadence/models/app_settings.dart';
import 'package:mycadence/models/playback_session.dart';
import 'package:mycadence/models/track.dart';
import 'package:mycadence/services/app_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

Track _track(String title, {String? youtubeId}) {
  return Track(
    path: youtubeId == null ? 'C:/Musik/$title.mp3' : 'youtube:$youtubeId',
    title: title,
    artist: 'Künstler',
    albumTag: youtubeId == null ? 'Album' : null,
    albumArtistTag: youtubeId == null ? 'Künstler' : null,
    coverPath: null,
    duration: const Duration(minutes: 3, seconds: 5),
    year: 2024,
    trackNumber: 2,
    discNumber: 1,
    genre: 'Test',
    sizeBytes: 4096,
    modifiedAt: DateTime(2024, 5, 1, 12, 30),
    rootFolder: youtubeId == null ? 'C:/Musik' : 'YouTube',
    youtubeId: youtubeId,
    imageUrl: youtubeId == null
        ? null
        : 'https://i.ytimg.com/vi/$youtubeId/hqdefault.jpg',
  );
}

typedef _LegacyFolders = ({
  Directory appData,
  Directory legacy,
  Directory target,
});

/// APPDATA tree with the old Rille folder and the new target folder path.
Future<_LegacyFolders> _legacyFolders() async {
  final root = await Directory.systemTemp.createTemp('mycadence_mig_');
  addTearDown(() async {
    if (await root.exists()) await root.delete(recursive: true);
  });
  final appData = Directory(p.join(root.path, 'AppData'))..createSync();
  return (
    appData: appData,
    legacy: Directory(p.join(appData.path, 'de.rille', 'Rille')),
    target: Directory(p.join(appData.path, 'de.mycadence', 'MyCadence')),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  test(
    'saveFolders marks folders configured even when the list is empty',
    () async {
      final storage = AppStorage();
      expect(await storage.loadFoldersConfigured(), isFalse);
      expect(await storage.loadFolders(), isEmpty);

      await storage.saveFolders(<String>['C:/Musik']);
      expect(await storage.loadFolders(), <String>['C:/Musik']);
      expect(await storage.loadFoldersConfigured(), isTrue);

      await storage.saveFolders(const <String>[]);
      expect(await storage.loadFolders(), isEmpty);
      expect(await storage.loadFoldersConfigured(), isTrue);
    },
  );

  test('playback settings keep their defaults and round-trip', () async {
    final storage = AppStorage();
    expect(await storage.loadVolume(), closeTo(0.85, 0.0001));
    expect(await storage.loadShuffle(), isFalse);
    expect(await storage.loadRepeatIndex(), 0);

    await storage.saveVolume(0.4);
    await storage.saveShuffle(true);
    await storage.saveRepeatIndex(2);

    expect(await storage.loadVolume(), closeTo(0.4, 0.0001));
    expect(await storage.loadShuffle(), isTrue);
    expect(await storage.loadRepeatIndex(), 2);
  });

  test(
    'app settings return null when unset and round-trip every option',
    () async {
      final storage = AppStorage();
      expect(await storage.loadAppSettings(), isNull);

      const settings = AppSettings(
        accent: AccentPreset.amber,
        backdrop: BackdropPreset.midnight,
        uiDesign: UiDesign.classic,
        coverShape: CoverShape.circle,
        animationsEnabled: false,
        motionPace: MotionPace.fast,
        audioReactive: false,
        audioPulseStrength: 0.35,
        audioPulseSmoothness: 0.8,
        audioPulseBeatSensitivity: 0.2,
        sidebarCollapsed: true,
        onlineCovers: false,
      );
      await storage.saveAppSettings(settings);
      final loaded = await storage.loadAppSettings();
      expect(loaded, isNotNull);
      expect(loaded!.accent, AccentPreset.amber);
      expect(loaded.backdrop, BackdropPreset.midnight);
      expect(loaded.uiDesign, UiDesign.classic);
      expect(loaded.coverShape, CoverShape.circle);
      expect(loaded.animationsEnabled, isFalse);
      expect(loaded.motionPace, MotionPace.fast);
      expect(loaded.audioReactive, isFalse);
      expect(loaded.audioPulseStrength, closeTo(0.35, 0.0001));
      expect(loaded.audioPulseSmoothness, closeTo(0.8, 0.0001));
      expect(loaded.audioPulseBeatSensitivity, closeTo(0.2, 0.0001));
      expect(loaded.sidebarCollapsed, isTrue);
      expect(loaded.onlineCovers, isFalse);

      // Unknown enum names and broken JSON fall back to defaults/null; the
      // removed Liquid glass design becomes the Minimal design.
      SharedPreferences.setMockInitialValues(<String, Object>{
        'flutter.mycadence.settings.v1': '{"accent":"neon","coverShape":"oval","uiDesign":"liquidGlass","animationsEnabled":false}',
      });
      final fallback = await AppStorage().loadAppSettings();
      expect(fallback!.accent, AccentPreset.lime);
      expect(fallback.coverShape, CoverShape.rounded);
      expect(fallback.uiDesign, UiDesign.minimal);
      expect(fallback.animationsEnabled, isFalse);

      SharedPreferences.setMockInitialValues(<String, Object>{
        'flutter.mycadence.settings.v1': 'kein json',
      });
      expect(await AppStorage().loadAppSettings(), isNull);
    },
  );

  test('clearRecentPaths removes the legacy path list', () async {
    final storage = AppStorage();
    await storage.saveRecentPaths(<String>['C:/Musik/alt.mp3']);
    expect(await storage.loadRecentPaths(), <String>['C:/Musik/alt.mp3']);
    await storage.clearRecentPaths();
    expect(await storage.loadRecentPaths(), isEmpty);
    // Clearing an already removed key is harmless.
    await storage.clearRecentPaths();
    expect(await storage.loadRecentPaths(), isEmpty);
  });

  test('playback session stores queue, order, cursor and position', () async {
    final storage = AppStorage();
    expect(await storage.loadSession(), isNull);

    final local = _track('Eins');
    final youtube = _track('Clip', youtubeId: 'abc12345678');
    await storage.saveSession(
      PlaybackSession(
        queue: <Track>[local, youtube],
        order: <int>[1, 0],
        cursor: 1,
        position: const Duration(seconds: 47, milliseconds: 250),
      ),
    );
    final loaded = await storage.loadSession();
    expect(loaded, isNotNull);
    expect(loaded!.queue, hasLength(2));
    expect(loaded.queue.first.title, 'Eins');
    expect(loaded.queue.first.coverPath, isNull);
    expect(loaded.queue.last.youtubeId, 'abc12345678');
    expect(loaded.queue.last.imageUrl, contains('abc12345678'));
    expect(loaded.order, <int>[1, 0]);
    expect(loaded.cursor, 1);
    expect(loaded.position, const Duration(seconds: 47, milliseconds: 250));
    expect(loaded.queuedOnly, isFalse);

    await storage.saveSession(null);
    expect(await storage.loadSession(), isNull);

    SharedPreferences.setMockInitialValues(<String, Object>{
      'flutter.mycadence.session.v1': '{"version":9,"queue":[]}',
    });
    expect(await AppStorage().loadSession(), isNull);
  });

  test('recent track history round-trips local and YouTube entries', () async {
    final storage = AppStorage();
    expect(await storage.loadRecentTracks(), isEmpty);

    final local = _track('Lokal');
    final youtube = _track('Video', youtubeId: 'xyz98765432');
    await storage.saveRecentTracks(<Track>[youtube, local]);
    final loaded = await storage.loadRecentTracks();
    expect(loaded.map((t) => t.title), <String>['Video', 'Lokal']);
    expect(loaded.first.isYouTube, isTrue);
    expect(loaded.first.youtubeId, 'xyz98765432');
    expect(loaded.last.albumTag, 'Album');
    expect(loaded.last.duration, const Duration(minutes: 3, seconds: 5));

    await storage.saveRecentTracks(const <Track>[]);
    expect(await storage.loadRecentTracks(), isEmpty);

    SharedPreferences.setMockInitialValues(<String, Object>{
      'flutter.mycadence.recentTracks.v1': 'kaputt',
    });
    expect(await AppStorage().loadRecentTracks(), isEmpty);
  });

  test('online covers and misses round-trip', () async {
    final storage = AppStorage();
    expect(await storage.loadOnlineCovers(), isEmpty);
    expect(await storage.loadOnlineCoverMisses(), isEmpty);

    await storage.saveOnlineCovers(<String, String>{
      'tag:album|artist': 'C:/covers/online_abc.jpg',
    });
    await storage.saveOnlineCoverMisses(<String>[
      'tag:ohne|niemand',
      'tag:ohne|niemand',
    ]);
    expect(await storage.loadOnlineCovers(), <String, String>{
      'tag:album|artist': 'C:/covers/online_abc.jpg',
    });
    expect(await storage.loadOnlineCoverMisses(), <String>['tag:ohne|niemand']);
  });

  group('name change from Rille', () {
    test('copies the old Windows data folder to the new one', () async {
      final layout = await _legacyFolders();
      layout.legacy.createSync(recursive: true);
      File(p.join(layout.legacy.path, 'shared_preferences.json'))
          .writeAsStringSync('{"flutter.rille.volume.v1":0.3}');
      Directory(p.join(layout.legacy.path, 'covers')).createSync();
      File(p.join(layout.legacy.path, 'covers', 'a.jpg'))
          .writeAsStringSync('cover');

      await AppStorage.migrateLegacyName(
        supportDirectory: () async => layout.target,
        environment: <String, String>{'APPDATA': layout.appData.path},
        isWindows: true,
      );

      expect(
        File(p.join(layout.target.path, 'shared_preferences.json'))
            .readAsStringSync(),
        '{"flutter.rille.volume.v1":0.3}',
      );
      expect(
        File(p.join(layout.target.path, 'covers', 'a.jpg')).readAsStringSync(),
        'cover',
      );
      // The old folder stays untouched.
      expect(await layout.legacy.exists(), isTrue);
    });

    test('merges old data when the new folder already exists', () async {
      final layout = await _legacyFolders();
      layout.legacy.createSync(recursive: true);
      // A start with the new name came first: the new folder has its own
      // preferences file, the old folder has more data.
      File(p.join(layout.legacy.path, 'shared_preferences.json'))
          .writeAsStringSync(
            jsonEncode(<String, Object>{
              'flutter.rille.folders.v1': <String>['C:/Musik'],
              'flutter.rille.favorites.v1': <String>['C:/Musik/A.mp3'],
              'flutter.rille.volume.v1': 0.4,
              'flutter.rille.repeat.v1': 2,
              'flutter.rille.onlineCovers.v1': '{"a":"b"}',
            }),
          );
      Directory(p.join(layout.legacy.path, 'covers')).createSync();
      File(p.join(layout.legacy.path, 'covers', 'a.jpg'))
          .writeAsStringSync('cover');
      File(p.join(layout.legacy.path, 'window.ini')).writeAsStringSync('old');
      layout.target.createSync(recursive: true);
      final newPrefs = File(
        p.join(layout.target.path, 'shared_preferences.json'),
      );
      final newPrefsRaw = jsonEncode(<String, Object>{
        'flutter.rille.folders.v1': <String>['C:/Neu'],
      });
      newPrefs.writeAsStringSync(newPrefsRaw);
      SharedPreferences.setMockInitialValues(<String, Object>{
        'flutter.rille.folders.v1': <String>['C:/Neu'],
      });

      await AppStorage.migrateLegacyName(
        supportDirectory: () async => layout.target,
        environment: <String, String>{'APPDATA': layout.appData.path},
        isWindows: true,
      );

      final storage = AppStorage();
      // The value stored before under the new name wins.
      expect(await storage.loadFolders(), <String>['C:/Neu']);
      // Missing values and files of the old folder are taken over.
      expect(await storage.loadFavorites(), <String>['C:/Musik/A.mp3']);
      expect(await storage.loadVolume(), closeTo(0.4, 0.0001));
      expect(await storage.loadRepeatIndex(), 2);
      expect(await storage.loadOnlineCovers(), <String, String>{'a': 'b'});
      expect(
        File(p.join(layout.target.path, 'covers', 'a.jpg')).readAsStringSync(),
        'cover',
      );
      expect(
        File(p.join(layout.target.path, 'window.ini')).readAsStringSync(),
        'old',
      );
      // The existing preferences file is not overwritten.
      expect(newPrefs.readAsStringSync(), newPrefsRaw);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getKeys().where((key) => key.startsWith('rille.')), isEmpty);

      // A second start changes nothing.
      await AppStorage.migrateLegacyName(
        supportDirectory: () async => layout.target,
        environment: <String, String>{'APPDATA': layout.appData.path},
        isWindows: true,
      );
      expect(await storage.loadFavorites(), <String>['C:/Musik/A.mp3']);
    });

    test('ignores a missing APPDATA variable', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'flutter.rille.volume.v1': 0.3,
      });
      await AppStorage.migrateLegacyName(
        environment: const <String, String>{},
        isWindows: true,
      );
      expect(await AppStorage().loadVolume(), closeTo(0.3, 0.0001));
    });

    test('moves stored values to the new key prefix', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'flutter.rille.volume.v1': 0.3,
        'flutter.rille.shuffle.v1': true,
        'flutter.rille.folders.v1': <String>['C:/Musik'],
        'flutter.rille.repeat.v1': 2,
        'flutter.rille.settings.v1': '{"accent":"mint"}',
        'flutter.mycadence.repeat.v1': 1,
        'flutter.other.key': 'stay',
      });

      await AppStorage.migrateLegacyName(isWindows: false);
      // A second start finds nothing left to move.
      await AppStorage.migrateLegacyName(isWindows: false);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getDouble('mycadence.volume.v1'), 0.3);
      expect(prefs.getBool('mycadence.shuffle.v1'), isTrue);
      expect(prefs.getStringList('mycadence.folders.v1'), <String>['C:/Musik']);
      expect(prefs.getString('mycadence.settings.v1'), '{"accent":"mint"}');
      // A value that already exists under the new name wins.
      expect(prefs.getInt('mycadence.repeat.v1'), 1);
      expect(prefs.getKeys().where((key) => key.startsWith('rille.')), isEmpty);
      expect(prefs.getString('other.key'), 'stay');
    });
  });
}
