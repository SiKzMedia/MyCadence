import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/app_theme.dart';
import '../../core/l10n.dart';
import '../../models/app_settings.dart';
import '../../models/spotify.dart';
import '../../models/track.dart';
import '../../services/audio_analysis.dart';
import '../../services/lyrics_service.dart';
import '../../state/library_controller.dart';
import '../../state/navigation_controller.dart';
import '../../state/playback_source_controller.dart';
import '../../state/player_controller.dart';
import '../../state/spotify_controller.dart';
import '../settings_dialog.dart';
import 'brand_mark.dart';
import 'controls.dart';
import 'cover_art.dart';
import 'lyrics_panel.dart';
import 'now_playing_pulse.dart';
import 'queue_panel.dart';
import 'seek_row.dart';
import 'sleep_timer_dialog.dart';
import 'spotify_controls.dart';

/// Like [AppMotion.duration], but also stops when the system asks for reduced
/// motion.
Duration _motionDuration(BuildContext context, int milliseconds) {
  if (MediaQuery.maybeOf(context)?.disableAnimations ?? false) {
    return Duration.zero;
  }
  return AppMotion.duration(milliseconds);
}

/// Shared state and scroll behavior for the inline lyrics in Now Playing.
mixin _LyricsToggle<T extends StatefulWidget> on State<T> {
  final GlobalKey _coverAreaKey = GlobalKey();
  bool _lyricsOpen = false;

  void _toggleLyrics() {
    final open = !_lyricsOpen;
    setState(() => _lyricsOpen = open);
    if (!open) return;
    final duration = _motionDuration(context, 280);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final stage = _coverAreaKey.currentContext;
      if (!mounted || stage == null) return;
      unawaited(
        Scrollable.ensureVisible(
          stage,
          alignment: 0.0,
          duration: duration,
          curve: Curves.easeOutCubic,
        ),
      );
    });
  }
}

/// Opens the full-window "now playing" view for [source], or for the source
/// the player bar shows when [source] is null.
Future<void> showNowPlaying(BuildContext context, {PlaybackSource? source}) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: tr('Close now playing', 'Jetzt läuft schließen'),
    barrierColor: AppColors.canvas,
    transitionDuration: AppMotion.dialog,
    pageBuilder: (_, _, _) => NowPlayingView(source: source),
    transitionBuilder: (context, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return FadeTransition(opacity: curved, child: child);
    },
  );
}

/// Full-window now playing view. MyCadence's own playback (local files and
/// YouTube) and the Spotify playback share the same layout and shortcuts.
class NowPlayingView extends StatelessWidget {
  const NowPlayingView({
    super.key,
    this.source,
    this.lyricsLoader,
    this.onlineLyricsLoader,
    this.audioSource,
  });

  /// Source to show; null follows the source the player bar shows.
  final PlaybackSource? source;

  /// Loads lyrics for a local track path; replaceable in tests.
  final Future<Lyrics?> Function(String path)? lyricsLoader;

  /// Loads lyrics for a Spotify track; replaceable in tests.
  final Future<Lyrics?> Function(SpotifyTrack track)? onlineLyricsLoader;

  /// Audio analysis source for the background pulse; replaceable in tests.
  final AudioAnalysisSource? audioSource;

  @override
  Widget build(BuildContext context) {
    final spotifyShown =
        source == PlaybackSource.spotify ||
        (source == null &&
            context.select<PlaybackSourceController, bool>(
              (controller) => controller.showsSpotify,
            ));
    return spotifyShown
        ? _SpotifyNowPlaying(
            onlineLyricsLoader: onlineLyricsLoader,
            audioSource: audioSource,
          )
        : _LocalNowPlaying(
            lyricsLoader: lyricsLoader,
            audioSource: audioSource,
          );
  }
}

/// MyCadence's own playback: local files and YouTube tracks.
class _LocalNowPlaying extends StatefulWidget {
  const _LocalNowPlaying({this.lyricsLoader, this.audioSource});

  final Future<Lyrics?> Function(String path)? lyricsLoader;
  final AudioAnalysisSource? audioSource;

  @override
  State<_LocalNowPlaying> createState() => _LocalNowPlayingState();
}

class _LocalNowPlayingState extends State<_LocalNowPlaying>
    with _LyricsToggle<_LocalNowPlaying> {
  @override
  Widget build(BuildContext context) {
    // Only a track change rebuilds the backdrop and artwork. Position ticks
    // rebuild the small details column instead.
    final track = context.select<PlayerController, Track?>(
      (controller) => controller.currentTrack,
    );
    final playing = context.select<PlayerController, bool>(
      (controller) => controller.playing,
    );

    void togglePlayback() {
      final controller = context.read<PlayerController>();
      if (controller.currentTrack != null) {
        unawaited(controller.togglePlay());
      }
    }

    void seekBy(int seconds) {
      final controller = context.read<PlayerController>();
      if (controller.currentTrack != null) {
        unawaited(controller.seekBy(Duration(seconds: seconds)));
      }
    }

    void adjustVolume(double delta) {
      context.read<PlayerController>().adjustVolume(delta);
    }

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.escape): () {
          if (_lyricsOpen) {
            _toggleLyrics();
            return;
          }
          Navigator.of(context).maybePop();
        },
        const SingleActivator(LogicalKeyboardKey.space): togglePlayback,
        const SingleActivator(LogicalKeyboardKey.arrowLeft, control: true): () {
          final controller = context.read<PlayerController>();
          if (controller.queue.isNotEmpty) unawaited(controller.previous());
        },
        const SingleActivator(
          LogicalKeyboardKey.arrowRight,
          control: true,
        ): () {
          final controller = context.read<PlayerController>();
          if (controller.queue.isNotEmpty) unawaited(controller.next());
        },
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => seekBy(-5),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => seekBy(5),
        const SingleActivator(LogicalKeyboardKey.arrowLeft, shift: true): () =>
            seekBy(-30),
        const SingleActivator(LogicalKeyboardKey.arrowRight, shift: true): () =>
            seekBy(30),
        const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
            adjustVolume(0.05),
        const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
            adjustVolume(-0.05),
        const SingleActivator(LogicalKeyboardKey.keyM): () {
          context.read<PlayerController>().toggleMute();
        },
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: AppColors.canvas,
          body: track == null
              ? SafeArea(
                  child: _NoTrackView(
                    onClose: () => Navigator.of(context).maybePop(),
                  ),
                )
              : _NowPlayingLayout(
                  seed: track.coverSeed,
                  imagePath: track.coverPath,
                  imageUrl: track.imageUrl,
                  playing: playing,
                  spotify: false,
                  pulse: _LocalNowPlayingPulse(
                    seed: track.coverSeed,
                    playing: playing,
                    audioSource: widget.audioSource,
                  ),
                  lyricsOpen: _lyricsOpen,
                  onToggleLyrics: _toggleLyrics,
                  coverAreaKey: _coverAreaKey,
                  lyricsLoader: widget.lyricsLoader,
                  detailsBuilder: (large, lyricsOpen, onToggleLyrics) =>
                      _Details(
                        track: track,
                        large: large,
                        lyricsOpen: lyricsOpen,
                        onToggleLyrics: onToggleLyrics,
                      ),
                ),
        ),
      ),
    );
  }
}

