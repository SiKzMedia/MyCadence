import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:mycadence/core/app_theme.dart';
import 'package:mycadence/models/app_settings.dart';
import 'package:mycadence/models/track.dart';
import 'package:mycadence/services/app_storage.dart';
import 'package:mycadence/services/audio_analysis.dart';
import 'package:mycadence/services/cover_lookup_service.dart';
import 'package:mycadence/services/library_scanner.dart';
import 'package:mycadence/state/lastfm_controller.dart';
import 'package:mycadence/state/library_controller.dart';
import 'package:mycadence/state/playback_source_controller.dart';
import 'package:mycadence/state/player_controller.dart';
import 'package:mycadence/state/settings_controller.dart';
import 'package:mycadence/ui/settings_dialog.dart';
import 'package:mycadence/ui/widgets/now_playing_pulse.dart';
import 'package:mycadence/ui/widgets/now_playing_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/dialog_pump.dart';
import 'support/fake_playback_engine.dart';

const MethodChannel _pulseAudioChannel = MethodChannel(
  'mycadence/audio_settings_test',
);

Future<void> _pushAudioStatus(String status) async {
  await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .handlePlatformMessage(
        _pulseAudioChannel.name,
        const StandardMethodCodec().encodeMethodCall(
          MethodCall('onAudioCaptureStatus', <String, Object>{
            'status': status,
          }),
        ),
        (_) {},
      );
}

