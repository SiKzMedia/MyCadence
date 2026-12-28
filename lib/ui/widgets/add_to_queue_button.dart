import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/app_theme.dart';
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
      tooltip: 'Zur Warteschlange hinzufügen',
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
    AddToQueueResult.added =>
      '„${track.title}“ ist jetzt in der Warteschlange.',
    AddToQueueResult.movedToTop =>
      '„${track.title}“ steht jetzt ganz oben in der Warteschlange.',
    AddToQueueResult.alreadyCurrent =>
      '„${track.title}“ ist bereits der aktuelle Titel.',
  };
  showAppSnack(
    context,
    repeatCleared ? '$base Wiederholen ist ausgeschaltet.' : base,
  );
}
