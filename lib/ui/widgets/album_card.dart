import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/app_theme.dart';
import '../../core/l10n.dart';
import '../../models/album.dart';
import 'controls.dart';
import 'cover_art.dart';

/// Square album cover with title and artist, plus a play button on hover.
///
/// The card is a semantic button: Tab focuses it, Enter or Space opens it,
/// and the focus ring is visible around the cover.
class AlbumCard extends StatefulWidget {
  const AlbumCard({
    super.key,
    required this.album,
    required this.onOpen,
    required this.onPlay,
    this.showArtist = true,
  });

  final Album album;
  final VoidCallback onOpen;
  final VoidCallback onPlay;
  final bool showArtist;

  @override
  State<AlbumCard> createState() => _AlbumCardState();
}

class _AlbumCardState extends State<AlbumCard> {
  final FocusNode _focusNode = FocusNode(debugLabel: 'album-card');
  bool _focused = false;

  void _activate() => widget.onOpen();

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final album = widget.album;
    final radius = AppLook.circular(16);
    final label = widget.showArtist
        ? trf('{title} by {artist}', '{title} von {artist}', <String, Object?>{
            'title': album.title,
            'artist': album.artist,
          })
        : album.title;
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
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  AspectRatio(
                    aspectRatio: 1,
                    child: Stack(
                      fit: StackFit.expand,
                      children: <Widget>[
                        AnimatedScale(
                          scale: lifted ? 1.018 : 1,
                          duration: AppMotion.duration(180),
                          curve: Curves.easeOut,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              borderRadius: radius,
                              boxShadow: AppLook.minimal
                                  ? null
                                  : <BoxShadow>[
                                      BoxShadow(
                                        color: Colors.black.withValues(
                                          alpha: lifted ? 0.42 : 0.26,
                                        ),
                                        blurRadius: lifted ? 26 : 18,
                                        offset: const Offset(0, 10),
                                        spreadRadius: -8,
                                      ),
                                    ],
                            ),
                            child: CoverArt(
                              seed: album.seed,
                              imagePath: album.coverPath,
                              borderRadius: radius,
                            ),
                          ),
                        ),
                        Positioned(
                          right: 10,
                          bottom: 10,
                          child: IgnorePointer(
                            ignoring: !lifted,
                            child: AnimatedOpacity(
                              opacity: lifted ? 1 : 0,
                              duration: AppMotion.duration(150),
                              child: AnimatedSlide(
                                offset: lifted
                                    ? Offset.zero
                                    : const Offset(0, 0.16),
                                duration: AppMotion.duration(160),
                                curve: Curves.easeOut,
                                child: PlayCircleButton(
                                  playing: false,
                                  size: 42,
                                  tooltip: trf(
                                    'Play {title}',
                                    '{title} abspielen',
                                    <String, Object?>{'title': album.title},
                                  ),
                                  onPressed: widget.onPlay,
                                ),
                              ),
                            ),
                          ),
                        ),
                        Positioned.fill(
                          child: IgnorePointer(
                            child: AnimatedOpacity(
                              opacity: _focused ? 1 : 0,
                              duration: AppMotion.duration(140),
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  borderRadius: radius,
                                  border: Border.all(
                                    color: AppColors.accent,
                                    width: 2.5,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    album.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.cardTitle,
                  ),
                  if (widget.showArtist) ...<Widget>[
                    const SizedBox(height: 3),
                    Text(
                      album.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.small,
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
