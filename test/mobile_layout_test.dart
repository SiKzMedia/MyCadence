import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:mycadence/app.dart';
import 'package:mycadence/core/app_theme.dart';
import 'package:mycadence/models/app_settings.dart';
import 'package:mycadence/models/track.dart';
import 'package:mycadence/services/app_storage.dart';
import 'package:mycadence/services/cover_lookup_service.dart';
import 'package:mycadence/services/library_scanner.dart';
import 'package:mycadence/state/library_controller.dart';
import 'package:mycadence/state/navigation_controller.dart';
import 'package:mycadence/state/player_controller.dart';
import 'package:mycadence/state/playlist_controller.dart';
import 'package:mycadence/state/settings_controller.dart';
import 'package:mycadence/ui/widgets/sidebar.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_playback_engine.dart';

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

class _NoCoverLookup extends CoverLookupService {
  @override
  Future<Uint8List?> lookup({
    required String artist,
    String? albumTitle,
    required String trackTitle,
  }) async {
    return null;
  }
}

Future<void> _settleUi(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 90));
  }
}

/// Fails the test when a frame overflowed or threw.
void _expectClean(WidgetTester tester, [String? reason]) {
  expect(tester.takeException(), isNull, reason: reason);
}

void main() {
  testWidgets(
    'phone width uses a drawer and opens every page without overflow',
    (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      // File access and the library scan run outside the fake async zone.
      late final Directory temp;
      late final LibraryController library;
      late final SettingsController settings;
      late final PlaylistController playlists;
      late final PlayerController player;
      await tester.runAsync(() async {
        temp = await Directory.systemTemp.createTemp('mycadence_phone_test_');

        Track track(String title, String artist, String? album, int number) {
          return Track(
            path: p.join(temp.path, '$title.mp3'),
            title: title,
            artist: artist,
            albumTag: album,
            albumArtistTag: album == null ? null : artist,
            coverPath: null,
            duration: const Duration(minutes: 3),
            year: 2024,
            trackNumber: number,
            discNumber: 1,
            genre: 'Pop',
            sizeBytes: 1024,
            modifiedAt: DateTime(2024, 1, 1),
            rootFolder: temp.path,
          );
        }

        final tracks = <Track>[
          track('Song Eins', 'Ada', 'Album Eins', 1),
          track('Song Zwei', 'Ada', 'Album Eins', 2),
          track('Song Drei', 'Bora', null, 1),
        ];
        final storage = AppStorage(supportDirectory: () async => temp);
        await storage.saveFolders(<String>[temp.path]);
        library = LibraryController(
          storage: storage,
          scanner: _FakeScanner(tracks),
          coverLookup: _NoCoverLookup(),
          autoFetchOnlineCovers: false,
          autoWatch: false,
        );
        addTearDown(library.dispose);
        await library.initialize();
        // MyCadenceApp hands settings and playlists to providers that dispose them.
        settings = SettingsController(storage: storage);
        await settings.initialize();
        playlists = PlaylistController(storage: storage);
        await playlists.initialize();
        player = PlayerController(FakePlaybackEngine());
        await player.ready;
        addTearDown(player.dispose);
      });
      addTearDown(() async {
        if (await temp.exists()) await temp.delete(recursive: true);
      });
      final navigation = NavigationController();

      await tester.pumpWidget(
        MyCadenceApp(
          library: library,
          player: player,
          settings: settings,
          playlists: playlists,
          navigation: navigation,
        ),
      );
      await _settleUi(tester);
      _expectClean(tester);

      // Phone layout: no permanent sidebar, the menu button opens it as drawer.
      expect(find.byType(Sidebar), findsNothing);
      expect(find.byTooltip('Open menu'), findsOneWidget);

      await tester.tap(find.byTooltip('Open menu'));
      await _settleUi(tester);
      _expectClean(tester);
      expect(find.byType(Sidebar), findsOneWidget);

      final drawer = find.byType(Sidebar);
      await tester.tap(
        find.descendant(of: drawer, matching: find.text('Albums')),
      );
      await _settleUi(tester);
      _expectClean(tester);
      expect(navigation.current.section, AppSection.albums);
      expect(find.byType(Sidebar), findsNothing);

      // System back closes an open drawer first, then walks the app history.
      expect(navigation.canGoBack, isTrue);
      await tester.tap(find.byTooltip('Open menu'));
      await _settleUi(tester);
      expect(find.byType(Sidebar), findsOneWidget);
      await tester.binding.handlePopRoute();
      await _settleUi(tester);
      _expectClean(tester, 'back closes drawer');
      expect(find.byType(Sidebar), findsNothing);
      expect(navigation.current.section, AppSection.albums);
      await tester.binding.handlePopRoute();
      await _settleUi(tester);
      _expectClean(tester, 'back walks history');
      expect(navigation.current.section, AppSection.home);
      expect(navigation.canGoBack, isFalse);
      // Without history, back closes the drawer instead of leaving the app.
      await tester.tap(find.byTooltip('Open menu'));
      await _settleUi(tester);
      expect(find.byType(Sidebar), findsOneWidget);
      await tester.binding.handlePopRoute();
      await _settleUi(tester);
      _expectClean(tester, 'back closes drawer on home');
      expect(find.byType(Sidebar), findsNothing);
      expect(navigation.current.section, AppSection.home);

      for (final section in <AppSection>[
        AppSection.artists,
        AppSection.songs,
        AppSection.discover,
        AppSection.favorites,
        AppSection.playlists,
        AppSection.youtube,
        AppSection.spotify,
        AppSection.home,
      ]) {
        navigation.openSection(section);
        await _settleUi(tester);
        _expectClean(tester, 'section $section');
      }

      navigation.openAlbum(library.albums.first.id);
      await _settleUi(tester);
      _expectClean(tester, 'album detail');

      navigation.openArtist('Ada');
      await _settleUi(tester);
      _expectClean(tester, 'artist detail');

      navigation.openSection(AppSection.home);
      await _settleUi(tester);
      await player.playTracks(library.tracks, startIndex: 0);
      await _settleUi(tester);
      _expectClean(tester, 'playing');

      await tester.tap(find.byTooltip('Open queue'));
      await _settleUi(tester);
      _expectClean(tester, 'queue panel');
      expect(find.text('Queue'), findsOneWidget);
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await _settleUi(tester);

      await tester.tap(find.byTooltip('Open now playing'));
      await _settleUi(tester);
      _expectClean(tester, 'now playing');
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await _settleUi(tester);

      await tester.tap(find.byTooltip('Settings'));
      await _settleUi(tester);
      _expectClean(tester, 'settings');
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await _settleUi(tester);

      // Landscape phone: the same drawer layout, still no overflow.
      await tester.binding.setSurfaceSize(const Size(844, 390));
      await _settleUi(tester);
      _expectClean(tester, 'landscape home');
      expect(find.byType(Sidebar), findsNothing);
      expect(find.byTooltip('Open menu'), findsOneWidget);
      for (final section in <AppSection>[
        AppSection.songs,
        AppSection.discover,
        AppSection.albums,
        AppSection.home,
      ]) {
        navigation.openSection(section);
        await _settleUi(tester);
        _expectClean(tester, 'landscape $section');
      }
      await tester.tap(find.byTooltip('Open now playing'));
      await _settleUi(tester);
      _expectClean(tester, 'landscape now playing');
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await _settleUi(tester);

      // Large system font on a normal phone screen.
      await tester.binding.setSurfaceSize(const Size(390, 844));
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await _settleUi(tester);
      _expectClean(tester, 'large font home');
      for (final section in <AppSection>[
        AppSection.songs,
        AppSection.discover,
        AppSection.home,
      ]) {
        navigation.openSection(section);
        await _settleUi(tester);
        _expectClean(tester, 'large font $section');
      }
      await tester.tap(find.byTooltip('Settings'));
      await _settleUi(tester);
      _expectClean(tester, 'large font settings');
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await _settleUi(tester);

      // Unmount so the shell's periodic timers are cancelled before the end.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );

  testWidgets('minimal design works on the phone layout with large text', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    addTearDown(() {
      AppColors.apply(design: UiDesign.classic);
      AppLook.design = UiDesign.classic;
      AppLook.accentGlow = false;
      AppLook.textSize = TextSize.standard;
      AppLook.listSpacing = ListSpacing.comfortable;
    });
    late final Directory temp;
    late final LibraryController library;
    late final SettingsController settings;
    late final PlaylistController playlists;
    late final PlayerController player;
    await tester.runAsync(() async {
      temp = await Directory.systemTemp.createTemp(
        'mycadence_minimal_phone_test_',
      );
      final track = Track(
        path: p.join(temp.path, 'Rund.mp3'),
        title: 'Rund',
        artist: 'Ada',
        albumTag: 'Flach',
        albumArtistTag: 'Ada',
        coverPath: null,
        duration: const Duration(minutes: 3),
        year: 2024,
        trackNumber: 1,
        discNumber: 1,
        genre: 'Pop',
        sizeBytes: 1024,
        modifiedAt: DateTime(2024, 1, 1),
        rootFolder: temp.path,
      );
      final storage = AppStorage(supportDirectory: () async => temp);
      await storage.saveFolders(<String>[temp.path]);
      library = LibraryController(
        storage: storage,
        scanner: _FakeScanner(<Track>[track]),
        coverLookup: _NoCoverLookup(),
        autoFetchOnlineCovers: false,
        autoWatch: false,
      );
      addTearDown(library.dispose);
      await library.initialize();
      // MyCadenceApp hands settings and playlists to providers that dispose them.
      settings = SettingsController(
        storage: storage,
        initial: const AppSettings(
          uiDesign: UiDesign.minimal,
          accentGlow: true,
          textSize: TextSize.large,
          listSpacing: ListSpacing.compact,
        ),
      );
      await settings.initialize();
      playlists = PlaylistController(storage: storage);
      await playlists.initialize();
      player = PlayerController(FakePlaybackEngine());
      await player.ready;
      addTearDown(player.dispose);
    });
    addTearDown(() async {
      if (await temp.exists()) await temp.delete(recursive: true);
    });
    final navigation = NavigationController();

    await tester.pumpWidget(
      MyCadenceApp(
        library: library,
        player: player,
        settings: settings,
        playlists: playlists,
        navigation: navigation,
      ),
    );
    await _settleUi(tester);
    _expectClean(tester, 'minimal home');
    expect(AppLook.minimal, isTrue);
    expect(AppLook.panelRadius, AppRadii.minimalPanel);
    expect(find.byType(BackdropFilter), findsNothing);
    // The text size setting scales the app text through MyCadenceApp.
    final scaler = MediaQuery.textScalerOf(
      tester.element(find.byTooltip('Settings')),
    );
    expect(scaler.scale(10), closeTo(10 * TextSize.large.factor, 0.01));

    for (final section in <AppSection>[
      AppSection.songs,
      AppSection.albums,
      AppSection.discover,
      AppSection.home,
    ]) {
      navigation.openSection(section);
      await _settleUi(tester);
      _expectClean(tester, 'minimal $section');
    }

    await tester.tap(find.byTooltip('Open menu'));
    await _settleUi(tester);
    _expectClean(tester, 'minimal drawer');
    expect(find.byType(Sidebar), findsOneWidget);
    await tester.binding.handlePopRoute();
    await _settleUi(tester);
    _expectClean(tester, 'minimal drawer closed');

    await player.playTracks(library.tracks, startIndex: 0);
    await _settleUi(tester);
    _expectClean(tester, 'minimal playing');

    // The pitch, BPM and reverb panel opens from the bar on the phone layout.
    await tester.tap(find.byKey(const Key('effects-button')));
    await _settleUi(tester);
    _expectClean(tester, 'minimal effects');
    expect(find.byKey(const Key('effects-pitch')), findsOneWidget);
    await tester.tap(find.byTooltip('Close pitch & BPM'));
    await _settleUi(tester);

    await tester.tap(find.byTooltip('Open queue'));
    await _settleUi(tester);
    _expectClean(tester, 'minimal queue');
    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await _settleUi(tester);

    await tester.tap(find.byTooltip('Open now playing'));
    await _settleUi(tester);
    _expectClean(tester, 'minimal now playing');
    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await _settleUi(tester);

    await tester.tap(find.byTooltip('Settings'));
    await _settleUi(tester);
    _expectClean(tester, 'minimal settings');
    expect(find.byType(BackdropFilter), findsNothing);
    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await _settleUi(tester);

    // Unmount so the shell's periodic timers are cancelled before the end.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
