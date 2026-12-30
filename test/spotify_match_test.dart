import 'package:flutter_test/flutter_test.dart';
import 'package:mycadence/models/spotify.dart';
import 'package:mycadence/models/track.dart';
import 'package:mycadence/services/local_playlist_builder.dart';

SpotifyTrack _spotify(String title, List<String> artists) {
  return SpotifyTrack(
    id: title,
    uri: 'spotify:track:$title',
    title: title,
    artists: artists,
    album: 'Album',
    duration: const Duration(minutes: 3),
  );
}

Track _local(String title, String artist, {String? path}) {
  return Track(
    path: path ?? 'C:/Musik/$title - $artist.mp3',
    title: title,
    artist: artist,
    albumTag: 'Album',
    albumArtistTag: artist,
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
  test('matches titles with brackets, remaster suffixes and umlauts', () {
    final library = <Track>[
      _local('Cafe Muller - 2011 Remaster', 'Ada'),
      _local('Über Den Wolken', 'Bora'),
      _local('Nacht', 'Ada'),
    ];
    final result = matchSpotifyToLibrary(<SpotifyTrack>[
      _spotify('Café Müller (Remastered 2011)', <String>['Ada']),
      _spotify('Uber den Wolken', <String>['Bora']),
    ], library);
    expect(result.matched.map((track) => track.title).toList(), <String>[
      'Cafe Muller - 2011 Remaster',
      'Über Den Wolken',
    ]);
    expect(result.missing, isEmpty);
  });

  test('uses the artist to pick the right version', () {
    final byAda = _local('Nacht', 'Ada', path: 'C:/Musik/nacht-ada.mp3');
    final byBora = _local('Nacht', 'Bora', path: 'C:/Musik/nacht-bora.mp3');
    final result = matchSpotifyToLibrary(
      <SpotifyTrack>[
        _spotify('Nacht', <String>['Bora']),
      ],
      <Track>[byAda, byBora],
    );
    expect(result.matched.single.path, 'C:/Musik/nacht-bora.mp3');
  });

  test('ignores featured artists and partial artist names', () {
    final library = <Track>[
      _local('Sommer', 'Ada feat. Bora'),
      _local('Winter', 'Die Ärzte'),
      _local('Fruehling', 'Unbekannter Künstler'),
    ];
    final result = matchSpotifyToLibrary(<SpotifyTrack>[
      _spotify('Sommer', <String>['Ada']),
      _spotify('Winter', <String>['Die Ärzte & Freunde']),
      _spotify('Fruehling', <String>['Irgendwer']),
    ], library);
    expect(result.matched, hasLength(3));
    expect(result.missingCount, 0);
  });

  test('reports missing songs and does not use one local file twice', () {
    final ada = _local('Eins', 'Ada');
    final result = matchSpotifyToLibrary(
      <SpotifyTrack>[
        _spotify('Eins', <String>['Ada']),
        _spotify('Eins', <String>['Ada']),
        _spotify('Zwei', <String>['Ada']),
        _spotify('Eins', <String>['Bora']),
      ],
      <Track>[ada],
    );
    expect(result.matched.single.path, ada.path);
    expect(result.missing.map((track) => track.title).toList(), <String>[
      'Eins',
      'Zwei',
      'Eins',
    ]);
    expect(result.total, 4);
    expect(result.missingCount, 3);
  });

  test('does not match a different artist when nothing fits', () {
    final result = matchSpotifyToLibrary(
      <SpotifyTrack>[
        _spotify('Eins', <String>['Bora']),
      ],
      <Track>[_local('Eins', 'Ada')],
    );
    expect(result.matched, isEmpty);
    expect(result.missingCount, 1);
  });
}
