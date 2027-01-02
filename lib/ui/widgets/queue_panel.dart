import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/app_theme.dart';
import '../../core/formatters.dart';
import '../../core/l10n.dart';
import '../../models/track.dart';
import '../../state/player_controller.dart';
import '../../state/playlist_controller.dart';
import 'controls.dart';
import 'cover_art.dart';

/// Opens the queue as a right-side sheet.
Future<void> showQueuePanel(BuildContext context) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: tr('Close queue', 'Warteschlange schließen'),
    barrierColor: Colors.black.withValues(alpha: 0.55),
    transitionDuration: AppMotion.dialog,
    pageBuilder: (dialogContext, _, _) {
      final screenWidth = MediaQuery.sizeOf(dialogContext).width;
      final width = math.min(410.0, math.max(320.0, screenWidth - 24));
      return Align(
        alignment: Alignment.centerRight,
        child: Material(
          color: AppColors.panelTop,
          elevation: AppLook.minimal ? 0 : 24,
          shadowColor: Colors.black,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.horizontal(
              left: Radius.circular(AppLook.panelRadius),
            ),
            side: AppLook.minimal
                ? BorderSide.none
                : BorderSide(color: AppColors.line),
          ),
          clipBehavior: Clip.antiAlias,
          child: SizedBox(
            width: width,
            height: double.infinity,
            child: QueuePanel(onClose: () => Navigator.of(dialogContext).pop()),
          ),
        ),
      );
    },
    transitionBuilder: (context, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(1, 0),
          end: Offset.zero,
        ).animate(curved),
        child: FadeTransition(opacity: curved, child: child),
      );
    },
  );
}

