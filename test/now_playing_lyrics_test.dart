import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mycadence/core/app_theme.dart';
import 'package:mycadence/models/app_settings.dart';
import 'package:mycadence/models/spotify.dart';
import 'package:mycadence/models/track.dart';
import 'package:mycadence/services/lyrics_service.dart';
import 'package:mycadence/state/library_controller.dart';
import 'package:mycadence/state/playback_source_controller.dart';
import 'package:mycadence/state/player_controller.dart';
import 'package:mycadence/state/spotify_controller.dart';
import 'package:mycadence/ui/widgets/now_playing_view.dart';

import 'support/fake_playback_engine.dart';

const Key _coverKey = Key('now-playing-cover');
const Key _inlineLyricsKey = Key('now-playing-inline-lyrics');

Track _track(String title) {
  final slug = title.toLowerCase();
  return Track(
    path: 'C:/music/$slug.mp3',
    title: title,
    artist: 'Artist',
    albumTag: 'Album',
    albumArtistTag: 'Artist',
    coverPath: null,
    duration: const Duration(minutes: 3),
    year: 2024,
    trackNumber: null,
    discNumber: null,
    genre: null,
    sizeBytes: 1024,
    modifiedAt: DateTime(2024, 1, 1),
    rootFolder: 'C:/music',
  );
}

Future<PlayerController> _player([FakePlaybackEngine? engine]) async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final player = PlayerController(engine ?? FakePlaybackEngine());
  addTearDown(player.dispose);
  await player.ready;
  await player.playTracks(<Track>[_track('Alpha')]);
  expect(player.playing, isTrue);
  return player;
}

/// Minimal library stub: Now Playing only asks for the favourite flag.
class _FakeLibrary extends ChangeNotifier implements LibraryController {
  @override
  bool isFavorite(Track track) => false;

  @override
  void toggleFavorite(Track track) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Minimal Spotify controller stub for the Now Playing view.
class _FakeSpotify extends ChangeNotifier implements SpotifyController {
  _FakeSpotify(this.playback)
    : _liveProgress = playback?.progress ?? Duration.zero;

  Duration _liveProgress;

  /// Moves the live position and tells listeners, like a poll answer does.
  void advanceTo(Duration position) {
    _liveProgress = position;
    notifyListeners();
  }

  @override
  final SpotifyPlayback? playback;

  @override
  bool commandBusy = false;

  @override
  List<SpotifyDevice> devices = const <SpotifyDevice>[];

  @override
  SpotifyDevice? selectedDevice;

  @override
  bool freePlan = false;

  @override
  bool get canSetVolume => false;

  @override
  int? get volumePercent => null;

  @override
  Duration get liveProgress => _liveProgress;

  @override
  Future<void> refreshDevices() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 80));
  }
}

