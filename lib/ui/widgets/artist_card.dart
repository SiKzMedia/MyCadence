import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/app_theme.dart';
import '../../core/l10n.dart';
import '../../models/artist.dart';
import 'controls.dart';
import 'cover_art.dart';

/// Circular artist portrait with a quiet play action on hover.
///
/// The card is a semantic button: Tab focuses it, Enter or Space opens it,
/// and the focus ring is visible around the portrait.
class ArtistCard extends StatefulWidget {
  const ArtistCard({
    super.key,
    required this.artist,
    required this.onOpen,
    required this.onPlay,
  });

  final Artist artist;
  final VoidCallback onOpen;
  final VoidCallback onPlay;

  @override
  State<ArtistCard> createState() => _ArtistCardState();
}

class _ArtistCardState extends State<ArtistCard> {
  final FocusNode _focusNode = FocusNode(debugLabel: 'artist-card');
  bool _focused = false;

  void _activate() => widget.onOpen();

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final artist = widget.artist;
    final label = trPlural(
      artist.tracks.length,
      '{name}, {count} track',
      '{name}, {count} tracks',
      '{name}, {count} Titel',
      '{name}, {count} Titel',
      <String, Object?>{'name': artist.name, 'count': artist.tracks.length},
    );
    return FocusableActionDetector(
      focusNode: _focusNode,
      onFocusChange: (value) {
        if (_focused != value) setState(() => _focused = value);
      },
      shortcuts: const <ShortcutActivator, Intent>{
        SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
      },
      actions: <Type, Action<Intent>>{
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            _activate();
            return null;
          },
        ),
      },
      child: HoverBuilder(
        builder: (context, hovered) {
          final lifted = hovered || _focused;
          return Semantics(
            button: true,
            label: label,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _activate,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  AspectRatio(
                    aspectRatio: 1,
                    child: Stack(
                      alignment: Alignment.center,
                      children: <Widget>[
                        FractionallySizedBox(
                          widthFactor: 0.84,
                          heightFactor: 0.84,
                          child: Stack(
                            fit: StackFit.expand,
                            children: <Widget>[
                              AnimatedScale(
                                scale: lifted ? 1.035 : 1,
                                duration: AppMotion.duration(180),
                                curve: Curves.easeOut,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    boxShadow: AppLook.minimal
                                        ? null
                                        : <BoxShadow>[
                                            BoxShadow(
                                              color: Colors.black.withValues(
                                                alpha: lifted ? 0.42 : 0.24,
                                              ),
                                              blurRadius: lifted ? 28 : 18,
                                              offset: const Offset(0, 12),
                                              spreadRadius: -6,
                                            ),
                                          ],
                                  ),
                                  child: CoverArt(
                                    seed: artist.seed,
                                    imagePath: artist.coverPath,
                                    borderRadius: BorderRadius.circular(999),
                                    adaptShape: false,
                                  ),
                                ),
                              ),
                              IgnorePointer(
                                child: AnimatedOpacity(
                                  opacity: _focused ? 1 : 0,
                                  duration: AppMotion.duration(140),
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: AppColors.accent,
                                        width: 2.5,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Positioned(
                          right: 4,
                          bottom: 4,
                          child: IgnorePointer(
                            ignoring: !lifted,
                            child: AnimatedOpacity(
                              opacity: lifted ? 1 : 0,
                              duration: AppMotion.duration(150),
                              child: PlayCircleButton(
                                playing: false,
                                size: 40,
                                tooltip: trf(
                                  'Play {name}',
                                  '{name} abspielen',
                                  <String, Object?>{'name': artist.name},
                                ),
                                onPressed: widget.onPlay,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    artist.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: AppText.cardTitle,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    trPlural(
                      artist.tracks.length,
                      '{count} track',
                      '{count} tracks',
                      '{count} Titel',
                      '{count} Titel',
                      <String, Object?>{'count': artist.tracks.length},
                    ),
                    maxLines: 1,
                    textAlign: TextAlign.center,
                    style: AppText.small,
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
