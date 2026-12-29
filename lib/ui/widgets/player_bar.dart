import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/app_theme.dart';
import '../../core/formatters.dart';
import '../../core/l10n.dart';
import '../../models/track.dart';
import '../../state/library_controller.dart';
import '../../state/player_controller.dart';
import 'controls.dart';
import 'cover_art.dart';
import 'now_playing_view.dart';
import 'queue_panel.dart';
import 'seek_row.dart';

/// Persistent player dock at the bottom of the window.
class PlayerBar extends StatelessWidget {
  const PlayerBar({super.key});

  @override
  Widget build(BuildContext context) {
    final player = context.watch<PlayerController>();
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 1040;
        return Container(
          height: 94,
          decoration: BoxDecoration(
            color: AppColors.canvas,
            border: Border(top: BorderSide(color: AppColors.lineSoft)),
          ),
          child: compact
              ? _CompactBar(player: player)
              : _FullBar(player: player),
        );
      },
    );
  }
}

class _FullBar extends StatelessWidget {
  const _FullBar({required this.player});

  final PlayerController player;

  @override
  Widget build(BuildContext context) {
    final track = player.currentTrack;
    final hasTrack = track != null;
    final hasQueue = player.queue.isNotEmpty;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 22),
      child: Row(
        children: <Widget>[
          Expanded(
            flex: 4,
            child: _NowPlayingInfo(player: player, track: track),
          ),
          Expanded(
            flex: 5,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        AppIconButton(
                          icon: Icons.shuffle_rounded,
                          tooltip: player.shuffle
                              ? tr(
                                  'Turn shuffle off',
                                  'Zufallswiedergabe ausschalten',
                                )
                              : tr(
                                  'Turn shuffle on',
                                  'Zufallswiedergabe einschalten',
                                ),
                          active: player.shuffle,
                          size: 34,
                          iconSize: 18,
                          background: player.shuffle
                              ? AppColors.accent.withValues(alpha: 0.12)
                              : null,
                          onPressed: hasQueue ? player.toggleShuffle : null,
                        ),
                        const SizedBox(width: 2),
                        AppIconButton(
                          icon: Icons.skip_previous_rounded,
                          tooltip: tr('Previous track', 'Vorheriger Titel'),
                          size: 38,
                          iconSize: 24,
                          color: AppColors.text,
                          onPressed: hasQueue
                              ? () => unawaited(player.previous())
                              : null,
                        ),
                        const SizedBox(width: 2),
                        PlayCircleButton(
                          playing: player.playing,
                          busy: player.preparing,
                          tooltip: player.hasResumePosition
                              ? tr('Resume', 'Weiterhören')
                              : null,
                          size: 44,
                          onPressed: hasTrack
                              ? () => unawaited(player.togglePlay())
                              : null,
                        ),
                        const SizedBox(width: 2),
                        AppIconButton(
                          icon: Icons.skip_next_rounded,
                          tooltip: tr('Next track', 'Nächster Titel'),
                          size: 38,
                          iconSize: 24,
                          color: AppColors.text,
                          onPressed: hasQueue
                              ? () => unawaited(player.next())
                              : null,
                        ),
                        const SizedBox(width: 2),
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
                          size: 34,
                          iconSize: 19,
                          background: player.repeatMode != RepeatSetting.off
                              ? AppColors.accent.withValues(alpha: 0.12)
                              : null,
                          onPressed: hasQueue ? player.cycleRepeat : null,
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    SeekRow(
                      position: player.position,
                      duration: player.duration,
                      enabled: hasTrack,
                      onSeek: (value) => unawaited(player.seek(value)),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Expanded(
            flex: 4,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: <Widget>[
                AppIconButton(
                  icon: _volumeIcon(player.volume),
                  tooltip: player.muted
                      ? tr('Unmute', 'Ton einschalten')
                      : tr('Mute', 'Stummschalten'),
                  size: 34,
                  iconSize: 19,
                  onPressed: player.toggleMute,
                ),
                SizedBox(
                  width: 104,
                  height: 28,
                  child: SliderTheme(
                    data: SliderThemeData(
                      trackHeight: 3,
                      activeTrackColor: player.muted
                          ? AppColors.faint
                          : AppColors.accent,
                      inactiveTrackColor: AppColors.surfaceHigh,
                      thumbColor: AppColors.text,
                      overlayColor: AppColors.accent.withValues(alpha: 0.14),
                      thumbShape: const RoundSliderThumbShape(
                        enabledThumbRadius: 4.5,
                        elevation: 0,
                        pressedElevation: 0,
                      ),
                      overlayShape: const RoundSliderOverlayShape(
                        overlayRadius: 11,
                      ),
                      trackShape: const RoundedRectSliderTrackShape(),
                    ),
                    child: Slider(
                      value: player.volume.clamp(0.0, 1.0),
                      onChanged: player.setVolume,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                AppIconButton(
                  icon: Icons.queue_music_rounded,
                  tooltip: tr('Open queue', 'Warteschlange öffnen'),
                  size: 38,
                  iconSize: 21,
                  background: AppColors.surface,
                  onPressed: () => unawaited(showQueuePanel(context)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  IconData _volumeIcon(double volume) {
    if (volume <= 0.001) return Icons.volume_off_rounded;
    if (volume < 0.45) return Icons.volume_down_rounded;
    return Icons.volume_up_rounded;
  }
}

class _CompactBar extends StatelessWidget {
  const _CompactBar({required this.player});

  final PlayerController player;

  @override
  Widget build(BuildContext context) {
    final track = player.currentTrack;
    final hasQueue = player.queue.isNotEmpty;
    return Column(
      children: <Widget>[
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: _NowPlayingInfo(
                    player: player,
                    track: track,
                    showFavorite: false,
                  ),
                ),
                AppIconButton(
                  icon: Icons.skip_previous_rounded,
                  tooltip: tr('Previous track', 'Vorheriger Titel'),
                  size: 36,
                  iconSize: 24,
                  color: AppColors.text,
                  onPressed: hasQueue
                      ? () => unawaited(player.previous())
                      : null,
                ),
                PlayCircleButton(
                  playing: player.playing,
                  busy: player.preparing,
                  tooltip: player.hasResumePosition
                      ? tr('Resume', 'Weiterhören')
                      : null,
                  size: 42,
                  onPressed: track != null
                      ? () => unawaited(player.togglePlay())
                      : null,
                ),
                AppIconButton(
                  icon: Icons.skip_next_rounded,
                  tooltip: tr('Next track', 'Nächster Titel'),
                  size: 36,
                  iconSize: 24,
                  color: AppColors.text,
                  onPressed: hasQueue ? () => unawaited(player.next()) : null,
                ),
                const SizedBox(width: 4),
                AppIconButton(
                  icon: Icons.queue_music_rounded,
                  tooltip: tr('Open queue', 'Warteschlange öffnen'),
                  size: 36,
                  iconSize: 20,
                  background: AppColors.surface,
                  onPressed: () => unawaited(showQueuePanel(context)),
                ),
              ],
            ),
          ),
        ),
        SizedBox(
          height: 2,
          child: Align(
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: player.progress,
              child: Container(color: AppColors.accent),
            ),
          ),
        ),
      ],
    );
  }
}

class _NowPlayingInfo extends StatelessWidget {
  const _NowPlayingInfo({
    required this.player,
    required this.track,
    this.showFavorite = true,
  });

  final PlayerController player;
  final Track? track;
  final bool showFavorite;

  @override
  Widget build(BuildContext context) {
    final current = track;
    final isFavorite = current == null
        ? false
        : context.select<LibraryController, bool>(
            (library) => library.isFavorite(current),
          );

    Widget cover;
    if (current == null) {
      cover = Container(
        width: 54,
        height: 54,
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: AppLook.circular(12),
          border: Border.all(color: AppColors.lineSoft),
        ),
        child: const Icon(
          Icons.music_note_rounded,
          color: AppColors.faint,
          size: 22,
        ),
      );
    } else {
      final radius = AppLook.circular(12);
      cover = Tooltip(
        message: tr('Open now playing', 'Jetzt läuft öffnen'),
        child: HoverBuilder(
          builder: (context, hovered) {
            return GestureDetector(
              onTap: () => unawaited(showNowPlaying(context)),
              child: SizedBox(
                width: 54,
                height: 54,
                child: Stack(
                  fit: StackFit.expand,
                  children: <Widget>[
                    CoverArt(
                      seed: current.coverSeed,
                      imagePath: current.coverPath,
                      imageUrl: current.imageUrl,
                      borderRadius: radius,
                    ),
                    AnimatedOpacity(
                      opacity: hovered ? 1 : 0,
                      duration: AppMotion.duration(140),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.48),
                          borderRadius: radius,
                        ),
                        child: const Icon(
                          Icons.open_in_full_rounded,
                          color: AppColors.text,
                          size: 18,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      );
    }

    return Row(
      children: <Widget>[
        cover,
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                current?.title ?? tr('Nothing playing', 'Nichts spielt'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppText.bodyStrong.copyWith(
                  fontSize: 14.5,
                  color: current == null ? AppColors.textDim : AppColors.text,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                current == null
                    ? tr('Choose a track', 'Wähle einen Titel aus')
                    : player.hasResumePosition
                    ? tr(
                        '${current.artist} · resumes at ${formatClock(player.position)}',
                        '${current.artist} · weiter bei ${formatClock(player.position)}',
                      )
                    : current.artist,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppText.small.copyWith(
                  color: player.hasResumePosition ? AppColors.accent : null,
                ),
              ),
            ],
          ),
        ),
        if (showFavorite && current != null)
          AppIconButton(
            icon: isFavorite
                ? Icons.favorite_rounded
                : Icons.favorite_border_rounded,
            tooltip: isFavorite
                ? tr('Remove from favorites', 'Aus Favoriten entfernen')
                : tr('Add to favorites', 'Zu Favoriten hinzufügen'),
            size: 34,
            iconSize: 18,
            active: isFavorite,
            activeColor: AppColors.rose,
            color: AppColors.muted,
            onPressed: () =>
                context.read<LibraryController>().toggleFavorite(current),
          ),
      ],
    );
  }
}
