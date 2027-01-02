import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/app_theme.dart';
import '../../core/l10n.dart';
import '../../models/spotify.dart';
import '../../models/track.dart';
import '../../services/lyrics_service.dart';
import '../../state/player_controller.dart';
import '../../state/spotify_controller.dart';
import 'controls.dart';
import 'spotify_controls.dart';

/// Opens the lyrics of the current track in a panel. With [spotify] the
/// lyrics of the track playing on Spotify are loaded from LRCLIB.
Future<void> showLyricsPanel(BuildContext context, {bool spotify = false}) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: tr('Close lyrics', 'Liedtext schließen'),
    barrierColor: Colors.black.withValues(alpha: 0.62),
    transitionDuration: AppMotion.dialog,
    pageBuilder: (_, _, _) => LyricsPanel(spotify: spotify),
    transitionBuilder: (context, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.97, end: 1).animate(curved),
          child: child,
        ),
      );
    },
  );
}

Future<Lyrics?> _defaultOnlineLoader(SpotifyTrack track) {
  return const LyricsService().loadOnline(
    title: track.title,
    artist: track.artists.isEmpty ? '' : track.artists.first,
    album: track.album,
    duration: track.duration,
  );
}

/// Shows lyrics from a sidecar `.lrc`/`.txt` file or the embedded tag. For
/// Spotify playback the lyrics come from LRCLIB. Timed lyrics follow the
/// playback and keep the current line in view.
class LyricsPanel extends StatelessWidget {
  const LyricsPanel({
    super.key,
    this.loader,
    this.spotify = false,
    this.onlineLoader,
  });

  /// Loads lyrics for a track path; replaceable in tests.
  final Future<Lyrics?> Function(String path)? loader;

  /// True when the lyrics belong to the track playing on Spotify.
  final bool spotify;

  /// Loads lyrics for a Spotify track; replaceable in tests.
  final Future<Lyrics?> Function(SpotifyTrack track)? onlineLoader;

