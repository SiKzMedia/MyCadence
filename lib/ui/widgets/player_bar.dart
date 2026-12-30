import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/app_theme.dart';
import '../../core/formatters.dart';
import '../../core/l10n.dart';
import '../../models/spotify.dart';
import '../../models/track.dart';
import '../../state/library_controller.dart';
import '../../state/navigation_controller.dart';
import '../../state/playback_source_controller.dart';
import '../../state/player_controller.dart';
import '../../state/spotify_controller.dart';
import 'controls.dart';
import 'cover_art.dart';
import 'now_playing_view.dart';
import 'queue_panel.dart';
import 'seek_row.dart';

/// Persistent player dock at the bottom of the window.
///
/// It shows Rille's own playback, or the Spotify playback on a connected
/// device. The switch on the right picks the source; playback in Rille or
/// Spotify also takes the bar over automatically.
class PlayerBar extends StatelessWidget {
  const PlayerBar({super.key});

  @override
  Widget build(BuildContext context) {
    final player = context.watch<PlayerController>();
    final spotify = context.watch<SpotifyController>();
    final source = context.watch<PlaybackSourceController>();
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
              ? _CompactBar(player: player, spotify: spotify, source: source)
              : _FullBar(player: player, spotify: spotify, source: source),
        );
      },
    );
  }
}

/// Runs a Spotify command and shows a rejected command as a snackbar, so
/// errors are visible above the bar and not only on the Spotify page.
Future<void> runSpotifyCommand(
  BuildContext context,
  Future<void> Function() action,
) async {
  final spotify = context.read<SpotifyController>();
  await action();
  if (!context.mounted) return;
  final notice = spotify.notice;
  if (spotify.noticeIsError && notice != null) {
    showAppSnack(context, notice, error: true);
    return;
  }
  // An expired sign-in ends the session without a notice: say why the
  // command failed and the bar went back to Rille's player.
  final error = spotify.error;
  if (!spotify.isConnected && error != null) {
    showAppSnack(context, error, error: true);
  }
}

class _FullBar extends StatelessWidget {
  const _FullBar({
    required this.player,
    required this.spotify,
    required this.source,
  });

  final PlayerController player;
  final SpotifyController spotify;
  final PlaybackSourceController source;

  @override
  Widget build(BuildContext context) {
    final spotifyShown = source.showsSpotify;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 22),
      child: Row(
        children: <Widget>[
          Expanded(
            flex: 4,
            child: spotifyShown
                ? _SpotifyNowPlayingInfo(spotify: spotify)
                : _NowPlayingInfo(player: player, track: player.currentTrack),
          ),
          Expanded(
            flex: 5,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: spotifyShown
                    ? _SpotifyTransport(spotify: spotify)
                    : _LocalTransport(player: player),
              ),
            ),
          ),
          Expanded(
            flex: 4,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: <Widget>[
                if (spotifyShown)
                  _SpotifyDeviceButton(spotify: spotify)
                else
                  _LocalSideControls(player: player),
                if (spotify.isConnected) ...<Widget>[
                  const SizedBox(width: 8),
                  _SourceSwitch(source: source, spotifyShown: spotifyShown),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Shuffle, previous, play, next and repeat in one row. Rille's own player
/// and Spotify share the layout; only icons, labels and callbacks differ.
class _TransportRow extends StatelessWidget {
  const _TransportRow({
    this.shuffleKey,
    required this.shuffleActive,
    required this.shuffleTooltip,
    required this.onShuffle,
    this.previousKey,
    required this.onPrevious,
    this.playKey,
    required this.playing,
    this.playBusy = false,
    required this.playTooltip,
    required this.onPlay,
    this.nextKey,
    required this.onNext,
    this.repeatKey,
    required this.repeatIcon,
    required this.repeatActive,
    required this.repeatTooltip,
    required this.onRepeat,
  });

  final Key? shuffleKey;
  final bool shuffleActive;
  final String shuffleTooltip;
  final VoidCallback? onShuffle;
  final Key? previousKey;
  final VoidCallback? onPrevious;
  final Key? playKey;
  final bool playing;
  final bool playBusy;
  final String? playTooltip;
  final VoidCallback? onPlay;
  final Key? nextKey;
  final VoidCallback? onNext;
  final Key? repeatKey;
  final IconData repeatIcon;
  final bool repeatActive;
  final String repeatTooltip;
  final VoidCallback? onRepeat;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        AppIconButton(
          key: shuffleKey,
          icon: Icons.shuffle_rounded,
          tooltip: shuffleTooltip,
          active: shuffleActive,
          size: 34,
          iconSize: 18,
          background: shuffleActive
              ? AppColors.accent.withValues(alpha: 0.12)
              : null,
          onPressed: onShuffle,
        ),
        const SizedBox(width: 2),
        AppIconButton(
          key: previousKey,
          icon: Icons.skip_previous_rounded,
          tooltip: tr('Previous track', 'Vorheriger Titel'),
          size: 38,
          iconSize: 24,
          color: AppColors.text,
          onPressed: onPrevious,
        ),
        const SizedBox(width: 2),
        PlayCircleButton(
          key: playKey,
          playing: playing,
          busy: playBusy,
          tooltip: playTooltip,
          size: 44,
          onPressed: onPlay,
        ),
        const SizedBox(width: 2),
        AppIconButton(
          key: nextKey,
          icon: Icons.skip_next_rounded,
          tooltip: tr('Next track', 'Nächster Titel'),
          size: 38,
          iconSize: 24,
          color: AppColors.text,
          onPressed: onNext,
        ),
        const SizedBox(width: 2),
        AppIconButton(
          key: repeatKey,
          icon: repeatIcon,
          tooltip: repeatTooltip,
          active: repeatActive,
          size: 34,
          iconSize: 19,
          background: repeatActive
              ? AppColors.accent.withValues(alpha: 0.12)
              : null,
          onPressed: onRepeat,
        ),
      ],
    );
  }
}

/// Transport buttons and seek bar for Rille's own playback.
class _LocalTransport extends StatelessWidget {
  const _LocalTransport({required this.player});

