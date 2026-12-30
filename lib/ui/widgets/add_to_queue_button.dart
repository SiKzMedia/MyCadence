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
