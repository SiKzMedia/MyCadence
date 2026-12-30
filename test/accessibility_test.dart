import 'dart:ui' show SemanticsAction;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mycadence/core/app_theme.dart';
import 'package:mycadence/models/album.dart';
import 'package:mycadence/models/artist.dart';
import 'package:mycadence/models/track.dart';
import 'package:mycadence/ui/widgets/album_card.dart';
import 'package:mycadence/ui/widgets/artist_card.dart';
import 'package:mycadence/ui/widgets/seek_row.dart';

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

    expect(find.bySemanticsLabel(RegExp('Album Eins by Ada')), findsOneWidget);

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

    expect(find.bySemanticsLabel(RegExp('Ada, 1 track')), findsOneWidget);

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

  testWidgets('SeekRow reports the position and steps to screen readers', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final seeks = <Duration>[];
    await tester.pumpWidget(
      _wrap(
        SeekRow(
          position: const Duration(seconds: 30),
          duration: const Duration(minutes: 3),
          onSeek: seeks.add,
        ),
      ),
    );
    await tester.pump();

    final label = find.bySemanticsLabel('Playback position');
    expect(label, findsOneWidget);
    final node = tester.getSemantics(label);
    expect(node.value, '0:30');
    expect(node.increasedValue, '0:39');
    expect(node.decreasedValue, '0:21');

    final semanticsFinder = find.semantics.byLabel(RegExp('Playback position'));
    tester.semantics.performAction(semanticsFinder, SemanticsAction.increase);
    await tester.pump();
    expect(seeks, <Duration>[const Duration(seconds: 39)]);
    tester.semantics.performAction(semanticsFinder, SemanticsAction.decrease);
    await tester.pump();
    expect(seeks.last, const Duration(seconds: 21));

    // A disabled seek row has no actions and is not enabled.
    await tester.pumpWidget(
      _wrap(
        SeekRow(
          position: const Duration(seconds: 30),
          duration: const Duration(minutes: 3),
          enabled: false,
          onSeek: seeks.add,
        ),
      ),
    );
    await tester.pump();
    final disabled = tester
        .getSemantics(find.bySemanticsLabel('Playback position'))
        .getSemanticsData();
    expect(disabled.hasAction(SemanticsAction.increase), isFalse);
    expect(disabled.hasAction(SemanticsAction.decrease), isFalse);
    semantics.dispose();
  });
}
