import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/app_theme.dart';
import '../../core/l10n.dart';
import '../../models/track.dart';
import '../../state/library_controller.dart';
import '../../state/player_controller.dart';
import 'brand_mark.dart';
import 'controls.dart';
import 'cover_art.dart';
import 'lyrics_panel.dart';
import 'queue_panel.dart';
import 'seek_row.dart';
import 'sleep_timer_dialog.dart';

/// Opens the full-window "now playing" view.
Future<void> showNowPlaying(BuildContext context) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: tr('Close now playing', 'Jetzt läuft schließen'),
    barrierColor: AppColors.canvas,
    transitionDuration: AppMotion.dialog,
    pageBuilder: (_, _, _) => const NowPlayingView(),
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

class NowPlayingView extends StatelessWidget {
  const NowPlayingView({super.key});

  @override
  Widget build(BuildContext context) {
    // Only a track change rebuilds the backdrop and artwork. Position ticks
    // rebuild the small details column instead.
    final track = context.select<PlayerController, Track?>(
      (controller) => controller.currentTrack,
    );

    void togglePlayback() {
      final controller = context.read<PlayerController>();
      if (controller.currentTrack != null) {
        unawaited(controller.togglePlay());
      }
    }

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.of(context).maybePop(),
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
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: AppColors.canvas,
          body: track == null
              ? _NoTrackView(onClose: () => Navigator.of(context).maybePop())
              : _NowPlayingBody(track: track),
        ),
      ),
    );
  }
}

class _NowPlayingBody extends StatelessWidget {
  const _NowPlayingBody({required this.track});

