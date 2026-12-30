import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:mycadence/app.dart';
import 'package:mycadence/core/app_theme.dart';
import 'package:mycadence/core/formatters.dart';
import 'package:mycadence/core/l10n.dart';
import 'package:mycadence/models/album.dart';
import 'package:mycadence/models/app_settings.dart';
import 'package:mycadence/models/equalizer.dart';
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    L10n.language = AppLanguage.en;
    AppColors.apply();
    AppLook.coverShape = CoverShape.rounded;
    AppMotion.enabled = true;
    AppMotion.pace = 1.0;
    AppMotion.ambient = true;
  });

  group('localization', () {
    test('English is the default and German stays available', () {
      expect(AppLanguage.en.label, 'English');
      expect(AppLanguage.de.label, 'Deutsch');
      expect(tr('Settings', 'Einstellungen'), 'Settings');
      expect(L10n.isGerman, isFalse);

      L10n.language = AppLanguage.de;
      expect(L10n.isGerman, isTrue);
      expect(tr('Settings', 'Einstellungen'), 'Einstellungen');
    });

    test('settings labels follow the active language', () {
      expect(AccentPreset.lime.label, 'Lime');
      expect(BackdropPreset.forest.label, 'Forest');
      expect(CoverShape.circle.label, 'Round');
      expect(MotionPace.fast.label, 'Fast');
      expect(UiDesign.classic.label, 'Classic');
      expect(UiDesign.liquidGlass.label, 'Liquid glass');
      expect(GlassFrost.strong.label, 'Strong');
      expect(TextSize.large.label, 'Large');
      expect(ListSpacing.compact.label, 'Compact');
      expect(EqualizerPreset.treble.label, 'Treble');
      expect(EqualizerPreset.custom.label, 'Custom');

      L10n.language = AppLanguage.de;
      expect(AccentPreset.lime.label, 'Limette');
      expect(BackdropPreset.forest.label, 'Wald');
      expect(CoverShape.circle.label, 'Rund');
      expect(MotionPace.fast.label, 'Schnell');
      expect(UiDesign.classic.label, 'Klassisch');
      expect(UiDesign.liquidGlass.label, 'Liquid Glass');
      expect(GlassFrost.light.label, 'Leicht');
      expect(TextSize.small.label, 'Klein');
      expect(ListSpacing.comfortable.label, 'Bequem');
      expect(EqualizerPreset.treble.label, 'Höhen');
      expect(EqualizerPreset.custom.label, 'Eigene');
    });

    test('formatters follow the active language', () {
      final when = DateTime(2026, 12, 28, 20, 15);
      expect(formatTotalDuration(const Duration(seconds: 30)), 'under 1 min');
      expect(formatTotalDuration(const Duration(minutes: 5)), '5 min');
      expect(formatTotalDuration(const Duration(minutes: 125)), '2 hr 5 min');
      expect(formatTotalDuration(const Duration(hours: 3)), '3 hr');
      expect(formatBytes(3221225472), '3.0 GB');
      expect(formatCount(1234567), '1,234,567');
      expect(formatDateTime(when), '12/28/2026, 20:15');
      expect(greetingForHour(8), 'Good morning');
      expect(greetingForHour(12), 'Good afternoon');
      expect(greetingForHour(20), 'Good evening');

      L10n.language = AppLanguage.de;
      expect(formatTotalDuration(const Duration(seconds: 30)), 'unter 1 Min.');
      expect(formatTotalDuration(const Duration(minutes: 5)), '5 Min.');
      expect(
        formatTotalDuration(const Duration(minutes: 125)),
        '2 Std. 5 Min.',
      );
      expect(formatTotalDuration(const Duration(hours: 3)), '3 Std.');
      expect(formatBytes(3221225472), '3,0 GB');
      expect(formatCount(1234567), '1.234.567');
      expect(formatDateTime(when), '28.12.2026, 20:15');
      expect(greetingForHour(8), 'Guten Morgen');
      expect(greetingForHour(12), 'Guten Tag');
      expect(greetingForHour(20), 'Guten Abend');
    });

    test('model labels and fallbacks follow the active language', () {
      final track = Track.fromJson(<String, dynamic>{'path': 'x.mp3'});
      expect(track.title, 'Untitled track');
      expect(track.artist, 'Unknown artist');

      final single = Album(
        id: 'single:x',
        title: 'X',
        artist: 'Ada',
        tracks: <Track>[track],
        isSingle: true,
        coverPath: null,
        year: 2024,
        newestAt: DateTime(2024),
      );
      expect(single.kindLabel, 'Single track');
      expect(single.metaLine, 'Single track · 2024');

      L10n.language = AppLanguage.de;
      final german = Track.fromJson(<String, dynamic>{'path': 'x.mp3'});
      expect(german.title, 'Unbenannter Titel');
      expect(german.artist, 'Unbekannter Künstler');
      expect(single.kindLabel, 'Einzeltitel');
      expect(single.metaLine, 'Einzeltitel · 2024');
    });

    test('AppSettings stores the language and defaults to English', () {
      const defaults = AppSettings();
      expect(defaults.language, AppLanguage.en);
      expect(defaults.toJson()['language'], 'en');

      final german = defaults.copyWith(language: AppLanguage.de);
      expect(german.language, AppLanguage.de);
      expect(AppSettings.fromJson(german.toJson()).language, AppLanguage.de);

      // Older settings files have no language key: English is the fallback.
      final legacy = german.toJson()..remove('language');
      expect(AppSettings.fromJson(legacy).language, AppLanguage.en);
      final unknown = german.toJson()..['language'] = 'fr';
      expect(AppSettings.fromJson(unknown).language, AppLanguage.en);
    });

    test(
      'SettingsController applies, persists and resets the language',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final storage = AppStorage();
        final controller = SettingsController(storage: storage);
        addTearDown(controller.dispose);
        var notifications = 0;
        controller.addListener(() => notifications++);

        expect(controller.language, AppLanguage.en);
        expect(L10n.language, AppLanguage.en);

        await controller.setLanguage(AppLanguage.de);
        expect(controller.language, AppLanguage.de);
        expect(L10n.language, AppLanguage.de);
        expect(notifications, 1);
        await pumpEventQueue();
        expect((await storage.loadAppSettings())!.language, AppLanguage.de);

        // A fresh controller starts from the stored German setting.
        L10n.language = AppLanguage.en;
        final restored = SettingsController(storage: storage);
        addTearDown(restored.dispose);
        await restored.initialize();
        expect(restored.language, AppLanguage.de);
        expect(L10n.language, AppLanguage.de);

        await restored.reset();
        await pumpEventQueue();
        expect(restored.language, AppLanguage.en);
        expect(L10n.language, AppLanguage.en);
        expect((await storage.loadAppSettings())!.language, AppLanguage.en);
      },
    );
  });

  group('language setting in the app', () {
    testWidgets('settings dialog switches between English and German', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      late final Directory temp;
      late final LibraryController library;
      late final SettingsController settings;
      late final PlaylistController playlists;
      late final PlayerController player;
      await tester.runAsync(() async {
        temp = await Directory.systemTemp.createTemp('mycadence_l10n_test_');
        final track = Track(
          path: p.join(temp.path, 'song.mp3'),
          title: 'Song',
          artist: 'Ada',
          albumTag: 'Album',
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
      expect(tester.takeException(), isNull);

      // English is the default: sidebar and tooltips are English.
      final sidebar = find.byType(Sidebar);
      expect(
        find.descendant(of: sidebar, matching: find.text('Home')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: sidebar, matching: find.text('Discover')),
        findsOneWidget,
      );
      expect(find.text('Start'), findsNothing);

      await tester.tap(find.byTooltip('Settings'));
      await _settleUi(tester);
      expect(tester.takeException(), isNull);
      expect(find.text('Language'), findsOneWidget);
      expect(find.text('Sprache'), findsNothing);
      expect(find.text('Settings'), findsOneWidget);

      // Choosing Deutsch translates the whole shell and the open dialog.
      await tester.tap(find.byKey(const ValueKey<String>('language-de')));
      await _settleUi(tester);
      expect(tester.takeException(), isNull);
      expect(find.text('Sprache'), findsOneWidget);
      expect(find.text('Einstellungen'), findsOneWidget);
      expect(find.text('Language'), findsNothing);
      expect(find.byTooltip('Einstellungen schließen'), findsOneWidget);
      expect(
        find.descendant(of: find.byType(Sidebar), matching: find.text('Start')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: find.byType(Sidebar), matching: find.text('Home')),
        findsNothing,
      );
      expect(settings.language, AppLanguage.de);

      // The choice is saved in the settings file.
      await tester.pump();
      final stored = await settings.storage!.loadAppSettings();
      expect(stored!.language, AppLanguage.de);

      // Switching back to English restores the English interface at once.
      await tester.tap(find.byKey(const ValueKey<String>('language-en')));
      await _settleUi(tester);
      expect(tester.takeException(), isNull);
      expect(find.text('Language'), findsOneWidget);
      expect(find.text('Sprache'), findsNothing);
      expect(
        find.descendant(of: find.byType(Sidebar), matching: find.text('Home')),
        findsOneWidget,
      );
      expect(settings.language, AppLanguage.en);

      // Unmount so the shell's periodic timers are cancelled before the end.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  });
}
