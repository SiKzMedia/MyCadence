import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:mycadence/models/play_stat.dart';
import 'package:mycadence/models/playlist.dart';
import 'package:mycadence/models/track.dart';
import 'package:mycadence/services/app_storage.dart';
import 'package:mycadence/services/library_sync.dart';
import 'package:mycadence/state/playlist_controller.dart';
import 'package:mycadence/state/sync_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

Track _track(String title) {
  final lower = title.toLowerCase();
  return Track(
    path: 'C:/Musik/$lower.mp3',
    title: title,
    artist: 'Ada',
    albumTag: 'Album',
    albumArtistTag: 'Ada',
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

Playlist _playlist(
  String id,
  String name,
  List<Track> tracks, {
  DateTime? updatedAt,
}) {
  final stamp = updatedAt ?? DateTime(2025, 1, 1);
  return Playlist(
    id: id,
    name: name,
    tracks: tracks,
    createdAt: DateTime(2024, 1, 1),
    updatedAt: stamp,
  );
}

/// Waits until the controller finished its background sync.
Future<void> _waitForSync(SyncController sync) async {
  for (var i = 0; i < 300; i++) {
    if (!sync.busy && sync.lastSyncAt != null) return;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  fail('Sync hat nicht abgeschlossen. Fehler: ${sync.error}');
}

Future<void> _waitForError(SyncController sync) async {
  for (var i = 0; i < 300; i++) {
    if (!sync.busy && sync.error != null) return;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  fail('Sync hat keinen Fehler gemeldet.');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('mergeSyncData', () {
    test('combines favourites, history and play counts', () {
      final a = SyncData(
        favorites: const <String>['C:/a.mp3', 'C:/b.mp3'],
        recent: <Track>[_track('Eins'), _track('Zwei')],
        playlists: const <Playlist>[],
        stats: <String, PlayStat>{
          'C:/a.mp3': PlayStat(count: 3, lastPlayed: DateTime(2025, 1, 2)),
          'C:/b.mp3': PlayStat(count: 1),
        },
      );
      final b = SyncData(
        favorites: const <String>['C:/b.mp3', 'C:/c.mp3'],
        recent: <Track>[_track('Drei'), _track('Zwei')],
        playlists: const <Playlist>[],
        stats: <String, PlayStat>{
          'C:/a.mp3': PlayStat(count: 5, lastPlayed: DateTime(2025, 3, 4)),
          'C:/c.mp3': PlayStat(count: 2, lastPlayed: DateTime(2025, 2, 1)),
        },
      );
      final merged = mergeSyncData(a, b);
      expect(merged.favorites, <String>['C:/a.mp3', 'C:/b.mp3', 'C:/c.mp3']);
      expect(merged.recent.map((track) => track.title).toList(), <String>[
        'Drei',
        'Eins',
        'Zwei',
      ]);
      expect(merged.stats['C:/a.mp3']!.count, 5);
      expect(merged.stats['C:/a.mp3']!.lastPlayed, DateTime(2025, 3, 4));
      expect(merged.stats['C:/b.mp3']!.count, 1);
      expect(merged.stats['C:/c.mp3']!.count, 2);
    });

    test('keeps recent history at the same limit as the app', () {
      final local = SyncData(
        favorites: const <String>[],
        recent: <Track>[for (var i = 0; i < 20; i++) _track('Lok $i')],
        playlists: const <Playlist>[],
        stats: const <String, PlayStat>{},
      );
      final remote = SyncData(
        favorites: const <String>[],
        recent: <Track>[for (var i = 0; i < 20; i++) _track('Fern $i')],
        playlists: const <Playlist>[],
        stats: const <String, PlayStat>{},
      );
      final merged = mergeSyncData(local, remote);
      expect(merged.recent, hasLength(kSyncRecentLimit));
      expect(merged.recent.first.title, 'Fern 0');
      expect(merged.recent.last.title, 'Lok 11');
    });

    test('converges whichever device syncs first', () {
      final a = SyncData(
        favorites: const <String>['C:/a.mp3', 'C:/x.mp3'],
        recent: <Track>[_track('Lok'), _track('Teil')],
        playlists: <Playlist>[
          _playlist('pl-1', 'Alpha', <Track>[
            _track('Eins'),
          ], updatedAt: DateTime(2025, 1, 1)),
        ],
        stats: <String, PlayStat>{
          'C:/a.mp3': PlayStat(count: 2, lastPlayed: DateTime(2025, 1, 3)),
        },
      );
      final b = SyncData(
        favorites: const <String>['C:/b.mp3', 'C:/x.mp3'],
        recent: <Track>[_track('Fern'), _track('Teil')],
        playlists: <Playlist>[
          _playlist('pl-1', 'Beta', <Track>[
            _track('Zwei'),
          ], updatedAt: DateTime(2025, 1, 1)),
        ],
        stats: <String, PlayStat>{
          'C:/b.mp3': PlayStat(count: 1, lastPlayed: DateTime(2025, 1, 2)),
        },
      );
      final ab = mergeSyncData(a, b);
      final ba = mergeSyncData(b, a);
      expect(syncDataEquals(ab, ba), isTrue);
      expect(ab.favorites, ba.favorites);
      expect(
        ab.recent.map((track) => track.title).toList(),
        ba.recent.map((track) => track.title).toList(),
      );
      expect(ab.playlists.single.name, ba.playlists.single.name);
      expect(
        ab.playlists.single.tracks.map((track) => track.title).toList(),
        ba.playlists.single.tracks.map((track) => track.title).toList(),
      );
      // A third sync with either device changes nothing.
      expect(syncDataEquals(mergeSyncData(ab, a), ab), isTrue);
      expect(syncDataEquals(mergeSyncData(ab, b), ab), isTrue);
    });

    test('deleted playlists stay deleted', () {
      final local = SyncData(
        favorites: const <String>[],
        recent: const <Track>[],
        playlists: <Playlist>[
          _playlist('pl-1', 'Bleibt', <Track>[_track('Eins')]),
          _playlist('pl-2', 'Gelöscht', <Track>[_track('Zwei')]),
        ],
        stats: const <String, PlayStat>{},
      );
      final remote = SyncData(
        favorites: const <String>[],
        recent: const <Track>[],
        playlists: <Playlist>[
          _playlist('pl-1', 'Bleibt', <Track>[_track('Eins')]),
          _playlist('pl-2', 'Gelöscht', <Track>[_track('Zwei')]),
        ],
        stats: const <String, PlayStat>{},
        removedPlaylists: <String, DateTime>{'pl-2': DateTime(2025, 6, 1)},
      );
      final merged = mergeSyncData(local, remote);
      expect(merged.playlists.map((item) => item.id).toList(), <String>[
        'pl-1',
      ]);
      expect(merged.removedPlaylists['pl-2'], DateTime(2025, 6, 1));
      // Merging in the other order gives the same result.
      final reverse = mergeSyncData(remote, local);
      expect(syncDataEquals(merged, reverse), isTrue);
    });

    test('merges playlists with the same id and keeps newer names', () {
      final local = SyncData(
        favorites: const <String>[],
        recent: const <Track>[],
        playlists: <Playlist>[
          _playlist('pl-1', 'Alt', <Track>[_track('Eins')]),
          _playlist('pl-local', 'Nur lokal', <Track>[_track('Zwei')]),
        ],
        stats: const <String, PlayStat>{},
      );
      final remote = SyncData(
        favorites: const <String>[],
        recent: const <Track>[],
        playlists: <Playlist>[
          _playlist('pl-1', 'Neu', <Track>[
            _track('Eins'),
            _track('Drei'),
          ], updatedAt: DateTime(2025, 6, 1)),
          _playlist('pl-remote', 'Nur fern', <Track>[_track('Vier')]),
        ],
        stats: const <String, PlayStat>{},
      );
      final merged = mergeSyncData(local, remote);
      expect(merged.playlists.map((item) => item.id).toList(), <String>[
        'pl-1',
        'pl-local',
        'pl-remote',
      ]);
      final shared = merged.playlists.first;
      expect(shared.name, 'Neu');
      expect(shared.tracks.map((track) => track.title).toList(), <String>[
        'Eins',
        'Drei',
      ]);
    });
  });

  group('SyncData', () {
    test('round trips through the shared JSON document', () {
      final data = SyncData(
        favorites: const <String>['C:/a.mp3'],
        recent: <Track>[_track('Eins')],
        playlists: <Playlist>[
          _playlist('pl-1', 'Liste', <Track>[_track('Zwei')]),
        ],
        stats: <String, PlayStat>{
          'C:/a.mp3': PlayStat(count: 4, lastPlayed: DateTime(2025, 5, 5)),
        },
        removedPlaylists: <String, DateTime>{'pl-old': DateTime(2025, 4, 1)},
      );
      final parsed = SyncData.tryParse(data.encode())!;
      expect(syncDataEquals(data, parsed), isTrue);
      expect(parsed.removedPlaylists['pl-old'], DateTime(2025, 4, 1));
      expect(parsed.favorites, <String>['C:/a.mp3']);
      expect(parsed.playlists.single.tracks.single.title, 'Zwei');
      expect(parsed.stats['C:/a.mp3']!.count, 4);
    });

    test('rejects foreign or broken documents', () {
      expect(SyncData.tryParse('kein json'), isNull);
      expect(SyncData.tryParse('{"app":"Andere","version":1}'), isNull);
      expect(SyncData.tryParse('{"app":"MyCadence","version":99}'), isNull);
      expect(SyncData.tryParse(jsonEncode(<String, Object>{})), isNull);
    });

    test('accepts a document written by a Rille build', () {
      final data = SyncData(
        favorites: const <String>['C:/a.mp3'],
        recent: const <Track>[],
        playlists: const <Playlist>[],
        stats: const <String, PlayStat>{},
      );
      expect(data.encode(), contains('"app": "MyCadence"'));
      final legacy = data.encode().replaceFirst(
        '"app": "MyCadence"',
        '"app": "Rille"',
      );
      final parsed = SyncData.tryParse(legacy);
      expect(parsed, isNotNull);
      expect(parsed!.favorites, <String>['C:/a.mp3']);
    });
  });

  group('SyncController', () {
    late Directory temp;
    late AppStorage storage;

    setUp(() async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      temp = await Directory.systemTemp.createTemp('mycadence_sync_test_');
      storage = AppStorage(supportDirectory: () async => temp);
    });

    tearDown(() async {
      // Windows may need a moment before a directory with freshly written
      // files can be removed.
      for (var i = 0; i < 20 && await temp.exists(); i++) {
        try {
          await temp.delete(recursive: true);
        } catch (_) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
      }
    });

    test('first sync writes local data into the empty folder', () async {
      final folder = Directory(p.join(temp.path, 'cloud'));
      await folder.create();
      await storage.saveFavorites(<String>['C:/a.mp3']);
      await storage.savePlaylists(<Playlist>[
        _playlist('pl-1', 'Liste', <Track>[_track('Eins')]),
      ]);
      final sync = SyncController(
        storage: storage,
        android: false,
        pickDesktopFolder: () async => folder.path,
        debounceDelay: Duration.zero,
      );
      addTearDown(sync.dispose);
      await sync.initialize();
      await sync.chooseFolder();
      expect(sync.configured, isTrue);
      expect(sync.folderLabel, 'cloud');
      expect(sync.error, isNull);
      expect(sync.lastSyncAt, isNotNull);
      final file = File(p.join(folder.path, kSyncFileName));
      expect(await file.exists(), isTrue);
      final remote = SyncData.tryParse(await file.readAsString())!;
      expect(remote.favorites, <String>['C:/a.mp3']);
      expect(remote.playlists.single.name, 'Liste');
    });

    test('reads and merges a sync file from a Rille build', () async {
      final folder = Directory(p.join(temp.path, 'cloud'));
      await folder.create();
      await storage.saveFavorites(<String>['C:/a.mp3']);
      final remote = SyncData(
        favorites: const <String>['C:/b.mp3'],
        recent: const <Track>[],
        playlists: const <Playlist>[],
        stats: const <String, PlayStat>{},
      );
      await File(p.join(folder.path, kLegacySyncFileName)).writeAsString(
        remote.encode().replaceFirst('"app": "MyCadence"', '"app": "Rille"'),
      );
      final sync = SyncController(
        storage: storage,
        android: false,
        pickDesktopFolder: () async => folder.path,
        debounceDelay: Duration.zero,
      );
      addTearDown(sync.dispose);
      await sync.initialize();
      await sync.chooseFolder();
      expect(sync.error, isNull);
      expect((await storage.loadFavorites()).toSet(), <String>{
        'C:/a.mp3',
        'C:/b.mp3',
      });
      // From now on the merged state is written under the new file name.
      expect(await File(p.join(folder.path, kSyncFileName)).exists(), isTrue);
    });

    test(
      'merges remote changes into local data and writes them back',
      () async {
        final folder = Directory(p.join(temp.path, 'cloud'));
        await folder.create();
        await storage.saveFavorites(<String>['C:/a.mp3']);
        final remote = SyncData(
          favorites: const <String>['C:/b.mp3'],
          recent: <Track>[_track('Fern')],
          playlists: <Playlist>[
            _playlist('pl-remote', 'Fernliste', <Track>[_track('Zwei')]),
          ],
          stats: <String, PlayStat>{'C:/b.mp3': PlayStat(count: 2)},
        );
        await File(p.join(folder.path, kSyncFileName))
            .writeAsString(remote.encode());
        await storage.saveSyncFolder(folder.path);
        final sync = SyncController(
          storage: storage,
          android: false,
          debounceDelay: Duration.zero,
        );
        addTearDown(sync.dispose);
        await sync.initialize();
        await _waitForSync(sync);

        expect((await storage.loadFavorites()).toSet(), <String>{
          'C:/a.mp3',
          'C:/b.mp3',
        });
        expect(
          (await storage.loadPlaylists()).map((item) => item.id),
          contains('pl-remote'),
        );
        expect((await storage.loadPlayStats())['C:/b.mp3']!.count, 2);
        final file = SyncData.tryParse(
          await File(p.join(folder.path, kSyncFileName)).readAsString(),
        )!;
        expect(file.favorites.toSet(), <String>{'C:/a.mp3', 'C:/b.mp3'});
      },
    );

    test('reports a broken sync file and keeps local data', () async {
      final folder = Directory(p.join(temp.path, 'cloud'));
      await folder.create();
      await File(p.join(folder.path, kSyncFileName))
          .writeAsString('{"app":"Etwas anderes"}');
      await storage.saveFavorites(<String>['C:/a.mp3']);
      await storage.saveSyncFolder(folder.path);
      final sync = SyncController(
        storage: storage,
        android: false,
        debounceDelay: Duration.zero,
      );
      addTearDown(sync.dispose);
      await sync.initialize();
      await _waitForError(sync);
      expect(sync.error, contains('not a MyCadence sync file'));
      expect(await storage.loadFavorites(), <String>['C:/a.mp3']);
    });

    test(
      'a deleted playlist is removed from the shared file and stays gone',
      () async {
        final folder = Directory(p.join(temp.path, 'cloud'));
        await folder.create();
        final shared = SyncData(
          favorites: const <String>[],
          recent: const <Track>[],
          playlists: <Playlist>[
            _playlist('pl-1', 'Bleibt', <Track>[_track('Eins')]),
            _playlist('pl-2', 'Gelöscht', <Track>[_track('Zwei')]),
          ],
          stats: const <String, PlayStat>{},
        );
        await File(p.join(folder.path, kSyncFileName))
            .writeAsString(shared.encode());
        await storage.saveSyncFolder(folder.path);
        await storage.savePlaylists(shared.playlists);
        await storage.addPlaylistTombstone('pl-2', at: DateTime(2025, 6, 1));
        final sync = SyncController(
          storage: storage,
          android: false,
          debounceDelay: Duration.zero,
        );
        addTearDown(sync.dispose);
        await sync.initialize();
        await _waitForSync(sync);

        expect(
          (await storage.loadPlaylists()).map((item) => item.id).toList(),
          <String>['pl-1'],
        );
        final file = SyncData.tryParse(
          await File(p.join(folder.path, kSyncFileName)).readAsString(),
        )!;
        expect(file.playlists.map((item) => item.id).toList(), <String>[
          'pl-1',
        ]);
        expect(file.removedPlaylists['pl-2'], DateTime(2025, 6, 1));

        // The other device receives the deletion with the same tombstone.
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final other = AppStorage(supportDirectory: () async => temp);
        await other.savePlaylists(shared.playlists);
        await other.saveSyncFolder(folder.path);
        final second = SyncController(storage: other, android: false);
        addTearDown(second.dispose);
        await second.initialize();
        await _waitForSync(second);
        expect(
          (await other.loadPlaylists()).map((item) => item.id).toList(),
          <String>['pl-1'],
        );
        expect(
          (await other.loadPlaylistTombstones()).containsKey('pl-2'),
          isTrue,
        );
      },
    );

    test('deleting a playlist leaves a tombstone in storage', () async {
      final controller = PlaylistController(storage: storage);
      addTearDown(controller.dispose);
      await controller.initialize();
      final created = await controller.create(
        'Kurz',
        tracks: <Track>[_track('Eins')],
      );
      expect(created, isNotNull);
      await controller.delete(created!.id);
      final tombstones = await storage.loadPlaylistTombstones();
      expect(tombstones.containsKey(created.id), isTrue);
      expect(controller.playlists, isEmpty);
    });

    test('clearFolder forgets the folder without touching it', () async {
      final folder = Directory(p.join(temp.path, 'cloud'));
      await folder.create();
      await storage.saveSyncFolder(folder.path);
      final sync = SyncController(storage: storage, android: false);
      addTearDown(sync.dispose);
      await sync.initialize();
      await _waitForSync(sync);
      await sync.clearFolder();
      expect(sync.configured, isFalse);
      expect(await storage.loadSyncFolder(), isNull);
      expect(await folder.exists(), isTrue);
    });

    test('uses the Android bridge for picking and reading folders', () async {
      // Android folder addresses are content:// tree URIs.
      const tree =
          'content://com.android.externalstorage.documents/tree/primary%3AMusic%2FMyCadence';
      await storage.saveFavorites(<String>['C:/a.mp3']);
      const channel = MethodChannel('mycadence/sync_test');
      final sync = SyncController(
        storage: storage,
        android: true,
        channel: channel,
      );
      addTearDown(sync.dispose);
      final remote = SyncData(
        favorites: const <String>['C:/b.mp3'],
        recent: const <Track>[],
        playlists: const <Playlist>[],
        stats: const <String, PlayStat>{},
      );
      final written = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            switch (call.method) {
              case 'pickFolder':
                return tree;
              case 'readFile':
                return remote.encode();
              case 'writeFile':
                final args = call.arguments as Map;
                expect(args['folder'], tree);
                written.add(args['content'] as String);
                return true;
            }
            return null;
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });
      await sync.initialize();
      await sync.chooseFolder();
      expect(sync.folderLabel, 'MyCadence');
      expect(sync.error, isNull);
      expect((await storage.loadFavorites()).toSet(), <String>{
        'C:/a.mp3',
        'C:/b.mp3',
      });
      expect(written, hasLength(1));
      expect(
        SyncData.tryParse(written.single)!.favorites,
        contains('C:/a.mp3'),
      );
    });
  });
}
