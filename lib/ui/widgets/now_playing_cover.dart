import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/app_theme.dart';
import '../../core/l10n.dart';
import '../../state/playback_source_controller.dart';
import 'controls.dart';
import 'cover_art.dart';
import 'now_playing_view.dart';

/// Cover thumbnail that opens the full-window now playing view on tap.
///
/// The overlay icon appears on hover, like the covers in the player bar.
class NowPlayingCoverButton extends StatelessWidget {
  const NowPlayingCoverButton({
    super.key,
    required this.seed,
    this.imagePath,
    this.imageUrl,
    required this.size,
    required this.radius,
    this.adaptShape = true,
    this.source,
  });

  final String seed;
  final String? imagePath;
  final String? imageUrl;
  final double size;
  final BorderRadius radius;
  final bool adaptShape;

  /// Source to show; null follows the source the player bar shows.
  final PlaybackSource? source;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tr('Open now playing', 'Jetzt läuft öffnen'),
      child: HoverBuilder(
        builder: (context, hovered) {
          return GestureDetector(
            onTap: () => unawaited(showNowPlaying(context, source: source)),
            child: SizedBox(
              width: size,
              height: size,
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  CoverArt(
                    seed: seed,
                    imagePath: imagePath,
                    imageUrl: imageUrl,
                    borderRadius: radius,
                    adaptShape: adaptShape,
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
}
