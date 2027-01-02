import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:mycadence/core/app_theme.dart';
import 'package:mycadence/core/l10n.dart';
import 'package:mycadence/models/app_settings.dart';
import 'package:mycadence/models/track.dart';
import 'package:mycadence/services/app_storage.dart';
import 'package:mycadence/services/error_log.dart';
import 'package:mycadence/services/youtube_service.dart';
import 'package:mycadence/state/lastfm_controller.dart';
import 'package:mycadence/state/library_controller.dart';
import 'package:mycadence/state/player_controller.dart';
import 'package:mycadence/state/settings_controller.dart';
import 'package:mycadence/state/youtube_controller.dart';
import 'package:mycadence/ui/settings_dialog.dart';
import 'package:mycadence/ui/widgets/controls.dart';
import 'package:mycadence/ui/widgets/youtube_helper_section.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/dialog_pump.dart';
import 'support/fake_playback_engine.dart';

Track _track(String title) {
  return Track(
    path: 'C:/music/${title.toLowerCase().replaceAll(' ', '_')}.mp3',
    title: title,
    artist: 'Artist',
    albumTag: 'Album',
    albumArtistTag: 'Artist',
    coverPath: null,
    duration: const Duration(minutes: 2),
    year: 2024,
    trackNumber: null,
    discNumber: null,
    genre: null,
    sizeBytes: 1024,
    modifiedAt: DateTime(2024, 1, 1),
    rootFolder: 'C:/music',
  );
}

