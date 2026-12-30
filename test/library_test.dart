import 'package:flutter_test/flutter_test.dart';
import 'package:mycadence/core/formatters.dart';
import 'package:mycadence/core/l10n.dart';
import 'package:mycadence/models/library_index.dart';
import 'package:mycadence/models/track.dart';
import 'package:mycadence/services/library_scanner.dart';

Track _track({
  required String path,
  String title = 'Titel',
  String artist = 'Künstler',
  String? album,
  String? albumArtist,
  int? year = 2024,
  int? trackNumber,
  int? discNumber,
  String? coverPath,
  Duration duration = const Duration(minutes: 3),
}) {
  return Track(
    path: path,
    title: title,
    artist: artist,
    albumTag: album,
    albumArtistTag: albumArtist,
    coverPath: coverPath,
    duration: duration,
    year: year,
    trackNumber: trackNumber,
    discNumber: discNumber,
    genre: null,
    sizeBytes: 2048,
    modifiedAt: DateTime(2024, 5, 1),
    rootFolder: 'C:/music',
  );
}

void main() {
  group('buildLibraryIndex', () {
    test('groups tagged albums by album and album artist', () {
      final one = _track(
        path: 'C:/music/one.mp3',
        title: 'Eins',
        artist: 'Gast A',
        album: 'Gemeinsam',
        albumArtist: 'Hauptact',
        trackNumber: 2,
        duration: const Duration(minutes: 4),
      );
      final two = _track(
        path: 'C:/music/two.mp3',
        title: 'Zwei',
        artist: 'Hauptact',
        album: 'Gemeinsam',
        albumArtist: 'Hauptact',
        trackNumber: 1,
        duration: const Duration(minutes: 5),
      );
      final other = _track(
        path: 'C:/music/three.mp3',
        title: 'Drei',
        artist: 'Andere',
        album: 'Gemeinsam',
        albumArtist: 'Andere',
        trackNumber: 1,
      );
      final single = _track(
        path: 'C:/music/single.mp3',
        title: 'Locker',
        artist: 'Solo',
      );

      final index = buildLibraryIndex(<Track>[one, two, other, single]);

      expect(index.albums, hasLength(3));
      final album = index.albumById[one.albumKey]!;
      expect(album.id, two.albumKey);
      expect(album.title, 'Gemeinsam');
      expect(album.artist, 'Hauptact');
      expect(album.isSingle, isFalse);
      expect(album.kindLabel, 'Album');
      expect(album.year, 2024);
      expect(album.duration, const Duration(minutes: 9));
      expect(album.tracks.map((t) => t.title), <String>['Zwei', 'Eins']);

      final otherAlbum = index.albumById[other.albumKey]!;
      expect(otherAlbum.tracks, hasLength(1));
      expect(otherAlbum.kindLabel, 'Single');

      final singleAlbum = index.albumByTrackPath[single.path]!;
      expect(singleAlbum.isSingle, isTrue);
      expect(singleAlbum.kindLabel, 'Single track');
      expect(singleAlbum.title, 'Locker');
      // The German label stays available when German is selected.
      L10n.language = AppLanguage.de;
      addTearDown(() => L10n.language = AppLanguage.en);
      expect(singleAlbum.kindLabel, 'Einzeltitel');
      expect(album.kindLabel, 'Album');
      expect(otherAlbum.kindLabel, 'Single');
      L10n.language = AppLanguage.en;
      expect(singleAlbum.artist, 'Solo');
      expect(singleAlbum.tracks, <Track>[single]);

      expect(index.albums.last.isSingle, isTrue);
      expect(index.albumById.keys, hasLength(3));
      expect(
        index.albumByTrackPath.keys,
        containsAll(<String>[one.path, two.path, other.path, single.path]),
      );
    });

    test(
      'collects artist tracks and albums and sorts unknown artists last',
      () {
        final a1 = _track(
          path: 'C:/music/a1.mp3',
          title: 'Alpha',
          artist: 'Ada',
          album: 'Album A',
        );
        final a2 = _track(
          path: 'C:/music/a2.mp3',
          title: 'Beta',
          artist: 'Ada',
          album: 'Album A',
          trackNumber: 2,
        );
        final unknown = _track(
          path: 'C:/music/u.mp3',
          title: 'Gamma',
          artist: 'Unbekannter Künstler',
        );
        final zed = _track(
          path: 'C:/music/z.mp3',
          title: 'Delta',
          artist: 'Zed',
          album: 'Album Z',
          coverPath: 'C:/covers/z.jpg',
        );

        final index = buildLibraryIndex(<Track>[unknown, zed, a1, a2]);

        expect(index.artists.map((a) => a.name), <String>[
          'Ada',
          'Zed',
          'Unbekannter Künstler',
        ]);
        final ada = index.artists.first;
        expect(ada.tracks.map((t) => t.title), <String>['Alpha', 'Beta']);
        expect(ada.albums, hasLength(1));
        expect(ada.albums.single.title, 'Album A');
        expect(index.artists[1].coverPath, 'C:/covers/z.jpg');
      },
    );
  });

  group('LibraryScanner helpers', () {
    test('parseFileName splits artist and title and removes decorations', () {
      final plain = LibraryScanner.parseFileName(
        'C:/Musik/Artist - Song [Music].mp3',
      );
      expect(plain.title, 'Song');
      expect(plain.artist, 'Artist');

      final decorated = LibraryScanner.parseFileName(
        'C:/Musik/Some_Artist_-_A_Title_(Official Video).mp3',
      );
      expect(decorated.title, 'A Title');
      expect(decorated.artist, 'Some Artist');

      final reversed = LibraryScanner.parseFileName(
        'C:/Musik/My Song - artistname.mp3',
      );
      expect(reversed.title, 'My Song');
      expect(reversed.artist, 'artistname');

      final single = LibraryScanner.parseFileName('C:/Musik/Nur ein Titel.mp3');
      expect(single.title, 'Nur ein Titel');
      expect(single.artist, '');
    });

    test('parseFileName respects known artists before using a dash', () {
      final result = LibraryScanner.parseFileName(
        'C:/Musik/Song Name - Ada.mp3',
        knownArtists: <String>{'ada'},
      );
      expect(result.title, 'Song Name');
      expect(result.artist, 'Ada');
    });

    test('cleanTag removes placeholders and stripTopic removes - Topic', () {
      expect(LibraryScanner.cleanTag(null), '');
      expect(LibraryScanner.cleanTag('  Ada   Lovelace  '), 'Ada Lovelace');
      expect(LibraryScanner.cleanTag('Unknown Artist'), '');
      expect(LibraryScanner.cleanTag('Unbekanntes Album'), '');
      expect(LibraryScanner.cleanTag('Ada\u0000'), 'Ada');
      expect(LibraryScanner.cleanTag('Song (Official Music Video)'), 'Song');
      expect(LibraryScanner.cleanTag('Album [Visualizer]'), 'Album');
      expect(LibraryScanner.cleanTag('Song [Official Audio]'), 'Song');
      expect(LibraryScanner.cleanTag('Titel (Lyric Video)'), 'Titel');
      expect(LibraryScanner.cleanTag('Titel (Live)'), 'Titel (Live)');
      expect(LibraryScanner.stripTopic('Ada - Topic'), 'Ada');
      expect(LibraryScanner.stripTopic('Topic'), 'Topic');
    });
  });

  group('formatters', () {
    test('formats clocks, totals, bytes, counts and greetings', () {
      expect(formatClock(const Duration(seconds: 65)), '1:05');
      expect(formatClock(const Duration(seconds: 3661)), '1:01:01');
      expect(formatClock(const Duration(seconds: -3)), '0:00');
      expect(formatDuration(Duration.zero), '–:––');
      expect(formatDuration(const Duration(seconds: 125)), '2:05');
      // English is the default language.
      expect(formatTotalDuration(const Duration(seconds: 30)), 'under 1 min');
      expect(formatTotalDuration(const Duration(minutes: 5)), '5 min');
      expect(
        formatTotalDuration(const Duration(hours: 2, minutes: 5)),
        '2 hr 5 min',
      );
      expect(formatTotalDuration(const Duration(hours: 3)), '3 hr');
      expect(formatBytes(3221225472), '3.0 GB');
      expect(formatBytes(0), '0 MB');
      expect(formatCount(1234567), '1,234,567');
      expect(greetingForHour(10), 'Good morning');
      expect(greetingForHour(11), 'Good afternoon');
      expect(greetingForHour(17), 'Good afternoon');
      expect(greetingForHour(18), 'Good evening');

      // German keeps its units, separators and greetings.
      L10n.language = AppLanguage.de;
      addTearDown(() => L10n.language = AppLanguage.en);
      expect(formatTotalDuration(const Duration(seconds: 30)), 'unter 1 Min.');
      expect(formatTotalDuration(const Duration(minutes: 5)), '5 Min.');
      expect(
        formatTotalDuration(const Duration(hours: 2, minutes: 5)),
        '2 Std. 5 Min.',
      );
      expect(formatTotalDuration(const Duration(hours: 3)), '3 Std.');
      expect(formatBytes(3221225472), '3,0 GB');
      expect(formatCount(1234567), '1.234.567');
      expect(greetingForHour(10), 'Guten Morgen');
      expect(greetingForHour(11), 'Guten Tag');
      expect(greetingForHour(17), 'Guten Tag');
      expect(greetingForHour(18), 'Guten Abend');
    });
  });
}
