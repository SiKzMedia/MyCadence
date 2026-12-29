import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:rille/core/app_theme.dart';
import 'package:rille/core/l10n.dart';
import 'package:rille/models/track.dart';
import 'package:rille/services/youtube_service.dart';
import 'package:rille/state/player_controller.dart';
import 'package:rille/state/youtube_controller.dart';
import 'package:rille/ui/screens/youtube_screen.dart';
import 'package:rille/ui/widgets/controls.dart';
import 'package:rille/ui/widgets/youtube_helper_section.dart';

import 'support/fake_playback_engine.dart';

Track _yt(String id, String title, {String artist = 'Kanal'}) {
  return Track(
    path: 'youtube:$id',
    title: title,
    artist: artist,
    albumTag: null,
    albumArtistTag: null,
    coverPath: null,
    duration: const Duration(minutes: 3),
    year: null,
    trackNumber: null,
    discNumber: null,
    genre: 'YouTube',
    sizeBytes: 0,
    modifiedAt: DateTime(2024, 1, 1),
    rootFolder: 'YouTube',
    youtubeId: id,
    imageUrl: 'https://i.ytimg.com/vi/$id/hqdefault.jpg',
  );
}

Map<String, dynamic> _renderer({
  required String id,
  String title = 'Ein Video',
  String owner = 'Ein Kanal',
  String? length = '3:45',
  bool live = false,
}) {
  return <String, dynamic>{
    'videoRenderer': <String, dynamic>{
      'videoId': id,
      'title': <String, dynamic>{
        'runs': <Map<String, dynamic>>[
          <String, dynamic>{'text': title},
        ],
      },
      'ownerText': <String, dynamic>{
        'runs': <Map<String, dynamic>>[
          <String, dynamic>{'text': owner},
        ],
      },
      if (live)
        'badges': <Map<String, dynamic>>[
          <String, dynamic>{
            'metadataBadgeRenderer': <String, dynamic>{
              'style': 'BADGE_STYLE_TYPE_LIVE_NOW',
              'label': 'LIVE',
            },
          },
        ],
      if (length != null) 'lengthText': <String, dynamic>{'simpleText': length},
      'trackingParams': 'abc',
    },
  };
}

String _page(List<Map<String, dynamic>> renderers) {
  final data = <String, dynamic>{
    'contents': <String, dynamic>{
      'twoColumnSearchResultsRenderer': <String, dynamic>{
        'primaryContents': <String, dynamic>{
          'sectionListRenderer': <String, dynamic>{
            'contents': <Map<String, dynamic>>[
              <String, dynamic>{
                'itemSectionRenderer': <String, dynamic>{'contents': renderers},
              },
            ],
          },
        },
      },
    },
  };
  return '<html><script>var ytInitialData = '
      '${jsonEncode(data)};</script></html>';
}

class _FakeYoutube implements YoutubeProvider {
  _FakeYoutube({this.results = const <Track>[], this.error});

  List<Track> results;
  String? error;
  final List<String> queries = <String>[];
  Completer<List<Track>>? pending;
  Track? linkTrack;
  String? linkError;
  bool linkReturnsNull = false;
  final List<String> linkIds = <String>[];
  Completer<Track?>? linkPending;
  bool manageHelper = false;
  YoutubeHelperInfo helperInfoValue = const YoutubeHelperInfo(ready: false);
  YoutubeHelperUpdate updateResult = const YoutubeHelperUpdate(
    ok: true,
    message: 'Der YouTube-Helfer ist aktuell (Version test).',
  );
  int helperInfoCalls = 0;
  int updateHelperCalls = 0;

  @override
  Future<List<Track>> search(String query) async {
    queries.add(query);
    if (pending != null) return pending!.future;
    if (error != null) throw YoutubeException(error!);
    return results;
  }

  @override
  Future<String> resolveAudioUrl(String videoId, {bool refresh = false}) async {
    if (error != null) throw YoutubeException(error!);
    return 'https://audio.example/$videoId';
  }