/// Artwork, flat backdrop, top bar and the details column. MyCadence's own
/// playback and Spotify bring their own details.
class _NowPlayingLayout extends StatelessWidget {
  const _NowPlayingLayout({
    required this.seed,
    this.imagePath,
    this.imageUrl,
    required this.playing,
    required this.spotify,
    required this.pulse,
    required this.lyricsOpen,
    required this.onToggleLyrics,
    required this.coverAreaKey,
    required this.detailsBuilder,
    this.lyricsLoader,
    this.onlineLyricsLoader,
  });

  final String seed;
  final String? imagePath;
  final String? imageUrl;
  final bool playing;
  final bool spotify;
  final Widget pulse;
  final bool lyricsOpen;
  final VoidCallback onToggleLyrics;
  final GlobalKey coverAreaKey;
  final Future<Lyrics?> Function(String path)? lyricsLoader;
  final Future<Lyrics?> Function(SpotifyTrack track)? onlineLyricsLoader;

  /// Builds the text and controls column; [large] is true in the wide layout.
  final Widget Function(
    bool large,
    bool lyricsOpen,
    VoidCallback onToggleLyrics,
  )
  detailsBuilder;

  Widget _inlineLyrics() => _InlineLyrics(
    spotify: spotify,
    onClose: onToggleLyrics,
    loader: lyricsLoader,
    onlineLoader: onlineLyricsLoader,
  );

