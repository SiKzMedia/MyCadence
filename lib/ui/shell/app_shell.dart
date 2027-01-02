import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';

import '../../core/app_theme.dart';
import '../../core/l10n.dart';
import '../../models/track.dart';
import '../../services/android_media.dart';
import '../../services/android_media_notification.dart';
import '../../services/library_scanner.dart';
import '../../services/windows_integration.dart';
import '../../state/android_youtube_engine.dart';
import '../../state/lastfm_controller.dart';
import '../../state/library_controller.dart';
import '../../state/navigation_controller.dart';
import '../../state/playback_source_controller.dart';
import '../../state/player_controller.dart';
import '../../state/playlist_controller.dart';
import '../../state/search_controller.dart';
import '../../state/settings_controller.dart';
import '../../state/spotify_controller.dart';
import '../../state/sync_controller.dart';
import '../folder_actions.dart';
import '../folder_dialog.dart';
import '../screens/album_detail_screen.dart';
import '../screens/albums_screen.dart';
import '../screens/artist_detail_screen.dart';
import '../screens/artists_screen.dart';
import '../screens/discover_screen.dart';
import '../screens/home_screen.dart';
import '../screens/playlist_detail_screen.dart';
import '../screens/playlists_screen.dart';
import '../screens/search_results_screen.dart';
import '../screens/songs_screen.dart';
import '../screens/spotify_screen.dart';
import '../screens/support_views.dart';
import '../screens/youtube_screen.dart';
import '../settings_dialog.dart';
import '../widgets/controls.dart';
import '../widgets/mini_player.dart';
import '../widgets/player_bar.dart';
import '../widgets/sidebar.dart';
import '../widgets/spotify_controls.dart';
import '../widgets/top_bar.dart';

