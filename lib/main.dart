import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'services/android_media.dart';
import 'services/app_storage.dart';
import 'services/error_log.dart';
import 'services/spotify_service.dart';
import 'services/youtube_service.dart';
import 'state/android_youtube_engine.dart';
import 'state/lastfm_controller.dart';
import 'state/library_controller.dart';
import 'state/playback_engine.dart';
import 'state/player_controller.dart';
import 'state/playlist_controller.dart';
import 'state/settings_bindings.dart';
import 'state/settings_controller.dart';
import 'state/spotify_controller.dart';
import 'state/sync_controller.dart';
import 'state/youtube_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  if (Platform.isAndroid) _configureAndroidSystemBars();
  await AppStorage.migrateLegacyName();

  final storage = AppStorage();
  final errorLog = ErrorLog(storage: storage);
  ErrorLog.instance = errorLog;
  await errorLog.initialize();
  final settings = SettingsController(storage: storage);
  await settings.initialize();

  final youtubeService = YoutubeService();
  final library = LibraryController(
    storage: storage,
    autoFetchOnlineCovers: settings.onlineCovers,
    discoverAndroidFolders: Platform.isAndroid
        ? () => AndroidMedia().discoverFolders()
        : null,
  );
  // On Android, YouTube videos play in an embedded web player while local
  // files keep using libmpv through the same engine boundary.
  final PlaybackEngine engine;
  if (Platform.isAndroid) {
    final webPlayer = WebViewYoutubePlayer();
    androidYoutubePlayer = webPlayer;
    engine = AndroidYoutubeEngine(MediaKitPlaybackEngine(), webPlayer);
  } else {
    engine = MediaKitPlaybackEngine();
  }
  final player = PlayerController(
    engine,
    persistence: storage,
    onTrackStarted: library.markPlayed,
    youtubeResolver: Platform.isAndroid
        ? androidYoutubeResolver
        : youtubeService.resolveAudioUrl,
  );
  bindSettingsEffects(settings: settings, library: library, player: player);
  final playlists = PlaylistController(storage: storage);
  final spotifyService = SpotifyService();
  final spotify = SpotifyController(
    provider: spotifyService,
    authenticator: LoopbackSpotifyAuthenticator(),
    storage: storage,
  );
  final sync = SyncController(
    storage: storage,
    library: library,
    playlists: playlists,
  );
  final lastfm = LastfmController(persistence: storage);
  unawaited(library.initialize());
  unawaited(playlists.initialize());
  unawaited(spotify.initialize());
  unawaited(sync.initialize());
  unawaited(lastfm.initialize(player: player));

  runApp(
    MyCadenceApp(
      library: library,
      player: player,
      settings: settings,
      youtube: YoutubeController(provider: youtubeService),
      playlists: playlists,
      spotify: spotify,
      sync: sync,
      lastfm: lastfm,
    ),
  );
}

/// Draws MyCadence behind the transparent system bars and keeps their icons light.
void _configureAndroidSystemBars() {
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarDividerColor: Colors.transparent,
      systemNavigationBarIconBrightness: Brightness.light,
      systemNavigationBarContrastEnforced: false,
    ),
  );
}