Future<void> _pumpLocal(
  WidgetTester tester,
  PlayerController player, {
  required Future<Lyrics?> Function(String path) loader,
  Size size = const Size(1400, 900),
  bool reduceSystemMotion = false,
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MultiProvider(
      providers: <ChangeNotifierProvider<dynamic>>[
        ChangeNotifierProvider<PlayerController>.value(value: player),
        ChangeNotifierProvider<LibraryController>.value(value: _FakeLibrary()),
        ChangeNotifierProvider<PlaybackSourceController>(
          create: (_) => PlaybackSourceController(),
        ),
      ],
      child: MaterialApp(
        theme: buildAppTheme(),
        home: MediaQuery(
          data: MediaQueryData(
            size: size,
            disableAnimations: reduceSystemMotion,
          ),
          child: NowPlayingView(lyricsLoader: loader),
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    AppLook.coverShape = CoverShape.rounded;
    AppLook.design = UiDesign.minimal;
    AppMotion.enabled = true;
    AppMotion.pace = 1.0;
  });

  tearDown(() {
    AppLook.coverShape = CoverShape.rounded;
    AppLook.design = UiDesign.minimal;
    AppMotion.enabled = true;
    AppMotion.pace = 1.0;
  });

  testWidgets('shows synced lyrics in the cover area and shrinks the cover', (
    tester,
  ) async {
    final engine = FakePlaybackEngine();
    final player = await _player(engine);
    final lyrics = parseLyrics(
      '[00:00.00]Zeile A\n[00:05.00]Zeile B\n[00:10.00]Zeile C\n',
    )!;
    var loads = 0;
    Future<Lyrics?> loader(String path) async {
      loads++;
      return lyrics;
    }

    await _pumpLocal(tester, player, loader: loader);
    expect(tester.takeException(), isNull);
    final cover = find.byKey(_coverKey);
    final card = find.byKey(_inlineLyricsKey);
    expect(cover, findsOneWidget);
    expect(card, findsNothing);
    expect(loads, 0);
    final big = tester.getSize(cover);
    expect(big.width, closeTo(520, 0.1));

    await tester.tap(find.byKey(const Key('now-playing-lyrics')));
    await tester.pump();
    await _settle(tester);
    expect(tester.takeException(), isNull);
    expect(loads, 1);
    expect(card, findsOneWidget);
    expect(find.byType(Dialog), findsNothing);
    // The lyrics sit directly on the Now Playing backdrop without a panel.
    expect(
      find.descendant(of: card, matching: find.byType(DecoratedBox)),
      findsNothing,
    );
    expect(
      find.descendant(of: card, matching: find.text('Lyrics')),
      findsOneWidget,
    );
    expect(find.byKey(const Key('now-playing-current-lyric')), findsOneWidget);
    expect(
      find.descendant(of: card, matching: find.text('Zeile A')),
      findsOneWidget,
    );
    // Synced lyrics show only the line that is being sung.
    expect(
      find.descendant(of: card, matching: find.text('Zeile B')),
      findsNothing,
    );
    expect(
      find.descendant(of: card, matching: find.text('Zeile C')),
      findsNothing,
    );

    // The lyrics sit in the cover area: the cover gets smaller but stays
    // large, and the compact lyrics sit directly underneath it.
    final small = tester.getSize(cover);
    expect(small.width, greaterThan(200));
    expect(small.width, lessThan(big.width * 0.6));
    final coverRect = tester.getRect(cover);
    final cardRect = tester.getRect(card);
    expect(cardRect.top, greaterThanOrEqualTo(coverRect.bottom));
    expect(cardRect.top - coverRect.bottom, lessThanOrEqualTo(20));
    expect(cardRect.height, lessThan(150));
    expect((coverRect.center.dx - cardRect.center.dx).abs(), lessThan(1));

    double fontSizeOf(String text) {
      final styles = tester
          .widgetList<AnimatedDefaultTextStyle>(
            find.ancestor(
              of: find.descendant(of: card, matching: find.text(text)),
              matching: find.byType(AnimatedDefaultTextStyle),
            ),
          )
          .map((widget) => widget.style)
          .where((style) => style.height == 1.35);
      return styles.single.fontSize!;
    }

    expect(fontSizeOf('Zeile A'), 23);
    engine.emitPosition(const Duration(seconds: 6));
    await tester.pump();
    await _settle(tester);
    expect(
      find.descendant(of: card, matching: find.text('Zeile A')),
      findsNothing,
    );
    expect(fontSizeOf('Zeile B'), 23);
    expect(
      find.descendant(of: card, matching: find.text('Zeile C')),
      findsNothing,
    );

    // Escape closes the inline lyrics first and keeps Now Playing open.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await _settle(tester);
    expect(card, findsNothing);
    expect(find.byType(NowPlayingView), findsOneWidget);
    expect(tester.getSize(cover).width, closeTo(big.width, 0.5));

    // Open again and close with the button on the card.
    await tester.tap(find.byKey(const Key('now-playing-lyrics')));
    await tester.pump();
    await _settle(tester);
    expect(card, findsOneWidget);
    await tester.tap(find.byKey(const Key('now-playing-lyrics-close')));
    await tester.pump();
    await _settle(tester);
    expect(card, findsNothing);
    expect(find.byType(NowPlayingView), findsOneWidget);
    expect(tester.getSize(cover).width, closeTo(big.width, 0.5));
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('narrow Now Playing shows inline lyrics inside the phone width', (
    tester,
  ) async {
    final engine = FakePlaybackEngine();
    final player = await _player(engine);
    final lines = <String>[];
    for (var i = 0; i < 24; i++) {
      final seconds = i * 5;
      final minutes = (seconds ~/ 60).toString().padLeft(2, '0');
      final rest = (seconds % 60).toString().padLeft(2, '0');
      lines.add('[$minutes:$rest.00]Zeile $i');
    }
    final lyrics = parseLyrics(lines.join('\n'))!;
    Future<Lyrics?> loader(String path) async => lyrics;
    const size = Size(390, 844);
    await _pumpLocal(tester, player, loader: loader, size: size);
    expect(tester.takeException(), isNull);

    final cover = find.byKey(_coverKey);
    final card = find.byKey(_inlineLyricsKey);
    final big = tester.getSize(cover);
    expect(big.width, closeTo(318, 0.1));

    final button = find.byKey(const Key('now-playing-lyrics'));
    await tester.ensureVisible(button);
    await tester.pump();
    await tester.tap(button);
    await tester.pump();
    await _settle(tester);
    expect(tester.takeException(), isNull);
    expect(card, findsOneWidget);
    expect(find.byType(Dialog), findsNothing);
    expect(tester.getSize(cover).width, closeTo(165.4, 0.5));

    // The compact card sits right under the cover, inside the phone padding.
    final cardRect = tester.getRect(card);
    expect(cardRect.left, greaterThanOrEqualTo(24 - 0.1));
    expect(cardRect.right, lessThanOrEqualTo(size.width - 24 + 0.1));
    expect(cardRect.top, greaterThanOrEqualTo(tester.getRect(cover).bottom));
    expect(cardRect.top - tester.getRect(cover).bottom, lessThanOrEqualTo(20));
    expect(cardRect.height, lessThan(150));
    expect(
      find.descendant(of: card, matching: find.text('Zeile 0')),
      findsOneWidget,
    );
    // Opening the lyrics brings the cover area back into view.
    expect(tester.getRect(cover).top, greaterThanOrEqualTo(-0.1));
    expect(tester.getRect(cover).top, lessThan(size.height));
    final coverTop = tester.getRect(cover).top;
    final cardTop = tester.getRect(card).top;

    // Advancing playback changes the shown line; the page stays on the shrunk
    // cover and the lyrics header.
    engine.emitPosition(const Duration(seconds: 70));
    await tester.pump();
    await _settle(tester);
    expect(tester.takeException(), isNull);
    expect(tester.getRect(cover).top, closeTo(coverTop, 0.1));
    expect(tester.getRect(card).top, closeTo(cardTop, 0.1));
    double fontSizeOf(String text) {
      final styles = tester
          .widgetList<AnimatedDefaultTextStyle>(
            find.ancestor(
              of: find.descendant(of: card, matching: find.text(text)),
              matching: find.byType(AnimatedDefaultTextStyle),
            ),
          )
          .map((widget) => widget.style)
          .where((style) => style.height == 1.35);
      return styles.single.fontSize!;
    }

    // Only the line at the current position is shown while the page stays put.
    expect(
      find.descendant(of: card, matching: find.text('Zeile 0')),
      findsNothing,
    );
    expect(fontSizeOf('Zeile 14'), 23);
    expect(
      find.descendant(of: card, matching: find.text('Zeile 13')),
      findsNothing,
    );
    expect(
      find.descendant(of: card, matching: find.text('Zeile 15')),
      findsNothing,
    );

    await tester.tap(find.byKey(const Key('now-playing-lyrics-close')));
    await tester.pump();
    await _settle(tester);
    expect(card, findsNothing);
    expect(tester.getSize(cover).width, closeTo(big.width, 0.5));
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('wide breakpoint keeps the open cover at least 200 wide', (
    tester,
  ) async {
    final player = await _player();
    Future<Lyrics?> loader(String path) async =>
        parseLyrics('[00:00.00]Zeile A\n')!;
    const size = Size(1060, 900);
    await _pumpLocal(tester, player, loader: loader, size: size);
    final cover = find.byKey(_coverKey);
    final big = tester.getSize(cover);

    await tester.tap(find.byKey(const Key('now-playing-lyrics')));
    await tester.pump();
    await _settle(tester);
    expect(tester.takeException(), isNull);
    final card = find.byKey(_inlineLyricsKey);
    expect(card, findsOneWidget);
    expect(tester.getSize(cover).width, closeTo(200, 0.5));
    expect(tester.getSize(cover).width, lessThan(big.width));
    final coverRect = tester.getRect(cover);
    final cardRect = tester.getRect(card);
    expect(cardRect.top - coverRect.bottom, lessThanOrEqualTo(20));
    expect(cardRect.height, lessThan(150));

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('wrapped lyric lines keep the cover and lyrics in place', (
    tester,
  ) async {
    final engine = FakePlaybackEngine();
    final player = await _player(engine);
    final lyrics = parseLyrics(
      '[00:00.00]Kurz\n'
      '[00:05.00]This is a very long lyric line that certainly wraps onto a '
      'second row of text\n',
    )!;
    Future<Lyrics?> loader(String path) async => lyrics;
    await _pumpLocal(tester, player, loader: loader);
    final cover = find.byKey(_coverKey);
    final card = find.byKey(_inlineLyricsKey);
    await tester.tap(find.byKey(const Key('now-playing-lyrics')));
    await tester.pump();
    await _settle(tester);
    expect(tester.takeException(), isNull);
    final coverTop = tester.getRect(cover).top;
    final cardTop = tester.getRect(card).top;

    engine.emitPosition(const Duration(seconds: 6));
    await tester.pump();
    await _settle(tester);
    expect(tester.takeException(), isNull);
    expect(
      find.descendant(
        of: card,
        matching: find.textContaining('very long lyric line'),
      ),
      findsOneWidget,
    );
    expect(tester.getRect(cover).top, closeTo(coverTop, 0.1));
    expect(tester.getRect(card).top, closeTo(cardTop, 0.1));

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('medium width centers a capped inline lyrics area', (
    tester,
  ) async {
    final player = await _player();
    Future<Lyrics?> loader(String path) async =>
        parseLyrics('[00:00.00]Zeile A\n')!;
    const size = Size(900, 900);
    await _pumpLocal(tester, player, loader: loader, size: size);
    final cover = find.byKey(_coverKey);
    final big = tester.getSize(cover);

    final button = find.byKey(const Key('now-playing-lyrics'));
    await tester.ensureVisible(button);
    await tester.pump();
    await tester.tap(button);
    await tester.pump();
    await _settle(tester);
    expect(tester.takeException(), isNull);
    final card = find.byKey(_inlineLyricsKey);
    expect(card, findsOneWidget);
    final cardRect = tester.getRect(card);
    expect(cardRect.width, lessThanOrEqualTo(620.1));
    expect(cardRect.left, greaterThanOrEqualTo(0));
    expect(cardRect.right, lessThanOrEqualTo(size.width));
    expect((cardRect.center.dx - size.width / 2).abs(), lessThan(0.5));
    expect(tester.getSize(cover).width, closeTo(190, 0.5));
    expect(tester.getSize(cover).width, lessThan(big.width));
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'system reduce motion skips the inline open and close animation',
    (tester) async {
      final player = await _player();
      Future<Lyrics?> loader(String path) async =>
          parseLyrics('[00:00.00]Zeile A\n')!;
      await _pumpLocal(
        tester,
        player,
        loader: loader,
        reduceSystemMotion: true,
      );
      final cover = find.byKey(_coverKey);
      final card = find.byKey(_inlineLyricsKey);
      final big = tester.getSize(cover);

      await tester.tap(find.byKey(const Key('now-playing-lyrics')));
      await tester.pump();
      await tester.pump();
      expect(card, findsOneWidget);
      expect(tester.getSize(cover).width, lessThan(big.width * 0.5));

      await tester.tap(find.byKey(const Key('now-playing-lyrics-close')));
      await tester.pump();
      await tester.pump();
      expect(card, findsNothing);
      expect(tester.getSize(cover).width, closeTo(big.width, 0.1));
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('inline lyrics follow a track change and show plain lyrics', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final player = PlayerController(FakePlaybackEngine());
    addTearDown(player.dispose);
    await player.ready;
    await player.playTracks(<Track>[_track('Alpha'), _track('Beta')]);
    Future<Lyrics?> loader(String path) async {
      if (path.endsWith('alpha.mp3')) {
        return parseLyrics('[00:00.00]Alpha Zeile\n');
      }
      return parseLyrics('Beta Zeile eins\nBeta Zeile zwei\n');
    }

    await _pumpLocal(tester, player, loader: loader);
    final cover = find.byKey(_coverKey);
    final card = find.byKey(_inlineLyricsKey);
    final big = tester.getSize(cover);
    await tester.tap(find.byKey(const Key('now-playing-lyrics')));
    await tester.pump();
    await _settle(tester);
    expect(
      find.descendant(of: card, matching: find.text('Alpha Zeile')),
      findsOneWidget,
    );

    await player.next();
    await tester.pump();
    await _settle(tester);
    expect(tester.takeException(), isNull);
    expect(card, findsOneWidget);
    expect(
      find.descendant(of: card, matching: find.text('Alpha Zeile')),
      findsNothing,
    );
    expect(
      find.descendant(of: card, matching: find.text('Beta Zeile eins')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: card, matching: find.text('Beta Zeile zwei')),
      findsOneWidget,
    );
    expect(tester.getSize(cover).width, lessThan(big.width * 0.5));

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('round cover keeps turning while inline lyrics are open', (
    tester,
  ) async {
    AppLook.coverShape = CoverShape.circle;
    final player = await _player();
    Future<Lyrics?> loader(String path) async =>
        parseLyrics('[00:00.00]Zeile A\n')!;
    await _pumpLocal(tester, player, loader: loader);

    final rotation = find.byKey(const Key('now-playing-cover-rotation'));
    final cover = find.byKey(_coverKey);
    expect(rotation, findsOneWidget);
    double turns() => tester.widget<RotationTransition>(rotation).turns.value;
    final before = turns();
    await tester.pump(const Duration(seconds: 1));
    expect(turns(), greaterThan(before));

    await tester.tap(find.byKey(const Key('now-playing-lyrics')));
    await tester.pump();
    await _settle(tester);
    expect(find.byKey(_inlineLyricsKey), findsOneWidget);
    expect(rotation, findsOneWidget);
    expect(tester.getSize(cover).width, greaterThan(200));
    expect(tester.getSize(cover).width, lessThan(280));
    final opened = turns();
    await tester.pump(const Duration(seconds: 2));
    expect(turns(), greaterThan(opened));
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'Spotify Now Playing shows inline lyrics from the online loader',
    (tester) async {
      const track = SpotifyTrack(
        id: 'track-1',
        uri: 'spotify:track:track-1',
        title: 'Song A',
        artists: <String>['Artist A'],
        album: 'Album A',
        duration: Duration(minutes: 3),
      );
      final spotify = _FakeSpotify(
        const SpotifyPlayback(
          isPlaying: true,
          track: track,
          progress: Duration(seconds: 5),
          duration: Duration(minutes: 3),
        ),
      );
      addTearDown(spotify.dispose);
      final lyrics = parseLyrics(
        '[00:00.00]Spotify Zeile A\n[00:10.00]Spotify Zeile B\n',
      )!;
      var onlineLoads = 0;
      Future<Lyrics?> onlineLoader(SpotifyTrack track) async {
        onlineLoads++;
        return lyrics;
      }

      const size = Size(1400, 900);
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MultiProvider(
          providers: <ChangeNotifierProvider<dynamic>>[
            ChangeNotifierProvider<SpotifyController>.value(value: spotify),
          ],
          child: MaterialApp(
            theme: buildAppTheme(),
            home: MediaQuery(
              data: const MediaQueryData(size: size),
              child: NowPlayingView(
                source: PlaybackSource.spotify,
                onlineLyricsLoader: onlineLoader,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('Song A'), findsOneWidget);
      final cover = find.byKey(_coverKey);
      final card = find.byKey(_inlineLyricsKey);
      final big = tester.getSize(cover);
      expect(onlineLoads, 0);

      await tester.tap(find.byKey(const Key('spotify-now-playing-lyrics')));
      await tester.pump();
      await _settle(tester);
      expect(tester.takeException(), isNull);
      expect(onlineLoads, 1);
      expect(card, findsOneWidget);
      expect(find.byType(Dialog), findsNothing);
      // At 5 seconds only the first line shows.
      expect(
        find.descendant(of: card, matching: find.text('Spotify Zeile A')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: card, matching: find.text('Spotify Zeile B')),
        findsNothing,
      );
      expect(tester.getSize(cover).width, lessThan(big.width * 0.5));

      // After the second timestamp only the second line shows.
      spotify.advanceTo(const Duration(seconds: 12));
      await tester.pump();
      await _settle(tester);
      expect(tester.takeException(), isNull);
      expect(
        find.descendant(of: card, matching: find.text('Spotify Zeile A')),
        findsNothing,
      );
      expect(
        find.descendant(of: card, matching: find.text('Spotify Zeile B')),
        findsOneWidget,
      );

      // Escape hides the inline lyrics and keeps the view open.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await _settle(tester);
      expect(card, findsNothing);
      expect(find.byType(NowPlayingView), findsOneWidget);
      expect(find.text('Song A'), findsOneWidget);
      expect(tester.getSize(cover).width, closeTo(big.width, 0.5));

      // The lyrics button toggles the inline card on and off as well.
      final button = find.byKey(const Key('spotify-now-playing-lyrics'));
      await tester.tap(button);
      await tester.pump();
      await _settle(tester);
      expect(card, findsOneWidget);
      await tester.tap(button);
      await tester.pump();
      await _settle(tester);
      expect(card, findsNothing);
      expect(find.byType(NowPlayingView), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );
}
