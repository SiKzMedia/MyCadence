import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mycadence/core/app_theme.dart';
import 'package:mycadence/models/app_settings.dart';
import 'package:mycadence/models/track.dart';
import 'package:mycadence/state/library_controller.dart';
import 'package:mycadence/state/playback_source_controller.dart';
import 'package:mycadence/state/player_controller.dart';
import 'package:mycadence/ui/widgets/now_playing_cover.dart';
import 'package:mycadence/ui/widgets/now_playing_view.dart';

import 'support/fake_playback_engine.dart';

const Key _rotationKey = Key('now-playing-cover-rotation');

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

/// Minimal library stub: Now Playing only asks for the favourite flag.
class _FakeLibrary extends ChangeNotifier implements LibraryController {
  @override
  bool isFavorite(Track track) => false;

  @override
  void toggleFavorite(Track track) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<PlayerController> _player() async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final player = PlayerController(FakePlaybackEngine());
  addTearDown(player.dispose);
  await player.ready;
  await player.playTracks(<Track>[_track('Alpha')]);
  expect(player.playing, isTrue);
  return player;
}

Future<void> _pumpView(
  WidgetTester tester,
  PlayerController player, {
  bool reduceSystemMotion = false,
}) async {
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
            size: const Size(1400, 900),
            disableAnimations: reduceSystemMotion,
          ),
          child: const NowPlayingView(),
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

  testWidgets('round cover rotates only while playing in Now Playing', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    AppLook.coverShape = CoverShape.circle;
    final player = await _player();
    await _pumpView(tester, player);

    final rotation = find.byKey(_rotationKey);
    expect(rotation, findsOneWidget);
    double turns() => tester.widget<RotationTransition>(rotation).turns.value;
    final before = turns();
    await tester.pump(const Duration(seconds: 2));
    final spinning = turns();
    expect(spinning, greaterThan(before));

    // Pausing stops the cover at its current angle.
    await player.togglePlay();
    await tester.pump();
    expect(player.playing, isFalse);
    final pausedAt = turns();
    await tester.pump(const Duration(seconds: 2));
    expect(turns(), pausedAt);

    // Resuming continues from the paused angle.
    await player.togglePlay();
    await tester.pump();
    expect(player.playing, isTrue);
    await tester.pump(const Duration(seconds: 2));
    expect(turns(), greaterThan(pausedAt));
    expect(tester.takeException(), isNull);
  });

  testWidgets('other cover shapes do not rotate', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    AppLook.coverShape = CoverShape.rounded;
    final player = await _player();
    await _pumpView(tester, player);
    expect(find.byKey(_rotationKey), findsNothing);

    await tester.pumpWidget(const SizedBox());
    AppLook.coverShape = CoverShape.square;
    await _pumpView(tester, player);
    expect(find.byKey(_rotationKey), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the round cover in the player bar does not rotate', (
    tester,
  ) async {
    AppLook.coverShape = CoverShape.circle;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: const Scaffold(
          body: Center(
            child: NowPlayingCoverButton(
              seed: 'Alpha',
              size: 64,
              radius: BorderRadius.all(Radius.circular(8)),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byKey(_rotationKey), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('round cover stays still when animations are disabled', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    AppLook.coverShape = CoverShape.circle;
    AppMotion.enabled = false;
    final player = await _player();
    await _pumpView(tester, player);

    final rotation = find.byKey(_rotationKey);
    expect(rotation, findsOneWidget);
    double turns() => tester.widget<RotationTransition>(rotation).turns.value;
    expect(turns(), 0);
    await tester.pump(const Duration(seconds: 2));
    expect(turns(), 0);

    // The system reduce-motion setting stops the rotation as well.
    await tester.pumpWidget(const SizedBox());
    AppMotion.enabled = true;
    await _pumpView(tester, player, reduceSystemMotion: true);
    expect(turns(), 0);
    await tester.pump(const Duration(seconds: 2));
    expect(turns(), 0);
    expect(tester.takeException(), isNull);
  });
}