class QueuePanel extends StatelessWidget {
  const QueuePanel({super.key, required this.onClose});

  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final player = context.watch<PlayerController>();
    final current = player.currentTrack;
    final next = player.upNext;
    final repeatOne = player.repeatMode == RepeatSetting.one;
    final playlists = Provider.of<PlaylistController?>(context, listen: false);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 22, 14, 0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(tr('Queue', 'Warteschlange'), style: AppText.title),
                    const SizedBox(height: 5),
                    Text(
                      current == null
                          ? tr('No tracks yet', 'Noch keine Titel')
                          : trPlural(
                              player.queue.length,
                              '{count} track in the queue',
                              '{count} tracks in the queue',
                              '{count} Titel in der Warteschlange',
                              '{count} Titel in der Warteschlange',
                              <String, Object?>{'count': player.queue.length},
                            ),
                      style: AppText.small,
                    ),
                  ],
                ),
              ),
              AppIconButton(
                icon: Icons.close_rounded,
                tooltip: tr('Close queue', 'Warteschlange schließen'),
                size: 34,
                iconSize: 19,
                background: AppColors.surface,
                onPressed: onClose,
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (current == null)
          const Expanded(child: _EmptyQueue())
        else ...<Widget>[
          Expanded(
            child: repeatOne || next.isEmpty
                ? _StaticQueue(
                    player: player,
                    current: current,
                    repeatOne: repeatOne,
                  )
                : ReorderableListView(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    buildDefaultDragHandles: false,
                    onReorderItem: (oldIndex, newIndex) {
                      // onReorderItem reports the index after the entry was
                      // removed; the controller expects the position before
                      // removal, like the classic reorder callback.
                      final target = newIndex > oldIndex
                          ? newIndex + 1
                          : newIndex;
                      player.moveUpcoming(oldIndex, target);
                    },
                    proxyDecorator: (child, index, animation) {
                      return Material(
                        color: AppColors.surfaceHigh,
                        elevation: AppLook.minimal ? 0 : 8,
                        borderRadius: BorderRadius.circular(AppLook.cardRadius),
                        clipBehavior: Clip.antiAlias,
                        child: child,
                      );
                    },
                    header: _QueueListHeader(current: current, hint: null),
                    children: <Widget>[
                      for (var i = 0; i < next.length; i++)
                        Padding(
                          key: ValueKey<String>('queue-${next[i].path}-$i'),
                          padding: const EdgeInsets.only(bottom: 4),
                          child: _QueueTile(
                            track: next[i],
                            active: false,
                            onTap: () => unawaited(player.jumpToUpNext(i)),
                            trailing: <Widget>[
                              _DragHandle(index: i),
                              AppIconButton(
                                icon: Icons.close_rounded,
                                tooltip: tr(
                                  'Remove from queue',
                                  'Aus Warteschlange entfernen',
                                ),
                                size: 28,
                                iconSize: 16,
                                color: AppColors.muted,
                                onPressed: () => player.removeUpcomingAt(i),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 18, 18),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    _modeSummary(player),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.small.copyWith(fontSize: 11.5),
                  ),
                ),
                if (playlists != null) ...<Widget>[
                  const SizedBox(width: 8),
                  _SaveQueueButton(
                    player: player,
                    playlists: playlists,
                    onClose: onClose,
                  ),
                ],
                const SizedBox(width: 12),
                TextLink(
                  label: tr('Clear', 'Leeren'),
                  onTap: () {
                    unawaited(player.clearQueue());
                    onClose();
                  },
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  String _modeSummary(PlayerController player) {
    final repeat = switch (player.repeatMode) {
      RepeatSetting.off => tr('no repeat', 'ohne Wiederholung'),
      RepeatSetting.all => tr('repeat all', 'alle wiederholen'),
      RepeatSetting.one => tr('repeat track', 'Titel wiederholen'),
    };
    final shuffle = player.shuffle
        ? tr('shuffle', 'Zufall')
        : tr('in order', 'Reihenfolge');
    return '$shuffle · $repeat';
  }
}

/// Header of the queue list: the current track and the "up next" label.
/// Saves the current queue as a new playlist. Blocks a second tap while the
/// first save is still running, so a double-click adds only one playlist.
class _SaveQueueButton extends StatefulWidget {
  const _SaveQueueButton({
    required this.player,
    required this.playlists,
    required this.onClose,
  });

  final PlayerController player;
  final PlaylistController playlists;
  final VoidCallback onClose;

  @override
  State<_SaveQueueButton> createState() => _SaveQueueButtonState();
}

class _SaveQueueButtonState extends State<_SaveQueueButton> {
  bool _saving = false;

  Future<void> _save() async {
    if (_saving) return;
    final tracks = widget.player.playOrder;
    if (tracks.isEmpty) return;
    setState(() => _saving = true);
    final name = widget.playlists.uniqueName(tr('Queue', 'Warteschlange'));
    try {
      final created = await widget.playlists.create(name, tracks: tracks);
      if (!mounted) return;
      if (created == null) {
        setState(() => _saving = false);
        return;
      }
      showAppSnack(
        context,
        trPlural(
          created.tracks.length,
          'Playlist “{name}” saved with {count} track.',
          'Playlist “{name}” saved with {count} tracks.',
          'Wiedergabeliste „{name}“ mit {count} Titel gespeichert.',
          'Wiedergabeliste „{name}“ mit {count} Titeln gespeichert.',
          <String, Object?>{
            'name': created.name,
            'count': created.tracks.length,
          },
        ),
      );
      widget.onClose();
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      showAppSnack(
        context,
        tr(
          'The playlist could not be saved.',
          'Die Wiedergabeliste konnte nicht gespeichert werden.',
        ),
        error: true,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppIconButton(
      icon: Icons.playlist_add_rounded,
      tooltip: tr('Save as playlist', 'Als Wiedergabeliste speichern'),
      size: 32,
      iconSize: 18,
      color: AppColors.textDim,
      background: AppColors.surface,
      onPressed: _saving ? null : _save,
    );
  }
}

class _QueueListHeader extends StatelessWidget {
  const _QueueListHeader({required this.current, required this.hint});

  final Track current;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
          child: Text(
            tr('Now playing', 'Läuft gerade'),
            style: TextStyle(
              fontFamily: AppText.family,
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: AppColors.accent,
            ),
          ),
        ),
        _QueueTile(track: current, active: true),
        const SizedBox(height: 20),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
          child: Row(
            children: <Widget>[
              Text(
                tr('Up next', 'Als Nächstes'),
                style: AppText.label.copyWith(color: AppColors.muted),
              ),
              if (hint == null) ...<Widget>[
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    tr('Drag to reorder', 'Ziehen zum Umsortieren'),
                    textAlign: TextAlign.right,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.small.copyWith(fontSize: 10.5),
                  ),
                ),
                const SizedBox(width: 4),
                const Icon(
                  Icons.drag_handle_rounded,
                  size: 13,
                  color: AppColors.faint,
                ),
              ],
            ],
          ),
        ),
        if (hint != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
            child: Text(hint!, style: AppText.small),
          ),
      ],
    );
  }
}

/// Queue list used when nothing is up next or a single title repeats.
class _StaticQueue extends StatelessWidget {
  const _StaticQueue({
    required this.player,
    required this.current,
    required this.repeatOne,
  });

  final PlayerController player;
  final Track current;
  final bool repeatOne;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      children: <Widget>[
        _QueueListHeader(
          current: current,
          hint: repeatOne
              ? tr(
                  'Repeat track is on. Turn repeat off to move or remove tracks.',
                  'Titel wiederholen ist aktiv. Schalte die Wiederholung aus, um Titel zu verschieben oder zu entfernen.',
                )
              : tr('The queue has ended.', 'Die Warteschlange ist zu Ende.'),
        ),
      ],
    );
  }
}