  @override
  Widget build(BuildContext context) {
    final localTrack = spotify
        ? null
        : context.select<PlayerController, Track?>(
            (controller) => controller.currentTrack,
          );
    final spotifyHeader = spotify
        ? context.select<SpotifyController, ({String title, String artist})?>((
            controller,
          ) {
            final track = controller.playback?.track;
            return track == null
                ? null
                : (title: track.title, artist: track.artistLine);
          })
        : null;
    final headerTitle = spotifyHeader?.title ?? localTrack?.title;
    final headerArtist = spotifyHeader?.artist ?? localTrack?.artist;
    final maxHeight = math.max(320.0, MediaQuery.sizeOf(context).height - 80.0);
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 560, maxHeight: maxHeight),
        child: Container(
          decoration: BoxDecoration(
            color: AppColors.panelTop,
            borderRadius: BorderRadius.circular(AppLook.panelRadius),
            border: AppLook.minimal ? null : Border.all(color: AppColors.line),
            boxShadow: AppLook.minimal
                ? null
                : <BoxShadow>[
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.55),
                      blurRadius: 60,
                      offset: const Offset(0, 24),
                    ),
                  ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 18, 14, 12),
                child: Row(
                  children: <Widget>[
                    Icon(
                      Icons.lyrics_rounded,
                      size: 20,
                      color: AppColors.accent,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(tr('Lyrics', 'Liedtext'), style: AppText.title),
                          if (headerTitle != null) ...<Widget>[
                            const SizedBox(height: 3),
                            Text(
                              '$headerTitle · $headerArtist',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppText.small,
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    AppIconButton(
                      icon: Icons.close_rounded,
                      tooltip: tr('Close lyrics', 'Liedtext schließen'),
                      size: 34,
                      iconSize: 19,
                      background: AppColors.surface,
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ),
              Container(height: 1, color: AppColors.lineSoft),
              Flexible(
                child: LyricsView(
                  spotify: spotify,
                  loader: loader,
                  onlineLoader: onlineLoader,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Shows the lyrics of the current track: a loading spinner, an empty notice,
/// timestamped lines that follow playback, or plain text. With [spotify] the
/// lyrics of the track playing on Spotify are loaded from LRCLIB.
///
/// In the default panel mode the view takes only the height its content needs.
/// With [compact] it is the small inline view under the Now Playing cover.
class LyricsView extends StatefulWidget {
  const LyricsView({
    super.key,
    this.loader,
    this.spotify = false,
    this.onlineLoader,
    this.compact = false,
  });

  /// Loads lyrics for a track path; replaceable in tests.
  final Future<Lyrics?> Function(String path)? loader;

  /// True when the lyrics belong to the track playing on Spotify.
  final bool spotify;

  /// Loads lyrics for a Spotify track; replaceable in tests.
  final Future<Lyrics?> Function(SpotifyTrack track)? onlineLoader;

  /// True for the inline lyrics below the Now Playing cover. The view then
  /// shows only the line that is being sung, uses compact empty and loading
  /// states, and keeps long or plain lyrics in a short scroll area.
  final bool compact;

  @override
  State<LyricsView> createState() => _LyricsViewState();
}

class _LyricsViewState extends State<LyricsView> {
  PlayerController? _player;
  SpotifyController? _spotify;
  String? _trackPath;
  String? _spotifyUri;
  bool _loading = false;
  Lyrics? _lyrics;
  int _token = 0;
  bool _listening = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_listening) return;
    _listening = true;
    if (widget.spotify) {
      final spotify = context.read<SpotifyController>();
      _spotify = spotify;
      spotify.addListener(_onSpotifyChanged);
      _loadSpotify(spotify.playback?.track);
      return;
    }
    final player = context.read<PlayerController>();
    _player = player;
    player.addListener(_onPlayerChanged);
    _load(player.currentTrack);
  }

  @override
  void dispose() {
    _player?.removeListener(_onPlayerChanged);
    _spotify?.removeListener(_onSpotifyChanged);
    super.dispose();
  }

  void _onSpotifyChanged() {
    final track = _spotify?.playback?.track;
    if (track?.uri == _spotifyUri) return;
    _loadSpotify(track);
  }

  void _loadSpotify(SpotifyTrack? track) {
    final uri = track?.uri;
    _spotifyUri = uri;
    final token = ++_token;
    if (track == null) {
      setState(() {
        _loading = false;
        _lyrics = null;
      });
      return;
    }
    final loader = widget.onlineLoader ?? _defaultOnlineLoader;
    setState(() {
      _loading = true;
      _lyrics = null;
    });
    unawaited(
      loader(track).then(
        (lyrics) {
          if (!mounted || token != _token) return;
          setState(() {
            _loading = false;
            _lyrics = lyrics;
          });
        },
        onError: (Object _) {
          if (!mounted || token != _token) return;
          setState(() {
            _loading = false;
            _lyrics = null;
          });
        },
      ),
    );
  }

  void _onPlayerChanged() {
    final track = _player?.currentTrack;
    if (track?.path == _trackPath) return;
    _load(track);
  }

  void _load(Track? track) {
    final path = track?.path;
    _trackPath = path;
    final token = ++_token;
    if (track == null || path == null || path.isEmpty || track.isYouTube) {
      setState(() {
        _loading = false;
        _lyrics = null;
      });
      return;
    }
    final loader = widget.loader ?? const LyricsService().load;
    setState(() {
      _loading = true;
      _lyrics = null;
    });
    unawaited(
      loader(path).then(
        (lyrics) {
          if (!mounted || token != _token) return;
          setState(() {
            _loading = false;
            _lyrics = lyrics;
          });
        },
        onError: (Object _) {
          if (!mounted || token != _token) return;
          setState(() {
            _loading = false;
            _lyrics = null;
          });
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final player = widget.spotify ? null : context.read<PlayerController>();
    return _buildBody(player, _lyrics);
  }

  Widget _empty(Widget content) {
    return Padding(
      padding: widget.compact
          ? const EdgeInsets.fromLTRB(16, 10, 16, 14)
          : const EdgeInsets.fromLTRB(28, 26, 28, 34),
      child: content,
    );
  }

  Widget _emptyNotice({required String title, required String body}) {
    return _empty(
      Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(
            Icons.lyrics_outlined,
            size: widget.compact ? 24 : 36,
            color: AppColors.faint,
          ),
          SizedBox(height: widget.compact ? 8 : 14),
          Text(title, style: AppText.bodyStrong, textAlign: TextAlign.center),
          SizedBox(height: widget.compact ? 4 : 8),
          Text(
            body,
            textAlign: TextAlign.center,
            style: AppText.small.copyWith(height: widget.compact ? 1.35 : 1.45),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(PlayerController? player, Lyrics? lyrics) {
    if (_loading) {
      final spinner = Center(
        child: SizedBox(
          width: 22,
          height: 22,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: AppColors.accent,
          ),
        ),
      );
      if (widget.compact) {
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: spinner,
        );
      }
      return SizedBox(height: 220, child: spinner);
    }
    if (lyrics == null || lyrics.isEmpty) {
      if (widget.spotify) {
        return _emptyNotice(
          title: tr(
            'No lyrics found for this track.',
            'Kein Liedtext für diesen Titel gefunden.',
          ),
          body: tr(
            'MyCadence looks up Spotify tracks in the LRCLIB lyrics database. Some tracks have no lyrics there.',
            'MyCadence sucht Spotify-Titel in der Liedtext-Datenbank LRCLIB. Für manche Titel gibt es dort keinen Liedtext.',
          ),
        );
      }
      // YouTube tracks stream from the web and have no audio file or tag to
      // read lyrics from.
      final isYouTube = player?.currentTrack?.isYouTube ?? false;
      return _emptyNotice(
        title: isYouTube
            ? tr(
                'No lyrics for YouTube videos.',
                'Kein Liedtext für YouTube-Videos.',
              )
            : tr('No lyrics found.', 'Kein Liedtext gefunden.'),
        body: isYouTube
            ? tr(
                'MyCadence shows lyrics for local music with an .lrc file or a lyrics tag.',
                'Liedtexte zeigt MyCadence für lokale Musik mit .lrc-Datei oder Liedtext-Tag.',
              )
            : tr(
                'Place an .lrc file with the same name next to the audio file, or store the text in the lyrics tag of the track.',
                'Lege eine .lrc-Datei mit demselben Namen neben die Audiodatei oder speichere den Text im Liedtext-Tag des Titels.',
              ),
      );
    }
    if (lyrics.synced) {
      return _SyncedLyrics(
        lyrics: lyrics,
        player: player,
        spotify: widget.spotify,
        compact: widget.compact,
      );
    }
    final plainLines = <Widget>[
      for (final line in lyrics.lines)
        Padding(
          padding: EdgeInsets.only(bottom: widget.compact ? 6 : 10),
          child: Text(
            line.text,
            textAlign: TextAlign.center,
            style: AppText.body.copyWith(
              fontSize: widget.compact ? 14.5 : 15,
              height: 1.4,
              color: AppColors.textDim,
            ),
          ),
        ),
    ];
    if (widget.compact) {
      return ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 170),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          children: plainLines,
        ),
      );
    }
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(28, 22, 28, 30),
      children: plainLines,
    );
  }
}

class _SyncedLyrics extends StatefulWidget {
  const _SyncedLyrics({
    required this.lyrics,
    required this.player,
    this.spotify = false,
    this.compact = false,
  });

  final Lyrics lyrics;
  final PlayerController? player;
  final bool spotify;
  final bool compact;

  @override
  State<_SyncedLyrics> createState() => _SyncedLyricsState();
}

class _SyncedLyricsState extends State<_SyncedLyrics> {
  final ScrollController _scrollController = ScrollController();
  final Map<int, GlobalKey> _keys = <int, GlobalKey>{};
  int _lastActive = -2;

  GlobalKey _keyFor(int index) => _keys.putIfAbsent(index, GlobalKey.new);

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollTo(int index) {
    if (index == _lastActive) return;
    _lastActive = index;
    if (index < 0) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      final lineContext = _keys[index]?.currentContext;
      if (lineContext == null) return;
      final renderObject = lineContext.findRenderObject();
      if (renderObject == null) return;
      // Only scroll the lyrics list itself. The inline card can sit inside a
      // scrolling page in the phone layout, and that page must stay put.
      final viewport = RenderAbstractViewport.maybeOf(renderObject);
      if (viewport == null) return;
      final position = _scrollController.position;
      final offset = viewport
          .getOffsetToReveal(renderObject, 0.38)
          .offset
          .clamp(position.minScrollExtent, position.maxScrollExtent)
          .toDouble();
      final duration = (MediaQuery.maybeOf(context)?.disableAnimations ?? false)
          ? Duration.zero
          : AppMotion.duration(240);
      unawaited(
        _scrollController.animateTo(
          offset,
          duration: duration,
          curve: Curves.easeOutCubic,
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    if (widget.spotify) {
      // Spotify polls the position every few seconds; the ticker keeps the
      // highlighted line moving once per second in between.
      final spotify = context.watch<SpotifyController>();
      return SpotifyTicker(
        spotify: spotify,
        builder: (context, position, duration) =>
            _buildLines(widget.lyrics.indexAt(position)),
      );
    }
    // Only the active line index rebuilds the list while playback advances.
    final active = context.select<PlayerController, int>(
      (player) => widget.lyrics.indexAt(player.position),
    );
    return _buildLines(active);
  }

  Widget _buildLines(int active) {
    if (widget.compact) return _buildCurrentLine(active);
    _scrollTo(active);
    final lines = widget.lyrics.lines;
    final fadeDuration =
        (MediaQuery.maybeOf(context)?.disableAnimations ?? false)
        ? Duration.zero
        : AppMotion.duration(160);
    return ListView.builder(
      controller: _scrollController,
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(24, 22, 24, 34),
      itemCount: lines.length,
      itemBuilder: (context, index) {
        final isActive = index == active;
        return Padding(
          key: _keyFor(index),
          padding: const EdgeInsets.only(bottom: 12),
          child: AnimatedDefaultTextStyle(
            duration: fadeDuration,
            style: TextStyle(
              fontFamily: AppText.family,
              fontSize: isActive ? 19 : 16,
              fontWeight: isActive ? FontWeight.w800 : FontWeight.w500,
              height: 1.35,
              color: isActive ? AppColors.accent : AppColors.textDim,
            ),
            child: Text(lines[index].text, textAlign: TextAlign.center),
          ),
        );
      },
    );
  }

  /// Shows only the line that is being sung in a compact, fixed-height area
  /// under the Now Playing cover. Before the first timestamp the first line is
  /// shown in a quieter style. The fixed height keeps the cover from moving
  /// when the next line wraps to a second row.
  Widget _buildCurrentLine(int active) {
    final lines = widget.lyrics.lines;
    final index = active < 0 ? 0 : active;
    final started = active >= 0;
    final fadeDuration =
        (MediaQuery.maybeOf(context)?.disableAnimations ?? false)
        ? Duration.zero
        : AppMotion.duration(180);
    final line = AnimatedSwitcher(
      duration: fadeDuration,
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeIn,
      child: AnimatedDefaultTextStyle(
        key: ValueKey<int>(index),
        duration: fadeDuration,
        style: TextStyle(
          fontFamily: AppText.family,
          fontSize: 23,
          fontWeight: started ? FontWeight.w800 : FontWeight.w600,
          height: 1.35,
          color: started ? AppColors.accent : AppColors.textDim,
        ),
        child: Text(lines[index].text, textAlign: TextAlign.center),
      ),
    );
    return SizedBox(
      key: const ValueKey<String>('now-playing-current-lyric'),
      height: 80,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
        child: line,
      ),
    );
  }
}
