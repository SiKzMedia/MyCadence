import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/app_theme.dart';
import '../../core/formatters.dart';
import '../../core/l10n.dart';
import '../../models/track.dart';
import '../../state/library_controller.dart';
import '../../state/player_controller.dart';
import 'add_to_playlist_button.dart';
import 'add_to_queue_button.dart';
import 'controls.dart';
import 'cover_art.dart';

/// A track list row used in album pages, search results and the song table.
class TrackRow extends StatelessWidget {
  const TrackRow({
    super.key,
    required this.track,
    required this.queue,
    this.index,
    this.showCover = true,
    this.showArtist = true,
    this.showAlbum = false,
    this.showFavorite = true,
    this.showPlaylist = true,
  });

  final Track track;
  final List<Track> queue;

  /// One-based number shown in front of the title.
  final int? index;
  final bool showCover;
  final bool showArtist;
  final bool showAlbum;
  final bool showFavorite;
  final bool showPlaylist;

  @override
  Widget build(BuildContext context) {
    final playerState = context
        .select<
          PlayerController,
          ({String? path, bool playing, bool preparing})
        >(
          (player) => (
            path: player.currentTrack?.path,
            playing: player.playing,
            preparing: player.preparing,
          ),
        );
    final isCurrent = playerState.path == track.path;
    final isFavorite = context.select<LibraryController, bool>(
      (library) => library.isFavorite(track),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 760;
        final medium = constraints.maxWidth >= 560;
        final canShowAlbum = showAlbum && wide;
        final canShowCover = showCover && medium;

        return HoverBuilder(
          builder: (context, hovered) {
            final background = hovered
                ? Colors.white.withValues(alpha: 0.055)
                : isCurrent
                ? AppColors.accent.withValues(alpha: 0.075)
                : Colors.transparent;

            void onTap() {
              final player = context.read<PlayerController>();
              if (isCurrent) {
                unawaited(player.togglePlay());
              } else {
                unawaited(player.playTrack(track, queue: queue));
              }
            }

            return AnimatedContainer(
              duration: AppMotion.duration(130),
              curve: Curves.easeOut,
              decoration: BoxDecoration(
                color: background,
                borderRadius: BorderRadius.circular(AppLook.minimal ? 26 : 11),
              ),
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(
                    AppLook.minimal ? 26 : 11,
                  ),
                  onTap: onTap,
                  hoverColor: Colors.transparent,
                  highlightColor: Colors.transparent,
                  splashColor: Colors.white.withValues(alpha: 0.05),
                  child: SizedBox(
                    height: AppLook.rowHeight,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Row(
                        children: <Widget>[
                          if (index != null) ...<Widget>[
                            SizedBox(
                              width: 30,
                              child: Center(
                                child: isCurrent && playerState.preparing
                                    ? SizedBox(
                                        width: 15,
                                        height: 15,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: AppColors.accent,
                                        ),
                                      )
                                    : isCurrent
                                    ? _PlayingBars(playing: playerState.playing)
                                    : hovered
                                    ? Icon(
                                        Icons.play_arrow_rounded,
                                        size: 21,
                                        color: AppColors.text,
                                      )
                                    : Text(
                                        '${index!}',
                                        style: AppText.time.copyWith(
                                          fontSize: 12.5,
                                        ),
                                      ),
                              ),
                            ),
                            const SizedBox(width: 6),
                          ],
                          if (canShowCover) ...<Widget>[
                            SizedBox(
                              width: AppLook.rowCoverSize,
                              height: AppLook.rowCoverSize,
                              child: CoverArt(
                                seed: track.coverSeed,
                                imagePath: track.coverPath,
                                imageUrl: track.imageUrl,
                                borderRadius: BorderRadius.circular(
                                  AppLook.minimal ? 12 : 8,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                          ],
                          Expanded(
                            flex: 5,
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  track.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppText.bodyStrong.copyWith(
                                    color: isCurrent
                                        ? AppColors.accent
                                        : AppColors.text,
                                    fontSize: 14.5,
                                  ),
                                ),
                                if (showArtist) ...<Widget>[
                                  const SizedBox(height: 2),
                                  Text(
                                    track.artist,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppText.small,
                                  ),
                                ],
                              ],
                            ),
                          ),
                          if (canShowAlbum) ...<Widget>[
                            const SizedBox(width: 16),
                            Expanded(
                              flex: 3,
                              child: Text(
                                track.isYouTube
                                    ? 'YouTube'
                                    : track.albumTag ??
                                          tr('Single track', 'Einzeltitel'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppText.small,
                              ),
                            ),
                          ],
                          if (showFavorite)
                            AppIconButton(
                              icon: isFavorite
                                  ? Icons.favorite_rounded
                                  : Icons.favorite_border_rounded,
                              tooltip: isFavorite
                                  ? tr(
                                      'Remove from favorites',
                                      'Aus Favoriten entfernen',
                                    )
                                  : tr(
                                      'Add to favorites',
                                      'Zu Favoriten hinzufügen',
                                    ),
                              size: 34,
                              iconSize: 17,
                              active: isFavorite,
                              activeColor: AppColors.rose,
                              color: hovered
                                  ? AppColors.textDim
                                  : AppColors.faint,
                              onPressed: () => context
                                  .read<LibraryController>()
                                  .toggleFavorite(track),
                            ),
                          if (showPlaylist)
                            AddToPlaylistButton(
                              track: track,
                              color: hovered
                                  ? AppColors.textDim
                                  : AppColors.faint,
                            ),
                          AddToQueueButton(
                            track: track,
                            color: hovered
                                ? AppColors.textDim
                                : AppColors.faint,
                          ),
                          const SizedBox(width: 4),
                          SizedBox(
                            width: 48,
                            child: Text(
                              formatDuration(track.duration),
                              textAlign: TextAlign.right,
                              style: AppText.time,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _PlayingBars extends StatefulWidget {
  const _PlayingBars({required this.playing});

  final bool playing;

  @override
  State<_PlayingBars> createState() => _PlayingBarsState();
}

class _PlayingBarsState extends State<_PlayingBars>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );
  bool _reduceMotion = false;

  Duration get _cycle =>
      Duration(milliseconds: math.max(1, (900 * AppMotion.pace).round()));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion =
        !AppMotion.enabled ||
        (MediaQuery.maybeOf(context)?.disableAnimations ?? false);
    _sync();
  }

  @override
  void didUpdateWidget(covariant _PlayingBars oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playing != widget.playing) _sync();
  }

  void _sync() {
    if (widget.playing && !_reduceMotion) {
      _controller.duration = _cycle;
      if (!_controller.isAnimating) _controller.repeat();
    } else {
      _controller.stop();
      _controller.value = 0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 19,
      height: 18,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final phase = _controller.value * 2 * math.pi;
          final heights = <double>[
            7 + 8 * (0.5 + 0.5 * math.sin(phase)),
            11 + 5 * (0.5 + 0.5 * math.sin(phase + 2.1)),
            6 + 9 * (0.5 + 0.5 * math.sin(phase + 4.3)),
          ];
          return Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              for (var i = 0; i < heights.length; i++) ...<Widget>[
                Container(
                  width: 3,
                  height: heights[i],
                  decoration: BoxDecoration(
                    color: AppColors.accent,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                if (i < heights.length - 1) const SizedBox(width: 2.5),
              ],
            ],
          );
        },
      ),
    );
  }
}
