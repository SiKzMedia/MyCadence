import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/app_theme.dart';
import '../../core/l10n.dart';
import '../../state/player_controller.dart';
import 'controls.dart';
import 'cover_art.dart';
import 'seek_row.dart';

/// Compact control window shown inside the Windows mini player: cover, title,
/// transport buttons and a seek bar. [onExpand] returns to the full window.
class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key, required this.onExpand});

  final VoidCallback onExpand;

  @override
  Widget build(BuildContext context) {
    final player = context.watch<PlayerController>();
    final track = player.currentTrack;
    return Container(
      color: AppColors.canvas,
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 8),
      child: Column(
        children: <Widget>[
          Expanded(
            child: Row(
              children: <Widget>[
                if (track != null)
                  SizedBox(
                    width: 64,
                    height: 64,
                    child: CoverArt(
                      seed: track.coverSeed,
                      imagePath: track.coverPath,
                      imageUrl: track.imageUrl,
                      borderRadius: BorderRadius.circular(12),
                    ),
                  )
                else
                  Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.music_note_rounded,
                      color: AppColors.faint,
                    ),
                  ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        track?.title ?? tr('Nothing playing', 'Nichts spielt'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.bodyStrong.copyWith(
                          fontSize: 15,
                          color: track != null
                              ? AppColors.text
                              : AppColors.muted,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        track == null
                            ? 'MyCadence'
                            : track.isYouTube
                            ? '${track.artist} · YouTube'
                            : track.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.small,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                AppIconButton(
                  icon: Icons.skip_previous_rounded,
                  tooltip: tr('Previous track', 'Vorheriger Titel'),
                  size: 38,
                  iconSize: 24,
                  color: AppColors.textDim,
                  onPressed: track != null && player.queue.isNotEmpty
                      ? () => unawaited(player.previous())
                      : null,
                ),
                const SizedBox(width: 2),
                PlayCircleButton(
                  playing: player.playing,
                  busy: player.preparing,
                  size: 46,
                  onPressed: track == null
                      ? null
                      : () => unawaited(player.togglePlay()),
                ),
                const SizedBox(width: 2),
                AppIconButton(
                  icon: Icons.skip_next_rounded,
                  tooltip: tr('Next track', 'Nächster Titel'),
                  size: 38,
                  iconSize: 24,
                  color: AppColors.textDim,
                  onPressed: track != null && player.queue.isNotEmpty
                      ? () => unawaited(player.next())
                      : null,
                ),
                const SizedBox(width: 4),
                AppIconButton(
                  icon: Icons.open_in_full_rounded,
                  tooltip: tr('Full window', 'Volles Fenster'),
                  size: 34,
                  iconSize: 17,
                  color: AppColors.muted,
                  background: AppColors.surface,
                  onPressed: onExpand,
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          SeekRow(
            position: player.position,
            duration: player.duration,
            enabled: track != null,
            onSeek: (value) => unawaited(player.seek(value)),
          ),
        ],
      ),
    );
  }
}
