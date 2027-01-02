import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mycadence/core/app_theme.dart';
import 'package:mycadence/models/track.dart';
import 'package:mycadence/state/library_controller.dart';
import 'package:mycadence/state/playback_source_controller.dart';
import 'package:mycadence/state/player_controller.dart';
import 'package:mycadence/ui/widgets/now_playing_view.dart';

import 'support/fake_playback_engine.dart';

/// Minimal library stub: Now Playing only asks for the favourite flag.
class _FakeLibrary extends ChangeNotifier implements LibraryController {
  @override
  bool isFavorite(Track track) => false;

  @override
  void toggleFavorite(Track track) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Track _track(String title) {
  return Track(
    path: 'C:/music/${title.toLowerCase()}.mp3',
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

/// Opens Now Playing through its real dialog route, with the system insets of
/// a phone that draws under the status bar, notch and gesture bar.
Future<void> _openNowPlaying(
  WidgetTester tester, {
  required Size size,
  required EdgeInsets insets,
  required bool playing,
  double? textScale,
  NowPlayingView? directView,
}) async {
  // Set the view size so both the layout and MediaQuery see the screen size.
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final player = PlayerController(FakePlaybackEngine());
  addTearDown(player.dispose);
  await player.ready;
  if (playing) {
    await player.playTracks(<Track>[_track('Alpha')]);
  }
  final library = _FakeLibrary();
  addTearDown(library.dispose);

  await tester.pumpWidget(
    MultiProvider(
      providers: <ChangeNotifierProvider<dynamic>>[
        ChangeNotifierProvider<PlayerController>.value(value: player),
        ChangeNotifierProvider<LibraryController>.value(value: library),
        ChangeNotifierProvider<PlaybackSourceController>(
          create: (_) => PlaybackSourceController(),
        ),
      ],
      child: MaterialApp(
        theme: buildAppTheme(),
        builder: (context, child) {
          final media = MediaQuery.of(context);
          return MediaQuery(
            data: media.copyWith(
              padding: insets,
              viewPadding: insets,
              textScaler: textScale == null
                  ? media.textScaler
                  : TextScaler.linear(textScale),
            ),
            child: child ?? const SizedBox.shrink(),
          );
        },
        home:
            directView ??
            Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: TextButton(
                    key: const ValueKey<String>('open-now-playing'),
                    onPressed: () => unawaited(showNowPlaying(context)),
                    child: const Text('Open'),
                  ),
                ),
              ),
            ),
      ),
    ),
  );
  await tester.pump();
  if (directView != null) {
    await tester.pump(const Duration(milliseconds: 300));
    return;
  }
  await tester.tap(find.byKey(const ValueKey<String>('open-now-playing')));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'keeps the top row and bottom content clear of status and gesture bars',
    (tester) async {
      const size = Size(390, 844);
      const insets = EdgeInsets.only(top: 44, bottom: 34);
      await _openNowPlaying(tester, size: size, insets: insets, playing: true);

      // The glow still fills the whole screen, including behind the bars.
      final pulse = find.byKey(const ValueKey<String>('now-playing-pulse'));
      expect(pulse, findsOneWidget);
      expect(tester.getSize(pulse), size);

      // The top row starts below the status bar and notch.
      final settings = find.byKey(
        const ValueKey<String>('now-playing-settings'),
      );
      expect(settings, findsOneWidget);
      expect(
        tester.getTopLeft(settings).dy,
        greaterThanOrEqualTo(insets.top + 16),
      );
      final title = find.text('Now playing');
      expect(title, findsOneWidget);
      expect(tester.getTopLeft(title).dy, greaterThanOrEqualTo(insets.top));

      // The scroll view ends above the gesture bar.
      final scroll = find.byType(SingleChildScrollView);
      expect(scroll, findsOneWidget);
      expect(tester.getTopLeft(scroll).dy, insets.top);
      expect(tester.getBottomLeft(scroll).dy, size.height - insets.bottom);

      // Scrolled to the end, the last controls stay above the gesture bar.
      await tester.drag(scroll, const Offset(0, -3000));
      await tester.pump();
      // The last slider is the volume control at the bottom of the details.
      final volume = find.byType(Slider).last;
      expect(volume, findsOneWidget);
      expect(
        tester.getBottomLeft(volume).dy,
        lessThanOrEqualTo(size.height - insets.bottom - 32 + 0.5),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'keeps content inside left and right cutout insets in landscape',
    (tester) async {
      const size = Size(844, 390);
      const insets = EdgeInsets.only(left: 34, right: 34, top: 20, bottom: 16);
      await _openNowPlaying(tester, size: size, insets: insets, playing: true);

      final scroll = find.byType(SingleChildScrollView);
      expect(scroll, findsOneWidget);
      expect(tester.getTopLeft(scroll).dx, insets.left);
      expect(tester.getTopRight(scroll).dx, size.width - insets.right);
      expect(tester.getTopLeft(scroll).dy, insets.top);
      expect(tester.getBottomLeft(scroll).dy, size.height - insets.bottom);

      final settings = find.byKey(
        const ValueKey<String>('now-playing-settings'),
      );
      expect(settings, findsOneWidget);
      expect(
        tester.getTopRight(settings).dx,
        lessThanOrEqualTo(size.width - insets.right),
      );
      expect(tester.getTopLeft(settings).dy, greaterThanOrEqualTo(insets.top));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('keeps the wide layout clear of system bars on a large screen', (
    tester,
  ) async {
    const size = Size(1400, 900);
    const insets = EdgeInsets.fromLTRB(12, 28, 12, 24);
    await _openNowPlaying(tester, size: size, insets: insets, playing: true);

    final pulse = find.byKey(const ValueKey<String>('now-playing-pulse'));
    expect(pulse, findsOneWidget);
    expect(tester.getSize(pulse), size);

    final settings = find.byKey(const ValueKey<String>('now-playing-settings'));
    expect(settings, findsOneWidget);
    expect(
      tester.getTopLeft(settings).dy,
      greaterThanOrEqualTo(insets.top + 24),
    );
    expect(
      tester.getTopLeft(settings).dx,
      greaterThanOrEqualTo(insets.left + 56),
    );
    final close = find.byTooltip('Close (Esc)');
    expect(close, findsOneWidget);
    expect(
      tester.getTopRight(close).dx,
      lessThanOrEqualTo(size.width - insets.right - 56 + 0.5),
    );
    final cover = find.byKey(const ValueKey<String>('now-playing-cover'));
    expect(cover, findsOneWidget);
    final coverRect = tester.getRect(cover);
    expect(coverRect.left, greaterThanOrEqualTo(insets.left + 56));
    expect(coverRect.right, lessThanOrEqualTo(size.width - insets.right - 56));
    expect(tester.takeException(), isNull);
  });

  testWidgets('keeps the phone layout clear of insets with large text', (
    tester,
  ) async {
    const size = Size(390, 844);
    const insets = EdgeInsets.only(top: 44, bottom: 34);
    await _openNowPlaying(
      tester,
      size: size,
      insets: insets,
      playing: true,
      textScale: 1.3,
    );

    final settings = find.byKey(const ValueKey<String>('now-playing-settings'));
    expect(settings, findsOneWidget);
    expect(
      tester.getTopLeft(settings).dy,
      greaterThanOrEqualTo(insets.top + 16),
    );
    final scroll = find.byType(SingleChildScrollView);
    expect(scroll, findsOneWidget);
    expect(tester.getBottomLeft(scroll).dy, size.height - insets.bottom);

    await tester.drag(scroll, const Offset(0, -4000));
    await tester.pump();
    final volume = find.byType(Slider).last;
    expect(
      tester.getBottomLeft(volume).dy,
      lessThanOrEqualTo(size.height - insets.bottom - 32 + 0.5),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('keeps the inline lyrics card inside the safe area', (
    tester,
  ) async {
    const size = Size(390, 844);
    const insets = EdgeInsets.only(top: 44, bottom: 34);
    await _openNowPlaying(
      tester,
      size: size,
      insets: insets,
      playing: true,
      directView: NowPlayingView(lyricsLoader: (_) async => null),
    );

    final lyrics = find.byKey(const ValueKey<String>('now-playing-lyrics'));
    expect(lyrics, findsOneWidget);
    await tester.ensureVisible(lyrics);
    await tester.pump();
    await tester.tap(lyrics);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final area = find.byKey(const ValueKey<String>('now-playing-lyrics-area'));
    expect(area, findsOneWidget);
    final rect = tester.getRect(area);
    expect(rect.top, greaterThanOrEqualTo(insets.top));
    expect(rect.bottom, lessThanOrEqualTo(size.height - insets.bottom));
    expect(rect.left, greaterThanOrEqualTo(insets.left));
    expect(rect.right, lessThanOrEqualTo(size.width - insets.right));
    expect(tester.takeException(), isNull);
  });

  testWidgets('keeps the idle Now Playing view inside the safe area', (
    tester,
  ) async {
    const size = Size(390, 844);
    const insets = EdgeInsets.only(top: 44, bottom: 34);
    await _openNowPlaying(tester, size: size, insets: insets, playing: false);

    expect(find.text('Nothing playing'), findsOneWidget);
    expect(
      find.ancestor(
        of: find.text('Nothing playing'),
        matching: find.byType(SafeArea),
      ),
      findsOneWidget,
    );
    final close = find.text('Close');
    expect(close, findsOneWidget);
    final rect = tester.getRect(close);
    expect(rect.top, greaterThanOrEqualTo(insets.top));
    expect(rect.bottom, lessThanOrEqualTo(size.height - insets.bottom));
    expect(tester.takeException(), isNull);
  });
}
