import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:mycadence/models/playlist.dart';
import 'package:mycadence/models/track.dart';
import 'package:mycadence/services/app_storage.dart';
import 'package:mycadence/services/m3u_service.dart';
import 'package:mycadence/state/playlist_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

Track _track(
  String title, {
  String? path,
  String artist = 'Künstler',
  bool youtube = false,
}) {
  final lower = title.toLowerCase().replaceAll(' ', '_');
  return Track(
    path: path ?? (youtube ? 'youtube:vid$lower' : 'C:/Musik/$lower.mp3'),
    title: title,
    artist: youtube ? 'Kanal' : artist,
    albumTag: youtube ? null : 'Album',
    albumArtistTag: youtube ? null : artist,
    coverPath: null,
    duration: const Duration(minutes: 3, seconds: 20),
    year: 2024,
    trackNumber: null,
    discNumber: null,
    genre: youtube ? 'YouTube' : null,
    sizeBytes: 1024,
    modifiedAt: DateTime(2024, 1, 1),
    rootFolder: youtube ? 'YouTube' : 'C:/Musik',
    youtubeId: youtube ? 'vid$lower' : null,
    imageUrl: youtube ? 'https://example.test/$lower.jpg' : null,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('M3U service', () {
    test('parses EXTINF entries, plain paths, comments and relative paths', () {
      final base = p.join('C:', 'Musik', 'Listen');
      final content =
          '#EXTM3U\r\n'
          '#EXTINF:215,Ada - Alpha\r\n'
          '${p.join('C:', 'Musik', 'Alpha.mp3')}\r\n'
          '# a comment\r\n'
          '\r\n'
          'Unterordner/Beta.flac\r\n'
          '#EXTINF:-1,Gamma\r\n'
          'file:///C:/Musik/Gamma.mp3\r\n';

      final entries = M3uService.parse(content, baseDirectory: base);

      expect(entries, hasLength(3));
      expect(entries[0].path, p.join('C:', 'Musik', 'Alpha.mp3'));
      expect(entries[0].title, 'Alpha');
      expect(entries[0].artist, 'Ada');
      expect(entries[0].duration, const Duration(seconds: 215));
      expect(
        entries[1].path,
        p.normalize(p.join(base, 'Unterordner', 'Beta.flac')),
      );
      expect(entries[1].title, isNull);
      expect(entries[2].path, p.join('C:', 'Musik', 'Gamma.mp3'));
      expect(entries[2].title, 'Gamma');
      expect(entries[2].duration, isNull);
    });

    test('builds M3U text, skips YouTube and survives a round trip', () {
      final alpha = _track('Alpha', artist: 'Ada');
      final beta = _track('Beta', artist: 'Bo');
      final youtube = _track('Clip', youtube: true);

      final text = M3uService.build(<Track>[alpha, youtube, beta]);

      expect(text, startsWith('#EXTM3U\n'));
      expect(text, contains('#EXTINF:200,Ada - Alpha\n${alpha.path}\n'));
      expect(text, contains('#EXTINF:200,Bo - Beta\n${beta.path}\n'));
      expect(text, isNot(contains('youtube:')));
      expect(text, isNot(contains('Clip')));

      final parsed = M3uService.parse(text);
      expect(parsed.map((entry) => entry.path), <String>[
        p.normalize(alpha.path),
        p.normalize(beta.path),
      ]);
      expect(parsed.first.title, 'Alpha');
      expect(parsed.first.artist, 'Ada');
    });
  });

  group('PlaylistController', () {
    test('creates, adds, avoids duplicates, reorders and removes', () async {
      final controller = PlaylistController(storage: AppStorage());
      addTearDown(controller.dispose);
      await controller.initialize();
      expect(controller.isReady, isTrue);
      expect(controller.playlists, isEmpty);

      final created = await controller.create('  Mein   Mix  ');
      expect(created, isNotNull);
      expect(created!.name, 'Mein Mix');
      expect(created.tracks, isEmpty);

      final alpha = _track('Alpha');
      final beta = _track('Beta');
      final gamma = _track('Gamma');
      expect(await controller.addTrack(created.id, alpha), 1);
      expect(await controller.addTrack(created.id, alpha), 0);
      expect(await controller.addTrack('fehlt', alpha), 0);
      expect(await controller.addTrack(created.id, beta), 1);
      expect(await controller.addTrack(created.id, gamma), 1);
      expect(controller.countForTrack(beta), 1);
      expect(
        controller.playlists.single.tracks.map((track) => track.title),
        <String>['Alpha', 'Beta', 'Gamma'],
      );

      // Reorderable convention: newIndex 3 moves the first track to the end.
      await controller.moveTrack(created.id, 0, 3);
      expect(
        controller.playlists.single.tracks.map((track) => track.title),
        <String>['Beta', 'Gamma', 'Alpha'],
      );
      await controller.moveTrack(created.id, 2, 0);
      expect(
        controller.playlists.single.tracks.map((track) => track.title),
        <String>['Alpha', 'Beta', 'Gamma'],
      );

      await controller.removeTrackAt(created.id, 1);
      expect(
        controller.playlists.single.tracks.map((track) => track.title),
        <String>['Alpha', 'Gamma'],
      );
      await controller.removeTrackAt(created.id, 99);
      expect(controller.playlists.single.tracks, hasLength(2));
    });

    test('renames, deletes, persists and reloads from storage', () async {
      final storage = AppStorage();
      final controller = PlaylistController(storage: storage);
      addTearDown(controller.dispose);
      await controller.initialize();
      final first = await controller.create(
        'Eins',
        tracks: <Track>[_track('Alpha'), _track('Alpha'), _track('Beta')],
      );
      await controller.create('Zwei');
      expect(first!.tracks.map((track) => track.title), <String>[
        'Alpha',
        'Beta',
      ]);

      expect(await controller.rename(first.id, 'Umbenannt'), isTrue);
      expect(await controller.rename('fehlt', 'Egal'), isFalse);
      expect(controller.playlistById(first.id)?.name, 'Umbenannt');

      // A fresh controller reads the saved playlists.
      final restored = PlaylistController(storage: storage);
      addTearDown(restored.dispose);
      await restored.initialize();
      expect(restored.playlists.map((item) => item.name), <String>[
        'Umbenannt',
        'Zwei',
      ]);
      expect(restored.playlists.first.tracks.map((t) => t.title), <String>[
        'Alpha',
        'Beta',
      ]);

      await restored.delete(first.id);
      expect(restored.playlists.map((item) => item.name), <String>['Zwei']);
      expect((await storage.loadPlaylists()).map((item) => item.name), <String>[
        'Zwei',
      ]);

      // Reload picks up data written by another controller, as after a
      // backup restore.
      await controller.reload();
      await controller.create('Drei');
      await restored.reload();
      expect(restored.playlists.map((item) => item.name), <String>[
        'Zwei',
        'Drei',
      ]);
    });

    test(
      'imports M3U text and files, skips unknown tracks and names copies',
      () async {
        final controller = PlaylistController(storage: AppStorage());
        addTearDown(controller.dispose);
        await controller.initialize();
        final alpha = _track('Alpha');
        final beta = _track('Beta');
        final library = <Track>[alpha, beta, _track('Gamma')];
        final missing = p.join('C:', 'Musik', 'Verschwunden.mp3');
        final content = <String>[
          '#EXTM3U',
          '#EXTINF:200,Ada - Alpha',
          alpha.path,
          beta.path.toUpperCase(),
          '#EXTINF:200,Ada - Alpha (nochmal)',
          alpha.path,
          '#EXTINF:100,Weg - Verschwunden',
          missing,
        ].join('\n');

        final textResult = await controller.importM3uContent(
          content,
          libraryTracks: library,
          name: 'Liste',
        );
        expect(textResult.ok, isTrue);
        expect(textResult.imported, 2);
        expect(textResult.skipped, 2);
        expect(textResult.playlist!.name, 'Liste');
        expect(
          textResult.playlist!.tracks.map((track) => track.title),
          <String>['Alpha', 'Beta'],
        );

        final again = await controller.importM3uContent(
          content,
          libraryTracks: library,
          name: 'Liste',
        );
        expect(again.playlist!.name, 'Liste (2)');

        final empty = await controller.importM3uContent(
          '#EXTM3U\n${p.join('C:', 'Musik', 'Nichts.mp3')}',
          libraryTracks: library,
          name: 'Leer',
        );
        expect(empty.ok, isFalse);
        expect(empty.error, 'None of the tracks are in your library.');
        expect(controller.playlists, hasLength(2));

        // Import from a real file with a relative entry.
        final temp = await Directory.systemTemp.createTemp('mycadence_m3u');
        addTearDown(() => temp.delete(recursive: true));
        final betaPath = p.join(temp.path, 'Unterordner', 'Beta.mp3');
        final betaInTemp = _track('Beta', path: betaPath);
        final m3uFile = File(p.join(temp.path, 'Abend.m3u'));
        await m3uFile.writeAsString(
          '#EXTM3U\nUnterordner\\Beta.mp3\n${alpha.path}\n',
        );
        final fileResult = await controller.importM3uFile(
          m3uFile.path,
          libraryTracks: <Track>[betaInTemp, alpha],
        );
        expect(fileResult.ok, isTrue);
        expect(fileResult.playlist!.name, 'Abend');
        expect(fileResult.imported, 2);
        expect(
          fileResult.playlist!.tracks.map((track) => track.title),
          <String>['Beta', 'Alpha'],
        );
      },
    );

    test('exports M3U files and reports empty or YouTube-only lists', () async {
      final controller = PlaylistController(storage: AppStorage());
      addTearDown(controller.dispose);
      await controller.initialize();
      final alpha = _track('Alpha', artist: 'Ada');
      final youtube = _track('Clip', youtube: true);
      final temp = await Directory.systemTemp.createTemp(
        'mycadence_m3u_export',
      );
      addTearDown(() => temp.delete(recursive: true));

      final mixed = await controller.create(
        'Gemischt',
        tracks: <Track>[alpha, youtube],
      );
      final exportText = controller.buildM3uExport(mixed!.id);
      expect(exportText, isNotNull);
      expect(exportText, contains(alpha.path));
      expect(exportText, isNot(contains('youtube:')));

      final target = p.join(temp.path, 'export.m3u');
      expect(await controller.exportM3uFile(mixed.id, target), isNull);
      expect(File(target).existsSync(), isTrue);
      expect(await File(target).readAsString(), exportText);

      final onlyYoutube = await controller.create(
        'Nur YouTube',
        tracks: <Track>[youtube],
      );
      expect(controller.buildM3uExport(onlyYoutube!.id), isNull);
      expect(
        await controller.exportM3uFile(
          onlyYoutube.id,
          p.join(temp.path, 'x.m3u'),
        ),
        'The list contains no local tracks.',
      );
      expect(
        await controller.exportM3uFile('fehlt', p.join(temp.path, 'y.m3u')),
        'The playlist was not found.',
      );
    });

    test(
      'resolves local entries against the library and keeps YouTube',
      () async {
        final controller = PlaylistController();
        addTearDown(controller.dispose);
        final alpha = _track('Alpha');
        final youtube = _track('Clip', youtube: true);
        final gone = _track('Weg');
        final playlist = await controller.create(
          'Mix',
          tracks: <Track>[alpha, youtube, gone],
        );
        final resolved = controller.resolveTracks(
          playlist!,
          (path) => path == alpha.path ? alpha : null,
        );
        expect(resolved.map((track) => track.title), <String>['Alpha', 'Clip']);

        // The model survives a JSON round trip.
        final restored = Playlist.fromJson(playlist.toJson());
        expect(restored.id, playlist.id);
        expect(restored.name, 'Mix');
        expect(restored.tracks, hasLength(3));
        expect(restored.tracks[1].youtubeId, isNotNull);
      },
    );
  });
}