  final Track track;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 1060;
        return Stack(
          fit: StackFit.expand,
          children: <Widget>[
            Positioned.fill(child: _AmbientBackdrop(track: track)),
            if (wide)
              Padding(
                padding: const EdgeInsets.fromLTRB(56, 24, 56, 28),
                child: Column(
                  children: <Widget>[
                    _TopRow(onClose: () => Navigator.of(context).maybePop()),
                    const SizedBox(height: 8),
                    Expanded(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: <Widget>[
                          Expanded(
                            flex: 6,
                            child: LayoutBuilder(
                              builder: (context, box) {
                                final fitted = math.min(
                                  box.maxWidth,
                                  box.maxHeight,
                                );
                                final size = math.min(
                                  520.0,
                                  math.max(180.0, fitted - 28),
                                );
                                return Center(
                                  child: _Artwork(track: track, size: size),
                                );
                              },
                            ),
                          ),
                          const SizedBox(width: 52),
                          Expanded(
                            flex: 5,
                            child: SingleChildScrollView(
                              child: _Details(track: track, large: true),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              )
            else
              SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
                child: Column(
                  children: <Widget>[
                    _TopRow(onClose: () => Navigator.of(context).maybePop()),
                    const SizedBox(height: 18),
                    _Artwork(
                      track: track,
                      size: math.max(
                        200,
                        math.min(constraints.maxWidth - 72, 380),
                      ),
                    ),
                    const SizedBox(height: 28),
                    _Details(track: track, large: false),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

class _AmbientBackdrop extends StatefulWidget {
  const _AmbientBackdrop({required this.track});

  final Track track;

  @override
  State<_AmbientBackdrop> createState() => _AmbientBackdropState();
}

class _AmbientBackdropState extends State<_AmbientBackdrop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _drift = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 16000),
  );
  bool _animating = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant _AmbientBackdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.track.coverSeed != widget.track.coverSeed) {
      _sync();
    }
  }

  void _sync() {
    final reduceMotion =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    final shouldAnimate =
        AppMotion.enabled && AppMotion.ambient && !reduceMotion;
    _drift.duration = Duration(
      milliseconds: (16000 * AppMotion.pace).round().clamp(1000, 60000),
    );
    if (shouldAnimate == _animating) return;
    _animating = shouldAnimate;
    if (shouldAnimate) {
      _drift.repeat(reverse: true);
    } else {
      _drift.stop();
      _drift.value = 0;
    }
  }

  @override
  void dispose() {
    _drift.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final track = widget.track;
    final theme = coverThemeFor(track.coverSeed);
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        ColoredBox(color: AppColors.ambientBase),
        RepaintBoundary(
          child: ClipRect(
            child: Opacity(
              opacity: 0.5,
              child: ImageFiltered(
                imageFilter: ui.ImageFilter.blur(sigmaX: 72, sigmaY: 72),
                child: Transform.scale(
                  scale: 1.45,
                  child: CoverArt(
                    seed: track.coverSeed,
                    imagePath: track.coverPath,
                    imageUrl: track.imageUrl,
                    borderRadius: BorderRadius.zero,
                    adaptShape: false,
                  ),
                ),
              ),
            ),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: <Color>[
                AppColors.panelBottom.withValues(alpha: 0.72),
                AppColors.canvas.withValues(alpha: 0.86),
                AppColors.canvas.withValues(alpha: 0.97),
              ],
            ),
          ),
        ),
        AnimatedBuilder(
          animation: _drift,
          builder: (context, _) {
            final t = Curves.easeInOut.transform(_drift.value);
            final glowCenter = Alignment.lerp(
              const Alignment(-0.85, -0.8),
              const Alignment(-0.55, -0.42),
              t,
            )!;
            final accentCenter = Alignment.lerp(
              const Alignment(0.9, 0.95),
              const Alignment(0.62, 0.58),
              1 - t,
            )!;
            return Stack(
              fit: StackFit.expand,
              children: <Widget>[
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: glowCenter,
                      radius: 1.15,
                      colors: <Color>[
                        theme.palette.glow.withValues(alpha: 0.26 + 0.12 * t),
                        theme.palette.glow.withValues(alpha: 0),
                      ],
                    ),
                  ),
                ),
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: accentCenter,
                      radius: 0.9,
                      colors: <Color>[
                        AppColors.accent.withValues(alpha: 0.08 + 0.08 * t),
                        AppColors.accent.withValues(alpha: 0),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ],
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
        // Esc key and the row must not overflow on small screens.
        final compact = constraints.maxWidth < 430;
        return Row(
          children: <Widget>[
            const BrandMark(size: 26),
            const SizedBox(width: 10),
            const Text(
              'Rille',
              style: TextStyle(
                fontFamily: AppText.family,
                fontSize: 21,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.7,
                color: AppColors.text,
              ),
            ),
            const SizedBox(width: 14),
            Container(width: 1, height: 16, color: AppColors.line),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                tr('Now playing', 'Jetzt läuft'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppText.smallStrong,
              ),
            ),
            Tooltip(
              message: compact
                  ? tr('Close now playing', 'Jetzt läuft schließen')
                  : tr('Close (Esc)', 'Schließen (Esc)'),
              child: Material(
                color: AppColors.surface.withValues(alpha: 0.78),
                shape: StadiumBorder(side: BorderSide(color: AppColors.line)),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: onClose,
                  hoverColor: AppColors.surfaceHigh,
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

class _Artwork extends StatelessWidget {
  const _Artwork({required this.track, required this.size});

  final Track track;
  final double size;

  @override
  Widget build(BuildContext context) {
    final theme = coverThemeFor(track.coverSeed);
    final radius = AppLook.circular(26);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: theme.palette.glow.withValues(alpha: 0.3),
            blurRadius: 70,
            spreadRadius: -8,
            offset: const Offset(0, 26),
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.5),
            blurRadius: 42,
            spreadRadius: -12,
            offset: const Offset(0, 22),
          ),
        ],
      ),
      child: CoverArt(
        seed: track.coverSeed,
        imagePath: track.coverPath,
        imageUrl: track.imageUrl,
        borderRadius: radius,
      ),
    );
  }
}

class _Details extends StatelessWidget {
  const _Details({required this.track, required this.large});

  final Track track;
  final bool large;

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
              icon: Icons.lyrics_rounded,
              label: tr('Lyrics', 'Liedtext'),
              onTap: () => unawaited(showLyricsPanel(context)),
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
          : AppColors.surface.withValues(alpha: 0.72),
      shape: StadiumBorder(
        side: BorderSide(
          color: active ? highlight.withValues(alpha: 0.3) : AppColors.line,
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
          Text(
            tr('Nothing playing', 'Nichts spielt'),
            style: AppText.title,
          ),
          const SizedBox(height: 8),
          Text(
            tr(
              'Choose a track from your library.',
              'Wähle einen Titel aus deiner Bibliothek.',
            ),
            style: AppText.small,
          ),
          const SizedBox(height: 22),
          PillButton(
            label: tr('Close', 'Schließen'),
            icon: Icons.keyboard_arrow_down_rounded,
            primary: false,
            dense: true,
            onPressed: onClose,
          ),
        ],
      ),
    );
  }
}
