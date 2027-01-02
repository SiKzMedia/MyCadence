import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/app_theme.dart';
import '../../core/l10n.dart';
import '../../models/track.dart';
import '../../state/player_controller.dart';
import 'controls.dart';

/// Round button that puts a song at the top of the queue.
class AddToQueueButton extends StatelessWidget {
  const AddToQueueButton({
    super.key,
    required this.track,
    this.size = 34,
    this.iconSize = 18,
    this.color = AppColors.faint,
    this.background,
  });

  final Track track;
  final double size;
  final double iconSize;
  final Color color;
  final Color? background;

  @override
  Widget build(BuildContext context) {
    return AppIconButton(
      icon: Icons.playlist_add_rounded,
      tooltip: tr('Add to queue', 'Zur Warteschlange hinzufügen'),
      size: size,
      iconSize: iconSize,
      color: color,
      background: background,
      onPressed: () {
        final player = context.read<PlayerController>();
        final repeatWasOne = player.repeatMode == RepeatSetting.one;
        final result = player.addToQueue(track);
        showQueueAddedSnack(
          context,
          track,
          result,
          repeatCleared: repeatWasOne && player.repeatMode != RepeatSetting.one,
        );
      },
    );
  }
}

/// Round button that puts a whole album or playlist at the top of the queue.
class AddTracksToQueueButton extends StatelessWidget {
  const AddTracksToQueueButton({
    super.key,
    required this.tracks,
    required this.name,
    this.size = 46,
    this.iconSize = 22,
    this.color = AppColors.text,
    this.background,
  });

  final List<Track> tracks;

  /// Title used when exactly one track is added.
  final String name;
  final double size;
  final double iconSize;
  final Color color;
  final Color? background;

  @override
  Widget build(BuildContext context) {
    return AppIconButton(
      icon: Icons.playlist_add_rounded,
      tooltip: tr('Add to queue', 'Zur Warteschlange hinzufügen'),
      size: size,
      iconSize: iconSize,
      color: color,
      background: background,
      onPressed: tracks.isEmpty
          ? null
          : () {
              final player = context.read<PlayerController>();
              final repeatWasOne = player.repeatMode == RepeatSetting.one;
              final queued = player.addTracksToQueue(tracks);
              if (queued == 0) {
                showQueueAddedSnack(
                  context,
                  tracks.first,
                  AddToQueueResult.alreadyCurrent,
                );
                return;
              }
              final base = trPlural(
                queued,
                '“{title}” is now at the top of the queue.',
                '{count} tracks are now at the top of the queue.',
                '„{title}“ steht jetzt oben in der Warteschlange.',
                '{count} Titel stehen jetzt oben in der Warteschlange.',
                <String, Object?>{'title': name, 'count': queued},
              );
              final repeatCleared =
                  repeatWasOne && player.repeatMode != RepeatSetting.one;
              showAppSnack(
                context,
                repeatCleared
                    ? trf(
                        '{base} Repeat is off.',
                        '{base} Wiederholen ist ausgeschaltet.',
                        <String, Object?>{'base': base},
                      )
                    : base,
              );
            },
    );
  }
}

/// Confirms that [track] was added to the top of the queue.
void showQueueAddedSnack(
  BuildContext context,
  Track track,
  AddToQueueResult result, {
  bool repeatCleared = false,
}) {
  final base = switch (result) {
    AddToQueueResult.added => trf(
      '“{title}” is now in the queue.',
      '„{title}“ ist jetzt in der Warteschlange.',
      <String, Object?>{'title': track.title},
    ),
    AddToQueueResult.movedToTop => trf(
      '“{title}” is now at the top of the queue.',
      '„{title}“ steht jetzt ganz oben in der Warteschlange.',
      <String, Object?>{'title': track.title},
    ),
    AddToQueueResult.alreadyCurrent => trf(
      '“{title}” is already the current track.',
      '„{title}“ ist bereits der aktuelle Titel.',
      <String, Object?>{'title': track.title},
    ),
  };
  showAppSnack(
    context,
    repeatCleared
        ? trf(
            '{base} Repeat is off.',
            '{base} Wiederholen ist ausgeschaltet.',
            <String, Object?>{'base': base},
          )
        : base,
  );
}
