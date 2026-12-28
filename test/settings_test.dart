import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rille/core/app_theme.dart';
import 'package:rille/models/app_settings.dart';
import 'package:rille/models/track.dart';
import 'package:rille/services/app_storage.dart';
import 'package:rille/services/cover_lookup_service.dart';
import 'package:rille/services/library_scanner.dart';
import 'package:rille/state/library_controller.dart';
import 'package:rille/state/settings_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    // Start every test from the default look.
    AppColors.apply();
    AppLook.coverShape = CoverShape.rounded;
    AppMotion.enabled = true;
    AppMotion.pace = 1.0;
    AppMotion.ambient = true;
  });

  group('SettingsController', () {
    test('initialize loads saved settings and applies them globally', () async {
      final storage = AppStorage();
      await storage.saveAppSettings(
        const AppSettings(
          accent: AccentPreset.coral,
          backdrop: BackdropPreset.midnight,
          coverShape: CoverShape.circle,
          animationsEnabled: false,
          motionPace: MotionPace.fast,
          ambientMotion: false,
          sidebarCollapsed: true,
          onlineCovers: false,
        ),
      );

      final controller = SettingsController(storage: storage);
      addTearDown(controller.dispose);
      await controller.initialize();

      expect(controller.accent, AccentPreset.coral);
      expect(controller.backdrop, BackdropPreset.midnight);
      expect(controller.coverShape, CoverShape.circle);
      expect(controller.animationsEnabled, isFalse);
      expect(controller.motionPace, MotionPace.fast);
      expect(controller.ambientMotion, isFalse);
      expect(controller.sidebarCollapsed, isTrue);
      expect(controller.onlineCovers, isFalse);

      expect(AppColors.accent, AppColors.accentFor(AccentPreset.coral));
      expect(AppColors.canvas, const Color(0xFF070A10));
      expect(AppLook.coverShape, CoverShape.circle);
      expect(AppMotion.enabled, isFalse);
      expect(AppMotion.ambient, isFalse);
      expect(AppMotion.pace, MotionPace.fast.factor);
      expect(AppMotion.duration(200), Duration.zero);
    });

    test('setters notify, update tokens, persist and reset', () async {
      final storage = AppStorage();
      final controller = SettingsController(storage: storage);
      addTearDown(controller.dispose);
      var notifications = 0;
      controller.addListener(() => notifications++);

      await controller.setAccent(AccentPreset.sky);
      await controller.setBackdrop(BackdropPreset.sand);
      await controller.setCoverShape(CoverShape.square);
      await controller.setMotionPace(MotionPace.calm);
      await controller.setAmbientMotion(false);
      await controller.toggleSidebar();
      expect(notifications, 6);

      expect(AppColors.accent, AppColors.accentFor(AccentPreset.sky));
      expect(AppColors.accentInk, const Color(0xFF101408));
      expect(AppColors.surface, const Color(0xFF1F1A15));
      expect(AppLook.coverShape, CoverShape.square);
      expect(AppMotion.duration(200), Duration(milliseconds: 270));
      expect(AppMotion.ambient, isFalse);
      expect(controller.sidebarCollapsed, isTrue);

      await pumpEventQueue();
      final stored = await storage.loadAppSettings();
      expect(stored!.accent, AccentPreset.sky);
      expect(stored.backdrop, BackdropPreset.sand);
      expect(stored.coverShape, CoverShape.square);
      expect(stored.motionPace, MotionPace.calm);
      expect(stored.sidebarCollapsed, isTrue);

      await controller.setAnimationsEnabled(false);
      expect(AppMotion.duration(200), Duration.zero);
      await controller.setAnimationsEnabled(true);
      expect(AppMotion.duration(200), Duration(milliseconds: 270));

      await controller.setOnlineCovers(false);
      expect(controller.onlineCovers, isFalse);

      await controller.reset();
      await pumpEventQueue();
      expect(controller.accent, AccentPreset.lime);
      expect(controller.backdrop, BackdropPreset.forest);
      expect(controller.coverShape, CoverShape.rounded);
      expect(controller.sidebarCollapsed, isFalse);
      expect(controller.onlineCovers, isTrue);
      expect(AppLook.coverShape, CoverShape.rounded);
      expect(AppColors.accent, AppColors.accentFor(AccentPreset.lime));
      expect(AppMotion.pace, 1.0);
      expect((await storage.loadAppSettings())!.accent, AccentPreset.lime);
    });

    test('cover radius follows the selected shape', () {
      final rounded = BorderRadius.circular(14);
      AppLook.coverShape = CoverShape.rounded;
      expect(AppLook.coverRadius(rounded), rounded);
      AppLook.coverShape = CoverShape.square;
      expect(AppLook.coverRadius(rounded), BorderRadius.zero);
      expect(AppLook.circular(20), BorderRadius.zero);
      AppLook.coverShape = CoverShape.circle;
      expect(AppLook.coverRadius(rounded), BorderRadius.circular(9999));
      expect(AppLook.circular(20), BorderRadius.circular(9999));
    });

    test('default palette matches the Limette and Wald preset', () {
      AppColors.apply();
      expect(AppColors.accent, const Color(0xFFC5F26B));
      expect(AppColors.canvas, const Color(0xFF080B09));
      expect(AppColors.sidebar, const Color(0xFF080B09));
      AppColors.apply(accentPreset: AccentPreset.mint);
      expect(AppColors.accent, const Color(0xFF7FE7C4));
      AppColors.apply(backdrop: BackdropPreset.graphite);
      expect(AppColors.accent, const Color(0xFFC5F26B));
      expect(AppColors.canvas, const Color(0xFF080808));
    });
  });

  group('CoverLookupService matching', () {
    late CoverLookupService service;

    setUp(() {
      service = CoverLookupService();
    });

    tearDown(() {
      service.dispose();
    });

    test('title similarity accepts editions and partial prefixes', () {
      expect(
        service.titleSimilarity(
          'Random Access Memories',
          'Random Access Memories (Deluxe Edition)',
        ),
        greaterThan(0.95),
      );
      expect(
        service.titleSimilarity('Hybrid Theory', 'Hybrid Theory - Single'),
        greaterThan(0.95),
      );
      expect(service.titleSimilarity('Hybrid Theory', 'Meteora'), 0);
      expect(service.titleSimilarity('', 'Irgendwas'), 0);
    });

    test('artist similarity accepts diacritics, features and channels', () {
      expect(service.artistSimilarity('Böhse Onkelz', 'Bohse Onkelz'), 1);
      expect(
        service.artistSimilarity('Daft Punk', 'Daft Punk feat. Pharrell'),
        greaterThan(0.6),
      );
      expect(
        service.artistSimilarity('Nujabes', 'Nujabes - Topic'),
        greaterThan(0.6),
      );
      expect(service.artistSimilarity('Linkin Park', 'Metallica'), 0);
    });
  });

  group('Library recent history', () {
    test('stores YouTube and local recents and clears them', () async {
      final storage = AppStorage();
      final youtube = Track(
        path: 'youtube:vid12345678',
        title: 'YouTube-Lied',
        artist: 'Kanal',
        albumTag: null,
        albumArtistTag: null,
        coverPath: null,
        duration: const Duration(minutes: 4),
        year: null,
        trackNumber: null,
        discNumber: null,
        genre: 'YouTube',
        sizeBytes: 0,
        modifiedAt: DateTime(2024, 1, 1),
        rootFolder: 'YouTube',
        youtubeId: 'vid12345678',
        imageUrl: 'https://i.ytimg.com/vi/vid12345678/hqdefault.jpg',
      );
      final local = Track(
        path: 'C:/Musik/lokal.mp3',
        title: 'Lokales Lied',
        artist: 'Künstler',
        albumTag: 'Album',
        albumArtistTag: 'Künstler',
        coverPath: null,
        duration: const Duration(minutes: 3),
        year: 2024,
        trackNumber: 1,
        discNumber: 1,
        genre: null,
        sizeBytes: 1024,
        modifiedAt: DateTime(2024, 1, 1),
        rootFolder: 'C:/Musik',
      );
      await storage.saveFolders(const <String>[]);

      final library = LibraryController(storage: storage);
      addTearDown(library.dispose);
      await library.initialize();

      library.markPlayed(local);
      library.markPlayed(youtube);
      // The local entry is only resolved against the scanned library, which
      // is empty here; the YouTube entry is self-contained.
      expect(library.recentTracks.map((t) => t.title), <String>[
        'YouTube-Lied',
      ]);
      await pumpEventQueue();

      final stored = await storage.loadRecentTracks();
      expect(stored.map((t) => t.title), <String>[
        'YouTube-Lied',
        'Lokales Lied',
      ]);

      library.markPlayed(youtube);
      await pumpEventQueue();
      expect((await storage.loadRecentTracks()).map((t) => t.title), <String>[
        'YouTube-Lied',
        'Lokales Lied',
      ]);

      library.clearRecent();
      await pumpEventQueue();
      expect(library.recentTracks, isEmpty);
      expect(await storage.loadRecentTracks(), isEmpty);

      // A fresh controller loads the stored YouTube history.
      library.markPlayed(youtube);
      await pumpEventQueue();
      final restored = LibraryController(storage: storage);
      addTearDown(restored.dispose);
      await restored.initialize();
      expect(restored.recentTracks.single.youtubeId, 'vid12345678');
    });

    test(
      'clearing the history removes the migrated legacy list for good',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{
          'flutter.rille.recent.v1': <String>[
            'C:/Musik/Alt.mp3',
            'C:/Musik/Alt2.mp3',
          ],
        });
        final temp = await Directory.systemTemp.createTemp('rille_legacy_test');
        addTearDown(() => temp.delete(recursive: true));
        final storage = AppStorage(supportDirectory: () async => temp);
        await storage.saveFolders(<String>[temp.path]);
        final tracks = <Track>[
          _albumTrack('Alt', 'Album A', 'Künstler', DateTime(2024, 1, 1)),
          _albumTrack('Alt2', 'Album B', 'Künstler', DateTime(2024, 1, 2)),
        ];
        final library = LibraryController(
          storage: storage,
          scanner: _FakeScanner(tracks),
          coverLookup: _FakeCoverLookup((_, _) async => null),
          autoFetchOnlineCovers: false,
        );
        addTearDown(library.dispose);
        await library.initialize();
        await pumpEventQueue();

        expect(
          library.recentTracks.map((track) => track.title),
          containsAll(<String>['Alt', 'Alt2']),
        );
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getStringList('rille.recent.v1'), isNull);

        library.clearRecent();
        await pumpEventQueue();
        expect(library.recentTracks, isEmpty);
        expect(prefs.getStringList('rille.recent.v1'), isNull);

        // A fresh controller must not bring the old entries back.
        final restored = LibraryController(
          storage: storage,
          scanner: _FakeScanner(tracks),
          coverLookup: _FakeCoverLookup((_, _) async => null),
          autoFetchOnlineCovers: false,
        );
        addTearDown(restored.dispose);
        await restored.initialize();
        await pumpEventQueue();
        expect(restored.recentTracks, isEmpty);
        expect(prefs.getStringList('rille.recent.v1'), isNull);
      },
    );
  });

  group('Online cover fetching', () {
    test('stores covers but does not cache network failures as misses', () async {
      final temp = await Directory.systemTemp.createTemp('rille_cover_test');
      addTearDown(() => temp.delete(recursive: true));
      final storage = AppStorage(supportDirectory: () async => temp);
      await storage.saveFolders(<String>[temp.path]);
      final tracks = <Track>[
        _albumTrack('Eins', 'Album Eins', 'Künstler A', DateTime(2024, 2, 1)),
        _albumTrack('Zwei', 'Album Zwei', 'Künstler B', DateTime(2024, 1, 1)),
      ];
      final coverBytes = Uint8List.fromList(List<int>.filled(32, 7));
      final lookup = _FakeCoverLookup((artist, album) async {
        if (album == 'Album Eins') return coverBytes;
        throw const CoverLookupUnavailable();
      });
      final library = LibraryController(
        storage: storage,
        scanner: _FakeScanner(tracks),
        coverLookup: lookup,
        coverThrottle: Duration.zero,
      );
      addTearDown(library.dispose);
      await library.initialize();
      await _waitUntil(
        () => !library.isFetchingCovers && library.onlineCoverCount == 1,
      );

      // Album Eins got its cover, Album Zwei hit a network error.
      expect(lookup.calls, 2);
      expect(library.onlineCoverCount, 1);
      expect(library.missingCoverCount, 1);
      expect(await storage.loadOnlineCovers(), hasLength(1));
      expect(await storage.loadOnlineCoverMisses(), isEmpty);
      final eins = library.albums.firstWhere((a) => a.title == 'Album Eins');
      expect(eins.coverPath, isNotNull);
      expect(File(eins.coverPath!).existsSync(), isTrue);
      final zwei = library.albums.firstWhere((a) => a.title == 'Album Zwei');

      // A definitive no-match from the catalogue is stored as a miss.
      lookup.handler = (_, _) async => null;
      await library.fetchMissingCovers(retryMisses: true);
      final misses = await storage.loadOnlineCoverMisses();
      expect(misses, contains(zwei.id));
      expect(library.missingCoverCount, 1);

      // A fresh controller trusts the stored miss and skips the lookup.
      final freshLookup = _FakeCoverLookup((_, _) async => null);
      final fresh = LibraryController(
        storage: storage,
        scanner: _FakeScanner(tracks),
        coverLookup: freshLookup,
        coverThrottle: Duration.zero,
      );
      addTearDown(fresh.dispose);
      await fresh.initialize();
      await pumpEventQueue();
      expect(freshLookup.calls, 0);
      expect(fresh.missingCoverCount, 1);

      // "Jetzt suchen" retries the miss and succeeds once the network is back.
      lookup.handler = (_, _) async => coverBytes;
      await library.fetchMissingCovers(retryMisses: true);
      expect(library.missingCoverCount, 0);
      expect(library.onlineCoverCount, 2);
      expect((await storage.loadOnlineCovers()), hasLength(2));
    });
  });
}

