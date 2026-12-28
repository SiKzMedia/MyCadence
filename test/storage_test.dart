import 'package:flutter_test/flutter_test.dart';
import 'package:rille/models/app_settings.dart';
import 'package:rille/models/playback_session.dart';
import 'package:rille/models/track.dart';
import 'package:rille/services/app_storage.dart';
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
        coverShape: CoverShape.circle,
        animationsEnabled: false,
        motionPace: MotionPace.fast,
        ambientMotion: false,
        sidebarCollapsed: true,
        onlineCovers: false,
      );
      await storage.saveAppSettings(settings);
      final loaded = await storage.loadAppSettings();
      expect(loaded, isNotNull);
      expect(loaded!.accent, AccentPreset.amber);
      expect(loaded.backdrop, BackdropPreset.midnight);
      expect(loaded.coverShape, CoverShape.circle);
      expect(loaded.animationsEnabled, isFalse);
      expect(loaded.motionPace, MotionPace.fast);
      expect(loaded.ambientMotion, isFalse);
      expect(loaded.sidebarCollapsed, isTrue);
      expect(loaded.onlineCovers, isFalse);

      // Unknown enum names and broken JSON fall back to defaults/null.
      SharedPreferences.setMockInitialValues(<String, Object>{
        'flutter.rille.settings.v1':
            '{"accent":"neon","coverShape":"oval","animationsEnabled":false}',
      });
      final fallback = await AppStorage().loadAppSettings();
      expect(fallback!.accent, AccentPreset.lime);
      expect(fallback.coverShape, CoverShape.rounded);
      expect(fallback.animationsEnabled, isFalse);

      SharedPreferences.setMockInitialValues(<String, Object>{
        'flutter.rille.settings.v1': 'kein json',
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
      'flutter.rille.session.v1': '{"version":9,"queue":[]}',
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
      'flutter.rille.recentTracks.v1': 'kaputt',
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
}