Future<SettingsController> _pumpPulseDialog(
  WidgetTester tester, {
  required NativeAudioAnalysisSource capture,
  Size size = const Size(1200, 900),
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final storage = AppStorage();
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
        home: Scaffold(body: SettingsDialog(audioCapture: capture)),
      ),
    ),
  );
  await pumpDialogFrames(tester);
  return settings;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    // Start every test from the Classic look, so palette checks are exact.
    AppColors.apply(design: UiDesign.classic);
    AppLook.coverShape = CoverShape.rounded;
    AppLook.design = UiDesign.classic;
    AppLook.accentGlow = false;
    AppLook.textSize = TextSize.standard;
    AppLook.listSpacing = ListSpacing.comfortable;
    AppMotion.enabled = true;
    AppMotion.pace = 1.0;
    AppLook.audioReactive = true;
    AppLook.audioPulseStrength = 0.7;
    AppLook.audioPulseSmoothness = 0.4;
    AppLook.audioPulseBeatSensitivity = 0.5;
  });

  tearDown(() {
    AppLook.audioReactive = true;
    AppLook.audioPulseStrength = 0.7;
    AppLook.audioPulseSmoothness = 0.4;
    AppLook.audioPulseBeatSensitivity = 0.5;
  });

  group('SettingsController', () {
    test('initialize loads saved settings and applies them globally', () async {
      final storage = AppStorage();
      await storage.saveAppSettings(
        const AppSettings(
          accent: AccentPreset.coral,
          backdrop: BackdropPreset.midnight,
          uiDesign: UiDesign.classic,
          coverShape: CoverShape.circle,
          animationsEnabled: false,
          motionPace: MotionPace.fast,
          sidebarCollapsed: true,
          onlineCovers: false,
        ),
      );

      final controller = SettingsController(storage: storage);
      addTearDown(controller.dispose);
      await controller.initialize();

      expect(controller.accent, AccentPreset.coral);
      expect(controller.backdrop, BackdropPreset.midnight);
      expect(controller.uiDesign, UiDesign.classic);
      expect(controller.coverShape, CoverShape.circle);
      expect(controller.animationsEnabled, isFalse);
      expect(controller.motionPace, MotionPace.fast);
      expect(controller.sidebarCollapsed, isTrue);
      expect(controller.onlineCovers, isFalse);

      expect(AppColors.accent, AppColors.accentFor(AccentPreset.coral));
      expect(AppColors.canvas, const Color(0xFF070A10));
      expect(AppLook.design, UiDesign.classic);
      expect(AppLook.minimal, isFalse);
      expect(AppLook.coverShape, CoverShape.circle);
      expect(AppMotion.enabled, isFalse);
      expect(AppMotion.pace, MotionPace.fast.factor);
      expect(AppMotion.duration(200), Duration.zero);
    });

    test('setters notify, update tokens, persist and reset', () async {
      final storage = AppStorage();
      final controller = SettingsController(
        storage: storage,
        initial: const AppSettings(uiDesign: UiDesign.classic),
      );
      addTearDown(controller.dispose);
      var notifications = 0;
      controller.addListener(() => notifications++);

      await controller.setAccent(AccentPreset.sky);
      await controller.setBackdrop(BackdropPreset.sand);
      await controller.setCoverShape(CoverShape.square);
      await controller.setMotionPace(MotionPace.calm);
      await controller.toggleSidebar();
      expect(notifications, 5);

      expect(AppColors.accent, AppColors.accentFor(AccentPreset.sky));
      expect(AppColors.accentInk, const Color(0xFF101408));
      expect(AppColors.surface, const Color(0xFF1F1A15));
      expect(AppLook.coverShape, CoverShape.square);
      expect(AppMotion.duration(200), Duration(milliseconds: 270));
      expect(controller.sidebarCollapsed, isTrue);

      await pumpEventQueue();
      final stored = await storage.loadAppSettings();
      expect(stored!.accent, AccentPreset.sky);
      expect(stored.backdrop, BackdropPreset.sand);
      expect(stored.coverShape, CoverShape.square);
      expect(stored.motionPace, MotionPace.calm);
      expect(stored.sidebarCollapsed, isTrue);

      await controller.setAnimationsEnabled(false);
      expect(AppMotion.duration(200), Duration.zero);
      await controller.setAnimationsEnabled(true);
      expect(AppMotion.duration(200), Duration(milliseconds: 270));

      await controller.setOnlineCovers(false);
      expect(controller.onlineCovers, isFalse);

      await controller.reset();
      await pumpEventQueue();
      expect(controller.accent, AccentPreset.lime);
      expect(controller.backdrop, BackdropPreset.forest);
      expect(controller.uiDesign, UiDesign.minimal);
      expect(controller.coverShape, CoverShape.rounded);
      expect(controller.sidebarCollapsed, isFalse);
      expect(controller.onlineCovers, isTrue);
      expect(AppLook.coverShape, CoverShape.rounded);
      expect(AppLook.minimal, isTrue);
      expect(AppColors.accent, AppColors.accentFor(AccentPreset.lime));
      expect(AppMotion.pace, 1.0);
      expect((await storage.loadAppSettings())!.accent, AccentPreset.lime);
      expect((await storage.loadAppSettings())!.uiDesign, UiDesign.minimal);
    });

    test('music pulse settings apply, clamp, persist and reset', () async {
      final storage = AppStorage();
      final controller = SettingsController(storage: storage);
      addTearDown(controller.dispose);

      expect(controller.audioReactive, isTrue);
      expect(controller.audioPulseStrength, closeTo(0.7, 0.0001));
      expect(controller.audioPulseSmoothness, closeTo(0.4, 0.0001));
      expect(controller.audioPulseBeatSensitivity, closeTo(0.5, 0.0001));
      expect(AppLook.audioReactive, isTrue);
      expect(AppLook.audioPulseStrength, closeTo(0.7, 0.0001));
      expect(AppLook.audioPulseSmoothness, closeTo(0.4, 0.0001));
      expect(AppLook.audioPulseBeatSensitivity, closeTo(0.5, 0.0001));

      await controller.setAudioReactive(false);
      await controller.setAudioPulseStrength(0.25);
      // A quick second change during the same drag coalesces into the save.
      await controller.setAudioPulseStrength(0.4);
      await controller.setAudioPulseSmoothness(1.7);
      await controller.setAudioPulseBeatSensitivity(double.nan);
      expect(controller.audioReactive, isFalse);
      expect(controller.audioPulseStrength, closeTo(0.4, 0.0001));
      expect(controller.audioPulseSmoothness, 1);
      expect(controller.audioPulseBeatSensitivity, 0);
      expect(AppLook.audioReactive, isFalse);
      expect(AppLook.audioPulseStrength, closeTo(0.4, 0.0001));
      expect(AppLook.audioPulseSmoothness, 1);
      expect(AppLook.audioPulseBeatSensitivity, 0);

      // The toggle saves at once; the slider changes save after a short pause.
      await pumpEventQueue();
      final pending = await storage.loadAppSettings();
      expect(pending, isNotNull);
      expect(pending!.audioReactive, isFalse);
      expect(pending.audioPulseStrength, closeTo(0.7, 0.0001));
      await Future<void>.delayed(const Duration(milliseconds: 280));
      final stored = await storage.loadAppSettings();
      expect(stored!.audioReactive, isFalse);
      expect(stored.audioPulseStrength, closeTo(0.4, 0.0001));
      expect(stored.audioPulseSmoothness, 1);
      expect(stored.audioPulseBeatSensitivity, 0);

      final copy = AppSettings.fromJson(stored.toJson());
      expect(copy.audioReactive, isFalse);
      expect(copy.audioPulseStrength, closeTo(0.4, 0.0001));
      expect(copy.audioPulseSmoothness, 1);
      expect(copy.audioPulseBeatSensitivity, 0);

      // Bad stored values fall back safely.
      final bad = AppSettings.fromJson(<String, dynamic>{
        'audioReactive': 'yes',
        'audioPulseStrength': 2.5,
        'audioPulseSmoothness': 'soft',
        'audioPulseBeatSensitivity': -1,
      });
      expect(bad.audioReactive, isTrue);
      expect(bad.audioPulseStrength, 1);
      expect(bad.audioPulseSmoothness, closeTo(0.4, 0.0001));
      expect(bad.audioPulseBeatSensitivity, 0);

      await controller.reset();
      await pumpEventQueue();
      expect(AppLook.audioReactive, isTrue);
      expect(AppLook.audioPulseStrength, closeTo(0.7, 0.0001));
      expect(AppLook.audioPulseSmoothness, closeTo(0.4, 0.0001));
      expect(AppLook.audioPulseBeatSensitivity, closeTo(0.5, 0.0001));
    });

    test('cover radius follows the selected shape', () {
      final rounded = BorderRadius.circular(14);
      AppLook.coverShape = CoverShape.rounded;
      expect(AppLook.coverRadius(rounded), rounded);
      AppLook.coverShape = CoverShape.square;
      expect(AppLook.coverRadius(rounded), BorderRadius.zero);
      expect(AppLook.circular(20), BorderRadius.zero);
      AppLook.coverShape = CoverShape.circle;
      expect(AppLook.coverRadius(rounded), BorderRadius.circular(9999));
      expect(AppLook.circular(20), BorderRadius.circular(9999));
    });

    test(
      'design, glow, text size and list spacing apply and persist',
      () async {
        final storage = AppStorage();
        final controller = SettingsController(storage: storage);
        addTearDown(controller.dispose);

        // Minimal is the default: muted, opaque and very round.
        expect(controller.uiDesign, UiDesign.minimal);
        expect(AppLook.minimal, isTrue);
        expect(AppLook.panelRadius, AppRadii.minimalPanel);
        expect(AppLook.cardRadius, AppRadii.minimalCard);
        expect(AppLook.circular(16), BorderRadius.circular(24));
        expect(AppColors.surface.a, 1.0);
        expect(AppColors.canvas.a, 1.0);
        expect(AppColors.accent, AppColors.accentFor(AccentPreset.lime));

        await controller.setUiDesign(UiDesign.classic);
        await controller.setAccentGlow(true);
        await controller.setTextSize(TextSize.large);
        await controller.setListSpacing(ListSpacing.compact);

        expect(controller.uiDesign, UiDesign.classic);
        expect(AppLook.design, UiDesign.classic);
        expect(AppLook.minimal, isFalse);
        expect(AppLook.panelRadius, AppRadii.panel);
        expect(AppLook.circular(16), BorderRadius.circular(16));
        expect(AppLook.accentGlow, isTrue);
        expect(AppLook.textScale, 1.12);
        expect(AppLook.rowHeight, 46);
        expect(AppLook.rowCoverSize, 36);
        expect(AppColors.surface, const Color(0xFF181F1B));
        expect(AppColors.surface.a, 1.0);
        expect(AppColors.canvas.a, 1.0);
        expect(AppColors.menu.a, 1.0);
        expect(AppColors.accent, AppColors.accentFor(AccentPreset.lime));

        await pumpEventQueue();
        final stored = await storage.loadAppSettings();
        expect(stored!.uiDesign, UiDesign.classic);
        expect(stored.accentGlow, isTrue);
        expect(stored.textSize, TextSize.large);
        expect(stored.listSpacing, ListSpacing.compact);

        // The JSON round trip keeps the new fields.
        final copy = AppSettings.fromJson(stored.toJson());
        expect(copy.uiDesign, UiDesign.classic);
        expect(copy.accentGlow, isTrue);
        expect(copy.textSize, TextSize.large);
        expect(copy.listSpacing, ListSpacing.compact);

        // Older backups without the design key use the Minimal design; the
        // removed Liquid glass design is mapped to Minimal as well.
        final legacy = AppSettings.fromJson(<String, dynamic>{
          'accent': 'amber',
        });
        expect(legacy.uiDesign, UiDesign.minimal);
        expect(legacy.accentGlow, isFalse);
        expect(legacy.textSize, TextSize.standard);
        expect(legacy.listSpacing, ListSpacing.comfortable);
        final removed = AppSettings.fromJson(<String, dynamic>{
          'uiDesign': 'liquidGlass',
          'glassFrost': 'strong',
        });
        expect(removed.uiDesign, UiDesign.minimal);
        expect(removed.toJson().containsKey('glassFrost'), isFalse);

        await controller.reset();
        await pumpEventQueue();
        expect(AppLook.design, UiDesign.minimal);
        expect(AppLook.minimal, isTrue);
        expect(AppLook.rowHeight, 58);
        expect(AppColors.surface.a, 1.0);
        expect(AppColors.accent, const Color(0xFFC5F26B));
      },
    );

    test('text size scales the system text size', () {
      const system = TextScaler.linear(1.2);
      AppLook.textSize = TextSize.standard;
      expect(identical(AppLook.textScalerFor(system), system), isTrue);
      AppLook.textSize = TextSize.large;
      expect(
        AppLook.textScalerFor(system).scale(100),
        closeTo(120 * TextSize.large.factor, 0.01),
      );
      AppLook.textSize = TextSize.small;
      expect(
        AppLook.textScalerFor(TextScaler.noScaling).scale(100),
        closeTo(90, 0.01),
      );
      AppLook.textSize = TextSize.standard;
    });

    test('minimal palette is muted, opaque and follows the backdrop', () {
      AppColors.apply(design: UiDesign.classic);
      final classic = AppColors.surface;
      expect(classic, const Color(0xFF181F1B));
      AppColors.apply(design: UiDesign.minimal);
      final minimal = AppColors.surface;
      // The Minimal design keeps the surfaces opaque and pulls the green
      // backdrop almost all the way to grey; only the accent stays colourful.
      expect(minimal.a, 1.0);
      expect(_channelSpread(minimal), lessThan(_channelSpread(classic)));
      expect(_channelSpread(minimal), lessThan(0.02));
      expect(AppColors.accent, const Color(0xFFC5F26B));
      AppColors.apply(design: UiDesign.minimal, backdrop: BackdropPreset.sand);
      expect(AppColors.surface.a, 1.0);
      expect(AppColors.surface, isNot(minimal));
      // The classic look stays opaque and keeps the backdrop colours.
      AppColors.apply(design: UiDesign.classic);
      expect(AppColors.surface, const Color(0xFF181F1B));
      expect(AppColors.surface.a, 1.0);
    });

    test('palette follows accent, backdrop and design', () {
      AppColors.apply(design: UiDesign.classic);
      expect(AppColors.accent, const Color(0xFFC5F26B));
      expect(AppColors.canvas, const Color(0xFF080B09));
      expect(AppColors.sidebar, const Color(0xFF080B09));
      AppColors.apply(
        design: UiDesign.classic,
        accentPreset: AccentPreset.mint,
      );
      expect(AppColors.accent, const Color(0xFF7FE7C4));
      AppColors.apply(
        design: UiDesign.classic,
        backdrop: BackdropPreset.graphite,
      );
      expect(AppColors.accent, const Color(0xFFC5F26B));
      expect(AppColors.canvas, const Color(0xFF080808));
      // Minimal is the default design and keeps every surface opaque.
      AppColors.apply();
      expect(AppColors.accent, const Color(0xFFC5F26B));
      expect(AppColors.canvas.a, 1.0);
      expect(AppColors.surface.a, 1.0);
    });
  });

  group('CoverLookupService matching', () {
    late CoverLookupService service;

    setUp(() {
      service = CoverLookupService();
    });

    tearDown(() {
      service.dispose();
    });

    test('title similarity accepts editions and partial prefixes', () {
      expect(
        service.titleSimilarity(
          'Random Access Memories',
          'Random Access Memories (Deluxe Edition)',
        ),
        greaterThan(0.95),
      );
      expect(
        service.titleSimilarity('Hybrid Theory', 'Hybrid Theory - Single'),
        greaterThan(0.95),
      );
      expect(service.titleSimilarity('Hybrid Theory', 'Meteora'), 0);
      expect(service.titleSimilarity('', 'Irgendwas'), 0);
    });

    test('artist similarity accepts diacritics, features and channels', () {
      expect(service.artistSimilarity('Böhse Onkelz', 'Bohse Onkelz'), 1);
      expect(
        service.artistSimilarity('Daft Punk', 'Daft Punk feat. Pharrell'),
        greaterThan(0.6),
      );
      expect(
        service.artistSimilarity('Nujabes', 'Nujabes - Topic'),
        greaterThan(0.6),
      );
      expect(service.artistSimilarity('Linkin Park', 'Metallica'), 0);
    });
  });

  group('CoverLookupService fallback', () {
    late CoverLookupService service;

    setUp(() {
      service = CoverLookupService();
    });

    tearDown(() {
      service.dispose();
    });

    test('closestMatch picks the closest album by the same artist', () {
      const candidates = <CoverCandidate>[
        CoverCandidate(
          title: 'Hybrid Theory',
          artist: 'Karaoke Kings',
          artworkUrl: 'https://img/karaoke.jpg',
        ),
        CoverCandidate(
          title: 'Meteora',
          artist: 'Linkin Park',
          artworkUrl: 'https://img/meteora.jpg',
        ),
        CoverCandidate(
          title: 'Hybrid Theory',
          artist: 'Linkin Park',
          artworkUrl: 'https://img/hybrid.jpg',
        ),
      ];
      final best = service.closestMatch(
        candidates: candidates,
        wantedTitle: 'Hybrid Theory',
        wantedArtist: 'Linkin Park',
      );
      expect(best?.artworkUrl, 'https://img/hybrid.jpg');
    });

    test(
      'closestMatch keeps catalogue relevance order without a title fit',
      () {
        const candidates = <CoverCandidate>[
          CoverCandidate(
            title: 'One More Light',
            artist: 'Linkin Park',
            artworkUrl: 'https://img/one.jpg',
          ),
          CoverCandidate(
            title: 'Living Things',
            artist: 'Linkin Park',
            artworkUrl: 'https://img/living.jpg',
          ),
        ];
        final best = service.closestMatch(
          candidates: candidates,
          wantedTitle: 'Forgotten Demo',
          wantedArtist: 'Linkin Park',
        );
        expect(best?.artworkUrl, 'https://img/one.jpg');
      },
    );

    test('closestMatch never picks a cover from another artist', () {
      const candidates = <CoverCandidate>[
        CoverCandidate(
          title: 'Hybrid Theory',
          artist: 'Karaoke Kings',
          artworkUrl: 'https://img/karaoke.jpg',
        ),
        CoverCandidate(
          title: 'Hybrid Theory',
          artist: 'Linkin Park Tribute',
          artworkUrl: 'https://img/tribute.jpg',
        ),
        CoverCandidate(
          title: 'Hybrid Theory',
          artist: 'Linkin Karaoke',
          artworkUrl: 'https://img/linkin-karaoke.jpg',
        ),
      ];
      expect(
        service.closestMatch(
          candidates: candidates,
          wantedTitle: 'Hybrid Theory',
          wantedArtist: 'Linkin Park',
        ),
        isNull,
      );
    });

    test('closestMatch prefers the real artist over a karaoke album', () {
      const candidates = <CoverCandidate>[
        CoverCandidate(
          title: 'Hybrid Theory',
          artist: 'Linkin Karaoke',
          artworkUrl: 'https://img/linkin-karaoke.jpg',
        ),
        CoverCandidate(
          title: 'Meteora',
          artist: 'Linkin Park',
          artworkUrl: 'https://img/meteora.jpg',
        ),
      ];
      final best = service.closestMatch(
        candidates: candidates,
        wantedTitle: 'Hybrid Theory',
        wantedArtist: 'Linkin Park',
      );
      expect(best?.artworkUrl, 'https://img/meteora.jpg');
    });

    test('a missing exact song falls back to the closest song cover', () async {
      final requests = <Uri>[];
      final downloads = <String>[];
      final bytes = Uint8List.fromList(<int>[1, 2, 3]);
      final lookup = CoverLookupService(
        delay: (_) async {},
        fetchJson: (uri) async {
          requests.add(uri);
          if (uri.host == 'itunes.apple.com' &&
              uri.queryParameters['entity'] == 'song') {
            return <String, dynamic>{
              'results': <Map<String, Object>>[
                <String, Object>{
                  'trackName': 'Forgotten Demo',
                  'artistName': 'Some Other Band',
                  'artworkUrl100': 'https://img/other/100x100bb.jpg',
                },
                <String, Object>{
                  'trackName': 'In the End',
                  'artistName': 'Linkin Park',
                  'artworkUrl100': 'https://img/meteora/100x100bb.jpg',
                },
                <String, Object>{
                  'trackName': 'Numb',
                  'artistName': 'Linkin Park',
                  'artworkUrl100': 'https://img/numb/100x100bb.jpg',
                },
              ],
            };
          }
          return <String, dynamic>{'results': <Object>[], 'data': <Object>[]};
        },
        fetchImage: (url) async {
          downloads.add(url);
          return bytes;
        },
      );
      addTearDown(lookup.dispose);

      final result = await lookup.lookup(
        artist: 'Linkin Park',
        trackTitle: 'Forgotten Demo',
      );
      expect(result, bytes);
      expect(downloads, <String>['https://img/meteora/600x600bb.jpg']);
      expect(
        requests.map((uri) => uri.host),
        containsAll(<String>['itunes.apple.com', 'api.deezer.com']),
      );
      // The fallback reuses the hits of the first round: one search per
      // catalogue, no repeated query.
      expect(requests, hasLength(2));
    });

    test(
      'a song that is not listed falls back to the artist\'s album',
      () async {
        final requests = <Uri>[];
        final downloads = <String>[];
        final lookup = CoverLookupService(
          delay: (_) async {},
          fetchJson: (uri) async {
            requests.add(uri);
            final albumSearch = uri.queryParameters['entity'] == 'album';
            if (uri.host == 'itunes.apple.com' && albumSearch) {
              if (uri.queryParameters['term'] == 'Linkin Park') {
                // The artist album search returns several albums by the artist.
                return <String, dynamic>{
                  'results': <Map<String, Object>>[
                    <String, Object>{
                      'collectionName': 'Hybrid Theory',
                      'artistName': 'Linkin Park',
                      'artworkUrl100': 'https://img/hybrid/100x100bb.jpg',
                    },
                    <String, Object>{
                      'collectionName': 'Meteora',
                      'artistName': 'Linkin Park',
                      'artworkUrl100': 'https://img/meteora/100x100bb.jpg',
                    },
                    <String, Object>{
                      'collectionName': 'Hybrid Theory',
                      'artistName': 'Tribute Band',
                      'artworkUrl100': 'https://img/tribute/100x100bb.jpg',
                    },
                  ],
                };
              }
              return <String, dynamic>{'results': <Object>[]};
            }
            return <String, dynamic>{'results': <Object>[], 'data': <Object>[]};
          },
          fetchImage: (url) async {
            downloads.add(url);
            return Uint8List.fromList(<int>[9]);
          },
        );
        addTearDown(lookup.dispose);

        // The exact album lookup misses; the artist album search then finds
        // the matching album.
        final bytes = await lookup.lookup(
          artist: 'Linkin Park',
          albumTitle: 'Hybrid Theory',
          trackTitle: 'Papercut',
        );
        expect(bytes, isNotNull);
        expect(downloads.last, 'https://img/hybrid/600x600bb.jpg');
        final artistSearch = requests.last;
        expect(artistSearch.queryParameters['entity'], 'album');
        expect(artistSearch.queryParameters['attribute'], 'artistTerm');
        expect(artistSearch.queryParameters['term'], 'Linkin Park');

        // An album the artist never released takes the artist's first album
        // in relevance order, never the tribute band.
        final second = await lookup.lookup(
          artist: 'Linkin Park',
          albumTitle: 'Lost Album',
          trackTitle: 'Lost Song',
        );
        expect(second, isNotNull);
        expect(downloads.last, 'https://img/hybrid/600x600bb.jpg');
      },
    );

    test('a confident match is used without a fallback request', () async {
      final requests = <Uri>[];
      final downloads = <String>[];
      final lookup = CoverLookupService(
        delay: (_) async {},
        fetchJson: (uri) async {
          requests.add(uri);
          return <String, dynamic>{
            'results': <Map<String, Object>>[
              <String, Object>{
                'collectionName': 'Hybrid Theory',
                'artistName': 'Linkin Park',
                'artworkUrl100': 'https://img/hybrid/100x100bb.jpg',
              },
            ],
          };
        },
        fetchImage: (url) async {
          downloads.add(url);
          return Uint8List.fromList(<int>[4]);
        },
      );
      addTearDown(lookup.dispose);

      final bytes = await lookup.lookup(
        artist: 'Linkin Park',
        albumTitle: 'Hybrid Theory (Deluxe Edition)',
        trackTitle: 'Papercut',
      );
      expect(bytes, isNotNull);
      expect(requests, hasLength(1));
      expect(downloads, <String>['https://img/hybrid/600x600bb.jpg']);
    });

    test(
      'a definitive miss stays a miss and network trouble is reported',
      () async {
        final empty = CoverLookupService(
          delay: (_) async {},
          fetchJson: (uri) async => uri.host == 'itunes.apple.com'
              ? <String, dynamic>{'results': <Object>[]}
              : <String, dynamic>{'data': <Object>[]},
          fetchImage: (_) async => null,
        );
        addTearDown(empty.dispose);
        expect(
          await empty.lookup(
            artist: 'Linkin Park',
            albumTitle: 'Lost Album',
            trackTitle: 'Lost Song',
          ),
          isNull,
        );

        final down = CoverLookupService(
          delay: (_) async {},
          fetchJson: (_) async => throw Exception('offline'),
          fetchImage: (_) async => null,
        );
        addTearDown(down.dispose);
        await expectLater(
          down.lookup(
            artist: 'Linkin Park',
            albumTitle: 'Hybrid Theory',
            trackTitle: 'Papercut',
          ),
          throwsA(isA<CoverLookupUnavailable>()),
        );
      },
    );
  });

  group('Design settings dialog', () {
    testWidgets(
      'switches between Minimal and Classic, updates the layout and moves with the mouse',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1200, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final storage = AppStorage();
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

        // The Last.fm section is removed from the settings.
        expect(find.text('Last.fm'), findsNothing);
        expect(
          find.byKey(const ValueKey<String>('lastfm-connect')),
          findsNothing,
        );
        expect(find.text('Design'), findsOneWidget);
        // The Liquid glass controls are gone; Minimal is the default design.
        expect(find.text('Glass strength'), findsNothing);
        expect(find.text('Animated background'), findsNothing);
        expect(find.byType(BackdropFilter), findsNothing);
        expect(settings.uiDesign, UiDesign.minimal);
        expect(AppLook.minimal, isTrue);
        expect(AppLook.panelRadius, AppRadii.minimalPanel);
        expect(AppColors.surface.a, 1.0);

        Future<void> tapKey(String key) async {
          final finder = find.byKey(ValueKey<String>(key));
          await tester.ensureVisible(finder);
          await pumpDialogFrames(tester);
          await tester.tap(finder);
          await pumpDialogFrames(tester);
        }

        await tapKey('design-classic');
        expect(settings.uiDesign, UiDesign.classic);
        expect(AppLook.minimal, isFalse);
        expect(AppLook.panelRadius, AppRadii.panel);
        expect(AppColors.surface, const Color(0xFF181F1B));
        expect(tester.takeException(), isNull);

        await tapKey('design-minimal');
        expect(settings.uiDesign, UiDesign.minimal);
        expect(AppLook.minimal, isTrue);
        expect(AppLook.circular(16), BorderRadius.circular(24));
        expect(AppColors.surface.a, 1.0);
        expect(find.byType(BackdropFilter), findsNothing);

        await tapKey('accent-glow-toggle');
        expect(settings.accentGlow, isTrue);
        expect(AppLook.accentGlow, isTrue);

        await tapKey('segment-TextSize.large');
        expect(settings.textSize, TextSize.large);
        expect(AppLook.textScale, TextSize.large.factor);

        await tapKey('segment-ListSpacing.compact');
        expect(settings.listSpacing, ListSpacing.compact);
        expect(AppLook.rowHeight, 46);
        expect(tester.takeException(), isNull);

        // Music pulse controls update the settings and dim when switched off.
        expect(find.text('Music pulse'), findsOneWidget);
        await tapKey('audio-pulse-toggle');
        expect(settings.audioReactive, isFalse);
        expect(AppLook.audioReactive, isFalse);
        expect(
          tester
              .widget<Slider>(
                find.byKey(const ValueKey<String>('audio-pulse-strength')),
              )
              .onChanged,
          isNull,
        );
        await tapKey('audio-pulse-toggle');
        expect(settings.audioReactive, isTrue);
        expect(AppLook.audioReactive, isTrue);

        final smoothness = find.byKey(
          const ValueKey<String>('audio-pulse-smoothness'),
        );
        await tester.ensureVisible(smoothness);
        await pumpDialogFrames(tester);
        final beforeSmoothness = settings.audioPulseSmoothness;
        await tester.drag(smoothness, const Offset(60, 0));
        await pumpDialogFrames(tester);
        expect(settings.audioPulseSmoothness, greaterThan(beforeSmoothness));
        expect(AppLook.audioPulseSmoothness, settings.audioPulseSmoothness);
        final beats = find.byKey(const ValueKey<String>('audio-pulse-beats'));
        await tester.ensureVisible(beats);
        await pumpDialogFrames(tester);
        final beforeBeats = settings.audioPulseBeatSensitivity;
        await tester.drag(beats, const Offset(-60, 0));
        await pumpDialogFrames(tester);
        expect(settings.audioPulseBeatSensitivity, lessThan(beforeBeats));
        expect(
          AppLook.audioPulseBeatSensitivity,
          settings.audioPulseBeatSensitivity,
        );
        expect(tester.takeException(), isNull);

        // Drag the window with the mouse by its header.
        final handle = find.byKey(
          const ValueKey<String>('settings-drag-handle'),
        );
        final panel = find.byKey(const ValueKey<String>('settings-panel'));
        final before = tester.getTopLeft(panel);
        final gesture = await tester.startGesture(
          tester.getCenter(handle),
          kind: PointerDeviceKind.mouse,
        );
        for (var i = 0; i < 6; i++) {
          await gesture.moveBy(const Offset(-15, 0));
          await tester.pump();
        }
        await gesture.up();
        await pumpDialogFrames(tester);
        final after = tester.getTopLeft(panel);
        expect(after.dx, closeTo(before.dx - 90, 2));
        expect(after.dy, closeTo(before.dy, 1.5));

        // A drag far past the edge stops at the screen border.
        await tester.drag(
          handle,
          const Offset(4000, 0),
          kind: PointerDeviceKind.mouse,
        );
        await pumpDialogFrames(tester);
        final right = tester.getTopRight(panel);
        expect(right.dx, lessThanOrEqualTo(1200 - 8 + 0.5));
        expect(find.byType(SettingsDialog), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('Music pulse settings dialog', () {
    testWidgets('fits the phone layout and saves a slider drag', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final storage = AppStorage();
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

      final smoothness = find.byKey(
        const ValueKey<String>('audio-pulse-smoothness'),
      );
      await tester.ensureVisible(smoothness);
      await pumpDialogFrames(tester);
      expect(find.text('Music pulse'), findsOneWidget);
      final before = settings.audioPulseSmoothness;
      await tester.drag(smoothness, const Offset(70, 0));
      await pumpDialogFrames(tester);
      expect(settings.audioPulseSmoothness, greaterThan(before));
      expect(AppLook.audioPulseSmoothness, settings.audioPulseSmoothness);

      await tester.pump(const Duration(milliseconds: 300));
      await tester.runAsync(() async {
        await pumpEventQueue();
        final stored = await storage.loadAppSettings();
        expect(
          stored!.audioPulseSmoothness,
          closeTo(settings.audioPulseSmoothness, 0.0001),
        );
      });

      final beats = find.byKey(const ValueKey<String>('audio-pulse-beats'));
      await tester.ensureVisible(beats);
      await pumpDialogFrames(tester);
      expect(beats, findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('shows a live glow preview that follows the pulse sliders', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1200, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final storage = AppStorage();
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

      final preview = find.byKey(const ValueKey<String>('audio-pulse-preview'));
      expect(preview, findsOneWidget);
      await tester.ensureVisible(preview);
      await pumpDialogFrames(tester);
      expect(find.text('Pulse preview'), findsOneWidget);

      final pulseFinder = find.descendant(
        of: preview,
        matching: find.byType(NowPlayingPulse),
      );
      expect(pulseFinder, findsOneWidget);
      NowPlayingPulse pulse() => tester.widget<NowPlayingPulse>(pulseFinder);
      final state = tester.state<NowPlayingPulseState>(pulseFinder);
      expect(pulse().tuning?.reactive, isTrue);
      expect(pulse().tuning?.strength, closeTo(0.7, 0.0001));
      expect(pulse().tuning?.smoothness, closeTo(0.4, 0.0001));
      expect(pulse().tuning?.beatSensitivity, closeTo(0.5, 0.0001));
      expect(state.isPulsing, isTrue);

      // The built-in demo beats start the live reaction without audio capture.
      await tester.pump(const Duration(milliseconds: 40));
      await tester.pump(const Duration(milliseconds: 40));
      expect(state.isAudioLive, isTrue);

      // Slider callbacks receive the 0..100 slider value.
      Future<void> setSlider(String key, double percent) async {
        final finder = find.byKey(ValueKey<String>(key));
        await tester.ensureVisible(finder);
        await tester.pump(const Duration(milliseconds: 40));
        tester.widget<Slider>(finder).onChanged!(percent);
        await tester.pump(const Duration(milliseconds: 40));
      }

      // Each slider changes the tuning of the same pulse code at once.
      await setSlider('audio-pulse-strength', 95);
      expect(pulse().tuning?.strength, closeTo(0.95, 0.0001));
      expect(state.reactionGain, closeTo(0.95 / 0.7, 0.001));
      await setSlider('audio-pulse-smoothness', 80);
      expect(pulse().tuning?.smoothness, closeTo(0.8, 0.0001));
      expect(
        state.levelSmoothingSeconds,
        closeTo(AudioPulseTuning.levelSmoothingSeconds(0.8), 1e-9),
      );
      expect(state.beatDecay, AudioPulseTuning.beatDecay(0.8));
      await setSlider('audio-pulse-beats', 90);
      expect(pulse().tuning?.beatSensitivity, closeTo(0.9, 0.0001));
      await tester.pump(const Duration(milliseconds: 40));
      expect(state.isAudioLive, isTrue);

      // Switching the reaction off turns the preview into calm breathing.
      final toggle = find.byKey(const ValueKey<String>('audio-pulse-toggle'));
      await tester.ensureVisible(toggle);
      await pumpDialogFrames(tester);
      await tester.tap(toggle);
      await pumpDialogFrames(tester);
      expect(settings.audioReactive, isFalse);
      expect(pulse().tuning?.reactive, isFalse);
      expect(state.isAudioLive, isFalse);
      expect(state.audioLevel, 0);
      expect(state.isPulsing, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'shows whether the pulse listens to this device or breathes calmly',
      (tester) async {
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(_pulseAudioChannel, (call) async {
          if (call.method == 'audioCaptureAccess') return 'listening';
          return null;
        });
        addTearDown(
          () => messenger.setMockMethodCallHandler(_pulseAudioChannel, null),
        );
        final source = NativeAudioAnalysisSource(
          channel: _pulseAudioChannel,
          available: true,
        );
        addTearDown(source.dispose);
        final settings = await _pumpPulseDialog(tester, capture: source);

        String title() => tester
            .widget<Text>(
              find.byKey(const ValueKey<String>('audio-pulse-status-title')),
            )
            .data!;
        String detail() => tester
            .widget<Text>(
              find.byKey(const ValueKey<String>('audio-pulse-status-detail')),
            )
            .data!;
        const retryKey = ValueKey<String>('audio-pulse-retry');

        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('audio-pulse-status')),
        );
        await pumpDialogFrames(tester);
        expect(title(), 'Listening to this device');
        expect(detail(), 'The pulse follows the audio this device plays.');
        expect(find.byKey(retryKey), findsNothing);

        final toggle = find.byKey(const ValueKey<String>('audio-pulse-toggle'));
        await tester.ensureVisible(toggle);
        await pumpDialogFrames(tester);
        await tester.tap(toggle);
        await pumpDialogFrames(tester);
        expect(settings.audioReactive, isFalse);
        expect(title(), 'Calm breathing');
        expect(detail(), 'Reaction to music is off.');

        await tester.tap(toggle);
        await pumpDialogFrames(tester);
        expect(title(), 'Listening to this device');

        final strength = find.byKey(
          const ValueKey<String>('audio-pulse-strength'),
        );
        await tester.ensureVisible(strength);
        await pumpDialogFrames(tester);
        tester.widget<Slider>(strength).onChanged!(0);
        await pumpDialogFrames(tester);
        expect(title(), 'Calm breathing');
        expect(detail(), 'Strength is at 0 %.');

        // At 0 % strength the access state does not matter and no retry shows.
        await _pushAudioStatus('denied');
        await pumpDialogFrames(tester);
        expect(detail(), 'Strength is at 0 %.');
        expect(find.byKey(retryKey), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('offers a retry button when audio access was denied', (
      tester,
    ) async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final calls = <MethodCall>[];
      var status = 'needsAccess';
      messenger.setMockMethodCallHandler(_pulseAudioChannel, (call) async {
        calls.add(call);
        if (call.method == 'audioCaptureAccess') return status;
        if (call.method == 'retryAudioCaptureAccess') {
          // Android has the microphone permission, but the screen capture
          // consent is only asked when the next capture session starts.
          status = 'needsConsent';
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(_pulseAudioChannel, null),
      );
      final source = NativeAudioAnalysisSource(
        channel: _pulseAudioChannel,
        available: true,
      );
      addTearDown(source.dispose);
      // The phone width also checks that the retry button does not overflow.
      await _pumpPulseDialog(
        tester,
        capture: source,
        size: const Size(390, 844),
      );

      String title() => tester
          .widget<Text>(
            find.byKey(const ValueKey<String>('audio-pulse-status-title')),
          )
          .data!;
      String detail() => tester
          .widget<Text>(
            find.byKey(const ValueKey<String>('audio-pulse-status-detail')),
          )
          .data!;
      const retryKey = ValueKey<String>('audio-pulse-retry');

      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('audio-pulse-status')),
      );
      await pumpDialogFrames(tester);
      expect(title(), 'Calm breathing');
      expect(detail(), 'Android asks for audio access when music starts.');
      expect(find.byKey(retryKey), findsNothing);

      await _pushAudioStatus('needsConsent');
      await pumpDialogFrames(tester);
      expect(title(), 'Calm breathing');
      expect(detail(), 'Android asks for screen capture when music starts.');
      expect(find.byKey(retryKey), findsNothing);

      await _pushAudioStatus('denied');
      await pumpDialogFrames(tester);
      expect(title(), 'Calm breathing');
      expect(detail(), 'Audio access was denied.');
      final retry = find.byKey(retryKey);
      expect(retry, findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.ensureVisible(retry);
      await pumpDialogFrames(tester);
      await tester.tap(retry);
      await pumpDialogFrames(tester);
      final retryCall = calls.lastWhere(
        (call) => call.method == 'retryAudioCaptureAccess',
      );
      expect(retryCall.arguments, <String, Object?>{'language': 'en'});
      // The retry cleared the denial, but the pulse does not listen until the
      // screen capture consent for a session is granted.
      expect(title(), 'Calm breathing');
      expect(detail(), 'Android asks for screen capture when music starts.');
      expect(find.byKey(retryKey), findsNothing);

      await _pushAudioStatus('listening');
      await pumpDialogFrames(tester);
      expect(title(), 'Listening to this device');
      expect(detail(), 'The pulse follows the audio this device plays.');
      expect(find.byKey(retryKey), findsNothing);

      // A permanently denied microphone prompt points to the app settings.
      const openSettingsKey = ValueKey<String>('audio-pulse-open-settings');
      await _pushAudioStatus('deniedPermanently');
      await pumpDialogFrames(tester);
      expect(title(), 'Calm breathing');
      expect(
        detail(),
        'Microphone access is off. Allow it in the app settings.',
      );
      final openSettings = find.byKey(openSettingsKey);
      expect(openSettings, findsOneWidget);
      expect(find.byKey(retryKey), findsNothing);
      await tester.ensureVisible(openSettings);
      await pumpDialogFrames(tester);
      await tester.tap(openSettings);
      await pumpDialogFrames(tester);
      expect(tester.takeException(), isNull);

      // A device without audio capture falls back to calm breathing.
      await _pushAudioStatus('unavailable');
      await pumpDialogFrames(tester);
      expect(title(), 'Calm breathing');
      expect(detail(), 'Audio capture is not available on this device.');
      expect(find.byKey(retryKey), findsNothing);
      expect(find.byKey(openSettingsKey), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('Now Playing settings icon', () {
    testWidgets('opens the settings dialog from Now Playing', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final player = PlayerController(FakePlaybackEngine());
      addTearDown(player.dispose);
      await player.ready;
      await player.playTracks(<Track>[
        Track(
          path: 'C:/music/alpha.mp3',
          title: 'Alpha',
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
        ),
      ]);
      final settings = SettingsController(storage: AppStorage());
      final library = LibraryController(autoFetchOnlineCovers: false);
      addTearDown(settings.dispose);
      addTearDown(library.dispose);

      await tester.pumpWidget(
        MultiProvider(
          providers: <ChangeNotifierProvider<dynamic>>[
            ChangeNotifierProvider<PlayerController>.value(value: player),
            ChangeNotifierProvider<LibraryController>.value(value: library),
            ChangeNotifierProvider<SettingsController>.value(value: settings),
            ChangeNotifierProvider<PlaybackSourceController>(
              create: (_) => PlaybackSourceController(),
            ),
            ChangeNotifierProvider<LastfmController>(
              create: (_) => LastfmController(),
            ),
          ],
          child: MaterialApp(
            theme: buildAppTheme(),
            home: const NowPlayingView(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);

      final icon = find.byKey(const ValueKey<String>('now-playing-settings'));
      expect(icon, findsOneWidget);
      expect(find.byTooltip('Settings'), findsOneWidget);
      await tester.tap(icon);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(SettingsDialog), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Library recent history', () {
    test('stores YouTube and local recents and clears them', () async {
      final storage = AppStorage();
      final youtube = Track(
        path: 'youtube:vid12345678',
        title: 'YouTube-Lied',
        artist: 'Kanal',
        albumTag: null,
        albumArtistTag: null,
        coverPath: null,
        duration: const Duration(minutes: 4),
        year: null,
        trackNumber: null,
        discNumber: null,
        genre: 'YouTube',
        sizeBytes: 0,
        modifiedAt: DateTime(2024, 1, 1),
        rootFolder: 'YouTube',
        youtubeId: 'vid12345678',
        imageUrl: 'https://i.ytimg.com/vi/vid12345678/hqdefault.jpg',
      );
      final local = Track(
        path: 'C:/Musik/lokal.mp3',
        title: 'Lokales Lied',
        artist: 'Künstler',
        albumTag: 'Album',
        albumArtistTag: 'Künstler',
        coverPath: null,
        duration: const Duration(minutes: 3),
        year: 2024,
        trackNumber: 1,
        discNumber: 1,
        genre: null,
        sizeBytes: 1024,
        modifiedAt: DateTime(2024, 1, 1),
        rootFolder: 'C:/Musik',
      );
      await storage.saveFolders(const <String>[]);

      final library = LibraryController(storage: storage);
      addTearDown(library.dispose);
      await library.initialize();

      library.markPlayed(local);
      library.markPlayed(youtube);
      // The local entry is only resolved against the scanned library, which
      // is empty here; the YouTube entry is self-contained.
      expect(library.recentTracks.map((t) => t.title), <String>[
        'YouTube-Lied',
      ]);
      await pumpEventQueue();

      final stored = await storage.loadRecentTracks();
      expect(stored.map((t) => t.title), <String>[
        'YouTube-Lied',
        'Lokales Lied',
      ]);

      library.markPlayed(youtube);
      await pumpEventQueue();
      expect((await storage.loadRecentTracks()).map((t) => t.title), <String>[
        'YouTube-Lied',
        'Lokales Lied',
      ]);

      library.clearRecent();
      await pumpEventQueue();
      expect(library.recentTracks, isEmpty);
      expect(await storage.loadRecentTracks(), isEmpty);

      // A fresh controller loads the stored YouTube history.
      library.markPlayed(youtube);
      await pumpEventQueue();
      final restored = LibraryController(storage: storage);
      addTearDown(restored.dispose);
      await restored.initialize();
      expect(restored.recentTracks.single.youtubeId, 'vid12345678');
    });

    test(
      'clearing the history removes the migrated legacy list for good',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{
          'flutter.mycadence.recent.v1': <String>[
            'C:/Musik/Alt.mp3',
            'C:/Musik/Alt2.mp3',
          ],
        });
        final temp = await Directory.systemTemp.createTemp(
          'mycadence_legacy_test',
        );
        addTearDown(() => temp.delete(recursive: true));
        final storage = AppStorage(supportDirectory: () async => temp);
        await storage.saveFolders(<String>[temp.path]);
        final tracks = <Track>[
          _albumTrack('Alt', 'Album A', 'Künstler', DateTime(2024, 1, 1)),
          _albumTrack('Alt2', 'Album B', 'Künstler', DateTime(2024, 1, 2)),
        ];
        final library = LibraryController(
          storage: storage,
          scanner: _FakeScanner(tracks),
          coverLookup: _FakeCoverLookup((_, _) async => null),
          autoFetchOnlineCovers: false,
        );
        addTearDown(library.dispose);
        await library.initialize();
        await pumpEventQueue();

        expect(
          library.recentTracks.map((track) => track.title),
          containsAll(<String>['Alt', 'Alt2']),
        );
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getStringList('mycadence.recent.v1'), isNull);

        library.clearRecent();
        await pumpEventQueue();
        expect(library.recentTracks, isEmpty);
        expect(prefs.getStringList('mycadence.recent.v1'), isNull);

        // A fresh controller must not bring the old entries back.
        final restored = LibraryController(
          storage: storage,
          scanner: _FakeScanner(tracks),
          coverLookup: _FakeCoverLookup((_, _) async => null),
          autoFetchOnlineCovers: false,
        );
        addTearDown(restored.dispose);
        await restored.initialize();
        await pumpEventQueue();
        expect(restored.recentTracks, isEmpty);
        expect(prefs.getStringList('mycadence.recent.v1'), isNull);
      },
    );
  });

  group('Online cover fetching', () {
    test('stores covers but does not cache network failures as misses', () async {
      final temp = await Directory.systemTemp.createTemp(
        'mycadence_cover_test',
      );
      addTearDown(() => temp.delete(recursive: true));
      final storage = AppStorage(supportDirectory: () async => temp);
      await storage.saveFolders(<String>[temp.path]);
      final tracks = <Track>[
        _albumTrack('Eins', 'Album Eins', 'Künstler A', DateTime(2024, 2, 1)),
        _albumTrack('Zwei', 'Album Zwei', 'Künstler B', DateTime(2024, 1, 1)),
      ];
      final coverBytes = Uint8List.fromList(List<int>.filled(32, 7));
      final lookup = _FakeCoverLookup((artist, album) async {
        if (album == 'Album Eins') return coverBytes;
        throw const CoverLookupUnavailable();
      });
      final library = LibraryController(
        storage: storage,
        scanner: _FakeScanner(tracks),
        coverLookup: lookup,
        coverThrottle: Duration.zero,
      );
      addTearDown(library.dispose);
      await library.initialize();
      await _waitUntil(
        () => !library.isFetchingCovers && library.onlineCoverCount == 1,
      );

      // Album Eins got its cover, Album Zwei hit a network error.
      expect(lookup.calls, 2);
      expect(library.onlineCoverCount, 1);
      expect(library.missingCoverCount, 1);
      expect(await storage.loadOnlineCovers(), hasLength(1));
      expect(await storage.loadOnlineCoverMisses(), isEmpty);
      final eins = library.albums.firstWhere((a) => a.title == 'Album Eins');
      expect(eins.coverPath, isNotNull);
      expect(File(eins.coverPath!).existsSync(), isTrue);
      final zwei = library.albums.firstWhere((a) => a.title == 'Album Zwei');

      // A definitive no-match from the catalogue is stored as a miss.
      lookup.handler = (_, _) async => null;
      await library.fetchMissingCovers(retryMisses: true);
      final misses = await storage.loadOnlineCoverMisses();
      expect(misses, contains(zwei.id));
      expect(library.missingCoverCount, 1);

      // A fresh controller trusts the stored miss and skips the lookup.
      final freshLookup = _FakeCoverLookup((_, _) async => null);
      final fresh = LibraryController(
        storage: storage,
        scanner: _FakeScanner(tracks),
        coverLookup: freshLookup,
        coverThrottle: Duration.zero,
      );
      addTearDown(fresh.dispose);
      await fresh.initialize();
      await pumpEventQueue();
      expect(freshLookup.calls, 0);
      expect(fresh.missingCoverCount, 1);

      // "Jetzt suchen" retries the miss and succeeds once the network is back.
      lookup.handler = (_, _) async => coverBytes;
      await library.fetchMissingCovers(retryMisses: true);
      expect(library.missingCoverCount, 0);
      expect(library.onlineCoverCount, 2);
      expect((await storage.loadOnlineCovers()), hasLength(2));
    });
  });
}

double _channelSpread(Color color) {
  final values = <double>[color.r, color.g, color.b]..sort();
  return values.last - values.first;
}

Track _albumTrack(
  String title,
  String album,
  String artist,
  DateTime modifiedAt,
) {
  return Track(
    path: 'C:/Musik/$title.mp3',
    title: title,
    artist: artist,
    albumTag: album,
    albumArtistTag: artist,
    coverPath: null,
    duration: const Duration(minutes: 3),
    year: 2024,
    trackNumber: 1,
    discNumber: 1,
    genre: null,
    sizeBytes: 1024,
    modifiedAt: modifiedAt,
    rootFolder: 'C:/Musik',
  );
}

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

class _FakeCoverLookup extends CoverLookupService {
  _FakeCoverLookup(this.handler);

  Future<Uint8List?> Function(String artist, String? album) handler;
  int calls = 0;

  @override
  Future<Uint8List?> lookup({
    required String artist,
    String? albumTitle,
    required String trackTitle,
  }) {
    calls++;
    return handler(artist, albumTitle ?? trackTitle);
  }
}

Future<void> _waitUntil(bool Function() condition) async {
  for (var i = 0; i < 300 && !condition(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  expect(condition(), isTrue);
}