Track _albumTrack(
  String title,
  String album,
  String artist,
  DateTime modifiedAt,
) {
  return Track(
    path: 'C:/Musik/$title.mp3',
    title: title,
    artist: artist,
    albumTag: album,
    albumArtistTag: artist,
    coverPath: null,
    duration: const Duration(minutes: 3),
    year: 2024,
    trackNumber: 1,
    discNumber: 1,
    genre: null,
    sizeBytes: 1024,
    modifiedAt: modifiedAt,
    rootFolder: 'C:/Musik',
  );
}

class _FakeScanner extends LibraryScanner {
  _FakeScanner(this.tracks);

  final List<Track> tracks;

  @override
  Future<List<Track>> scan({
    required List<String> folders,
    required String coverCacheDir,
    List<Map<String, dynamic>>? previous,
    bool full = false,
  }) async {
    return tracks;
  }
}

class _FakeCoverLookup extends CoverLookupService {
  _FakeCoverLookup(this.handler);

  Future<Uint8List?> Function(String artist, String? album) handler;
  int calls = 0;

  @override
  Future<Uint8List?> lookup({
    required String artist,
    String? albumTitle,
    required String trackTitle,
  }) {
    calls++;
    return handler(artist, albumTitle ?? trackTitle);
  }
}

Future<void> _waitUntil(bool Function() condition) async {
  for (var i = 0; i < 300 && !condition(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  expect(condition(), isTrue);
}