class _DragHandle extends StatelessWidget {
  const _DragHandle({required this.index});

  final int index;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tr('Drag to reorder', 'Zum Umsortieren ziehen'),
      child: ReorderableDragStartListener(
        index: index,
        child: MouseRegion(
          cursor: SystemMouseCursors.grab,
          child: const SizedBox(
            width: 28,
            height: 34,
            child: Icon(
              Icons.drag_handle_rounded,
              size: 18,
              color: AppColors.faint,
            ),
          ),
        ),
      ),
    );
  }
}

class _EmptyQueue extends StatelessWidget {
  const _EmptyQueue();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 36),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 62,
              height: 62,
              decoration: BoxDecoration(
                color: AppColors.surface,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.queue_music_rounded,
                color: AppColors.muted,
                size: 28,
              ),
            ),
            const SizedBox(height: 18),
            Text(
              tr('Nothing in the queue', 'Nichts in der Warteschlange'),
              textAlign: TextAlign.center,
              style: AppText.bodyStrong,
            ),
            const SizedBox(height: 8),
            Text(
              tr(
                'Start a track or add songs with the plus button.',
                'Starte einen Titel oder füge Songs über das Plus-Symbol hinzu.',
              ),
              textAlign: TextAlign.center,
              style: AppText.small,
            ),
          ],
        ),
      ),
    );
  }
}

class _QueueTile extends StatelessWidget {
  const _QueueTile({
    required this.track,
    required this.active,
    this.onTap,
    this.trailing = const <Widget>[],
  });

  final Track track;
  final bool active;
  final VoidCallback? onTap;
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) {
    return HoverBuilder(
      builder: (context, hovered) {
        final background = active
            ? AppColors.accent.withValues(alpha: 0.085)
            : hovered
            ? Colors.white.withValues(alpha: 0.055)
            : Colors.transparent;
        return AnimatedContainer(
          duration: AppMotion.duration(120),
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(AppLook.cardRadius),
            border: active
                ? Border.all(color: AppColors.accent.withValues(alpha: 0.18))
                : null,
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(AppLook.cardRadius),
              onTap: onTap,
              hoverColor: Colors.transparent,
              splashColor: Colors.white.withValues(alpha: 0.05),
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Row(
                  children: <Widget>[
                    SizedBox(
                      width: 42,
                      height: 42,
                      child: CoverArt(
                        seed: track.coverSeed,
                        imagePath: track.coverPath,
                        imageUrl: track.imageUrl,
                        borderRadius: BorderRadius.circular(
                          AppLook.minimal ? 12 : 8,
                        ),
                      ),
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            track.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.bodyStrong.copyWith(
                              fontSize: 13.5,
                              color: active ? AppColors.accent : AppColors.text,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            track.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.small,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (active)
                      Padding(
                        padding: EdgeInsets.only(
                          right: trailing.isEmpty ? 6 : 0,
                        ),
                        child: Icon(
                          Icons.graphic_eq_rounded,
                          size: 18,
                          color: AppColors.accent,
                        ),
                      )
                    else
                      Text(formatDuration(track.duration), style: AppText.time),
                    ...trailing,
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
