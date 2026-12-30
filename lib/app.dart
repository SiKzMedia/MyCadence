import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'core/app_theme.dart';
import 'core/l10n.dart';
import 'state/lastfm_controller.dart';
import 'state/library_controller.dart';
import 'state/navigation_controller.dart';
import 'state/playback_source_controller.dart';
import 'state/player_controller.dart';
import 'state/playlist_controller.dart';
import 'state/search_controller.dart';
import 'state/settings_controller.dart';
import 'state/spotify_controller.dart';
import 'state/sync_controller.dart';
import 'state/youtube_controller.dart';
import 'ui/shell/app_shell.dart';

/// Root widget with the app's controllers and theme.
class MyCadenceApp extends StatelessWidget {
  const MyCadenceApp({
    super.key,
    required this.library,
    required this.player,
    this.navigation,
    this.search,
    this.youtube,
    this.settings,
    this.playlists,
    this.spotify,
    this.sync,
    this.lastfm,
  });

  final LibraryController library;
  final PlayerController player;
  final NavigationController? navigation;
  final LibrarySearchController? search;
  final YoutubeController? youtube;
  final SettingsController? settings;
  final PlaylistController? playlists;
  final SpotifyController? spotify;
  final SyncController? sync;
  final LastfmController? lastfm;

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: <ChangeNotifierProvider<dynamic>>[
        ChangeNotifierProvider<LibraryController>.value(value: library),
        ChangeNotifierProvider<PlayerController>.value(value: player),
        ChangeNotifierProvider<NavigationController>(
          create: (_) => navigation ?? NavigationController(),
        ),
        ChangeNotifierProvider<LibrarySearchController>(
          create: (_) => search ?? LibrarySearchController(),
        ),
        ChangeNotifierProvider<YoutubeController>(
          create: (_) => youtube ?? YoutubeController(),
        ),
        ChangeNotifierProvider<SettingsController>(
          create: (_) => settings ?? SettingsController(),
        ),
        ChangeNotifierProvider<PlaylistController>(
          create: (_) => playlists ?? PlaylistController(),
        ),
        ChangeNotifierProvider<PlaybackSourceController>(
          create: (_) => PlaybackSourceController(),
        ),
        ChangeNotifierProvider<SpotifyController>(
          create: (_) => spotify ?? SpotifyController(),
        ),
        ChangeNotifierProvider<SyncController>(
          create: (_) =>
              sync ?? SyncController(library: library, playlists: playlists),
        ),
        ChangeNotifierProvider<LastfmController>(
          create: (_) => lastfm ?? LastfmController(),
        ),
      ],
      child: Consumer<SettingsController>(
        builder: (context, settings, _) {
          final animationsOn = settings.animationsEnabled;
          return MaterialApp(
            title: 'MyCadence',
            debugShowCheckedModeBanner: false,
            theme: buildAppTheme(),
            darkTheme: buildAppTheme(),
            themeMode: ThemeMode.dark,
            builder: (context, child) {
              final media = MediaQuery.of(context);
              return MediaQuery(
                data: media.copyWith(
                  disableAnimations: media.disableAnimations || !animationsOn,
                  textScaler: AppLook.textScalerFor(media.textScaler),
                ),
                child: child ?? const SizedBox.shrink(),
              );
            },
            // A new language rebuilds the whole shell at once.
            home: AppShell(key: ValueKey<AppLanguage>(settings.language)),
          );
        },
      ),
    );
  }
}