Track _youtubeTrack(String id, String title) {
  return Track(
    path: 'youtube:$id',
    title: title,
    artist: 'Channel',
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

class _FailingYoutubeProvider implements YoutubeProvider {
  _FailingYoutubeProvider({this.exception});

  final YoutubeException? exception;
  bool manageHelper = false;
  bool failHelperInfo = false;
  bool failHelperUpdate = false;

  @override
  Future<List<Track>> search(String query) async {
    final failure = exception;
    if (failure != null) throw failure;
    throw StateError('offline');
  }

  @override
  Future<String> resolveAudioUrl(String videoId, {bool refresh = false}) async {
    return '';
  }

  @override
  Future<Track?> videoFromLink(String videoId) async => null;

  @override
  bool get canManageHelper => manageHelper;

  @override
  Future<YoutubeHelperInfo> helperInfo() async {
    if (failHelperInfo) throw StateError('helper info failed');
    return const YoutubeHelperInfo(ready: false);
  }

  @override
  Future<YoutubeHelperUpdate> updateHelper() async {
    if (failHelperUpdate) throw StateError('helper update failed');
    return const YoutubeHelperUpdate(ok: false, message: 'update failed');
  }

  @override
  void dispose() {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    L10n.language = AppLanguage.en;
    AppColors.apply(design: UiDesign.classic);
    AppLook.coverShape = CoverShape.rounded;
    AppLook.design = UiDesign.classic;
    AppLook.accentGlow = false;
    AppLook.textSize = TextSize.standard;
    AppLook.listSpacing = ListSpacing.comfortable;
    AppMotion.enabled = true;
    AppMotion.pace = 1.0;
    ErrorLog.instance = ErrorLog(
      clock: () => DateTime(2026, 12, 30, 10, 12, 3),
    );
  });

  group('ErrorLog', () {
    test('keeps the newest first and merges a repeated problem', () {
      var now = DateTime(2026, 12, 30, 10, 0, 1);
      final log = ErrorLog(clock: () => now);
      var notifications = 0;
      log.addListener(() => notifications++);

      log.add(ErrorLogCategory.audio, 'First problem', error: 'decode failed');
      expect(log.length, 1);
      expect(log.entries.single.message, 'First problem: decode failed');

      now = now.add(const Duration(seconds: 5));
      log.add(ErrorLogCategory.audio, 'First problem', error: 'decode failed');
      expect(log.length, 1);
      expect(log.entries.single.time, now);

      now = now.add(const Duration(seconds: 5));
      log.add(ErrorLogCategory.youtube, 'Second problem');
      expect(log.entries.map((entry) => entry.message), <String>[
        'Second problem',
        'First problem: decode failed',
      ]);
      expect(log.entries.first.category, ErrorLogCategory.youtube);
      expect(log.entries.last.category, ErrorLogCategory.audio);
      expect(notifications, 3);

      // The same problem again moves to the top with the new time instead of
      // adding a copy below another entry.
      now = now.add(const Duration(seconds: 5));
      log.add(ErrorLogCategory.audio, 'First problem', error: 'decode failed');
      expect(log.length, 2);
      expect(log.entries.map((entry) => entry.message), <String>[
        'First problem: decode failed',
        'Second problem',
      ]);
      expect(log.entries.first.time, now);
      expect(log.entries.last.category, ErrorLogCategory.youtube);
      expect(notifications, 4);

      // An error text equal to the message is not added twice.
      log.add(ErrorLogCategory.effects, 'Slow down', error: 'Slow down');
      expect(log.entries.first.message, 'Slow down');
      // A sentence ending is not followed by an extra colon.
      log.add(
        ErrorLogCategory.audio,
        'Could not play.',
        error: 'decode failed',
      );
      expect(log.entries.first.message, 'Could not play. decode failed');
    });

    test('cleans messages, drops empty ones and keeps the log small', () {
      final log = ErrorLog(clock: () => DateTime(2026, 12, 30, 10, 0));
      log.add(ErrorLogCategory.audio, '  line one\n\tline two  ');
      expect(log.entries.single.message, 'line one line two');

      log.add(ErrorLogCategory.audio, '   ');
      expect(log.length, 1);

      log.add(ErrorLogCategory.youtube, 'x' * 600);
      expect(log.entries.first.message.length, ErrorLog.maxMessageLength);
      expect(log.entries.first.message, endsWith('…'));

      for (var i = 0; i < ErrorLog.maxEntries + 20; i++) {
        log.add(ErrorLogCategory.audio, 'Problem $i');
      }
      expect(log.length, ErrorLog.maxEntries);
      expect(log.entries.first.message, 'Problem ${ErrorLog.maxEntries + 19}');
      expect(log.entries.last.message, 'Problem 20');
    });

    test('stores entries locally and clears them again', () async {
      final storage = AppStorage();
      final when = DateTime(2026, 12, 30, 10, 12, 3);
      final first = ErrorLog(storage: storage, clock: () => when);
      first.add(ErrorLogCategory.effects, 'Filter failed');
      first.add(ErrorLogCategory.youtube, 'Search failed');
      await pumpEventQueue();

      final stored = await storage.loadErrorLog();
      expect(stored.map((entry) => entry.message), <String>[
        'Filter failed',
        'Search failed',
      ]);
      expect(stored.first.category, ErrorLogCategory.effects);
      expect(stored.first.time, when);

      final restored = ErrorLog(storage: storage);
      await restored.initialize();
      expect(restored.entries.map((entry) => entry.message), <String>[
        'Search failed',
        'Filter failed',
      ]);

      await restored.clear();
      expect(restored.isEmpty, isTrue);
      expect(await storage.loadErrorLog(), isEmpty);
    });

    test('storage ignores broken log data', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'mycadence.errorLog.v1': 'not json',
      });
      expect(await AppStorage().loadErrorLog(), isEmpty);

      SharedPreferences.setMockInitialValues(<String, Object>{
        'mycadence.errorLog.v1': jsonEncode(<Object?>[
          <String, Object>{
            'time': '2026-12-30T10:12:03.000',
            'category': 'audio',
            'message': 'Kept',
          },
          <String, Object>{
            'time': 'not a date',
            'category': 'audio',
            'message': 'Broken time',
          },
          <String, Object>{
            'time': '2026-12-30T10:12:03.000',
            'category': 'unknown',
            'message': 'Broken category',
          },
          'text',
        ]),
      });
      final loaded = await AppStorage().loadErrorLog();
      expect(loaded.map((entry) => entry.message), <String>['Kept']);
    });

    test('exportText lists newest first with category and time', () {
      var now = DateTime(2026, 12, 30, 10, 12, 3);
      final log = ErrorLog(clock: () => now);
      log.add(ErrorLogCategory.audio, 'Could not play');
      now = now.add(const Duration(seconds: 2));
      log.add(ErrorLogCategory.youtube, 'Search failed');

      expect(
        log.exportText(),
        <String>[
          'MyCadence error log',
          '2026-12-30 10:12:05 · YouTube · Search failed',
          '2026-12-30 10:12:03 · Audio · Could not play',
        ].join('\n'),
      );

      L10n.language = AppLanguage.de;
      final effects = ErrorLog();
      effects.add(ErrorLogCategory.effects, 'Filter kaputt');
      expect(effects.entries.single.category.label, 'Effekte');
      expect(effects.exportText(), startsWith('MyCadence-Fehlerprotokoll'));
      expect(effects.exportText(), contains('· Effekte · Filter kaputt'));
    });
  });

  group('PlayerController error log', () {
    test('logs an audio problem with track and engine detail', () async {
      final engine = FakePlaybackEngine();
      final player = PlayerController(engine);
      addTearDown(player.dispose);
      await player.ready;

      await player.playTracks(<Track>[_track('Broken Song')]);
      engine.emitError('Failed to open file');
      await pumpEventQueue();

      final entry = ErrorLog.instance.entries.single;
      expect(entry.category, ErrorLogCategory.audio);
      expect(entry.message, contains('This track could not be played.'));
      expect(entry.message, contains('Failed to open file'));
      expect(entry.message, contains('Broken Song'));
      expect(entry.message, contains('C:/music/broken_song.mp3'));
    });

    test('logs nothing when playback works', () async {
      final engine = FakePlaybackEngine();
      final player = PlayerController(engine);
      addTearDown(player.dispose);
      await player.ready;

      await player.playTracks(<Track>[_track('Fine')]);
      await pumpEventQueue();
      expect(ErrorLog.instance.isEmpty, isTrue);
    });

    test('ignores engine errors without a loaded track', () async {
      final engine = FakePlaybackEngine();
      final player = PlayerController(engine);
      addTearDown(player.dispose);
      await player.ready;

      engine.emitError('Failed to open file');
      await pumpEventQueue();
      expect(player.takeError(), isNull);
      expect(ErrorLog.instance.isEmpty, isTrue);
    });

    test('logs a YouTube resolver problem once with its detail', () async {
      final engine = FakePlaybackEngine();
      final player = PlayerController(
        engine,
        youtubeResolver: (_, {bool refresh = false}) async =>
            throw const YoutubeException(
              'YouTube requires a sign-in.',
              detail: 'ERROR: Sign in to confirm you are not a bot',
            ),
      );
      addTearDown(player.dispose);
      await player.ready;

      await player.playTracks(<Track>[
        _youtubeTrack('vid12345678', 'Blocked Clip'),
      ]);

      final entry = ErrorLog.instance.entries.single;
      expect(entry.category, ErrorLogCategory.youtube);
      expect(entry.message, contains('YouTube requires a sign-in.'));
      expect(
        entry.message,
        contains('ERROR: Sign in to confirm you are not a bot'),
      );
      expect(entry.message, contains('Blocked Clip'));
      expect(entry.message, contains('youtube:vid12345678'));
      expect('YouTube requires a sign-in.'.allMatches(entry.message).length, 1);
    });

    test('an engine filter error does not fail or skip the track', () async {
      final engine = FakePlaybackEngine();
      final player = PlayerController(
        engine,
        autoSkipDelay: const Duration(milliseconds: 10),
      );
      addTearDown(player.dispose);
      await player.ready;
      await player.playTracks(<Track>[_track('First'), _track('Second')]);

      engine.emitError("Option af: aecho doesn't exist.");
      await Future<void>.delayed(const Duration(milliseconds: 40));

      expect(player.currentTrack?.title, 'First');
      expect(player.takeError(), isNull);
      expect(player.needsReload, isFalse);
      expect(ErrorLog.instance.entries, hasLength(1));
      final entry = ErrorLog.instance.entries.single;
      expect(entry.category, ErrorLogCategory.effects);
      expect(
        entry.message,
        contains('The audio effect filter could not be applied.'),
      );
      expect(entry.message, contains("Option af: aecho doesn't exist."));
      expect(entry.message, contains('First'));
    });

    test('logs failed effect and loudness changes with the cause', () async {
      final engine = FakePlaybackEngine()..failAudioFilter = true;
      final player = PlayerController(engine);
      addTearDown(player.dispose);
      await player.ready;
      await player.playTracks(<Track>[_track('Track')]);

      await player.setPitch(2);
      expect(
        ErrorLog.instance.entries.single.category,
        ErrorLogCategory.effects,
      );
      expect(
        ErrorLog.instance.entries.single.message,
        contains('The audio effect filter could not be applied.'),
      );
      expect(
        ErrorLog.instance.entries.single.message,
        contains('filter rejected'),
      );
      expect(ErrorLog.instance.entries.single.message, contains('Track'));

      engine.failAudioFilter = false;
      await player.setPitch(0);
      engine.failSpeed = true;
      await player.setTempo(0.8);
      expect(
        ErrorLog.instance.entries.first.category,
        ErrorLogCategory.effects,
      );
      expect(
        ErrorLog.instance.entries.first.message,
        contains('The playback speed could not be changed.'),
      );
      expect(
        ErrorLog.instance.entries.first.message,
        contains('speed rejected'),
      );

      engine.failNormalizeVolume = true;
      await player.setNormalizeVolume(true);
      expect(ErrorLog.instance.entries.first.category, ErrorLogCategory.audio);
      expect(
        ErrorLog.instance.entries.first.message,
        contains('Loudness matching could not be changed.'),
      );
      expect(
        ErrorLog.instance.entries.first.message,
        contains('normalize rejected'),
      );
    });
  });

  group('YoutubeController error log', () {
    test('logs a failed search with the query', () async {
      final controller = YoutubeController(
        provider: _FailingYoutubeProvider(
          exception: const YoutubeException('No connection to YouTube.'),
        ),
      );
      addTearDown(controller.dispose);

      await controller.search('lofi beats');

      final entry = ErrorLog.instance.entries.single;
      expect(entry.category, ErrorLogCategory.youtube);
      expect(entry.message, contains('YouTube search failed'));
      expect(entry.message, contains('No connection to YouTube.'));
      expect(entry.message, contains('lofi beats'));
    });

    test('logs the technical detail of a failed search', () async {
      final controller = YoutubeController(
        provider: _FailingYoutubeProvider(
          exception: const YoutubeException(
            'No connection to YouTube.',
            detail: 'ERROR: Unable to download webpage',
          ),
        ),
      );
      addTearDown(controller.dispose);

      await controller.search('lofi beats');

      final entry = ErrorLog.instance.entries.single;
      expect(entry.message, contains('ERROR: Unable to download webpage'));
      expect(entry.message, contains('lofi beats'));
    });

    test('logs an unexpected search error and an unreadable link', () async {
      final controller = YoutubeController(provider: _FailingYoutubeProvider());
      addTearDown(controller.dispose);

      await controller.search('lofi beats');
      expect(ErrorLog.instance.entries.first.message, contains('offline'));

      await controller.search('https://www.youtube.com/watch?v=dQw4w9WgXcQ');
      final linkEntry = ErrorLog.instance.entries.first;
      expect(linkEntry.category, ErrorLogCategory.youtube);
      expect(linkEntry.message, contains('YouTube link could not be read'));
      expect(linkEntry.message, contains('dQw4w9WgXcQ'));
    });
  });

  group('YouTube helper error log', () {
    Future<void> pumpHelper(
      WidgetTester tester,
      YoutubeController youtube,
    ) async {
      await tester.binding.setSurfaceSize(const Size(900, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));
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
    }

    testWidgets('logs a failed helper update only once', (tester) async {
      final provider = _FailingYoutubeProvider()
        ..manageHelper = true
        ..failHelperUpdate = true;
      final youtube = YoutubeController(provider: provider);
      addTearDown(youtube.dispose);
      await pumpHelper(tester, youtube);
      expect(tester.takeException(), isNull);

      await tester.tap(find.widgetWithText(PillButton, 'Update now'));
      await tester.pump();
      await tester.pump();
      await tester.pump();

      expect(tester.takeException(), isNull);
      final entry = ErrorLog.instance.entries.single;
      expect(entry.category, ErrorLogCategory.youtube);
      expect(
        entry.message,
        contains('The YouTube helper could not be updated'),
      );
      expect(entry.message, contains('helper update failed'));
      expect(
        'The YouTube helper could not be updated'
            .allMatches(entry.message)
            .length,
        1,
      );
    });

    testWidgets('logs when the helper status cannot be read', (tester) async {
      final provider = _FailingYoutubeProvider()
        ..manageHelper = true
        ..failHelperInfo = true;
      final youtube = YoutubeController(provider: provider);
      addTearDown(youtube.dispose);
      await pumpHelper(tester, youtube);

      expect(tester.takeException(), isNull);
      final entry = ErrorLog.instance.entries.single;
      expect(entry.category, ErrorLogCategory.youtube);
      expect(
        entry.message,
        contains('The YouTube helper status could not be read'),
      );
      expect(entry.message, contains('helper info failed'));
    });
  });

  group('Settings error log section', () {
    testWidgets('shows entries, copies the log and clears it', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1200, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final storage = AppStorage();
      final log = ErrorLog(
        storage: storage,
        clock: () => DateTime(2026, 12, 30, 10, 12, 3),
      );
      ErrorLog.instance = log;
      String? copiedText;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          final args = call.arguments;
          if (args is Map) copiedText = args['text']?.toString();
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );

      final settings = SettingsController(storage: storage);
      final library = LibraryController(autoFetchOnlineCovers: false);
      addTearDown(settings.dispose);
      addTearDown(library.dispose);

      await tester.pumpWidget(
        MultiProvider(
          providers: <ChangeNotifierProvider<dynamic>>[
            ChangeNotifierProvider<SettingsController>.value(value: settings),
            ChangeNotifierProvider<LibraryController>.value(value: library),
            ChangeNotifierProvider<LastfmController>(
              create: (_) => LastfmController(),
            ),
          ],
          child: MaterialApp(
            theme: buildAppTheme(),
            home: const Scaffold(body: SettingsDialog()),
          ),
        ),
      );
      await pumpDialogFrames(tester);

      final copyFinder = find.byKey(const ValueKey<String>('error-log-copy'));
      final clearFinder = find.byKey(const ValueKey<String>('error-log-clear'));
      await tester.ensureVisible(copyFinder);
      await pumpDialogFrames(tester);

      expect(find.text('Error log'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('error-log-empty')),
        findsOneWidget,
      );
      expect(find.text('No problems recorded.'), findsOneWidget);
      expect(tester.widget<PillButton>(copyFinder).onPressed, isNull);
      expect(tester.widget<PillButton>(clearFinder).onPressed, isNull);

      log.add(
        ErrorLogCategory.audio,
        'This track could not be played.',
        error: 'decode failed',
      );
      log.add(ErrorLogCategory.youtube, 'The YouTube video was not found');
      await pumpDialogFrames(tester);

      expect(
        find.byKey(const ValueKey<String>('error-log-empty')),
        findsNothing,
      );
      final panel = find.byKey(const ValueKey<String>('error-log-panel'));
      expect(
        find.descendant(of: panel, matching: find.text('Audio')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: panel, matching: find.text('YouTube')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: panel,
          matching: find.textContaining('decode failed'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: panel, matching: find.text('2026-12-30 10:12:03')),
        findsNWidgets(2),
      );
      expect(tester.widget<PillButton>(copyFinder).onPressed, isNotNull);
      expect(tester.takeException(), isNull);

      // The log entries make the section taller, so scroll to the button again.
      await tester.ensureVisible(copyFinder);
      await pumpDialogFrames(tester);
      await tester.tap(copyFinder);
      await pumpDialogFrames(tester);

      expect(copiedText, log.exportText());
      expect(copiedText, startsWith('MyCadence error log'));
      expect(
        copiedText,
        contains(
          '2026-12-30 10:12:03 · YouTube · The YouTube video was not found',
        ),
      );
      expect(
        copiedText,
        contains(
          '2026-12-30 10:12:03 · Audio · This track could not be played. decode failed',
        ),
      );
      expect(find.text('Error log copied to the clipboard.'), findsOneWidget);

      await tester.ensureVisible(clearFinder);
      await pumpDialogFrames(tester);
      await tester.tap(clearFinder);
      await pumpDialogFrames(tester);

      expect(log.isEmpty, isTrue);
      expect(
        find.byKey(const ValueKey<String>('error-log-empty')),
        findsOneWidget,
      );
      expect(find.text('Error log cleared.'), findsOneWidget);
      expect(await storage.loadErrorLog(), isEmpty);
      expect(tester.takeException(), isNull);
    });
  });
}
