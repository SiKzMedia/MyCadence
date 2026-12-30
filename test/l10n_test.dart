import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:mycadence/app.dart';
import 'package:mycadence/core/app_theme.dart';
import 'package:mycadence/core/formatters.dart';
import 'package:mycadence/core/l10n.dart';
import 'package:mycadence/core/l10n_catalog.dart';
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
  });

  group('localization', () {
    test('English is the main language and all languages are offered', () {
      expect(AppLanguage.en.label, 'English');
      expect(AppLanguage.de.label, 'Deutsch');
      expect(AppLanguage.cs.label, 'Čeština');
      expect(AppLanguage.es.label, 'Español');
      expect(AppLanguage.it.label, 'Italiano');
      expect(AppLanguage.fr.label, 'Français');
      expect(AppLanguage.values.map((language) => language.name), <String>[
        'en',
        'de',
        'cs',
        'es',
        'it',
        'fr',
      ]);
      expect(tr('Settings', 'Einstellungen'), 'Settings');
      expect(L10n.isGerman, isFalse);

      L10n.language = AppLanguage.de;
      expect(L10n.isGerman, isTrue);
      expect(tr('Settings', 'Einstellungen'), 'Einstellungen');
    });

    test('Czech, Spanish, Italian and French come from the catalog', () {
      const expected = <AppLanguage, String>{
        AppLanguage.cs: 'Nastavení',
        AppLanguage.es: 'Ajustes',
        AppLanguage.it: 'Impostazioni',
        AppLanguage.fr: 'Paramètres',
      };
      for (final entry in expected.entries) {
        L10n.language = entry.key;
        expect(tr('Settings', 'Einstellungen'), entry.value);
        expect(L10n.isGerman, isFalse);
        // A text without a catalog entry falls back to English.
        expect(
          tr('Not in the catalog', 'Nicht im Katalog'),
          'Not in the catalog',
        );
      }
    });

    test('templates and plural rules follow each language', () {
      String tracks(int count) => trPlural(
        count,
        '{count} track',
        '{count} tracks',
        '{count} Titel',
        '{count} Titel',
        <String, Object?>{'count': count},
      );

      expect(
        trf('Play {title}', '{title} abspielen', <String, Object?>{
          'title': 'Song',
        }),
        'Play Song',
      );
      expect(tracks(1), '1 track');
      expect(tracks(2), '2 tracks');

      L10n.language = AppLanguage.de;
      expect(
        trf('Play {title}', '{title} abspielen', <String, Object?>{
          'title': 'Song',
        }),
        'Song abspielen',
      );
      expect(tracks(1), '1 Titel');
      expect(tracks(2), '2 Titel');

      L10n.language = AppLanguage.cs;
      expect(
        trf('Play {title}', '{title} abspielen', <String, Object?>{
          'title': 'Song',
        }),
        'Přehrát Song',
      );
      expect(<int>[0, 1, 2, 4, 5, 12].map(tracks).toList(), <String>[
        '0 skladeb',
        '1 skladba',
        '2 skladby',
        '4 skladby',
        '5 skladeb',
        '12 skladeb',
      ]);

      L10n.language = AppLanguage.es;
      expect(tracks(0), '0 pistas');
      expect(tracks(1), '1 pista');
      expect(tracks(2), '2 pistas');

      L10n.language = AppLanguage.it;
      expect(tracks(1), '1 brano');
      expect(tracks(2), '2 brani');

      L10n.language = AppLanguage.fr;
      // French uses the singular for zero.
      expect(tracks(0), '0 titre');
      expect(tracks(1), '1 titre');
      expect(tracks(2), '2 titres');
    });

    test('system language follows the preferred system languages', () {
      expect(L10n.systemLanguage(locales: const <Locale>[]), AppLanguage.en);
      expect(
        L10n.systemLanguage(locales: const <Locale>[Locale('cs', 'CZ')]),
        AppLanguage.cs,
      );
      expect(
        L10n.systemLanguage(locales: const <Locale>[Locale('es', 'ES')]),
        AppLanguage.es,
      );
      expect(
        L10n.systemLanguage(locales: const <Locale>[Locale('it', 'IT')]),
        AppLanguage.it,
      );
      expect(
        L10n.systemLanguage(locales: const <Locale>[Locale('fr', 'CA')]),
        AppLanguage.fr,
      );
      expect(
        L10n.systemLanguage(locales: const <Locale>[Locale('de', 'AT')]),
        AppLanguage.de,
      );
      expect(
        L10n.systemLanguage(locales: const <Locale>[Locale('en', 'GB')]),
        AppLanguage.en,
      );
      // The first offered language wins; unknown ones are skipped.
      expect(
        L10n.systemLanguage(
          locales: const <Locale>[
            Locale('ja', 'JP'),
            Locale('fr', 'FR'),
            Locale('de', 'DE'),
          ],
        ),
        AppLanguage.fr,
      );
      expect(
        L10n.systemLanguage(
          locales: const <Locale>[Locale('pt', 'BR'), Locale('zh', 'CN')],
        ),
        AppLanguage.en,
      );
      expect(AppLanguage.forLocale('de_AT'), AppLanguage.de);
      expect(AppLanguage.forLocale('FR-ca'), AppLanguage.fr);
      expect(AppLanguage.forLocale('zh'), isNull);
      expect(AppLanguage.forLocale(''), isNull);
      expect(AppLanguage.forLocale(null), isNull);
    });

    test('settings labels follow the active language', () {
      expect(AccentPreset.lime.label, 'Lime');
      expect(BackdropPreset.forest.label, 'Forest');
      expect(CoverShape.circle.label, 'Round');
      expect(MotionPace.fast.label, 'Fast');
      expect(UiDesign.classic.label, 'Classic');
      expect(UiDesign.minimal.label, 'Minimal');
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
      expect(UiDesign.minimal.label, 'Minimal');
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
      expect(formatDate(when), '12/28/2026');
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
      expect(formatDate(when), '28.12.2026');
      expect(greetingForHour(8), 'Guten Morgen');
      expect(greetingForHour(12), 'Guten Tag');
      expect(greetingForHour(20), 'Guten Abend');

      final checks = <AppLanguage, List<String>>{
        AppLanguage.cs: <String>[
          'méně než 1 min',
          '5 min',
          '2 h 5 min',
          '3 h',
          '3,0 GB',
          '1 234 567',
          '28. 12. 2026, 20:15',
          '28. 12. 2026',
          'Dobré ráno',
          'Dobré odpoledne',
          'Dobrý večer',
        ],
        AppLanguage.es: <String>[
          'menos de 1 min',
          '5 min',
          '2 h 5 min',
          '3 h',
          '3,0 GB',
          '1.234.567',
          '28/12/2026, 20:15',
          '28/12/2026',
          'Buenos días',
          'Buenas tardes',
          'Buenas noches',
        ],
        AppLanguage.it: <String>[
          'meno di 1 min',
          '5 min',
          '2 h 5 min',
          '3 h',
          '3,0 GB',
          '1.234.567',
          '28/12/2026, 20:15',
          '28/12/2026',
          'Buongiorno',
          'Buon pomeriggio',
          'Buonasera',
        ],
        AppLanguage.fr: <String>[
          "moins d'une min",
          '5 min',
          '2 h 5 min',
          '3 h',
          '3,0 GB',
          '1 234 567',
          '28/12/2026 20:15',
          '28/12/2026',
          'Bonjour',
          'Bon après-midi',
          'Bonsoir',
        ],
      };
      for (final entry in checks.entries) {
        L10n.language = entry.key;
        final values = <String>[
          formatTotalDuration(const Duration(seconds: 30)),
          formatTotalDuration(const Duration(minutes: 5)),
          formatTotalDuration(const Duration(minutes: 125)),
          formatTotalDuration(const Duration(hours: 3)),
          formatBytes(3221225472),
          formatCount(1234567),
          formatDateTime(when),
          formatDate(when),
          greetingForHour(8),
          greetingForHour(12),
          greetingForHour(20),
        ];
        expect(values, entry.value, reason: entry.key.name);
      }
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

      L10n.language = AppLanguage.fr;
      final french = Track.fromJson(<String, dynamic>{'path': 'x.mp3'});
      expect(french.title, 'Titre sans nom');
      expect(french.artist, 'Artiste inconnu');
      expect(single.kindLabel, 'Titre unique');
      expect(single.metaLine, 'Titre unique · 2024');
    });

    test(
      'AppSettings stores the language and follows the system by default',
      () {
        const defaults = AppSettings();
        expect(defaults.language, isNull);
        expect(defaults.toJson()['language'], isNull);

        final german = defaults.copyWith(language: AppLanguage.de);
        expect(german.language, AppLanguage.de);
        expect(AppSettings.fromJson(german.toJson()).language, AppLanguage.de);

        final french = defaults.copyWith(language: AppLanguage.fr);
        expect(AppSettings.fromJson(french.toJson()).language, AppLanguage.fr);

        // Back to the system language clears the choice.
        final system = german.copyWith(useSystemLanguage: true);
        expect(system.language, isNull);
        expect(AppSettings.fromJson(system.toJson()).language, isNull);

        // Version 1 always wrote 'en' as the default: old files with 'en'
        // follow the system language now; a fixed choice from version 1
        // stays.
        final oldEnglish = <String, dynamic>{
          'version': 1,
          'language': 'en',
          'accent': 'lime',
        };
        expect(AppSettings.fromJson(oldEnglish).language, isNull);
        final oldGerman = <String, dynamic>{
          'version': 1,
          'language': 'de',
          'accent': 'lime',
        };
        expect(AppSettings.fromJson(oldGerman).language, AppLanguage.de);
        // Version 2 keeps an explicit English choice.
        final chosenEnglish = defaults
            .copyWith(language: AppLanguage.en)
            .toJson();
        expect(chosenEnglish['version'], 2);
        expect(AppSettings.fromJson(chosenEnglish).language, AppLanguage.en);

        // Older settings files without the key follow the system.
        final legacy = german.toJson()..remove('language');
        expect(AppSettings.fromJson(legacy).language, isNull);
        // Unknown language names follow the system too.
        final unknown = german.toJson()..['language'] = 'xx';
        expect(AppSettings.fromJson(unknown).language, isNull);
      },
    );

    test(
      'SettingsController applies, persists and resets the language',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final storage = AppStorage();
        final controller = SettingsController(
          storage: storage,
          systemLanguage: () => AppLanguage.es,
        );
        addTearDown(controller.dispose);
        var notifications = 0;
        controller.addListener(() => notifications++);

        // Without a chosen language the interface follows the system.
        expect(controller.followsSystemLanguage, isTrue);
        expect(controller.systemLanguage, AppLanguage.es);
        expect(controller.language, AppLanguage.es);
        expect(L10n.language, AppLanguage.es);
        expect(controller.value.language, isNull);

        await controller.setLanguage(AppLanguage.de);
        expect(controller.language, AppLanguage.de);
        expect(controller.followsSystemLanguage, isFalse);
        expect(L10n.language, AppLanguage.de);
        expect(notifications, 1);
        await pumpEventQueue();
        expect((await storage.loadAppSettings())!.language, AppLanguage.de);

        // A fresh controller starts from the stored German setting.
        L10n.language = AppLanguage.en;
        final restored = SettingsController(
          storage: storage,
          systemLanguage: () => AppLanguage.es,
        );
        addTearDown(restored.dispose);
        await restored.initialize();
        expect(restored.language, AppLanguage.de);
        expect(L10n.language, AppLanguage.de);

        // Following the system again clears the stored choice.
        await restored.useSystemLanguage();
        await pumpEventQueue();
        expect(restored.followsSystemLanguage, isTrue);
        expect(restored.language, AppLanguage.es);
        expect(L10n.language, AppLanguage.es);
        expect((await storage.loadAppSettings())!.language, isNull);

        // An old settings file without a language follows the system too.
        final legacy = AppSettings.fromJson(<String, dynamic>{
          'accent': 'lime',
        });
        expect(legacy.language, isNull);

        await restored.setLanguage(AppLanguage.it);
        await restored.reset();
        await pumpEventQueue();
        expect(restored.followsSystemLanguage, isTrue);
        expect(restored.language, AppLanguage.es);
        expect(L10n.language, AppLanguage.es);
        expect((await storage.loadAppSettings())!.language, isNull);
      },
    );
  });

  group('language setting in the app', () {
    test(
      'a device language change applies at once while following the system',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        var system = AppLanguage.cs;
        final controller = SettingsController(
          storage: AppStorage(),
          systemLanguage: () => system,
        );
        addTearDown(controller.dispose);
        var notifications = 0;
        controller.addListener(() => notifications++);

        expect(controller.systemLanguage, AppLanguage.cs);
        expect(controller.language, AppLanguage.cs);
        expect(L10n.language, AppLanguage.cs);

        system = AppLanguage.it;
        controller.refreshSystemLanguage();
        expect(controller.systemLanguage, AppLanguage.it);
        expect(controller.language, AppLanguage.it);
        expect(L10n.language, AppLanguage.it);
        expect(notifications, 1);

        // The same device language changes nothing.
        controller.refreshSystemLanguage();
        expect(notifications, 1);

        // A chosen language stays while the device language changes.
        await controller.setLanguage(AppLanguage.en);
        notifications = 0;
        system = AppLanguage.es;
        controller.refreshSystemLanguage();
        expect(controller.language, AppLanguage.en);
        expect(L10n.language, AppLanguage.en);
        expect(notifications, 0);
      },
    );

    test('the catalog keeps placeholders and plural forms valid', () {
      final placeholder = RegExp(r'\{([A-Za-z_][A-Za-z0-9_]*)\}');
      Set<String> names(String text) =>
          placeholder.allMatches(text).map((match) => match.group(1)!).toSet();
      const languages = <String>{'cs', 'es', 'it', 'fr'};

      expect(kTextTranslations.keys.toSet(), languages);
      expect(kPluralForms.keys.toSet(), languages);
      for (final language in languages) {
        final texts = kTextTranslations[language]!;
        expect(texts.length, greaterThan(600), reason: language);
        for (final entry in texts.entries) {
          expect(
            entry.value.trim(),
            isNotEmpty,
            reason: '$language: ${entry.key}',
          );
          expect(
            names(entry.value),
            names(entry.key),
            reason: '$language: ${entry.key}',
          );
        }

        final plurals = kPluralForms[language]!;
        expect(plurals.length, 29, reason: language);
        for (final entry in plurals.entries) {
          final parts = entry.key.split('|');
          expect(parts, hasLength(2), reason: entry.key);
          final forms = entry.value;
          expect(
            forms.one.trim(),
            isNotEmpty,
            reason: '$language: ${entry.key}',
          );
          expect(
            forms.other.trim(),
            isNotEmpty,
            reason: '$language: ${entry.key}',
          );
          expect(
            names(forms.one),
            names(parts[0]),
            reason: '$language one: ${entry.key}',
          );
          expect(
            names(forms.other),
            names(parts[1]),
            reason: '$language other: ${entry.key}',
          );
          final few = forms.few;
          if (few != null) {
            expect(few.trim(), isNotEmpty, reason: '$language: ${entry.key}');
            expect(
              names(few),
              names(parts[1]),
              reason: '$language few: ${entry.key}',
            );
          }
        }
      }
    });

    testWidgets('settings dialog switches languages and follows the system', (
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

      // A new language applies at once: French.
      await tester.tap(find.byKey(const ValueKey<String>('language-fr')));
      await _settleUi(tester);
      expect(tester.takeException(), isNull);
      expect(find.text('Langue'), findsOneWidget);
      expect(find.text('Paramètres'), findsOneWidget);
      expect(settings.language, AppLanguage.fr);
      await tester.pump();
      expect(
        (await settings.storage!.loadAppSettings())!.language,
        AppLanguage.fr,
      );

      // System follows the device language, which is English in tests.
      await tester.tap(find.byKey(const ValueKey<String>('language-system')));
      await _settleUi(tester);
      expect(tester.takeException(), isNull);
      expect(find.text('Language'), findsOneWidget);
      expect(settings.followsSystemLanguage, isTrue);
      expect(settings.language, AppLanguage.en);
      final afterSystem = await settings.storage!.loadAppSettings();
      expect(afterSystem!.language, isNull);

      // A device language change applies at once while System is selected.
      tester.binding.platformDispatcher.localesTestValue = const <Locale>[
        Locale('fr', 'FR'),
      ];
      addTearDown(tester.binding.platformDispatcher.clearLocalesTestValue);
      await _settleUi(tester);
      expect(tester.takeException(), isNull);
      expect(find.text('Langue'), findsOneWidget);
      expect(find.text('Paramètres'), findsOneWidget);
      expect(settings.language, AppLanguage.fr);
      expect((await settings.storage!.loadAppSettings())!.language, isNull);

      // Unmount so the shell's periodic timers are cancelled before the end.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  });
}