  final PlayerController player;

  @override
  Widget build(BuildContext context) {
    final hasTrack = player.currentTrack != null;
    final hasQueue = player.queue.isNotEmpty;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        _TransportRow(
          shuffleActive: player.shuffle,
          shuffleTooltip: player.shuffle
              ? tr('Turn shuffle off', 'Zufallswiedergabe ausschalten')
              : tr('Turn shuffle on', 'Zufallswiedergabe einschalten'),
          onShuffle: hasQueue ? player.toggleShuffle : null,
          onPrevious: hasQueue ? () => unawaited(player.previous()) : null,
          playing: player.playing,
          playBusy: player.preparing,
          playTooltip: player.hasResumePosition
              ? tr('Resume', 'Weiterhören')
              : null,
          onPlay: hasTrack ? () => unawaited(player.togglePlay()) : null,
          onNext: hasQueue ? () => unawaited(player.next()) : null,
          repeatIcon: player.repeatMode == RepeatSetting.one
              ? Icons.repeat_one_rounded
              : Icons.repeat_rounded,
          repeatActive: player.repeatMode != RepeatSetting.off,
          repeatTooltip: switch (player.repeatMode) {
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
          onRepeat: hasQueue ? player.cycleRepeat : null,
        ),
        const SizedBox(height: 2),
        SeekRow(
          position: player.position,
          duration: player.duration,
          enabled: hasTrack,
          onSeek: (value) => unawaited(player.seek(value)),
        ),
      ],
    );
  }
}

/// Volume slider and queue button for Rille's own playback.
class _LocalSideControls extends StatelessWidget {
  const _LocalSideControls({required this.player});

  final PlayerController player;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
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
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 11),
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
    );
  }

  IconData _volumeIcon(double volume) {
    if (volume <= 0.001) return Icons.volume_off_rounded;
    if (volume < 0.45) return Icons.volume_down_rounded;
    return Icons.volume_up_rounded;
  }
}

/// Transport buttons and seek bar for the Spotify playback on a connected
/// device.
class _SpotifyTransport extends StatelessWidget {
  const _SpotifyTransport({required this.spotify});

  final SpotifyController spotify;