  @override
  Widget build(BuildContext context) {
    final safeHorizontal = MediaQuery.paddingOf(context).horizontal;
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 1060;
        return Stack(
          fit: StackFit.expand,
          children: <Widget>[
            // The dark stage carries a soft pulse in the cover colours behind
            // the artwork, without blurred copies of the cover.
            ColoredBox(color: AppColors.canvas),
            Positioned.fill(child: pulse),
            // The pulse fills the whole screen behind the system bars. Only
            // the content keeps clear of the status bar, notch and gesture bar.
            SafeArea(
              child: wide
                  ? Padding(
                      padding: const EdgeInsets.fromLTRB(56, 24, 56, 28),
                      child: Column(
                        children: <Widget>[
                          _TopRow(
                            onClose: () => Navigator.of(context).maybePop(),
                          ),
                          const SizedBox(height: 8),
                          Expanded(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: <Widget>[
                                Expanded(
                                  flex: 6,
                                  child: KeyedSubtree(
                                    key: coverAreaKey,
                                    child: _WideCoverStage(
                                      seed: seed,
                                      imagePath: imagePath,
                                      imageUrl: imageUrl,
                                      playing: playing,
                                      lyricsOpen: lyricsOpen,
                                      lyrics: _inlineLyrics(),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 52),
                                Expanded(
                                  flex: 5,
                                  child: SingleChildScrollView(
                                    child: detailsBuilder(
                                      true,
                                      lyricsOpen,
                                      onToggleLyrics,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    )
                  : SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
                      child: Column(
                        children: <Widget>[
                          _TopRow(
                            onClose: () => Navigator.of(context).maybePop(),
                          ),
                          const SizedBox(height: 18),
                          KeyedSubtree(
                            key: coverAreaKey,
                            child: _NarrowCoverStage(
                              seed: seed,
                              imagePath: imagePath,
                              imageUrl: imageUrl,
                              playing: playing,
                              lyricsOpen: lyricsOpen,
                              maxWidth:
                                  constraints.maxWidth - safeHorizontal - 72,
                              lyrics: _inlineLyrics(),
                            ),
                          ),
                          const SizedBox(height: 28),
                          detailsBuilder(false, lyricsOpen, onToggleLyrics),
                        ],
                      ),
                    ),
            ),
          ],
        );
      },
    );
  }
}

/// Keeps volume and tempo updates local to the pulse so the rest of the Now
/// Playing layout does not rebuild while the volume slider moves.
class _LocalNowPlayingPulse extends StatelessWidget {
  const _LocalNowPlayingPulse({
    required this.seed,
    required this.playing,
    this.audioSource,
  });

  final String seed;
  final bool playing;
  final AudioAnalysisSource? audioSource;

  @override
  Widget build(BuildContext context) {
    final volume = context.select<PlayerController, double>(
      (controller) => controller.volume,
    );
    final tempo = context.select<PlayerController, double>(
      (controller) => controller.tempo,
    );
    return NowPlayingPulse(
      key: const ValueKey<String>('now-playing-pulse'),
      seed: seed,
      playing: playing,
      volume: volume,
      tempo: tempo,
      audioSource: audioSource,
    );
  }
}

class _TopRow extends StatelessWidget {
  const _TopRow({required this.onClose});

  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // Phone widths show only the arrow of the close button: there is no
        // Esc key and the row must not overflow on small screens. The app name
        // is kept while it fits next to the title and the two buttons.
        final compact = constraints.maxWidth < 430;
        const brandStyle = TextStyle(
          fontFamily: AppText.family,
          fontSize: 21,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.7,
          color: AppColors.text,
        );
        final brandWidth = (TextPainter(
          text: const TextSpan(text: 'MyCadence', style: brandStyle),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          maxLines: 1,
        )..layout()).width;
        // Brand mark, gaps, divider, the two buttons and space for the title.
        final showBrandName =
            !compact ||
            brandWidth + 26 + 10 + 14 + 1 + 14 + 38 + 8 + 37 + 72 <=
                constraints.maxWidth;
        return Row(
          children: <Widget>[
            const BrandMark(size: 26),
            if (showBrandName) ...<Widget>[
              const SizedBox(width: 10),
              const Text('MyCadence', style: brandStyle),
              const SizedBox(width: 14),
              Container(width: 1, height: 16, color: AppColors.line),
              const SizedBox(width: 14),
            ] else
              const SizedBox(width: 12),
            Expanded(
              child: Text(
                tr('Now playing', 'Jetzt läuft'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppText.smallStrong,
              ),
            ),
            const _SettingsButton(
              key: ValueKey<String>('now-playing-settings'),
            ),
            const SizedBox(width: 8),
            Tooltip(
              message: compact
                  ? tr('Close now playing', 'Jetzt läuft schließen')
                  : tr('Close (Esc)', 'Schließen (Esc)'),
              child: Material(
                color: Colors.transparent,
                shape: StadiumBorder(
                  side: BorderSide(color: AppColors.lineSoft),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: onClose,
                  hoverColor: AppColors.surface,
                  child: Padding(
                    padding: compact
                        ? const EdgeInsets.all(9)
                        : const EdgeInsets.fromLTRB(13, 8, 9, 8),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        const Icon(
                          Icons.keyboard_arrow_down_rounded,
                          size: 19,
                          color: AppColors.textDim,
                        ),
                        if (!compact) ...<Widget>[
                          const SizedBox(width: 5),
                          Text(
                            tr('Close', 'Schließen'),
                            style: const TextStyle(
                              fontFamily: AppText.family,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textDim,
                            ),
                          ),
                          const SizedBox(width: 9),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceHigh,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: const Text(
                              'Esc',
                              style: TextStyle(
                                fontFamily: AppText.family,
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: AppColors.muted,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Opens the settings dialog from any state of the Now Playing view.
class _SettingsButton extends StatelessWidget {
  const _SettingsButton({super.key});

  @override
  Widget build(BuildContext context) {
    return AppIconButton(
      icon: Icons.tune_rounded,
      tooltip: tr('Settings', 'Einstellungen'),
      size: 38,
      iconSize: 20,
      background: AppColors.surface,
      onPressed: () => unawaited(showSettingsDialog(context)),
    );
  }
}

class _Artwork extends StatelessWidget {
  const _Artwork({
    required this.seed,
    this.imagePath,
    this.imageUrl,
    required this.playing,
    required this.size,
  });

  final String seed;
  final String? imagePath;
  final String? imageUrl;
  final bool playing;
  final double size;

  @override
  Widget build(BuildContext context) {
    // Flat artwork with very round corners and no glow around it.
    final radius = AppLook.circular(30);
    final artwork = SizedBox(
      key: const ValueKey<String>('now-playing-cover'),
      width: size,
      height: size,
      child: CoverArt(
        seed: seed,
        imagePath: imagePath,
        imageUrl: imageUrl,
        borderRadius: radius,
      ),
    );
    // Only the round cover shape turns like a record on a turntable.
    if (AppLook.coverShape != CoverShape.circle) return artwork;
    return _SpinningArtwork(playing: playing, child: artwork);
  }
}

/// Slowly turns its child while [playing] is true and motion is allowed.
///
/// The angle is kept when playback pauses, so the cover resumes from the same
/// position. Disabling animations shows the cover upright and still.
class _SpinningArtwork extends StatefulWidget {
  const _SpinningArtwork({required this.playing, required this.child});

  final bool playing;
  final Widget child;

  @override
  State<_SpinningArtwork> createState() => _SpinningArtworkState();
}

class _SpinningArtworkState extends State<_SpinningArtwork>
    with SingleTickerProviderStateMixin {
  static const Duration _fullTurn = Duration(seconds: 20);

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: _fullTurn,
  );
  bool _reduceMotion = false;

  bool get _shouldSpin => widget.playing && !_reduceMotion;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion =
        !AppMotion.enabled ||
        (MediaQuery.maybeOf(context)?.disableAnimations ?? false);
    if (_reduceMotion) _controller.value = 0;
    _sync();
  }

  @override
  void didUpdateWidget(covariant _SpinningArtwork oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playing != widget.playing) _sync();
  }

  void _sync() {
    if (!_shouldSpin) {
      _controller.stop();
      return;
    }
    _controller.duration = Duration(
      milliseconds: math.max(
        1,
        (_fullTurn.inMilliseconds * AppMotion.pace).round(),
      ),
    );
    if (!_controller.isAnimating) _controller.repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RotationTransition(
      key: const ValueKey<String>('now-playing-cover-rotation'),
      turns: _controller,
      child: RepaintBoundary(child: widget.child),
    );
  }
}

/// Animates the artwork size when inline lyrics open or close.
class _AnimatedArtwork extends StatelessWidget {
  const _AnimatedArtwork({
    required this.seed,
    this.imagePath,
    this.imageUrl,
    required this.playing,
    required this.size,
  });

  final String seed;
  final String? imagePath;
  final String? imageUrl;
  final bool playing;
  final double size;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: size, end: size),
      duration: _motionDuration(context, 320),
      curve: Curves.easeOutCubic,
      builder: (context, animatedSize, _) => _Artwork(
        seed: seed,
        imagePath: imagePath,
        imageUrl: imageUrl,
        playing: playing,
        size: animatedSize,
      ),
    );
  }
}

/// Places the artwork and the inline lyrics in the wide layout. Without lyrics
/// the artwork fills the stage. With lyrics it gets a little smaller and the
/// compact lyrics sit directly underneath it; the group stays centered.
class _WideCoverStage extends StatelessWidget {
  const _WideCoverStage({
    required this.seed,
    this.imagePath,
    this.imageUrl,
    required this.playing,
    required this.lyricsOpen,
    required this.lyrics,
  });

  final String seed;
  final String? imagePath;
  final String? imageUrl;
  final bool playing;
  final bool lyricsOpen;
  final Widget lyrics;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final fitted = math.min(box.maxWidth, box.maxHeight);
        final closedSize = math.min(520.0, math.max(180.0, fitted - 28));
        final openTarget = math.min(280.0, math.max(200.0, fitted * 0.36));
        final maxForLyrics = math.max(120.0, box.maxHeight - 240.0);
        final coverSize = lyricsOpen
            ? math.min(openTarget, maxForLyrics)
            : closedSize;
        final panelWidth = math.min(620.0, box.maxWidth);
        final lyricsDuration = _motionDuration(context, 280);
        final lyricsBlock = lyricsOpen
            ? Padding(
                padding: const EdgeInsets.only(top: 16),
                child: SizedBox(
                  key: const ValueKey<String>('now-playing-lyrics-area'),
                  width: panelWidth,
                  child: TweenAnimationBuilder<double>(
                    tween: Tween<double>(begin: 0, end: 1),
                    duration: _motionDuration(context, 240),
                    curve: Curves.easeOut,
                    builder: (context, opacity, child) =>
                        Opacity(opacity: opacity, child: child),
                    child: lyrics,
                  ),
                ),
              )
            : const SizedBox.shrink();
        return SizedBox(
          width: box.maxWidth,
          height: box.maxHeight,
          child: SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: box.maxHeight),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    _AnimatedArtwork(
                      seed: seed,
                      imagePath: imagePath,
                      imageUrl: imageUrl,
                      playing: playing,
                      size: coverSize,
                    ),
                    SizedBox(
                      width: panelWidth,
                      child: lyricsDuration == Duration.zero
                          ? lyricsBlock
                          : AnimatedSize(
                              duration: lyricsDuration,
                              curve: Curves.easeOutCubic,
                              alignment: Alignment.topCenter,
                              child: lyricsBlock,
                            ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Places the artwork and the inline lyrics in the scrolling phone layout.
class _NarrowCoverStage extends StatelessWidget {
  const _NarrowCoverStage({
    required this.seed,
    this.imagePath,
    this.imageUrl,
    required this.playing,
    required this.lyricsOpen,
    required this.maxWidth,
    required this.lyrics,
  });

  final String seed;
  final String? imagePath;
  final String? imageUrl;
  final bool playing;
  final bool lyricsOpen;
  final double maxWidth;
  final Widget lyrics;

  @override
  Widget build(BuildContext context) {
    final closedSize = math.max(200.0, math.min(maxWidth, 380.0));
    final openSize = math.min(190.0, math.max(136.0, maxWidth * 0.52));
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620),
        child: Column(
          children: <Widget>[
            _AnimatedArtwork(
              seed: seed,
              imagePath: imagePath,
              imageUrl: imageUrl,
              playing: playing,
              size: lyricsOpen ? openSize : closedSize,
            ),
            if (lyricsOpen) ...<Widget>[
              const SizedBox(height: 16),
              SizedBox(
                key: const ValueKey<String>('now-playing-lyrics-area'),
                width: double.infinity,
                child: lyrics,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The compact inline lyrics under the Now Playing cover. The text sits
/// directly on the Now Playing backdrop, without a panel behind it.
/// Timestamped lyrics show only the line that is being sung.
class _InlineLyrics extends StatelessWidget {
  const _InlineLyrics({
    required this.spotify,
    required this.onClose,
    this.loader,
    this.onlineLoader,
  });

  final bool spotify;
  final VoidCallback onClose;
  final Future<Lyrics?> Function(String path)? loader;
  final Future<Lyrics?> Function(SpotifyTrack track)? onlineLoader;

  @override
  Widget build(BuildContext context) {
    return Column(
      key: const ValueKey<String>('now-playing-inline-lyrics'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 2, 4, 0),
          child: Row(
            children: <Widget>[
              Icon(Icons.lyrics_rounded, size: 17, color: AppColors.accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  tr('Lyrics', 'Liedtext'),
                  style: AppText.bodyStrong.copyWith(fontSize: 13.5),
                ),
              ),
              const SizedBox(width: 8),
              AppIconButton(
                key: const ValueKey<String>('now-playing-lyrics-close'),
                icon: Icons.close_rounded,
                tooltip: tr('Close lyrics', 'Liedtext schließen'),
                size: 36,
                iconSize: 19,
                background: AppColors.surface,
                onPressed: onClose,
              ),
            ],
          ),
        ),
        LyricsView(
          spotify: spotify,
          loader: loader,
          onlineLoader: onlineLoader,
          compact: true,
        ),
      ],
    );
  }
}

class _Details extends StatelessWidget {
  const _Details({
    required this.track,
    required this.large,
    required this.lyricsOpen,
    required this.onToggleLyrics,
  });

  final Track track;
  final bool large;
  final bool lyricsOpen;
  final VoidCallback onToggleLyrics;

  @override
  Widget build(BuildContext context) {
    final player = context.watch<PlayerController>();
    final isFavorite = context.select<LibraryController, bool>(
      (library) => library.isFavorite(track),
    );
    final hasQueue = player.queue.isNotEmpty;
    final sleepAtTrackEnd = player.sleepAtTrackEnd;
    final sleepActive = sleepAtTrackEnd || player.sleepTimerEndsAt != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            MetaBadge(
              label: track.isYouTube
                  ? 'YouTube'
                  : track.albumTag == null
                  ? tr('Single track', 'Einzeltitel')
                  : 'Album',
              icon: track.isYouTube
                  ? Icons.ondemand_video_rounded
                  : track.albumTag == null
                  ? Icons.music_note_rounded
                  : Icons.album_rounded,
              foreground: AppColors.accent,
              background: AppColors.accent.withValues(alpha: 0.1),
            ),
            if (!track.isYouTube && track.albumTag != null)
              MetaBadge(label: track.albumTag!),
            if (track.year != null && track.year! > 0)
              MetaBadge(label: '${track.year}'),
          ],
        ),
        const SizedBox(height: 18),
        Text(
          track.title,
          textAlign: TextAlign.center,
          maxLines: 4,
          overflow: TextOverflow.ellipsis,
          style: AppText.display.copyWith(
            fontSize: large ? 42 : 28,
            height: 1.06,
            letterSpacing: large ? -1.5 : -0.9,
          ),
        ),
        const SizedBox(height: 12),
        Text(
          track.artist,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: AppText.body.copyWith(
            fontSize: large ? 18 : 15.5,
            fontWeight: FontWeight.w600,
            color: AppColors.textDim,
          ),
        ),
        SizedBox(height: large ? 30 : 22),
        SeekRow(
          position: player.position,
          duration: player.duration,
          enabled: true,
          large: true,
          onSeek: (value) => unawaited(player.seek(value)),
        ),
        SizedBox(height: large ? 14 : 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            AppIconButton(
              icon: Icons.shuffle_rounded,
              tooltip: player.shuffle
                  ? tr('Turn shuffle off', 'Zufallswiedergabe ausschalten')
                  : tr('Turn shuffle on', 'Zufallswiedergabe einschalten'),
              active: player.shuffle,
              size: 46,
              iconSize: 22,
              background: player.shuffle
                  ? AppColors.accent.withValues(alpha: 0.12)
                  : null,
              onPressed: hasQueue ? player.toggleShuffle : null,
            ),
            const SizedBox(width: 10),
            AppIconButton(
              icon: Icons.skip_previous_rounded,
              tooltip: tr('Previous track', 'Vorheriger Titel'),
              size: 54,
              iconSize: 31,
              color: AppColors.text,
              onPressed: hasQueue ? () => unawaited(player.previous()) : null,
            ),
            const SizedBox(width: 8),
            PlayCircleButton(
              playing: player.playing,
              busy: player.preparing,
              tooltip: player.hasResumePosition
                  ? tr('Resume', 'Weiterhören')
                  : null,
              size: 74,
              onPressed: () => unawaited(player.togglePlay()),
            ),
            const SizedBox(width: 8),
            AppIconButton(
              icon: Icons.skip_next_rounded,
              tooltip: tr('Next track', 'Nächster Titel'),
              size: 54,
              iconSize: 31,
              color: AppColors.text,
              onPressed: hasQueue ? () => unawaited(player.next()) : null,
            ),
            const SizedBox(width: 10),
            AppIconButton(
              icon: player.repeatMode == RepeatSetting.one
                  ? Icons.repeat_one_rounded
                  : Icons.repeat_rounded,
              tooltip: switch (player.repeatMode) {
                RepeatSetting.off => tr(
                  'Turn repeat on',
                  'Wiederholen einschalten',
                ),
                RepeatSetting.all => tr(
                  'Repeat one track',
                  'Nur einen Titel wiederholen',
                ),
                RepeatSetting.one => tr(
                  'Turn repeat off',
                  'Wiederholen ausschalten',
                ),
              },
              active: player.repeatMode != RepeatSetting.off,
              size: 46,
              iconSize: 24,
              background: player.repeatMode != RepeatSetting.off
                  ? AppColors.accent.withValues(alpha: 0.12)
                  : null,
              onPressed: hasQueue ? player.cycleRepeat : null,
            ),
          ],
        ),
        SizedBox(height: large ? 22 : 18),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 10,
          runSpacing: 10,
          children: <Widget>[
            _SoftAction(
              icon: isFavorite
                  ? Icons.favorite_rounded
                  : Icons.favorite_border_rounded,
              label: isFavorite
                  ? tr('In favorites', 'In Favoriten')
                  : tr('Add to favorites', 'Zu Favoriten'),
              active: isFavorite,
              activeColor: AppColors.rose,
              onTap: () =>
                  context.read<LibraryController>().toggleFavorite(track),
            ),
            _SoftAction(
              icon: Icons.queue_music_rounded,
              label: tr('Queue', 'Warteschlange'),
              onTap: () => unawaited(showQueuePanel(context)),
            ),
            _SoftAction(
              key: const ValueKey<String>('now-playing-lyrics'),
              icon: Icons.lyrics_rounded,
              label: tr('Lyrics', 'Liedtext'),
              active: lyricsOpen,
              onTap: onToggleLyrics,
            ),
            _SoftAction(
              icon: sleepActive
                  ? Icons.bedtime_rounded
                  : Icons.bedtime_outlined,
              label: sleepAtTrackEnd
                  ? tr('Stop after track', 'Stopp nach Titel')
                  : tr('Sleep timer', 'Sleep-Timer'),
              active: sleepActive,
              onTap: () => unawaited(showSleepTimerDialog(context)),
            ),
          ],
        ),
        SizedBox(height: large ? 16 : 12),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 340),
            child: Row(
              children: <Widget>[
                AppIconButton(
                  icon: player.muted
                      ? Icons.volume_off_rounded
                      : player.volume < 0.45
                      ? Icons.volume_down_rounded
                      : Icons.volume_up_rounded,
                  tooltip: player.muted
                      ? tr('Unmute', 'Ton einschalten')
                      : tr('Mute', 'Stummschalten'),
                  size: 34,
                  iconSize: 19,
                  onPressed: player.toggleMute,
                ),
                Expanded(
                  child: SliderTheme(
                    data: SliderThemeData(
                      trackHeight: 3.5,
                      activeTrackColor: player.muted
                          ? AppColors.faint
                          : AppColors.accent,
                      inactiveTrackColor: AppColors.surfaceHigh,
                      thumbColor: AppColors.text,
                      overlayColor: AppColors.accent.withValues(alpha: 0.14),
                      thumbShape: const RoundSliderThumbShape(
                        enabledThumbRadius: 5,
                        elevation: 0,
                        pressedElevation: 0,
                      ),
                      overlayShape: const RoundSliderOverlayShape(
                        overlayRadius: 12,
                      ),
                      trackShape: const RoundedRectSliderTrackShape(),
                    ),
                    child: Slider(
                      value: player.volume.clamp(0.0, 1.0),
                      onChanged: player.setVolume,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _SoftAction extends StatelessWidget {
  const _SoftAction({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
    this.activeColor,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;
  final Color? activeColor;

  @override
  Widget build(BuildContext context) {
    final highlight = activeColor ?? AppColors.accent;
    return Material(
      color: active
          ? highlight.withValues(alpha: 0.1)
          : AppLook.minimal
          ? AppColors.surface
          : AppColors.surface.withValues(alpha: 0.72),
      shape: StadiumBorder(
        side: BorderSide(
          color: active
              ? highlight.withValues(alpha: 0.3)
              : AppLook.minimal
              ? Colors.transparent
              : AppColors.line,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        hoverColor: AppColors.surfaceHigh,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                icon,
                size: 17,
                color: active ? highlight : AppColors.textDim,
              ),
              const SizedBox(width: 8),
              Text(
                label,
                style: TextStyle(
                  fontFamily: AppText.family,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: active ? highlight : AppColors.textDim,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NoTrackView extends StatelessWidget {
  const _NoTrackView({required this.onClose});

  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const Icon(
            Icons.music_note_rounded,
            size: 42,
            color: AppColors.faint,
          ),
          const SizedBox(height: 16),
          Text(tr('Nothing playing', 'Nichts spielt'), style: AppText.title),
          const SizedBox(height: 8),
          Text(
            tr(
              'Choose a track from your library.',
              'Wähle einen Titel aus deiner Bibliothek.',
            ),
            style: AppText.small,
          ),
          const SizedBox(height: 22),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              PillButton(
                label: tr('Close', 'Schließen'),
                icon: Icons.keyboard_arrow_down_rounded,
                primary: false,
                dense: true,
                onPressed: onClose,
              ),
              const SizedBox(width: 10),
              const _SettingsButton(
                key: ValueKey<String>('now-playing-settings'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Spotify playback in the full-window now playing view: the same layout as
/// MyCadence's own playback, with Spotify's transport and device switch.
class _SpotifyNowPlaying extends StatefulWidget {
  const _SpotifyNowPlaying({this.onlineLyricsLoader, this.audioSource});

  final Future<Lyrics?> Function(SpotifyTrack track)? onlineLyricsLoader;
  final AudioAnalysisSource? audioSource;

  @override
  State<_SpotifyNowPlaying> createState() => _SpotifyNowPlayingState();
}

class _SpotifyNowPlayingState extends State<_SpotifyNowPlaying>
    with _LyricsToggle<_SpotifyNowPlaying> {
  @override
  void initState() {
    super.initState();
    // Pick up devices that joined since the last poll.
    unawaited(context.read<SpotifyController>().refreshDevices());
  }

  @override
  Widget build(BuildContext context) {
    final spotify = context.watch<SpotifyController>();
    final current = spotify.playback;
    final track = current?.track;
    final busy = spotify.commandBusy;

    void run(Future<void> Function() action) {
      unawaited(runSpotifyCommand(context, action));
    }

    void seekBy(int seconds) {
      if (track == null || busy) return;
      run(() => spotify.seekPlaybackBy(Duration(seconds: seconds)));
    }

    void adjustVolume(int delta) {
      if (!spotify.canSetVolume) return;
      final target = (spotify.volumePercent ?? 50) + delta;
      run(() => spotify.setPlaybackVolume(target));
    }

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.escape): () {
          if (_lyricsOpen) {
            _toggleLyrics();
            return;
          }
          Navigator.of(context).maybePop();
        },
        const SingleActivator(LogicalKeyboardKey.space): () {
          if (busy) return;
          run(spotify.togglePlayback);
        },
        const SingleActivator(LogicalKeyboardKey.arrowLeft, control: true): () {
          if (track == null || busy) return;
          run(spotify.skipPrevious);
        },
        const SingleActivator(
          LogicalKeyboardKey.arrowRight,
          control: true,
        ): () {
          if (track == null || busy) return;
          run(spotify.skipNext);
        },
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => seekBy(-5),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => seekBy(5),
        const SingleActivator(LogicalKeyboardKey.arrowLeft, shift: true): () =>
            seekBy(-30),
        const SingleActivator(LogicalKeyboardKey.arrowRight, shift: true): () =>
            seekBy(30),
        const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
            adjustVolume(5),
        const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
            adjustVolume(-5),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: AppColors.canvas,
          body: current == null || track == null
              ? SafeArea(
                  child: _SpotifyIdleView(
                    onClose: () => Navigator.of(context).maybePop(),
                  ),
                )
              : _NowPlayingLayout(
                  seed: track.coverSeed,
                  imageUrl: track.coverUrl,
                  playing: current.isPlaying,
                  spotify: true,
                  pulse: NowPlayingPulse(
                    key: const ValueKey<String>('now-playing-pulse'),
                    seed: track.coverSeed,
                    playing: current.isPlaying,
                    // Devices that report no volume keep a neutral strength.
                    volume: (spotify.volumePercent ?? 80) / 100,
                    tempo: 1.0,
                    // Windows loopback and Android playback capture hear
                    // output from this device only, not from remote players.
                    analyzeOutput: Platform.isAndroid
                        ? current.device?.type == 'Smartphone' ||
                              current.device?.type == 'Tablet'
                        : current.device?.type == 'Computer',
                    audioSource: widget.audioSource,
                  ),
                  lyricsOpen: _lyricsOpen,
                  onToggleLyrics: _toggleLyrics,
                  coverAreaKey: _coverAreaKey,
                  onlineLyricsLoader: widget.onlineLyricsLoader,
                  detailsBuilder: (large, lyricsOpen, onToggleLyrics) =>
                      _SpotifyDetails(
                        spotify: spotify,
                        playback: current,
                        track: track,
                        large: large,
                        lyricsOpen: lyricsOpen,
                        onToggleLyrics: onToggleLyrics,
                      ),
                ),
        ),
      ),
    );
  }
}

/// Shown when Spotify has no track right now: offers to start playback (also
/// without pressing play in the Spotify app first) or explains a lost session.
class _SpotifyIdleView extends StatelessWidget {
  const _SpotifyIdleView({required this.onClose});

  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final spotify = context.watch<SpotifyController>();
    final connected = spotify.isConnected;
    final busy = spotify.commandBusy;
    final hasDevices = spotify.devices.isNotEmpty;
    final title = !connected
        ? tr('Spotify is not connected', 'Spotify ist nicht verbunden')
        : tr('Nothing playing on Spotify', 'Nichts läuft auf Spotify');
    final hint = !connected
        ? spotify.error ??
              tr(
                'Connect Spotify again on the Spotify page.',
                'Verbinde Spotify auf der Spotify-Seite erneut.',
              )
        : hasDevices
        ? tr(
            'Press play to start Spotify on your device.',
            'Drücke Abspielen, um Spotify auf deinem Gerät zu starten.',
          )
        : tr(
            'No Spotify device found. Open the Spotify app on your phone or computer, then press play here.',
            'Kein Spotify-Gerät gefunden. Öffne die Spotify-App auf deinem Handy oder Computer und drücke dann hier auf Abspielen.',
          );
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Icon(
              Icons.headphones_rounded,
              size: 42,
              color: AppColors.faint,
            ),
            const SizedBox(height: 16),
            Text(title, textAlign: TextAlign.center, style: AppText.title),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Text(
                hint,
                textAlign: TextAlign.center,
                style: AppText.small,
              ),
            ),
            const SizedBox(height: 22),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (connected) ...<Widget>[
                  PlayCircleButton(
                    key: const Key('spotify-now-playing-toggle'),
                    playing: false,
                    busy: busy,
                    tooltip: tr('Play', 'Abspielen'),
                    size: 46,
                    onPressed: busy
                        ? null
                        : () => unawaited(
                            runSpotifyCommand(context, spotify.togglePlayback),
                          ),
                  ),
                  const SizedBox(width: 12),
                ],
                PillButton(
                  label: tr('Close', 'Schließen'),
                  icon: Icons.keyboard_arrow_down_rounded,
                  primary: false,
                  dense: true,
                  onPressed: onClose,
                ),
                const SizedBox(width: 8),
                const _SettingsButton(
                  key: ValueKey<String>('now-playing-settings'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Title, transport and device switch of the Spotify playback.
class _SpotifyDetails extends StatelessWidget {
  const _SpotifyDetails({
    required this.spotify,
    required this.playback,
    required this.track,
    required this.large,
    required this.lyricsOpen,
    required this.onToggleLyrics,
  });

  final SpotifyController spotify;
  final SpotifyPlayback playback;
  final SpotifyTrack track;
  final bool large;
  final bool lyricsOpen;
  final VoidCallback onToggleLyrics;

  void _openSpotifyPage(BuildContext context) {
    final navigation = Provider.of<NavigationController?>(
      context,
      listen: false,
    );
    Navigator.of(context).maybePop();
    navigation?.openSection(AppSection.spotify);
  }

  @override
  Widget build(BuildContext context) {
    final playing = playback.isPlaying;
    final shuffle = playback.shuffle;
    final repeatMode = playback.repeatMode;
    final busy = spotify.commandBusy;
    final trackDuration = playback.duration > Duration.zero
        ? playback.duration
        : track.duration;
    final devices = spotify.devices;
    final device = playback.device;
    final selectedId = spotify.selectedDevice?.id;

    void run(Future<void> Function() action) {
      unawaited(runSpotifyCommand(context, action));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            MetaBadge(
              label: 'Spotify',
              icon: Icons.headphones_rounded,
              foreground: AppColors.accent,
              background: AppColors.accent.withValues(alpha: 0.1),
            ),
            if (track.album.isNotEmpty) MetaBadge(label: track.album),
          ],
        ),
        const SizedBox(height: 18),
        Text(
          track.title,
          textAlign: TextAlign.center,
          maxLines: 4,
          overflow: TextOverflow.ellipsis,
          style: AppText.display.copyWith(
            fontSize: large ? 42 : 28,
            height: 1.06,
            letterSpacing: large ? -1.5 : -0.9,
          ),
        ),
        const SizedBox(height: 12),
        Text(
          track.artistLine,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: AppText.body.copyWith(
            fontSize: large ? 18 : 15.5,
            fontWeight: FontWeight.w600,
            color: AppColors.textDim,
          ),
        ),
        SizedBox(height: large ? 30 : 22),
        SpotifyTicker(
          spotify: spotify,
          builder: (context, position, liveDuration) => SeekRow(
            key: const ValueKey<String>('spotify-now-playing-seek'),
            position: position,
            duration: liveDuration > Duration.zero
                ? liveDuration
                : trackDuration,
            enabled: !busy,
            large: true,
            onSeek: (value) {
              if (spotify.commandBusy) return;
              run(() => spotify.seekPlayback(value));
            },
          ),
        ),
        SizedBox(height: large ? 14 : 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            AppIconButton(
              key: const Key('spotify-now-playing-shuffle'),
              icon: Icons.shuffle_rounded,
              tooltip: shuffle
                  ? tr('Turn shuffle off', 'Zufallswiedergabe ausschalten')
                  : tr('Turn shuffle on', 'Zufallswiedergabe einschalten'),
              active: shuffle,
              size: 46,
              iconSize: 22,
              background: shuffle
                  ? AppColors.accent.withValues(alpha: 0.12)
                  : null,
              onPressed: busy ? null : () => run(spotify.toggleShuffle),
            ),
            const SizedBox(width: 10),
            AppIconButton(
              key: const Key('spotify-now-playing-previous'),
              icon: Icons.skip_previous_rounded,
              tooltip: tr('Previous track', 'Vorheriger Titel'),
              size: 54,
              iconSize: 31,
              color: AppColors.text,
              onPressed: busy ? null : () => run(spotify.skipPrevious),
            ),
            const SizedBox(width: 8),
            PlayCircleButton(
              key: const Key('spotify-now-playing-toggle'),
              playing: playing,
              busy: busy,
              tooltip: playing ? 'Pause' : tr('Play', 'Abspielen'),
              size: 74,
              onPressed: busy ? null : () => run(spotify.togglePlayback),
            ),
            const SizedBox(width: 8),
            AppIconButton(
              key: const Key('spotify-now-playing-next'),
              icon: Icons.skip_next_rounded,
              tooltip: tr('Next track', 'Nächster Titel'),
              size: 54,
              iconSize: 31,
              color: AppColors.text,
              onPressed: busy ? null : () => run(spotify.skipNext),
            ),
            const SizedBox(width: 10),
            AppIconButton(
              key: const Key('spotify-now-playing-repeat'),
              icon: repeatMode == 'track'
                  ? Icons.repeat_one_rounded
                  : Icons.repeat_rounded,
              tooltip: switch (repeatMode) {
                'context' => tr(
                  'Repeat one track',
                  'Nur einen Titel wiederholen',
                ),
                'track' => tr('Turn repeat off', 'Wiederholen ausschalten'),
                _ => tr('Turn repeat on', 'Wiederholen einschalten'),
              },
              active: repeatMode != 'off',
              size: 46,
              iconSize: 24,
              background: repeatMode != 'off'
                  ? AppColors.accent.withValues(alpha: 0.12)
                  : null,
              onPressed: busy ? null : () => run(spotify.cycleRepeat),
            ),
          ],
        ),
        SizedBox(height: large ? 22 : 18),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 10,
          runSpacing: 10,
          children: <Widget>[
            _SoftAction(
              key: const ValueKey<String>('spotify-now-playing-lyrics'),
              icon: Icons.lyrics_rounded,
              label: tr('Lyrics', 'Liedtext'),
              active: lyricsOpen,
              onTap: onToggleLyrics,
            ),
            _SoftAction(
              icon: Icons.headphones_rounded,
              label: tr('Spotify page', 'Spotify-Seite'),
              onTap: () => _openSpotifyPage(context),
            ),
          ],
        ),
        if (spotify.canSetVolume) ...<Widget>[
          SizedBox(height: large ? 16 : 12),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 340),
              child: SpotifyVolumeSlider(
                key: const ValueKey<String>('spotify-now-playing-volume'),
                spotify: spotify,
                showValue: true,
              ),
            ),
          ),
        ] else if (device != null) ...<Widget>[
          SizedBox(height: large ? 14 : 12),
          Text(
            tr(
              'The volume cannot be changed on this Spotify device.',
              'Die Lautstärke lässt sich auf diesem Spotify-Gerät nicht ändern.',
            ),
            textAlign: TextAlign.center,
            style: AppText.small.copyWith(fontSize: 11.5),
          ),
        ],
        SizedBox(height: large ? 22 : 18),
        if (devices.isNotEmpty) ...<Widget>[
          Text(
            tr('Play on', 'Wiedergabe auf'),
            textAlign: TextAlign.center,
            style: AppText.label.copyWith(color: AppColors.muted),
          ),
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final item in devices)
                Tooltip(
                  message: item.isActive
                      ? tr(
                          '${item.typeLabel}: ${item.name} · active',
                          '${item.typeLabel}: ${item.name} · aktiv',
                        )
                      : tr(
                          'Switch playback to ${item.name}',
                          'Wiedergabe auf ${item.name} umschalten',
                        ),
                  child: FilterPill(
                    key: Key('spotify-now-playing-device-${item.id}'),
                    label: item.isActive
                        ? tr('${item.name} · active', '${item.name} · aktiv')
                        : item.name,
                    selected: item.isActive || item.id == selectedId,
                    onTap: () {
                      if (busy) return;
                      run(() => spotify.transferTo(item));
                    },
                  ),
                ),
            ],
          ),
        ] else if (device != null) ...<Widget>[
          Text(
            tr(
              'Device: ${device.name} (${device.typeLabel})',
              'Gerät: ${device.name} (${device.typeLabel})',
            ),
            textAlign: TextAlign.center,
            style: AppText.small.copyWith(fontSize: 11.5),
          ),
        ],
        if (spotify.freePlan) ...<Widget>[
          const SizedBox(height: 12),
          Text(
            tr(
              'With Spotify Free you can use playlists, favorites and search. To play and pause you need Spotify Premium.',
              'Mit Spotify Free kannst du Playlists, Favoriten und die Suche nutzen. Zum Abspielen und Pausieren brauchst du Spotify Premium.',
            ),
            textAlign: TextAlign.center,
            style: AppText.small.copyWith(fontSize: 11.5),
          ),
        ],
      ],
    );
  }
}