/// Main window layout: sidebar, content panel, top bar and player dock.
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> with WidgetsBindingObserver {
  final TextEditingController _searchText = TextEditingController();
  final FocusNode _searchFocus = FocusNode(debugLabel: 'library-search');
  late final LibrarySearchController _searchState;
  late final PlayerController _player;
  late LibraryController _library;
  LastfmController? _lastfm;
  SpotifyController? _spotify;
  PlaybackSourceController? _source;
  bool _bound = false;
  final WindowsIntegration _windows = WindowsIntegration();
  final AndroidMediaNotification _androidMedia = AndroidMediaNotification();
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  Timer? _mediaTimer;
  Timer? _spotifyTimer;
  String _mediaSignature = '';
  String _androidMediaSignature = '';
  bool _miniMode = false;
  bool _spotifyWasPlaying = false;
  bool _windowVisible = true;
  bool _androidNotificationAllowed = true;
  DateTime? _lastAndroidRefresh;

  /// Width below which the layout switches to the phone layout: the sidebar
  /// moves into a drawer and the content uses the whole screen.
  static const double _phoneBreakpoint = 700;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    HardwareKeyboard.instance.addHandler(_handleKey);
    _windows
      ..onPathsDropped = _handleDroppedPaths
      ..onMediaButton = _handleMediaButton
      ..start();
    // Android media notification and system media controls (no-op elsewhere).
    _androidMedia
      ..onCommand = _handleMediaButton
      ..onNotificationBlocked = _handleNotificationBlocked
      ..start();
    // Keeps the Windows timeline in step while a track is playing.
    _mediaTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (_bound) _syncMediaControls();
    });
    // Polls Spotify playback for the player bar and the Spotify page, also
    // while neither is open on screen.
    _spotifyTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      final spotify = _spotify;
      if (spotify != null && spotify.isConnected && !spotify.authorizing) {
        unawaited(spotify.refreshPlayback(silent: true));
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_bound) return;
    _searchState = context.read<LibrarySearchController>();
    _player = context.read<PlayerController>();
    _library = context.read<LibraryController>();
    _lastfm = Provider.of<LastfmController?>(context, listen: false);
    _spotify = Provider.of<SpotifyController?>(context, listen: false);
    _source = Provider.of<PlaybackSourceController?>(context, listen: false);
    _searchState.addListener(_syncSearchText);
    _player.addListener(_onPlayerChanged);
    _spotify?.addListener(_onSpotifyChanged);
    _updatePlaybackSource();
    _bound = true;
  }

  /// Lets the player bar follow Spotify playback changes.
  void _onSpotifyChanged() {
    final spotify = _spotify;
    final playback = spotify?.playback;
    final playing =
        spotify != null &&
        spotify.isConnected &&
        (playback?.isPlaying ?? false) &&
        playback?.track != null;
    final started = playing && !_spotifyWasPlaying;
    _spotifyWasPlaying = playing;
    _updatePlaybackSource();
    // Spotify started while the bar shows Spotify: stop MyCadence's own playback
    // so both never play at the same time.
    if (started && (_source?.showsSpotify ?? false) && _player.playing) {
      unawaited(_player.togglePlay());
    }
  }

  /// Tells the player bar which playback is active: MyCadence's own player or
  /// Spotify on a connected device.
  void _updatePlaybackSource() {
    final source = _source;
    if (source == null) return;
    final spotify = _spotify;
    final playback = spotify?.playback;
    source.update(
      spotifyConnected: spotify?.isConnected ?? false,
      spotifyPlaying:
          spotify != null &&
          spotify.isConnected &&
          (playback?.isPlaying ?? false) &&
          playback?.track != null,
      spotifyHasTrack: playback?.track != null,
      localPlaying: _player.playing || _player.preparing,
      localHasTrack: _player.currentTrack != null,
    );
  }

  /// Last.fm "now playing" only goes out while MyCadence shows the track (or on
  /// Android when the media notification is allowed to show it).
  void _updateNowPlayingVisibility() {
    _lastfm?.setNowPlayingEnabled(
      _windowVisible || (Platform.isAndroid && _androidNotificationAllowed),
    );
  }

  void _handleNotificationBlocked(bool blocked) {
    _androidNotificationAllowed = !blocked;
    _updateNowPlayingVisibility();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _windowVisible = true;
      _updateNowPlayingVisibility();
      unawaited(_onAppResumed());
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _windowVisible = false;
      _updateNowPlayingVisibility();
    }
  }

  /// Returning to the app: sync with the other device and, on Android, pick
  /// up music that was added to the library folders while MyCadence was in the
  /// background. Folders the user removed stay removed.
  Future<void> _onAppResumed() async {
    if (!mounted) return;
    Provider.of<SyncController?>(context, listen: false)?.onResumed();
    if (!Platform.isAndroid) return;
    final library = _library;
    if (!library.isReady || library.isScanning || library.isLoading) return;
    final now = DateTime.now();
    final last = _lastAndroidRefresh;
    if (last != null && now.difference(last) < const Duration(seconds: 15)) {
      return;
    }
    _lastAndroidRefresh = now;
    try {
      await library.refresh();
    } catch (_) {
      // The next return to the app tries again.
    }
  }

  void _syncSearchText() {
    if (_searchText.text == _searchState.query) return;
    _searchText.value = TextEditingValue(
      text: _searchState.query,
      selection: TextSelection.collapsed(offset: _searchState.query.length),
    );
  }

  void _onPlayerChanged() {
    if (!mounted) return;
    final message = _player.takeError();
    final notice = _player.takeNotice();
    if (message != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) showAppSnack(context, message, error: true);
      });
    }
    if (notice != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) showAppSnack(context, notice);
      });
    }
    _updatePlaybackSource();
    _syncMediaControls();
  }

  /// Sends the current playback state to the Windows media controls and the
  /// Android media notification.
  void _syncMediaControls() {
    final track = _player.currentTrack;
    if (track == null) {
      if (_mediaSignature != 'empty') {
        _mediaSignature = 'empty';
        unawaited(_windows.clearMediaControls());
      }
      if (_androidMediaSignature != 'empty') {
        _androidMediaSignature = 'empty';
        unawaited(_androidMedia.stop());
      }
      return;
    }
    final album = track.isYouTube
        ? 'YouTube'
        : track.albumTag ?? tr('Single track', 'Einzeltitel');
    final positionBucket = _player.position.inMilliseconds ~/ 4000;
    final signature = <Object?>[
      track.path,
      track.title,
      track.artist,
      track.albumTag,
      track.coverPath,
      _player.playing,
      _player.queue.isNotEmpty,
      positionBucket,
      _player.duration.inMilliseconds,
    ].join('|');
    if (signature != _mediaSignature) {
      _mediaSignature = signature;
      unawaited(
        _windows.updateMediaControls(
          MediaControlsState(
            title: track.title,
            artist: track.artist,
            album: album,
            coverPath: track.coverPath,
            playing: _player.playing,
            canNext: _player.queue.isNotEmpty,
            canPrevious: _player.queue.isNotEmpty,
            position: _player.position,
            duration: _player.duration,
          ),
        ),
      );
    }
    // Android shows the local player only; the system media controls
    // extrapolate the position from the speed, so it is refreshed in five
    // second steps to correct drift.
    final androidPositionBucket = _player.position.inMilliseconds ~/ 5000;
    final androidSignature = <Object?>[
      track.path,
      track.title,
      track.artist,
      album,
      track.coverPath,
      _player.playing,
      track.isYouTube,
      _player.queue.isNotEmpty,
      androidPositionBucket,
      _player.duration.inMilliseconds,
      L10n.language.name,
    ].join('|');
    if (androidSignature == _androidMediaSignature) return;
    _androidMediaSignature = androidSignature;
    if (track.isYouTube) {
      unawaited(_androidMedia.stop());
      return;
    }
    unawaited(
      _androidMedia.update(
        AndroidMediaNotificationState(
          title: track.title,
          artist: track.artist,
          album: album,
          playing: _player.playing,
          coverPath: track.coverPath,
          position: _player.position,
          duration: _player.duration,
        ),
      ),
    );
  }

  /// Handles the buttons the Windows media controls and the Android media
  /// notification send: `toggle`, `play`, `pause`, `next`, `previous`,
  /// `stop`, `seek` (with a position), `duck` and `unduck`.
  void _handleMediaButton(String button, {Duration? position}) {
    switch (button) {
      case 'toggle':
        if (_player.currentTrack != null) unawaited(_player.togglePlay());
      case 'play':
        if (_player.currentTrack != null && !_player.playing) {
          unawaited(_player.togglePlay());
        }
      case 'pause':
        if (_player.playing) unawaited(_player.togglePlay());
      case 'next':
        if (_player.queue.isNotEmpty) unawaited(_player.next());
      case 'previous':
        if (_player.queue.isNotEmpty) unawaited(_player.previous());
      case 'stop':
        if (_player.playing) unawaited(_player.togglePlay());
      case 'seek':
        if (position != null && _player.currentTrack != null) {
          unawaited(_player.seek(position));
        }
      case 'duck':
        _player.duck();
      case 'unduck':
        _player.unduck();
    }
  }

  /// Handles folders, playlists and audio files dropped onto the window.
  Future<void> _handleDroppedPaths(List<String> paths) async {
    if (!mounted) return;
    final library = context.read<LibraryController>();
    final player = context.read<PlayerController>();
    final playlists = Provider.of<PlaylistController?>(context, listen: false);
    final messages = <String>[];
    final errors = <String>[];
    final queued = <String>{};

    for (final raw in paths) {
      final path = raw.trim();
      if (path.isEmpty) continue;
      FileSystemEntityType type;
      try {
        type = FileSystemEntity.typeSync(path);
      } catch (_) {
        type = FileSystemEntityType.notFound;
      }
      if (type == FileSystemEntityType.directory) {
        final result = await library.addFolder(path);
        if (result == AddFolderResult.added) {
          messages.add(
            trf(
              'Folder “{name}” added.',
              'Ordner „{name}“ eingebunden.',
              <String, Object?>{'name': library.folderDisplayName(path)},
            ),
          );
        } else if (result.message != null) {
          errors.add(result.message!);
        }
        continue;
      }
      if (type != FileSystemEntityType.file) {
        errors.add(
          trf(
            '“{name}” was not found.',
            '„{name}“ wurde nicht gefunden.',
            <String, Object?>{'name': raw},
          ),
        );
        continue;
      }
      final lower = path.toLowerCase();
      if (lower.endsWith('.m3u') || lower.endsWith('.m3u8')) {
        if (playlists == null) {
          errors.add(
            tr(
              'Playlists are not available.',
              'Wiedergabelisten sind nicht verfügbar.',
            ),
          );
          continue;
        }
        final result = await playlists.importM3uFile(
          path,
          libraryTracks: library.tracks,
        );
        final imported = result.playlist;
        if (imported == null) {
          errors.add(
            result.error ??
                tr(
                  'The M3U file could not be imported.',
                  'Die M3U-Datei konnte nicht importiert werden.',
                ),
          );
        } else {
          messages.add(
            trPlural(
              result.imported,
              '“{name}” imported with {count} track.',
              '“{name}” imported with {count} tracks.',
              '„{name}“ mit {count} Titel importiert.',
              '„{name}“ mit {count} Titeln importiert.',
              <String, Object?>{
                'name': imported.name,
                'count': result.imported,
              },
            ),
          );
        }
        continue;
      }
      if (!kAudioExtensions.contains(p.extension(path).toLowerCase())) {
        errors.add(
          trf(
            '“{name}” is not an audio file or M3U playlist.',
            '„{name}“ ist keine Audiodatei oder M3U-Liste.',
            <String, Object?>{'name': p.basename(path)},
          ),
        );
        continue;
      }
      var track = _findTrackByPath(library, path);
      if (track == null) {
        final result = await library.addFolder(p.dirname(path));
        track = _findTrackByPath(library, path);
        if (track == null && result != AddFolderResult.added) {
          // The folder was already known, but the new file is not indexed yet.
          await library.rescan();
          track = _findTrackByPath(library, path);
        }
        if (track == null) {
          errors.add(
            result.message ??
                trf(
                  '“{name}” could not be read.',
                  '„{name}“ konnte nicht eingelesen werden.',
                  <String, Object?>{'name': p.basename(path)},
                ),
          );
          continue;
        }
      }
      final added = player.addToQueue(track);
      if (added != AddToQueueResult.alreadyCurrent) queued.add(track.title);
    }
    if (queued.isNotEmpty) {
      messages.add(
        trPlural(
          queued.length,
          '“{title}” is now at the top of the queue.',
          '{count} tracks are now at the top of the queue.',
          '„{title}“ steht jetzt oben in der Warteschlange.',
          '{count} Titel stehen jetzt oben in der Warteschlange.',
          <String, Object?>{'title': queued.first, 'count': queued.length},
        ),
      );
    }
    if (!mounted) return;
    if (messages.isNotEmpty) showAppSnack(context, messages.join(' '));
    if (errors.isNotEmpty) showAppSnack(context, errors.join(' '), error: true);
  }

  Track? _findTrackByPath(LibraryController library, String path) {
    final key = _pathKey(path);
    for (final track in library.tracks) {
      if (_pathKey(track.path) == key) return track;
    }
    return null;
  }

  String _pathKey(String path) {
    try {
      return p.normalize(p.absolute(path)).toLowerCase();
    } catch (_) {
      return path.toLowerCase();
    }
  }

  bool _isEditingText() {
    final focus = FocusManager.instance.primaryFocus;
    final context = focus?.context;
    if (context == null) return false;
    if (context.widget is EditableText) return true;
    return context.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  bool _handleKey(KeyEvent event) {
    if (event is! KeyDownEvent || !mounted) return false;
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return false;
    final keyboard = HardwareKeyboard.instance;
    final control = keyboard.isControlPressed || keyboard.isMetaPressed;
    final key = event.logicalKey;

    if (control && key == LogicalKeyboardKey.keyK) {
      _searchFocus.requestFocus();
      _searchText.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _searchText.text.length,
      );
      return true;
    }

    if (_searchFocus.hasFocus) {
      if (key == LogicalKeyboardKey.escape) {
        _searchFocus.unfocus();
        _searchState.clear();
        _searchText.clear();
        return true;
      }
      return false;
    }

    // Never steal keys from the YouTube search or another text field.
    if (_isEditingText()) return false;

    if (key == LogicalKeyboardKey.space) {
      // A focused card or button activates itself with the space bar; the
      // global playback shortcut must not fire in addition.
      final focusContext = FocusManager.instance.primaryFocus?.context;
      if (focusContext != null &&
          Actions.maybeFind<ActivateIntent>(focusContext) != null) {
        return false;
      }
    }

    // While the player bar shows Spotify, the playback keys control Spotify.
    final spotify = _spotify;
    final spotifyShown = (_source?.showsSpotify ?? false) && spotify != null;
    final spotifyTrack = spotifyShown ? spotify.playback?.track : null;
    if (key == LogicalKeyboardKey.space ||
        key == LogicalKeyboardKey.mediaPlayPause) {
      if (spotifyShown) {
        // Also starts Spotify when nothing is playing yet.
        unawaited(runSpotifyCommand(context, spotify.togglePlayback));
        return true;
      }
      if (_player.currentTrack == null) return false;
      unawaited(_player.togglePlay());
      return true;
    }
    if (key == LogicalKeyboardKey.mediaTrackNext ||
        (control && key == LogicalKeyboardKey.arrowRight)) {
      if (spotifyTrack != null) {
        unawaited(spotify!.skipNext());
        return true;
      }
      if (_player.queue.isEmpty) return false;
      unawaited(_player.next());
      return true;
    }
    if (key == LogicalKeyboardKey.mediaTrackPrevious ||
        (control && key == LogicalKeyboardKey.arrowLeft)) {
      if (spotifyTrack != null) {
        unawaited(spotify!.skipPrevious());
        return true;
      }
      if (_player.queue.isEmpty) return false;
      unawaited(_player.previous());
      return true;
    }
    final focusContext = FocusManager.instance.primaryFocus?.context;
    final onSlider =
        focusContext != null &&
        focusContext.findAncestorWidgetOfExactType<Slider>() != null;
    if (!onSlider &&
        !keyboard.isAltPressed &&
        (key == LogicalKeyboardKey.arrowLeft ||
            key == LogicalKeyboardKey.arrowRight)) {
      final seconds = keyboard.isShiftPressed ? 30 : 5;
      final delta = Duration(
        seconds: key == LogicalKeyboardKey.arrowRight ? seconds : -seconds,
      );
      if (spotifyShown) {
        if (spotifyTrack == null) return false;
        unawaited(spotify.seekPlaybackBy(delta));
        return true;
      }
      if (_player.currentTrack == null) return false;
      unawaited(_player.seekBy(delta));
      return true;
    }
    if (!onSlider &&
        (key == LogicalKeyboardKey.arrowUp ||
            key == LogicalKeyboardKey.arrowDown)) {
      final up = key == LogicalKeyboardKey.arrowUp;
      if (spotifyShown) {
        if (!spotify.canSetVolume) return false;
        unawaited(
          spotify.setPlaybackVolume(
            (spotify.volumePercent ?? 50) + (up ? 5 : -5),
          ),
        );
        return true;
      }
      _player.adjustVolume(up ? 0.05 : -0.05);
      return true;
    }
    if (key == LogicalKeyboardKey.keyM) {
      if (spotifyShown) return false;
      _player.toggleMute();
      return true;
    }
    if (keyboard.isAltPressed && key == LogicalKeyboardKey.arrowLeft) {
      final navigation = context.read<NavigationController>();
      if (navigation.canGoBack) {
        _searchState.clear();
        navigation.goBack();
        return true;
      }
    }
    return false;
  }

  Future<void> _addFolder() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final message = await pickFolderAndAdd(context);
    if (!mounted || message == null) return;
    final missingAccess = isAndroidAudioAccessMessage(message);
    showAppSnack(
      context,
      message,
      error: true,
      actionLabel: missingAccess
          ? tr('Open settings', 'Einstellungen öffnen')
          : null,
      onAction: missingAccess
          ? () => unawaited(AndroidMedia().openAppSettings())
          : null,
    );
  }

  void _handleNavigate(AppSection section) {
    FocusManager.instance.primaryFocus?.unfocus();
    _searchState.clear();
    _searchText.clear();
    context.read<NavigationController>().openSection(section);
  }

  void _manageFolders() {
    FocusManager.instance.primaryFocus?.unfocus();
    unawaited(showFolderDialog(context));
  }

  void _openSettings() {
    FocusManager.instance.primaryFocus?.unfocus();
    unawaited(showSettingsDialog(context));
  }

  /// Switches between the full window and the small Windows mini player.
  void _setMiniMode(bool enabled) {
    if (_miniMode == enabled) return;
    setState(() => _miniMode = enabled);
    unawaited(_windows.setMiniMode(enabled));
  }

  /// Invisible 1×1 web view that hosts the embedded YouTube player on
  /// Android; the sound keeps playing while the view is tiny.
  Widget? _buildYoutubeWebView() {
    if (!Platform.isAndroid) return null;
    final player = androidYoutubePlayer;
    if (player is! WebViewYoutubePlayer) return null;
    return Positioned(
      left: 0,
      bottom: 0,
      child: SizedBox(
        width: 1,
        height: 1,
        child: IgnorePointer(child: ClipRect(child: player.buildView())),
      ),
    );
  }

  @override
  void didChangeLocales(List<Locale>? locales) {
    super.didChangeLocales(locales);
    if (!_bound) return;
    context.read<SettingsController>().refreshSystemLanguage();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    HardwareKeyboard.instance.removeHandler(_handleKey);
    _mediaTimer?.cancel();
    _mediaTimer = null;
    _spotifyTimer?.cancel();
    _spotifyTimer = null;
    _windows.dispose();
    _androidMedia.dispose();
    if (_bound) {
      _searchState.removeListener(_syncSearchText);
      _player.removeListener(_onPlayerChanged);
      _spotify?.removeListener(_onSpotifyChanged);
    }
    _searchText.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  /// Closes the navigation drawer when it is open.
  void _closeDrawer() {
    final scaffold = _scaffoldKey.currentState;
    if (scaffold != null && scaffold.isDrawerOpen) scaffold.closeDrawer();
  }

  /// Navigation sidebar shown as a drawer on phone-width screens.
  Widget _buildDrawer() {
    final content = SafeArea(
      child: Sidebar(
        expanded: true,
        onAddFolder: () {
          _closeDrawer();
          unawaited(_addFolder());
        },
        onManageFolders: () {
          _closeDrawer();
          _manageFolders();
        },
        onNavigate: (section) {
          _closeDrawer();
          _handleNavigate(section);
        },
        onToggleExpanded: _closeDrawer,
      ),
    );
    return Drawer(
      width: 290,
      backgroundColor: AppColors.sidebar,
      surfaceTintColor: Colors.transparent,
      child: content,
    );
  }

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryController>();
    final navigation = context.watch<NavigationController>();
    final search = context.watch<LibrarySearchController>();
    final settings = context.watch<SettingsController>();
    final expandedSidebar = !settings.sidebarCollapsed;
    final webView = _buildYoutubeWebView();

    if (_miniMode) {
      return Scaffold(
        backgroundColor: AppColors.canvas,
        body: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            SafeArea(child: MiniPlayer(onExpand: () => _setMiniMode(false))),
            ?webView,
          ],
        ),
      );
    }

    final panelRadius = BorderRadius.vertical(
      top: Radius.circular(AppLook.panelRadius),
    );
    return LayoutBuilder(
      builder: (context, screen) {
        // Phones in landscape are wider than 700 px but not tall: they keep
        // the phone layout instead of getting the desktop sidebar.
        final phone =
            screen.maxWidth < _phoneBreakpoint ||
            (screen.maxHeight < 540 && screen.maxWidth < 1100);
        return PopScope(
          // The system back gesture closes an open drawer first, then walks
          // through the app history.
          canPop: !navigation.canGoBack,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            final scaffold = _scaffoldKey.currentState;
            if (scaffold != null && scaffold.isDrawerOpen) {
              scaffold.closeDrawer();
              return;
            }
            if (navigation.canGoBack) {
              FocusManager.instance.primaryFocus?.unfocus();
              _searchState.clear();
              _searchText.clear();
              navigation.goBack();
            }
          },
          child: Scaffold(
            key: _scaffoldKey,
            backgroundColor: AppColors.canvas,
            drawer: phone ? _buildDrawer() : null,
            body: SafeArea(
              bottom: true,
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  Column(
                    children: <Widget>[
                      Expanded(
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            final sidebarWidth = expandedSidebar ? 250.0 : 84.0;
                            final height = constraints.maxHeight;
                            return Row(
                              children: <Widget>[
                                if (!phone)
                                  AnimatedContainer(
                                    duration: AppMotion.duration(220),
                                    curve: Curves.easeOutCubic,
                                    width: sidebarWidth,
                                    height: height,
                                    clipBehavior: Clip.hardEdge,
                                    decoration: BoxDecoration(
                                      color: AppColors.sidebar,
                                    ),
                                    child: OverflowBox(
                                      alignment: Alignment.topLeft,
                                      minWidth: sidebarWidth,
                                      maxWidth: sidebarWidth,
                                      minHeight: height,
                                      maxHeight: height,
                                      child: SizedBox(
                                        width: sidebarWidth,
                                        height: height,
                                        child: Sidebar(
                                          expanded: expandedSidebar,
                                          onAddFolder: () =>
                                              unawaited(_addFolder()),
                                          onManageFolders: _manageFolders,
                                          onNavigate: _handleNavigate,
                                          onToggleExpanded: () => unawaited(
                                            settings.toggleSidebar(),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                Expanded(
                                  child: Container(
                                    margin: EdgeInsets.only(
                                      top: 8,
                                      right: phone ? 0 : 8,
                                    ),
                                    clipBehavior: Clip.antiAlias,
                                    decoration: BoxDecoration(
                                      color: AppLook.minimal
                                          ? AppColors.panelTop
                                          : null,
                                      gradient: AppLook.minimal
                                          ? null
                                          : LinearGradient(
                                              begin: Alignment.topCenter,
                                              end: Alignment.bottomCenter,
                                              colors: <Color>[
                                                AppColors.panelTop,
                                                AppColors.panelBottom,
                                              ],
                                            ),
                                      borderRadius: panelRadius,
                                    ),
                                    foregroundDecoration: BoxDecoration(
                                      borderRadius: panelRadius,
                                      border: AppLook.minimal
                                          ? null
                                          : Border.all(
                                              color: AppColors.lineSoft
                                                  .withValues(alpha: 0.9),
                                            ),
                                    ),
                                    child: Column(
                                      children: <Widget>[
                                        TopBar(
                                          forceCompact: phone,
                                          onOpenMenu: phone
                                              ? () => _scaffoldKey.currentState
                                                    ?.openDrawer()
                                              : null,
                                          searchController: _searchText,
                                          searchFocusNode: _searchFocus,
                                          query: search.query,
                                          onQueryChanged: _searchState.update,
                                          onClearSearch: () {
                                            _searchState.clear();
                                            _searchText.clear();
                                            _searchFocus.requestFocus();
                                          },
                                          onAddFolder: () =>
                                              unawaited(_addFolder()),
                                          onOpenSettings: _openSettings,
                                          onToggleMini: Platform.isWindows
                                              ? () => _setMiniMode(true)
                                              : null,
                                        ),
                                        Expanded(
                                          child: _buildContent(
                                            library,
                                            navigation,
                                            search,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                      ),
                      const PlayerBar(),
                    ],
                  ),
                  ?webView,
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildContent(
    LibraryController library,
    NavigationController navigation,
    LibrarySearchController search,
  ) {
    final location = navigation.current;
    final youtubeOpen =
        !search.isActive && location.section == AppSection.youtube;
    // Playlists and Spotify also work without local tracks.
    final playlistOpen =
        !search.isActive && location.section == AppSection.playlists;
    final spotifyOpen =
        !search.isActive && location.section == AppSection.spotify;
    if (!youtubeOpen && !playlistOpen && !spotifyOpen) {
      if (library.isLoading) {
        return _switched('loading', const LibraryLoadingView());
      }
      if (library.tracks.isEmpty) {
        return _switched(
          'empty-${library.hasFolders}-${library.folders.length}-${library.scanError ?? ''}',
          EmptyLibraryView(onAddFolder: () => unawaited(_addFolder())),
        );
      }
    }
    if (search.isActive) {
      return _switched('search', SearchResultsScreen(query: search.query));
    }

    if (location.isPlaylistDetail) {
      return _switched(
        'playlist-${location.playlistId}',
        PlaylistDetailScreen(playlistId: location.playlistId!),
      );
    }
    if (location.isAlbumDetail) {
      return _switched(
        'album-${location.albumId}',
        AlbumDetailScreen(albumId: location.albumId!),
      );
    }
    if (location.isArtistDetail) {
      return _switched(
        'artist-${location.artistName}',
        ArtistDetailScreen(artistName: location.artistName!),
      );
    }
    return switch (location.section) {
      AppSection.home => _switched('home', const HomeScreen()),
      AppSection.albums => _switched('albums', const AlbumsScreen()),
      AppSection.artists => _switched('artists', const ArtistsScreen()),
      AppSection.songs => _switched(
        'songs',
        const SongsScreen(mode: SongsMode.all),
      ),
      AppSection.discover => _switched('discover', const DiscoverScreen()),
      AppSection.youtube => _switched('youtube', const YoutubeScreen()),
      AppSection.spotify => _switched('spotify', const SpotifyScreen()),
      AppSection.playlists => _switched('playlists', const PlaylistsScreen()),
      AppSection.favorites => _switched(
        'favorites',
        const SongsScreen(mode: SongsMode.favorites),
      ),
    };
  }

  Widget _switched(String key, Widget child) {
    final curved = Curves.easeOutCubic;
    return AnimatedSwitcher(
      duration: AppMotion.duration(240),
      reverseDuration: AppMotion.duration(160),
      switchInCurve: curved,
      switchOutCurve: Curves.easeIn,
      layoutBuilder: (currentChild, previousChildren) {
        return Stack(
          fit: StackFit.expand,
          children: <Widget>[...previousChildren, ?currentChild],
        );
      },
      transitionBuilder: (child, animation) {
        final fade = CurvedAnimation(parent: animation, curve: curved);
        return FadeTransition(
          opacity: fade,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.012),
              end: Offset.zero,
            ).animate(fade),
            child: child,
          ),
        );
      },
      child: KeyedSubtree(key: ValueKey<String>(key), child: child),
    );
  }
}