  @override
  Future<Track?> videoFromLink(String videoId) async {
    linkIds.add(videoId);
    if (linkPending != null) return linkPending!.future;
    if (linkError != null) throw YoutubeException(linkError!);
    if (linkReturnsNull) return null;
    return linkTrack ?? _yt(videoId, 'Link-Video');
  }

  @override
  bool get canManageHelper => manageHelper;

  @override
  Future<YoutubeHelperInfo> helperInfo() async {
    helperInfoCalls++;
    return helperInfoValue;
  }

  @override
  Future<YoutubeHelperUpdate> updateHelper() async {
    updateHelperCalls++;
    return updateResult;
  }

  @override
  void dispose() {}
}

void main() {
  group('parseYouTubeSearchHtml', () {
    test(
      'extracts playable videos and skips live, short and duplicate rows',
      () {
        final html = _page(<Map<String, dynamic>>[
          _renderer(
            id: 'aaa11111111',
            title: 'Nujabes - Feather (Official Video)',
            owner: 'Nujabes - Topic',
            length: '2:56',
          ),
          _renderer(
            id: 'aaa11111111',
            title: 'Nujabes - Feather (Official Video)',
            owner: 'Nujabes - Topic',
            length: '2:56',
          ),
          _renderer(
            id: 'live0000001',
            title: 'Radio Live',
            owner: 'Lofi Girl',
            live: true,
          ),
          _renderer(id: 'short000001', title: 'Ohne Dauer', length: null),
          _renderer(
            id: 'bbb22222222',
            title: 'Lange Nacht [Official Audio]',
            owner: 'Künstler XY',
            length: '1:02:03',
          ),
        ]);

        final tracks = parseYouTubeSearchHtml(html);

        expect(tracks, hasLength(2));
        final first = tracks.first;
        expect(first.youtubeId, 'aaa11111111');
        expect(first.path, 'youtube:aaa11111111');
        expect(first.title, 'Nujabes - Feather');
        expect(first.artist, 'Nujabes');
        expect(first.duration, const Duration(minutes: 2, seconds: 56));
        expect(first.isYouTube, isTrue);
        expect(first.isSingle, isTrue);
        expect(first.albumTag, isNull);
        expect(first.imageUrl, contains('aaa11111111'));
        expect(first.rootFolder, 'YouTube');

        final second = tracks.last;
        expect(second.title, 'Lange Nacht');
        expect(second.artist, 'Künstler XY');
        expect(
          second.duration,
          const Duration(hours: 1, minutes: 2, seconds: 3),
        );
      },
    );

    test('returns an empty list for pages without usable data', () {
      expect(parseYouTubeSearchHtml(''), isEmpty);
      expect(parseYouTubeSearchHtml('<html>kein Skript</html>'), isEmpty);
      expect(
        parseYouTubeSearchHtml('<script>var ytInitialData = {kaputt;</script>'),
        isEmpty,
      );
      expect(
        parseYouTubeSearchHtml(_page(const <Map<String, dynamic>>[])),
        isEmpty,
      );
    });

    test('accepts longBylineText and falls back to YouTube as artist', () {
      final html =
          '<script>var ytInitialData = {"a":{"videoRenderer":{"videoId":"ccc33333333",'
          '"title":{"simpleText":"Titel"},'
          '"longBylineText":{"runs":[{"text":"Kanalname"}]},'
          '"lengthText":{"simpleText":"4:05"}}}};</script>';
      final tracks = parseYouTubeSearchHtml(html);
      expect(tracks, hasLength(1));
      expect(tracks.single.artist, 'Kanalname');
      expect(tracks.single.title, 'Titel');

      final noOwner =
          '<script>var ytInitialData = {"a":{"videoRenderer":{"videoId":"ddd44444444",'
          '"title":{"runs":[{"text":"Nur Titel"}]},'
          '"lengthText":{"simpleText":"0:59"}}}};</script>';
      expect(parseYouTubeSearchHtml(noOwner).single.artist, 'YouTube');
    });
  });

  group('YoutubeController', () {
    test('search exposes loading, results, errors and retry', () async {
      final provider = _FakeYoutube(results: <Track>[_yt('a', 'Erster')]);
      final controller = YoutubeController(provider: provider);
      addTearDown(controller.dispose);

      final pending = controller.search('  nujabes  ');
      expect(controller.searching, isTrue);
      expect(controller.hasSearched, isTrue);
      expect(controller.query, 'nujabes');
      await pending;
      expect(controller.searching, isFalse);
      expect(controller.results.single.title, 'Erster');
      expect(provider.queries, <String>['nujabes']);

      provider.error = 'Keine Verbindung zu YouTube.';
      await controller.search('zweiter');
      expect(controller.error, 'Keine Verbindung zu YouTube.');
      expect(controller.results, isEmpty);

      provider.error = null;
      await controller.retry();
      expect(controller.error, isNull);
      expect(controller.results, hasLength(1));
      expect(provider.queries.last, 'zweiter');

      controller.clear();
      expect(controller.hasSearched, isFalse);
      expect(controller.results, isEmpty);
      expect(controller.query, isEmpty);
    });

    test('a slow older search cannot overwrite a newer one', () async {
      final provider = _FakeYoutube();
      final controller = YoutubeController(provider: provider);
      addTearDown(controller.dispose);

      final slow = Completer<List<Track>>();
      provider.pending = slow;
      final first = controller.search('alt');
      provider.pending = null;
      provider.results = <Track>[_yt('neu', 'Neu')];
      await controller.search('neu');
      expect(controller.results.single.title, 'Neu');

      slow.complete(<Track>[_yt('alt', 'Alt')]);
      await first;
      expect(controller.results.single.title, 'Neu');
      expect(controller.query, 'neu');
    });
  });

  testWidgets('YouTube page searches and plays a result in the player', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1100, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final provider = _FakeYoutube(
      results: <Track>[
        _yt('vid1', 'Erstes Lied', artist: 'Kanal Eins'),
        _yt('vid2', 'Zweites Lied', artist: 'Kanal Zwei'),
      ],
    );
    final youtube = YoutubeController(provider: provider);
    final engine = FakePlaybackEngine();
    final player = PlayerController(
      engine,
      youtubeResolver: provider.resolveAudioUrl,
    );
    addTearDown(youtube.dispose);
    addTearDown(player.dispose);
    await player.ready;

    await tester.pumpWidget(
      MultiProvider(
        providers: <ChangeNotifierProvider<dynamic>>[
          ChangeNotifierProvider<YoutubeController>.value(value: youtube),
          ChangeNotifierProvider<PlayerController>.value(value: player),
        ],
        child: MaterialApp(
          theme: buildAppTheme(),
          home: const Scaffold(body: YoutubeScreen()),
        ),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(
      find.text('What do you want to hear on YouTube?'),
      findsOneWidget,
    );
    expect(find.text('Lofi Beats'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'nujabes feather');
    await tester.tap(find.widgetWithText(PillButton, 'Search'));
    await tester.pump();
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(provider.queries, <String>['nujabes feather']);
    expect(find.text('Results'), findsOneWidget);
    expect(find.text('Erstes Lied'), findsOneWidget);
    expect(find.text('Kanal Eins'), findsOneWidget);
    expect(find.text('Zweites Lied'), findsOneWidget);

    await tester.tap(find.text('Erstes Lied'));
    await tester.pump();
    await tester.pump();
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(player.currentTrack?.youtubeId, 'vid1');
    expect(player.queue.map((t) => t.youtubeId), <String>['vid1', 'vid2']);
    expect(player.playing, isTrue);
    expect(engine.openedUrls, hasLength(1));
    expect(engine.openedUrls.single.url, 'https://audio.example/vid1');
    expect(engine.openedUrls.single.play, isTrue);
    expect(find.text('Playing in Rille'), findsOneWidget);
  });

  testWidgets('YouTube page adds results to the top of the queue', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1100, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final provider = _FakeYoutube(
      results: <Track>[
        _yt('vid1', 'Erstes Lied', artist: 'Kanal Eins'),
        _yt('vid2', 'Zweites Lied', artist: 'Kanal Zwei'),
        _yt('vid3', 'Drittes Lied', artist: 'Kanal Drei'),
      ],
    );
    final youtube = YoutubeController(provider: provider);
    final player = PlayerController(
      FakePlaybackEngine(),
      youtubeResolver: provider.resolveAudioUrl,
    );
    addTearDown(youtube.dispose);
    addTearDown(player.dispose);
    await player.ready;
    await player.playTracks(<Track>[_yt('start', 'Läuft schon')]);

    await tester.pumpWidget(
      MultiProvider(
        providers: <ChangeNotifierProvider<dynamic>>[
          ChangeNotifierProvider<YoutubeController>.value(value: youtube),
          ChangeNotifierProvider<PlayerController>.value(value: player),
        ],
        child: MaterialApp(
          theme: buildAppTheme(),
          home: const Scaffold(body: YoutubeScreen()),
        ),
      ),
    );
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'lieder');
    await tester.tap(find.widgetWithText(PillButton, 'Search'));
    await tester.pump();
    await tester.pump();

    final addButtons = find.byTooltip('Add to queue');
    expect(addButtons, findsNWidgets(3));

    await tester.tap(addButtons.at(1));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
    expect(player.currentTrack?.title, 'Läuft schon');
    expect(player.upNext.map((t) => t.title), <String>['Zweites Lied']);
    expect(
      find.text('“Zweites Lied” is now in the queue.'),
      findsOneWidget,
    );

    await tester.tap(addButtons.first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
    expect(player.upNext.map((t) => t.title), <String>[
      'Erstes Lied',
      'Zweites Lied',
    ]);

    // Let the snackbar time out so no timer stays pending.
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
  });

  testWidgets('YouTube page shows the search error and retries', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1100, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final provider = _FakeYoutube(error: 'Keine Verbindung zu YouTube.');
    final youtube = YoutubeController(provider: provider);
    final player = PlayerController(FakePlaybackEngine());
    addTearDown(youtube.dispose);
    addTearDown(player.dispose);
    await player.ready;

    await tester.pumpWidget(
      MultiProvider(
        providers: <ChangeNotifierProvider<dynamic>>[
          ChangeNotifierProvider<YoutubeController>.value(value: youtube),
          ChangeNotifierProvider<PlayerController>.value(value: player),
        ],
        child: MaterialApp(
          theme: buildAppTheme(),
          home: const Scaffold(body: YoutubeScreen()),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), 'test');
    await tester.tap(find.widgetWithText(PillButton, 'Search'));
    await tester.pump();
    await tester.pump();

    expect(find.text('Search not possible'), findsOneWidget);
    expect(find.text('Keine Verbindung zu YouTube.'), findsOneWidget);

    provider.error = null;
    provider.results = <Track>[_yt('vid9', 'Wieder da')];
    await tester.tap(find.text('Try again'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Wieder da'), findsOneWidget);
    expect(find.text('Search not possible'), findsNothing);
  });

  group('parseYouTubeVideoId', () {
    test('reads ids from watch, short, shorts and subdomain links', () {
      expect(
        parseYouTubeVideoId('https://www.youtube.com/watch?v=dQw4w9WgXcQ'),
        'dQw4w9WgXcQ',
      );
      expect(
        parseYouTubeVideoId(
          'https://www.youtube.com/watch?v=dQw4w9WgXcQ&list=PL123&t=42s',
        ),
        'dQw4w9WgXcQ',
      );
      expect(
        parseYouTubeVideoId('https://youtu.be/dQw4w9WgXcQ?si=abc'),
        'dQw4w9WgXcQ',
      );
      expect(
        parseYouTubeVideoId('https://www.youtube.com/shorts/9bZkp7q19f0'),
        '9bZkp7q19f0',
      );
      expect(
        parseYouTubeVideoId('music.youtube.com/watch?v=dQw4w9WgXcQ'),
        'dQw4w9WgXcQ',
      );
      expect(
        parseYouTubeVideoId('https://m.youtube.com/watch?v=kJQP7kiw5Fk'),
        'kJQP7kiw5Fk',
      );
      expect(
        parseYouTubeVideoId('https://www.youtube.com/embed/aqz-KE-bpKQ'),
        'aqz-KE-bpKQ',
      );
      expect(parseYouTubeVideoId('dQw4w9WgXcQ'), 'dQw4w9WgXcQ');
      expect(
        parseYouTubeVideoId('  https://youtu.be/dQw4w9WgXcQ  '),
        'dQw4w9WgXcQ',
      );
    });

    test('keeps normal search terms and foreign links as null', () {
      expect(parseYouTubeVideoId(''), isNull);
      expect(parseYouTubeVideoId('lofi beats'), isNull);
      expect(parseYouTubeVideoId('Weihnachten'), isNull);
      expect(parseYouTubeVideoId('https://vimeo.com/123456'), isNull);
      expect(
        parseYouTubeVideoId('https://www.youtube.com/watch?v=short'),
        isNull,
      );
      expect(
        parseYouTubeVideoId(
          'https://www.youtube.com/results?search_query=lofi',
        ),
        isNull,
      );
      expect(parseYouTubeVideoId('https://www.youtube.com/watch'), isNull);
    });
  });

  group('parseYouTubeOEmbed', () {
    test('builds a playable track from an oEmbed answer', () {
      final track = parseYouTubeOEmbed(
        'dQw4w9WgXcQ',
        jsonEncode(<String, dynamic>{
          'title': 'Rick Astley - Never Gonna Give You Up (Official Video)',
          'author_name': 'Rick Astley - Topic',
          'thumbnail_url': 'https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg',
        }),
      );
      expect(track, isNotNull);
      expect(track!.youtubeId, 'dQw4w9WgXcQ');
      expect(track.path, 'youtube:dQw4w9WgXcQ');
      expect(track.title, 'Rick Astley - Never Gonna Give You Up');
      expect(track.artist, 'Rick Astley');
      expect(track.imageUrl, contains('dQw4w9WgXcQ'));
      expect(track.duration, Duration.zero);
      expect(track.genre, 'YouTube');
    });

    test('falls back to YouTube defaults and rejects broken JSON', () {
      final bare = parseYouTubeOEmbed('dQw4w9WgXcQ', '{}');
      expect(bare, isNotNull);
      expect(bare!.title, 'YouTube video');
      expect(bare.artist, 'YouTube');
      expect(bare.imageUrl, 'https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg');
      expect(parseYouTubeOEmbed('dQw4w9WgXcQ', 'kein json'), isNull);
      expect(parseYouTubeOEmbed('dQw4w9WgXcQ', '[]'), isNull);
    });
  });

  group('YouTube links', () {
    test('controller loads a pasted link without searching', () async {
      final provider = _FakeYoutube();
      provider.linkTrack = _yt(
        'dQw4w9WgXcQ',
        'Verlinktes Lied',
        artist: 'Kanal',
      );
      final controller = YoutubeController(provider: provider);
      addTearDown(controller.dispose);

      final pending = controller.search('https://youtu.be/dQw4w9WgXcQ?t=12');
      expect(controller.searching, isTrue);
      expect(controller.isLink, isTrue);
      await pending;

      expect(controller.searching, isFalse);
      expect(controller.error, isNull);
      expect(controller.results.single.title, 'Verlinktes Lied');
      expect(provider.linkIds, <String>['dQw4w9WgXcQ']);
      expect(provider.queries, isEmpty);
    });

    test('controller reports unreadable and blocked links', () async {
      final provider = _FakeYoutube()..linkReturnsNull = true;
      final controller = YoutubeController(provider: provider);
      addTearDown(controller.dispose);

      await controller.search('https://www.youtube.com/watch?v=dQw4w9WgXcQ');
      expect(controller.error, 'Rille could not read this YouTube link.');
      expect(controller.results, isEmpty);
      expect(controller.searching, isFalse);

      provider.linkReturnsNull = false;
      provider.linkError = 'Dieses YouTube-Video ist nicht abspielbar.';
      await controller.search('https://youtu.be/dQw4w9WgXcQ');
      expect(controller.error, 'Dieses YouTube-Video ist nicht abspielbar.');
      expect(controller.results, isEmpty);
    });

    test('a slow link lookup cannot overwrite a newer search', () async {
      final provider = _FakeYoutube();
      final slow = Completer<Track?>();
      provider.linkPending = slow;
      final controller = YoutubeController(provider: provider);
      addTearDown(controller.dispose);

      final first = controller.search('https://youtu.be/dQw4w9WgXcQ');
      provider.linkPending = null;
      provider.results = <Track>[_yt('neu', 'Neu')];
      await controller.search('neu');
      expect(controller.isLink, isFalse);
      expect(controller.results.single.title, 'Neu');

      slow.complete(_yt('dQw4w9WgXcQ', 'Alt'));
      await first;
      expect(controller.results.single.title, 'Neu');
      expect(controller.query, 'neu');
    });

    testWidgets('YouTube page opens a pasted link directly', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1100, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final provider = _FakeYoutube()
        ..linkTrack = _yt('dQw4w9WgXcQ', 'Verlinktes Lied', artist: 'Kanal');
      final youtube = YoutubeController(provider: provider);
      final player = PlayerController(
        FakePlaybackEngine(),
        youtubeResolver: provider.resolveAudioUrl,
      );
      addTearDown(youtube.dispose);
      addTearDown(player.dispose);
      await player.ready;

      await tester.pumpWidget(
        MultiProvider(
          providers: <ChangeNotifierProvider<dynamic>>[
            ChangeNotifierProvider<YoutubeController>.value(value: youtube),
            ChangeNotifierProvider<PlayerController>.value(value: player),
          ],
          child: MaterialApp(
            theme: buildAppTheme(),
            home: const Scaffold(body: YoutubeScreen()),
          ),
        ),
      );
      await tester.pump();

      await tester.enterText(
        find.byType(TextField),
        'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
      );
      await tester.tap(find.widgetWithText(PillButton, 'Search'));
      await tester.pump();
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(provider.linkIds, <String>['dQw4w9WgXcQ']);
      expect(provider.queries, isEmpty);
      expect(find.text('Video from your link'), findsOneWidget);
      expect(find.text('Verlinktes Lied'), findsOneWidget);

      await tester.tap(find.text('Verlinktes Lied'));
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(player.currentTrack?.youtubeId, 'dQw4w9WgXcQ');
    });
  });

  group('YoutubeHelperSection', () {
    testWidgets('shows the helper version and updates it', (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final provider = _FakeYoutube()
        ..manageHelper = true
        ..helperInfoValue = YoutubeHelperInfo(
          ready: true,
          version: '2026.12.21',
          lastChecked: DateTime(2026, 12, 28),
        )
        ..updateResult = const YoutubeHelperUpdate(
          ok: true,
          message: 'The YouTube helper is up to date (version 2026.12.22).',
        );
      final youtube = YoutubeController(provider: provider);
      addTearDown(youtube.dispose);

      await tester.pumpWidget(
        MultiProvider(
          providers: <ChangeNotifierProvider<dynamic>>[
            ChangeNotifierProvider<YoutubeController>.value(value: youtube),
          ],
          child: MaterialApp(
            theme: buildAppTheme(),
            home: const Scaffold(
              body: SingleChildScrollView(child: YoutubeHelperSection()),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(
        find.textContaining('Helper ready · version 2026.12.21'),
        findsOneWidget,
      );
      expect(
        find.textContaining('last checked on 12/28/2026'),
        findsOneWidget,
      );

      provider.helperInfoValue = YoutubeHelperInfo(
        ready: true,
        version: '2026.12.22',
        lastChecked: DateTime(2026, 12, 28),
      );
      await tester.tap(find.widgetWithText(PillButton, 'Update now'));
      await tester.pump();
      await tester.pump();
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(provider.updateHelperCalls, 1);
      expect(provider.helperInfoCalls, greaterThanOrEqualTo(2));
      expect(
        find.text('The YouTube helper is up to date (version 2026.12.22).'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Helper ready · version 2026.12.22'),
        findsOneWidget,
      );
    });

    testWidgets('explains the first download when the helper is missing', (
      tester,
    ) async {
      final provider = _FakeYoutube()
        ..manageHelper = true
        ..helperInfoValue = const YoutubeHelperInfo(ready: false);
      final youtube = YoutubeController(provider: provider);
      addTearDown(youtube.dispose);

      await tester.pumpWidget(
        MultiProvider(
          providers: <ChangeNotifierProvider<dynamic>>[
            ChangeNotifierProvider<YoutubeController>.value(value: youtube),
          ],
          child: MaterialApp(
            theme: buildAppTheme(),
            home: const Scaffold(
              body: SingleChildScrollView(child: YoutubeHelperSection()),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(
        find.text('The helper is loaded on the first play.'),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(PillButton, 'Update now'),
        findsOneWidget,
      );
    });

    testWidgets('shows the helper status in German after switching', (
      tester,
    ) async {
      L10n.language = AppLanguage.de;
      addTearDown(() => L10n.language = AppLanguage.en);
      final provider = _FakeYoutube()
        ..manageHelper = true
        ..helperInfoValue = YoutubeHelperInfo(
          ready: true,
          version: '2026.12.21',
          lastChecked: DateTime(2026, 12, 28),
        );
      final youtube = YoutubeController(provider: provider);
      addTearDown(youtube.dispose);

      await tester.pumpWidget(
        MultiProvider(
          providers: <ChangeNotifierProvider<dynamic>>[
            ChangeNotifierProvider<YoutubeController>.value(value: youtube),
          ],
          child: MaterialApp(
            theme: buildAppTheme(),
            home: const Scaffold(
              body: SingleChildScrollView(child: YoutubeHelperSection()),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(
        find.textContaining('Helfer bereit · Version 2026.12.21'),
        findsOneWidget,
      );
      expect(
        find.textContaining('zuletzt geprüft am 28.12.2026'),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(PillButton, 'Jetzt aktualisieren'),
        findsOneWidget,
      );
    });

    testWidgets('hides the update button when the helper cannot be managed', (
      tester,
    ) async {
      final provider = _FakeYoutube();
      final youtube = YoutubeController(provider: provider);
      addTearDown(youtube.dispose);

      await tester.pumpWidget(
        MultiProvider(
          providers: <ChangeNotifierProvider<dynamic>>[
            ChangeNotifierProvider<YoutubeController>.value(value: youtube),
          ],
          child: MaterialApp(
            theme: buildAppTheme(),
            home: const Scaffold(
              body: SingleChildScrollView(child: YoutubeHelperSection()),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(find.text('YouTube'), findsOneWidget);
      expect(find.text('Update now'), findsNothing);
      expect(provider.helperInfoCalls, 0);
    });

    testWidgets('renders the explanation without a YouTube controller', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: const Scaffold(
            body: SingleChildScrollView(child: YoutubeHelperSection()),
          ),
        ),
      );
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(find.textContaining('yt-dlp'), findsOneWidget);
      expect(find.text('Update now'), findsNothing);
    });
  });

  test('helper day stamp uses ISO-like local dates', () {
    expect(helperDayStamp(DateTime(2026, 1, 5)), '2026-01-05');
    expect(helperDayStamp(DateTime(2026, 12, 28)), '2026-12-28');
  });
}