  @override
  Widget build(BuildContext context) {
    final playback = spotify.playback;
    final hasTrack = playback?.track != null;
    final playing = playback?.isPlaying ?? false;
    final shuffle = playback?.shuffle ?? false;
    final repeatMode = playback?.repeatMode ?? 'off';
    final busy = spotify.commandBusy;
    final canControl = hasTrack && !busy;

    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        _TransportRow(
          shuffleKey: const Key('spotify-bar-shuffle'),
          shuffleActive: shuffle,
          shuffleTooltip: shuffle
              ? tr('Turn shuffle off', 'Zufallswiedergabe ausschalten')
              : tr('Turn shuffle on', 'Zufallswiedergabe einschalten'),
          onShuffle: canControl
              ? () =>
                    unawaited(runSpotifyCommand(context, spotify.toggleShuffle))
              : null,
          previousKey: const Key('spotify-bar-previous'),
          onPrevious: canControl
              ? () =>
                    unawaited(runSpotifyCommand(context, spotify.skipPrevious))
              : null,
          playKey: const Key('spotify-bar-toggle'),
          playing: playing,
          playTooltip: playing ? 'Pause' : tr('Play', 'Abspielen'),
          // Play also starts Spotify when nothing is playing yet: the command
          // goes to the active device or the device picked in the menu.
          onPlay: busy
              ? null
              : () => unawaited(
                  runSpotifyCommand(context, spotify.togglePlayback),
                ),
          nextKey: const Key('spotify-bar-next'),
          onNext: canControl
              ? () => unawaited(runSpotifyCommand(context, spotify.skipNext))
              : null,
          repeatKey: const Key('spotify-bar-repeat'),
          repeatIcon: repeatMode == 'track'
              ? Icons.repeat_one_rounded
              : Icons.repeat_rounded,
          repeatActive: repeatMode != 'off',
          repeatTooltip: switch (repeatMode) {
            'context' => tr('Repeat one track', 'Nur einen Titel wiederholen'),
            'track' => tr('Turn repeat off', 'Wiederholen ausschalten'),
            _ => tr('Turn repeat on', 'Wiederholen einschalten'),
          },
          onRepeat: canControl
              ? () => unawaited(runSpotifyCommand(context, spotify.cycleRepeat))
              : null,
        ),
        const SizedBox(height: 2),
        _SpotifyTicker(
          spotify: spotify,
          builder: (context, position, duration) => SeekRow(
            position: position,
            duration: duration,
            enabled: hasTrack,
            onSeek: (value) {
              if (spotify.commandBusy) return;
              unawaited(
                runSpotifyCommand(context, () => spotify.seekPlayback(value)),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Rebuilds its child every second while Spotify plays, so the progress
/// moves smoothly between the five-second polls.
class _SpotifyTicker extends StatefulWidget {
  const _SpotifyTicker({required this.spotify, required this.builder});

  final SpotifyController spotify;
  final Widget Function(
    BuildContext context,
    Duration position,
    Duration duration,
  )
  builder;

  @override
  State<_SpotifyTicker> createState() => _SpotifyTickerState();
}

class _SpotifyTickerState extends State<_SpotifyTicker> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _syncTimer();
  }

  @override
  void didUpdateWidget(covariant _SpotifyTicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncTimer();
  }

  void _syncTimer() {
    final playing = widget.spotify.playback?.isPlaying ?? false;
    if (playing && _timer == null) {
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    } else if (!playing && _timer != null) {
      _timer?.cancel();
      _timer = null;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _timer = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final playback = widget.spotify.playback;
    return widget.builder(
      context,
      widget.spotify.liveProgress,
      playback?.duration ?? Duration.zero,
    );
  }
}

/// Cover, source line, title and artist of the Spotify playback, or a short
/// hint when nothing is playing on Spotify.
class _SpotifyNowPlayingInfo extends StatelessWidget {
  const _SpotifyNowPlayingInfo({required this.spotify, this.compact = false});

  final SpotifyController spotify;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final playback = spotify.playback;
    final track = playback?.track;
    final device = playback?.device;
    final playing = playback?.isPlaying ?? false;

    Widget cover;
    if (track == null) {
      cover = Container(
        width: 54,
        height: 54,
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: AppLook.circular(12),
          border: Border.all(color: AppColors.lineSoft),
        ),
        child: const Icon(
          Icons.headphones_rounded,
          color: AppColors.faint,
          size: 22,
        ),
      );
    } else {
      final radius = AppLook.circular(12);
      cover = Tooltip(
        message: tr('Open Spotify', 'Spotify öffnen'),
        child: HoverBuilder(
          builder: (context, hovered) {
            return GestureDetector(
              onTap: () => Provider.of<NavigationController?>(
                context,
                listen: false,
              )?.openSection(AppSection.spotify),
              child: SizedBox(
                width: 54,
                height: 54,
                child: Stack(
                  fit: StackFit.expand,
                  children: <Widget>[
                    CoverArt(
                      seed: track.coverSeed,
                      imageUrl: track.coverUrl,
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
                          Icons.headphones_rounded,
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

    final deviceName = compact ? null : device?.name;
    // With very large system fonts the source line is dropped, so title and
    // artist still fit next to the cover in the fixed bar height.
    final showSourceLine = MediaQuery.textScalerOf(context).scale(10) <= 14.5;
    final title = track == null
        ? tr('Nothing playing on Spotify', 'Nichts läuft auf Spotify')
        : track.title;
    final subtitle = track == null
        ? tr(
            'Press play to start Spotify on your device.',
            'Drücke Abspielen, um Spotify auf deinem Gerät zu starten.',
          )
        : track.artistLine;

    return Row(
      children: <Widget>[
        cover,
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              if (showSourceLine) ...<Widget>[
                Row(
                  children: <Widget>[
                    Text(
                      'Spotify',
                      style: AppText.label.copyWith(
                        color: playing ? AppColors.accent : AppColors.muted,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.3,
                      ),
                    ),
                    if (deviceName != null) ...<Widget>[
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          '· $deviceName',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.small.copyWith(
                            color: AppColors.faint,
                            fontSize: 10.5,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 1),
              ],
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppText.bodyStrong.copyWith(
                  fontSize: 14.5,
                  color: track == null ? AppColors.textDim : AppColors.text,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppText.small,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Opens the Spotify Connect devices as a menu and moves playback to the
/// chosen device.
class _SpotifyDeviceButton extends StatelessWidget {
  const _SpotifyDeviceButton({required this.spotify});

  final SpotifyController spotify;

  Future<void> _openMenu(BuildContext context) async {
    final button = context.findRenderObject() as RenderBox?;
    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (button == null || overlay == null) return;
    final devices = spotify.devices;
    final activeId = spotify.selectedDevice?.id;
    // The list is refreshed in the background; the next open shows new
    // devices even when this request finishes after the menu opened.
    unawaited(spotify.refreshDevices());
    final selected = await showMenu<SpotifyDevice>(
      context: context,
      position: RelativeRect.fromRect(
        Rect.fromPoints(
          button.localToGlobal(Offset.zero, ancestor: overlay),
          button.localToGlobal(
            button.size.bottomRight(Offset.zero),
            ancestor: overlay,
          ),
        ),
        Offset.zero & overlay.size,
      ),
      items: devices.isEmpty
          ? <PopupMenuEntry<SpotifyDevice>>[
              PopupMenuItem<SpotifyDevice>(
                enabled: false,
                child: Text(
                  tr('No Spotify device found', 'Kein Spotify-Gerät gefunden'),
                  style: AppText.small,
                ),
              ),
            ]
          : <PopupMenuEntry<SpotifyDevice>>[
              for (final device in devices)
                PopupMenuItem<SpotifyDevice>(
                  value: device,
                  child: Row(
                    children: <Widget>[
                      Icon(
                        device.id == activeId
                            ? Icons.check_rounded
                            : Icons.speaker_rounded,
                        size: 16,
                        color: device.id == activeId
                            ? AppColors.accent
                            : AppColors.muted,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Text(
                              device.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppText.smallStrong.copyWith(
                                color: AppColors.text,
                              ),
                            ),
                            Text(
                              device.typeLabel,
                              style: AppText.small.copyWith(fontSize: 11),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
            ],
    );
    if (selected == null || selected.id == activeId || !context.mounted) {
      return;
    }
    await runSpotifyCommand(context, () => spotify.transferTo(selected));
  }

  @override
  Widget build(BuildContext context) {
    final device = spotify.selectedDevice;
    return AppIconButton(
      key: const Key('spotify-bar-device'),
      icon: Icons.speaker_group_rounded,
      tooltip: device == null
          ? tr('Change Spotify device', 'Spotify-Gerät wechseln')
          : tr('Device: ${device.name}', 'Gerät: ${device.name}'),
      size: 38,
      iconSize: 20,
      background: AppColors.surface,
      onPressed: () => unawaited(_openMenu(context)),
    );
  }
}

/// Two-part switch between Rille's own playback and Spotify, shown while
/// Spotify is connected.
class _SourceSwitch extends StatelessWidget {
  const _SourceSwitch({required this.source, required this.spotifyShown});

  final PlaybackSourceController source;
  final bool spotifyShown;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 36,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadii.pill),
        border: Border.all(color: AppColors.lineSoft),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          _SourceSegment(
            key: const Key('player-source-local'),
            icon: Icons.library_music_rounded,
            tooltip: tr('Show Rille playback', 'Wiedergabe in Rille anzeigen'),
            selected: !spotifyShown,
            onTap: () => source.select(PlaybackSource.local),
          ),
          _SourceSegment(
            key: const Key('player-source-spotify'),
            icon: Icons.headphones_rounded,
            tooltip: tr('Show Spotify playback', 'Spotify-Wiedergabe anzeigen'),
            selected: spotifyShown,
            onTap: () => source.select(PlaybackSource.spotify),
          ),
        ],
      ),
    );
  }
}

class _SourceSegment extends StatelessWidget {
  const _SourceSegment({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        selected: selected,
        label: tooltip,
        child: Material(
          color: selected ? AppColors.accent : Colors.transparent,
          shape: const StadiumBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            hoverColor: selected
                ? Colors.black.withValues(alpha: 0.06)
                : AppColors.surfaceHigh,
            child: SizedBox(
              width: 32,
              height: 30,
              child: Icon(
                icon,
                size: 17,
                color: selected ? AppColors.accentInk : AppColors.muted,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CompactBar extends StatelessWidget {
  const _CompactBar({
    required this.player,
    required this.spotify,
    required this.source,
  });

  final PlayerController player;
  final SpotifyController spotify;
  final PlaybackSourceController source;

  @override
  Widget build(BuildContext context) {
    final spotifyShown = source.showsSpotify;
    final playback = spotify.playback;
    final hasSpotifyTrack = playback?.track != null;
    final busy = spotify.commandBusy;
    final canControl = hasSpotifyTrack && !busy;
    final hasQueue = player.queue.isNotEmpty;
    return Column(
      children: <Widget>[
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: spotifyShown
                      ? _SpotifyNowPlayingInfo(spotify: spotify, compact: true)
                      : _NowPlayingInfo(
                          player: player,
                          track: player.currentTrack,
                          showFavorite: false,
                        ),
                ),
                if (spotifyShown) ...<Widget>[
                  AppIconButton(
                    key: const Key('spotify-bar-previous'),
                    icon: Icons.skip_previous_rounded,
                    tooltip: tr('Previous track', 'Vorheriger Titel'),
                    size: 36,
                    iconSize: 24,
                    color: AppColors.text,
                    onPressed: canControl
                        ? () => unawaited(
                            runSpotifyCommand(context, spotify.skipPrevious),
                          )
                        : null,
                  ),
                  PlayCircleButton(
                    key: const Key('spotify-bar-toggle'),
                    playing: playback?.isPlaying ?? false,
                    tooltip: (playback?.isPlaying ?? false)
                        ? 'Pause'
                        : tr('Play', 'Abspielen'),
                    size: 42,
                    onPressed: busy
                        ? null
                        : () => unawaited(
                            runSpotifyCommand(context, spotify.togglePlayback),
                          ),
                  ),
                  AppIconButton(
                    key: const Key('spotify-bar-next'),
                    icon: Icons.skip_next_rounded,
                    tooltip: tr('Next track', 'Nächster Titel'),
                    size: 36,
                    iconSize: 24,
                    color: AppColors.text,
                    onPressed: canControl
                        ? () => unawaited(
                            runSpotifyCommand(context, spotify.skipNext),
                          )
                        : null,
                  ),
                ] else ...<Widget>[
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
                    onPressed: player.currentTrack != null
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
                if (spotify.isConnected) ...<Widget>[
                  const SizedBox(width: 2),
                  AppIconButton(
                    key: const Key('player-source-toggle'),
                    icon: spotifyShown
                        ? Icons.library_music_rounded
                        : Icons.headphones_rounded,
                    tooltip: spotifyShown
                        ? tr(
                            'Show Rille playback',
                            'Wiedergabe in Rille anzeigen',
                          )
                        : tr(
                            'Show Spotify playback',
                            'Spotify-Wiedergabe anzeigen',
                          ),
                    size: 34,
                    iconSize: 18,
                    active: spotifyShown,
                    color: AppColors.muted,
                    background: spotifyShown
                        ? AppColors.accent.withValues(alpha: 0.14)
                        : AppColors.surface,
                    onPressed: () => source.select(
                      spotifyShown
                          ? PlaybackSource.local
                          : PlaybackSource.spotify,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        if (spotifyShown)
          _SpotifyTicker(
            spotify: spotify,
            builder: (context, position, duration) => _ProgressLine(
              fraction: duration > Duration.zero
                  ? (position.inMilliseconds / duration.inMilliseconds).clamp(
                      0.0,
                      1.0,
                    )
                  : 0,
            ),
          )
        else
          _ProgressLine(fraction: player.progress),
      ],
    );
  }
}

class _ProgressLine extends StatelessWidget {
  const _ProgressLine({required this.fraction});

  final double fraction;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 2,
      child: Align(
        alignment: Alignment.centerLeft,
        child: FractionallySizedBox(
          widthFactor: fraction.clamp(0.0, 1.0),
          child: Container(color: AppColors.accent),
        ),
      ),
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
