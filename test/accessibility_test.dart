import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rille/core/app_theme.dart';
import 'package:rille/models/album.dart';
import 'package:rille/models/artist.dart';
import 'package:rille/models/track.dart';
import 'package:rille/ui/widgets/album_card.dart';
import 'package:rille/ui/widgets/artist_card.dart';

Track _track(String title) {
  final slug = title.toLowerCase();
  return Track(
    path: 'C:/music/$slug.mp3',
    title: title,
    artist: 'Ada',
    albumTag: 'Album Eins',
    albumArtistTag: 'Ada',
    coverPath: null,
    duration: const Duration(minutes: 3),
    year: 2024,
    trackNumber: 1,
    discNumber: 1,
    genre: null,
    sizeBytes: 1024,
    modifiedAt: DateTime(2024, 1, 1),
    rootFolder: 'C:/music',
  );
}

Widget _wrap(Widget child) {
  return MaterialApp(
    theme: buildAppTheme(),
    home: Scaffold(
      body: Center(child: SizedBox(width: 220, child: child)),
    ),
  );
}

/// Moves keyboard focus to the card the same way a user does: with Tab.
Future<void> _tabToCard(WidgetTester tester, String debugLabel) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pump();
  await tester.sendKeyEvent(LogicalKeyboardKey.tab);
  await tester.pump();
  final primary = FocusManager.instance.primaryFocus;
  expect(primary, isNotNull);
  expect(primary!.debugLabel, debugLabel);
}

void main() {
  testWidgets('AlbumCard is a semantic button and opens by click and Enter', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    var opened = 0;
    var played = 0;
    final album = Album(
      id: 'tag:album eins|ada',
      title: 'Album Eins',
      artist: 'Ada',
      tracks: <Track>[_track('Eins')],
      isSingle: false,
      coverPath: null,
      year: 2024,
      newestAt: DateTime(2024, 1, 1),
    );

    await tester.pumpWidget(
      _wrap(
        AlbumCard(album: album, onOpen: () => opened++, onPlay: () => played++),
      ),
    );
    await tester.pump();

    expect(find.bySemanticsLabel(RegExp('Album Eins von Ada')), findsOneWidget);

    await tester.tap(find.byType(AlbumCard));
    await tester.pump();
    expect(opened, 1);
    expect(played, 0);

    await _tabToCard(tester, 'album-card');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(opened, 2);
    expect(played, 0);
    semantics.dispose();
  });

  testWidgets('ArtistCard is a semantic button and opens by click and Space', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    var opened = 0;
    var played = 0;
    final artist = Artist(
      name: 'Ada',
      tracks: <Track>[_track('Eins')],
      albums: const <Album>[],
      coverPath: null,
    );

    await tester.pumpWidget(
      _wrap(
        ArtistCard(
          artist: artist,
          onOpen: () => opened++,
          onPlay: () => played++,
        ),
      ),
    );
    await tester.pump();

    expect(find.bySemanticsLabel(RegExp('Ada, 1 Titel')), findsOneWidget);

    await tester.tap(find.byType(ArtistCard));
    await tester.pump();
    expect(opened, 1);
    expect(played, 0);

    await _tabToCard(tester, 'artist-card');
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(opened, 2);
    expect(played, 0);
    semantics.dispose();
  });
}
